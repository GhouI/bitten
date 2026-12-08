// Compiled as Mach-O so the fixtures contain real Clang Itanium RTTI.
struct Base { virtual void sentinel() {} };
struct Only : Base { int a = 1; };
struct Left : Base {};
struct Right : Base {};
struct Multiple : Left, Right {};
struct VA : virtual Base {};
struct VB : virtual Base {};
struct Diamond : VA, VB {};
struct Private : private Base {
    Base *base() { return this; }
};
struct Other { virtual void sentinel() {} };
struct PublicOther : Private, Other {};
struct AmbiguousLeft : VA {};
struct AmbiguousRight : VA {};
struct Ambiguous : AmbiguousLeft, AmbiguousRight {};

__attribute__((noinline)) static Only *as_only(Base *b) { return dynamic_cast<Only *>(b); }
__attribute__((noinline)) static Right *as_right(Base *b) { return dynamic_cast<Right *>(b); }
__attribute__((noinline)) static Diamond *as_diamond(Base *b) { return dynamic_cast<Diamond *>(b); }
__attribute__((noinline)) static VB *as_vb(VA *a) { return dynamic_cast<VB *>(a); }
__attribute__((noinline)) static Other *as_other(Base *b) { return dynamic_cast<Other *>(b); }
__attribute__((noinline)) static VA *as_va(Base *b) { return dynamic_cast<VA *>(b); }

extern "C" int main() {
    Only single;
    Base base;
    if (as_only(&single) != &single || as_only(&base) || as_only(nullptr)) return 1;
    Multiple multi;
    Base *left = static_cast<Left *>(&multi);
    if (as_right(left) != static_cast<Right *>(&multi)) return 2;
    Diamond diamond;
    if (as_diamond(&diamond) != &diamond || as_vb(&diamond) != static_cast<VB *>(&diamond)) return 3;
    PublicOther private_source;
    if (as_other(private_source.base())) return 4;
    Ambiguous ambiguous;
    if (as_va(&ambiguous)) return 5;
    return 0;
}
