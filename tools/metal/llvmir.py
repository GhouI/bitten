"""LLVM IR text, as clang writes it, read into Python objects.

Only what shaders come to: one module's globals and its functions with a
body. Types are tuples: ('int', bits), ('float', bits), ('ptr', space),
('vec', n, type), ('array', n, type), ('struct', (types), packed), ('void',).
"""
import re
import struct

TOKEN = re.compile(r'''\s+|(?P<t>[%@](?:"(?:[^"\\]|\\.)*"|[-\w.$]+)|c?"(?:[^"\\]|\\.)*"|![\w.]*|\#\d+
|0x[HKLMR]?[0-9A-Fa-f]+|[-+]?\d+\.\d*(?:[eE][-+]?\d+)?|-?\d+(?![\w.])|<\{|\}>|\.\.\.|[\w.$]+|.)''', re.X)


class Unsupported(Exception):
    """Something the translator does not know."""


class Const:
    """A constant. `value` is an int (a float's bits, too), a list for a
    vector, array or structure, None for undef and poison."""
    __slots__ = ('type', 'value')

    def __init__(self, type, value):
        self.type, self.value = type, value


class Ref:
    """A value a function computes, by name."""
    __slots__ = ('type', 'name')

    def __init__(self, type, name):
        self.type, self.name = type, name


class Address:
    """A global, and a distance into it in bytes."""
    __slots__ = ('type', 'name', 'offset')

    def __init__(self, type, name, offset=0):
        self.type, self.name, self.offset = type, name, offset


class Global:
    __slots__ = ('name', 'type', 'value', 'constant', 'external', 'section', 'space', 'align')


class Instruction:
    __slots__ = ('op', 'name', 'type', 'args', 'info', 'aligns')

    def __init__(self, op, name, type, args, info=None, aligns=()):
        self.op, self.name, self.type, self.args, self.info, self.aligns = op, name, type, args, info, aligns


class Block:
    __slots__ = ('name', 'code', 'phis', 'end', 'after', 'before')

    def __init__(self, name):
        self.name, self.code, self.phis, self.end, self.after, self.before = name, [], [], None, [], []


def library_atomic(c):
    """The instructions for an atomic operation that is a call: clang before 20 takes this machine to have none."""
    m = re.fullmatch(r'__atomic_(load|store|exchange|compare_exchange|fetch_(\w+))_([1248])', c.info)
    if not m:
        return [c]
    n, a = int(m[3]), c.args
    t = ('int', 8 * n)
    if m[1] == 'load':
        return [Instruction('load', c.name, t, a[:1], ('monotonic', n))]
    if m[1] == 'store':
        return [Instruction('store', None, VOID, [a[1], a[0]], ('monotonic', n))]
    if m[1] != 'compare_exchange':
        return [Instruction('atomicrmw', c.name, t, a[:2], m[2] or 'xchg')]
    name = c.name or 'unused %x' % id(c)
    old, both, now = [name + ' ' + x for x in ('expected', 'both', 'now')]
    pair = ('struct', (t, ('int', 1)), False)
    return [Instruction('load', old, t, [a[1]], (None, n)), Instruction('cmpxchg', both, pair, [a[0], Ref(t, old), a[2]]),
            Instruction('extractvalue', now, t, [Ref(pair, both)], [0]), Instruction('store', None, VOID, [Ref(t, now), a[1]], (None, n)),
            Instruction('extractvalue', name, ('int', 1), [Ref(pair, both)], [1])]


class Function:
    __slots__ = ('name', 'type', 'parameters', 'blocks', 'attributes')


VOID = ('void',)
FLOATS = {'half': ('float', 16), 'float': ('float', 32), 'double': ('float', 64), 'bfloat': ('float', 17)}

# ---- how values lie in memory ----


def round_up(n, to):
    return (n + to - 1) // to * to


def alignment(t):
    k = t[0]
    if k == 'int':
        return max(1, min(8, round_up(t[1], 8) // 8)) if t[1] in (1, 8, 16, 32, 64) else 8
    if k == 'float':
        return t[1] // 8
    if k == 'ptr':
        return 8
    if k == 'vec':
        n, a = stored(t), 1
        while a < n:
            a *= 2
        return a
    if k == 'array':
        return alignment(t[2])
    if k == 'struct':
        return 1 if t[2] else max([alignment(e) for e in t[1]] or [1])
    raise Unsupported('the alignment of %r' % (t,))


def stored(t):
    """The bytes a store writes."""
    k = t[0]
    if k in ('int', 'float'):
        return (t[1] + 7) // 8
    if k == 'ptr':
        return 8
    if k == 'vec':
        return (t[1] * bits(t[2]) + 7) // 8
    return size(t)


def bits(t):
    return 64 if t[0] == 'ptr' else t[1]


def size(t):
    """The bytes from one element of an array to the next."""
    if t[0] == 'array':
        return t[1] * size(t[2])
    if t[0] == 'struct':
        at = offsets(t)
        return round_up(at[-1] + size(t[1][-1]), alignment(t)) if at else 0
    return round_up(stored(t), alignment(t))


def offsets(t):
    out, at = [], 0
    for e in t[1]:
        at = at if t[2] else round_up(at, alignment(e))
        out.append(at)
        at += size(e)
    return out


def constant_bytes(c):
    """A constant as it lies in memory."""
    if not isinstance(c, Const):
        raise Unsupported('an address in a constant')
    t, v = c.type, c.value
    if not isinstance(v, list):
        if t[0] in ('int', 'float', 'ptr'):
            return ((v or 0) & ((1 << 8 * stored(t)) - 1)).to_bytes(stored(t), 'little')
        if v:
            raise Unsupported('a constant of %r' % (t,))
        return bytes(size(t))
    if t[0] == 'vec':
        if t[2] == ('int', 1):
            raise Unsupported('a constant of booleans in memory')
        out = b''.join(constant_bytes(e) for e in v)
        return out + bytes(size(t) - len(out))
    if t[0] == 'array':
        return b''.join(constant_bytes(e) for e in v)
    out = bytearray(size(t))
    for e, at in zip(v, offsets(t)):
        b = constant_bytes(e)
        out[at:at + len(b)] = b
    return bytes(out)


# ---- reading ----

FLAGS = {'inbounds', 'nuw', 'nsw', 'nusw', 'exact', 'disjoint', 'nneg', 'samesign', 'fast', 'nnan', 'ninf', 'nsz', 'arcp', 'contract',
         'afn', 'reassoc', 'volatile', 'inrange', 'tail', 'musttail', 'notail', 'weak', 'atomic'}
BINARY = {'add', 'sub', 'mul', 'udiv', 'sdiv', 'urem', 'srem', 'shl', 'lshr', 'ashr', 'and', 'or', 'xor', 'fadd', 'fsub', 'fmul', 'fdiv', 'frem'}
CASTS = {'trunc', 'zext', 'sext', 'fptrunc', 'fpext', 'fptoui', 'fptosi', 'uitofp', 'sitofp', 'ptrtoint', 'inttoptr', 'bitcast', 'addrspacecast'}
ENDS = {'ret', 'br', 'switch', 'unreachable'}
ORDERS = {'unordered', 'monotonic', 'acquire', 'release', 'acq_rel', 'seq_cst'}


def tokens(text):
    return [m.group('t') for m in TOKEN.finditer(text) if m.group('t')]


def unquoted(name):
    name = name[1:]
    if name[:1] == '"':
        name = re.sub(r'\\([0-9A-Fa-f]{2})', lambda m: chr(int(m[1], 16)), name[1:-1])
    return name


def float_bits(text, width):
    if text.startswith('0xH'):
        return int(text[3:], 16)
    if text.startswith('0xR'):
        raise Unsupported('numbers of the type bfloat')
    if text.startswith('0x'):
        value = struct.unpack('<d', int(text[2:], 16).to_bytes(8, 'little'))[0]
    else:
        value = float(text)
    form = {16: '<e', 32: '<f', 64: '<d'}[width]
    try:
        return int.from_bytes(struct.pack(form, value), 'little')
    except OverflowError:
        return int.from_bytes(struct.pack(form, float('inf') if value > 0 else float('-inf')), 'little')


class Module:
    def __init__(self, text):
        self.types, self.globals, self.functions, self.declared = {}, {}, {}, {}
        self.metadata, self.named = {}, {}
        self.text = text
        lines = text.split('\n')
        globals_ = []
        i = 0
        while i < len(lines):
            line = lines[i]
            i += 1
            if not line or line[0] in ';\t ':
                continue
            if line[0] == '%':
                name, _, body = line.partition(' = type ')
                self.types[unquoted(name)] = body
            elif line[0] == '@':
                globals_.append(line)
            elif line[0] == '!':
                m = re.match(r'!([\w.]+) = (?:distinct )?!\{(.*)\}$', line)
                if m:
                    (self.metadata if m[1].isdigit() else self.named)[m[1]] = m[2]
            elif line.startswith('define '):
                end = i
                while lines[end] != '}':
                    end += 1
                f = Reader(self, line).header()
                self.functions[f.name] = f
                f.blocks = lines[i:end]           # read when asked for
                i = end + 1
            elif line.startswith('declare '):
                m = re.search(r'@("[^"]*"|[-\w.$]+)\(', line)
                self.declared[unquoted('@' + m[1])] = line
        for name, body in list(self.types.items()):
            if isinstance(body, str):
                self.type_named(name)
        for line in globals_:
            self.read_global(line)

    def type_named(self, name):
        t = self.types.get(name)
        if isinstance(t, str):
            t = ('struct', (), False) if t == 'opaque' else Reader(self, t).type()
            self.types[name] = t
        if t is None:
            raise Unsupported('the type %s' % name)
        return t

    def read_global(self, line):
        r = Reader(self, line)
        g = Global()
        g.name, g.value, g.external, g.space, g.section, g.align = unquoted(r.next()), None, False, 0, '', 1
        r.expect('=')
        while r.peek() not in ('global', 'constant'):
            word = r.next()
            if word in ('external', 'extern_weak'):
                g.external = True
            elif word == 'addrspace':
                r.expect('(')
                g.space = int(r.next())
                r.expect(')')
            elif word in ('alias', 'ifunc'):
                return
        g.constant = r.next() == 'constant'
        g.type = r.type()
        if not g.external and r.peek() not in (',', None):
            try:
                g.value = r.constant(g.type)
            except Unsupported:
                g.value = None         # like llvm.global_ctors: nothing a shader reads
        m = re.search(r', section "([^"]*)"', line)
        g.section = m[1] if m else ''
        m = re.search(r', align (\d+)', line)
        g.align = int(m[1]) if m else alignment(g.type) if g.type[0] != 'void' else 1
        self.globals[g.name] = g

    def function(self, name):
        """A function with its blocks read."""
        f = self.functions[name]
        if f.blocks and isinstance(f.blocks[0], str):
            f.blocks = self.read_blocks(f)
        return f

    def read_blocks(self, f):
        lines = f.blocks
        blocks, now = [], None
        i = 0
        while i < len(lines):
            line = lines[i]
            i += 1
            if not line.strip() or line.lstrip()[0] == ';':
                continue
            if line[0] not in ' \t':
                label = line.partition(':')[0] if line[0] != '"' else line[:line.index('":') + 1]
                now = Block(unquoted('%' + label))
                blocks.append(now)
                continue
            if now is None:
                unnamed = sum(1 for p in f.parameters if p.name.isdigit())
                now = Block(str(unnamed))
                blocks.append(now)
            if line.startswith('  switch ') or line.rstrip().endswith('['):
                while lines[i].strip() != ']':
                    line += ' ' + lines[i].strip()
                    i += 1
                line += ' ]'
                i += 1
            c = Reader(self, line).instruction()
            if c is None:
                continue
            if c.op in ENDS:
                now.end = c
            elif c.op == 'phi':
                now.phis.append(c)
            else:
                now.code += library_atomic(c) if c.op == 'call' and c.info.startswith('__atomic_') else [c]
        by_name = {b.name: b for b in blocks}
        for b in blocks:
            if b.end.op == 'br':
                b.after = list(b.end.info)
            elif b.end.op == 'switch':
                b.after = [b.end.info[0]] + [t for _, t in b.end.info[1]]
            for s in dict.fromkeys(b.after):
                by_name[s].before.append(b.name)
        return blocks


class Reader:
    """One line's tokens, read from the left."""

    def __init__(self, module, text):
        self.module, self.t, self.i, self.text = module, tokens(text), 0, text

    def peek(self, ahead=0):
        i = self.i + ahead
        return self.t[i] if i < len(self.t) else None

    def next(self):
        self.i += 1
        return self.t[self.i - 1] if self.i <= len(self.t) else None

    def expect(self, what):
        got = self.next()
        if got != what:
            raise Unsupported('%r where %r should be: %s' % (got, what, self.text.strip()[:200]))

    def take(self, what):
        if self.peek() == what:
            self.i += 1
            return True
        return False

    def flags(self):
        found = []
        while self.peek() in FLAGS:
            found.append(self.next())
        return found

    # ---- types ----

    def type(self):
        t = self.next()
        if t in FLOATS:
            r = FLOATS[t]
        elif re.fullmatch(r'i\d+', t):
            r = ('int', int(t[1:]))
        elif t == 'ptr':
            space = 0
            if self.take('addrspace'):
                self.expect('(')
                space = int(self.next())
                self.expect(')')
            r = ('ptr', space)
        elif t == 'void':
            r = VOID
        elif t in ('<', '['):
            n = int(self.next())
            self.expect('x')
            e = self.type()
            self.expect('>' if t == '<' else ']')
            r = ('vec' if t == '<' else 'array', n, e)
        elif t in ('{', '<{'):
            close, parts = {'{': '}', '<{': '}>'}[t], []
            while not self.take(close):
                parts.append(self.type())
                self.take(',')
            r = ('struct', tuple(parts), t == '<{')
        elif t[0] == '%':
            r = self.module.type_named(unquoted(t))
        elif t in ('label', 'metadata', 'token', 'opaque'):
            r = (t,)
        else:
            raise Unsupported('the type %s: %s' % (t, self.text.strip()[:200]))
        if self.peek() == '(' and self.t[self.i - 1] != ')' and r != VOID and self.function_type():
            return ('function', r)
        return r

    def function_type(self):
        """Skip the parameter types of a variadic callee: (ptr, ...)."""
        depth, i = 0, self.i
        while i < len(self.t):
            depth += {'(': 1, ')': -1}.get(self.t[i], 0)
            i += 1
            if not depth:
                break
        if self.t[i - 2] == '...':
            self.i = i
            return True
        return False

    # ---- values ----

    def value(self, t):
        if self.peek()[0] == '%':
            return Ref(t, unquoted(self.next()))
        return self.constant(t)

    def constant(self, t):
        w = self.next()
        if w[0] == '@':
            return Address(t, unquoted(w))
        if w in ('undef', 'poison'):
            return Const(t, None)
        if w in ('zeroinitializer', 'null', 'false'):
            return Const(t, 0)
        if w == 'true':
            return Const(t, 1)
        if w == 'none':
            return Const(t, 0)
        if w in ('<', '[', '{', '<{'):
            close, parts = {'<': '>', '[': ']', '{': '}', '<{': '}>'}[w], []
            while not self.take(close):
                e = self.type()
                parts.append(self.constant(e))
                self.take(',')
            return Const(t, parts)
        if w[0] == 'c' and w[1:2] == '"':
            raw = re.sub(r'\\([0-9A-Fa-f]{2})', lambda m: chr(int(m[1], 16)), w[2:-1])
            return Const(t, [Const(('int', 8), ord(c)) for c in raw])
        if w == 'splat':
            self.expect('(')
            e = self.type()
            v = self.constant(e)
            self.expect(')')
            return Const(t, [v] * t[1])
        if w == 'getelementptr':
            self.flags()
            if self.take('inrange'):
                self.skip()
            self.expect('(')
            e = self.type()
            self.expect(',')
            base = self.constant(self.type())
            at = 0
            first = True
            while self.take(','):
                self.flags()
                index = self.constant(self.type())
                if first:
                    at += index.value * size(e)
                elif e[0] == 'struct':
                    at += offsets(e)[index.value]
                    e = e[1][index.value]
                else:
                    e = e[2]
                    at += index.value * size(e)
                first = False
            self.expect(')')
            if isinstance(base, Address):
                return Address(t, base.name, base.offset + at)
            return Const(t, (base.value or 0) + at)
        if w in CASTS:
            self.expect('(')
            v = self.constant(self.type())
            self.expect('to')
            self.type()
            self.expect(')')
            if isinstance(v, Address):
                return Address(t, v.name, v.offset)
            return Const(t, v.value)
        if t[0] == 'float':
            return Const(t, float_bits(w, t[1]))
        if t[0] == 'int':
            return Const(t, int(w) & ((1 << t[1]) - 1))
        raise Unsupported('the constant %s: %s' % (w, self.text.strip()[:200]))

    def skip(self):
        """Past a balanced (...)."""
        depth = 0
        while True:
            depth += {'(': 1, ')': -1}.get(self.next(), 0)
            if not depth:
                return

    def attributes(self):
        """Past the attributes before a type or a value."""
        while self.peek() is not None:
            w = self.peek()
            if w[0] in '%@<[{(),' or w in FLOATS or w in ('ptr', 'void', 'metadata', 'label', '...') or re.fullmatch(r'i\d+', w):
                return
            self.next()
            if self.peek() == '(':
                self.skip()
            elif w in ('align', 'section', 'gc', 'prefix') or (w == 'cc'):
                self.next()

    def typed(self):
        t = self.type()
        return self.value(t)

    # ---- functions ----

    def header(self):
        f = Function()
        self.expect('define')
        f.attributes = self.text
        while True:
            w = self.peek()
            if w in FLOATS or w in ('ptr', 'void', '<', '[', '{', '<{') or w[0] == '%' or re.fullmatch(r'i\d+', w):
                break
            self.next()
            if self.peek() == '(':
                self.skip()
        f.type = self.type()
        f.name = unquoted(self.next())
        self.expect('(')
        f.parameters = []
        while not self.take(')'):
            if self.take('...'):
                continue
            t = self.type()
            while self.peek() not in (',', ')') and self.peek()[0] != '%':
                self.next()
                if self.peek() == '(':
                    self.skip()
            name = unquoted(self.next()) if self.peek()[0] == '%' else str(len(f.parameters))
            f.parameters.append(Ref(t, name))
            self.take(',')
        return f

    def instruction(self):
        name = None
        if self.peek()[0] == '%' and self.peek(1) == '=':
            name = unquoted(self.next())
            self.next()
        while self.peek() in ('tail', 'musttail', 'notail'):
            self.next()
        op = self.next()
        read = getattr(self, 'read_' + op, None)
        if read:
            return read(name)
        if op in BINARY:
            self.flags()
            t = self.type()
            a = self.value(t)
            self.expect(',')
            return Instruction(op, name, t, [a, self.value(t)])
        if op in CASTS:
            self.flags()
            a = self.typed()
            self.expect('to')
            return Instruction(op, name, self.type(), [a])
        raise Unsupported('the instruction %s' % self.text.strip()[:200])

    def read_fneg(self, name):
        self.flags()
        a = self.typed()
        return Instruction('fneg', name, a.type, [a])

    def read_freeze(self, name):
        a = self.typed()
        return Instruction('freeze', name, a.type, [a])

    def compare(self, op, name):
        self.flags()
        how = self.next()
        t = self.type()
        a = self.value(t)
        self.expect(',')
        r = ('vec', t[1], ('int', 1)) if t[0] == 'vec' else ('int', 1)
        return Instruction(op, name, r, [a, self.value(t)], how)

    def read_icmp(self, name):
        return self.compare('icmp', name)

    def read_fcmp(self, name):
        return self.compare('fcmp', name)

    def read_select(self, name):
        self.flags()
        c = self.typed()
        self.expect(',')
        a = self.typed()
        self.expect(',')
        return Instruction('select', name, a.type, [c, a, self.typed()])

    def read_phi(self, name):
        self.flags()
        t = self.type()
        args, blocks = [], []
        while True:
            self.expect('[')
            args.append(self.value(t))
            self.expect(',')
            blocks.append(unquoted(self.next()))
            self.expect(']')
            if not self.take(','):
                break
            if self.peek()[0] == '!':
                break
        return Instruction('phi', name, t, args, blocks)

    def read_alloca(self, name):
        self.take('inalloca')
        t = self.type()
        n, align = 1, alignment(t)
        while self.take(','):
            if self.take('align'):
                align = int(self.next())
            elif self.take('addrspace'):
                self.skip()
            elif self.peek()[0] == '!':
                break
            else:
                count = self.typed()
                if not isinstance(count, Const):
                    raise Unsupported('an array whose length is not constant')
                n = count.value
        return Instruction('alloca', name, ('ptr', 0), [], (size(t) * n, align))

    def ordering(self):
        """What follows a memory instruction's operands: (atomic, align)."""
        atomic, align = None, None
        while self.peek() is not None:
            w = self.next()
            if w in ORDERS:
                atomic = w
            elif w == 'align':
                align = int(self.next())
            elif w[0] == '!':
                break
            elif w == 'syncscope':
                self.skip()
        return atomic, align

    def read_load(self, name):
        flags = self.flags()
        t = self.type()
        self.expect(',')
        p = self.typed()
        atomic, align = self.ordering()
        return Instruction('load', name, t, [p], (atomic if 'atomic' in flags else None, align or alignment(t)))

    def read_store(self, name):
        flags = self.flags()
        v = self.typed()
        self.expect(',')
        p = self.typed()
        atomic, align = self.ordering()
        return Instruction('store', None, VOID, [v, p], (atomic if 'atomic' in flags else None, align or alignment(v.type)))

    def read_getelementptr(self, name):
        while self.peek() in FLAGS or self.peek() == 'inrange':
            self.next()
            if self.peek() == '(':
                self.skip()
        e = self.type()
        self.expect(',')
        args = [self.typed()]
        while self.take(','):
            if self.peek()[0] == '!':
                break
            self.flags()
            args.append(self.typed())
        return Instruction('getelementptr', name, args[0].type, args, e)

    def read_extractelement(self, name):
        v = self.typed()
        self.expect(',')
        return Instruction('extractelement', name, v.type[2], [v, self.typed()])

    def read_insertelement(self, name):
        v = self.typed()
        self.expect(',')
        e = self.typed()
        self.expect(',')
        return Instruction('insertelement', name, v.type, [v, e, self.typed()])

    def read_shufflevector(self, name):
        a = self.typed()
        self.expect(',')
        b = self.typed()
        self.expect(',')
        mask = self.typed()
        n = mask.type[1]
        pick = [e.value for e in mask.value] if isinstance(mask.value, list) else [mask.value] * n
        return Instruction('shufflevector', name, ('vec', n, a.type[2]), [a, b], pick)

    def indices(self):
        at = []
        while self.take(','):
            if self.peek()[0] == '!':
                break
            at.append(int(self.next()))
        return at

    def read_extractvalue(self, name):
        v = self.typed()
        at = self.indices()
        t = v.type
        for i in at:
            t = t[1][i] if t[0] == 'struct' else t[2]
        return Instruction('extractvalue', name, t, [v], at)

    def read_insertvalue(self, name):
        v = self.typed()
        self.expect(',')
        e = self.typed()
        return Instruction('insertvalue', name, v.type, [v, e], self.indices())

    def read_call(self, name):
        self.flags()
        self.attributes()
        while self.peek() == 'spir_func':
            self.next()
        t = self.type()
        if t[0] == 'function':
            t = t[1]
        callee = self.next()
        if callee[0] != '@':
            if callee[0] == '%':
                raise Unsupported('a call through a pointer')
            raise Unsupported('the call %s' % self.text.strip()[:200])
        self.expect('(')
        args, aligns = [], []                 # of a call, `aligns` says what is known of each argument
        while not self.take(')'):
            if self.peek() == 'metadata':
                return None                   # what debuggers and optimizers are told
            t_ = self.type()
            aligns.append(1)
            while self.peek() not in (',', ')') and self.peek() is not None:
                w = self.peek()
                if w[0] in '%@<[{' or w[0].isdigit() or w[0] in '-+' or w in (
                        'undef', 'poison', 'zeroinitializer', 'null', 'true', 'false', 'getelementptr', 'splat', 'inttoptr', 'addrspacecast',
                        'ptrtoint', 'bitcast'):
                    break
                self.next()
                if self.peek() == '(':
                    self.skip()
                elif w == 'align':
                    aligns[-1] = int(self.next())
            args.append(self.value(t_))
            self.take(',')
        return Instruction('call', name, t, args, unquoted(callee), aligns)

    def read_atomicrmw(self, name):
        self.flags()
        how = self.next()
        p = self.typed()
        self.expect(',')
        v = self.typed()
        self.ordering()
        return Instruction('atomicrmw', name, v.type, [p, v], how)

    def read_cmpxchg(self, name):
        self.flags()
        p = self.typed()
        self.expect(',')
        a = self.typed()
        self.expect(',')
        b = self.typed()
        self.ordering()
        return Instruction('cmpxchg', name, ('struct', (a.type, ('int', 1)), False), [p, a, b])

    def read_fence(self, name):
        return Instruction('fence', None, VOID, [])

    def read_ret(self, name):
        t = self.type()
        return Instruction('ret', None, VOID, [] if t == VOID else [self.value(t)])

    def read_unreachable(self, name):
        return Instruction('unreachable', None, VOID, [])

    def read_br(self, name):
        if self.take('label'):
            return Instruction('br', None, VOID, [], [unquoted(self.next())])
        c = self.typed()
        self.expect(',')
        self.expect('label')
        a = unquoted(self.next())
        self.expect(',')
        self.expect('label')
        return Instruction('br', None, VOID, [c], [a, unquoted(self.next())])

    def read_switch(self, name):
        v = self.typed()
        self.expect(',')
        self.expect('label')
        default = unquoted(self.next())
        self.expect('[')
        cases = []
        while not self.take(']'):
            c = self.typed()
            self.expect(',')
            self.expect('label')
            cases.append((c, unquoted(self.next())))
        return Instruction('switch', None, VOID, [v], (default, cases))
