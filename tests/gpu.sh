#!/usr/bin/env bash
# Run numerical tests explicitly so missing GPUs cannot silently skip them.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-system}
action=${2:-}
case "$mode" in
    both) modes=(hermetic system) ;;
    hermetic|system) modes=("$mode") ;;
    *) echo "usage: tests/gpu.sh [system|hermetic|both] [--build-only]" >&2; exit 2 ;;
esac
[[ $# -le 2 && ( -z $action || $action == --build-only ) ]] || exit 2
prefix=${ROCM_PATH:-/opt/rocm}
unset ROCM_PATH ROCM_HOME HIP_PATH HIP_DEVICE_LIB_PATH LD_LIBRARY_PATH
if [[ -z $action && ( ! -r /dev/kfd || ! -w /dev/kfd ) ]]; then
    echo "GPU tests need access to /dev/kfd. Use --build-only on CPU builders." >&2
    exit 1
fi

for sdk in "${modes[@]}"; do
    path=/nonexistent/rocm
    if [[ $sdk == system ]]; then path="$prefix"; fi
    for link in shared stub; do
        flags=("--config=$sdk" "--config=$link" "--repo_env=ROCM_PATH=$path")
        tests=(//examples:gpu_test //examples/rocprim:reduce_test)
        # The hermetic host libraries do not include GPU-specific math kernels.
        if [[ $sdk == system || $link == stub ]]; then
            tests+=(//examples/hipblas:sgemm_test //examples/hipfft:fft_test)
        fi
        echo "=== $sdk / $link ==="
        if [[ $action == --build-only ]]; then
            "${BAZEL:-bazel}" build "${flags[@]}" "${tests[@]}"
        else
            if [[ $link == stub ]]; then
                flags+=("--test_env=ROCM_PATH=$prefix")
            elif [[ $sdk == system ]]; then
                # Bazel's _solib directory contains the DSOs but not their GPU kernels.
                flags+=(
                    "--test_env=ROCBLAS_TENSILE_LIBPATH=${ROCBLAS_TENSILE_LIBPATH:-$prefix/lib/rocblas/library}"
                    "--test_env=HIPBLASLT_TENSILE_LIBPATH=${HIPBLASLT_TENSILE_LIBPATH:-$prefix/lib/hipblaslt/library}"
                )
            fi
            "${BAZEL:-bazel}" test "${flags[@]}" --strategy=TestRunner=local \
                --nocache_test_results --test_output=all "${tests[@]}"
        fi
    done
done
