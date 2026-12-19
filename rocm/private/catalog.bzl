"""Disjoint extraction groups. Public targets always pass through @rocm."""
GROUPS = {
    "core": ["base", "runtime-dev", "runtime", "sysdeps"],
    "llvm": ["llvm"],
    "blas": ["blas-dev", "blas-host", "hipblas-common-dev", "solver-dev", "solver-host", "profiler-base"],
    "sparse": ["math-common", "sparse-dev", "sparse-host"],
    "fft": ["fft-dev", "fft-host"],
    "dnn": ["dnn-dev", "dnn-host"],
    "ccl": ["ccl-dev"],
    "rand": ["rand-dev"],
    "smi": ["amdsmi"],
}
TARGETS = {
    "core": ["hip_runtime", "amdhip64", "hip", "hip_headers", "rocm_core_headers", "hiprtc", "sdk_toolchain"],
    "llvm": ["device_libs", "bitcode", "clang", "compiler_files", "hip_sdk"],
    "blas": ["hipblas", "hipblaslt", "rocblas", "rocsolver", "hipsolver", "hipblas_common", "roctx64", "roctx_headers"],
    "sparse": ["hipsparse", "rocsparse", "host_math"],
    "fft": ["hipfft", "rocfft"],
    "dnn": ["miopen"],
    "ccl": ["hipcub", "rocprim", "rocthrust"],
    "rand": ["hiprand_headers", "rocrand_headers"],
    "smi": ["amd_smi_headers"],
}
