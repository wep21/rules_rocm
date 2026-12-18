#include "value.h"

#if defined(__HIP__) || defined(__HIP_PLATFORM_AMD__)
#error "HIP flags leaked into the CPU-only target"
#endif

int main() {
    return FACTOR * OFFSET == 35 ? 0 : 1;
}
