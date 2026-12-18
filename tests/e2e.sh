#!/usr/bin/env bash
# Build as an unrelated Bzlmod consumer, without the rules repository's .bazelrc.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
case ${1:-hermetic} in
    both) modes=(hermetic system) ;;
    hermetic|system) modes=("$1") ;;
    *) echo "usage: tests/e2e.sh [hermetic|system|both]" >&2; exit 2 ;;
esac
prefix=${ROCM_PATH:-/opt/rocm}
unset HIP_PATH ROCM_HOME ROCM_PATH LD_LIBRARY_PATH
work=$(mktemp -d)
bazel_cmd=("${BAZEL:-bazel}" "--output_base=$work/output")
cleanup() {
    if [[ -d $work/output ]]; then "${bazel_cmd[@]}" shutdown >/dev/null 2>&1 || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/app"
ln -s "$root" "$work/rules_rocm"
cp "$root"/integration/consumer/{BUILD.bazel,MODULE.bazel,*.h,*.cc,*.hip} "$root/.bazelversion" "$work/app/"
cd "$work/app"

# A registered HIP toolchain must not make the SDK mandatory for ordinary C++.
missing=(--@rules_rocm//rocm:mode=system "--repo_env=ROCM_PATH=$work/missing")
"${bazel_cmd[@]}" test "${missing[@]}" --nocache_test_results --test_output=errors //:cpu_test
if "${bazel_cmd[@]}" build "${missing[@]}" --nobuild //:compute >"$work/missing.log" 2>&1; then
    echo "HIP analysis unexpectedly accepted a missing system SDK" >&2
    exit 1
fi
grep -Fq "ROCm system prefix '$work/missing'" "$work/missing.log" || {
    cat "$work/missing.log" >&2
    exit 1
}
echo "PASS missing SDK allows CPU-only C++ and rejects HIP"

for sdk in "${modes[@]}"; do
    path="$work/missing"
    if [[ $sdk == system ]]; then path="$prefix"; fi
    flags=("--@rules_rocm//rocm:mode=$sdk" "--repo_env=ROCM_PATH=$path"
           "--platform_suffix=-$sdk" "--@rules_rocm//rocm:archs=gfx90a,gfx942")
    "${bazel_cmd[@]}" test "${flags[@]}" --nocache_test_results --test_output=errors //:cpp_test //:hip_test
    for link in shared stub; do
        "${bazel_cmd[@]}" build "${flags[@]}" "--@rules_rocm//rocm:link_mode=$link" //:from_objects //:app
        python3 "$root/tools/check_bundle.py" bazel-bin/from_objects gfx942
        python3 "$root/tools/check_bundle.py" bazel-bin/app gfx90a,gfx942
        for exe in bazel-bin/{app,from_objects}; do
            libs=$(readelf -d "$exe")
            if [[ $link == shared ]]; then
                [[ $libs == *'[libamdhip64.so.'* && $libs != *librules_rocm_* ]]
                "$exe"
            else
                [[ $libs == *'[librules_rocm_amdhip64.so]'* && $libs != *'[libamdhip64.so.'* ]]
                if [[ -f $prefix/lib/libamdhip64.so ]]; then ROCM_PATH="$prefix" "$exe"; fi
            fi
        done
        echo "PASS external consumer $sdk / $link"
    done
done

# Only the consumer's root module can configure the SDK, and only once.
echo 'rocm.toolkit()' >> MODULE.bazel
if "${bazel_cmd[@]}" query @amd//:hip_headers >"$work/duplicate.log" 2>&1; then
    echo "A second toolkit tag was unexpectedly accepted" >&2
    exit 1
fi
grep -Fq 'Configure at most one rocm.toolkit' "$work/duplicate.log" || {
    cat "$work/duplicate.log" >&2
    exit 1
}
echo "PASS duplicate toolkit rejected"
