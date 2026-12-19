"""Compile non-RDC HIP translation units and consume them with ordinary C++ rules."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@rules_cc//cc:action_names.bzl", "CPP_COMPILE_ACTION_NAME")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:cc_test.bzl", "cc_test")
load("@rules_cc//cc:find_cc_toolchain.bzl", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load(":toolchain.bzl", "HIP_TOOLCHAIN")

def _arch_flags(values):
    flags = []
    seen = {}
    for value in values:
        parts = value.split(":")
        gpu = parts[0]
        if not gpu.startswith("gfx") or len(gpu) < 6 or not gpu[3:].isalnum() or not gpu[3].isdigit():
            fail("Expected an explicit AMD GPU target such as gfx942, got '{}'".format(value))
        features = {}
        for feature in parts[1:]:
            if feature not in ["sramecc+", "sramecc-", "xnack+", "xnack-"] or feature[:-1] in features:
                fail("Invalid or duplicate feature in " + value)
            features[feature[:-1]] = True
        if value not in seen:
            flags.append("--offload-arch=" + value)
            seen[value] = True
    if not flags:
        fail("Set at least one architecture with --@rules_rocm//rocm:archs=gfx942")
    return flags

def _hip_flags(ctx):
    for opt in ctx.attr.copts:
        if opt.startswith(("-fgpu-rdc", "-foffload-lto", "--offload-arch", "--amdgpu-target", "--rocm-path", "--hip-path", "--hip-device-lib-path")):
            fail("Use archs and the selected toolchain for HIP options. RDC and device LTO are unsupported: " + opt)
    return ["-x", "hip", "-fno-gpu-rdc"] + _arch_flags(ctx.attr.archs or ctx.attr._archs[BuildSettingInfo].value)

def _host_headers(ctx):
    # Use hermetic-llvm's target headers, while keeping Clang's resource dir,
    # the device libraries and all offload tools from ONE AMD LLVM build.
    cc = find_cc_toolchain(ctx)
    config = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    variables = cc_common.create_compile_variables(
        cc_toolchain = cc,
        feature_configuration = config,
    )
    args = cc_common.get_memory_inefficient_command_line(
        feature_configuration = config,
        action_name = CPP_COMPILE_ACTION_NAME,
        variables = variables,
    )
    if "--sysroot=/dev/null" not in args or "-nostdlibinc" not in args:
        return [], []
    include_flags = []
    for i, arg in enumerate(args):
        if arg in ["-isystem", "-idirafter", "-I"]:
            include_flags.extend([arg, args[i + 1]])
        elif arg.startswith(("-stdlib++-isystem", "-isystem", "-I")):
            include_flags.append(arg)
        elif arg == "-internal-externc-isystem" and args[i + 1] == "-Xclang":
            include_flags.extend(["-Xclang", arg, "-Xclang", args[i + 2]])
    if not include_flags:
        fail("No target headers found in the zero-sysroot C++ toolchain")
    return ["--sysroot=/dev/null", "-nostdlibinc", "-nostdinc++"] + include_flags, [cc.all_files]

def _sdk_flags(tc):
    compiler_root = tc.clang.owner.workspace_root + "/sdk"
    hip_root = getattr(tc, "hip_root", None) or compiler_root
    return [
        "--rocm-path=" + hip_root,
        "--hip-path=" + hip_root,
        "--hip-device-lib-path=" + compiler_root + "/amdgcn/bitcode",
    ]

def _compile_with_sdk_clang(ctx, tc, deps, flags):
    compiler_dir = tc.clang.dirname
    host_flags, host_inputs = _host_headers(ctx)
    common = ctx.actions.args()
    common.add_all([
        "--no-default-config",
        "-no-canonical-prefixes",
        "-B" + compiler_dir,
        "-std=c++17",
        "-fPIC",
    ] + _sdk_flags(tc) + flags + host_flags)
    if ctx.var["COMPILATION_MODE"] == "opt":
        common.add_all(["-O3", "-DNDEBUG"])
    elif ctx.var["COMPILATION_MODE"] == "dbg":
        common.add_all(["-O0", "-g"])
    common.add_all(["-iquote", ".", "-iquote", ctx.bin_dir.path])
    if ctx.label.workspace_root:
        common.add_all(["-iquote", ctx.label.workspace_root, "-iquote", ctx.bin_dir.path + "/" + ctx.label.workspace_root])
    common.add_all(ctx.attr.defines + ctx.attr.local_defines, format_each = "-D%s")
    for inc in ctx.attr.includes:
        rel = "/".join([p for p in [ctx.label.workspace_root, ctx.label.package, inc] if p])
        common.add_all(["-I" + rel, "-I" + ctx.bin_dir.path + "/" + rel])
    for dep in deps:
        common.add_all(dep.defines, format_each = "-D%s")
        common.add_all(dep.includes, before_each = "-I")
        common.add_all(dep.quote_includes, before_each = "-iquote")
        common.add_all(getattr(dep, "external_includes", depset()), before_each = "-isystem")
        common.add_all(dep.system_includes, before_each = "-isystem")
        common.add_all(dep.framework_includes, before_each = "-F")
    common.add_all(ctx.attr.copts)
    common.add("-c")
    outputs = []
    for i, src in enumerate(ctx.files.srcs):
        obj = ctx.actions.declare_file("_hip/{}/{}_{}.o".format(ctx.label.name, i, src.basename))
        args = ctx.actions.args()
        args.add(src)
        args.add("-o", obj)
        ctx.actions.run(
            mnemonic = "HipCompile",
            executable = tc.clang,
            arguments = [common, args],
            inputs = depset([src] + ctx.files.hdrs, transitive = [d.headers for d in deps]),
            tools = [tc.files] + host_inputs,
            outputs = [obj],
            toolchain = HIP_TOOLCHAIN,
            progress_message = "Compiling HIP " + src.short_path,
        )
        outputs.append(obj)
    return outputs

def _compile_with_cc(ctx, tc, deps, flags):
    # A hip_sdk is a tree artifact with bitcode, headers and offloading tools.
    # Use the active Clang toolchain for the host ABI, standard library and sysroot.
    cc = find_cc_toolchain(ctx)
    config = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    srcs = []
    for i, src in enumerate(ctx.files.srcs):
        alias = ctx.actions.declare_file("_hip/{}/{}_{}.cc".format(ctx.label.name, i, src.basename))
        ctx.actions.symlink(output = alias, target_file = src)
        srcs.append(alias)
    inputs = tc.files
    if tc.sdk:
        sdk_flags = ["--rocm-path=" + tc.sdk.path, "-B" + tc.sdk.path + "/bin"]
    else:
        sdk_flags = _sdk_flags(tc)
        if getattr(tc, "offload_files", None):
            # The newer HIP linker wrapper launches the clang next to it.
            # Use the non-RDC driver's direct lld path instead.
            compiler = cc_common.get_tool_for_action(
                feature_configuration = config,
                action_name = CPP_COMPILE_ACTION_NAME,
            )
            linker_path = compiler.rpartition("/")[0] + "/lld"
            linkers = [f for f in cc.all_files.to_list() if f.path == linker_path]
            if len(linkers) == 1:
                inputs = depset(linkers, transitive = [tc.offload_files])
                sdk_flags.extend(["--no-offload-new-driver", "-B" + linkers[0].dirname])
        sdk_flags.append("-B" + tc.clang.dirname)
    _, outputs = cc_common.compile(
        actions = ctx.actions,
        cc_toolchain = cc,
        feature_configuration = config,
        name = ctx.label.name,
        srcs = srcs,
        public_hdrs = ctx.files.hdrs,
        compilation_contexts = deps,
        additional_inputs = inputs.to_list(),
        defines = ctx.attr.defines,
        local_defines = ctx.attr.local_defines,
        includes = ["/".join([p for p in [ctx.label.workspace_root, ctx.label.package, inc] if p]) for inc in ctx.attr.includes],
        quote_includes = [src.dirname or "." for src in ctx.files.srcs],
        user_compile_flags = flags + sdk_flags + ctx.attr.copts,
        disallow_nopic_outputs = True,
    )

    # Precompiled .o is accepted for either link mode. Its contents are PIC.
    objects = []
    for i, obj in enumerate(outputs.pic_objects):
        out = ctx.actions.declare_file("_hip/{}/{}.o".format(ctx.label.name, i))
        ctx.actions.symlink(output = out, target_file = obj)
        objects.append(out)
    return objects

def _objects_impl(ctx):
    tc = ctx.toolchains[HIP_TOOLCHAIN]
    deps = [d[CcInfo].compilation_context for d in ctx.attr.deps + [tc.runtime]]
    flags = _hip_flags(ctx)
    if tc.sdk or ctx.attr._compiler[BuildSettingInfo].value == "cc":
        objects = _compile_with_cc(ctx, tc, deps, flags)
    else:
        objects = _compile_with_sdk_clang(ctx, tc, deps, flags)
    return [DefaultInfo(files = depset(objects))]

hip_objects = rule(
    implementation = _objects_impl,
    attrs = {
        "srcs": attr.label_list(allow_files = [".hip", ".hipcc", ".cc", ".cpp", ".cxx", ".cu"], mandatory = True, allow_empty = False),
        "hdrs": attr.label_list(allow_files = True),
        "deps": attr.label_list(providers = [CcInfo]),
        "copts": attr.string_list(),
        "archs": attr.string_list(),
        "defines": attr.string_list(),
        "local_defines": attr.string_list(),
        "includes": attr.string_list(),
        "_compiler": attr.label(default = "//rocm:compiler"),
        "_archs": attr.label(default = "//rocm:archs"),
    },
    fragments = ["cpp"],
    toolchains = [HIP_TOOLCHAIN] + use_cc_toolchain(),
)

def _wrap(kind, name, srcs, deps = [], hdrs = [], copts = [], archs = [], defines = [], local_defines = [], includes = [], **kwargs):
    internal = name + "__hip_objects"
    shared = {k: v for k, v in kwargs.items() if k in ["features", "tags", "target_compatible_with", "exec_compatible_with", "testonly"]}
    if kind == cc_test:
        shared["testonly"] = True
    hip_objects(
        name = internal,
        srcs = srcs,
        hdrs = hdrs,
        deps = deps,
        copts = copts,
        archs = archs,
        includes = includes,
        defines = defines,
        local_defines = local_defines,
        visibility = ["//visibility:private"],
        **shared
    )
    if kind == cc_library:
        kwargs["hdrs"] = hdrs
    kind(
        name = name,
        srcs = [":" + internal],
        deps = deps + [Label("//rocm:hip_runtime")],
        includes = includes,
        defines = defines,
        **kwargs
    )

def hip_library(name, srcs, **kwargs):
    """Build a CcInfo library of HIP sources."""
    _wrap(cc_library, name, srcs, **kwargs)

def hip_binary(name, srcs, **kwargs):
    """Compile HIP sources and link with the C++ toolchain."""
    _wrap(cc_binary, name, srcs, **kwargs)

def hip_test(name, srcs, **kwargs):
    """Link an executable HIP test with cc_test."""
    _wrap(cc_test, name, srcs, **kwargs)
