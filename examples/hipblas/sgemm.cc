#include "examples/check.h"
#include <hip/hip_runtime_api.h>
#include <hipblas/hipblas.h>
#include <cstdio>

int main() {
    // Column-major A (2 x 3) and B (3 x 4). Small integers are exact in float.
    constexpr int m = 2, n = 4, k = 3;
    const float a[m * k] = {1, -2, 3, 0, -1, 4};
    const float b[k * n] = {1, 2, 3, -1, 0, 2, 2, -3, 1, 4, 1, -2};
    float c[m * n] = {};
    const float alpha = 1, beta = 0;

    hipblasHandle_t handle = nullptr;
    if (!CHECK(hipSetDevice(0)) || !CHECK(hipblasCreate(&handle))) return 1;
    float *da = nullptr, *db = nullptr, *dc = nullptr;
    bool ok = CHECK(hipMalloc(&da, sizeof(a))) &&
              CHECK(hipMalloc(&db, sizeof(b))) &&
              CHECK(hipMalloc(&dc, sizeof(c))) &&
              CHECK(hipMemcpy(da, a, sizeof(a), hipMemcpyHostToDevice)) &&
              CHECK(hipMemcpy(db, b, sizeof(b), hipMemcpyHostToDevice)) &&
              CHECK(hipblasSgemm(handle, HIPBLAS_OP_N, HIPBLAS_OP_N, m, n, k,
                                 &alpha, da, m, db, k, &beta, dc, m)) &&
              CHECK(hipDeviceSynchronize()) &&
              CHECK(hipMemcpy(c, dc, sizeof(c), hipMemcpyDeviceToHost));
    if (dc) ok = CHECK(hipFree(dc)) && ok;
    if (db) ok = CHECK(hipFree(db)) && ok;
    if (da) ok = CHECK(hipFree(da)) && ok;
    ok = CHECK(hipblasDestroy(handle)) && ok;
    if (!ok) return 1;

    for (int col = 0; col < n; ++col) {
        for (int row = 0; row < m; ++row) {
            float expected = 0;
            for (int i = 0; i < k; ++i) expected += a[row + i * m] * b[i + col * k];
            const float actual = c[row + col * m];
            if (actual != expected) {
                std::fprintf(stderr, "C(%d,%d): got %g, expected %g\n", row, col, actual, expected);
                return 2;
            }
        }
    }
    std::printf("PASS hipBLAS SGEMM m=%d n=%d k=%d\n", m, n, k);
    return 0;
}
