"""One directory artifact for --rocm-path and -B."""

def _tree(ctx):
    out = ctx.actions.declare_directory(ctx.label.name)
    args = ctx.actions.args()
    args.add(out.path)
    args.add_all(ctx.files.srcs)
    ctx.actions.run_shell(
        inputs = ctx.files.srcs,
        outputs = [out],
        arguments = [args],
        mnemonic = "AssembleHipSdk",
        command = """
set -eu
out="$1"
shift
for f in "$@"; do
  p="${f#*/sdk/}"
  case "$p" in
    llvm/*) p="${p#llvm/}" ;;
    lib/llvm/*) p="${p#lib/llvm/}" ;;
    lib/rocm_sysdeps/lib/*) p="lib/${p##*/}" ;;
  esac
  mkdir -p "$out/${p%/*}"
  cp -L "$f" "$out/$p"
done
test -x "$out/bin/clang"
test -f "$out/amdgcn/bitcode/ocml.bc"
test -f "$out/include/hip/hip_runtime.h"
""",
    )
    return [DefaultInfo(files = depset([out]))]

sdk_tree = rule(implementation = _tree, attrs = {"srcs": attr.label_list(allow_files = True)})
