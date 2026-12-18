#include <hip/hip_runtime_api.h>
#include <hipfft/hipfft.h>

#include <cmath>
#include <complex>
#include <cstdio>

#include "examples/check.h"

int main() {
    constexpr int n = 8;
    const hipfftComplex input[n] = {
        {1, 2}, {-3, 1}, {0, -1}, {2, 0}, {1, -1}, {0, 3}, {-2, -2}, {4, 1},
    };
    hipfftComplex output[n]{};
    hipfftComplex* device = nullptr;
    hipfftHandle plan{};
    if (!CHECK(hipSetDevice(0)) || !CHECK(hipfftPlan1d(&plan, n, HIPFFT_C2C, 1))) return 1;

    bool ok = CHECK(hipMalloc(&device, sizeof(input))) &&
              CHECK(hipMemcpy(device, input, sizeof(input), hipMemcpyHostToDevice)) &&
              CHECK(hipfftExecC2C(plan, device, device, HIPFFT_FORWARD)) &&
              CHECK(hipDeviceSynchronize()) &&
              CHECK(hipMemcpy(output, device, sizeof(output), hipMemcpyDeviceToHost));
    ok = CHECK(hipfftDestroy(plan)) && ok;
    if (device) ok = CHECK(hipFree(device)) && ok;
    if (!ok) return 1;

    // Compare every frequency bin with a direct, unnormalized DFT in double precision.
    const double angle = -2.0 * std::acos(-1.0) / n;
    for (int k = 0; k < n; ++k) {
        std::complex<double> expected{};
        for (int j = 0; j < n; ++j) {
            const std::complex<double> sample(input[j].x, input[j].y);
            expected += sample * std::polar(1.0, angle * j * k);
        }
        const std::complex<double> actual(output[k].x, output[k].y);
        if (!(std::abs(actual - expected) <= 1e-5 * (1.0 + std::abs(expected)))) {
            std::fprintf(stderr, "Bin %d: got (%g, %g), expected (%g, %g)\n", k,
                         actual.real(), actual.imag(), expected.real(), expected.imag());
            return 2;
        }
    }
    std::printf("PASS hipFFT C2C n=%d\n", n);
    return 0;
}
