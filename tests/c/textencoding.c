// The Text Encoding Converter, the locale string call, extended access
// lists (no file has one) and alarm.
#include <darwin.h>

typedef unsigned int TextEncoding;
extern TextEncoding CreateTextEncoding(TextEncoding base, TextEncoding variant, TextEncoding format);
extern int TECCreateConverter(void **, TextEncoding in, TextEncoding out), TECDisposeConverter(void *);
extern int TECConvertText(void *, const void *in, long len, long *read, void *out, long room, long *written);
extern int LocaleRefGetPartString(void *, unsigned mask, long room, char *out);
extern void *acl_get_file(const char *, int);
extern int acl_set_file(const char *, int, void *), acl_free(void *);
extern unsigned alarm(unsigned);
extern int *__error(void);

int main(int argc, char **argv) {
    TextEncoding utf8 = CreateTextEncoding(0x100, 0, 2), utf16 = CreateTextEncoding(0x100, 0, 0);
    if (utf8 != 0x08000100 || utf16 != 0x100) return 1;
    void *c = 0;
    if (TECCreateConverter(&c, utf16, utf8) != 0 || !c) return 2;
    unsigned short in[] = {'h', 0xe9, 0x4e2d};
    char out[32];
    long read = 0, wrote = 0;
    if (TECConvertText(c, in, sizeof in, &read, out, sizeof out, &wrote) != 0) return 3;
    if (read != 6 || wrote != 6 || memcmp(out, "h\xc3\xa9\xe4\xb8\xad", 6)) return 4;
    if (TECConvertText(c, in, sizeof in, &read, out, 3, &wrote) != -8785 || read || wrote) return 5; /* no room */
    if (TECDisposeConverter(c) != 0) return 6;
    if (TECCreateConverter(&c, utf8, utf16) != 0) return 7;
    if (TECConvertText(c, "ab\xc3", 3, &read, out, sizeof out, &wrote) != -8753 || read != 2 || wrote != 4) return 8;
    if (TECConvertText(c, "ab\xff", 3, &read, out, sizeof out, &wrote) != -8739 || read != 2 || wrote != 4) return 17; /* no character */
    if (TECConvertText(c, "\xe4\xb8", 2, &read, out, sizeof out, &wrote) != -8753 || read || wrote) return 18;
    TECDisposeConverter(c);
    if (TECCreateConverter(&c, 0xeeee, utf8) != -8749 || c) return 9;

    char lang[32] = "x";
    if (LocaleRefGetPartString(0, 1 | 1 << 3, sizeof lang, lang) != 0 || !strcmp(lang, "x")) return 10;
    if (strlen(lang) > 1 && LocaleRefGetPartString(0, 1, 1, lang) != -30001) return 11;

    if (acl_get_file("/", 0x100) || *__error() != 2) return 12;  /* ENOENT: no list */
    if (acl_get_file("/", 0) || *__error() != 22) return 13;     /* EINVAL: not a macOS kind */
    if (acl_set_file("/", 0x100, 0) != -1 || *__error() != 45) return 14; /* ENOTSUP */

    if (alarm(100) != 0) return 15;
    unsigned left = alarm(0);
    if (left < 99 || left > 100) return 16;
    printf("ok\n");
    return 0;
}
