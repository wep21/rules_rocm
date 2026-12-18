"""Host-only loaders for the selected SDK, with distinct SONAMEs to avoid interposition."""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_import.bzl", "cc_import")
load("@rules_cc//cc:cc_library.bzl", "cc_library")

def _missing_impl(ctx):
    fail("ROCm component %s is missing in the selected SDK. Install the corresponding development and host packages." % ctx.label)

missing_component = rule(implementation = _missing_impl)

def library(name, headers, shared_deps = [], extra = [], soname = None, error = 1):
    """Expose a library through the selected link mode.

    Args:
        name: Public target name.
        headers: C++ header dependency for both modes.
        shared_deps: Additional dependencies for direct linkage.
        extra: Runtime files needed by the shared library.
        soname: Library basename without lib or .so, defaulting to name.
        error: Integer status returned when a forwarded function is unavailable.
    """
    so = soname or name
    libs = [p for p in native.glob(["sdk/lib/lib" + so + ".so.*"], allow_empty = True) if p.split(".so.")[-1].isdigit()]
    if not libs:
        missing_component(name = name)
        return
    if len(libs) != 1:
        fail("Ambiguous SONAME for " + name + ": " + str(libs))
    cc_library(name = name + "_shared", srcs = libs + extra, deps = [headers] + shared_deps)
    generator = "@rules_rocm//rocm:private/generate.py"
    symbol_group = "shim_" + name
    native.genrule(
        name = symbol_group,
        srcs = libs + [generator, "@rules_rocm//rocm:private/dispatch.S"],
        outs = [symbol_group + x for x in [".S", ".lds"]],
        cmd = "python3 $(location %s) $(location %s) %s $(@D)/%s" % (generator, libs[0], error, symbol_group),
    )
    filename = "librules_rocm_" + name + ".so"
    cpp_api = name == "hipblaslt"
    cc_binary(
        name = filename,
        srcs = [
            symbol_group + ".S",
            "@rules_rocm//rocm:private/loader.c",
            "@rules_rocm//rocm:private/status_fallbacks.c",
        ] + (["@rules_rocm//rocm:private/hipblaslt_ext.cc"] if cpp_api else []),
        deps = [headers] if cpp_api else [],
        additional_linker_inputs = [symbol_group + ".lds"],
        linkopts = ["-Wl,-soname," + filename, "-Wl,--version-script=$(location " + symbol_group + ".lds)", "-ldl", "-lpthread"],
        linkshared = True,
    )
    cc_import(name = name + "_import", shared_library = ":" + filename)
    cc_library(name = name + "_stub", deps = [headers, ":" + name + "_import"])
    native.alias(name = name, actual = select({"@rules_rocm//rocm:stub": ":" + name + "_stub", "//conditions:default": ":" + name + "_shared"}))
