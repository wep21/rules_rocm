#include <hip/hip_runtime.h>
#include "examples/add.h"
#include "examples/params.h"

__global__ void add_kernel(const int* a, const int* b, int* out, int n) {
    const int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) out[i] = a[i] + b[i];
}

hipError_t launch_add(const int* a, const int* b, int* out, int n) {
    add_kernel<<<(n + kThreads - 1) / kThreads, kThreads>>>(a, b, out, n);
    return hipGetLastError();
}
