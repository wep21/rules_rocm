#include "examples/add.h"
#include <cstdio>
#include <vector>

#define CHECK(call) do { \
    const hipError_t status = (call); \
    if (status != hipSuccess) { \
        std::fprintf(stderr, "%s failed (%d): %s\n", #call, int(status), hipGetErrorString(status)); \
        return 1; \
    } \
} while (0)

int main() {
    int count = 0;
    CHECK(hipGetDeviceCount(&count));
    if (count < 1) return 1;
    CHECK(hipSetDevice(0));
    hipDeviceProp_t props{};
    CHECK(hipGetDeviceProperties(&props, 0));
    std::printf("GPU %s arch=%s\n", props.name, props.gcnArchName);
    constexpr int n = (1 << 20) + 3;
    constexpr size_t bytes = n * sizeof(int);
    std::vector<int> a(n), b(n), out(n);
    for (int i = 0; i < n; ++i) {
        a[i] = 3 * i - 19;
        b[i] = (i % 97) + 1;
    }
    int *da = nullptr, *db = nullptr, *dc = nullptr;
    CHECK(hipMalloc(reinterpret_cast<void**>(&da), bytes));
    CHECK(hipMalloc(reinterpret_cast<void**>(&db), bytes));
    CHECK(hipMalloc(reinterpret_cast<void**>(&dc), bytes));
    CHECK(hipMemcpy(da, a.data(), bytes, hipMemcpyHostToDevice));
    CHECK(hipMemcpy(db, b.data(), bytes, hipMemcpyHostToDevice));
    CHECK(launch_add(da, db, dc, n));
    CHECK(hipDeviceSynchronize());
    CHECK(hipMemcpy(out.data(), dc, bytes, hipMemcpyDeviceToHost));
    CHECK(hipFree(dc));
    CHECK(hipFree(db));
    CHECK(hipFree(da));
    for (int i = 0; i < n; ++i) {
        if (out[i] != a[i] + b[i]) {
            std::fprintf(stderr, "Mismatch at %d: %d vs %d\n", i, out[i], a[i] + b[i]);
            return 2;
        }
    }
    std::printf("PASS n=%d mismatches=0\n", n);
    return 0;
}
