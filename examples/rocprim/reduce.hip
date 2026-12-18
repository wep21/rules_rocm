#include "examples/check.h"
#include <hip/hip_runtime.h>
#include <rocprim/device/device_reduce.hpp>
#include <cstdio>
#include <numeric>
#include <vector>

int main() {
    constexpr int n = (1 << 16) + 3;
    std::vector<int> values(n);
    for (int i = 0; i < n; ++i) values[i] = i % 23 - 7;
    const int expected = std::accumulate(values.begin(), values.end(), 0);

    // Reserve the element after the input for the device result.
    int* input = nullptr;
    if (!CHECK(hipSetDevice(0)) || !CHECK(hipMalloc(&input, (n + 1) * sizeof(int)))) return 1;
    int* output = input + n;
    int sum = 0;
    void* storage = nullptr;
    size_t bytes = 0;
    // With null temporary storage rocPRIM only reports the workspace size.
    bool ok = CHECK(rocprim::reduce(nullptr, bytes, input, output, n)) &&
              CHECK(hipMalloc(&storage, bytes)) &&
              CHECK(hipMemcpy(input, values.data(), n * sizeof(int), hipMemcpyHostToDevice)) &&
              CHECK(rocprim::reduce(storage, bytes, input, output, n)) &&
              CHECK(hipDeviceSynchronize()) &&
              CHECK(hipMemcpy(&sum, output, sizeof(sum), hipMemcpyDeviceToHost));
    if (storage) ok = CHECK(hipFree(storage)) && ok;
    ok = CHECK(hipFree(input)) && ok;
    if (!ok) return 1;

    if (sum != expected) {
        std::fprintf(stderr, "Sum: got %d, expected %d\n", sum, expected);
        return 2;
    }
    std::printf("PASS rocPRIM reduce n=%d sum=%d\n", n, sum);
    return 0;
}
