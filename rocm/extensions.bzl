"""One ROCm extension, one catalog and one repository per requested component group."""

load("//rocm:private/catalog.bzl", "GROUPS", "TARGETS")

def _configure(ctx, group):
    required = []
    if group in ["core", "all"]:
        required.extend(["include/hip/hip_runtime.h", "lib/libamdhip64.so"])
    if group in ["llvm", "all"]:
        required.extend(["llvm/bin/clang++", "llvm/bin/clang-offload-bundler", "llvm/bin/ld.lld", "amdgcn/bitcode/ocml.bc"])
    for path in required:
        if not ctx.path("sdk/" + path).exists:
            fail("Incomplete ROCm SDK at {}: missing {}".format(ctx.path("sdk").realpath, path))
    if group in ["ccl", "all"]:
        rel = "thrust/type_traits/is_contiguous_iterator.h"
        hdr = ctx.path("sdk/include/" + rel)
        if hdr.exists:
            ctx.file("compat/" + rel, ctx.read(hdr).replace("_VSTD::__wrap_iter<Iterator>", "std::__wrap_iter<Iterator>"), executable = False)
    ctx.file("BUILD.bazel", 'load("@rules_rocm//rocm:private/components.bzl", "declare_components")\npackage(default_visibility=["//visibility:public"])\ndeclare_components(%r)\n' % group)

def _system_impl(ctx):
    path = ctx.attr.path or ctx.getenv("ROCM_PATH") or "/opt/rocm"
    if not path.startswith("/") or not ctx.path(path).exists:
        fail("ROCm system prefix '{}' does not exist or is not absolute. Set --repo_env=ROCM_PATH=/absolute/prefix.".format(path))
    ctx.symlink(ctx.path(path), "sdk")
    _configure(ctx, "all")

def _hermetic_impl(ctx):
    if ctx.attr.urls:
        ctx.download_and_extract(url = ctx.attr.urls, output = "sdk", sha256 = ctx.attr.sha256, stripPrefix = ctx.attr.strip_prefix)
        _configure(ctx, "all")
        return
    catalog = json.decode(ctx.read(ctx.attr._lock))
    version = ctx.attr.version
    if version not in catalog:
        fail("Unknown ROCm release {}. Pinned releases: {}".format(version, catalog.keys()))
    release = catalog[version]
    suffix = version.rsplit(".", 1)[0]
    for part in GROUPS[ctx.attr.group]:
        name = "amdrocm-" + part + suffix
        pkg = release["packages"][name]
        ctx.report_progress("Extracting " + name)
        ctx.download_and_extract(url = release["base_url"] + pkg["filename"], sha256 = pkg["sha256"], type = "ar", output = "_deb")
        ctx.extract("_deb/data.tar.xz", output = "sdk", stripPrefix = release["prefix"])
        ctx.delete("_deb")

    # The LLVM binaries load these two libraries relative to their own prefix.
    for dep in ctx.attr.sysdeps:
        ctx.symlink(ctx.path(dep), dep.name)
    _configure(ctx, ctx.attr.group)

def _repo(group):
    return "rocm_hermetic" if group == "core" else "rocm_hermetic_" + group

def _proxy_impl(ctx):
    build = ctx.read(ctx.attr._template)
    for group, names in TARGETS.items():
        repo = _repo("core" if ctx.attr.custom else group)
        for name in names:
            choices = {"@rules_rocm//rocm:system": "@rocm_system//:" + name, "//conditions:default": "@" + repo + "//:" + name}
            build += "\nalias(name=%r,actual=select(%r))\n" % (name, choices)
            ctx.file(name + "/BUILD.bazel", 'alias(name=%r,actual=%r,visibility=["//visibility:public"])\n' % (name, "//:" + name))
    ctx.file("BUILD.bazel", build)

_system = repository_rule(implementation = _system_impl, attrs = {"path": attr.string()}, local = True, configure = True)
_hermetic = repository_rule(implementation = _hermetic_impl, attrs = {
    "group": attr.string(),
    "version": attr.string(),
    "urls": attr.string_list(),
    "sha256": attr.string(),
    "strip_prefix": attr.string(),
    "sysdeps": attr.label_list(allow_files = True),
    "_lock": attr.label(default = "//rocm:private/therock.json"),
})
_proxy = repository_rule(implementation = _proxy_impl, attrs = {"custom": attr.bool(), "_template": attr.label(default = "//rocm:private/proxy.BUILD.bazel")})

def _impl(ctx):
    tags = [tag for mod in ctx.modules if mod.is_root for tag in mod.tags.toolkit]
    if len(tags) > 1:
        fail("Configure at most one rocm.toolkit in the root module")
    cfg = tags[0] if tags else None
    if cfg and not cfg.urls and (cfg.sha256 or cfg.strip_prefix):
        fail("sha256 and strip_prefix are only valid with urls")
    if cfg and cfg.urls and not cfg.sha256:
        fail("A custom TheRock SDK archive needs a SHA-256 digest")
    if cfg and cfg.name != "rocm":
        fail("Use use_repo(extension, different_name='rocm') to rename the SDK")
    _system(name = "rocm_system", path = cfg.toolkit_path if cfg else "")
    custom = bool(cfg and cfg.urls)
    for group in (["core"] if custom else GROUPS.keys()):
        _hermetic(
            name = _repo(group),
            group = group,
            version = cfg.version if cfg else "10.2.0",
            urls = cfg.urls if cfg else [],
            sha256 = cfg.sha256 if cfg else "",
            strip_prefix = cfg.strip_prefix if cfg else "",
            sysdeps = [
                "@rocm_hermetic//:sdk/lib/rocm_sysdeps/lib/librocm_sysdeps_%s.so.1" % lib
                for lib in ["z", "zstd"]
            ] if group == "llvm" else [],
        )
    _proxy(name = "rocm", custom = custom)

rocm = module_extension(implementation = _impl, tag_classes = {"toolkit": tag_class(attrs = {
    "name": attr.string(default = "rocm"),
    "version": attr.string(default = "10.2.0"),
    "toolkit_path": attr.string(),
    "urls": attr.string_list(),
    "sha256": attr.string(),
    "strip_prefix": attr.string(),
})})
