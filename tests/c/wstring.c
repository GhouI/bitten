/* Test ordinary libc++ x86-64 wide string calls without host C++ headers. */
#include "darwin.h"

typedef __WCHAR_TYPE__ Wide;
typedef union {
    struct { uint64_t capacity, size; Wide *data; } l;
    struct { uint8_t size_tag; Wide data[5]; } s;
} String;

#define WSTRING "__ZNSt3__112basic_stringIwNS_11char_traitsIwEENS_9allocatorIwEEE"
String *assign(String *, const Wide *) __asm__(WSTRING "6assignEPKw");
String *assign_n(String *, const Wide *, size_t) __asm__(WSTRING "6assignEPKwm");
String *assign_string(String *, const String *) __asm__(WSTRING "aSERKS5_");
void copy(String *, const String *) __asm__(WSTRING "C1ERKS5_");
void destroy(String *) __asm__(WSTRING "D1Ev");
String *append(String *, const Wide *) __asm__(WSTRING "6appendEPKw");
String *append_n(String *, const Wide *, size_t) __asm__(WSTRING "6appendEPKwm");
void push_back(String *, Wide) __asm__(WSTRING "9push_backEw");

int main(void) {
    String original = {0}, clone;
    CHECK(assign(&original, L"chat") == &original);
    CHECK(original.s.size_tag == 8 && original.s.data[4] == 0);
    CHECK(assign(&original, L"Audacity") == &original);
    CHECK((original.l.capacity & 1) && original.l.size == 8 && original.l.data[8] == 0);
    CHECK(!memcmp(original.l.data, L"Audacity", sizeof L"Audacity"));
    copy(&clone, &original);
    CHECK(clone.l.data != original.l.data && clone.l.size == 8);
    CHECK(!memcmp(original.l.data, clone.l.data, sizeof L"Audacity"));
    CHECK(assign_n(&original, original.l.data + 3, 5) == &original);
    CHECK(original.l.size == 5 && !memcmp(original.l.data, L"acity", sizeof L"acity"));
    CHECK(assign_string(&clone, &clone) == &clone && clone.l.size == 8);
    assign_string(&clone, &original);
    CHECK(clone.l.size == 5 && !memcmp(clone.l.data, L"acity", sizeof L"acity"));
    CHECK(append(&clone, L" 4") == &clone && clone.l.size == 7);
    CHECK(append_n(&clone, clone.l.data, 7) == &clone && clone.l.size == 14);
    CHECK(!memcmp(clone.l.data, L"acity 4acity 4", sizeof L"acity 4acity 4"));
    push_back(&clone, L'!');
    CHECK(clone.l.size == 15 && clone.l.data[14] == L'!' && clone.l.data[15] == 0);
    destroy(&clone);
    destroy(&original);
    puts("libc++ wide string ok");
    return 0;
}
