#!/usr/bin/env python3
"""Compile Metal shading language source for bitten's Metal device.

    source.py [--gpu] SOURCE OUTDIR CACHEDIR [CLANG] [-DNAME=VALUE...]

The language is C++14 with address spaces, [[attributes]] and entry points
marked vertex, fragment and kernel. This reads the source, preprocessed, as
far as its declarations: it records what the attributes say, takes out what
C++ does not have, and writes, for each entry point, a function that fills
its arguments from the bindings and one that describes them (shader_abi.h).
clang compiles that with metal_stdlib.h, the standard library, into
OUTDIR/shaders.so.

With --gpu the shaders are for Vulkan: shaders.so only describes them, and
translate.py makes of each entry point OUTDIR/<name>.spv, with what the
renderer has to know about it in OUTDIR/<name>.txt. Errors, in terms of the source's own lines, are left in
OUTDIR/error.txt, and the exit status is 1.

metal_stdlib.h is compiled once for each clang, processor and version of it, into
CACHEDIR."""
import hashlib
import itertools
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# A vector read through a pointer need not be aligned: a GPU does not mind.
FLAGS = ['-std=gnu++17', '-O2', '-fPIC', '-fdeclspec', '-march=native', '-fno-exceptions', '-fno-rtti', '-fno-math-errno',
         '-fno-trapping-math', '-ffp-contract=off', '-fno-strict-aliasing', '-fwrapv', '-fno-strict-float-cast-overflow',
         '-ftrivial-auto-var-init=zero', '-fvisibility=hidden', '-fno-stack-protector', '-fmax-type-align=4', '-nostdinc++', '-w',
         '-Wno-c++11-narrowing', '-Wno-error']

# For a GPU: LLVM IR for a machine without particulars, with every call inlined.
GPU_FLAGS = [f for f in FLAGS if f not in ('-fPIC', '-march=native', '-fvisibility=hidden')] + [
    '-target', 'spir64-unknown-unknown', '-DBN_GPU=1', '-ffreestanding', '-fno-vectorize', '-fno-slp-vectorize', '-mllvm', '-inline-threshold=100000000', '-mllvm', '-inlinecold-threshold=100000000',
    '-mllvm', '-inline-cold-callsite-threshold=100000000']

# What the language defines before the source begins, for its #if lines.
MACROS = '''#define __METAL__ 1
#define __METAL_MACOS__ 1
#define __METAL_VERSION__ %d
#define METAL_FUNC inline
#define MAXFLOAT 3.40282346638528859812e+38F
#define HUGE_VALF __builtin_inff()
#define INFINITY __builtin_inff()
#define NAN __builtin_nanf("")
#define FLT_DIG 6
#define FLT_MANT_DIG 24
#define FLT_MAX 3.40282346638528859812e+38F
#define FLT_MIN 1.17549435082228750797e-38F
#define FLT_EPSILON 1.1920928955078125e-7F
#define HALF_MAX 65504.0h
#define HALF_MIN 6.103515625e-5h
#define HALF_EPSILON 0.0009765625h
#define INT_MAX 2147483647
#define INT_MIN (-2147483647 - 1)
#define UINT_MAX 4294967295u
#define SHRT_MAX 32767
#define SHRT_MIN (-32768)
#define USHRT_MAX 65535
#define CHAR_BIT 8
#define assert(x) ((void)0)
#define static_assert_ static_assert
''' + ''.join('#define %s_F %sF\n#define %s_H %sh\n' % (n, v, n, v) for n, v in [
    ('M_E', '2.71828182845904523536028747135266250'), ('M_LOG2E', '1.44269504088896340735992468100189214'),
    ('M_LOG10E', '0.434294481903251827651128918916605082'), ('M_LN2', '0.693147180559945309417232121458176568'),
    ('M_LN10', '2.30258509299404568401799145468436421'), ('M_PI', '3.14159265358979323846264338327950288'),
    ('M_PI_2', '1.57079632679489661923132169163975144'), ('M_PI_4', '0.785398163397448309615660845819875721'),
    ('M_1_PI', '0.318309886183790671537767526745028724'), ('M_2_PI', '0.636619772367581343075535053490057448'),
    ('M_2_SQRTPI', '1.12837916709551257389615890312154517'), ('M_SQRT2', '1.41421356237309504880168872420969808'),
    ('M_SQRT1_2', '0.707106781186547524400844362104849039')])


class Failed(Exception):
    """The source does not compile; the text says why."""


# ---- the standard library ----

def swizzles(n):
    """The members .xy, .zyx, .rgba...: properties, so that they read as and are set from ordinary vectors."""
    out = []
    for letters in ('xyzw', 'rgba'):
        for k in (2, 3, 4):
            for pick in itertools.product(range(n), repeat=k):
                name = ''.join(letters[i] for i in pick)
                elements = ', '.join('xyzw'[i] for i in pick)
                puts = ' '.join('%s = v.%s;' % ('xyzw'[i], 'xyzw'[j]) for j, i in enumerate(pick))
                out.append('BN_FN constexpr vec<T, %d> bn_g_%s() const { return BN_CONST ? vec<T, %d>(%s) : bn_shuffle<%s>(); } '
                           'BN_FN vec<T, %d> bn_p_%s(vec<T, %d> v) { %s return v; } __declspec(property(get=bn_g_%s, put=bn_p_%s)) vec<T, %d> %s;'
                           % (k, name, k, elements, ', '.join(map(str, pick)), k, name, k, puts, name, name, k, name))
    return ''.join(out)


SHUFFLE = {
    'vec': 'template<int... I> BN_FN vec<T, int(sizeof...(I))> bn_shuffle() const { '
           'return vec<T, int(sizeof...(I))>::bn_make(__builtin_shufflevector(bn_v, bn_v, I...)); }',
    'packed_vec': 'template<int... I> BN_FN vec<T, int(sizeof...(I))> bn_shuffle() const { return vec<T, int(sizeof...(I))>((&x)[I]...); }',
}


def standard_library():
    text = open(os.path.join(HERE, 'metal_stdlib.h')).read()
    abi = open(os.path.join(HERE, 'shader_abi.h')).read()
    text = text.replace('#include "shader_abi.h"', abi)
    kind = [None]

    def fill(m):
        if m.group(1):
            kind[0] = m.group(1)
            return m.group(0)
        return SHUFFLE[kind[0]] + swizzles(int(m.group(2)))
    return re.sub(r'\b(packed_vec|vec)<T, \d> \{|BN_SWIZZLES\((\d)\)(?!\s*are)', fill, text)


def run(args, **kw):
    return subprocess.run(args, stdin=subprocess.DEVNULL if 'input' not in kw else None, capture_output=True, text=True, **kw)


def precompiled(clang, cache, flags):
    """The standard library, compiled: (the file, the key that names it)."""
    version = run([clang, '--version']).stdout
    try:
        cpu = [line for line in open('/proc/cpuinfo') if line.startswith(('flags', 'model name'))][:2]
    except OSError:
        cpu = []
    h = hashlib.sha256()
    for part in [version, ''.join(cpu), ' '.join(flags)] + [open(os.path.join(HERE, f)).read() for f in ('metal_stdlib.h', 'shader_abi.h', 'source.py')]:
        h.update(part.encode())
    path = os.path.join(cache, 'stdlib-%s.pch' % h.hexdigest()[:16])
    if not os.path.exists(path):
        os.makedirs(cache, exist_ok=True)
        # clang checks that the text behind a precompiled header is unchanged, so it stays
        header = path[:-4] + '.h'
        scratch = '%s.%d' % (header, os.getpid())
        with open(scratch, 'w') as f:
            f.write(standard_library())
        if not os.path.exists(header):
            os.rename(scratch, header)
        else:
            os.remove(scratch)
        out = '%s.%d' % (path, os.getpid())
        r = run([clang] + flags + ['-x', 'c++-header', header, '-o', out])
        if r.returncode:
            raise SystemExit('source.py: the standard library does not compile:\n' + r.stderr)
        os.rename(out, path)
    return path


# ---- tokens ----

TOKEN = re.compile(r'''(?P<line>^\#[^\n]*)|(?P<space>\s+|//[^\n]*|/\*.*?\*/)|(?P<str>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')
|(?P<num>(?:0[xX][0-9a-fA-F']+[uUlL]*|(?:\d[\d']*\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[a-zA-Z0-9_]*))
|(?P<id>[A-Za-z_]\w*)|(?P<op>::|->|\+\+|--|<<=|>>=|&&|\|\||[-+*/%&|^!=<>]=|.)''', re.M | re.S | re.X)
OPEN = {'(': ')', '[': ']', '{': '}'}
SPACES = {'device', 'thread', 'threadgroup', 'constant', 'threadgroup_imageblock'}
ASSIGNS = {'=', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '<<=', '>>=', '++', '--'}
SWIZZLE = re.compile(r'[xyzw]{2,4}$|[rgba]{2,4}$')
STAGES = {'vertex': 'BN_VERTEX', 'fragment': 'BN_FRAGMENT', 'kernel': 'BN_KERNEL'}


class Source:
    """A program's tokens, edited in place."""

    def __init__(self, text):
        self.kind, self.text = [], []
        for m in TOKEN.finditer(text):
            self.kind.append(m.lastgroup)
            self.text.append(m.group())
        self.match = {}
        stack = []
        for i, (k, t) in enumerate(zip(self.kind, self.text)):
            if k != 'op':
                continue
            if t in OPEN:
                stack.append(i)
            elif t in ')]}':
                while stack:
                    o = stack.pop()
                    if OPEN[self.text[o]] == t:
                        self.match[o] = i
                        break

    def solid(self, a, b):
        """The indices of the tokens in [a, b) that are not space."""
        return [i for i in range(a, b) if self.kind[i] not in ('space', 'line') and self.text[i]]

    def after(self, i):
        """The text of the next token that is not space."""
        return next((self.text[j] for j in range(i + 1, len(self.text)) if self.kind[j] not in ('space', 'line') and self.text[j]), '')

    def blank(self, a, b):
        for i in range(a, b):
            if self.kind[i] != 'line':
                self.text[i] = '\n' * self.text[i].count('\n') or (' ' if self.kind[i] == 'space' else '')

    def join(self, indices):
        out = ''
        for i in indices:
            t = self.text[i]
            if out and (out[-1].isalnum() or out[-1] == '_') and (t[0].isalnum() or t[0] == '_'):
                out += ' '
            out += t
        return out


class Declared:
    """A name with its type and attributes: a field, a parameter or a global."""
    def __init__(self):
        self.type = self.name = self.array = self.value = ''
        self.attributes = {}
        self.pointer = self.reference = False


class Program:
    def __init__(self, text):
        self.s = Source(text)
        self.records = {}      # qualified name -> [Declared]
        self.unnamed = {}      # the same -> names like swizzles in unnamed records inside it
        self.aliases = {}
        self.entries = []      # (stage, name, scope, return type, [Declared], attributes)
        self.constants = []    # function constants: Declared
        self.derived = []      # (name, expression): globals computed from them
        self.dependent = set()
        self.seen = set()
        self.scope(0, len(self.s.text), [], 'namespace')
        self.words()

    # ---- the declarations ----

    def attributes(self, a, b):
        """The attributes in [a, b), taken out of the source."""
        s, found, i = self.s, {}, a
        while i < b:
            if s.text[i] == '[' and i + 1 < b and s.text[i + 1] == '[' and i in s.match:
                end = s.match[i]
                inner = s.solid(i + 2, end - 1)
                j = 0
                while j < len(inner):
                    if s.kind[inner[j]] == 'id':
                        name = s.text[inner[j]]
                        value = ''
                        if j + 1 < len(inner) and s.text[inner[j + 1]] == '(':
                            close = s.match[inner[j + 1]]
                            value = s.join(s.solid(inner[j + 1] + 1, close))
                            while j < len(inner) and inner[j] < close:
                                j += 1
                        found[name] = value
                    j += 1
                s.blank(i, end + 1)
                i = end
            i += 1
        return found

    def scope(self, a, b, path, kind):
        s, i = self.s, a
        while i < b:
            t = s.text[i]
            if s.kind[i] in ('space', 'line') or t == ';' or not t:
                i += 1
                continue
            if kind == 'record' and t in ('public', 'private', 'protected'):
                s.text[i] = 'public'       # the glue reaches every member
                while i < b and s.text[i] != ':':
                    i += 1
                i += 1
                continue
            i = self.declaration(i, b, path, kind)

    def declaration(self, a, b, path, kind):
        """Handle the declaration at a and return where the next begins."""
        s, i = self.s, a
        params = body = equals = None
        while i < b:
            t = s.text[i]
            if t == ';':
                break
            if t == '=' and params is None:
                equals = i
            if t == '(' and equals is None and params is None:
                before = s.solid(a, i)
                if before and s.text[before[-1]] not in ('alignas', 'decltype', '__attribute__', '__declspec'):
                    params = i
            if t == '{' and equals is None:
                body = i
                head = [s.text[j] for j in s.solid(a, i)]
                if 'namespace' in head:
                    name = [h for h in head if h != 'namespace']
                    self.scope(i + 1, s.match.get(i, b), path + name[-1:], 'namespace')
                    return s.match.get(i, b) + 1
                if head[:1] == ['extern']:
                    self.scope(i + 1, s.match.get(i, b), path, 'namespace')
                    return s.match.get(i, b) + 1
                if params is None and 'enum' not in head and any(k in head for k in ('struct', 'class', 'union')):
                    self.record(a, i, path)
                elif params is not None:
                    end = s.match.get(i, b)
                    self.function(a, params, i, end, path)
                    return end + 1
            if t in OPEN and i in s.match:
                i = s.match[i]
            i += 1
        end = i
        if body is None or equals is not None:
            self.plain(a, end, path, kind, params)
        return end + 1

    def record(self, a, brace, path):
        s = self.s
        head = s.solid(a, brace)
        texts = [s.text[j] for j in head]
        at = next(k for k, t in enumerate(texts) if t in ('struct', 'class', 'union'))
        name = ''
        for j in head[at + 1:]:
            if s.text[j] in (':', '<'):
                break
            if s.kind[j] == 'id' and s.text[j] not in ('alignas', 'final'):
                name = s.text[j]
        self.attributes(a, brace)
        if not name and 'typedef' in texts:
            name = next((s.text[j] for j in s.solid(s.match.get(brace, brace) + 1, len(s.text))[:1]), '')
        inner = path + [name]
        self.records['::'.join(inner)] = []
        if texts[at] == 'class':
            s.text[brace] = '{public:'
        close = s.match.get(brace, brace)
        self.scope(brace + 1, close, inner, 'record')
        names = self.unnamed.pop('::'.join(inner), []) + [f.name for f in self.records['::'.join(inner)] if SWIZZLE.match(f.name)]
        if not name and s.after(close) == ';':     # its fields are the outer record's
            self.unnamed.setdefault('::'.join(path), []).extend(names)
        elif names and close != brace:
            s.text[close] = ''.join('constexpr auto &bn_g_%s() { return %s; } constexpr const auto &bn_g_%s() const { return %s; } '
                                    % (n, n, n, n) for n in dict.fromkeys(names)) + s.text[close]

    def declared(self, a, b):
        """The name, type and attributes in [a, b), one declarator."""
        s, d = self.s, Declared()
        d.attributes = self.attributes(a, b)
        tokens = s.solid(a, b)
        depth = 0
        for k, i in enumerate(tokens):
            if s.text[i] == '=' and not depth:
                d.value = s.join(tokens[k + 1:])
                tokens = tokens[:k]
                break
            depth += {'<': 1, '>': -1, '(': 1, ')': -1}.get(s.text[i], 0)
        array = len(tokens)
        while array and s.text[tokens[array - 1]] == ']':
            array = next(k for k, i in enumerate(tokens) if s.match.get(i) == tokens[array - 1])
        d.array = s.join(tokens[array:])
        tokens = tokens[:array]
        if tokens and s.text[tokens[-1]] == ')':   # T (&name)[n]
            o = next(k for k, i in enumerate(tokens) if s.match.get(i) == tokens[-1])
            d.reference = True
            d.name = s.text[tokens[-2]]
            tokens = tokens[:o]
        elif len(tokens) > 1 and s.kind[tokens[-1]] == 'id':
            d.name = s.text[tokens[-1]]
            tokens = tokens[:-1]
        while tokens and s.text[tokens[-1]] in ('&', '*', '&&', 'const', 'restrict', '__restrict'):
            d.pointer |= s.text[tokens[-1]] == '*'
            d.reference |= s.text[tokens[-1]] == '&'
            tokens = tokens[:-1]
        d.type = self.unspaced(tokens)
        return d

    def unspaced(self, tokens):
        s = self.s
        return s.join([i for i in tokens if s.text[i] not in SPACES | {'const', 'volatile', 'static', 'constexpr', 'inline'}])

    def split(self, a, b):
        """[a, b) at its top-level commas."""
        s, parts, start, i, angle = self.s, [], a, a, 0
        while i < b:
            t = s.text[i]
            if t in OPEN and i in s.match:
                i = s.match[i]
            elif t == '<':
                angle += 1
            elif t == '>':
                angle -= 1
            elif t == ',' and angle <= 0:
                parts.append((start, i))
                start = i + 1
            i += 1
        if s.solid(start, b):
            parts.append((start, b))
        return parts

    def plain(self, a, end, path, kind, params):
        """A declaration without a body: a field, a global, an alias, a prototype."""
        s = self.s
        tokens = s.solid(a, end)
        if not tokens:
            return
        first = s.text[tokens[0]]
        if first == 'using' or first == 'typedef':
            texts = [s.text[i] for i in tokens]
            if first == 'using' and '=' in texts:
                self.aliases[texts[1]] = self.unspaced(tokens[texts.index('=') + 1:])
            elif first == 'typedef' and len(tokens) > 2 and '{' not in texts:
                self.aliases[texts[-1]] = self.unspaced(tokens[1:-1])
            return
        if first in ('friend', 'template', 'enum', 'static_assert') or (params is not None and kind == 'record'):
            self.attributes(a, end)
            return
        if params is not None:
            self.attributes(a, end)
            self.make_inline(a, params)
            return
        if kind == 'record':
            parts = self.split(a, end)
            fields = [self.declared(*parts[0])]
            for p in parts[1:]:
                f = self.declared(*p)
                if not f.name:
                    f.name, f.type = f.type, ''
                f.type = fields[0].type
                fields.append(f)
            self.records.setdefault('::'.join(path), []).extend(f for f in fields if f.name)
            return
        had = {s.text[i] for i in tokens}
        d = self.declared(a, end)
        if 'function_constant' in d.attributes:
            self.constants.append(d)
            self.dependent.add(d.name)
            s.blank(a, end)
            s.text[a] = 'BN_CONSTANT(%s, %s)' % (d.name, d.type)
        elif 'constant' in had and d.value and not d.array and self.uses_constants(d.value):
            self.derived.append((d.name, re.sub(r'is_function_constant_defined\((\w+)\)', r'bool(bn_defined_\1)', d.value)))
            self.dependent.add(d.name)
            s.blank(a, end)
            s.text[a] = 'BN_DERIVED(%s, %s)' % (d.name, d.type)

    def uses_constants(self, expression):
        return any(w in self.dependent for w in re.findall(r'[A-Za-z_]\w*', expression))

    def function(self, a, params, body, end, path):
        s = self.s
        tokens = s.solid(a, params)
        stage = next((s.text[i] for i in tokens if s.text[i] in STAGES), None)
        if stage:
            at = next(i for i in tokens if s.text[i] in STAGES)
            attributes = self.attributes(a, params)
            attributes.update(self.attributes(s.match[params], body))
            s.text[at] = 'inline'
            tokens = [i for i in s.solid(a, params) if i != at]
            if 'template' in [s.text[i] for i in tokens]:
                return
            name = s.text[tokens[-1]]
            arguments = [self.declared(*p) for p in self.split(params + 1, s.match[params])]
            self.entries.append((stage, name, path, self.unspaced(tokens[:-1]), arguments, attributes))
            return
        self.attributes(a, body)
        self.make_inline(a, params)
        # Functions that differ only in address spaces are one function here.
        key = ('::'.join(path), ''.join({'constant': 'const'}.get(s.text[i], '' if s.text[i] in SPACES else s.text[i]) + ' '
                                        for i in s.solid(a, body)).split())
        key = (key[0], ' '.join(t for t in key[1] if t not in ('inline', 'static')))
        if key in self.seen:
            s.blank(a, end + 1)
        self.seen.add(key)

    def make_inline(self, a, params):
        """Code is made only for the inline functions that something uses."""
        s = self.s
        tokens = s.solid(a, params)
        texts = [s.text[i] for i in tokens]
        if texts[:1] == ['template']:
            if texts[1:3] != ['<', '>']:
                return
            tokens, texts = tokens[3:], texts[3:]
        if tokens and not {'inline', 'static', 'constexpr', 'friend', 'extern'} & set(texts):
            s.text[tokens[0]] = 'inline ' + s.text[tokens[0]]

    # ---- word by word ----

    def words(self):
        """Take out address spaces, make a number without a suffix a float, and
        read swizzles with a call: clang finds no operators for two properties in
        a template. A record with a field of such a name has the call too."""
        s = self.s
        order = s.solid(0, len(s.text))
        following = dict(zip(order, order[1:]))
        previous = ''
        for i, (kind, text) in enumerate(zip(s.kind, s.text)):
            if kind in ('space', 'line') or not text:
                continue
            if kind == 'num' and not text[:2].lower() == '0x' and ('.' in text or 'e' in text.lower()):
                if text[-1] in 'hH':
                    s.text[i] = text[:-1] + 'f16'
                elif text[-1] not in 'fF':
                    s.text[i] = text + 'f'
            elif kind == 'id' and text in SPACES:
                if text == 'constant':
                    s.text[i] = '' if previous == 'const' else 'const'
                elif text == 'threadgroup' and previous in ('{', '}', ';', ')') and self.stored(i):
                    s.text[i] = 'BN_THREADGROUP'
                else:
                    s.text[i] = ''
            elif kind == 'id' and previous in ('.', '->') and SWIZZLE.match(text):
                if i in following and s.text[following[i]] not in ASSIGNS:
                    s.text[i] = 'bn_g_%s()' % text
            elif kind == 'id' and text == 'is_function_constant_defined':
                name = next(j for j in s.solid(i + 1, min(i + 12, len(s.text))) if s.kind[j] == 'id')
                s.text[i], s.text[name] = 'bool', 'bn_defined_' + s.text[name]
            previous = s.text[i] or previous

    def stored(self, i):
        """Whether the threadgroup at i declares storage, not a pointer to it."""
        s = self.s
        for j in s.solid(i + 1, len(s.text)):
            if s.text[j] in ('*', '&'):
                return False
            if s.text[j] == '(' and s.after(j) in ('*', '&'):   # T (&name)[n]
                return False
            if s.text[j] in (';', '=', '[', ',', '{', '(', ')'):
                return s.text[j] != ')'
        return False

    # ---- what is written after the source ----

    def fields(self, type_name, path):
        """The fields of the record a type names, or None."""
        name = type_name
        for _ in range(8):
            for depth in range(len(path), -1, -1):
                full = '::'.join(path[:depth] + [name])
                if full in self.records:
                    return self.records[full]
            tails = [k for k in self.records if k.endswith('::' + name)]
            if len(tails) == 1:
                return self.records[tails[0]]
            if name in self.aliases:
                name = self.aliases[name]
                continue
            return None
        return None


SYSTEM = {  # kernel arguments: the field of bn_kernel_in, and its type when a scalar
    'thread_position_in_grid': 'in_grid', 'thread_position_in_threadgroup': 'in_group', 'threadgroup_position_in_grid': 'group',
    'threadgroups_per_grid': 'groups', 'threads_per_threadgroup': 'group_size', 'dispatch_threads_per_threadgroup': 'group_size',
    'threads_per_grid': 'grid_size', 'dispatch_threadgroups_per_grid': 'groups',
}
GROUP = 'in->group_size[0] * in->group_size[1] * in->group_size[2]'
KNOWN = {   # a SIMD group is one thread
    'kernel': {'thread_index_in_threadgroup': 'in->index_in_group', 'simdgroup_index_in_threadgroup': 'in->index_in_group',
               'quadgroup_index_in_threadgroup': 'in->index_in_group', 'thread_index_in_simdgroup': '0', 'thread_index_in_quadgroup': '0',
               'threads_per_simdgroup': '1', 'thread_execution_width': '1', 'simdgroups_per_threadgroup': GROUP,
               'dispatch_simdgroups_per_threadgroup': GROUP},
    'vertex': {'vertex_id': 'in->vertex_id', 'instance_id': 'in->instance_id', 'base_vertex': 'in->base_vertex',
               'base_instance': 'in->base_instance', 'amplification_id': '0', 'amplification_count': '1'},
    'fragment': {'front_facing': 'in->front_facing', 'primitive_id': 'in->primitive_id', 'sample_id': 'in->sample_id',
                 'sample_mask': 'in->sample_mask', 'render_target_array_index': 'in->layer', 'viewport_array_index': 'in->viewport',
                 'amplification_id': '0'},
}
FRAGMENT_VECTORS = {'position': 'in->position', 'point_coord': 'in->point_coord', 'barycentric_coord': 'in->barycentric'}
INTERPOLATION = {'flat': 'BN_FLAT', 'center_no_perspective': 'BN_LINEAR', 'centroid_no_perspective': 'BN_LINEAR',
                 'sample_no_perspective': 'BN_LINEAR'}

GPU_INTERPOLATION = {'flat': 'BN_IO_FLAT', 'center_no_perspective': 'BN_IO_LINEAR', 'centroid_no_perspective': 'BN_IO_CENTROID_LINEAR',
                     'sample_no_perspective': 'BN_IO_SAMPLE_LINEAR', 'centroid_perspective': 'BN_IO_CENTROID', 'sample_perspective': 'BN_IO_SAMPLE'}


def gpu_glue(p):
    """C++ that runs each entry point on a GPU."""
    out = ['\n# 1 "bitten-glue"\n']
    for e in p.entries:
        out.append('extern "C" __attribute__((used)) void bn_main_%s() {\n%s}\n' % (e[1], ''.join(GpuEntry(p, *e).call)))
    return ''.join(out)


def glue(p, calls=True):
    """C++ that describes each entry point, and calls it."""
    out = ['\n# 1 "bitten-glue"\n', 'struct bn_glue {\n']
    table = []
    for stage, name, *rest in p.entries:
        e = Entry(p, stage, name, *rest)
        call, describe = ''.join(e.call), ''.join(e.describe)
        out.append('static void describe_%s(bn_shader_desc *d) {\n%s}\n' % (name, describe))
        if calls:
            out.append('static void call_%s(const bn_args *a, const void *in_, void *out_) {\n%s}\n' % (name, call))
        table.append('    {"%s", %s, bn_glue::describe_%s, %s},\n' % (name, STAGES[stage], name, 'bn_glue::call_' + name if calls else 'nullptr'))
    out.append('};\n#define BN_EXPORT extern "C" __attribute__((visibility("default")))\n')
    out.append('BN_EXPORT const bn_shader_entry bn_shaders[] = {\n%s    {nullptr, 0, nullptr, nullptr}};\n' % ''.join(table))
    out.append('BN_EXPORT const bn_constant bn_constants[] = {\n')
    for d in p.constants:
        out.append('    {"%s", %s, bn_type<%s>::code, sizeof(%s), &%s, &bn_defined_%s},\n'
                   % (d.name, d.attributes['function_constant'], d.type, d.type, d.name, d.name))
    out.append('    {nullptr, 0, 0, 0, nullptr, nullptr}};\n')
    names = [n for d in p.constants for n in (d.name, 'bn_defined_' + d.name)] + [n for n, _ in p.derived]
    out.append('BN_EXPORT const bn_global bn_globals[] = {\n%s    {nullptr, nullptr, 0}};\n' % ''.join(
        '    {"%s", &%s, sizeof(%s)},\n' % (re.sub('^bn_', '', n) if n.startswith('bn_defined_') else n, n, n) for n in names))
    out.append('BN_EXPORT void bn_constants_set() {\n%s}\n' % ''.join('    %s = %s;\n' % x for x in p.derived))
    return ''.join(out)


def active(attributes):
    """The condition a function_constant attribute sets on an argument."""
    c = attributes.get('function_constant')
    return 'bool(%s)' % c if c else 'true'


class Entry:
    """The two functions written for one entry point, as they grow."""

    def __init__(self, p, stage, name, path, returns, arguments, attributes):
        self.p, self.stage, self.name, self.path = p, stage, name, path
        self.early = 'early_fragment_tests' in attributes
        self.call, self.describe, self.varyings = [], [], []
        self.taken = {kind: {d.attributes[kind] for d in arguments if kind in d.attributes} for kind in ('buffer', 'texture', 'sampler')}
        self.say('d->stage = %s;' % STAGES[stage])
        self.enter()
        values = [self.argument(d, 'v%d' % n) for n, d in enumerate(arguments)]
        if 'max_total_threads_per_threadgroup' in attributes:
            self.say('d->max_group_threads = %s;' % attributes['max_total_threads_per_threadgroup'])
        if 'early_fragment_tests' in attributes:
            self.say('d->early_tests = 1;')
        invoke = '%s%s(%s)' % (''.join(x + '::' for x in path if x), name, ', '.join(values))
        if returns == 'void':
            self.do(invoke + ';')
            return
        self.do('auto r = %s;' % invoke)
        want, fields = scope_type(p, returns, path), p.fields(returns, path)
        self.varyings = []
        output = self.vertex_output if stage == 'vertex' else self.fragment_output
        if fields is None:
            whole = Declared()
            whole.attributes = attributes
            output('r', want, whole)
        for f in fields or []:
            output('r.' + f.name, 'decltype(%s::%s)' % (want, f.name), f)

    def enter(self):
        self.do('auto in = (const bn_%s_in *)in_; (void)in;' % self.stage)
        if self.stage != 'kernel':
            self.do('auto out = (bn_%s_out *)out_; (void)out;' % self.stage)

    def do(self, line):
        self.call.append('    %s\n' % line)

    def say(self, line):
        self.describe.append('    %s\n' % line)

    def slot(self, kind, d):
        """The binding index the argument names, or the first free one."""
        i = d.attributes.get(kind)
        if i is None:
            i = next(str(n) for n in itertools.count() if str(n) not in self.taken[kind])
            self.taken[kind].add(i)
        return i

    def argument(self, d, var):
        """Declare what an argument needs; its value."""
        a, stage, on = d.attributes, self.stage, active(d.attributes)
        want = scope_type(self.p, d.type, self.path)
        if 'stage_in' in a:
            return self.stage_in(d, var, want)
        if stage == 'kernel':
            field = next((SYSTEM[k] for k in a if k in SYSTEM), None)
            if field:
                return 'bn_system<%s>(in->%s)' % (want, field)
        known = next((KNOWN[stage][k] for k in a if k in KNOWN[stage]), None)
        if known:
            return '%s(%s)' % (want, known)
        if stage == 'fragment' and not d.pointer and not d.reference and any('color' in f.attributes for f in self.p.fields(d.type, self.path) or []):
            return self.stage_in(d, var, want)
        if stage == 'fragment' and ('user' in a or 'color' in a or any(k in FRAGMENT_VECTORS for k in a)):
            self.do('%s %s{};' % (want, var))
            self.fragment_field(var, want, d)
            return var
        star = '' if d.pointer else '*'
        if 'threadgroup' in a:
            self.say('bn_describe_argument<int>(d, "%s", BN_ARG_THREADGROUP, %s, 1, %s, nullptr, 0, sizeof(%s), alignof(%s));'
                     % (d.name, a['threadgroup'], on, want, want))
            return '(%s(%s *)BN_THREADGROUP_ARGUMENT(%s))' % (star, want, a['threadgroup'])
        if d.pointer or d.reference:
            i = self.slot('buffer', d)
            if d.array:    # an array of pointers
                self.say('bn_describe_argument<int>(d, "%s", BN_ARG_BUFFER, %s, sizeof(char%s), %s, nullptr, 0, sizeof(%s), alignof(%s));'
                         % (d.name, i, d.array, on, want, want))
                return '(const %s **)&a->buffers[%s]' % (want, i)
            members, count = self.members(d, want, var)
            self.say('bn_describe_argument<%s>(d, "%s", BN_ARG_BUFFER, %s, 1, %s, %s, %s, sizeof(%s), alignof(%s));'
                     % (want, d.name, i, on, members, count, want, want))
            return '(%s(%s *)a->buffers[%s])' % (star, want, i)
        i = self.slot('sampler' if 'sampler' in a or d.type.endswith('sampler') else 'texture', d)
        self.do('%s %s = bn_bound<%s>::get(a, %s);' % (want, var, want, i))
        self.say('bn_describe_argument<%s>(d, "%s", bn_bound<%s>::kind, %s, bn_bound<%s>::count, %s, nullptr, 0, 0, 0);'
                 % (want, d.name, want, i, want, on))
        return var

    def stage_in(self, d, var, want):
        fields = self.p.fields(d.type, self.path)
        if fields is None:
            raise Failed('program_source: error: %s: no structure for the stage_in argument "%s"\n' % (self.name, d.name))
        self.do('%s %s{};' % (want, var))
        for f in fields:
            t = 'decltype(%s::%s)' % (want, f.name)
            if self.stage == 'fragment':
                self.fragment_field(var + '.' + f.name, t, f)
            elif 'attribute' in f.attributes:
                i, on = f.attributes['attribute'], active(f.attributes)
                self.do('if (%s) bn_set(%s.%s, in->attributes[%s]);' % (on, var, f.name, i))
                self.say('bn_describe_attribute<%s>(d, "%s", %s, %s);' % (t, f.name, i, on))
        return var

    def members(self, d, want, var):
        """An argument buffer's members, for the encoder that fills it: (table, count)."""
        fields = self.p.fields(d.type, self.path)
        if not fields or not any('id' in f.attributes for f in fields):
            return 'nullptr', '0'
        rows, following = [], '0'
        for f in fields:
            i, t = f.attributes.get('id') or following, 'decltype(%s::%s)' % (want, f.name)
            rows.append('{uint32_t(%s), __builtin_offsetof(%s, %s), bn_member_of<%s>::count, bn_member_of<%s>::kind, sizeof(%s)}'
                        % (i, want, f.name, t, t, t))
            following = '(%s) + bn_member_of<%s>::count' % (i, t)
        self.say('static const bn_member m_%s[] = {%s};' % (var, ', '.join(rows)))
        return 'm_' + var, str(len(rows))

    def varying(self, side, t, f):
        """Lay out a varying after the ones before it; where it is."""
        a = f.attributes
        how = next((INTERPOLATION[k] for k in a if k in INTERPOLATION), 'BN_PERSPECTIVE')
        self.say('bn_describe_varying<%s>(d, "%s", %s);' % (t, a.get('user') or f.name, how))
        word = ' + '.join(['0'] + ['bn_components<%s>' % v for v in self.varyings])
        self.varyings.append(t)
        return '%s->varyings + (%s)' % (side, word)

    def fragment_field(self, target, t, f):
        a = f.attributes
        plain = next((KNOWN['fragment'][k] for k in a if k in KNOWN['fragment']), None)
        vector = next((FRAGMENT_VECTORS[k] for k in a if k in FRAGMENT_VECTORS), None)
        if plain:
            self.do('%s = %s;' % (target, plain))
        elif vector:
            self.do('bn_set(%s, %s);' % (target, vector))
        elif 'color' in a:
            self.do('if (%s) bn_set(%s, in->color[%s]);' % (active(a), target, a['color']))
            self.say('if (%s) d->reads_color |= 1u << (%s);' % (active(a), a['color']))
        elif not any(k in a for k in ('point_size', 'clip_distance')):
            self.do('bn_set(%s, %s);' % (target, self.varying('in', t, f)))

    def vertex_output(self, value, t, f):
        a, on = f.attributes, active(f.attributes)
        if 'position' in a or value == 'r':
            self.do('bn_put(out->position, %s);' % value)
            self.say('d->returns_position = 1;')
        elif 'point_size' in a:
            self.do('if (%s) out->point_size = %s;' % (on, value))
            self.say('d->writes_point_size = %s;' % on)
        elif 'clip_distance' in a:
            self.do('if (%s) bn_put_clip(out->clip, %s);' % (on, value))
            self.say('d->clip_count = %s ? sizeof(%s) / 4 : 0;' % (on, t))
        elif 'render_target_array_index' in a:
            self.do('if (%s) out->layer = %s;' % (on, value))
            self.say('d->writes_layer = %s;' % on)
        elif 'viewport_array_index' in a:
            self.do('if (%s) out->viewport = %s;' % (on, value))
            self.say('d->writes_viewport = %s;' % on)
        else:
            self.do('bn_put(%s, %s);' % (self.varying('out', t, f), value))

    def fragment_output(self, value, t, f):
        a, on = f.attributes, active(f.attributes)
        for what in ('depth', 'stencil', 'sample_mask'):
            if what in a:
                self.do('if (%s) out->%s = %s;' % (on, what, value))
                self.say('d->writes_%s = %s;' % (what, on))
                return
        if a.get('index', '0') != '0':
            self.do('if (%s) bn_put_color(out->second, %s);' % (on, value))
            return
        i = a.get('color') or '0'
        self.do('if (%s) bn_put_color(out->color[%s], %s);' % (on, i, value))
        self.say('if (%s) d->color_mask |= 1u << (%s);' % (on, i))


class GpuEntry(Entry):
    """The same, where inputs and outputs are Vulkan's."""

    def enter(self):
        self.do('const bn_args *a = bn_args_here(); bn_inputs inputs, *in = &inputs; bn_outputs outputs, *out = &outputs; (void)a; (void)in; (void)out;')
        if self.early:
            self.do('bn_early_tests();')

    def varying(self, side, t, f):
        how = next((h for h in GPU_INTERPOLATION if h in f.attributes), None)
        self.varyings.append(t)
        return 'bn_port{bn_integer<%s> ? BN_IO_FLAT : %s, %d}' % (t, GPU_INTERPOLATION.get(how, 'BN_IO_VARYING'), len(self.varyings) - 1)


def scope_type(p, type_name, path):
    """A type's name as the glue, outside every scope, says it."""
    first = re.match(r'[A-Za-z_]\w*', type_name)
    if first:
        for depth in range(len(path), 0, -1):
            prefix = '::'.join(x for x in path[:depth] if x)
            if prefix + '::' + first.group() in p.records:
                return prefix + '::' + type_name
    return type_name


# ---- putting it together ----

def compile_source(source, out, cache, clang, defines, gpu=False):
    version = 310
    text = re.sub(r'^[ \t]*#[ \t]*(?:include|import)[ \t]*[<"](?:metal_\w+|simd/[\w.]+|metal_stdlib|TargetConditionals\.h)[>"][^\n]*',
                  '', source, flags=re.M)
    macros = os.path.join(out, 'macros.h')
    with open(macros, 'w') as f:
        f.write(MACROS % version)
    if gpu:
        defines = defines + ['-Dnoinline=always_inline']      # a shader is one function
    r = run([clang, '-E', '-x', 'c++', '-std=c++17', '-nostdinc', '-Wno-everything', '-include', macros] + defines + ['-'],
            input='#line 1 "program_source"\n' + text)
    if r.returncode:
        raise Failed(r.stderr)
    # what precedes the source itself is only the macros' line markers
    program = Program(r.stdout)
    body = ''.join(program.s.text)
    path = os.path.join(out, 'program.cpp')
    so = os.path.join(out, 'shaders.so')

    def compiled(path, text, flags, *more):
        with open(path, 'w') as f:
            f.write(text)
        try:
            r = run([clang] + flags + ['-include-pch', precompiled(clang, cache, flags), '-x', 'c++', path] + list(more), timeout=600)
        except subprocess.TimeoutExpired:    # calls within calls, each written out, can come to that
            raise Failed('program_source: error: this takes too long to compile\n')
        if r.returncode:
            raise Failed(r.stderr.replace(path, 'program_source'))
    if gpu:
        ir = os.path.join(out, 'program.ll')
        compiled(path, body + gpu_glue(program), GPU_FLAGS, '-S', '-emit-llvm', '-o', ir)
        translated(ir, [(e[1], e[0]) for e in program.entries], out)
    compiled(path, body + glue(program, not gpu), FLAGS, '-shared', '-nostdlib', '-o', so)
    return so


def translated(ir, entries, out):
    """SPIR-V for each (name, stage) of a program in LLVM IR."""
    import llvmir
    import translate

    def work():
        module = llvmir.Module(open(ir).read())
        for name, stage in entries:
            try:
                code, lines = translate.translate(module, 'bn_main_' + name, {'vertex': 1, 'fragment': 2, 'kernel': 3}[stage])
            except llvmir.Unsupported as e:
                raise Failed('program_source: error: %s: a GPU has no way to do %s\n' % (name, e))
            written(out, name, code, lines)
    translate.with_room(work)


def written(out, name, code, lines):
    """A shader's SPIR-V, and what the renderer has to know about it, in the library's directory."""
    with open(os.path.join(out, name + '.spv'), 'wb') as f:
        f.write(code)
    with open(os.path.join(out, name + '.txt'), 'w') as f:
        f.write(''.join(l + '\n' for l in lines))


def main():
    gpu = '--gpu' in sys.argv
    args = [a for a in sys.argv[1:] if not a.startswith('-D') and a != '--gpu']
    defines = [a for a in sys.argv[1:] if a.startswith('-D')]
    source, out, cache = args[:3]
    clang = args[3] if len(args) > 3 else os.environ.get('BITTEN_CLANG', 'clang')
    os.makedirs(out, exist_ok=True)
    try:
        compile_source(open(source, encoding='utf-8', errors='replace').read(), out, cache, clang, defines, gpu)
    except Failed as e:
        with open(os.path.join(out, 'error.txt'), 'w') as f:
            f.write(str(e))
        raise SystemExit(1)


if __name__ == '__main__':
    main()
