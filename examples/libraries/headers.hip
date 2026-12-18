#include <hip/hip_runtime.h>
#include <rocm-core/rocm_version.h>
#include <amd_smi/amdsmi.h>
#include <hip/hiprtc.h>
#include <roctracer/roctx.h>
#include <hipblas/hipblas.h>
#include <hipblaslt/hipblaslt.h>
#include <hipsolver/hipsolver.h>
#include <hipsparse/hipsparse.h>
#include <hipfft/hipfft.h>
#include <miopen/miopen.h>
#include <rocblas/rocblas.h>
#include <rocsolver/rocsolver.h>
#include <hiprand/hiprand_kernel.h>
#include <hipcub/hipcub.hpp>
#include <rocprim/rocprim.hpp>
#include <thrust/device_vector.h>
static_assert(ROCM_VERSION_MAJOR*10000 + ROCM_VERSION_MINOR*100 + ROCM_VERSION_PATCH == 100200);
static_assert(HIP_VERSION_MAJOR*100 + HIP_VERSION_MINOR == 717);
__global__ void add(int *x) { x[threadIdx.x] += 1; }
