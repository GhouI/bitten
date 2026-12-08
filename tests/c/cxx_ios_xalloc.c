extern int xalloc(void) __asm__("__ZNSt3__18ios_base6xallocEv");

int main(void) {
    int first = xalloc();
    if (first < 0) return 1;
    for (int i = 1; i < 100; i++) {
        if (xalloc() != first + i) return 2;
    }
    return 0;
}
