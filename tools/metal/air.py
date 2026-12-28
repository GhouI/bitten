"""Compiled Metal libraries for a graphics card.

A library holds AIR, which is LLVM IR that calls air.* functions and says in
metadata what each entry point takes and returns. This defines those
functions with the renderer's (shader_abi.h), writes for each entry point a
bn_main_<name> that fills its arguments from the bindings, and has
translate.py make SPIR-V of it, as source.py does with Metal source.
metal-compile.py --gpu runs it."""
import os
import re
import subprocess
import sys

import llvmir
import source
import translate

HEADER = '''target datalayout = "e-i64:64-v16:16-v24:32-v32:32-v48:64-v96:128-v192:256-v256:256-v512:512-v1024:1024-n8:16:32:64"
target triple = "spir64-unknown-unknown"
'''
FLAGS = ['-O2', '-target', 'spir64-unknown-unknown', '-fno-vectorize', '-fno-slp-vectorize', '-w', '-mllvm', '-inline-threshold=100000000',
         '-mllvm', '-inlinecold-threshold=100000000', '-mllvm', '-inline-cold-callsite-threshold=100000000']
IO = translate.IO
DEVICE, SAMPLER = 'ptr addrspace(1)', 'ptr addrspace(2)'
F4, I4 = '<4 x float>', '<4 x i32>'
IMAGE = 'i32, ' + DEVICE
RENDERER = {    # its functions, with the types they have in LLVM IR: (what they return, what they take, whether they only compute)
    'bn_args': ('ptr', '', 1), 'bn_threadgroup': ('ptr addrspace(3)', 'i32', 1),
    'bn_in_f': ('float', 'i32, i32, i32', 1), 'bn_in_u': ('i32', 'i32, i32, i32', 1),
    'bn_out_f': ('void', 'i32, i32, i32, float', 0), 'bn_out_u': ('void', 'i32, i32, i32, i32', 0), 'bn_out_i': ('void', 'i32, i32, i32, i32', 0),
    'bn_early_tests': ('void', '', 0), 'bn_discard': ('void', '', 0), 'bn_group_barrier': ('void', '', 0), 'bn_ddx': (F4, F4, 0), 'bn_ddy': (F4, F4, 0),
    'bn_image_sample': (F4, IMAGE + ', i64, <4 x float>, <4 x i32>, float, float', 0),
    'bn_image_sample_level': (F4, IMAGE + ', i64, <4 x float>, <4 x i32>, float', 0),
    'bn_image_sample_grad': (F4, IMAGE + ', i64, <4 x float>, <4 x i32>, <4 x float>, <4 x float>, float', 0),
    'bn_image_compare': ('float', IMAGE + ', i64, <4 x float>, <4 x i32>, float, float, float', 0),
    'bn_image_compare_level': ('float', IMAGE + ', i64, <4 x float>, <4 x i32>, float, float', 0),
    'bn_image_gather': (F4, IMAGE + ', i64, <4 x float>, <4 x i32>, i32', 0),
    'bn_image_gather_compare': (F4, IMAGE + ', i64, <4 x float>, <4 x i32>, float', 0),
    'bn_image_read': (F4, IMAGE + ', <4 x i32>, i32', 0), 'bn_image_write': ('void', IMAGE + ', <4 x i32>, i32, <4 x float>', 0),
    'bn_image_size': ('i32', IMAGE + ', i32, i32', 0),
}
SHAPES = {'1d': 0, '1d_array': 1, '2d': 2, '2d_array': 3, '2d_ms': 4, 'cube': 5, 'cube_array': 6, '3d': 7, '2d_ms_array': 8, 'buffer_1d': 9, '_buffer': 9}
AXES = {0: 1, 1: 1, 5: 3, 6: 3, 7: 3, 9: 1}
LAYERS = (1, 3, 6, 8)
REALS = ('half', 'float')


class Unsupported(Exception):
    pass


# ---- writing LLVM IR ----

def vec(t):
    m = re.match(r'<(\d+) x (\w+)>', t)
    return (int(m[1]), m[2]) if m else (1, t)


def many(n, e):
    return '<%d x %s>' % (n, e) if n > 1 else e


def suffix(t):
    n, e = vec(t)
    e = {'float': 'f32', 'half': 'f16'}.get(e, e)
    return 'v%d%s' % (n, e) if n > 1 else e


def every(t, value):
    n, e = vec(t)
    return value if n == 1 else '<' + ', '.join('%s %s' % (e, value) for _ in range(n)) + '>'


class Body:
    """A function's instructions, as they are written."""

    def __init__(self, declared):
        self.lines, self.declared, self.n = [], declared, 0

    def do(self, text):
        self.lines.append('  ' + text)

    def let(self, text):
        self.n += 1
        self.do('%%b%d = %s' % (self.n, text))
        return '%%b%d' % self.n

    def call(self, name, *args):
        """Call one of the renderer's functions."""
        returns, takes, pure = RENDERER[name]
        self.declared['@' + name] = 'declare %s @%s(%s) %s' % (returns, name, takes, 'nounwind willreturn memory(none)' if pure else 'convergent nounwind')
        text = 'call %s @%s(%s)' % (returns, name, ', '.join('%s %s' % x for x in zip(split(takes), args)))
        return self.do(text) if returns == 'void' else self.let(text)

    def llvm(self, name, t, *args):
        """Call one of LLVM's that takes and returns the type t; an argument with another type is (type, value)."""
        args = [a if isinstance(a, tuple) else (t, a) for a in args]
        full = 'llvm.%s.%s' % (name, suffix(t))
        self.declared['@' + full] = 'declare %s @%s(%s)' % (t, full, ', '.join(a[0] for a in args))
        return self.let('call %s @%s(%s)' % (t, full, ', '.join('%s %s' % a for a in args)))

    def lanes(self, t, v):
        n, _ = vec(t)
        return [v] if n == 1 else [self.let('extractelement %s %s, i32 %d' % (t, v, i)) for i in range(n)]

    def gather(self, e, parts):
        """A vector, or a single value, of these."""
        if len(parts) == 1:
            return parts[0]
        t, v = many(len(parts), e), 'zeroinitializer'
        for i, p in enumerate(parts):
            v = self.let('insertelement %s %s, %s %s, i32 %d' % (t, v, e, p, i))
        return v

    def convert(self, e, to, v, signed=False):
        """One number as another type that has the same meaning: floats, or the bits of integers."""
        if e == to:
            return v
        if e in REALS and to in REALS:
            return self.let('%s %s %s to %s' % ('fpext' if to == 'float' else 'fptrunc', e, v, to))
        if e == 'float' or to == 'float':     # the bits, as texels cross
            if e == 'float':
                return self.convert('i32', to, self.let('bitcast float %s to i32' % v))
            return self.let('bitcast i32 %s to float' % self.convert(e, 'i32', v, signed))
        if not re.match(r'i\d+ i\d+$', e + ' ' + to):
            raise Unsupported('a %s as a %s' % (e, to))
        a, b = int(e[1:]), int(to[1:])
        return self.let('%s %s %s to %s' % ('trunc' if a > b else 'sext' if signed else 'zext', e, v, to))


def split(text):
    """The parts of a list, at its commas outside brackets."""
    parts, depth, now = [], 0, ''
    for ch in text:
        depth += (ch in '<{([') - (ch in '>})]')
        if ch == ',' and not depth:
            parts.append(now.strip())
            now = ''
        else:
            now += ch
    return parts + [now.strip()] if now.strip() else parts


def signature(line):
    """(what it returns, its name, its parameters) of a function that a line declares or defines, or None."""
    m = re.match(r'(?:declare|define) (.+?) @"?([\w.$]+)"?\(', line)
    if not m:
        return None
    depth, end = 1, m.end()
    while depth:
        depth += {'(': 1, ')': -1}.get(line[end], 0)
        end += 1
    returns = re.sub(r'^((noundef|nonnull|signext|zeroext|noalias|dso_local|internal|local_unnamed_addr) )+', '', m[1]).strip()
    return returns, m[2], split(line[m.end():end - 1])


def members(t):
    """The types in a structure's; None for another type."""
    m = re.fullmatch(r'<?\{(.*)\}>?', t)
    return split(m[1]) if m else None


def type_of(parameter):
    m = re.match(r'(<\d+ x \w+>|<?\{[^}]*\}>?|\[[^\]]*\]|ptr addrspace\(\d+\)|%"[^"]*"|[%\w.]+)', parameter)
    return m[1]


# ---- the air.* functions ----

TEXTURE = re.compile(r'(sample_compare|sample|gather_compare|gather|read|write|get_\w+?)_(texture|depth)_'
                     r'(buffer_1d|cube_array|cube|1d_array|1d|2d_ms_array|2d_ms|2d_array|2d|3d)(_grad)?((?:\.\w+)*)')


def texture(b, m, returns, types):
    """The body of a function of a texture."""
    what, depth, shape, grad, tail = m[1], int(m[2] == 'depth'), SHAPES[m[3]], m[4], m[5]
    kind = 2 if '.u.' in tail else 1 if '.s.' in tail else 0
    layered, cube, axes = shape in LAYERS, shape in (5, 6), AXES.get(shape, 2)
    left = list(enumerate(types))

    def take(*expected):
        """The next argument, when it has one of these types."""
        if left and (not expected or left[0][1] in expected):
            i, t = left.pop(0)
            return t, '%%a%d' % i
        return None, None

    def integer():
        t, v = take('i32', 'i16')
        return b.convert(t, 'i32', v) if v else None

    def slice_of():
        """The layer that is read or written: a cube's face, and a cube array's face and cube."""
        first = integer() if layered or cube else '0'
        return b.let('add i32 %s, %s' % (first, b.let('mul i32 %s, 6' % integer()))) if shape == 6 else first

    def image(access):
        return str(shape | depth << 4 | kind << 5 | access << 8), t

    def result(v, e='float'):
        """The renderer's four floats, or one, as this function returns them."""
        inner = (members(returns) or [returns])[0]
        n, to = vec(inner)
        parts = b.lanes(F4, v)[:n] if e == F4 else [v]
        v = b.gather(to, [b.convert('float', to, x) for x in parts])
        if inner != returns:
            v = b.let('insertvalue %s { %s poison, i8 1 }, %s %s, 0' % (returns, inner, inner, v))
        b.do('ret %s %s' % (returns, v))

    def whole(t, v):
        """Coordinates as 32-bit numbers."""
        return [b.convert(vec(t)[1], 'i32', x) for x in b.lanes(t, v)]

    def offset():
        """The offset that comes with whether there is one."""
        _, given = take('i1')
        ot, o = take()
        parts = b.lanes(ot, b.let('select i1 %s, %s %s, %s zeroinitializer' % (given, ot, o, ot) if ot != 'i32' else 'select i1 %s, i32 %s, i32 0' % (given, o)))
        return b.gather('i32', parts + ['0'] * (4 - len(parts)))

    def place(e, parts, layer):
        return b.gather(e, parts + ['0' if e == 'i32' else '0.0'] * (3 - len(parts)) + [layer])

    _, t = take(DEVICE)
    if what.startswith('get_'):
        which = {'get_width': 0, 'get_height': 1, 'get_depth': 2, 'get_array_size': 3, 'get_num_mip_levels': 4, 'get_num_samples': 5}.get(what)
        if which is None or returns != 'i32':
            return False
        level = integer()
        r = b.call('bn_image_size', *image(0), str(which), level or '0')
        b.do('ret i32 %s' % (b.let('udiv i32 %s, 6' % r) if which == 3 and shape == 6 else r))
        return True
    st, s = take(SAMPLER)
    if depth:
        take('i32')
    ct, c = take()
    if what == 'write':
        layer = slice_of()
        vt, v = take()
        level = integer() if len(left) > 1 else '0'
        n, e = vec(vt)
        parts = [b.convert(e, 'float', x, kind == 1) for x in b.lanes(vt, v)]
        b.call('bn_image_write', *image(2), place('i32', whole(ct, c), layer), level, b.gather('float', parts + ['0.0'] * (4 - n)))
        b.do('ret void')
        return True
    if what == 'read':
        layer = slice_of()
        at = whole(ct, c)
        if s and shape not in (4, 5, 6, 8, 9):     # with the sampler that reads came with once, an offset
            at = [b.let('add i32 %s, %s' % x) for x in zip(at, whole(*take()))]
        level = whole(*take())[0] if left and shape != 9 else '0'
        result(b.call('bn_image_read', *image(0), place('i32', at, layer), level), F4)
        return True
    layer = b.let('uitofp i32 %s to float' % integer()) if layered else '0.0'
    at = place('float', b.lanes(ct, c), layer)
    s = b.let('ptrtoint %s %s to i64' % (st, s))
    reference = take('float')[1] if 'compare' in what else None
    if what.startswith('gather'):
        by = 'zeroinitializer' if cube else offset()
        if reference:
            result(b.call('bn_image_gather_compare', *image(3), s, at, by, reference), F4)
        else:
            result(b.call('bn_image_gather', *image(3), s, at, by, '0' if depth else take('i32')[1]), F4)
        return True
    if grad:
        slopes = [b.gather('float', b.lanes(ct, take(ct)[1]) + ['0.0'] * (4 - axes)) for _ in range(2)]
        least = take('float')[1] or '0.0'
        if reference:
            return False
        result(b.call('bn_image_sample_grad', *image(3), s, at, 'zeroinitializer' if cube else offset(), *slopes, least), F4)
        return True
    by = 'zeroinitializer' if cube else offset()
    _, exact = take('i1')
    _, level = take('float')
    least = take('float')[1] or '0.0'
    b.do('br i1 %s, label %%level, label %%bias' % exact)
    name, more = ('bn_image_compare', (reference,)) if reference else ('bn_image_sample', ())
    found = []
    for way, args in (('level', (level,)), ('bias', (level, least))):
        b.lines.append(way + ':')
        found.append(b.call(name + ('_level' if way == 'level' else ''), *image(3), s, at, by, *more, *args))
        b.do('br label %end')
    b.lines.append('end:')
    e = 'float' if reference else F4
    result(b.let('phi %s [ %s, %%level ], [ %s, %%bias ]' % (e, *found)), e)
    return True


def atomic(b, name, returns, types):
    """air.atomic.<memory>.<operation>[.<sign>].<type>(pointer, value, ...)"""
    parts = name.split('.')
    if parts[2] == 'fence':
        b.do('fence seq_cst')
        b.do('ret void')
        return True
    op, sign, t = parts[3], parts[4] if len(parts) > 5 else '', returns if returns != 'void' else types[1]
    shared = ('atomic ', ' monotonic') if parts[2] != 'private' else ('', '')
    if op == 'load':
        kept = t if t not in REALS else 'i32'
        v = b.let('load %s%s, %s %%a0%s, align 4' % (*shared[:1], kept, types[0], *shared[1:]))
        b.do('ret %s %s' % (t, v if kept == t else b.let('bitcast i32 %s to float' % v)))
        return True
    if op == 'store':
        v = '%a1' if t not in REALS else b.let('bitcast float %a1 to i32')
        b.do('store %s%s %s, %s %%a0%s, align 4' % (shared[0], t if t not in REALS else 'i32', v, types[0], shared[1]))
        b.do('ret void')
        return True
    word = {'xchg': 'xchg', 'add': 'add', 'sub': 'sub', 'and': 'and', 'or': 'or', 'xor': 'xor'}.get(op) or \
        {'min': 'umin', 'max': 'umax'}.get(op) if sign != 's' else {'min': 'min', 'max': 'max'}.get(op, op if op in ('add', 'sub', 'and', 'or', 'xor') else None)
    if not word or t != 'i32':
        return False
    b.do('ret i32 %s' % b.let('atomicrmw %s %s %%a0, i32 %%a1 monotonic' % (word, types[0])))
    return True


def number(b, op, parts, t, types):
    """The value of a function of numbers of the type t; None when there is no such."""
    n, e = vec(t)
    real, signed, a = e in REALS, 's' in parts[:1], ['%%a%d' % i for i in range(len(types))]
    if op == 'convert':
        to, _, by = parts[:3]
        source_type = types[0]
        have = vec(source_type)[1]
        if e == 'i1':
            zero = every(source_type, '0.0' if have in REALS else '0')
            return b.let('%s %s %s, %s' % ('fcmp une' if have in REALS else 'icmp ne', source_type, a[0], zero))
        if e in REALS and have in REALS:
            size = {'half': 16, 'float': 32}
            return a[0] if e == have else b.let('%s %s %s to %s' % ('fpext' if size[e] > size[have] else 'fptrunc', source_type, a[0], t))
        if e in REALS:
            return b.let('%s %s %s to %s' % ('sitofp' if by == 's' else 'uitofp', source_type, a[0], t))
        if have in REALS:
            f = 'llvm.fpto%si.sat.%s.%s' % (to, suffix(t), suffix(source_type))
            b.declared['@' + f] = 'declare %s @%s(%s)' % (t, f, source_type)
            return b.let('call %s @%s(%s %s)' % (t, f, source_type, a[0]))
        if not re.match(r'i\d+ i\d+$', have + ' ' + e):
            return None
        x, y = int(have[1:]), int(e[1:])
        return a[0] if x == y else b.let('%s %s %s to %s' % ('trunc' if x > y else 'sext' if by == 's' else 'zext', source_type, a[0], t))
    if op in ('all', 'any'):
        f = 'llvm.vector.reduce.%s.%s' % ('and' if op == 'all' else 'or', suffix(types[0]))
        b.declared['@' + f] = 'declare i1 @%s(%s)' % (f, types[0])
        return b.let('call i1 @%s(%s %s)' % (f, types[0], a[0]))
    if op == 'dot':
        total = None
        for x in b.lanes(types[0], b.let('fmul %s %s, %s' % (types[0], a[0], a[1]))):
            total = x if total is None else b.let('fadd %s %s, %s' % (e, total, x))
        return total
    least, most = ('minnum', 'maxnum') if real else ('smin', 'smax') if signed else ('umin', 'umax')
    if op in ('min', 'fmin', 'min3', 'fmin3', 'max', 'fmax', 'max3', 'fmax3'):
        r = a[0]
        for x in a[1:]:
            r = b.llvm(least if 'min' in op else most, t, r, x)
        return r
    if op == 'clamp':
        return b.llvm(least, t, b.llvm(most, t, a[0], a[1]), a[2])
    if op in ('popcount', 'reverse_bits', 'clz', 'ctz'):
        return b.llvm({'popcount': 'ctpop', 'reverse_bits': 'bitreverse', 'clz': 'ctlz', 'ctz': 'cttz'}[op], t, a[0], *([('i1', 'false')] if op in ('clz', 'ctz') else []))
    if op == 'abs' and not real:
        return b.llvm('abs', t, a[0], ('i1', 'false')) if signed else a[0]
    if op == 'rotate':
        return b.llvm('fshl', t, a[0], a[0], a[1])
    if op == 'mul_hi' and e == 'i32':
        w, grow = many(n, 'i64'), 'sext' if signed else 'zext'
        x, y = [b.let('%s %s %s to %s' % (grow, t, v, w)) for v in a]
        return b.let('trunc %s %s to %s' % (w, b.let('lshr %s %s, %s' % (w, b.let('mul %s %s, %s' % (w, x, y)), every(w, '32'))), t))
    if not real:
        return None
    if op in ('dfdx', 'dfdy'):
        wide = b.gather('float', ([b.convert(e, 'float', x) for x in b.lanes(t, a[0])] + ['0.0'] * 4)[:4])
        return b.gather(e, [b.convert('float', e, x) for x in b.lanes(F4, b.call('bn_dd' + op[-1], wide))[:n]])
    if op == 'fwidth':
        x, y = [b.llvm('fabs', t, number(b, by, parts, t, types)) for by in ('dfdx', 'dfdy')]
        return b.let('fadd %s %s, %s' % (t, x, y))
    if op == 'ldexp':
        f = 'llvm.ldexp.%s.%s' % (suffix(t), suffix(types[1]))
        b.declared['@' + f] = 'declare %s @%s(%s, %s)' % (t, f, t, types[1])
        return b.let('call %s @%s(%s %s, %s %s)' % (t, f, t, a[0], types[1], a[1]))
    if op == 'saturate':
        return b.llvm('minnum', t, b.llvm('maxnum', t, a[0], every(t, '0.0')), every(t, '1.0'))
    if op == 'rsqrt':
        return b.let('fdiv %s %s, %s' % (t, every(t, '1.0'), b.llvm('sqrt', t, a[0])))
    if op == 'mix':
        return b.let('fadd %s %s, %s' % (t, a[0], b.let('fmul %s %s, %s' % (t, b.let('fsub %s %s, %s' % (t, a[1], a[0])), a[2]))))
    if op == 'fmod':
        return b.let('frem %s %s, %s' % (t, a[0], a[1]))
    if op == 'fract':
        most_below = '0xH3BFF' if e == 'half' else '0x3FEFFFFFE0000000'
        return b.llvm('minnum', t, b.let('fsub %s %s, %s' % (t, a[0], b.llvm('floor', t, a[0]))), every(t, most_below))
    if op == 'sign':
        up, down = [b.let('fcmp %s %s %s, %s' % (c, t, a[0], every(t, '0.0'))) for c in ('ogt', 'olt')]
        truth = many(n, 'i1')
        low = b.let('select %s %s, %s %s, %s %s' % (truth, down, t, every(t, '-1.0'), t, every(t, '0.0')))
        return b.let('select %s %s, %s %s, %s %s' % (truth, up, t, every(t, '1.0'), t, low))
    if op == 'exp10':
        return b.llvm('exp2', t, b.let('fmul %s %s, %s' % (t, a[0], every(t, '0xH42A5' if e == 'half' else '0x400A934F00000000'))))
    if op == 'log10':
        return b.let('fmul %s %s, %s' % (t, b.llvm('log2', t, a[0]), every(t, '0xH34D1' if e == 'half' else '0x3FD3441360000000')))
    if op in ('pow', 'powr'):
        if op == 'powr':
            return b.llvm('pow', t, a[0], a[1])
        # a graphics card's own is for numbers above 0: whole powers of others have a sign
        r = b.llvm('pow', t, b.llvm('fabs', t, a[0]), a[1])
        half, truth = b.let('fmul %s %s, %s' % (t, a[1], every(t, '0.5'))), many(n, 'i1')
        broken = b.let('fcmp une %s %s, %s' % (t, b.llvm('roundeven', t, a[1]), a[1]))
        odd = b.let('fcmp une %s %s, %s' % (t, b.llvm('roundeven', t, half), half))
        nan = every(t, '0xH7E00' if e == 'half' else '0x7FF8000000000000')
        below = b.let('select %s %s, %s %s, %s %s' % (truth, odd, t, b.let('fneg %s %s' % (t, r)), t, r))
        below = b.let('select %s %s, %s %s, %s %s' % (truth, broken, t, nan, t, below))
        r = b.let('select %s %s, %s %s, %s %s' % (truth, b.let('fcmp olt %s %s, %s' % (t, a[0], every(t, '0.0'))), t, below, t, r))
        return b.let('select %s %s, %s %s, %s %s' % (truth, b.let('fcmp oeq %s %s, %s' % (t, a[1], every(t, '0.0'))), t, every(t, '1.0'), t, r))
    if op in ('fabs', 'abs', 'floor', 'ceil', 'trunc', 'sqrt', 'round', 'rint', 'sin', 'cos', 'exp', 'exp2', 'log', 'log2', 'fma', 'copysign'):
        return b.llvm({'abs': 'fabs'}.get(op, op), t, *a)
    return None


def definition(line, declared):
    """What a declared air.* function does, as LLVM IR. One that is not here stays declared, and translate.py takes it or says its name."""
    returns, name, types = signature(line)
    types = [type_of(p) for p in types]
    op, parts = name.split('.')[1], name.split('.')[2:]
    b, kept = Body(declared), dict(declared)
    try:
        done = define(b, name, op, parts, returns, types)
    except Unsupported:
        done = False
    if not done:
        declared.clear()
        declared.update(kept)
        return line
    return 'define internal %s @%s(%s) alwaysinline {\nentry:\n%s\n}' % (
        returns, name, ', '.join('%s %%a%d' % (t, i) for i, t in enumerate(types)), '\n'.join(b.lines))


def define(b, name, op, parts, returns, types):
    """Write the function's body; whether there is one."""
    shaped = TEXTURE.fullmatch(name[4:])
    if shaped and types and types[0] == DEVICE:
        return texture(b, shaped, returns, types)
    if op == 'atomic':
        return atomic(b, name, returns, types)
    if op == 'discard_fragment' or name == 'air.wg.barrier':
        b.call('bn_discard' if op == 'discard_fragment' else 'bn_group_barrier')
        b.do('ret void')
        return True
    if op == 'get_read_sampler':
        b.do('ret %s null' % returns)
        return True
    if returns == 'void' or not types:
        return False
    v = number(b, op[5:] if op.startswith('fast_') else op, parts, returns, types)
    if v:
        b.do('ret %s %s' % (returns, v))
    return bool(v)


# ---- samplers ----

def sampler_word(state):
    """AIR's bits for a sampler that a shader declares, as shader_abi.h has them."""
    def half(v):
        e, f = v >> 10 & 31, v & 1023
        return (1024 + f) * 2.0 ** (e - 25) if e else f * 2.0 ** -24

    def level(v):
        x = half(v)
        return 255 if x >= 15.9 else int(x * 16)
    border = state >> 56 & 3
    address = [{0: 5 if border else 4, 1: 0, 2: 2, 3: 3}.get(state >> 3 * i & 7, 0) for i in range(3)]
    compare = [0, 1, 3, 4, 6, 2, 5, 7, 0][min(state >> 16 & 15, 8)]
    return ((state >> 9 & 3 != 0) << 0 | (state >> 11 & 3 != 0) << 1 | (state >> 13 & 3) << 2 | address[0] << 4 | address[1] << 7 | address[2] << 10 |
            (state >> 15 & 1) << 13 | compare << 14 | border << 17 | (state >> 20 & 15) << 19 | level(state >> 24 & 0xffff) << 23 | level(state >> 40 & 0xffff) << 31)


# ---- the entry points ----

SYSTEM = {'thread_position_in_grid': 'IN_GRID', 'thread_position_in_threadgroup': 'IN_GROUP', 'threadgroup_position_in_grid': 'GROUP',
          'threadgroups_per_grid': 'GROUPS', 'threads_per_threadgroup': 'GROUP_SIZE', 'dispatch_threads_per_threadgroup': 'GROUP_SIZE',
          'threads_per_grid': 'GRID_SIZE', 'thread_index_in_threadgroup': 'INDEX_IN_GROUP', 'simdgroup_index_in_threadgroup': 'INDEX_IN_GROUP',
          'vertex_id': 'VERTEX_ID', 'instance_id': 'INSTANCE_ID', 'base_vertex': 'BASE_VERTEX', 'base_instance': 'BASE_INSTANCE',
          'front_facing': 'FRONT_FACING', 'primitive_id': 'PRIMITIVE_ID', 'sample_id': 'SAMPLE_ID', 'sample_mask_in': 'SAMPLE_MASK',
          'position': 'POSITION', 'point_coord': 'POINT_COORD', 'barycentric_coord': 'BARYCENTRIC'}
ONE_THREAD = {'thread_index_in_simdgroup': 0, 'thread_index_in_quadgroup': 0, 'threads_per_simdgroup': 1, 'thread_execution_width': 1}
SCALARS = {'half': 16, 'float': 3, 'int': 29, 'uint': 33, 'short': 37, 'ushort': 41, 'char': 45, 'uchar': 49, 'bool': 53}
BUFFERS, TEXTURES, SAMPLERS = 31, 128, 16


def data_type(name):
    """MTLDataType"""
    m = re.fullmatch(r'(\w+?)([234]?)', name)
    return SCALARS[m[1]] + int(m[2] or 1) - 1 if m and m[1] in SCALARS else 0


class Field:
    """One line of the metadata: an argument or a result."""

    def __init__(self, text):
        self.all = split(text)
        self.words = [w[2:-1] if w.startswith('!"') else None for w in self.all]
        self.index = int(self.all[0].split()[-1]) if self.all[0].startswith('i32') else None
        self.tag = next((w[4:] for w in self.words if w and w.startswith('air.')), '')
        self.type, self.name = self.word('air.arg_type_name'), self.word('air.arg_name')

    def has(self, *words):
        return next((w for w in words if 'air.' + w in self.words), None)

    def word(self, after):
        return self.words[self.words.index(after) + 1] or '' if after in self.words else ''

    def value(self, after, step=1, otherwise=0):
        if after not in self.words:
            return otherwise
        text = self.all[self.words.index(after) + step]
        if text.startswith('!'):
            return otherwise
        if not re.fullmatch(r'i32 -?\d+', text):
            raise Unsupported('places that function constants say')
        return int(text.split()[-1])


class Entry:
    def __init__(self, stage, name, parameters, returns, takes, gives, more, declared, structures):
        self.stage, self.name = stage, name
        self.b, self.about, self.varyings, self.words = Body(declared), [], 0, 0
        self.base = self.b.call('bn_args')
        self.say('d->stage = %d;' % {'vertex': 1, 'fragment': 2, 'kernel': 3}[stage])
        if '"early_fragment_tests"' in more:
            self.b.call('bn_early_tests')
            self.say('d->early_tests = 1;')
        m = re.search(r'"air.max_work_group_size", i32 (\d+)', more)
        if m:
            self.say('d->max_group_threads = %s;' % m[1])
        values = [None] * len(parameters)
        for f in takes:
            values[f.index] = self.argument(f, parameters[f.index])
        given = ', '.join('%s %s' % x for x in zip(parameters, (v if v is not None else 'poison' for v in values)))
        call = 'call %s @%s(%s)' % (returns, name, given)
        if returns == 'void':
            self.b.do(call)
        else:
            r, self.varyings, self.words = self.b.let(call), 0, 0
            inside = members(structures.get(returns, returns))
            for i, f in enumerate(gives):
                self.result(f, inside[i] if inside else returns, self.b.let('extractvalue %s %s, %d' % (returns, r, i)) if inside else r)
        self.b.do('ret void')

    def say(self, line):
        self.about.append('    %s\n' % line)

    def bound(self, at, t):
        return self.b.let('load %s, ptr %s, align 8' % (t, self.b.let('getelementptr i8, ptr %s, i64 %d' % (self.base, 8 * at))))

    def describe(self, f, kind, index, access=0, shape=0, data=0):
        self.say('d->args[d->arg_count++] = (struct bn_arg){.name = "%s", .kind = %d, .index = %d, .count = 1, .active = %d, .access = %d, .size = %d, '
                 '.align = %d, .texture_type = %d, .data_type = %d};' % (f.name, kind, index, 'air.arg_unused' not in f.words, access,
                                                                       f.value('air.arg_type_size'), f.value('air.arg_type_align_size', otherwise=4), shape, data))

    def taken(self, what, index, t):
        """A stage input as the type t."""
        n, e = vec(t)
        parts = []
        for i in range(n):
            v = self.b.call('bn_in_f' if e in REALS else 'bn_in_u', str(IO[what]), str(index), str(i))
            parts.append(self.b.let('icmp ne i32 %s, 0' % v) if e == 'i1' else self.b.convert('float' if e in REALS else 'i32', e, v))
        return self.b.gather(e, parts)

    def varying(self, f, t):
        """Lay out a varying after the ones before it; its number, and how it changes over a triangle."""
        n, e = vec(t)
        flat, centroid, sample, linear = e not in REALS or f.has('flat'), f.has('centroid'), f.has('sample'), f.has('no_perspective')
        self.say('d->varyings[d->varying_count++] = (struct bn_varying){"%s", %d, %d, %s, %d};'
                 % (f.all[f.words.index('air.' + f.tag) + 1][2:-1], self.words, n, 'BN_FLAT' if flat else 'BN_LINEAR' if linear else 'BN_PERSPECTIVE', e not in REALS))
        self.words += n
        self.varyings += 1
        self.say('d->varying_words = %d;' % self.words)
        how = 'FLAT' if flat else (('CENTROID' if centroid else 'SAMPLE' if sample else '') + ('_LINEAR' if linear else '')).lstrip('_') or 'VARYING'
        return self.varyings - 1, how

    def argument(self, f, t):
        tag, at = f.tag, f.value('air.location_index') if f.tag != 'function_constant' else 0
        if tag == 'buffer' and t == 'ptr addrspace(3)':
            self.describe(f, 1, at)
            return self.b.call('bn_threadgroup', str(at))
        if tag in ('buffer', 'indirect_buffer'):
            self.describe(f, 0, at, f.has('read_write') is not None)
            return self.bound(at, t)
        if f.value('air.location_index', 2, 1) != 1:
            raise Unsupported('an array of textures or samplers')
        if tag == 'texture':
            m = re.match(r'(?:texture|depth)(\w+?)(_array)?<(\w+)', f.type) or re.match(r'(?:texture|depth)(\w+?)(_array)?()$', f.type)
            shape = SHAPES.get((m[1] + (m[2] or '')) if m else '', 2)
            self.describe(f, 2, at, 2 if f.has('write') else 1 if f.has('read_write') else 0, shape, data_type(m[3]) if m else 0)
            return self.bound(BUFFERS + at, t)
        if tag == 'sampler':
            self.describe(f, 3, at)
            return self.bound(BUFFERS + TEXTURES + at, t)
        if tag == 'fragment_input':
            index, how = self.varying(f, t)
            return self.taken(how, index, t)
        if tag == 'vertex_input':
            self.say('d->attributes[d->attribute_count++] = (struct bn_attribute){"%s", %d, 1, %d};' % (f.name, at, data_type(f.type)))
            return self.taken('ATTRIBUTE', at, t)
        if tag == 'render_target':
            to = f.value('air.render_target')
            self.say('d->reads_color |= 1u << %d;' % to)
            return self.taken('TARGET', to, t)
        if tag == 'render_target_array_index' or tag == 'viewport_array_index':
            return self.taken('LAYER' if tag[0] == 'r' else 'VIEWPORT', 0, t)
        if tag in ONE_THREAD:
            return str(ONE_THREAD[tag])
        if tag in SYSTEM:
            return self.taken(SYSTEM[tag], 0, t)
        raise Unsupported('an argument that is ' + tag.replace('_', ' '))

    def put(self, what, index, t, v, call=None, least=0):
        n, e = vec(t)
        real = e in REALS
        call = call or ('bn_out_f' if real else 'bn_out_u')
        for i, x in enumerate(self.b.lanes(t, v)):
            self.b.call(call, str(IO[what]), str(index), str(i), self.b.convert(e, 'float' if real else 'i32', x, call == 'bn_out_i'))
        for i in range(n, least):
            self.b.call(call, str(IO[what]), str(index), str(i), '%d%s' % (i == 3, '.0' if real else ''))

    def result(self, f, t, v):
        tag = f.tag
        if tag == 'position':
            self.say('d->returns_position = 1;')
            self.put('POSITION', 0, t, v)
        elif tag == 'vertex_output':
            index, how = self.varying(f, t)
            self.put('FLAT' if vec(t)[1] not in REALS else how, index, t, v)
        elif tag == 'point_size':
            self.say('d->writes_point_size = 1;')
            self.put('POINT_SIZE', 0, t, v)
        elif tag == 'clip_distance':
            array = re.fullmatch(r'\[(\d+) x float\]', t)
            n = int(array[1]) if array else vec(t)[0]
            self.say('d->clip_count = %d;' % n)
            for i in range(n):
                x = self.b.let('extractvalue %s %s, %d' % (t, v, i)) if array else v if n == 1 else self.b.let('extractelement %s %s, i32 %d' % (t, v, i))
                self.b.call('bn_out_f', str(IO['CLIP']), '0', str(i), x)
        elif tag in ('render_target_array_index', 'viewport_array_index'):
            what = 'layer' if tag[0] == 'r' else 'viewport'
            self.say('d->writes_%s = 1;' % what)
            self.put(what.upper(), 0, t, v)
        elif tag in ('depth', 'stencil', 'sample_mask'):
            self.say('d->writes_%s = 1;' % tag)
            self.put(tag.upper(), 0, t, v)
        elif tag == 'render_target':
            to = f.value('air.render_target')
            signed = 'bn_out_i' if re.match(r'(int|short|char)', f.type) else None
            if f.value('air.render_target', 2):
                self.put('SECOND', 0, t, v, signed, 4)
            else:
                self.say('d->color_mask |= 1u << %d;' % to)
                self.put('COLOR', to, t, v, signed, 4)
        else:
            raise Unsupported('a result that is ' + tag.replace('_', ' '))

    def text(self):
        return 'define spir_func void @bn_main_%s() {\n%s\n}\n' % (self.name, '\n'.join(self.b.lines))


# ---- putting it together ----

def entries(ll, declared, complain):
    """The Entry of each vertex, fragment and kernel function of a module."""
    nodes = {m[1]: m[2] for m in re.finditer(r'^!(\d+) = (?:distinct )?!\{(.*)\}$', ll, re.M)}
    fields = lambda ref: [Field(nodes[r.lstrip('!')]) for r in split(nodes.get(ref.lstrip('!'), ''))]
    heads = {h[1]: h for h in map(signature, re.findall(r'^define .*', ll, re.M)) if h}
    structures = dict(re.findall(r'^(%\S+) = type (.*)$', ll, re.M))
    found = []
    for stage in ('vertex', 'fragment', 'kernel'):
        for listed in re.findall(r'^!air\.%s = !\{(.*)\}' % stage, ll, re.M):
            for node in split(listed):
                top = split(nodes[node.lstrip('!')])
                name = re.match(r'ptr @"?([\w.$]+)"?$', top[0])
                head = name and heads.get(name[1])
                if not head:
                    continue
                returns, _, takes = head
                try:
                    if any(p.startswith('ptr ') and 'byval' in p for p in takes):
                        raise Unsupported('an array of textures or samplers')
                    more = ' '.join(nodes.get(r.lstrip('!'), r) for r in top[3:])
                    found.append(Entry(stage, name[1], [type_of(p) for p in takes], returns, fields(top[2]), fields(top[1]), more, declared, structures))
                except Unsupported as e:
                    complain(name[1], e)
    return found


def prepared(ll, found, declared):
    """The module with the air.* functions, the samplers and the entry points written out."""
    ll = re.sub(r'^(target |source_filename).*\n', '', ll, flags=re.M)
    ll = re.sub(r'^declare .*@"?air\..*$', lambda m: definition(m[0], declared), ll, flags=re.M)
    for name, state in re.findall(r'^@([\w.$]+) = .*constant (?:\[\d x i64\] \[)?i64 (-?\d+)', ll, re.M):
        if re.search(r'!"air\.sampler_state", ptr[^@]*@%s\b(?![.$])' % re.escape(name), ll):
            use = r'@%s(?![\w.$])' % re.escape(name)
            ll = re.sub(r'^%s = .*\n' % use, '', ll, flags=re.M)
            ll = re.sub(use, 'inttoptr (i64 %d to %s)' % (sampler_word(int(state) & (1 << 64) - 1), SAMPLER), ll)
    ll = re.sub(r'\b(noinline|optnone)\b ?', '', ll)
    ll = re.sub(r'^define (?:internal )?(.*?)((?: #\d+)?(?: !dbg !\d+)?(?: align \d+)? \{)$', r'define internal \1 alwaysinline\2', ll, flags=re.M)
    return HEADER + ll + '\n'.join(d for n, d in declared.items() if not re.search(r'^declare .*%s\(' % re.escape(n), ll, re.M)) + '\n' + ''.join(e.text() for e in found)


def compile_library(modules, out, clang):
    """SPIR-V and a description for each entry point of the bitcode modules."""
    done, tables = [], []

    def complain(name, why):
        sys.stderr.write('metal-compile: %s: a GPU has no way to do %s\n' % (name, why))

    def work(ir, found):
        module = llvmir.Module(open(ir).read())
        for e in found:
            try:
                code, lines = translate.translate(module, 'bn_main_' + e.name, {'vertex': 1, 'fragment': 2, 'kernel': 3}[e.stage])
            except llvmir.Unsupported as why:
                complain(e.name, why)
                continue
            source.written(out, e.name, code, lines)
            done.append(e)

    for i, bitcode in enumerate(modules):
        paths = [os.path.join(out, 'f%d%s' % (i, x)) for x in ('.bc', '.ll', '.gpu.ll')]
        with open(paths[0], 'wb') as f:
            f.write(bitcode)
        subprocess.run([clang, '-S', '-emit-llvm', '-x', 'ir', paths[0], '-o', paths[1], '-w'], check=True)
        ll, declared = open(paths[1]).read(), {}
        found = entries(ll, declared, complain)
        if re.search(r'^@.* externally_initialized ', ll, re.M):
            for e in found:
                complain(e.name, 'function constants of a compiled library')
            continue
        if not found:
            continue
        names = ', '.join(e.name for e in found)
        try:                                 # calls within calls, each written out, can come to more than there is time for
            r = subprocess.run([clang] + FLAGS + ['-S', '-emit-llvm', '-x', 'ir', '-', '-o', paths[2]], input=prepared(ll, found, declared),
                               capture_output=True, text=True, timeout=120)
        except subprocess.TimeoutExpired:
            complain(names, 'so many calls within calls')
            continue
        if r.returncode:
            complain(names, r.stderr)
            continue
        translate.with_room(lambda: work(paths[2], found))
    text = '#include "%s"\n' % os.path.join(source.HERE, 'shader_abi.h')
    for e in done:
        text += 'static void describe_%s(struct bn_shader_desc *d) {\n%s}\n' % (e.name, ''.join(e.about))
        tables.append('    {"%s", %d, describe_%s, 0},\n' % (e.name, {'vertex': 1, 'fragment': 2, 'kernel': 3}[e.stage], e.name))
    text += ('const struct bn_shader_entry bn_shaders[] = {\n%s    {0}};\nconst struct bn_constant bn_constants[] = {{0}};\n'
             'const struct bn_global bn_globals[] = {{0}};\n' % ''.join(tables))
    subprocess.run([clang, '-O1', '-fPIC', '-shared', '-nostdlib', '-w', '-x', 'c', '-', '-o', os.path.join(out, 'shaders.so')], input=text, text=True, check=True)
