#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

extern const char backend_soname[];
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void* backend;

static void open_backend(void) {
    const char* roots[] = {getenv("ROCM_PATH"), getenv("HIP_PATH"), "/opt/rocm"};
    for (size_t i = 0; i < sizeof(roots) / sizeof(*roots); ++i) {
        if (!roots[i] || !*roots[i]) continue;
        char path[PATH_MAX];
        int n = snprintf(path, sizeof(path), "%s/lib/%s", roots[i], backend_soname);
        if (n < 0 || (size_t)n >= sizeof(path)) continue;
        backend = dlopen(path, RTLD_NOW | RTLD_LOCAL);
        if (backend) return;
    }
    // The forwarding library has its own SONAME, distinct from the backend.
    backend = dlopen(backend_soname, RTLD_NOW | RTLD_LOCAL);
}

struct binding {
    void* target;
    const char* name;
    void* fallback;
};

static void* lookup(const char* name) {
    pthread_once(&once, open_backend);
    return backend ? dlsym(backend, name) : NULL;
}

// Use the wrapper's exact mangled name. Never pass a libc++ vector to a
// libstdc++ function (or vice versa) when their signatures differ.
void* lookup_cpp_api(void* wrapper) {
    Dl_info info;
    if (!dladdr(wrapper, &info) || !info.dli_sname) return NULL;
    void* target = lookup(info.dli_sname);
    return target == wrapper ? NULL : target;
}

void* resolve_api(struct binding* entry) {
    void* target = lookup(entry->name);
    if (!target) target = entry->fallback;
    // Concurrent first calls may resolve the same function. Publish its address
    // in one aligned store for the indirect jump in dispatch.S.
    __atomic_store_n(&entry->target, target, __ATOMIC_RELEASE);
    return target;
}
