// Compiled as Mach-O with Darwin clang++ so fixtures contain real Itanium RTTI
// and compiler-generated __dynamic_cast calls across inheritance patterns.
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

// Downcast to a private base of the complete object succeeds when src is a
// public base of dst (C++ [expr.dynamic.cast]).
struct Mid : public Base {};
struct HiddenMid : private Mid {
    Base *get_base() { return static_cast<Mid *>(this); }
    Mid *get_mid() { return this; }
};

// Diamond virtual base with one public arm and one private arm: accessible!
struct PrivV : private virtual Base {};
struct MixedDiamond : public VA, public PrivV {};

// Ambiguous crosscast when one base is private and one is public.
struct PrivOther : private Other {};
struct PubOther : public Other {};
struct AmbigOther : public Base, public PrivOther, public PubOther {};

// Multiple distinct Base subobjects where only one is inside Left.
struct DirectBase : public Base {};
struct DupBase : public Left, public DirectBase {
    Base *left_base() { return static_cast<Left *>(this); }
    Base *direct_base() { return static_cast<DirectBase *>(this); }
};

extern "C" const void *__dynamic_cast(const void *, const void *, const void *, long);

__attribute__((noinline)) static Only *as_only(Base *b) { return dynamic_cast<Only *>(b); }
__attribute__((noinline)) static Right *as_right(Base *b) { return dynamic_cast<Right *>(b); }
__attribute__((noinline)) static Diamond *as_diamond(Base *b) { return dynamic_cast<Diamond *>(b); }
__attribute__((noinline)) static VB *as_vb(VA *a) { return dynamic_cast<VB *>(a); }
__attribute__((noinline)) static Other *as_other(Base *b) { return dynamic_cast<Other *>(b); }
__attribute__((noinline)) static VA *as_va(Base *b) { return dynamic_cast<VA *>(b); }
__attribute__((noinline)) static Mid *as_mid(Base *b) { return dynamic_cast<Mid *>(b); }
__attribute__((noinline)) static Base *as_base_from_va(VA *a) { return dynamic_cast<Base *>(a); }
__attribute__((noinline)) static Base *as_base_from_mixed(MixedDiamond *m) { return dynamic_cast<Base *>(m); }
__attribute__((noinline)) static MixedDiamond *as_mixed(Base *b) { return dynamic_cast<MixedDiamond *>(b); }
__attribute__((noinline)) static Left *as_left(Base *b) { return dynamic_cast<Left *>(b); }
__attribute__((noinline)) static DupBase *as_dup(Base *b) { return dynamic_cast<DupBase *>(b); }

extern "C" int main() {
    Only single;
    Base base;
    if (as_only(&single) != &single || as_only(&base) || as_only(nullptr)) return 1;

    Multiple multi;
    Base *left = static_cast<Left *>(&multi);
    if (as_right(left) != static_cast<Right *>(&multi)) return 2;

    Diamond diamond;
    if (as_diamond(&diamond) != &diamond || as_vb(&diamond) != static_cast<VB *>(&diamond)) return 3;
    if (as_base_from_va(&diamond) != static_cast<Base *>(&diamond)) return 4;

    PublicOther private_source;
    if (as_other(private_source.base())) return 5;

    Ambiguous ambiguous;
    if (as_va(&ambiguous)) return 6;

    HiddenMid hidden_mid;
    if (as_mid(hidden_mid.get_base()) != hidden_mid.get_mid()) return 7;

    MixedDiamond mixed;
    Base *mb = as_base_from_mixed(&mixed);
    if (mb != static_cast<Base *>(static_cast<VA *>(&mixed))) return 8;
    if (as_mixed(mb) != &mixed) return 9;

    AmbigOther ambig_other;
    if (as_other(static_cast<Base *>(&ambig_other))) return 10;

    DupBase dup;
    if (as_left(dup.left_base()) != static_cast<Left *>(&dup)) return 11;
    if (as_left(dup.direct_base()) != static_cast<Left *>(&dup)) return 12;
    if (as_dup(dup.left_base()) != &dup) return 13;
    if (as_dup(dup.direct_base()) != &dup) return 14;

    // Direct __dynamic_cast calls verifying nullptr and src2dst_offset hints (-1, -2, -3, >=0).
    Right right_obj;
    const void *base_ti = (*reinterpret_cast<const void *const *const *>(&base))[-1];
    const void *only_ti = (*reinterpret_cast<const void *const *const *>(&single))[-1];
    const void *right_ti = (*reinterpret_cast<const void *const *const *>(&right_obj))[-1];
    const void *dup_ti = (*reinterpret_cast<const void *const *const *>(&dup))[-1];
    if (__dynamic_cast(nullptr, base_ti, only_ti, 0) != nullptr) return 15;
    if (__dynamic_cast(static_cast<Base *>(&single), base_ti, only_ti, 0) != &single) return 16;
    if (__dynamic_cast(static_cast<Base *>(&single), base_ti, only_ti, -1) != &single) return 17;
    if (__dynamic_cast(left, base_ti, right_ti, -2) != static_cast<Right *>(&multi)) return 18;
    if (__dynamic_cast(dup.left_base(), base_ti, dup_ti, -3) != &dup) return 19;

    return 0;
}
