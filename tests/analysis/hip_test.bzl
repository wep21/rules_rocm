"""Inspect HIP actions and providers without executing the SDK compiler."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("//rocm:defs.bzl", "hip_objects")

def _compile_test_impl(ctx):
    env = analysistest.begin(ctx)
    actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "HipCompile"]
    asserts.equals(env, len(ctx.attr.expected_sources), len(actions))
    sources = []
    outputs = []
    for action in actions:
        args = action.argv
        sources.extend([a for a in args if a.endswith(".hip")])
        outputs.extend(action.outputs.to_list())
        asserts.equals(env, ["o"], [f.extension for f in action.outputs.to_list()])
        asserts.equals(env, ["-x", "hip"], [a for a in args if a in ["-x", "hip"]])
        for flag in ["-fPIC", "-fno-gpu-rdc", "-c"] + ctx.attr.expected_flags:
            asserts.true(env, flag in args, "Missing compiler flag " + flag)
        archs = [a.split("=", 1)[1] for a in args if a.startswith("--offload-arch=")]
        asserts.equals(env, ctx.attr.expected_archs, archs)
        if ctx.attr.expected_header:
            asserts.true(env, ctx.attr.expected_header in [f.short_path for f in action.inputs.to_list()], "Missing dependency header")
    asserts.equals(env, ctx.attr.expected_sources, sorted(sources))
    files = analysistest.target_under_test(env)[DefaultInfo].files.to_list()
    asserts.equals(env, sorted([f.path for f in outputs]), sorted([f.path for f in files]))
    return analysistest.end(env)

compile_test = analysistest.make(
    _compile_test_impl,
    attrs = {
        "expected_archs": attr.string_list(mandatory = True),
        "expected_flags": attr.string_list(),
        "expected_header": attr.string(),
        "expected_sources": attr.string_list(mandatory = True),
    },
    config_settings = {str(Label("//rocm:archs")): ["gfx1100"]},
)

def _library_test_impl(ctx):
    env = analysistest.begin(ctx)
    cc = analysistest.target_under_test(env)[CcInfo].compilation_context
    defines = cc.defines.to_list()
    asserts.true(env, "PUBLIC" in defines, "Public define not exported")
    asserts.false(env, "PRIVATE" in defines, "Local define leaked to C++ dependents")
    asserts.true(env, "tests/analysis/include/probe.h" in [f.short_path for f in cc.headers.to_list()], "Missing public header")
    return analysistest.end(env)

library_test = analysistest.make(_library_test_impl)

def _header_order_impl(ctx):
    env = analysistest.begin(ctx)
    actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "HipCompile"]
    asserts.equals(env, 1, len(actions))
    suffix = "compat/thrust/type_traits/is_contiguous_iterator.h"
    for action in actions:
        roots = [f.path[:-len(suffix)] for f in action.inputs.to_list() if f.path.endswith(suffix)]
        asserts.equals(env, 1, len(roots), "Missing rocThrust compatibility header")
        for root in roots:
            paths = [a for a in action.argv if a in (root + "compat", root + "sdk/include")]

            # Several dependencies can contribute the same pair of paths.
            asserts.equals(env, [root + "compat", root + "sdk/include"], depset(paths).to_list())
    return analysistest.end(env)

header_order_test = analysistest.make(_header_order_impl)

def _rejected_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "RDC and device LTO are unsupported: " + ctx.attr.option)
    return analysistest.end(env)

_rejected_test = analysistest.make(
    _rejected_test_impl,
    attrs = {"option": attr.string(mandatory = True)},
    expect_failure = True,
)

def rejected_option_test(name, option):
    """Check a forbidden compiler option without breaking wildcard builds."""
    hip_objects(
        name = name + "_invalid",
        testonly = True,
        srcs = ["//examples:probe.hip"],
        copts = [option],
        tags = ["manual"],
    )
    _rejected_test(
        name = name,
        target_under_test = ":" + name + "_invalid",
        option = option,
    )
