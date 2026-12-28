/* A compiled regular expression, shared by NSRegularExpressionParser.m (which
 * makes it), NSRegularExpressionMatcher.m (which runs it) and
 * NSRegularExpression.m. */
#import "FoundationInternal.h"

enum {
    OP_CHAR, OP_ANY, OP_CLASS, OP_ASSERT, OP_SPLIT, OP_JMP, OP_SAVE, OP_BACKREF, OP_LOOK, OP_ATOMIC,
    OP_SUBEND, OP_MARK, OP_PROGRESS, OP_MATCH,
};
enum { A_BOL, A_EOL, A_MBOL, A_MEOL, A_STRBEG, A_STREND, A_STRENDNL, A_WORDB, A_NWORDB, A_SEARCHSTART };
enum { L_AHEAD, L_NAHEAD, L_BEHIND, L_NBEHIND };

typedef struct {
    uint8_t op, flag;     /* flag: case-insensitive, dot-all, look kind, ... */
    int32_t a, b;         /* operands */
} Inst;

/* character sets */
enum { CI_RANGE, CI_DIGIT, CI_WORD, CI_SPACE, CI_HSPACE, CI_LETTER, CI_UPPER, CI_LOWER, CI_PUNCT, CI_SYMBOL,
       CI_MARK, CI_ANY, CI_ASCII, CI_ALNUM, CI_CNTRL, CI_XDIGIT, CI_GRAPH, CI_PRINT, CI_SET };
typedef struct {
    uint8_t kind, neg;
    uint32_t lo, hi;      /* CI_RANGE; CI_SET: lo is a nested set's index */
} ClassItem;
typedef struct {
    ClassItem *items;
    int n, cap;
    int neg, icase;
} CharClass;

typedef struct {
    Inst *code;
    int ncode, capcode;
    CharClass *classes;
    int nclasses, capclasses;
    int ngroups;          /* capture groups, not counting group 0 */
    int ncounters;
    NSMutableArray<NSString *> *names; /* names[i] names group i+1, or @"" */
    int anchored;         /* starts with \A (or ^ outside multi-line mode) */
    int unix_lines;
} BNRegexProgram;

BNRegexProgram *BNRegexCompile(NSString *pattern, NSRegularExpressionOptions options, NSString **error);
void BNRegexFree(BNRegexProgram *pg);
int BNRegexSearch(const BNRegexProgram *pg, const unichar *s, int n, int start, int anchored_only, NSRange *ranges, int *timed_out);
uint32_t BNRegexFold(uint32_t c);

@interface NSRegularExpression (BNGroups)
- (NSInteger)_bn_groupNamed:(NSString *)name;
@end
