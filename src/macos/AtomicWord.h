// Sequentially consistent operations on a `long` shared between threads, for Swift, which has atomics of its own only
// from macOS 15 (`Synchronization`). They are lock-free on arm64 and x86_64, so a signal handler may use them. The
// `long` must not move while in use: allocate it (`UnsafeMutablePointer<Int>.allocate`), never pass `&` of a Swift
// variable. Used by `NativeCommandTabWrites`.
#pragma once

static inline long AtomicWordAdd(long *word, long delta) {
    return __atomic_add_fetch(word, delta, __ATOMIC_SEQ_CST);
}

static inline long AtomicWordLoad(long *word) {
    return __atomic_load_n(word, __ATOMIC_SEQ_CST);
}

static inline void AtomicWordStore(long *word, long value) {
    __atomic_store_n(word, value, __ATOMIC_SEQ_CST);
}
