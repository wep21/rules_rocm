#!/usr/bin/env bash
# Use one application BUILD for every SDK/linkage combination. No GPU needed.
set -euo pipefail
cd "$(dirname "$0")/.."
bazel_cmd=${BAZEL:-bazel}
prefix=${ROCM_PATH:-/opt/rocm}
unset HIP_PATH ROCM_HOME ROCM_PATH LD_LIBRARY_PATH
case "${1:-both}" in
  both) sdks=(hermetic system) ;;
  hermetic|system) sdks=("$1") ;;
  *) echo "usage: tests/matrix.sh [both|hermetic|system]" >&2; exit 2 ;;
esac
for sdk in "${sdks[@]}"; do
    root=/nonexistent/rocm
    if [[ $sdk == system ]]; then root="$prefix"; fi
    for link in shared stub; do
        echo "=== $sdk / $link ==="
        "$bazel_cmd" build "--config=$sdk" "--config=$link" "--repo_env=ROCM_PATH=$root" \
            //examples:vector_add //examples/libraries:{headers,smoke,versions,all_libraries}
        d=bazel-bin/examples/libraries
        python3 tools/check_bundle.py bazel-bin/examples/vector_add gfx942
        python3 tools/check_bundle.py "$d/smoke" gfx942
        for app in smoke versions all_libraries; do
            exe="$d/$app"
            libs=$(readelf -d "$exe" | grep NEEDED)
            if [[ $link == shared ]]; then
                [[ "$libs" != *librules_rocm_* ]]
                "$exe"
            else
                [[ "$libs" == *librules_rocm_hipblas.so* ]]
                if grep -Eq '\[lib(hipblas|amdhip64|rocblas|hipfft|MIOpen)\.so' <<<"$libs"; then
                    echo "stub binary leaked a direct dependency" >&2; exit 1
                fi
                if [[ ${CHECK_MISSING:-0} == 1 ]]; then "$exe" --missing; fi
                if [[ -f "$prefix/lib/libhipblas.so" ]]; then
                    ROCM_PATH="$prefix" "$exe"
                elif [[ ${CHECK_MISSING:-0} != 1 ]]; then
                    echo "Set ROCM_PATH to validate forwarding or CHECK_MISSING=1 on an SDK-free host" >&2
                    exit 1
                fi
            fi
        done
    done
done
