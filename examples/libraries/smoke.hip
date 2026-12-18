#include <hip/hip_runtime.h>
#include <hipblas/hipblas.h>
#include <cstdio>
#include <cstring>

__global__ void scale(float* v) { v[threadIdx.x] *= 2; }

int main(int argc, char** argv) {
    int ver = -1, blas = -1;
    auto h = hipRuntimeGetVersion(&ver);
    auto b = hipblasGetProperty(HIPBLAS_MAJOR_VERSION, &blas);
    std::printf("HIP %d (%d), hipBLAS %d (%d)\n", ver, int(h), blas, int(b));
    if (argc == 2 && std::strcmp(argv[1], "--missing") == 0) {
        int devices = -1;
        return !(h == hipErrorNoDevice && b == HIPBLAS_STATUS_NOT_SUPPORTED &&
                 hipGetDeviceCount(&devices) == hipErrorNoDevice && devices == 0);
    }
    return !(h == hipSuccess && ver > 0 && b == HIPBLAS_STATUS_SUCCESS && blas > 0);
}
