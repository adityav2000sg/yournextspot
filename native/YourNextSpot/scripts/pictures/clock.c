// The phone's clock, moved to the moment in CHILI_CLOCK (seconds since 1970) and running on from there. Loaded into the app
// by picture-check only, so "Last went Sunday" and "3 days ago" read the same in every picture. Nothing in the app knows.
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>

static time_t shift;
__attribute__((constructor)) static void start(void) {
    const char *at = getenv("CHILI_CLOCK");
    if (at) shift = (time_t)atoll(at) - time(NULL);
}
static int moved_clock_gettime(clockid_t id, struct timespec *t) {
    int r = clock_gettime(id, t);
    if (r == 0 && id == CLOCK_REALTIME) t->tv_sec += shift;
    return r;
}
static int moved_gettimeofday(struct timeval *t, void *z) {
    int r = gettimeofday(t, z);
    if (r == 0 && t) t->tv_sec += shift;
    return r;
}
static time_t moved_time(time_t *t) {
    time_t n = time(NULL) + shift;
    if (t) *t = n;
    return n;
}
#define SWAP(new, old) __attribute__((used, section("__DATA,__interpose"))) static struct { const void *n, *o; } swap_##old = { (const void *)new, (const void *)old };
SWAP(moved_clock_gettime, clock_gettime)
SWAP(moved_gettimeofday, gettimeofday)
SWAP(moved_time, time)
