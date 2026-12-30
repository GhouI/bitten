/* CFStringTokenizer, over the host's ICU, which macOS uses for it too, and
 * the language a text is most likely in. */
#include <stdbool.h>
#include <string.h>

#include "../hostlib/hostlib.h"
#include "cf_internal.h"

enum { UNIT = 0xffff, WORD = 0, SENTENCE = 1, PARAGRAPH = 2, LINE_BREAK = 3, WORD_BOUNDARY = 4 }; /* kCFStringTokenizerUnit... */
enum { TOKEN_NONE = 0, TOKEN_NORMAL = 1, TOKEN_HAS_NUMBERS = 8, TOKEN_HAS_NON_LETTERS = 16, TOKEN_IS_CJ_WORD = 32 };
enum { UBRK_CHARACTER = 0, UBRK_WORD = 1, UBRK_LINE = 2, UBRK_SENTENCE = 3, UBRK_DONE = -1, NUMBER = 100, LETTER = 200, KANA = 300, STATUS_END = 500 };
enum { NOT_FOUND = -1 };

#define ICU(result, name, params, ...) ({                                                        \
    static result(*fn_) params;                                                                  \
    if (!fn_) fn_ = (result(*) params)dx_host_library_symbol("/usr/lib/libicucore.A.dylib", "_" name); \
    fn_ ? fn_(__VA_ARGS__) : (result)0; })

struct tokenizer {
    struct cf_object base;
    const struct cf_string *string;
    CFRange range, token;
    unsigned long unit;
    CFIndex next;      /* where the next token is looked for, from the range's start */
    uint16_t *text;
    void *breaks;      /* a UBreakIterator; none for paragraphs */
};
static void tokenizer_drop(struct tokenizer *t) {
    if (t->breaks) ICU(int, "ubrk_close", (void *), t->breaks);
    free(t->text);
    if (t->string) d_CFRelease(t->string);
    t->breaks = t->text = NULL;
    t->string = NULL;
}
static void tokenizer_destroy(void *object) { tokenizer_drop(object); }
static const struct cf_ops tokenizer_ops = {.destroy = tokenizer_destroy};
CF_TYPE_ID(CFStringTokenizer, CF_STRING_TOKENIZER);

static void d_CFStringTokenizerSetString(struct tokenizer *t, const struct cf_string *string, CFRange range) {
    if (!t || !string) return;
    d_CFRetain(string);
    tokenizer_drop(t);
    t->string = string;
    if (!cf_range_valid(range, d_CFStringGetLength(string)) || range.length > INT_MAX) range = (CFRange){0, 0};
    t->range = range;
    t->token = (CFRange){NOT_FOUND, 0};
    t->next = 0;
    t->text = malloc((size_t)range.length * 2 + 2);
    if (!t->text) { t->range.length = 0; return; }
    d_CFStringGetCharacters(string, range, t->text);
    if (t->unit == PARAGRAPH) return;
    int error = 0, kind = t->unit == SENTENCE ? UBRK_SENTENCE : t->unit == LINE_BREAK ? UBRK_LINE : UBRK_WORD;
    t->breaks = ICU(void *, "ubrk_open", (int, const char *, const uint16_t *, int, int *), kind, NULL, t->text, (int)range.length, &error);
}
DX_FN(CFStringTokenizerSetString);
static struct tokenizer *d_CFStringTokenizerCreate(const void *allocator, const struct cf_string *string, CFRange range,
                                                   unsigned long options, const void *locale) {
    (void)locale; /* word breaks follow the text's script */
    if (!string || (options & UNIT) > WORD_BOUNDARY) return NULL;
    struct tokenizer *t = cf_alloc(allocator, sizeof *t, CF_STRING_TOKENIZER, &tokenizer_ops);
    if (!t) return NULL;
    t->unit = options & UNIT;
    d_CFStringTokenizerSetString(t, string, range);
    return t;
}
DX_FN(CFStringTokenizerCreate);

static bool line_end(uint16_t c) { return c == '\n' || c == '\r' || c == 0x2029; }
/* The token that begins at or after `from`; its end, or none. */
static unsigned long find(struct tokenizer *t, CFIndex from) {
    if (t->unit == PARAGRAPH && from < t->range.length) {
        CFIndex end = from;
        while (end < t->range.length && !line_end(t->text[end])) end++;
        if (end < t->range.length) end += t->text[end] == '\r' && end + 1 < t->range.length && t->text[end + 1] == '\n' ? 2 : 1;
        t->token = (CFRange){t->range.location + from, end - from};
        t->next = end;
        return TOKEN_NORMAL;
    }
    while (t->breaks && from < t->range.length) {
        int end = ICU(int, "ubrk_following", (void *, int), t->breaks, (int)from);
        if (end == UBRK_DONE) break;
        int status = t->unit == WORD || t->unit == WORD_BOUNDARY ? ICU(int, "ubrk_getRuleStatus", (void *), t->breaks) : LETTER;
        if (t->unit == WORD && status < NUMBER) { from = end; continue; } /* spaces and punctuation are between words */
        t->token = (CFRange){t->range.location + from, end - from};
        t->next = end;
        unsigned long type = TOKEN_NORMAL;
        if (status >= NUMBER && status < LETTER) type |= TOKEN_HAS_NUMBERS | TOKEN_HAS_NON_LETTERS;
        if (status < NUMBER) type |= TOKEN_HAS_NON_LETTERS;
        if (status >= KANA && status < STATUS_END) type |= TOKEN_IS_CJ_WORD;
        return type;
    }
    t->token = (CFRange){NOT_FOUND, 0};
    t->next = t->range.length;
    return TOKEN_NONE;
}
static unsigned long d_CFStringTokenizerAdvanceToNextToken(struct tokenizer *t) { return t ? find(t, t->next) : TOKEN_NONE; }
DX_FN(CFStringTokenizerAdvanceToNextToken);
static CFRange d_CFStringTokenizerGetCurrentTokenRange(const struct tokenizer *t) { return t ? t->token : (CFRange){NOT_FOUND, 0}; }
DX_FN(CFStringTokenizerGetCurrentTokenRange);
/* The token that holds the character at an index. */
static unsigned long d_CFStringTokenizerGoToTokenAtIndex(struct tokenizer *t, CFIndex index) {
    if (!t) return TOKEN_NONE;
    CFIndex at = index - t->range.location, start = 0;
    if (at < 0 || at >= t->range.length) return find(t, t->range.length);
    if (t->unit == PARAGRAPH)
        for (start = at; start > 0 && (!line_end(t->text[start - 1]) || (t->text[start - 1] == '\r' && t->text[start] == '\n'));) start--;
    else if (t->breaks) start = ICU(int, "ubrk_preceding", (void *, int), t->breaks, (int)at + 1);
    unsigned long type = find(t, start < 0 ? 0 : start);
    if (type && t->token.location > index) return find(t, t->range.length); /* it is between two words */
    return type;
}
DX_FN(CFStringTokenizerGoToTokenAtIndex);

/* The script a character belongs to, as ISO 15924 writes it. */
static Boolean bitten_script_code(uint32_t character, char code[5]) {
    int error = 0;
    int script = ICU(int, "uscript_getScript", (int32_t, int *), (int32_t)character, &error);
    const char *name = error > 0 ? NULL : ICU(const char *, "uscript_getShortName", (int), script);
    if (!name || strlen(name) != 4) return 0;
    memcpy(code, name, 5);
    return 1;
}
DX_EXPORT("_bitten_script_code", bitten_script_code);

/* ---- languages ----
 * A script that one language is written in decides by itself. Languages in
 * Latin letters are told apart by their commonest short words, and only when
 * one is well ahead. */
static const struct { uint16_t first, last; const char *language; } scripts[] = {
    {0x0370, 0x03ff, "el"}, {0x0400, 0x052f, "ru"}, {0x0530, 0x058f, "hy"}, {0x0590, 0x05ff, "he"}, {0x0600, 0x06ff, "ar"},
    {0x0900, 0x097f, "hi"}, {0x0980, 0x09ff, "bn"}, {0x0a00, 0x0a7f, "pa"}, {0x0a80, 0x0aff, "gu"}, {0x0b80, 0x0bff, "ta"},
    {0x0c00, 0x0c7f, "te"}, {0x0c80, 0x0cff, "kn"}, {0x0d00, 0x0d7f, "ml"}, {0x0e00, 0x0e7f, "th"}, {0x10a0, 0x10ff, "ka"},
    {0x3040, 0x30ff, "ja"}, {0x4e00, 0x9fff, "zh-Hans"}, {0xac00, 0xd7a3, "ko"},
};
enum { SCRIPTS = sizeof scripts / sizeof *scripts, JAPANESE = SCRIPTS - 3, CHINESE = SCRIPTS - 2 };
static const struct { const char *language, *words; } common[] = {
    {"en", " the and of to is that it was for with are this have not you "},
    {"fr", " le la les des et est un une que pour dans pas qui sur vous "},
    {"de", " der die das und ist nicht ein eine zu mit den von auf ich sie "},
    {"es", " el la los las que y es en un una por con para no del "},
    {"it", " il la che di e un una per non sono con del della gli \xc3\xa8 "},
    {"pt", " o a os as que e um uma para com n\xc3\xa3o do da em \xc3\xa9 "},
    {"nl", " de het een en van is dat niet op te zijn voor met ik je "},
    {"sv", " och att det som en \xc3\xa4r p\xc3\xa5 av f\xc3\xb6r med inte den ett jag du "},
};
enum { LANGUAGES = sizeof common / sizeof *common, SAMPLE = 2048 };

static struct cf_string *d_CFStringTokenizerCopyBestStringLanguage(const struct cf_string *string, CFRange range) {
    if (!string || !cf_range_valid(range, d_CFStringGetLength(string))) return NULL;
    if (range.length > SAMPLE) range.length = SAMPLE;
    uint16_t text[SAMPLE + 1];
    d_CFStringGetCharacters(string, range, text);
    text[range.length] = ' ';
    int of_script[SCRIPTS] = {0}, latin = 0, score[LANGUAGES] = {0}, best = 0;
    char word[34] = " ";
    size_t length = 1;
    for (CFIndex i = 0; i <= range.length; i++) {
        uint16_t c = text[i];
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (c >= 0xc0 && c <= 0xde && c != 0xd7) c += 0x20;
        bool letter = (c >= 'a' && c <= 'z') || (c >= 0xdf && c <= 0x24f && c != 0xf7);
        latin += letter;
        for (int s = 0; s < SCRIPTS; s++) of_script[s] += c >= scripts[s].first && c <= scripts[s].last;
        if (letter) {
            if (length < 30) {
                if (c < 0x80) word[length++] = (char)c;
                else { word[length++] = (char)(0xc0 | c >> 6); word[length++] = (char)(0x80 | (c & 0x3f)); }
            }
            continue;
        }
        if (length > 1) {
            word[length] = ' ';
            word[length + 1] = 0;
            for (int l = 0; l < LANGUAGES; l++) score[l] += strstr(common[l].words, word) != NULL;
        }
        length = 1;
    }
    for (int s = 1; s < SCRIPTS; s++) if (of_script[s] > of_script[best]) best = s;
    if (of_script[best] && of_script[best] * 2 >= latin) {
        if (best == CHINESE && of_script[JAPANESE]) best = JAPANESE; /* which has Chinese characters among its own */
        return d_CFStringCreateWithCString(NULL, scripts[best].language, CF_UTF8);
    }
    int second = 0;
    best = 0;
    for (int l = 1; l < LANGUAGES; l++) if (score[l] > score[best]) best = l;
    for (int l = 0; l < LANGUAGES; l++) if (l != best && score[l] > second) second = score[l];
    return score[best] >= 2 && score[best] > second ? d_CFStringCreateWithCString(NULL, common[best].language, CF_UTF8) : NULL;
}
DX_FN(CFStringTokenizerCopyBestStringLanguage);

/* ---- hyphenation: macOS has dictionaries for a few languages, bitten none ---- */
static Boolean d_CFStringIsHyphenationAvailableForLocale(const void *locale) { (void)locale; return 0; }
DX_FN(CFStringIsHyphenationAvailableForLocale);
static CFIndex d_CFStringGetHyphenationLocationBeforeIndex(const struct cf_string *string, CFIndex location, CFRange limit,
                                                           unsigned long options, const void *locale, uint32_t *character) {
    (void)string; (void)location; (void)limit; (void)options; (void)locale; (void)character;
    return NOT_FOUND;
}
DX_FN(CFStringGetHyphenationLocationBeforeIndex);

/* ---- one character as a reader sees it ---- */

/* The kinds are grapheme, composed, cursor movement and backward deletion;
 * all but the composed one end where Unicode's grapheme clusters do. The text
 * near the index is enough to tell. */
static CFRange d_CFStringGetRangeOfCharacterClusterAtIndex(const struct cf_string *s, CFIndex index, CFIndex kind) {
    enum { COMPOSED = 2, NEAR = 512 };
    s = CF_STR(s);
    CFIndex n = d_CFStringGetLength(s);
    if (!s || index < 0 || index >= n) return (CFRange){NOT_FOUND, 0};
    CFIndex from = index > NEAR ? index - NEAR : 0, count = (n - index > NEAR ? index + NEAR : n) - from;
    uint16_t text[2 * NEAR];
    d_CFStringGetCharacters(s, (CFRange){from, count}, text);
    int error = 0, start = UBRK_DONE, end = UBRK_DONE;
    void *breaks = kind == COMPOSED ? NULL
        : ICU(void *, "ubrk_open", (int, const char *, const uint16_t *, int, int *), UBRK_CHARACTER, NULL, text, (int)count, &error);
    if (breaks) {
        end = ICU(int, "ubrk_following", (void *, int), breaks, (int)(index - from));
        if (end != UBRK_DONE) start = ICU(int, "ubrk_preceding", (void *, int), breaks, end);
        ICU(int, "ubrk_close", (void *), breaks);
    }
    return start == UBRK_DONE ? d_CFStringGetRangeOfComposedCharactersAtIndex(s, index) : (CFRange){from + start, end - start};
}
DX_FN(CFStringGetRangeOfCharacterClusterAtIndex);
