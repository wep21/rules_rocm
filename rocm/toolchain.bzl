"""Toolchain contract shared by a prebuilt ROCm installation and a built SDK."""

load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

HIP_TOOLCHAIN = Label("//rocm:toolchain_type")

def _toolchain_impl(ctx):
    if bool(ctx.file.clang) == bool(ctx.file.sdk):
        fail("Provide either clang and compiler_files, or an SDK tree for the active Clang cc_toolchain")
    if ctx.file.clang and not ctx.attr.compiler_files:
        fail("clang requires compiler_files")
    if ctx.file.sdk and not ctx.file.sdk.is_directory:
        fail("sdk must be a directory artifact (e.g. @rocm//:hip_sdk)")
    return [platform_common.ToolchainInfo(
        clang = ctx.file.clang,
        files = ctx.attr.compiler_files[DefaultInfo].files if ctx.attr.compiler_files else depset([ctx.file.sdk]),
        offload_files = ctx.attr.offload_files[DefaultInfo].files if ctx.attr.offload_files else None,
        hip_root = ctx.label.workspace_root + "/sdk" if ctx.attr.offload_files else None,
        sdk = ctx.file.sdk,
        runtime = ctx.attr.runtime,
    )]

hip_toolchain = rule(
    implementation = _toolchain_impl,
    attrs = {
        "clang": attr.label(allow_single_file = True, cfg = "exec"),
        "compiler_files": attr.label(cfg = "exec"),
        "offload_files": attr.label(cfg = "exec"),
        "sdk": attr.label(allow_single_file = True),
        "runtime": attr.label(providers = [CcInfo], mandatory = True),
    },
)

def _runtime_impl(ctx):
    dep = ctx.toolchains[HIP_TOOLCHAIN].runtime
    return [dep[CcInfo], DefaultInfo(runfiles = dep[DefaultInfo].default_runfiles)]

resolved_hip_runtime = rule(
    implementation = _runtime_impl,
    toolchains = [HIP_TOOLCHAIN],
    provides = [CcInfo],
)
