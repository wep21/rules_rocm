#!/usr/bin/env bash
# Inspect an actual HIP action as well as the GPU code left in the final ELF.
set -euo pipefail
cd "$(dirname "$0")"
bazel_cmd=${BAZEL:-bazel}
flags=(--lockfile_mode=error --config=hermetic --repo_env=ROCM_PATH=/nonexistent/rocm)
action=$(mktemp)
trap 'rm -f "$action"' EXIT
"$bazel_cmd" build "${flags[@]}" //:probe @rules_rocm//examples:vector_add
bazel-bin/probe
python3 ../../tools/check_bundle.py bazel-bin/external/rules_rocm+/examples/vector_add gfx942
"$bazel_cmd" aquery "${flags[@]}" --output=text \
    'mnemonic("CppCompile", @rules_rocm//examples:add__hip_objects)' > "$action"
grep -Fq -- '--no-offload-new-driver' "$action"
first_bin=$(awk '$1 ~ /^-B/ {print substr($1, 3); exit}' "$action")
[[ $first_bin == *llvm-toolchain-minimal-*/bin ]]
grep -Fq "(exec $first_bin/clang++ " "$action"
grep -Fq "$first_bin/lld" "$action"
grep -Fq '/sdk/lib/llvm/bin/clang-offload-bundler' "$action"
grep -Fq '/sdk/lib/llvm/bin/llvm-objcopy' "$action"
if grep -Eq '/sdk/(lib/)?llvm/bin/(clang(\+\+)?|clang-linker-wrapper|lld|ld\.lld|llvm-offload-binary)([, ]|$)' "$action"; then
    echo 'Unexpected SDK compiler or linker in the HIP compile action' >&2
    exit 1
fi
"$bazel_cmd" build "${flags[@]}" --@rules_rocm//rocm:archs=gfx90a,gfx942 @rules_rocm//examples:vector_add
python3 ../../tools/check_bundle.py bazel-bin/external/rules_rocm+/examples/vector_add gfx90a,gfx942
