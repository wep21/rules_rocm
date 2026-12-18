#!/usr/bin/env bash
# Each error path must give a specific diagnostic instead of trying another SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
bazel_cmd=${BAZEL:-bazel}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
expect_failure() {
    local msg="$1"
    shift
    if "$bazel_cmd" build --nobuild "$@" //examples:vector_add >"$work/log" 2>&1; then
        echo "Unexpected success with $*" >&2
        exit 1
    fi
    grep -Fq "$msg" "$work/log" || { cat "$work/log" >&2; exit 1; }
    echo "PASS rejected $*"
}
expect_failure "ROCm system prefix" --config=system --repo_env=ROCM_PATH="$work/missing"
expect_failure "Incomplete ROCm SDK" --config=system --repo_env=ROCM_PATH="$work"
expect_failure "Expected an explicit AMD GPU target" --config=hermetic --//rocm:archs=native
expect_failure "Invalid or duplicate feature" --config=hermetic --//rocm:archs=gfx942:xnack+:xnack-
