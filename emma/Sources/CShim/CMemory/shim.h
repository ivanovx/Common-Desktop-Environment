/* The heap of the C library: glibc or, on FreeBSD, jemalloc. */
#include <stddef.h>
#include <stdlib.h>
#if defined(__linux__)
#include <malloc.h>
#elif defined(__FreeBSD__)
#include <malloc_np.h>
#endif

/* At most `count` arenas; jemalloc takes that only from MALLOC_CONF. */
static inline void eds_limit_arenas(int count) {
#if defined(__GLIBC__)
    if (getenv("MALLOC_ARENA_MAX") == NULL) mallopt(M_ARENA_MAX, count);
#else
    (void)count;
#endif
}

/* Gives the free pages back to the system. */
static inline void eds_trim_heap(void) {
#if defined(__GLIBC__)
    malloc_trim(0);
#elif defined(__FreeBSD__)
    /* 4096 is MALLCTL_ARENAS_ALL of jemalloc 5. */
    (void)mallctl("arena.4096.purge", NULL, NULL, NULL, 0);
#endif
}
