/* NSNumberFormatter: numbers as text in a locale's style and back.
 *
 * The styles: plain digits, decimal (grouped), currency (and its ISO code,
 * plural and accounting forms), percent, scientific, and English spelled
 * out and ordinal. Values are rounded on their shortest decimal digits (the
 * ones Swift prints), so 0.125 rounds as 0.125, not as the binary value
 * just under it. Locales come from a small table: the separators, currency
 * and where the currency sign and percent sign go for common ones. */

#import "FoundationInternal.h"
#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Each locale's separators, minus sign and percent and currency patterns
 * (generated from CLDR by tools/gen-number-locales.py). */
#include "NSNumberLocales.h"

typedef struct {
    const char *region, *code, *symbol;
    int digits;
} CurrencyRow;

static const CurrencyRow currency_rows[] = {
    {"US", "USD", "$", 2},   {"GB", "GBP", "\xC2\xA3", 2}, {"JP", "JPY", "\xC2\xA5", 0}, {"CN", "CNY", "\xC2\xA5", 2},
    {"KR", "KRW", "\xE2\x82\xA9", 0}, {"IN", "INR", "\xE2\x82\xB9", 2}, {"CA", "CAD", "$", 2}, {"AU", "AUD", "$", 2},
    {"CH", "CHF", "CHF", 2}, {"RU", "RUB", "\xE2\x82\xBD", 2}, {"BR", "BRL", "R$", 2}, {"MX", "MXN", "$", 2},
    {"SE", "SEK", "kr", 2},  {"NO", "NOK", "kr", 2}, {"DK", "DKK", "kr.", 2}, {"PL", "PLN", "z\xC5\x82", 2},
    {"TR", "TRY", "\xE2\x82\xBA", 2}, {"CZ", "CZK", "K\xC4\x8D", 2},
    {"DE", "EUR", "\xE2\x82\xAC", 2}, {"FR", "EUR", "\xE2\x82\xAC", 2}, {"ES", "EUR", "\xE2\x82\xAC", 2},
    {"IT", "EUR", "\xE2\x82\xAC", 2}, {"NL", "EUR", "\xE2\x82\xAC", 2}, {"PT", "EUR", "\xE2\x82\xAC", 2},
    {"AT", "EUR", "\xE2\x82\xAC", 2}, {"BE", "EUR", "\xE2\x82\xAC", 2}, {"FI", "EUR", "\xE2\x82\xAC", 2},
    {"IE", "EUR", "\xE2\x82\xAC", 2}, {"GR", "EUR", "\xE2\x82\xAC", 2},
};

static const char *currency_names[][3] = {   /* code, one, other (English) */
    {"USD", "US dollar", "US dollars"}, {"EUR", "euro", "euros"}, {"GBP", "British pound", "British pounds"},
    {"JPY", "Japanese yen", "Japanese yen"}, {"CHF", "Swiss franc", "Swiss francs"}, {"CAD", "Canadian dollar", "Canadian dollars"},
    {"AUD", "Australian dollar", "Australian dollars"}, {"CNY", "Chinese yuan", "Chinese yuan"},
    {"INR", "Indian rupee", "Indian rupees"},
};

static void locale_parts(NSString *ident, char lang[8], char region[8]) {
    lang[0] = region[0] = 0;
    const char *s = ident.UTF8String ?: "";
    size_t i = 0;
    while (s[i] && s[i] != '_' && s[i] != '-' && s[i] != '@' && i < 7) { lang[i] = s[i]; i++; }
    lang[i] = 0;
    const char *r = strpbrk(s, "_-@");
    if (r && *r != '@') {
        r++;
        /* skip a script ("zh_Hans_CN") */
        const char *next = strpbrk(r, "_-");
        if (next && next - r == 4) r = next + 1;
        size_t k = 0;
        while (r[k] && r[k] != '_' && r[k] != '-' && r[k] != '@' && k < 7) { region[k] = r[k]; k++; }
        region[k] = 0;
    }
}
/* The row for a locale: by language and region, then by language; en_US. */
static const NumberLocaleRow *number_locale_row(const char *lang, const char *region) {
    size_t n = sizeof number_locale_rows / sizeof *number_locale_rows;
    char id[20];
    snprintf(id, sizeof id, "%s_%s", lang, region);
    for (size_t i = 0; i < n; i++)
        if (!strcmp(number_locale_rows[i].id, id)) return &number_locale_rows[i];
    size_t l = strlen(lang);
    for (size_t i = 0; i < n; i++)
        if (l && !strncmp(number_locale_rows[i].id, lang, l) && number_locale_rows[i].id[l] == '_') return &number_locale_rows[i];
    return &number_locale_rows[0];
}
/* A pattern's text before and after its digits, with the symbol, minus
 * sign and percent sign put in. A symbol whose letter would touch the
 * digits gets a no-break space in the formatted text ("USD 1.50", "1,50
 * USD"; ICU's currency spacing), not in the prefix and suffix the
 * formatter reports, and not before a minus sign ("USD-1.50"). */
static BOOL is_letter(unichar c) { return [[NSCharacterSet letterCharacterSet] characterIsMember:c]; }
static NSArray<NSString *> *pattern_affixes(const char *pattern, NSString *symbol, NSString *minus, NSString *percent,
                                           BOOL spacing) {
    NSString *pat = @(pattern);
    NSRange hash = [pat rangeOfString:@"#"];
    NSString *parts[2] = {[pat substringToIndex:hash.location], [pat substringFromIndex:NSMaxRange(hash)]};
    NSString *sym = symbol ?: @"";
    for (int i = 0; i < 2; i++) {
        NSMutableString *m = [parts[i] mutableCopy];
        BOOL touches = i == 0 ? [m hasSuffix:@"\u00A4"] : [m hasPrefix:@"\u00A4"];
        if (spacing && touches && sym.length && is_letter([sym characterAtIndex:i == 0 ? sym.length - 1 : 0])) {
            if (i == 0) [m appendString:@"\u00A0"];
            else [m insertString:@"\u00A0" atIndex:0];
        }
        [m replaceOccurrencesOfString:@"-" withString:minus options:0 range:NSMakeRange(0, m.length)];
        [m replaceOccurrencesOfString:@"%" withString:percent options:0 range:NSMakeRange(0, m.length)];
        [m replaceOccurrencesOfString:@"\u00A4" withString:sym options:0 range:NSMakeRange(0, m.length)];
        parts[i] = m;
    }
    return @[ parts[0], parts[1] ];
}
static const CurrencyRow *currency_for_region(const char *region) {
    for (size_t i = 0; i < sizeof currency_rows / sizeof *currency_rows; i++)
        if (!strcmp(currency_rows[i].region, region)) return &currency_rows[i];
    return NULL;
}
static const CurrencyRow *currency_for_code(NSString *code) {
    for (size_t i = 0; i < sizeof currency_rows / sizeof *currency_rows; i++)
        if ([code isEqualToString:@(currency_rows[i].code)]) return &currency_rows[i];
    return NULL;
}

/* ---- decimal digits ---- */

/* A non-negative value's shortest decimal digits: digits[0..n) with the
 * decimal point after `point` of them (point may be <= 0 or > n). */
typedef struct {
    char digits[40];
    int n, point;
} Digits;

static Digits shortest_digits(double v) {
    Digits d = {{0}, 0, 0};
    if (v == 0) {
        d.digits[0] = '0';
        d.n = 1;
        d.point = 1;
        return d;
    }
    char buf[48];
    for (int prec = 1; prec <= 17; prec++) {
        snprintf(buf, sizeof buf, "%.*e", prec - 1, v);
        if (strtod(buf, NULL) == v) break;
    }
    char *e = strchr(buf, 'e');
    int exp10 = e ? atoi(e + 1) : 0;
    for (char *p = buf; p < (e ? e : buf + strlen(buf)); p++)
        if (*p >= '0' && *p <= '9' && d.n < 39) d.digits[d.n++] = *p;
    d.point = exp10 + 1;
    return d;
}

/* The digits of a decimal string ("-12345678901234567890.123"), up to 39;
 * the double's when the string is not plain digits. */
static Digits exact_digits(NSString *text, double v) {
    Digits d = {{0}, 0, 0};
    const char *s = text.UTF8String;
    if (*s == '-') s++;
    int point = -1, lead = 1;
    for (const char *p = s; *p; p++) {
        if (*p == '.') { if (point >= 0) return shortest_digits(v); point = d.n; continue; }
        if (*p < '0' || *p > '9') return shortest_digits(v);
        if (lead && *p == '0') { if (point >= 0) d.point--; continue; }
        lead = 0;
        if (d.n < 39) d.digits[d.n++] = *p;
        else if (point < 0) d.point++;
    }
    if (!d.n) return shortest_digits(0);
    /* digits before the point: those read before it (or all, without one) */
    d.point += point >= 0 ? point : d.n;
    while (d.n > 1 && d.digits[d.n - 1] == '0' && d.n > d.point) d.n--;
    return d;
}

/* Rounds to `frac` digits after the point (negative: before it). */
static void round_digits(Digits *d, int frac, NSNumberFormatterRoundingMode mode, BOOL negative) {
    int keep = d->point + frac;   /* digits kept */
    if (keep >= d->n) return;
    BOOL up;
    if (keep < 0) {
        up = (mode == NSNumberFormatterRoundCeiling && !negative) || (mode == NSNumberFormatterRoundFloor && negative) ||
             mode == NSNumberFormatterRoundUp;
        memset(d->digits, '0', 1);
        d->n = 0;
        if (up) {
            d->digits[0] = '1';
            d->n = 1;
            d->point = -frac + 1;
        } else {
            d->digits[0] = '0';
            d->n = 1;
            d->point = 1;
        }
        return;
    }
    /* what is dropped: exactly half, more, or less */
    int first = keep < d->n ? d->digits[keep] - '0' : 0;
    BOOL rest = NO;
    for (int i = keep + 1; i < d->n; i++) rest |= d->digits[i] != '0';
    BOOL any = first || rest;
    int last = keep > 0 ? d->digits[keep - 1] - '0' : 0;
    switch (mode) {
    case NSNumberFormatterRoundCeiling: up = any && !negative; break;
    case NSNumberFormatterRoundFloor: up = any && negative; break;
    case NSNumberFormatterRoundDown: up = NO; break;
    case NSNumberFormatterRoundUp: up = any; break;
    case NSNumberFormatterRoundHalfDown: up = first > 5 || (first == 5 && rest); break;
    case NSNumberFormatterRoundHalfUp: up = first >= 5; break;
    default: up = first > 5 || (first == 5 && (rest || (last & 1))); break;   /* half even */
    }
    d->n = keep;
    if (up) {
        int i = keep - 1;
        while (i >= 0 && d->digits[i] == '9') d->digits[i--] = '0';
        if (i >= 0) {
            d->digits[i]++;
        } else {
            memmove(d->digits + 1, d->digits, (size_t)d->n);
            d->digits[0] = '1';
            d->n++;
            d->point++;
        }
    }
    if (d->n == 0) {
        d->digits[0] = '0';
        d->n = 1;
        d->point = 1;
    }
}

/* The multiple of `step` next to a value, as `mode` rounds. */
static NSString *plain_text(const Digits *d) {
    NSMutableString *s = [NSMutableString stringWithString:@"0"];
    for (int i = 0; i < d->point; i++) [s appendFormat:@"%c", i < d->n ? d->digits[i] : '0'];
    [s appendString:@"."];
    for (int i = d->point; i < 0; i++) [s appendString:@"0"];
    for (int i = MAX(d->point, 0); i < d->n; i++) [s appendFormat:@"%c", d->digits[i]];
    [s appendString:@"0"];
    return s;
}
static Digits rounded_to(Digits d, NSNumber *step, NSNumberFormatterRoundingMode mode, BOOL negative) {
    NSDecimal value = [NSDecimalNumber decimalNumberWithString:plain_text(&d)].decimalValue, by = step.decimalValue, steps, out;
    if (NSDecimalDivide(&steps, &value, &by, NSRoundPlain) > NSCalculationLossOfPrecision) return d;
    Digits q = exact_digits(NSDecimalString(&steps, nil), 0);
    round_digits(&q, 0, mode, negative);
    NSDecimal whole = [NSDecimalNumber decimalNumberWithString:plain_text(&q)].decimalValue;
    if (NSDecimalMultiply(&out, &whole, &by, NSRoundPlain) > NSCalculationLossOfPrecision) return d;
    return exact_digits(NSDecimalString(&out, nil), 0);
}

/* ---- English words ---- */

static const char *ones_words[] = {"zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
                                   "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen",
                                   "seventeen", "eighteen", "nineteen"};
static const char *tens_words[] = {"", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"};

static void words_below_thousand(NSMutableString *s, unsigned n) {
    if (n >= 100) {
        [s appendFormat:@"%s hundred", ones_words[n / 100]];
        n %= 100;
        if (n) [s appendString:@" "];
    }
    if (n >= 20) {
        [s appendString:@(tens_words[n / 10])];
        if (n % 10) [s appendFormat:@"-%s", ones_words[n % 10]];
    } else if (n || !s.length) {
        [s appendString:@(ones_words[n])];
    }
}
static NSString *spell_integer(unsigned long long n) {
    if (n == 0) return @"zero";
    static const char *scales[] = {"", " thousand", " million", " billion", " trillion", " quadrillion", " quintillion"};
    unsigned groups[7];
    int k = 0;
    while (n) {
        groups[k++] = (unsigned)(n % 1000);
        n /= 1000;
    }
    NSMutableString *s = [NSMutableString string];
    for (int i = k - 1; i >= 0; i--) {
        if (!groups[i]) continue;
        if (s.length) [s appendString:@" "];
        NSMutableString *g = [NSMutableString string];
        words_below_thousand(g, groups[i]);
        [s appendString:g];
        [s appendString:@(scales[i])];
    }
    return s;
}

/* A format like "#,##0.00 kg" taken apart (Unicode TR 35's number patterns). */
struct number_pattern {
    NSInteger minInt, minFrac, maxFrac, group, group2, minSig, maxSig, minExponent, width;
    BOOL exponent, exponentPlus, grouped;
    int scale;
    double increment;
    unichar pad;
    NSNumberFormatterPadPosition padPosition;
};
/* Reads text up to the digits (or the end), quotes kept, a "*x" taken out. */
static NSString *pattern_text(NSString *s, NSUInteger *at, BOOL before, struct number_pattern *p) {
    NSMutableString *out = [NSMutableString string];
    NSUInteger i = *at, n = s.length;
    BOOL quoted = NO, first = YES;
    while (i < n) {
        unichar c = [s characterAtIndex:i];
        if (c == '\'') quoted = !quoted;
        else if (!quoted && before && (c == '#' || c == '@' || c == '.' || c == ',' || (c >= '0' && c <= '9'))) break;
        else if (!quoted && c == '*' && i + 1 < n) {
            p->pad = [s characterAtIndex:i + 1];
            p->padPosition = before ? (first ? NSNumberFormatterPadBeforePrefix : NSNumberFormatterPadAfterPrefix)
                                    : (first ? NSNumberFormatterPadBeforeSuffix : NSNumberFormatterPadAfterSuffix);
            i += 2;
            continue;
        } else if (!quoted && c == '%') p->scale = 100;
        else if (!quoted && c == 0x2030) p->scale = 1000;
        first = NO;
        [out appendFormat:@"%C", c];
        i++;
    }
    *at = i;
    return out;
}
/* NO when there are no digits in it. */
static BOOL parse_pattern(NSString *s, struct number_pattern *p, NSString **prefix, NSString **suffix) {
    memset(p, 0, sizeof *p);
    p->scale = 1;
    NSUInteger i = 0, n = s.length, comma = NSNotFound, comma2 = NSNotFound, whole = 0, start;
    *prefix = pattern_text(s, &i, YES, p);
    start = i;
    BOOL point = NO;
    NSMutableString *increment = [NSMutableString string];
    NSInteger sigOptional = 0;
    for (; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == ',' && !point) { comma2 = comma; comma = whole; continue; }
        if (c == '.' && !point) { point = YES; [increment appendString:@"."]; continue; }
        if (c != '#' && c != '@' && !(c >= '0' && c <= '9')) break;
        if (c == '@') p->minSig++;
        else if (p->minSig) sigOptional++;
        if (point) {
            p->maxFrac++;
            if (c != '#') p->minFrac = p->maxFrac;
        } else {
            whole++;
            if (c >= '0' && c <= '9') p->minInt++;
        }
        [increment appendFormat:@"%C", c >= '0' && c <= '9' ? c : (unichar)'0'];
    }
    if (i == start) return NO;
    if (p->minSig) p->maxSig = p->minSig + sigOptional;
    if (comma != NSNotFound) {
        p->grouped = YES;
        p->group = (NSInteger)(whole - comma);
        if (comma2 != NSNotFound && comma - comma2 != whole - comma) p->group2 = (NSInteger)(comma - comma2);
    }
    p->increment = increment.doubleValue;
    if (i + 1 < n && [s characterAtIndex:i] == 'E') {
        NSUInteger k = i + 1;
        BOOL plus = [s characterAtIndex:k] == '+';
        k += plus;
        NSUInteger zeros = k;
        while (k < n && [s characterAtIndex:k] == '0') k++;
        if (k > zeros) {
            p->exponent = YES;
            p->exponentPlus = plus;
            p->minExponent = (NSInteger)(k - zeros);
            i = k;
        }
    }
    *suffix = pattern_text(s, &i, NO, p);
    p->width = p->pad ? (NSInteger)n - 2 : 0;
    return YES;
}

enum { POSITIVE_VALUES, NEGATIVE_VALUES, ZERO, NIL, NOT_A_NUMBER, PLUS_INFINITY, MINUS_INFINITY, ATTRIBUTES };
static NSNumberFormatterBehavior default_behavior = NSNumberFormatterBehavior10_4;

@implementation NSNumberFormatter {
    NSNumberFormatterStyle _style;
    NSLocale *_locale;
    NSInteger _minInt, _maxInt, _minFrac, _maxFrac, _minSig, _maxSig, _groupingSize, _formatWidth;
    BOOL _usesGrouping, _usesSignificant, _allowsFloats, _lenient, _generatesDecimal, _alwaysShowsDecimal;
    BOOL _minIntSet, _maxIntSet, _minFracSet, _maxFracSet, _groupingSet;
    NSNumberFormatterRoundingMode _rounding;
    NSNumber *_multiplier, *_minimum, *_maximum;
    NSString *_decimalSep, *_groupingSep, *_currencySymbol, *_currencyCode, *_intlCurrencySymbol, *_percentSymbol;
    NSString *_minusSign, *_plusSign, *_zeroSymbol, *_nilSymbol, *_nanSymbol, *_positiveInfinity, *_negativeInfinity;
    NSString *_positivePrefix, *_positiveSuffix, *_negativePrefix, *_negativeSuffix, *_positiveFormat, *_negativeFormat;
    NSString *_exponentSymbol, *_paddingCharacter, *_perMillSymbol, *_currencyDecimalSep, *_currencyGroupingSep;
    NSInteger _secondaryGrouping, _minGrouping, _minExponent;
    BOOL _exponentPattern, _exponentPlus, _localizesFormat, _validatesPartial;
    NSNumber *_increment;
    NSNumberFormatterPadPosition _padPosition;
    NSNumberFormatterBehavior _behavior;
    NSFormattingContext _context;
    NSDecimalNumberHandler *_roundingBehavior;
    /* The text around the digits in the formats that were set, as written
     * there: positive prefix and suffix, negative ones. */
    NSString *_patternAffixes[4];
    int _patternScale; /* 100 for a percent sign, 1000 per mille, 1 without; 0 with no format */
    NSDictionary *_attributes[ATTRIBUTES];
    NSAttributedString *_attributedZero, *_attributedNil, *_attributedNaN;
}

- (instancetype)init {
    if ((self = [super init])) {
        _locale = [NSLocale currentLocale];
        _maxInt = 42;
        _groupingSize = 3;
        _allowsFloats = YES;
        _rounding = NSNumberFormatterRoundHalfEven;
        _maxSig = 6;
        _minSig = 1;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSNumberFormatter *c = [[[self class] alloc] init];
    c->_style = _style; c->_locale = _locale;
    c->_minInt = _minInt; c->_maxInt = _maxInt; c->_minFrac = _minFrac; c->_maxFrac = _maxFrac; c->_minSig = _minSig; c->_maxSig = _maxSig;
    c->_groupingSize = _groupingSize; c->_formatWidth = _formatWidth; c->_usesGrouping = _usesGrouping; c->_usesSignificant = _usesSignificant;
    c->_allowsFloats = _allowsFloats; c->_lenient = _lenient; c->_generatesDecimal = _generatesDecimal; c->_alwaysShowsDecimal = _alwaysShowsDecimal;
    c->_minIntSet = _minIntSet; c->_maxIntSet = _maxIntSet; c->_minFracSet = _minFracSet; c->_maxFracSet = _maxFracSet; c->_groupingSet = _groupingSet;
    c->_rounding = _rounding; c->_multiplier = _multiplier; c->_minimum = _minimum; c->_maximum = _maximum;
    c->_decimalSep = _decimalSep; c->_groupingSep = _groupingSep; c->_currencySymbol = _currencySymbol; c->_currencyCode = _currencyCode;
    c->_intlCurrencySymbol = _intlCurrencySymbol; c->_percentSymbol = _percentSymbol; c->_minusSign = _minusSign; c->_plusSign = _plusSign;
    c->_zeroSymbol = _zeroSymbol; c->_nilSymbol = _nilSymbol; c->_nanSymbol = _nanSymbol; c->_positiveInfinity = _positiveInfinity;
    c->_negativeInfinity = _negativeInfinity; c->_positivePrefix = _positivePrefix; c->_positiveSuffix = _positiveSuffix;
    c->_negativePrefix = _negativePrefix; c->_negativeSuffix = _negativeSuffix; c->_positiveFormat = _positiveFormat;
    c->_negativeFormat = _negativeFormat; c->_exponentSymbol = _exponentSymbol; c->_paddingCharacter = _paddingCharacter;
    c->_perMillSymbol = _perMillSymbol; c->_currencyDecimalSep = _currencyDecimalSep; c->_currencyGroupingSep = _currencyGroupingSep;
    c->_secondaryGrouping = _secondaryGrouping; c->_minGrouping = _minGrouping; c->_minExponent = _minExponent;
    c->_exponentPattern = _exponentPattern; c->_exponentPlus = _exponentPlus; c->_localizesFormat = _localizesFormat;
    c->_validatesPartial = _validatesPartial; c->_increment = _increment; c->_padPosition = _padPosition; c->_behavior = _behavior;
    c->_context = _context; c->_roundingBehavior = _roundingBehavior; c->_patternScale = _patternScale;
    for (int i = 0; i < 4; i++) c->_patternAffixes[i] = _patternAffixes[i];
    for (int i = 0; i < ATTRIBUTES; i++) c->_attributes[i] = _attributes[i];
    c->_attributedZero = _attributedZero; c->_attributedNil = _attributedNil; c->_attributedNaN = _attributedNaN;
    return c;
}

/* ---- the locale's defaults ---- */

- (const NumberLocaleRow *)_row {
    char lang[8], region[8];
    locale_parts(_locale.localeIdentifier, lang, region);
    return number_locale_row(lang, region);
}
- (const CurrencyRow *)_currency {
    if (_currencyCode) {
        const CurrencyRow *c = currency_for_code(_currencyCode);
        if (c) return c;
    }
    char lang[8], region[8];
    locale_parts(_locale.localeIdentifier, lang, region);
    const CurrencyRow *c = currency_for_region(region);
    return c ?: currency_for_region("US");
}
- (BOOL)_isCurrency {
    return _style == NSNumberFormatterCurrencyStyle || _style == NSNumberFormatterCurrencyISOCodeStyle ||
           _style == NSNumberFormatterCurrencyPluralStyle || _style == NSNumberFormatterCurrencyAccountingStyle;
}

- (NSNumberFormatterStyle)numberStyle { return _style; }
- (void)setNumberStyle:(NSNumberFormatterStyle)s {
    _style = s;
    /* a style sets the digit counts and grouping it comes with */
    _minFracSet = _maxFracSet = _groupingSet = NO;
    if (_patternScale) [self _forgetFormat];
}
/* Back to what the style says. */
- (void)_forgetFormat {
    _patternScale = 0;
    _positiveFormat = _negativeFormat = nil;
    for (int i = 0; i < 4; i++) _patternAffixes[i] = nil;
    _minIntSet = _exponentPattern = _exponentPlus = NO;
    _groupingSize = 3;
    _secondaryGrouping = _minExponent = 0;
}
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)l { _locale = l ?: [NSLocale currentLocale]; }

- (NSUInteger)minimumFractionDigits {
    if (_minFracSet) return (NSUInteger)_minFrac;
    if ([self _isCurrency]) return (NSUInteger)self._currency->digits;
    return 0;
}
- (void)setMinimumFractionDigits:(NSUInteger)n {
    _minFrac = (NSInteger)n;
    _minFracSet = YES;
    if (!_maxFracSet || _maxFrac < _minFrac) {
        if (_maxFracSet || (NSInteger)self.maximumFractionDigits < _minFrac) { _maxFrac = _minFrac; _maxFracSet = YES; }
    }
}
- (NSUInteger)maximumFractionDigits {
    if (_maxFracSet) return (NSUInteger)_maxFrac;
    switch (_style) {
    case NSNumberFormatterDecimalStyle: return 3;
    case NSNumberFormatterCurrencyStyle: case NSNumberFormatterCurrencyISOCodeStyle:
    case NSNumberFormatterCurrencyPluralStyle: case NSNumberFormatterCurrencyAccountingStyle:
        return (NSUInteger)self._currency->digits;
    case NSNumberFormatterScientificStyle: return 15; /* "#E0": the significant digits there are */
    default: return 0;
    }
}
- (void)setMaximumFractionDigits:(NSUInteger)n {
    _maxFrac = (NSInteger)n;
    _maxFracSet = YES;
    if ((NSInteger)self.minimumFractionDigits > _maxFrac) { _minFrac = _maxFrac; _minFracSet = YES; }
}
- (NSUInteger)minimumIntegerDigits { return _minIntSet ? (NSUInteger)_minInt : 1; }
- (void)setMinimumIntegerDigits:(NSUInteger)n { _minInt = (NSInteger)n; _minIntSet = YES; }
- (NSUInteger)maximumIntegerDigits { return _maxIntSet ? (NSUInteger)_maxInt : 2000000000; }
- (void)setMaximumIntegerDigits:(NSUInteger)n { _maxInt = (NSInteger)n; _maxIntSet = YES; }
- (BOOL)usesGroupingSeparator {
    if (_groupingSet) return _usesGrouping;
    return _style == NSNumberFormatterDecimalStyle || [self _isCurrency] || _style == NSNumberFormatterPercentStyle;
}
- (void)setUsesGroupingSeparator:(BOOL)b { _usesGrouping = b; _groupingSet = YES; }
- (NSUInteger)groupingSize { return (NSUInteger)_groupingSize; }
- (void)setGroupingSize:(NSUInteger)n { _groupingSize = (NSInteger)n; }
- (NSUInteger)secondaryGroupingSize { return (NSUInteger)self._groups; }
/* Between the last group and the first: the format's size, else the locale's; 0 for the last group's. */
- (NSInteger)_groups { return _secondaryGrouping || _patternScale ? _secondaryGrouping : self._row->groups; }
- (void)setSecondaryGroupingSize:(NSUInteger)n { _secondaryGrouping = (NSInteger)n; }
- (NSInteger)minimumGroupingDigits { return _minGrouping ?: MAX(self._row->minGrouping, 1); }
- (void)setMinimumGroupingDigits:(NSInteger)n { _minGrouping = n; }
- (NSNumberFormatterRoundingMode)roundingMode { return _rounding; }
- (void)setRoundingMode:(NSNumberFormatterRoundingMode)m { _rounding = m; }
- (NSNumber *)roundingIncrement { return _increment ?: @0; }
- (void)setRoundingIncrement:(NSNumber *)n { _increment = [n copy]; }
- (NSNumber *)multiplier {
    if (_multiplier) return _multiplier;
    int scale = _patternScale ?: _style == NSNumberFormatterPercentStyle ? 100 : 1;
    return scale > 1 ? @(scale) : nil;
}
- (void)setMultiplier:(NSNumber *)m { _multiplier = m; }
- (BOOL)usesSignificantDigits { return _usesSignificant; }
- (void)setUsesSignificantDigits:(BOOL)b { _usesSignificant = b; }
- (NSUInteger)minimumSignificantDigits { return (NSUInteger)_minSig; }
- (void)setMinimumSignificantDigits:(NSUInteger)n { _minSig = (NSInteger)n; _usesSignificant = YES; if (_maxSig < _minSig) _maxSig = _minSig; }
- (NSUInteger)maximumSignificantDigits { return (NSUInteger)_maxSig; }
- (void)setMaximumSignificantDigits:(NSUInteger)n { _maxSig = (NSInteger)n; _usesSignificant = YES; if (_minSig > _maxSig) _minSig = _maxSig; }
- (BOOL)allowsFloats { return _allowsFloats; }
- (void)setAllowsFloats:(BOOL)b { _allowsFloats = b; }
- (BOOL)isLenient { return _lenient; }
- (void)setLenient:(BOOL)b { _lenient = b; }
- (BOOL)generatesDecimalNumbers { return _generatesDecimal; }
- (void)setGeneratesDecimalNumbers:(BOOL)b { _generatesDecimal = b; }
- (BOOL)alwaysShowsDecimalSeparator { return _alwaysShowsDecimal; }
- (void)setAlwaysShowsDecimalSeparator:(BOOL)b { _alwaysShowsDecimal = b; }
- (NSUInteger)formatWidth { return (NSUInteger)_formatWidth; }
- (void)setFormatWidth:(NSUInteger)n { _formatWidth = (NSInteger)n; }
- (NSString *)paddingCharacter { return _paddingCharacter ?: @" "; }
- (void)setPaddingCharacter:(NSString *)s { _paddingCharacter = [s copy]; }
- (NSNumber *)minimum { return _minimum; }
- (void)setMinimum:(NSNumber *)n { _minimum = n; }
- (NSNumber *)maximum { return _maximum; }
- (void)setMaximum:(NSNumber *)n { _maximum = n; }

- (NSString *)decimalSeparator { return _decimalSep ?: @(self._row->decimal); }
- (void)setDecimalSeparator:(NSString *)s { _decimalSep = [s copy]; }
- (NSString *)currencyDecimalSeparator { return _currencyDecimalSep ?: self.decimalSeparator; }
- (void)setCurrencyDecimalSeparator:(NSString *)s { _currencyDecimalSep = [s copy]; }
- (NSString *)groupingSeparator { return _groupingSep ?: @(self._row->group); }
- (void)setGroupingSeparator:(NSString *)s { _groupingSep = [s copy]; }
- (NSString *)currencyGroupingSeparator { return _currencyGroupingSep ?: self.groupingSeparator; }
- (void)setCurrencyGroupingSeparator:(NSString *)s { _currencyGroupingSep = [s copy]; }
- (NSString *)currencyCode { return _currencyCode ?: @(self._currency->code); }
- (void)setCurrencyCode:(NSString *)c { _currencyCode = [c copy]; }
- (NSString *)currencySymbol {
    if (_currencySymbol) return _currencySymbol;
    /* the locale's own symbol for the currency ("US$" in Brazil) */
    NSString *code = self.currencyCode;
    if (code.length == 3) {
        char key[5];
        snprintf(key, sizeof key, "%s=", code.UTF8String);
        for (const char *line = self._row->symbols; line && *line;) {
            const char *end = strchr(line, '\n');
            size_t len = end ? (size_t)(end - line) : strlen(line);
            if (len > 4 && !strncmp(line, key, 4))
                return [[NSString alloc] initWithBytes:line + 4 length:len - 4 encoding:NSUTF8StringEncoding];
            line = end ? end + 1 : line + len;
        }
    }
    const CurrencyRow *c = self._currency;
    /* a dollar outside its country says whose */
    char lang[8], region[8];
    locale_parts(_locale.localeIdentifier, lang, region);
    if (!strcmp(c->symbol, "$") && strcmp(c->region, region) && strcmp(c->code, "USD")) return @(c->code);
    if (!strcmp(c->code, "USD") && region[0] && strcmp(region, "US") && strcmp(lang, "en")) return @"$";
    return @(c->symbol);
}
- (void)setCurrencySymbol:(NSString *)s { _currencySymbol = [s copy]; }
- (NSString *)internationalCurrencySymbol { return _intlCurrencySymbol ?: self.currencyCode; }
- (void)setInternationalCurrencySymbol:(NSString *)s { _intlCurrencySymbol = [s copy]; }
- (NSString *)percentSymbol { return _percentSymbol ?: @"%"; }
- (void)setPercentSymbol:(NSString *)s { _percentSymbol = [s copy]; }
- (NSString *)perMillSymbol { return _perMillSymbol ?: @"‰"; }
- (void)setPerMillSymbol:(NSString *)s { _perMillSymbol = [s copy]; }
- (NSString *)minusSign { return _minusSign ?: @(self._row->minus); }
- (void)setMinusSign:(NSString *)s { _minusSign = [s copy]; }
- (NSString *)plusSign { return _plusSign ?: @"+"; }
- (void)setPlusSign:(NSString *)s { _plusSign = [s copy]; }
- (NSString *)exponentSymbol { return _exponentSymbol ?: @"E"; }
- (void)setExponentSymbol:(NSString *)s { _exponentSymbol = [s copy]; }
- (NSString *)zeroSymbol { return _zeroSymbol; }
- (void)setZeroSymbol:(NSString *)s { _zeroSymbol = [s copy]; }
- (NSString *)nilSymbol { return _nilSymbol ?: @""; }
- (void)setNilSymbol:(NSString *)s { _nilSymbol = [s copy]; }
- (NSString *)notANumberSymbol { return _nanSymbol ?: @"NaN"; }
- (void)setNotANumberSymbol:(NSString *)s { _nanSymbol = [s copy]; }
- (NSString *)positiveInfinitySymbol { return _positiveInfinity ?: @"+∞"; }
- (void)setPositiveInfinitySymbol:(NSString *)s { _positiveInfinity = [s copy]; }
- (NSString *)negativeInfinitySymbol { return _negativeInfinity ?: @"-∞"; }
- (void)setNegativeInfinitySymbol:(NSString *)s { _negativeInfinity = [s copy]; }
/* ---- formats ---- */

/* The digits' part of a format: "#,##0.00". */
- (NSString *)_digitsFormat {
    if (_usesSignificant) {
        NSString *must = [@"" stringByPaddingToLength:(NSUInteger)MAX(_minSig, 1) withString:@"@" startingAtIndex:0];
        return [must stringByPaddingToLength:(NSUInteger)MAX(_maxSig, _minSig) withString:@"#" startingAtIndex:0];
    }
    if (_style == NSNumberFormatterNoStyle && !_patternScale && !_minIntSet && !_maxFracSet && !_groupingSet) return @"#";
    if (_style == NSNumberFormatterScientificStyle && !_patternScale) return @"#E0";
    NSMutableString *whole = [[@"" stringByPaddingToLength:self.minimumIntegerDigits withString:@"0" startingAtIndex:0] mutableCopy];
    BOOL grouped = self.usesGroupingSeparator && _groupingSize > 0;
    NSUInteger first = (NSUInteger)_groupingSize, second = (NSUInteger)(self._groups ?: _groupingSize);
    NSUInteger least = grouped ? first + (self._groups ? second : 0) + 1 : 1;
    while (whole.length < least) [whole insertString:@"#" atIndex:0];
    if (grouped)
        for (NSUInteger i = first; i < least; i += second + 1) [whole insertString:@"," atIndex:whole.length - i];
    NSUInteger must = self.minimumFractionDigits, may = MIN(self.maximumFractionDigits, (NSUInteger)340);
    if (may || _alwaysShowsDecimal) [whole appendString:@"."];
    [whole appendString:[[@"" stringByPaddingToLength:must withString:@"0" startingAtIndex:0] stringByPaddingToLength:MAX(may, must) withString:@"#"
                                                                                                      startingAtIndex:0]];
    if (_exponentPattern)
        [whole appendFormat:@"E%s%@", _exponentPlus ? "+" : "", [@"" stringByPaddingToLength:(NSUInteger)_minExponent withString:@"0" startingAtIndex:0]];
    return whole;
}
- (NSString *)_styleFormat:(BOOL)negative {
    const NumberLocaleRow *row = self._row;
    NSString *around = negative ? @"-#" : @"#";
    switch (_style) {
    case NSNumberFormatterPercentStyle: around = negative ? [@"-" stringByAppendingString:@(row->percent)] : @(row->percent); break;
    case NSNumberFormatterCurrencyStyle: around = @(negative ? row->currencyNegative : row->currency); break;
    case NSNumberFormatterCurrencyAccountingStyle:
        around = negative ? [NSString stringWithFormat:@"(%@)", @(row->currency)] : @(row->currency);
        break;
    case NSNumberFormatterCurrencyISOCodeStyle:
        around = [@(negative ? row->currencyNegative : row->currency) stringByReplacingOccurrencesOfString:@"¤" withString:@"¤¤"];
        break;
    default: break;
    }
    return [around stringByReplacingOccurrencesOfString:@"#" withString:[self _digitsFormat]];
}
- (NSString *)positiveFormat { return _positiveFormat ?: [self _styleFormat:NO]; }
/* "#,##0.00 kg": the digits' counts and grouping, and the text around them. */
- (void)setPositiveFormat:(NSString *)s {
    NSUInteger split = [s rangeOfString:@";"].location;
    NSString *negative = split == NSNotFound ? nil : [s substringFromIndex:split + 1];
    if (negative) s = [s substringToIndex:split];
    struct number_pattern p;
    NSString *before = nil, *after = nil;
    if (!s.length) {
        [self _forgetFormat];
        return;
    }
    if (!parse_pattern(s, &p, &before, &after)) return;
    _positiveFormat = [s copy];
    _patternScale = p.scale;
    _patternAffixes[0] = before;
    _patternAffixes[1] = after;
    _positivePrefix = _positiveSuffix = _negativePrefix = _negativeSuffix = nil;
    _usesGrouping = p.grouped;
    _groupingSet = _minIntSet = _minFracSet = _maxFracSet = YES;
    if (p.grouped) _groupingSize = p.group;
    _secondaryGrouping = p.group2;
    _minInt = p.minInt;
    _minFrac = p.minFrac;
    _maxFrac = p.maxFrac;
    _usesSignificant = p.minSig > 0;
    if (p.minSig) { _minSig = p.minSig; _maxSig = p.maxSig; }
    _exponentPattern = p.exponent;
    _exponentPlus = p.exponentPlus;
    _minExponent = p.minExponent;
    if (p.increment > 0) _increment = @(p.increment);
    if (p.pad) {
        _paddingCharacter = [NSString stringWithFormat:@"%C", p.pad];
        _padPosition = p.padPosition;
        _formatWidth = p.width;
    }
    if (negative) self.negativeFormat = negative;
}
- (NSString *)negativeFormat {
    return _negativeFormat ?: _positiveFormat ? [@"-" stringByAppendingString:_positiveFormat] : [self _styleFormat:YES];
}
/* Only the text around its digits counts: they are the positive format's. */
- (void)setNegativeFormat:(NSString *)s {
    struct number_pattern p;
    NSString *before = nil, *after = nil;
    if (s.length && !parse_pattern(s, &p, &before, &after)) return;
    _negativeFormat = s.length ? [s copy] : nil;
    _patternAffixes[2] = before;
    _patternAffixes[3] = after;
    _negativePrefix = _negativeSuffix = nil;
}
/* "positive", "positive;negative" or "positive;zero;negative". */
- (NSString *)format {
    NSString *zero = _zeroSymbol ?: [self stringFromNumber:@0];
    return [NSString stringWithFormat:@"%@;%@;%@", self.positiveFormat, zero, self.negativeFormat];
}
- (void)setFormat:(NSString *)s {
    NSArray<NSString *> *parts = [s componentsSeparatedByString:@";"];
    [self _forgetFormat];
    self.positiveFormat = parts[0];
    self.negativeFormat = parts.count > 1 ? parts.lastObject : nil;
    self.zeroSymbol = parts.count > 2 ? [parts[1] stringByReplacingOccurrencesOfString:@"'" withString:@""] : nil;
}
/* A format's text with its signs written out: ¤ the currency's symbol, ¤¤ its
 * code; what is in quotes stays as it is and '' is a quote. */
- (NSString *)_written:(NSString *)text {
    NSMutableString *out = [NSMutableString string];
    BOOL quoted = NO;
    for (NSUInteger i = 0, n = text.length; i < n; i++) {
        unichar c = [text characterAtIndex:i], next = i + 1 < n ? [text characterAtIndex:i + 1] : 0;
        if (c == '\'' && next == '\'') { [out appendString:@"'"]; i++; }
        else if (c == '\'') quoted = !quoted;
        else if (quoted) [out appendFormat:@"%C", c];
        else if (c == 0xa4 && next == 0xa4) { [out appendString:self.internationalCurrencySymbol]; i++; }
        else if (c == 0xa4) [out appendString:self.currencySymbol];
        else if (c == '%') [out appendString:self.percentSymbol];
        else if (c == 0x2030) [out appendString:self.perMillSymbol];
        else if (c == '-') [out appendString:self.minusSign];
        else if (c == '+') [out appendString:self.plusSign];
        else [out appendFormat:@"%C", c];
    }
    return out;
}

/* The text around the digits for a sign: [prefix, suffix]. */
- (NSArray<NSString *> *)_affixesNegative:(BOOL)neg { return [self _affixesNegative:neg spaced:NO]; }
- (NSArray<NSString *> *)_affixesNegative:(BOOL)neg spaced:(BOOL)spaced {
    const NumberLocaleRow *row = self._row;
    NSString *minus = self.minusSign;
    NSString *pre = @"", *suf = @"";
    switch (_style) {
    case NSNumberFormatterPercentStyle: {
        NSArray *a = pattern_affixes(row->percent, nil, minus, self.percentSymbol, NO);
        pre = neg ? [minus stringByAppendingString:a[0]] : a[0];
        suf = a[1];
        break;
    }
    case NSNumberFormatterCurrencyStyle: case NSNumberFormatterCurrencyAccountingStyle: {
        NSString *sym = self.currencySymbol;
        NSArray *a = pattern_affixes(neg && _style == NSNumberFormatterCurrencyStyle ? row->currencyNegative : row->currency,
                                     sym, minus, self.percentSymbol, spaced);
        pre = a[0];
        suf = a[1];
        if (neg && _style == NSNumberFormatterCurrencyAccountingStyle) {
            pre = [@"(" stringByAppendingString:pre];
            suf = [suf stringByAppendingString:@")"];
        }
        break;
    }
    case NSNumberFormatterCurrencyISOCodeStyle: {
        NSArray *a = pattern_affixes(neg ? row->currencyNegative : row->currency, self.currencyCode, minus,
                                     self.percentSymbol, spaced);
        pre = a[0];
        suf = a[1];
        break;
    }
    default:
        if (neg) pre = minus;
        break;
    }
    if (_patternScale) {
        pre = [self _written:_patternAffixes[0]];
        suf = [self _written:_patternAffixes[1]];
        if (neg) pre = [minus stringByAppendingString:pre];
    }
    if (neg && _patternAffixes[2]) {
        pre = [self _written:_patternAffixes[2]];
        suf = [self _written:_patternAffixes[3]];
    }
    if (neg) {
        if (_negativePrefix) pre = _negativePrefix;
        if (_negativeSuffix) suf = _negativeSuffix;
    } else {
        if (_positivePrefix) pre = _positivePrefix;
        if (_positiveSuffix) suf = _positiveSuffix;
    }
    return @[ pre, suf ];
}
- (NSString *)positivePrefix { return [self _affixesNegative:NO][0]; }
- (void)setPositivePrefix:(NSString *)s { _positivePrefix = [s copy]; }
- (NSString *)positiveSuffix { return [self _affixesNegative:NO][1]; }
- (void)setPositiveSuffix:(NSString *)s { _positiveSuffix = [s copy]; }
- (NSString *)negativePrefix { return [self _affixesNegative:YES][0]; }
- (void)setNegativePrefix:(NSString *)s { _negativePrefix = [s copy]; }
- (NSString *)negativeSuffix { return [self _affixesNegative:YES][1]; }
- (void)setNegativeSuffix:(NSString *)s { _negativeSuffix = [s copy]; }

/* ---- formatting ---- */

/* The digits of |v| laid out: integer part (grouped), separator, fraction. */
- (NSString *)_body:(double)v exact:(NSString *)exact negative:(BOOL)neg {
    Digits d = exact ? exact_digits(exact, v) : shortest_digits(v);
    if (_increment.doubleValue > 0) d = rounded_to(d, _increment, _rounding, neg);
    NSInteger minFrac = (NSInteger)self.minimumFractionDigits, maxFrac = MAX((NSInteger)self.maximumFractionDigits, minFrac);
    if (_usesSignificant) {
        int sigFrac = (int)_maxSig - d.point;
        round_digits(&d, sigFrac, _rounding, neg);
        int sig = 0;
        for (int i = 0; i < d.n; i++) sig = d.digits[i] != '0' || sig ? sig + 1 : 0;
        maxFrac = MAX(0, d.n - d.point);
        minFrac = MAX(0, (int)_minSig - d.point);
    } else {
        round_digits(&d, (int)maxFrac, _rounding, neg);
    }
    /* integer part */
    NSMutableString *intPart = [NSMutableString string];
    for (int i = 0; i < d.point; i++) [intPart appendFormat:@"%c", i < d.n ? d.digits[i] : '0'];
    while (intPart.length < self.minimumIntegerDigits) [intPart insertString:@"0" atIndex:0];
    if (intPart.length > self.maximumIntegerDigits)
        [intPart deleteCharactersInRange:NSMakeRange(0, intPart.length - self.maximumIntegerDigits)];
    /* a locale with minimum grouping digits 2 leaves "1000" whole */
    if (self.usesGroupingSeparator && _groupingSize > 0 && (NSInteger)intPart.length >= _groupingSize + self.minimumGroupingDigits) {
        NSString *g = [self _isCurrency] ? self.currencyGroupingSeparator : self.groupingSeparator;
        for (NSInteger i = (NSInteger)intPart.length - _groupingSize; i > 0; i -= self._groups > 0 ? self._groups : _groupingSize)
            [intPart insertString:g atIndex:(NSUInteger)i];
    }
    /* fraction */
    NSMutableString *frac = [NSMutableString string];
    for (int i = MAX(d.point, 0); i < d.n; i++) [frac appendFormat:@"%c", d.digits[i]];
    if (d.point < 0) for (int i = 0; i < -d.point; i++) [frac insertString:@"0" atIndex:0];
    while ((NSInteger)frac.length > minFrac && [frac hasSuffix:@"0"]) [frac deleteCharactersInRange:NSMakeRange(frac.length - 1, 1)];
    while ((NSInteger)frac.length < minFrac) [frac appendString:@"0"];
    if (frac.length || _alwaysShowsDecimal) {
        [intPart appendString:([self _isCurrency] ? self.currencyDecimalSeparator : self.decimalSeparator)];
        [intPart appendString:frac];
    }
    return intPart;
}
- (NSString *)_scientific:(double)v negative:(BOOL)neg {
    /* the value's own shortest digits, the point moved after the first
     * (dividing by a power of ten first turns 0.0049 into 4.8999...) */
    Digits d = shortest_digits(v);
    int exp10 = v == 0 ? 0 : d.point - 1;
    d.point = 1;
    if (_usesSignificant) round_digits(&d, (int)_maxSig - 1, _rounding, neg);
    else if (_maxFracSet) round_digits(&d, (int)_maxFrac, _rounding, neg);
    if (d.point > 1) {   /* rounded up to 10 */
        exp10++;
        d.point = 1;
    }
    while (d.n > 1 && d.digits[d.n - 1] == '0') d.n--;
    int least = _usesSignificant ? (int)_minSig - 1 : _minFracSet ? (int)_minFrac : 0;
    NSMutableString *s = [NSMutableString stringWithFormat:@"%c", d.digits[0]];
    if (d.n > 1 || least > 0 || _alwaysShowsDecimal) [s appendString:self.decimalSeparator];
    for (int i = 1; i < d.n || i <= least; i++) [s appendFormat:@"%c", i < d.n ? d.digits[i] : '0'];
    [s appendFormat:@"%@%@%0*d", self.exponentSymbol, exp10 < 0 ? self.minusSign : _exponentPlus ? self.plusSign : @"", (int)MAX(_minExponent, 1),
                    abs(exp10)];
    return s;
}
- (NSString *)_spelled:(double)v {
    double ip = floor(v);
    NSMutableString *s = [NSMutableString stringWithString:spell_integer((unsigned long long)ip)];
    if (v != ip) {
        Digits d = shortest_digits(v);
        [s appendString:@" point"];
        /* the fraction's leading zeros are spoken too (0.0049: point zero zero four nine) */
        for (int i = d.point; i < 0; i++) [s appendString:@" zero"];
        for (int i = MAX(d.point, 0); i < d.n; i++) [s appendFormat:@" %s", ones_words[d.digits[i] - '0']];
    }
    return s;
}
- (NSString *)_ordinal:(double)v {
    long long n = llround(v);
    const char *suf = "th";
    if (n % 100 < 11 || n % 100 > 13) {
        if (n % 10 == 1) suf = "st";
        else if (n % 10 == 2) suf = "nd";
        else if (n % 10 == 3) suf = "rd";
    }
    NSNumberFormatter *plain = [NSNumberFormatter new];
    plain.locale = _locale;
    plain.numberStyle = NSNumberFormatterDecimalStyle;
    plain.maximumFractionDigits = 0;
    return [[plain stringFromNumber:@(n)] stringByAppendingString:@(suf)];
}

- (NSString *)stringFromNumber:(NSNumber *)number {
    if (!number) return _nilSymbol;
    if (isnan(number.doubleValue)) return self.notANumberSymbol;
    NSNumber *mult = self.multiplier;
    if (_roundingBehavior && isfinite(number.doubleValue))
        number = [[NSDecimalNumber decimalNumberWithDecimal:number.decimalValue] decimalNumberByRoundingAccordingToBehavior:_roundingBehavior];
    double v = number.doubleValue;
    /* the own digits of a decimal number or a large whole one, which a double would round */
    NSString *exact = nil;
    if ([number isKindOfClass:[NSDecimalNumber class]] || !CFNumberIsFloatType((__bridge CFNumberRef)number)) {
        NSDecimal product, a = number.decimalValue, b = mult ? mult.decimalValue : a;
        if (!mult) exact = number.stringValue;
        else if (!NSDecimalMultiply(&product, &a, &b, NSRoundPlain)) exact = NSDecimalString(&product, nil);
    }
    if (mult) v *= mult.doubleValue;
    if (isinf(v)) return v > 0 ? self.positiveInfinitySymbol : self.negativeInfinitySymbol;
    if (v == 0 && _zeroSymbol) return _zeroSymbol;
    BOOL neg = signbit(v) && v != 0;
    double a = fabs(v);
    NSString *body;
    switch (_style) {
    case NSNumberFormatterScientificStyle: body = [self _scientific:a negative:neg]; break;
    case NSNumberFormatterSpellOutStyle: body = [self _spelled:a]; break;
    case NSNumberFormatterOrdinalStyle: body = [self _ordinal:a]; break;
    default: body = _exponentPattern ? [self _scientific:a negative:neg] : [self _body:a exact:exact negative:neg]; break;
    }
    if (_style == NSNumberFormatterSpellOutStyle) return neg ? [@"minus " stringByAppendingString:body] : body;
    if (_style == NSNumberFormatterOrdinalStyle) return neg ? [self.minusSign stringByAppendingString:body] : body;
    /* (a negative value that rounds to zero keeps its sign, as ICU writes
     * it: "-0", "-$0.00") */
    if (_style == NSNumberFormatterCurrencyPluralStyle) {
        NSString *code = self.currencyCode, *name = code;
        for (size_t i = 0; i < sizeof currency_names / sizeof *currency_names; i++)
            /* singular only for a bare 1: "1.00 US dollars", as CLDR's plural rules count shown decimals */
            if ([code isEqualToString:@(currency_names[i][0])]) name = @(currency_names[i][[body isEqualToString:@"1"] ? 1 : 2]);
        return [NSString stringWithFormat:@"%@%@ %@", neg ? self.minusSign : @"", body, name];
    }
    NSArray *aff = [self _affixesNegative:neg spaced:YES];
    NSString *out = [NSString stringWithFormat:@"%@%@%@", aff[0], body, aff[1]];
    if (_formatWidth > 0 && (NSInteger)out.length < _formatWidth) {
        NSMutableString *pad = [NSMutableString string];
        while ((NSInteger)(pad.length + out.length) < _formatWidth) [pad appendString:self.paddingCharacter];
        NSUInteger at = _padPosition == NSNumberFormatterPadBeforePrefix ? 0 : _padPosition == NSNumberFormatterPadAfterPrefix ? [aff[0] length]
                      : _padPosition == NSNumberFormatterPadBeforeSuffix ? out.length - [aff[1] length] : out.length;
        out = [NSString stringWithFormat:@"%@%@%@", [out substringToIndex:at], pad, [out substringFromIndex:at]];
    }
    return out;
}
- (NSString *)stringForObjectValue:(id)obj {
    if (!obj) return _nilSymbol;
    if ([obj isKindOfClass:[NSNumber class]]) return [self stringFromNumber:obj];
    return nil;
}
+ (NSString *)localizedStringFromNumber:(NSNumber *)num numberStyle:(NSNumberFormatterStyle)style {
    NSNumberFormatter *f = [NSNumberFormatter new];
    f.numberStyle = style;
    return [f stringFromNumber:num];
}

/* ---- parsing ---- */

- (NSNumber *)numberFromString:(NSString *)string {
    if (!string) return nil;
    NSMutableString *s = [string mutableCopy];
    if (_lenient)
        [s setString:[s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
    if (_zeroSymbol && [s isEqualToString:_zeroSymbol]) return _generatesDecimal ? NSDecimalNumber.zero : @0;
    if ([s isEqualToString:self.notANumberSymbol]) return NSDecimalNumber.notANumber;
    if (_allowsFloats && !_generatesDecimal) {
        if ([s isEqualToString:self.positiveInfinitySymbol]) return @(INFINITY);
        if ([s isEqualToString:self.negativeInfinitySymbol]) return @(-INFINITY);
    }
    if (_style == NSNumberFormatterSpellOutStyle || _style == NSNumberFormatterOrdinalStyle) {
        if (_style == NSNumberFormatterOrdinalStyle) {
            for (NSString *suf in @[ @"st", @"nd", @"rd", @"th" ])
                if ([s hasSuffix:suf]) { [s deleteCharactersInRange:NSMakeRange(s.length - 2, 2)]; break; }
        } else {
            return nil;
        }
    }
    BOOL neg = NO, matched = NO;
    for (int sign = 1; sign >= 0 && !matched; sign--) {
        NSArray *aff = [self _affixesNegative:sign == 1 spaced:YES];
        NSString *pre = aff[0], *suf = aff[1];
        if ((pre.length || suf.length) && [s hasPrefix:pre] && [s hasSuffix:suf] && s.length >= pre.length + suf.length) {
            [s setString:[s substringWithRange:NSMakeRange(pre.length, s.length - pre.length - suf.length)]];
            neg = sign == 1;
            matched = YES;
        }
    }
    if (!matched && [s hasPrefix:self.minusSign]) {
        [s deleteCharactersInRange:NSMakeRange(0, self.minusSign.length)];
        neg = YES;
    } else if (!matched && [s hasPrefix:self.plusSign]) {
        [s deleteCharactersInRange:NSMakeRange(0, self.plusSign.length)];
    }
    if (_lenient) {
        [s setString:[s stringByReplacingOccurrencesOfString:self.currencySymbol withString:@""]];
        [s setString:[s stringByReplacingOccurrencesOfString:self.percentSymbol withString:@""]];
        [s setString:[s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
    }
    NSString *g = [self _isCurrency] ? self.currencyGroupingSeparator : self.groupingSeparator;
    if (g.length && (_lenient || self.usesGroupingSeparator)) [s setString:[s stringByReplacingOccurrencesOfString:g withString:@""]];
    NSString *dsep = [self _isCurrency] ? self.currencyDecimalSeparator : self.decimalSeparator;
    if (dsep.length && ![dsep isEqualToString:@"."]) {
        if ([s rangeOfString:@"."].location != NSNotFound) return nil;
        [s setString:[s stringByReplacingOccurrencesOfString:dsep withString:@"."]];
    }
    BOOL exponents = _style == NSNumberFormatterScientificStyle || _exponentPattern || _lenient;
    if (exponents)
        [s setString:[s stringByReplacingOccurrencesOfString:self.exponentSymbol withString:@"e"]];
    const char *c = s.UTF8String;
    if (!c || !*c) return nil;
    for (const char *p = c; *p; p++)
        if (!((*p >= '0' && *p <= '9') || *p == '.' || ((*p == 'e' || *p == '-' || *p == '+') && exponents)))
            return nil;
    char *end = NULL;
    double v = strtod(c, &end);
    if (!end || *end) return nil;
    NSNumber *mult = self.multiplier;
    if (mult.doubleValue == 0) mult = nil;
    /* decimals and long whole numbers keep the digits a double would round */
    NSDecimalNumber *exact = nil;
    if (_generatesDecimal || (!mult && !strpbrk(c, ".e"))) {
        NSDecimal value = [NSDecimalNumber decimalNumberWithString:neg ? [@"-" stringByAppendingString:s] : s].decimalValue, by, quotient;
        if (mult) {
            by = mult.decimalValue;
            if (NSDecimalDivide(&quotient, &value, &by, NSRoundPlain) <= NSCalculationLossOfPrecision) value = quotient;
        }
        exact = [NSDecimalNumber decimalNumberWithDecimal:value];
    }
    if (neg) v = -v;
    if (mult) v /= mult.doubleValue;
    if (!_allowsFloats && v != floor(v)) return nil;
    if (_minimum && v < _minimum.doubleValue) return nil;
    if (_maximum && v > _maximum.doubleValue) return nil;
    if (_generatesDecimal) return exact;
    if (v == floor(v) && fabs(v) < 9.2e18) return exact ? @(exact.longLongValue) : @((long long)v);
    return @(v);
}
static NSString *const invalid_number = @"Formatting error.";
- (BOOL)getObjectValue:(id *)obj forString:(NSString *)string errorDescription:(NSString **)error {
    NSNumber *n = [self numberFromString:string];
    if (obj) *obj = n;
    if (!n && error) *error = invalid_number;
    return n != nil;
}
/* The longest number at the start of the range, whose length is set to its;
 * with no range the string must be a number and nothing else. */
- (BOOL)getObjectValue:(id *)obj forString:(NSString *)string range:(NSRange *)range error:(NSError **)error {
    NSNumber *n = nil;
    if (!range) {
        n = [self numberFromString:string];
    } else {
        NSUInteger start = MIN(range->location, string.length), length = MIN(range->length, string.length - start);
        for (; length > 0 && !(n = [self numberFromString:[string substringWithRange:NSMakeRange(start, length)]]); length--) {}
        if (n) *range = NSMakeRange(start, length);
    }
    if (n && obj) *obj = n;
    if (!n && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFormattingError userInfo:string ? @{@"NSInvalidValue" : string} : nil];
    return n != nil;
}

/* ---- typing ---- */

- (BOOL)isPartialStringValidationEnabled { return _validatesPartial; }
- (void)setPartialStringValidationEnabled:(BOOL)b { _validatesPartial = b; }
/* Whether what is typed so far has only characters a number here may have. */
- (BOOL)isPartialStringValid:(NSString *)partial newEditingString:(NSString **)replacement errorDescription:(NSString **)error {
    if (!_validatesPartial) return YES;
    NSMutableString *all = [NSMutableString stringWithString:@"0123456789"];
    for (NSString *s in @[ self.minusSign, self.plusSign, self.groupingSeparator, _allowsFloats ? self.decimalSeparator : @"",
                           _allowsFloats && (_style == NSNumberFormatterScientificStyle || _exponentPattern) ? self.exponentSymbol : @"",
                           self.positivePrefix, self.positiveSuffix, self.negativePrefix, self.negativeSuffix, _zeroSymbol ?: @"" ])
        [all appendString:s];
    NSCharacterSet *others = [NSCharacterSet characterSetWithCharactersInString:all].invertedSet;
    if ([partial rangeOfCharacterFromSet:others].location == NSNotFound) return YES;
    if (replacement) *replacement = nil;
    if (error) *error = invalid_number;
    return NO;
}

/* ---- behaviour, and the ways of before Mac OS X 10.4 ---- */

+ (NSNumberFormatterBehavior)defaultFormatterBehavior { return default_behavior; }
+ (void)setDefaultFormatterBehavior:(NSNumberFormatterBehavior)b { default_behavior = b ?: NSNumberFormatterBehavior10_4; }
- (NSNumberFormatterBehavior)formatterBehavior { return _behavior ?: default_behavior; }
- (void)setFormatterBehavior:(NSNumberFormatterBehavior)b { _behavior = b; }
- (NSFormattingContext)formattingContext { return _context; }
- (void)setFormattingContext:(NSFormattingContext)c { _context = c; }
- (NSNumberFormatterPadPosition)paddingPosition { return _padPosition; }
- (void)setPaddingPosition:(NSNumberFormatterPadPosition)p { _padPosition = p; }
- (BOOL)hasThousandSeparators { return self.usesGroupingSeparator; }
- (void)setHasThousandSeparators:(BOOL)b { self.usesGroupingSeparator = b; }
- (NSString *)thousandSeparator { return self.groupingSeparator; }
- (void)setThousandSeparator:(NSString *)s { self.groupingSeparator = s; }
- (BOOL)localizesFormat { return _localizesFormat; }
- (void)setLocalizesFormat:(BOOL)b { _localizesFormat = b; }
- (NSDecimalNumberHandler *)roundingBehavior { return _roundingBehavior ?: NSDecimalNumberHandler.defaultDecimalNumberHandler; }
- (void)setRoundingBehavior:(NSDecimalNumberHandler *)b { _roundingBehavior = b; }

/* ---- attributed text ---- */

#define TEXT_ATTRIBUTES(Name, which)                                                                                 \
    - (NSDictionary *)textAttributesFor##Name { return _attributes[which]; }                                         \
    - (void)setTextAttributesFor##Name:(NSDictionary *)a { _attributes[which] = [a copy]; }
TEXT_ATTRIBUTES(PositiveValues, POSITIVE_VALUES)
TEXT_ATTRIBUTES(NegativeValues, NEGATIVE_VALUES)
TEXT_ATTRIBUTES(Zero, ZERO)
TEXT_ATTRIBUTES(Nil, NIL)
TEXT_ATTRIBUTES(NotANumber, NOT_A_NUMBER)
TEXT_ATTRIBUTES(PositiveInfinity, PLUS_INFINITY)
TEXT_ATTRIBUTES(NegativeInfinity, MINUS_INFINITY)
#define ATTRIBUTED(Name, ivar, text)                                                                                 \
    - (NSAttributedString *)attributedStringFor##Name { return ivar ?: [[NSAttributedString alloc] initWithString:text]; } \
    - (void)setAttributedStringFor##Name:(NSAttributedString *)s { ivar = [s copy]; }
ATTRIBUTED(Zero, _attributedZero, [self stringFromNumber:@0])
ATTRIBUTED(Nil, _attributedNil, self.nilSymbol)
ATTRIBUTED(NotANumber, _attributedNaN, self.notANumberSymbol)
- (NSAttributedString *)attributedStringForObjectValue:(id)obj withDefaultAttributes:(NSDictionary *)defaults {
    if (obj && ![obj isKindOfClass:[NSNumber class]]) return nil;
    double v = [obj doubleValue];
    int kind = !obj ? NIL : isnan(v) ? NOT_A_NUMBER : isinf(v) ? (v > 0 ? PLUS_INFINITY : MINUS_INFINITY) : v == 0 ? ZERO
             : v < 0 ? NEGATIVE_VALUES : POSITIVE_VALUES;
    NSAttributedString *set = kind == ZERO ? _attributedZero : kind == NIL ? _attributedNil : kind == NOT_A_NUMBER ? _attributedNaN : nil;
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:defaults ?: @{}];
    [all addEntriesFromDictionary:_attributes[kind] ?: @{}];
    if (!set) return [[NSAttributedString alloc] initWithString:[self stringForObjectValue:obj] ?: @"" attributes:all];
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] initWithString:set.string attributes:all];
    [set enumerateAttributesInRange:NSMakeRange(0, set.length) options:0
                         usingBlock:^(NSDictionary *a, NSRange r, BOOL *stop) { [out addAttributes:a range:r]; }];
    return out;
}
@end
