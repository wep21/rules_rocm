#include "compute.h"
#include "value.h"

#ifndef __HIP__
#error "expected HIP compilation"
#endif

int compute() {
    static_assert(OFFSET + BIAS == PRIVATE_VALUE);
    return FACTOR * PRIVATE_VALUE;
}
