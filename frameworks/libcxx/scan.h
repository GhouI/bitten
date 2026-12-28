/* Matching stream input against a list of words (true/false, month names). */
#ifndef BITTEN_LIBCXX_SCAN_H
#define BITTEN_LIBCXX_SCAN_H
#include "ios.h"

namespace std {
inline namespace __1 {
/* Reads the longest of the words [kb, ke) and returns its index, or
 * ke - kb and failbit. */
template <class I, class S, class C>
ptrdiff_t scan_word(I &b, I e, const S *kb, const S *ke, const ctype<C> &ct, ios_base::iostate &err, bool any_case) {
    ptrdiff_t n = ke - kb, matched = n;
    string alive((size_t)n, 1);
    size_t at = 0;
    for (ptrdiff_t i = 0; i < n; i++)
        if (kb[i].empty()) {
            alive[(size_t)i] = 0;
            matched = i;
        }
    for (; !(b == e); at++) {
        C c = *b;
        if (any_case) c = ct.toupper(c);
        bool consumed = false;
        ptrdiff_t complete = n;
        for (ptrdiff_t i = 0; i < n; i++) {
            if (!alive[(size_t)i]) continue;
            C want = kb[i][at];
            if ((any_case ? ct.toupper(want) : want) != c) {
                alive[(size_t)i] = 0;
                continue;
            }
            consumed = true;
            if (kb[i].size() == at + 1) {
                alive[(size_t)i] = 0;
                if (complete == n) complete = i;
            }
        }
        if (!consumed) break;
        ++b;
        matched = complete; /* a longer word that fails later is a mismatch */
    }
    if (b == e) err |= ios_base::eofbit;
    if (matched == n) err |= ios_base::failbit;
    return matched;
}
} // namespace __1
} // namespace std
#endif
