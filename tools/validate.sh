#!/usr/bin/env bash
# Runs locally on a CPU builder, or on an already-provisioned single MI300X VM.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-both}
gpu=${2:-}
case "$mode" in
    both) modes=(hermetic system) ;;
    hermetic|system) modes=("$mode") ;;
    *) echo 'Usage: tools/validate.sh [hermetic|system|both] [--gpu]' >&2; exit 2 ;;
esac
[[ $# -le 2 && ( -z "$gpu" || "$gpu" == --gpu ) ]] || exit 2
bazel_cmd=${BAZEL:-bazel}
prefix=${ROCM_PATH:-/opt/rocm}
unset LD_LIBRARY_PATH HIP_PATH HIP_DEVICE_LIB_PATH ROCM_PATH ROCM_HOME
dest="results/$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$dest"
echo "Results in $dest"
exec > >(tee "$dest/validation.log") 2>&1
uname -smr
"$bazel_cmd" version
if [[ "$gpu" == --gpu ]]; then
    if [[ ! -r /dev/kfd || ! -w /dev/kfd ]] || ! compgen -G '/dev/dri/renderD*' >/dev/null; then
        echo "GPU access is required. Check /dev/kfd and /dev/dri/renderD*." >&2
        exit 1
    fi
    if [[ -x "$prefix/bin/rocminfo" ]]; then
        "$prefix/bin/rocminfo" > "$dest/rocminfo.txt"
        grep -E 'Name:[[:space:]]+gfx942' "$dest/rocminfo.txt"
    fi
fi

for sdk in "${modes[@]}"; do
    echo "=== $sdk ==="
    if [[ $sdk == system ]]; then
        test -x "$prefix/llvm/bin/clang++" || { echo "Set ROCM_PATH to an installed ROCm development prefix" >&2; exit 1; }
        "$prefix/llvm/bin/clang++" --version
        root=$prefix
    else
        root=/nonexistent/rules-rocm-check
    fi
    flags=("--config=$sdk" "--repo_env=ROCM_PATH=$root" --config=mi300x -c opt)
    "$bazel_cmd" build "${flags[@]}" //examples:vector_add //examples:probe
    exe=bazel-bin/examples/vector_add
    python3 tools/check_bundle.py "$exe" gfx942
    bazel-bin/examples/probe
    ldd "$exe" > "$dest/$sdk.ldd"
    if grep -q 'not found' "$dest/$sdk.ldd"; then cat "$dest/$sdk.ldd"; exit 1; fi
    hip=$(awk '/libamdhip64\.so/ {print $3;exit}' "$dest/$sdk.ldd")
    lib=$(realpath "$hip")
    echo "Loaded HIP runtime $lib"
    if [[ $sdk == hermetic ]]; then
        [[ "$lib" == *rocm_hermetic/sdk/* ]] || { echo "Unexpected system runtime"; exit 1; }
    else
        [[ "$lib" == "$(realpath "$prefix/lib/libamdhip64.so")" ]] || { echo "Wrong ROCm prefix"; exit 1; }
    fi
    "$bazel_cmd" aquery "${flags[@]}" 'mnemonic("HipCompile", deps(//examples:vector_add))' --output=text > "$dest/$sdk.actions"
    grep -q -- "--rocm-path=.*rocm_${sdk}/sdk" "$dest/$sdk.actions"
    "$bazel_cmd" test "${flags[@]}" --nocache_test_results --test_output=errors //examples:runtime_test
    if [[ "$gpu" == --gpu ]]; then
        for attempt in 1 2 3; do
            "$exe" | tee "$dest/$sdk-$attempt.txt"
            grep -q 'arch=gfx942' "$dest/$sdk-$attempt.txt"
            grep -Fxq 'PASS n=1048579 mismatches=0' "$dest/$sdk-$attempt.txt"
        done
        "$bazel_cmd" test "${flags[@]}" --strategy=TestRunner=local --nocache_test_results --test_output=all //examples:gpu_test
    fi
    "$bazel_cmd" build "${flags[@]}" --//rocm:archs=gfx90a,gfx942 //examples:vector_add
    python3 tools/check_bundle.py "$exe" gfx90a,gfx942
    if [[ "$gpu" == --gpu ]]; then
        "$exe" | tee "$dest/$sdk-fat.txt"
        grep -Fxq 'PASS n=1048579 mismatches=0' "$dest/$sdk-fat.txt"
    fi
    echo "PASS $sdk"
done
if [[ "$gpu" == --gpu ]]; then echo "PASS GPU validation"; else echo "PASS build and loader only. GPU execution was not requested."; fi
