#include "compute.h"

#if defined(PRIVATE_VALUE) || defined(BIAS)
#error "private HIP flags leaked into C++"
#endif

int main() {
    return compute() == ANSWER ? 0 : 1;
}
