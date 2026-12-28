"""One shader, from LLVM IR to a SPIR-V module for Vulkan.

The IR is what clang makes of a shader whose resources and stage inputs and
outputs are reached through the functions shader_abi.h declares for a GPU.
Everything is inlined by then, so a module is one function.

Pointers. Vulkan has two kinds: addresses of buffers, which are 64-bit
numbers, and variables, which cannot be computed with. So a pointer to a
variable is a 32-bit distance into an array that holds the variable, or all
the variables one pointer may refer to; `Memory` is such an array.

Phis become variables, and so does a value used where the nested blocks of
the output no longer show that it was computed: every driver turns them back
into values.
"""
import os
import re
import threading
import sys

import llvmir
from llvmir import Address, Const, Ref, Unsupported, bits, size, stored
from spirv import (CONSTANT, FUNCTION, IMAGE, INPUT, OUTPUT, PHYSICAL, PRIVATE, PUSH, WORKGROUP, Builder)
from structure import Structure, dominators, reverse_postorder

HERE = os.path.dirname(os.path.abspath(__file__))


def enumerators(prefix):
    """{name: number} of an enum in shader_abi.h whose names start so."""
    text = open(os.path.join(HERE, 'shader_abi.h')).read()
    m = re.search(r'enum\s+\w*\s*\{\s*(%s[^}]*)\}' % prefix, text)
    out, i = {}, 0
    for name, start, more in re.findall(r'(\w+)(?:\s*=\s*(\w+)\s*\+\s*(\d+))?\s*(?:,|$)', re.sub(r'/\*.*?\*/', '', m[1], flags=re.S)):
        out[name[len(prefix):]] = i = out[start[len(prefix):]] + int(more) if start else i
        i += 1
    return out


IO = enumerators('BN_IO_')
IO_NAME = {i: n for n, i in IO.items()}
PUSHED = enumerators('BN_PUSH_')
VERTEX, FRAGMENT, KERNEL = 1, 2, 3
MODEL = {VERTEX: 0, FRAGMENT: 4, KERNEL: 5}
BUILTIN = {  # of an input or output: the number and how many components it has
    'POSITION': (0, 4), 'POINT_SIZE': (1, 1), 'LAYER': (9, 1), 'VIEWPORT': (10, 1), 'VERTEX_ID': (42, 1), 'INSTANCE_ID': (43, 1),
    'BASE_VERTEX': (4424, 1), 'BASE_INSTANCE': (4425, 1), 'FRONT_FACING': (17, 1), 'PRIMITIVE_ID': (7, 1), 'SAMPLE_ID': (18, 1),
    'POINT_COORD': (16, 2), 'BARYCENTRIC': (5286, 3), 'DEPTH': (22, 1), 'STENCIL': (5014, 1),
}
INTERPOLATED = {  # the varyings, by how they are interpolated: decorations
    'VARYING': (), 'FLAT': (14,), 'LINEAR': (13,), 'CENTROID': (16,), 'SAMPLE': (17,), 'CENTROID_LINEAR': (16, 13), 'SAMPLE_LINEAR': (17, 13),
}
FIRST_CONSTANT = 16        # the numbers of specialization constants below it have fixed meanings: BN_SPEC_*
SPEC = enumerators('BN_SPEC_')

PIXEL, SAMP_MIP_SHIFT, SAMP_S_SHIFT, SAMP_BORDER_SHIFT = 1 << 13, 2, 4, 17        # of a sampler's word: BN_SAMP_*

I1, I8, I16, I32, I64 = [('int', n) for n in (1, 8, 16, 32, 64)]
F16, F32 = ('float', 16), ('float', 32)


def container(n):
    return 1 if n == 1 else 8 if n <= 8 else 16 if n <= 16 else 32 if n <= 32 else 64


def wide(t):
    """A vector that SPIR-V has no type for: its elements are kept apart."""
    return t[0] == 'vec' and not 2 <= t[1] <= 4


class Pointer:
    """`memory` is None for a buffer's address. The place is `base`, an id or None for 0, and `at` bytes on."""
    __slots__ = ('memory', 'base', 'at')

    def __init__(self, memory, base, at=0):
        self.memory, self.base, self.at = memory, base, at


class Memory:
    """Variables laid out one after another in an array."""

    def __init__(self, storage):
        self.storage = storage
        self.at, self.length = {}, 0        # {object: its place}
        self.initial = []                   # (place, bytes)
        self.accesses = []                  # (type, align)
        self.atomic = False
        self.element = self.variable = None


class Mixed:
    """What a pointer refers to that is a buffer's address or a place among variables, as the shader runs: a 64-bit
    number, with the top bit set for a place in the memory `of`."""

    def __init__(self, of):
        self.of = of


SPECIALIZED = Memory(None)                  # the globals whose values are given when a pipeline is made


class Pointers:
    """What every pointer in a function may refer to: the device's buffers, or a Memory."""

    def __init__(self, module, function):
        self.module, self.function = module, function
        brought = {}
        while True:
            self.sort(brought)
            again = self.brought()
            if {n: (set(a), b) for n, (a, b) in again.items()} == {n: (set(a), b) for n, (a, b) in brought.items()}:
                return
            brought = again

    def sort(self, brought):
        """Which pointers may be to the same things. `brought` has the loads of pointers from variables that pointers
        to variables were stored in: {name: ({name: the pointer stored}, whether a buffer's may have been too)}."""
        self.up, self.objects, self.device, self.group = {}, {}, set(), set()
        module, function = self.module, self.function
        given, joins = [], []
        for b in function.blocks:
            for c in b.phis + b.code:
                if c.op == 'alloca':
                    self.object(c.name, ('local', c.name))
                elif c.op == 'getelementptr' or c.op in ('freeze', 'bitcast', 'addrspacecast') and c.type[0] == 'ptr':
                    self.join(c.name, c.args[0])
                elif c.op in ('phi', 'select') and c.type[0] == 'ptr':
                    joins.append((c.name, [a for a in c.args[1 if c.op == 'select' else 0:] if not isinstance(a, Const)]))
                elif c.name in brought:
                    joins.append((c.name, list(brought[c.name][0].values())))
                    if brought[c.name][1]:
                        self.device.add(self.find(c.name))
                elif c.type[0] == 'ptr':
                    given.append(c)
                for a in c.args:
                    if isinstance(a, Address):
                        self.address(a)
        for c in given:
            if c.op == 'call' and c.info == 'bn_threadgroup':
                self.group.add(self.find(c.name))
            else:
                self.device.add(self.find(c.name))
        mixed = self.meet(joins)
        self.device, self.group = {self.find(x) for x in self.device}, {self.find(x) for x in self.group}
        workgroup = Memory(WORKGROUP)
        self.workgroup = workgroup
        self.memory = {}
        for root in {self.find(x) for x in self.up}:
            objects = self.objects.get(root, [])
            if root in self.group or any(kind == 'group' for kind, _ in objects):
                if root in self.device or any(kind != 'group' for kind, _ in objects):
                    raise Unsupported('a pointer to threadgroup memory or other memory')
                self.memory[root] = workgroup
            elif any(kind == 'given' for kind, _ in objects):
                self.memory[root] = SPECIALIZED
            elif objects:
                if root in self.device:
                    raise Unsupported('a pointer to a buffer or a variable')
                self.memory[root] = Memory(PRIVATE if any(kind == 'global' for kind, _ in objects) else FUNCTION)
            else:
                self.memory[root] = None
            for o in objects:
                self.place(self.memory[root], o)
        for root, variables in mixed.items():
            self.memory[self.find(root)] = Mixed(self.memory[self.find(variables)])

    def brought(self):
        """The loads of pointers that `sort` takes. A pointer in a variable is as in Mixed, whatever it is to."""
        held, up = {}, {}                   # what is in each Memory; those that are copied to one another count as one

        def one(m):
            while m in up:
                m = up[m]
            return m

        def place(a):
            m = self.of(a)
            return m.of if isinstance(m, Mixed) else m

        def holds(m, a=None):
            pointers, buffers = held.setdefault(one(m), ({}, set()))
            if a is None:
                buffers.add(True)
            else:
                pointers['@' + a.name if isinstance(a, Address) else a.name] = a

        def copied(to, source):
            if not to:
                if source:
                    self.kept.append(source)
            elif not source:
                holds(to)
            elif one(to) is not one(source):
                (pointers, buffers), away = held.setdefault(one(to), ({}, set())), held.pop(one(source), ({}, set()))
                pointers.update(away[0])
                buffers |= away[1]
                up[one(source)] = one(to)
        self.kept, loads, numbers = [], [], {}
        code = [c for b in self.function.blocks for c in b.code]
        for c in code:
            if c.op == 'load' and c.type[0] == 'ptr':
                loads.append(c)
            elif c.op == 'load':
                numbers[c.name] = c
        for c in code:
            if c.op == 'store':
                v, to = c.args[0], place(c.args[1])
                if v.type[0] == 'ptr':
                    if isinstance(v, Const):
                        continue
                    if not self.of(v):
                        if to:
                            holds(to)
                    elif not to or to.storage == WORKGROUP or to is SPECIALIZED or self.of(v) is SPECIALIZED:
                        raise Unsupported('a pointer to a variable, stored in a buffer')
                    else:
                        holds(to, v)
                elif isinstance(v, Ref) and v.name in numbers:
                    copied(to, place(numbers[v.name].args[0]))
                elif to and 'ptr' in str(v.type):
                    raise Unsupported('a structure with pointers, stored whole')
                elif to and ('int', 64) in (v.type, v.type[-1]) and not isinstance(v, Const):
                    holds(to)
            elif c.op == 'call' and c.info.startswith(('llvm.memcpy', 'llvm.memmove')):
                copied(place(c.args[0]), place(c.args[1]))
        if any(held.get(one(m), ({},))[0] for m in self.kept):
            raise Unsupported('a pointer to a variable, copied to a buffer')
        out = {}
        for c in loads:
            m = place(c.args[0])
            pointers, buffers = held.get(one(m), ({}, set())) if m else ({}, set())
            if pointers:
                out[c.name] = pointers, bool(buffers) or isinstance(self.of(c.args[0]), Mixed)
        return out

    def meet(self, joins):
        """Join the pointers that phis and selects bring together. Where those are both buffers and variables only the
        result is Mixed: {it: a pointer to the variables}."""
        named = [(name, [self.address(a) if isinstance(a, Address) else a.name for a in args]) for name, args in joins]
        kinds = {}
        for x in list(self.up):
            root = self.find(x)
            kinds[root] = ({'variable'} if self.objects.get(root) or x in self.group else set()) | ({'buffer'} if x in self.device else set()) | kinds.get(root, set())
        again = True
        while again:
            again = False
            for name, args in named:
                have = kinds.setdefault(self.find(name), set())
                new = set().union(have, *(kinds.get(self.find(a), set()) for a in args))
                if new != have:
                    kinds[self.find(name)], again = new, True
        is_mixed = {name: len(kinds[self.find(name)]) > 1 for name, _ in named}
        variables = {}
        for name, args in named:
            for a in args:
                if not is_mixed[name] or len(kinds.get(self.find(a), ())) > 1:
                    self.unite(name, a)
        for name, args in named:
            if is_mixed[name]:
                for a in args:
                    root = self.find(a)
                    if kinds.get(root) == {'variable'}:
                        other = variables.setdefault(self.find(name), a)
                        self.unite(other, a)
        return variables

    def find(self, x):
        up = self.up
        up.setdefault(x, x)
        while up[x] != x:
            up[x] = up[up[x]]
            x = up[x]
        return x

    def object(self, name, o):
        root = self.find(name)
        if o not in self.objects.setdefault(root, []):
            self.objects[root].append(o)

    def address(self, a):
        g = self.module.globals.get(a.name)
        if g is None:
            raise Unsupported('the address of %s' % a.name)
        kind = 'group' if g.section == 'threadgroup' or g.space == 3 else 'given' if g.external else 'global'
        self.object('@' + a.name, (kind, a.name))
        return '@' + a.name

    def join(self, name, other):
        if isinstance(other, Const):
            self.find(name)
            return
        self.unite(name, self.address(other) if isinstance(other, Address) else other.name)

    def unite(self, a, b):
        a, b = self.find(a), self.find(b)
        if a != b:
            self.up[a] = b
            for o in self.objects.pop(a, []):
                if o not in self.objects.setdefault(b, []):
                    self.objects[b].append(o)

    def place(self, memory, o):
        kind, name = o
        if memory is SPECIALIZED or o in memory.at:
            return
        if kind == 'local':
            n = self.locals[name] if hasattr(self, 'locals') else 0
        else:
            g = self.module.globals[name]
            n = size(g.type)
            if kind == 'global' and g.value is not None:
                memory.initial.append((memory.length, llvmir.constant_bytes(g.value)))
        memory.at[o] = memory.length
        memory.length = llvmir.round_up(memory.length + n, 16)

    def of(self, a):
        """The memory of a pointer, None for the device's."""
        if isinstance(a, Const):
            return None
        return self.memory[self.find('@' + a.name if isinstance(a, Address) else a.name)]


class Image:
    """What a texture argument's shape says (BN_SHAPE in metal_stdlib.h)."""

    def __init__(self, shape):
        self.type, self.depth, self.kind, self.access = shape & 15, shape >> 4 & 1, shape >> 5 & 3, shape >> 8 & 3
        self.array = self.type in (1, 3, 6, 8)
        self.many = self.type in (4, 8)
        self.cube = self.type in (5, 6)
        self.axes = {0: 1, 1: 1, 7: 3, 5: 3, 6: 3, 9: 1}.get(self.type, 2)
        self.buffer = self.type == 9
        self.stored = self.access in (1, 2)


class Shader:
    def __init__(self, module, name, stage):
        self.module, self.stage, self.name = module, stage, name
        self.f = module.function(name)
        self.b = Builder()
        self.lines = []                     # what the renderer has to know: see gpu.txt in source.py
        self.values, self.variables, self.spare = {}, {}, {}
        self.io, self.images, self.constants, self.samplers = {}, {}, {}, {}
        self.loaded = {}
        self.chosen = self.pushed = None
        self.locals = []                    # variables of the function: (type, id)

    # ---- types and constants ----

    def type(self, t):
        k = t[0]
        if k == 'int':
            if t[1] > 64:
                raise Unsupported('numbers of %d bits' % t[1])
            return self.b.bool() if t[1] == 1 else self.b.int(container(t[1]))
        if k == 'float':
            if t[1] not in (16, 32):
                raise Unsupported('double precision')
            return self.b.float(t[1])
        if k == 'vec':
            return self.b.vector(self.type(t[2]), t[1])
        if k == 'ptr':
            return self.b.int(64)
        raise Unsupported('a value of type %r' % (t,))

    def scalar(self, t, value):
        """A constant of a scalar type."""
        if t == I1:
            return self.b.truth(value & 1)
        if t[0] == 'float':
            return self.b.constant(self.type(t), value, t[1])
        n = container(bits(t))
        return self.b.constant(self.b.int(n), value, n)

    def constant(self, t, value):
        k = t[0]
        if k == 'ptr':
            return Pointer(None, None, value or 0)
        if k in ('int', 'float'):
            return self.scalar(t, value or 0)
        parts = value if isinstance(value, list) else None
        if k == 'vec':
            e = [self.scalar(t[2], ((p.value or 0) if parts else 0)) for p in (parts or [None] * t[1])]
            return e if wide(t) else self.b.composite(self.type(t), *e)
        elements = t[1] if k == 'struct' else [t[2]] * t[1]
        return [self.constant(e, parts[i].value if parts else 0) for i, e in enumerate(elements)]

    # ---- values ----

    def get(self, a):
        if isinstance(a, Ref):
            v = self.values.get(a.name)
            if a.name in self.spare:
                return self.reload(a)
            if v is None:
                raise Unsupported('%%%s before it is computed' % a.name)
            return v
        if isinstance(a, Const):
            return self.constant(a.type, a.value)
        g = self.module.globals[a.name]
        memory = self.pointers.of(a)
        if memory is SPECIALIZED:
            return Pointer(SPECIALIZED, a.name, self.signed(a.offset))
        kind = 'group' if memory.storage == WORKGROUP else 'global'
        return Pointer(memory, None, memory.at[kind, g.name] + self.signed(a.offset))

    @staticmethod
    def signed(n):
        n &= (1 << 64) - 1
        return n - (1 << 64) if n >> 63 else n

    @staticmethod
    def reckoned(memory):
        """The type of the number a pointer is."""
        return I32 if memory and not isinstance(memory, Mixed) else I64

    def leaves(self, t, v):
        """A value's parts, each one id, with their types."""
        if t[0] == 'ptr':
            return [(self.reckoned(v.memory), self.place(v))]
        if t[0] == 'struct':
            return [x for e, p in zip(t[1], v) for x in self.leaves(e, p)]
        if t[0] == 'array':
            return [x for p in v for x in self.leaves(t[2], p)]
        if wide(t):
            return [(t[2], x) for x in v]
        return [(t, v)]

    def shape(self, t, memory):
        """The types leaves() would give."""
        if t[0] == 'ptr':
            return [self.reckoned(memory)]
        if t[0] == 'struct':
            return [x for e in t[1] for x in self.shape(e, None)]
        if t[0] == 'array':
            return self.shape(t[2], None) * t[1]
        return [t[2]] * t[1] if wide(t) else [t]

    def rebuild(self, t, ids, memory):
        """The value with these leaves, taken from the front of a list."""
        if t[0] == 'ptr':
            return Pointer(memory, ids.pop(0))
        if t[0] == 'struct':
            return [self.rebuild(e, ids, None) for e in t[1]]
        if t[0] == 'array':
            return [self.rebuild(t[2], ids, None) for _ in range(t[1])]
        if wide(t):
            return [ids.pop(0) for _ in range(t[1])]
        return ids.pop(0)

    def variable(self, t):
        i = self.b.id()
        self.locals.append((self.b.pointer(FUNCTION, self.type(t)), i))
        return i

    def reload(self, a):
        """A value whose block does not lead here in the output, from its variable."""
        key = ('spare', a.name)
        if key not in self.loaded:
            t, variables = self.spare[a.name]
            memory = self.pointers.of(a) if a.type[0] == 'ptr' else None
            self.loaded[key] = self.rebuild(t, [self.b.make('Load', self.type(l), v) for l, v in variables], memory)
        return self.loaded[key]

    def let(self, c, v):
        self.values[c.name] = v
        if c.name in self.spare:
            t, variables = self.spare[c.name]
            for (_, var), (_, i) in zip(variables, self.leaves(t, v)):
                self.b.do('Store', var, i)

    def known(self, a):
        """The number an operand always is, or None."""
        if isinstance(a, Const) and not isinstance(a.value, list):
            return a.value or 0
        return None

    # ---- arithmetic on ids ----

    def each(self, t, f, *v):
        """f(element or vector type, ids...), once, or for each element of a wide vector."""
        if wide(t):
            return [f(t[2], *(x[i] for x in v)) for i in range(t[1])]
        return f(t, *v)

    def element(self, t):
        return t[2] if t[0] == 'vec' else t

    def splat(self, t, i):
        """The scalar i in each element of a (narrow) type."""
        if t[0] != 'vec':
            return i
        op = 'ConstantComposite' if i in self.b.known else None
        if op:
            return self.b.composite(self.type(t), *[i] * t[1])
        return self.b.make('CompositeConstruct', self.type(t), *[i] * t[1])

    def number(self, t, value):
        """The same number in every element."""
        return self.splat(t, self.scalar(self.element(t), value))

    def like(self, t, e):
        """The type t with elements of type e."""
        return ('vec', t[1], e) if t[0] == 'vec' else e

    def add(self, t, a, b):
        ka, kb = self.b.known.get(a), self.b.known.get(b)
        if ka and kb:
            return self.scalar(t, ka[1] + kb[1])
        if ka and not ka[1]:
            return b
        if kb and not kb[1]:
            return a
        return self.b.make('IAdd', self.type(t), a, b)

    def times(self, t, a, n):
        k = self.b.known.get(a)
        if k:
            return self.scalar(t, k[1] * n)
        if n == 1:
            return a
        if n & n - 1 == 0:
            return self.b.make('ShiftLeftLogical', self.type(t), a, self.scalar(t, n.bit_length() - 1))
        return self.b.make('IMul', self.type(t), a, self.scalar(t, n))

    def trim(self, t, i):
        """Clear what a number of an odd width does not have."""
        e = self.element(t)
        if e[0] != 'int' or container(e[1]) == e[1]:
            return i
        return self.b.make('BitwiseAnd', self.type(t), i, self.number(t, (1 << e[1]) - 1))

    def extended(self, t, i):
        """A number of an odd width, with its sign in the bits above."""
        e = self.element(t)
        n = container(e[1])
        if n == e[1]:
            return i
        by = self.number(t, n - e[1])
        return self.b.make('ShiftRightArithmetic', self.type(t), self.b.make('ShiftLeftLogical', self.type(t), i, by), by)

    def extract(self, t, v, i):
        """Element i of a vector (a number); the vector itself when a scalar."""
        if t[0] != 'vec':
            return v
        return v[i] if wide(t) else self.b.make('CompositeExtract', self.type(t[2]), v, i)

    def elements(self, t, v):
        return [self.extract(t, v, i) for i in range(t[1])] if t[0] == 'vec' else [v]

    def gather(self, t, parts):
        """A vector of these elements."""
        if t[0] != 'vec':
            return parts[0]
        if wide(t):
            return parts
        if all(p in self.b.known for p in parts):
            return self.b.composite(self.type(t), *parts)
        return self.b.make('CompositeConstruct', self.type(t), *parts)

    def cast(self, to, i):
        return self.b.make('Bitcast', self.type(to), i)

    def as_words(self, t, v, width):
        """The bits of a vector or scalar as unsigned numbers of `width` bits, least first."""
        e = self.element(t)
        n = bits(e)
        out = []
        for x in self.elements(t, v):
            if e == I1:
                x, n = self.b.make('Select', self.type(I8), x, self.scalar(I8, 1), self.scalar(I8, 0)), 8
            elif e[0] == 'float':
                x = self.cast(('int', n), x)
            if n <= width:
                out.append(x)
            else:
                halves = self.apart(x, n, 32) if n // width > 4 else [x]        # 64 bits to 8: by way of 32
                out.extend(p for h in halves for p in self.apart(h, n // len(halves), width))
        if n < width:
            k = width // n
            if len(out) % k:
                out.extend([self.scalar(('int', n), 0)] * (k - len(out) % k))
            out = [self.joined(out[i:i + k], n, width) for i in range(0, len(out), k)]
        return out

    def joined(self, parts, n, width):
        """Numbers of n bits as one of `width`."""
        if len(parts) > 4:
            half = len(parts) // 2
            parts = [self.joined(parts[:half], n, width // 2), self.joined(parts[half:], n, width // 2)]
            n = width // 2
        return self.cast(('int', width), self.b.make('CompositeConstruct', self.type(('vec', len(parts), ('int', n))), *parts))

    def from_words(self, t, words, width):
        """The reverse of as_words."""
        e = self.element(t)
        n = 8 if e == I1 else bits(e)
        if n < width:
            k, out = width // n, []
            if k > 4:
                words = [x for w in words for x in self.apart(w, width, 32)]
                width, k = 32, 32 // n
            for w in words:
                out.extend(self.apart(w, width, n))
            words = out
        elif n > width:
            k = n // width
            words = [self.joined(words[i:i + k], width, n) for i in range(0, len(words), k)]
        words = words[:t[1] if t[0] == 'vec' else 1]
        if e == I1:
            words = [self.b.make('INotEqual', self.type(I1), w, self.scalar(I8, 0)) for w in words]
        elif e[0] == 'float':
            words = [self.cast(e, w) for w in words]
        return self.gather(t, words)

    def apart(self, w, width, n):
        k = width // n
        parts = self.cast(('vec', k, ('int', n)), w)
        return [self.b.make('CompositeExtract', self.type(('int', n)), parts, i) for i in range(k)]

    # ---- memory ----

    def place(self, p):
        """Where a pointer points, as one number: an address, or bytes into its memory."""
        t = self.reckoned(p.memory)
        at = self.scalar(t, p.at)
        if p.memory is SPECIALIZED:
            raise Unsupported('a pointer to a function constant')
        return at if p.base is None else self.add(t, p.base, at)

    def moved(self, p, dynamic, by):
        """p, `by` bytes and the 64-bit number `dynamic` further on."""
        if p.memory is SPECIALIZED and dynamic is not None:
            raise Unsupported('an index into a function constant')
        if dynamic is None:
            return Pointer(p.memory, p.base, p.at + by)
        t = self.reckoned(p.memory)
        if t == I32:
            dynamic = self.b.make('UConvert', self.type(I32), dynamic)
        return Pointer(p.memory, dynamic if p.base is None else self.add(t, p.base, dynamic), p.at + by)

    def as_mixed(self, m, p):
        """p, a buffer's or a variable's, as one that may be either."""
        if p.memory is m:
            return p
        x = self.place(p)
        if p.memory:
            x = self.b.make('BitwiseOr', self.type(I64), self.b.make('UConvert', self.type(I64), x), self.scalar(I64, 1 << 63))
        return Pointer(m, x)

    def either(self, p):
        """(whether a Mixed pointer is to a variable, it as one, it as a buffer's). The wrong one is to memory that may
        be read: the variables' start, or the arguments."""
        b, x = self.b, self.place(p)
        variable = b.make('SLessThan', b.bool(), x, self.scalar(I64, 0))
        at = b.make('Select', self.type(I32), variable, b.make('UConvert', self.type(I32), x), b.uint(0))
        address = b.make('Select', self.type(I64), variable, self.place(self.call_args(None)), x)
        return variable, Pointer(p.memory.of, at), Pointer(None, address)

    def choose_element(self, m):
        """The type of the array behind a memory: that of every access, or else words small enough for all."""
        types = {t for t, _ in m.accesses}
        if m.atomic:
            types = {I32}
        elif len(types) == 1:
            t = next(iter(types))
            if t[0] in ('int', 'float') and t != I1 and container(bits(t)) == bits(t) or t[0] == 'vec' and not wide(t) and self.element(t)[0] == 'float':
                if all(a >= size(t) for _, a in m.accesses):
                    m.element = t
        if not m.element:
            n = 32
            for t, a in m.accesses:
                e = self.element(t)
                n = min(n, 8 * a, 8 if e == I1 else container(bits(e)) if e[0] != 'ptr' else 32)
            if m.atomic and n < 32:
                raise Unsupported('atomics beside smaller numbers in one memory')
            m.element = ('float', n) if types and n != 8 and all(self.element(t) == ('float', n) for t in types) else ('int', n)

    def declare(self, m):
        e, n = m.element, max(1, (m.length + size(m.element) - 1) // size(m.element))
        if m.storage == WORKGROUP:
            self.lines.append('threadgroup %d %d' % (size(e), m.length))
            length = self.b.specialized(SPEC['THREADGROUP'], value=n)
        else:
            length = self.b.uint(n)
        array = self.b.array_of(self.type(e), length)
        if m.storage == FUNCTION:
            m.variable = self.b.id()
            self.locals.append((self.b.pointer(FUNCTION, array), m.variable))
            return
        initial = []
        if m.initial:
            data = bytearray(n * size(e))
            for at, b in m.initial:
                data[at:at + len(b)] = b
            count, inner = (e[1], bits(e[2]) // 8) if e[0] == 'vec' else (1, bits(e) // 8)
            parts = []
            for i in range(n):
                k = [self.scalar(self.element(e), int.from_bytes(data[i * size(e) + j * inner:][:inner], 'little')) for j in range(count)]
                parts.append(self.b.composite(self.type(e), *k) if count > 1 else k[0])
            initial = [self.b.composite(array, *parts)]
        m.variable = self.b.variable(m.storage, array, *initial)

    def slot(self, p, by):
        """A SPIR-V pointer to the element of p's memory `by` bytes on."""
        m = p.memory
        step = size(m.element)
        at = p.at + by
        if p.base is None:
            index = self.b.uint(at // step)
        else:
            index = p.base
            if at % step:
                index, at = self.add(I32, index, self.b.uint(at)), 0
            if step > 1:
                index = self.b.make('ShiftRightLogical', self.type(I32), index, self.b.uint(step.bit_length() - 1))
            index = self.add(I32, index, self.b.uint(at // step))
        return self.b.make('AccessChain', self.b.pointer(m.storage, self.type(m.element)), m.variable, index)

    def reach(self, p, t):
        """A SPIR-V pointer to a t in a buffer."""
        key = ('reach', p.base, p.at, t)
        if key not in self.loaded:
            self.loaded[key] = self.b.make('ConvertUToPtr', self.b.pointer(PHYSICAL, self.type(t)), self.place(p))
        return self.loaded[key]

    def in_memory(self, t):
        """The type that stands for t in memory."""
        e = self.element(t)
        if e == I1:
            return self.like(t, I8)
        if e[0] == 'int' and container(e[1]) != e[1]:
            return self.like(t, ('int', container(e[1])))
        return I64 if t[0] == 'ptr' else t

    def load(self, t, p, align):
        if t[0] in ('struct', 'array') or t[0] == 'vec' and t[2][0] == 'ptr':
            elements = list(zip(t[1], llvmir.offsets(t))) if t[0] == 'struct' else [(t[2], i * size(t[2])) for i in range(t[1])]
            return [self.load(e, Pointer(p.memory, p.base, p.at + at), min(align, at & -at or align)) for e, at in elements]
        if p.memory is SPECIALIZED:
            return self.given(t, p)
        if isinstance(p.memory, Mixed):
            variable, one, other = self.either(p)
            both = zip(self.leaves(t, self.load(t, one, align)), self.leaves(t, self.load(t, other, align)))
            return self.rebuild(t, [self.b.make('Select', self.type(l), self.splat(self.like(l, I1), variable), x, y) for (l, x), (_, y) in both], None)
        m = self.in_memory(t)
        if p.memory is None:
            if wide(m):
                step = bits(m[2]) // 8
                v = [self.load(m[2], Pointer(None, p.base, p.at + i * step), min(align, step)) for i in range(m[1])]
            else:
                self.small(m)
                v = self.b.make('Load', self.type(m), self.reach(p, m), 2, max(align, bits(self.element(m)) // 8))
        elif m == p.memory.element:
            v = self.b.make('Load', self.type(m), self.slot(p, 0))
        else:
            v = self.gathered(m, p)
        if t[0] == 'ptr':
            return Pointer(None, v)
        if self.element(t) == I1:
            return self.each(t, lambda e, x: self.b.make('INotEqual', self.type(e), x, self.number(self.like(e, I8), 0)), v)
        return self.each(t, self.trim, v)

    def gathered(self, t, p):
        """A t from an array of smaller things."""
        e = p.memory.element
        if e[0] == 'vec':
            raise Unsupported('part of a vector in memory')
        n, step = stored(t), size(e)
        parts = [self.b.make('Load', self.type(e), self.slot(p, i)) for i in range(0, n, step)]
        if self.element(t) == e:
            return self.gather(t, parts)
        if e[0] == 'float':
            parts = [self.cast(('int', e[1]), x) for x in parts]
        return self.from_words(t, parts, step * 8)

    def store(self, t, v, p, align):
        if t[0] in ('struct', 'array') or t[0] == 'vec' and t[2][0] == 'ptr':
            elements = list(zip(t[1], llvmir.offsets(t))) if t[0] == 'struct' else [(t[2], i * size(t[2])) for i in range(t[1])]
            for (e, at), x in zip(elements, v):
                self.store(e, x, Pointer(p.memory, p.base, p.at + at), min(align, at & -at or align))
            return
        if isinstance(p.memory, Mixed):
            raise Unsupported('a store to a buffer or a variable')
        m = self.in_memory(t)
        if t[0] == 'ptr':
            v = self.place(self.as_mixed(v.memory if isinstance(v.memory, Mixed) else None, v))
        elif self.element(t) == I1:
            v = self.each(t, lambda e, x: self.b.make('Select', self.type(self.like(e, I8)), x, self.number(self.like(e, I8), 1),
                                                      self.number(self.like(e, I8), 0)), v)
        if p.memory is None:
            if wide(m):
                step = bits(m[2]) // 8
                for i, x in enumerate(v):
                    self.store(m[2], x, Pointer(None, p.base, p.at + i * step), min(align, step))
                return
            self.small(m)
            self.b.do('Store', self.reach(p, m), v, 2, max(align, bits(self.element(m)) // 8))
        elif m == p.memory.element:
            self.b.do('Store', self.slot(p, 0), v)
        else:
            e = p.memory.element
            if e[0] == 'vec':
                raise Unsupported('part of a vector in memory')
            parts = self.elements(m, v) if self.element(m) == e else self.as_words(m, v, bits(e))
            if self.element(m) != e and e[0] == 'float':
                parts = [self.cast(e, x) for x in parts]
            for i, x in enumerate(parts):
                self.b.do('Store', self.slot(p, i * size(e)), x)

    def small(self, t):
        """Note the use of small numbers in buffers."""
        n = bits(self.element(t))
        if n in (8, 16):
            self.b.need('StorageBuffer%dBitAccess' % n)

    def given(self, t, p):
        """A value set when the pipeline is made: 32-bit constants, as Vulkan takes them."""
        out = []
        e = self.element(t)
        n = 1 if e == I1 else bits(e) // 8
        for i in range(t[1] if t[0] == 'vec' else 1):
            at = p.at + i * n
            parts = []
            for word in range(max(1, n // 4)):
                key = (p.base, at + 4 * word, min(n, 4))
                if key not in self.constants:
                    self.constants[key] = FIRST_CONSTANT + len(self.constants) + len(self.samplers)
                    self.lines.append('constant %d %s %d %d' % ((self.constants[key],) + key))
                parts.append(self.b.specialized(self.constants[key]))
            if n == 8:
                x = self.joined(parts, 32, 64)
            elif n == 4:
                x = parts[0]
            elif e == I1:
                x = self.b.make('INotEqual', self.type(I1), parts[0], self.b.uint(0))
            else:
                x = self.b.make('UConvert', self.type(('int', 8 * n)), parts[0])
            out.append(self.cast(e, x) if e[0] == 'float' else x)
        return self.gather(t, out)

    # ---- the function ----

    def translate(self):
        b, f = self.b, self.f
        b.need('Shader', 'PhysicalStorageBufferAddresses', 'SignedZeroInfNanPreserve')
        b.int(64)
        self.structure = Structure(f.blocks)
        reached = self.structure.at
        f.blocks = [x for x in f.blocks if x.name in reached]
        Pointers.locals = {c.name: c.info[0] for x in f.blocks for c in x.code if c.op == 'alloca'}
        self.pointers = Pointers(self.module, f)
        self.look()
        self.find_spare()
        memories = {id(m): m for m in self.pointers.memory.values() if m and m is not SPECIALIZED and not isinstance(m, Mixed)}
        for m in memories.values():
            if m.accesses or m.atomic or m.storage == WORKGROUP:
                self.choose_element(m)
                self.declare(m)
        blocks = {x.name: x for x in f.blocks}
        pieces, out = self.structure.pieces, []
        for p in pieces:
            p.number = b.id()
        first = b.id()
        if self.structure.chooses:
            self.chosen = self.variable(I32)
        for x in f.blocks:
            for c in x.phis:
                memory = self.pointers.of(Ref(c.type, c.name)) if c.type[0] == 'ptr' else None
                self.variables[c.name] = [(t, self.variable(t)) for t in self.shape(c.type, memory)]
        for p in pieces:
            b.now = code = []
            out.append((p, code))
            self.loaded = {}
            for what in p.code:
                if what[0] == 'block':
                    self.block(blocks[what[1]])
                elif what[0] == 'edge':
                    self.edge(what[1], blocks[what[2]])
                else:
                    b.do('Store', self.chosen, b.uint(what[1]))
            self.finish(p)
        body = []
        b.now = start = []
        self.begin()
        main, void = b.id(), b.void()
        b.write(body, 'Function', void, main, 0, b.once('TypeFunction', void))
        b.write(body, 'Label', first)
        for t, i in self.locals:
            b.write(body, 'Variable', t, i, FUNCTION)
        body.extend(start)
        b.write(body, 'Branch', pieces[0].number)
        for p, code in out:
            b.write(body, 'Label', p.number)
            body.extend(code)
        b.write(body, 'FunctionEnd')
        b.body = body
        self.modes(main)
        return b.module(MODEL[self.stage], main, 'main')

    def modes(self, main):
        b = self.b
        b.write(b.modes, 'ExecutionMode', main, 4461, 32)
        if 'Float16' in b.capabilities:
            b.write(b.modes, 'ExecutionMode', main, 4461, 16)
        if self.stage == FRAGMENT:
            b.write(b.modes, 'ExecutionMode', main, 7)
            if any(what == IO['DEPTH'] for what, _, _ in self.io):
                b.write(b.modes, 'ExecutionMode', main, 12)
            if any(what == IO['STENCIL'] for what, _, _ in self.io):
                b.write(b.modes, 'ExecutionMode', main, 5027)
            if 'bn_early_tests' in self.calls:
                b.write(b.modes, 'ExecutionMode', main, 9)
        if self.stage == KERNEL:
            b.write(b.modes, 'ExecutionModeId', main, 38, *[b.specialized(SPEC['SIZE_' + a], value=1) for a in 'XYZ'])

    def begin(self):
        """What outputs hold when the shader does not set them."""
        if self.stage != VERTEX:
            return
        for name in ('POINT_SIZE', 'LAYER', 'VIEWPORT'):
            if name == 'POINT_SIZE' or (IO[name], 0, OUTPUT) in self.io:
                kind = F32 if name == 'POINT_SIZE' else I32
                self.put(IO[name], 0, 0, kind, self.scalar(kind, 0x3f800000 if name == 'POINT_SIZE' else 0))

    def look(self):
        """What the instructions ask for, before any is written: accesses to memories, and stage inputs and outputs."""
        self.calls = set()
        self.parts = {}                     # (what, index, storage) -> how many components
        of = self.pointers.of
        for x in self.f.blocks:
            for c in x.code:
                if c.op == 'load':
                    self.access(of(c.args[0]), c.type, c.info[1])
                elif c.op == 'store':
                    self.access(of(c.args[1]), c.args[0].type, c.info[1])
                if c.op in ('load', 'store') and c.info[0] and isinstance(of(c.args[-1]), Memory):
                    of(c.args[-1]).atomic = True
                elif c.op in ('atomicrmw', 'cmpxchg'):
                    m = of(c.args[0])
                    if isinstance(m, Mixed):
                        raise Unsupported('an atomic operation on a buffer or a variable')
                    if m:
                        m.atomic = True
                elif c.op == 'call':
                    self.calls.add(c.info)
                    if c.info.startswith(('llvm.memcpy', 'llvm.memmove', 'llvm.memset')):
                        n = self.known(c.args[2])
                        sides = c.args[:1 if 'memset' in c.info else 2]
                        t = I32 if n is not None and n % 4 == 0 and min(c.aligns[:len(sides)]) >= 4 else I8
                        for a in sides:
                            self.access(of(a), t, size(t))
                    elif c.info in ('bn_in_f', 'bn_in_u', 'bn_out_f', 'bn_out_u', 'bn_out_i'):
                        what, index, part = [self.known(a) for a in c.args[:3]]
                        if what is None or index is None or part is None:
                            raise Unsupported('a stage input or output chosen as the shader runs')
                        key = (what, index, INPUT if c.info[3] == 'i' else OUTPUT)
                        self.parts[key] = max(self.parts.get(key, 0), part + 1)

    def access(self, m, t, align):
        if isinstance(m, Mixed):
            m = m.of
        if m is None or m is SPECIALIZED:
            return
        if t[0] == 'struct':
            for e, at in zip(t[1], llvmir.offsets(t)):
                self.access(m, e, min(align, at & -at or align))
        elif t[0] == 'array':
            self.access(m, t[2], min(align, size(t[2])))
        else:
            m.accesses.append((self.in_memory(t), align))

    def find_spare(self):
        """Values used where the output's blocks do not show that they were computed first."""
        pieces = self.structure.pieces
        order = reverse_postorder(pieces[0], lambda p: p.after())
        before = {p: [] for p in order}
        for p in order:
            for s in p.after():
                before[s].append(p)
        idom = dominators(order, before)
        at = {p: i for i, p in enumerate(order)}
        home = {}
        for p in pieces:
            for w in p.code:
                if w[0] == 'block':
                    home[w[1]] = p
        blocks = {x.name: x for x in self.f.blocks}
        made = {}
        for x in self.f.blocks:
            for c in x.phis + x.code:
                if c.name:
                    made[c.name] = (home[x.name], c)

        def use(a, p):
            if not isinstance(a, Ref) or a.name in self.spare or a.name not in made:
                return
            d, c = made[a.name]
            if d is p or p not in at:
                return
            q = p
            while at[q] > at[d]:
                q = idom[q]
            if q is not d:
                memory = self.pointers.of(a) if a.type[0] == 'ptr' else None
                self.spare[a.name] = (c.type, [(t, self.variable(t)) for t in self.shape(c.type, memory)])
        for p in pieces:
            for w in p.code:
                if w[0] == 'block':
                    for c in blocks[w[1]].code:
                        for a in c.args:
                            use(a, p)
                elif w[0] == 'edge':
                    for c in blocks[w[2]].phis:
                        use(c.args[c.info.index(w[1])], p)
            if p.end[0] == 'if' and p.end[1][0] != 'chosen':
                use(p.end[1][1], p)

    def block(self, x):
        for c in x.phis:
            memory = self.pointers.of(Ref(c.type, c.name)) if c.type[0] == 'ptr' else None
            self.let(c, self.rebuild(c.type, [self.b.make('Load', self.type(t), v) for t, v in self.variables[c.name]], memory))
        for c in x.code:
            v = getattr(self, 'do_' + c.op, self.other)(c)
            if c.name is not None and v is not None:
                self.let(c, v)

    def edge(self, a, y):
        for c, v in [(c, self.get(c.args[c.info.index(a)])) for c in y.phis if self.known_undefined(c.args[c.info.index(a)]) is False]:
            if c.type[0] == 'ptr':
                v = self.converted(v, self.pointers.of(Ref(c.type, c.name)))
            for (_, var), (_, i) in zip(self.variables[c.name], self.leaves(c.type, v)):
                self.b.do('Store', var, i)

    def converted(self, p, memory):
        """A pointer that a phi or a select brings to `memory`."""
        if isinstance(memory, Mixed):
            return self.as_mixed(memory, p)
        return Pointer(memory, None, 0xffffffff) if memory and p.memory is None else p       # null

    @staticmethod
    def known_undefined(a):
        return isinstance(a, Const) and a.value is None

    def finish(self, p):
        b, e = self.b, p.end
        condition = None
        if e[0] == 'if':
            how = e[1]
            if how[0] == 'value':
                condition = self.get(how[1])
            elif how[0] == 'cases':
                v, t = self.get(how[1]), how[1].type
                for k in how[2]:
                    c = b.make('LogicalEqual' if t == I1 else 'IEqual', b.bool(), v, self.scalar(t, k.value))
                    condition = c if condition is None else b.make('LogicalOr', b.bool(), condition, c)
            else:
                condition = b.make('IEqual', b.bool(), b.make('Load', b.int(), self.chosen), b.uint(how[1]))
        if p.merge:
            if p.merge[0] == 'loop':
                b.do('LoopMerge', p.merge[1].number, p.merge[2].number, 0)
            else:
                b.do('SelectionMerge', p.merge[1].number, 0)
        if e[0] == 'go':
            b.do('Branch', e[1].number)
        elif e[0] == 'inside':
            b.do('Switch', b.uint(0), e[1].number)
        elif e[0] == 'if':
            b.do('BranchConditional', condition, e[2].number, e[3].number)
        else:
            b.do('Return' if e[0] == 'return' else 'Unreachable')

    # ---- instructions ----

    def other(self, c):
        op = BINARY.get(c.op)
        if op:
            return self.binary(c, op)
        raise Unsupported('the instruction %s' % c.op)

    def binary(self, c, op):
        t, e = c.type, self.element(c.type)
        a, b = self.get(c.args[0]), self.get(c.args[1])
        if e == I1:
            op = {'and': 'LogicalAnd', 'or': 'LogicalOr', 'mul': 'LogicalAnd'}.get(c.op, 'LogicalNotEqual')
        odd = e[0] == 'int' and container(e[1]) != e[1]

        def one(t, x, y):
            if odd and c.op in ('sdiv', 'srem', 'ashr'):
                x = self.extended(t, x)
                if c.op != 'ashr':
                    y = self.extended(t, y)
            r = self.b.make(op, self.type(t), x, y)
            return self.trim(t, r) if odd else r
        return self.each(t, one, a, b)

    def do_fneg(self, c):
        return self.each(c.type, lambda t, x: self.b.make('FNegate', self.type(t), x), self.get(c.args[0]))

    def do_freeze(self, c):
        return self.get(c.args[0])

    def do_alloca(self, c):
        m = self.pointers.of(Ref(c.type, c.name))
        return Pointer(m, None, m.at['local', c.name])

    def do_icmp(self, c):
        t = c.args[0].type
        a, b = self.get(c.args[0]), self.get(c.args[1])
        if t[0] == 'ptr':
            if isinstance(a.memory, Mixed) or isinstance(b.memory, Mixed):
                m = a.memory if isinstance(a.memory, Mixed) else b.memory
                a, b = self.as_mixed(m, a), self.as_mixed(m, b)
            elif (a.memory is None) != (b.memory is None):         # a variable is never null
                return self.b.truth(c.info != 'eq')
            t = self.reckoned(a.memory)
            a, b = self.place(a), self.place(b)
        e = self.element(t)
        if e == I1:
            if c.info not in ('eq', 'ne'):
                raise Unsupported('an order of booleans')
            op = 'LogicalEqual' if c.info == 'eq' else 'LogicalNotEqual'
        else:
            op = INTEGERS[c.info]

        def one(t, x, y):
            if c.info[0] == 's':
                x, y = self.extended(t, x), self.extended(t, y)
            return self.b.make(op, self.type(self.like(t, I1)), x, y)
        return self.each(t, one, a, b)

    def do_fcmp(self, c):
        t = c.args[0].type
        r = lambda t: self.type(self.like(t, I1))
        a, b = self.get(c.args[0]), self.get(c.args[1])
        if c.info in ('true', 'false'):
            return self.constant(self.like(t, I1), [Const(I1, int(c.info == 'true'))] * t[1] if t[0] == 'vec' else int(c.info == 'true'))
        if c.info in ('ord', 'uno'):
            def nan(t, x, y):
                n = self.b.make('LogicalOr', r(t), self.b.make('IsNan', r(t), x), self.b.make('IsNan', r(t), y))
                return n if c.info == 'uno' else self.b.make('LogicalNot', r(t), n)
            return self.each(t, nan, a, b)
        return self.each(t, lambda t, x, y: self.b.make(REALS[c.info], r(t), x, y), a, b)

    def do_select(self, c):
        k, a, b = [self.get(x) for x in c.args]
        t, kt = c.type, c.args[0].type
        if t[0] == 'ptr':
            m = self.pointers.of(Ref(t, c.name))
            if m is SPECIALIZED:
                raise Unsupported('a pointer to one function constant or another')
            pt = self.reckoned(m)
            a, b = self.converted(a, m), self.converted(b, m)
            return Pointer(m, self.b.make('Select', self.type(pt), k, self.place(a), self.place(b)))
        if t[0] in ('struct', 'array') or wide(t) or kt[0] == 'vec' and wide(kt):
            if kt[0] == 'vec':
                return [self.b.make('Select', self.type(t[2]), *x) for x in zip(k, a, b)]
            both = zip(self.leaves(t, a), self.leaves(t, b))
            return self.rebuild(t, [self.b.make('Select', self.type(l), self.splat(self.like(l, I1), k), x, y) for (l, x), (_, y) in both], None)
        return self.b.make('Select', self.type(t), k, a, b)

    # conversions

    def do_trunc(self, c):
        return self.each2(c, lambda s, t, x: self.narrowed(s, t, x))

    def each2(self, c, f):
        """f(from, to, id) over a conversion's vectors."""
        s, t, v = c.args[0].type, c.type, self.get(c.args[0])
        if wide(t):
            return [f(s[2], t[2], x) for x in v]
        return f(s, t, v)

    def narrowed(self, s, t, x):
        se, te = self.element(s), self.element(t)
        if te == I1:
            one = self.number(s, 1)
            return self.b.make('INotEqual', self.type(t), self.b.make('BitwiseAnd', self.type(s), x, one), self.number(s, 0))
        if container(se[1]) != container(te[1]):
            x = self.b.make('UConvert', self.type(t), x)
        return self.trim(t, x)

    def do_zext(self, c):
        def one(s, t, x):
            if self.element(s) == I1:
                return self.b.make('Select', self.type(t), x, self.number(t, 1), self.number(t, 0))
            return x if container(bits(self.element(s))) == container(bits(self.element(t))) else self.b.make('UConvert', self.type(t), x)
        return self.each2(c, one)

    def do_sext(self, c):
        def one(s, t, x):
            if self.element(s) == I1:
                return self.trim(t, self.b.make('Select', self.type(t), x, self.number(t, -1), self.number(t, 0)))
            x = self.extended(s, x)
            if container(bits(self.element(s))) != container(bits(self.element(t))):
                x = self.b.make('SConvert', self.type(t), x)
            return self.trim(t, x)
        return self.each2(c, one)

    def do_fptrunc(self, c):
        return self.each2(c, lambda s, t, x: self.b.make('FConvert', self.type(t), x))

    do_fpext = do_fptrunc

    def do_uitofp(self, c):
        def one(s, t, x):
            if self.element(s) == I1:
                return self.b.make('Select', self.type(t), x, self.number(t, REAL_ONE[bits(self.element(t))]), self.number(t, 0))
            return self.b.make('ConvertUToF', self.type(t), x)
        return self.each2(c, one)

    def do_sitofp(self, c):
        def one(s, t, x):
            if self.element(s) == I1:
                return self.b.make('Select', self.type(t), x, self.number(t, REAL_ONE[bits(self.element(t))] | 1 << bits(self.element(t)) - 1),
                                   self.number(t, 0))
            return self.b.make('ConvertSToF', self.type(t), self.extended(s, x))
        return self.each2(c, one)

    def do_fptoui(self, c):
        op = 'ConvertFToU' if c.op == 'fptoui' else 'ConvertFToS'

        def one(s, t, x):
            if self.element(t) == I1:
                w = self.like(t, I32)
                return self.b.make('INotEqual', self.type(t), self.b.make(op, self.type(w), x), self.number(w, 0))
            return self.trim(t, self.b.make(op, self.type(t), x))
        return self.each2(c, one)

    do_fptosi = do_fptoui

    def do_ptrtoint(self, c):
        p = self.get(c.args[0])
        if p.memory:
            raise Unsupported('a variable\'s address as a number')
        x = self.place(p)
        return x if c.type == I64 else self.narrowed(I64, c.type, x)

    def do_inttoptr(self, c):
        x, s = self.get(c.args[0]), c.args[0].type
        return Pointer(None, x if s == I64 else self.b.make('UConvert', self.type(I64), x))

    def do_addrspacecast(self, c):
        return self.get(c.args[0])

    def do_bitcast(self, c):
        s, t, v = c.args[0].type, c.type, self.get(c.args[0])
        if s == t or t[0] == 'ptr':
            return v
        se, te = self.element(s), self.element(t)
        if se == I1 or te == I1:
            return self.packed(s, t, v)
        odd = [x for x in (se, te) if x[0] == 'int' and container(x[1]) != x[1]]
        if not odd and not wide(s) and not wide(t):
            return self.cast(t, v)
        n = min(bits(se), bits(te))
        if se == te:
            return self.gather(t, self.elements(s, v))
        if odd:                              # as 48 bits are to three of 16
            if max(bits(se), bits(te)) > 64 or n not in (8, 16, 32) or bits(se) % n or bits(te) % n:
                raise Unsupported('numbers of %d bits' % odd[0][1])
            parts = []
            for x in self.elements(s, v):
                x = self.cast(('int', n), x) if se[0] == 'float' and bits(se) == n else x
                parts += [x] if bits(se) == n else self.apart(x, container(bits(se)), n)[:bits(se) // n]
            if bits(te) == n:
                return self.gather(t, [self.cast(te, x) if te[0] == 'float' else x for x in parts])
            k, all_of = bits(te) // n, container(bits(te))
            none = [self.scalar(('int', n), 0)] * (all_of // n - k)
            return self.gather(t, [self.joined(parts[i:i + k] + none, n, all_of) for i in range(0, len(parts), k)])
        return self.from_words(t, self.as_words(s, v, n), n)

    def packed(self, s, t, v):
        """Between a vector of booleans and a number with a bit for each."""
        if self.element(s) == I1:
            if t[0] == 'vec':                # as four are to two numbers of two bits
                n, whole = bits(t[2]), self.packed(s, ('int', s[1]), v)
                if t[2][0] != 'int':
                    raise Unsupported('booleans and bits of other numbers')
                w = ('int', s[1])
                return self.gather(t, [self.trim(t[2], self.resized(w, t[2], self.b.make('ShiftRightLogical', self.type(w), whole, self.scalar(w, i * n)))) for i in range(t[1])])
            r = self.scalar(t, 0)
            for i, x in enumerate(self.elements(s, v)):
                r = self.b.make('BitwiseOr', self.type(t), r, self.b.make('Select', self.type(t), x, self.scalar(t, 1 << i), self.scalar(t, 0)))
            return r
        if s[0] == 'vec':
            n = bits(s[2])
            if t[0] != 'vec' or t[1] != n * s[1]:
                raise Unsupported('booleans and bits of other numbers')
            return [k for x in self.elements(s, v) for k in self.bits_of(s[2], x)]
        return self.gather(t, self.bits_of(s, v))

    def resized(self, s, t, v):
        return v if container(bits(s)) == container(bits(t)) else self.b.make('UConvert', self.type(t), v)

    def bits_of(self, s, v):
        zero = self.scalar(s, 0)
        return [self.b.make('INotEqual', self.type(I1), self.b.make('BitwiseAnd', self.type(s), v, self.scalar(s, 1 << i)), zero)
                for i in range(bits(s))]

    # vectors and aggregates

    def index(self, a):
        """An index into a vector and its type."""
        k = self.get(a)
        return (self.b.make('Select', self.type(I32), k, self.b.uint(1), self.b.uint(0)), I32) if a.type == I1 else (k, a.type)

    def do_extractelement(self, c):
        t, i = c.args[0].type, self.known(c.args[1])
        v = self.get(c.args[0])
        if i is not None:
            return self.extract(t, v, i)
        k, kt = self.index(c.args[1])
        if not wide(t):
            return self.b.make('VectorExtractDynamic', self.type(t[2]), v, k)
        r = v[0]
        for i, x in enumerate(v[1:], 1):
            r = self.b.make('Select', self.type(t[2]), self.b.make('IEqual', self.b.bool(), k, self.scalar(kt, i)), x, r)
        return r

    def do_insertelement(self, c):
        t, i = c.type, self.known(c.args[2])
        x = self.get(c.args[1])
        if i is not None and isinstance(c.args[0], Const) and not wide(t):
            parts = self.elements(t, self.get(c.args[0]))
            parts[i] = x
            return self.gather(t, parts)
        v = self.get(c.args[0])
        if wide(t):
            if i is not None:
                return v[:i] + [x] + v[i + 1:]
            k, kt = self.index(c.args[2])
            return [self.b.make('Select', self.type(t[2]), self.b.make('IEqual', self.b.bool(), k, self.scalar(kt, i)), x, y) for i, y in enumerate(v)]
        if i is not None:
            return self.b.make('CompositeInsert', self.type(t), x, v, i)
        return self.b.make('VectorInsertDynamic', self.type(t), v, x, self.index(c.args[2])[0])

    def do_shufflevector(self, c):
        t, s = c.type, c.args[0].type
        n, pick = s[1], [i or 0 for i in c.info]
        a = self.get(c.args[0])
        if wide(t) or wide(s):
            b = self.get(c.args[1]) if any(i >= n for i in pick) else None
            return self.gather(t, [self.extract(s, a, i) if i < n else self.extract(s, b, i - n) for i in pick])
        b = self.get(c.args[1]) if any(i >= n for i in pick) else a
        if pick == list(range(n)):
            return a
        return self.b.make('VectorShuffle', self.type(t), a, b, *pick)

    def do_extractvalue(self, c):
        v = self.get(c.args[0])
        for i in c.info:
            v = v[i]
        return v

    def do_insertvalue(self, c):
        def put(v, at):
            if not at:
                return self.get(c.args[1])
            return v[:at[0]] + [put(v[at[0]], at[1:])] + v[at[0] + 1:]
        return put(self.get(c.args[0]), c.info)

    # memory

    def do_load(self, c):
        p = self.get(c.args[0])
        if c.info[0]:
            t = self.like(c.type, ('int', bits(c.type)))
            v = self.b.make('AtomicLoad', self.type(t), self.atomic_place(t, p), self.b.uint(1), self.b.uint(0))
            return self.cast(c.type, v) if t != c.type else v
        v = self.load(c.type, p, c.info[1])
        memory = self.pointers.of(Ref(c.type, c.name)) if c.type[0] == 'ptr' else None
        if isinstance(memory, Mixed):
            return Pointer(memory, v.base)
        return Pointer(memory, self.b.make('UConvert', self.type(I32), v.base)) if memory else v

    def do_store(self, c):
        p, v = self.get(c.args[1]), c.args[0]
        if self.known_undefined(v):
            return
        if c.info[0]:
            t = ('int', bits(v.type))
            x = self.get(v)
            self.b.do('AtomicStore', self.atomic_place(t, p), self.b.uint(1), self.b.uint(0), self.cast(t, x) if t != v.type else x)
        else:
            self.store(v.type, self.get(v), p, c.info[1])
        return None

    def atomic_place(self, t, p):
        if bits(t) == 64:
            self.b.need('Int64Atomics')
        elif bits(t) != 32:
            raise Unsupported('atomic operations on %d bits' % bits(t))
        if p.memory is None:
            return self.reach(p, t)
        return self.slot(p, 0)

    def do_atomicrmw(self, c):
        op = {'add': 'IAdd', 'sub': 'ISub', 'and': 'And', 'or': 'Or', 'xor': 'Xor', 'min': 'SMin', 'max': 'SMax', 'umin': 'UMin', 'umax': 'UMax',
              'xchg': 'Exchange'}.get(c.info)
        if not op:
            raise Unsupported('the atomic operation %s' % c.info)
        p, v = self.get(c.args[0]), self.get(c.args[1])
        t = ('int', bits(c.type))
        if t != c.type:
            v = self.cast(t, v)
        r = self.b.make('Atomic' + op, self.type(t), self.atomic_place(t, p), self.b.uint(1), self.b.uint(0), v)
        return self.cast(c.type, r) if t != c.type else r

    def do_cmpxchg(self, c):
        p, old, new = [self.get(a) for a in c.args]
        t = c.args[1].type
        if t[0] == 'ptr':
            raise Unsupported('an atomic pointer')
        zero = self.b.uint(0)
        r = self.b.make('AtomicCompareExchange', self.type(t), self.atomic_place(t, p), self.b.uint(1), zero, zero, new, old)
        return [r, self.b.make('IEqual', self.b.bool(), r, old)]

    def do_fence(self, c):
        self.b.do('MemoryBarrier', self.b.uint(1), self.b.uint(0x8 | 0x40 | 0x100 | 0x800))

    def do_getelementptr(self, c):
        p = self.get(c.args[0])
        e, at, dynamic = c.info, 0, None
        for i, a in enumerate(c.args[1:]):
            k = self.known(a)
            if i and e[0] == 'struct':
                at += llvmir.offsets(e)[k]
                e = e[1][k]
                continue
            if i:
                e = e[2]
            if k is not None:
                at += self.signed_of(a) * size(e)
                continue
            v = self.get(a)
            if a.type != I64:
                v = self.b.make('SConvert', self.type(I64), self.extended(a.type, v))
            v = self.times(I64, v, size(e))
            dynamic = v if dynamic is None else self.add(I64, dynamic, v)
        return self.moved(p, dynamic, at)

    @staticmethod
    def signed_of(a):
        n, k = a.type[1], a.value or 0
        return k - (1 << n) if k >> n - 1 else k

    # calls: the functions of shader_abi.h, LLVM's, and the C library's

    def do_call(self, c):
        name = c.info
        if name.startswith('llvm.'):
            name = name[5:].partition('.')[0]
            if name == 'experimental' or name in ('lifetime', 'assume', 'dbg', 'donothing', 'sideeffect', 'stackrestore', 'invariant', 'prefetch'):
                return None
            f = getattr(self, 'llvm_' + name, None)
            if f:
                return f(c)
        elif name.startswith('bn_'):
            f = getattr(self, 'call_' + name[3:], None)
            if f:
                return f(c)
        elif name.startswith('air.'):        # those that air.py leaves
            name = name.split('.')[1].removeprefix('fast_')
        elif name.endswith('f'):
            name = name[:-1]
        f = SAME.get(name)
        if f:
            args = [self.get(a) for a in c.args]
            return self.each(c.type, lambda t, *x: self.b.math(f, self.type(t), *x), *args)
        raise Unsupported('the function %s' % c.info)

    # LLVM's

    def llvm_expect(self, c):
        return self.get(c.args[0])

    def llvm_fmuladd(self, c):
        a, b, d = [self.get(x) for x in c.args]
        return self.each(c.type, lambda t, x, y, z: self.b.make('FAdd', self.type(t), self.b.make('FMul', self.type(t), x, y), z), a, b, d)

    def llvm_abs(self, c):
        return self.each(c.type, lambda t, x: self.trim(t, self.b.math('SAbs', self.type(t), self.extended(t, x))), self.get(c.args[0]))

    def ordered(self, c, name):
        a, b = self.get(c.args[0]), self.get(c.args[1])

        def one(t, x, y):
            if name[0] == 'S':
                x, y = self.extended(t, x), self.extended(t, y)
            return self.trim(t, self.b.math(name, self.type(t), x, y))
        return self.each(c.type, one, a, b)

    def llvm_smin(self, c):
        return self.ordered(c, 'SMin')

    def llvm_smax(self, c):
        return self.ordered(c, 'SMax')

    def llvm_umin(self, c):
        return self.ordered(c, 'UMin')

    def llvm_umax(self, c):
        return self.ordered(c, 'UMax')

    def llvm_copysign(self, c):
        a, b = self.get(c.args[0]), self.get(c.args[1])

        def one(t, x, y):
            n = bits(self.element(t))
            i = self.like(t, ('int', n))
            sign = self.b.make('BitwiseAnd', self.type(i), self.cast(i, y), self.number(i, 1 << n - 1))
            return self.cast(t, self.b.make('BitwiseOr', self.type(i), self.cast(i, self.b.math('FAbs', self.type(t), x)), sign))
        return self.each(c.type, one, a, b)

    def in_words(self, t, x, f):
        """f(32-bit type, id) for a number of at most 32 bits; 64-bit ones come as two."""
        w = self.like(t, I32)
        r = f(w, x if t == w else self.b.make('UConvert', self.type(w), x))
        return r if t == w else self.b.make('UConvert', self.type(t), r)

    def llvm_ctpop(self, c):
        def one(t, x):
            count = lambda w, y: self.b.make('BitCount', self.type(w), y)
            if bits(self.element(t)) <= 32:
                return self.in_words(t, x, count)
            if t[0] == 'vec':
                return self.gather(t, [one(t[2], e) for e in self.elements(t, x)])
            lo, hi = self.apart(x, 64, 32)
            return self.b.make('UConvert', self.type(I64), self.add(I32, count(I32, lo), count(I32, hi)))
        return self.each(c.type, one, self.get(c.args[0]))

    def llvm_ctlz(self, c):
        def one(t, x):
            if t[0] == 'vec':
                return self.gather(t, [one(t[2], e) for e in self.elements(t, x)])
            n = bits(t)
            # 31 less the number of the first bit set, which is -1 for 0
            zeros = lambda y, width: self.b.make('ISub', self.type(I32), self.b.uint(width - 1), self.b.math('FindUMsb', self.type(I32), y))
            if n <= 32:
                return self.in_words(t, x, lambda w, y: zeros(y, n))
            lo, hi = self.apart(x, 64, 32)
            none = self.b.make('IEqual', self.b.bool(), hi, self.b.uint(0))
            return self.b.make('UConvert', self.type(I64), self.b.make('Select', self.type(I32), none, zeros(lo, 64), zeros(hi, 32)))
        return self.each(c.type, one, self.get(c.args[0]))

    def llvm_cttz(self, c):
        def one(t, x):
            if t[0] == 'vec':
                return self.gather(t, [one(t[2], e) for e in self.elements(t, x)])
            n = bits(t)

            def zeros(y, width):
                none = self.b.make('IEqual', self.b.bool(), y, self.b.uint(0))
                return self.b.make('Select', self.type(I32), none, self.b.uint(width), self.b.math('FindILsb', self.type(I32), y))
            if n <= 32:
                return self.in_words(t, x, lambda w, y: zeros(y, n))
            lo, hi = self.apart(x, 64, 32)
            none = self.b.make('IEqual', self.b.bool(), lo, self.b.uint(0))
            high = self.add(I32, zeros(hi, 32), self.b.uint(32))
            return self.b.make('UConvert', self.type(I64), self.b.make('Select', self.type(I32), none, high, zeros(lo, 32)))
        return self.each(c.type, one, self.get(c.args[0]))

    def llvm_bitreverse(self, c):
        def one(t, x):
            n = bits(self.element(t))
            if n <= 32:
                def turn(w, y):
                    r = self.b.make('BitReverse', self.type(w), y)
                    return r if n == 32 else self.b.make('ShiftRightLogical', self.type(w), r, self.number(w, 32 - n))
                return self.in_words(t, x, turn)
            if t[0] == 'vec':
                return self.gather(t, [one(t[2], e) for e in self.elements(t, x)])
            lo, hi = [self.b.make('BitReverse', self.type(I32), y) for y in self.apart(x, 64, 32)]
            return self.joined([hi, lo], 32, 64)
        return self.each(c.type, one, self.get(c.args[0]))

    def llvm_bswap(self, c):
        def one(t, x):
            k = bits(t) // 8
            if k == 8:
                lo, hi = [one(I32, y) for y in self.apart(x, 64, 32)]
                return self.joined([hi, lo], 32, 64)
            return self.joined(self.apart(x, 8 * k, 8)[::-1], 8, 8 * k)
        t = c.type
        return self.gather(t, [one(self.element(t), x) for x in self.elements(t, self.get(c.args[0]))])

    def funnel(self, c, left):
        a, b, n = [self.get(x) for x in c.args]

        def one(t, x, y, n):
            ty, w = self.type(t), bits(self.element(t))
            n = self.b.make('BitwiseAnd', ty, n, self.number(t, w - 1))
            rest = self.b.make('ISub', ty, self.number(t, w), n)
            shifted = self.b.make('BitwiseOr', ty, self.b.make('ShiftLeftLogical', ty, x, n if left else rest),
                                  self.b.make('ShiftRightLogical', ty, y, rest if left else n))
            none = self.b.make('IEqual', self.type(self.like(t, I1)), n, self.number(t, 0))
            return self.b.make('Select', ty, none, x if left else y, shifted)
        return self.each(c.type, one, a, b, n)

    def llvm_fshl(self, c):
        return self.funnel(c, True)

    def llvm_fshr(self, c):
        return self.funnel(c, False)

    def overflowing(self, op, signed, t, x, y):
        """(x op y, whether that is not what it should be)."""
        ty, truth = self.type(t), self.type(self.like(t, I1))
        if op == 'mul':
            if bits(self.element(t)) != 32:
                raise Unsupported('a product of %d bits checked' % bits(self.element(t)))
            w = self.like(t, I64)
            up = 'SConvert' if signed else 'UConvert'
            r = self.b.make('IMul', self.type(w), self.b.make(up, self.type(w), x), self.b.make(up, self.type(w), y))
            low = self.b.make('UConvert', ty, r)
            return low, self.b.make('INotEqual', truth, self.b.make(up, self.type(w), low), r)
        r = self.b.make('IAdd' if op == 'add' else 'ISub', ty, x, y)
        if not signed:
            return r, self.b.make('ULessThan' if op == 'add' else 'UGreaterThan', truth, r, x) if op == 'add' else self.b.make('ULessThan', truth, x, y)
        zero = self.number(t, 0)
        moved = self.b.make('SLessThan', truth, r, x)
        expected = self.b.make('SLessThan' if op == 'add' else 'SGreaterThan', truth, y, zero)
        return r, self.b.make('LogicalNotEqual', truth, moved, expected)

    def checked(self, op, signed):
        def call(c):
            x, y = [self.get(a) for a in c.args]
            return list(self.overflowing(op, signed, c.args[0].type, x, y))
        return call

    def saturating(self, op, signed):
        def call(c):
            x, y = [self.get(a) for a in c.args]

            def one(t, x, y):
                r, over = self.overflowing(op, signed, t, x, y)
                n = bits(self.element(t))
                if signed:
                    truth = self.type(self.like(t, I1))
                    up = self.b.make('SLessThan', truth, r, self.number(t, 0))      # it went past the top
                    limit = self.b.make('Select', self.type(t), up, self.number(t, (1 << n - 1) - 1), self.number(t, 1 << n - 1))
                else:
                    limit = self.number(t, -1 if op == 'add' else 0)
                return self.b.make('Select', self.type(t), over, limit, r)
            return self.each(c.type, one, x, y)
        return call

    def __getattr__(self, name):
        m = re.fullmatch(r'llvm_([us])(add|sub|mul)', name)
        if not m:
            raise AttributeError(name)
        return lambda c: (self.saturating if c.info.split('.')[2] == 'sat' else self.checked)(m[2], m[1] == 's')(c)

    def llvm_vector(self, c):
        """llvm.vector.reduce.*"""
        op, t = c.info.split('.')[3], c.args[-1].type
        v = self.get(c.args[-1])
        r = self.get(c.args[0]) if len(c.args) > 1 else None
        if t[2] == I1 and not wide(t) and op in ('and', 'or'):
            return self.b.make('All' if op == 'and' else 'Any', self.b.bool(), v)
        ops = {'add': 'IAdd', 'mul': 'IMul', 'and': 'BitwiseAnd', 'or': 'BitwiseOr', 'xor': 'BitwiseXor', 'fadd': 'FAdd', 'fmul': 'FMul'}
        if t[2] == I1:
            ops = {'and': 'LogicalAnd', 'or': 'LogicalOr', 'xor': 'LogicalNotEqual', 'add': 'LogicalNotEqual', 'mul': 'LogicalAnd',
                   'umax': 'LogicalOr', 'umin': 'LogicalAnd'}
        for x in self.elements(t, v):
            if r is None:
                r = x
            elif op in ops:
                r = self.b.make(ops[op], self.type(t[2]), r, x)
            else:
                r = self.b.math({'smin': 'SMin', 'smax': 'SMax', 'umin': 'UMin', 'umax': 'UMax', 'fmin': 'NMin', 'fmax': 'NMax'}[op], self.type(t[2]), r, x)
        return r

    def llvm_is(self, c):
        """llvm.is.fpclass"""
        mask, t = self.known(c.args[1]), c.args[0].type
        n, m = {16: (16, 10), 32: (32, 23)}[bits(self.element(t))]

        def one(t, x):
            i, truth = self.like(t, ('int', n)), self.type(self.like(t, I1))
            v = self.cast(i, x)
            low = self.b.make('BitwiseAnd', self.type(i), v, self.number(i, (1 << n - 1) - 1))
            negative = self.b.make('INotEqual', truth, v, low)
            infinity, smallest = ((1 << n - 1 - m) - 1) << m, 1 << m
            within = lambda a, b: self.b.make('ULessThan', truth, self.b.make('ISub', self.type(i), low, self.number(i, a)), self.number(i, b - a))
            r = self.number(self.like(t, I1), 0)
            say = lambda k: self.b.make('LogicalOr', truth, r, k)
            quiet = infinity | 1 << m - 1
            if mask & 1:
                r = say(within(infinity + 1, quiet))
            if mask & 2:
                r = say(within(quiet, 1 << n - 1))
            # the classes with a sign: negative bit, positive bit, and the magnitudes
            for minus, plus, a, b in ((4, 512, infinity, infinity + 1), (8, 256, smallest, infinity), (16, 128, 1, smallest), (32, 64, 0, 1)):
                if mask & (minus | plus):
                    k = within(a, b)
                    if mask & (minus | plus) != minus | plus:
                        k = self.b.make('LogicalAnd', truth, k, negative if mask & minus else self.b.make('LogicalNot', truth, negative))
                    r = say(k)
            return r
        return self.each(t, one, self.get(c.args[0]))

    def llvm_fptoui(self, c):
        """llvm.fptoui.sat: what does not fit becomes the nearest number that does, and what is no number 0."""
        signed = c.info.startswith('llvm.fptosi')

        def one(s, t, x):
            b, n = self.b, bits(self.element(t))
            truth = self.type(self.like(s, I1))
            exponent, mantissa = {16: (15, 10), 32: (127, 23)}[bits(self.element(s))]
            most = n - 1 if signed else n                     # 2 to this is the first that is too large
            if most > exponent:                               # a half always fits
                r = b.make('ConvertFToS' if signed else 'ConvertFToU', self.type(t), x if signed else b.math('NMax', self.type(s), x, self.number(s, 0)))
            else:
                limit = (most + exponent) << mantissa
                low = self.number(s, limit | 1 << bits(self.element(s)) - 1 if signed else 0)
                r = b.make('ConvertFToS' if signed else 'ConvertFToU', self.type(t), b.math('NMax', self.type(s), x, low))
                over = b.make('FOrdGreaterThanEqual', truth, x, self.number(s, limit))
                r = b.make('Select', self.type(t), over, self.number(t, (1 << most) - 1), r)
            if signed:
                r = b.make('Select', self.type(t), b.make('IsNan', truth, x), self.number(t, 0), r)
            return self.trim(t, r)
        return self.each2(c, one)

    llvm_fptosi = llvm_fptoui

    def llvm_ldexp(self, c):
        return self.each(c.type, lambda t, x, n: self.b.math('Ldexp', self.type(t), x, n), self.get(c.args[0]), self.get(c.args[1]))

    def llvm_memset(self, c):
        p, byte, n = self.get(c.args[0]), self.known(c.args[1]), self.known(c.args[2])
        align = c.aligns[0]
        if n is None or byte is None or n > 1 << 14:
            raise Unsupported('memory filled whose size is not constant')
        t = I32 if n % 4 == 0 and align >= 4 else I8
        v = self.scalar(t, byte * (0x01010101 if t == I32 else 1))
        for i in range(0, n, size(t)):
            self.store(t, v, Pointer(p.memory, p.base, p.at + i), size(t))

    def llvm_memcpy(self, c):
        to, source, n = self.get(c.args[0]), self.get(c.args[1]), self.known(c.args[2])
        align = min(c.aligns[:2])
        if n is None or n > 1 << 14:
            raise Unsupported('memory copied whose size is not constant')
        t = I32 if n % 4 == 0 and align >= 4 else I8
        v = [self.load(t, Pointer(source.memory, source.base, source.at + i), size(t)) for i in range(0, n, size(t))]
        for i, x in enumerate(v):
            self.store(t, x, Pointer(to.memory, to.base, to.at + i * size(t)), size(t))

    llvm_memmove = llvm_memcpy

    # the C library's

    # ---- the functions of shader_abi.h ----

    def pushed_word(self, i):
        b = self.b
        if self.pushed is None:
            block = b.id()
            words = b.array_of(b.int(), b.uint(PUSHED['WORDS']), 4)
            b.write(b.types, 'TypeStruct', block, words)
            b.decorate(block, 2)
            b.write(b.decorations, 'MemberDecorate', block, 0, 35, 0)
            self.pushed = b.variable(PUSH, block)
        return b.make('Load', b.int(), b.make('AccessChain', b.pointer(PUSH, b.int()), self.pushed, b.uint(0), b.uint(i)))

    def call_args(self, c):
        at = PUSHED['FRAGMENT' if self.stage == FRAGMENT else 'ARGS']
        return Pointer(None, self.joined([self.pushed_word(at), self.pushed_word(at + 1)], 32, 64))

    def call_threadgroup(self, c):
        if self.stage != KERNEL:
            raise Unsupported('tile memory')
        i = self.known(c.args[0])
        key = ('threadgroup', i)
        if key not in self.constants:
            self.constants[key] = FIRST_CONSTANT + len(self.constants) + len(self.samplers)
            self.lines.append('threadgroup_at %d %d' % (self.constants[key], i))
        return Pointer(self.pointers.workgroup, self.b.specialized(self.constants[key]))

    def call_early_tests(self, c):
        return None

    def port(self, what, index, storage, kind):
        """The variable of a stage input or output: (id, its element's type, how many)."""
        b, key, name = self.b, (what, index, storage), IO_NAME[what]
        if key in self.io:
            return self.io[key]
        n, marks = self.parts.get(key, 1), []
        if name in BUILTIN:
            number, n = BUILTIN[name]
            if name == 'POSITION' and storage == INPUT:
                number = 15
            marks.append((11, number))
            kind = F32 if name in ('POSITION', 'POINT_SIZE', 'POINT_COORD', 'BARYCENTRIC', 'DEPTH') else I1 if name == 'FRONT_FACING' else I32
            if storage == INPUT and self.stage == FRAGMENT and kind == I32:
                marks.append((14,))
            for test, capability in (('LAYER', 'ShaderLayer'), ('VIEWPORT', 'ShaderViewportIndex'), ('PRIMITIVE_ID', 'Geometry'),
                                     ('SAMPLE_ID', 'SampleRateShading'), ('BASE_VERTEX', 'DrawParameters'), ('BASE_INSTANCE', 'DrawParameters'),
                                     ('BARYCENTRIC', 'FragmentBarycentricKHR'), ('STENCIL', 'StencilExportEXT')):
                if test == name:
                    b.need(capability)
            if name == 'LAYER' and self.stage == FRAGMENT:
                b.need('Geometry')
            if name == 'VIEWPORT' and self.stage == FRAGMENT:
                b.need('Geometry')
            if name == 'BARYCENTRIC':
                b.extensions.add('SPV_KHR_fragment_shader_barycentric')
            if name == 'STENCIL':
                b.extensions.add('SPV_EXT_shader_stencil_export')
        elif name == 'CLIP':
            b.need('ClipDistance')
            marks.append((11, 3))
        elif name == 'SAMPLE_MASK':
            marks.append((11, 20))
            if storage == INPUT:
                marks.append((14,))
            n, kind = 1, I32
        elif name in INTERPOLATED:
            marks.append((30, index))
            if self.stage == FRAGMENT:
                marks.extend((d,) for d in INTERPOLATED[name])
            if 'SAMPLE' in name:
                b.need('SampleRateShading')
        elif name == 'ATTRIBUTE':
            marks.append((30, index))
            for e in (b.float(), b.int(), b.int(32, 1)):           # vk_pipelines.c may give it another type, as its buffer has
                b.pointer(INPUT, e)
                b.pointer(INPUT, b.vector(e, n))
        elif name in ('COLOR', 'SECOND'):
            marks.append((30, index))
            if name == 'SECOND':
                marks.append((32, 1))
            n = 4
        else:
            raise Unsupported('the stage input %s' % name)
        signed = kind == 'i'
        element = b.int(32, 1) if signed else self.type(kind)
        t = b.array_of(element, b.uint(n)) if name in ('CLIP', 'SAMPLE_MASK') else b.vector(element, n)
        i = b.variable(storage, t)
        for m in marks:
            b.decorate(i, *m)
        if name in ('ATTRIBUTE', 'COLOR', 'SECOND') or name in INTERPOLATED:
            self.lines.append('%s %d %d %s' % (name.lower(), index, n, 'f' if kind == F32 else 'i' if signed else 'u'))
        self.io[key] = (i, element, n if t != element else 1, kind)
        return self.io[key]

    def take(self, what, index, part, kind):
        """A component of a stage input, of the type I32 or F32."""
        i, element, n, have = self.port(what, index, INPUT, kind)
        p = i if n == 1 and IO_NAME[what] not in ('CLIP', 'SAMPLE_MASK') else self.b.make(
            'AccessChain', self.b.pointer(INPUT, element), i, self.b.uint(part))
        v = self.b.make('Load', element, p)
        if have == I1:
            return self.b.make('Select', self.type(I32), v, self.b.uint(1), self.b.uint(0))
        return self.cast(kind, v) if have != kind else v

    def put(self, what, index, part, kind, v):
        i, element, n, have = self.port(what, index, OUTPUT, kind)
        p = i if n == 1 and IO_NAME[what] not in ('CLIP', 'SAMPLE_MASK') else self.b.make(
            'AccessChain', self.b.pointer(OUTPUT, element), i, self.b.uint(part))
        self.b.do('Store', p, self.b.make('Bitcast', element, v) if kind == 'i' else v)

    def call_in_f(self, c, kind=F32):
        what, index, part = [self.known(a) for a in c.args]
        if IO_NAME[what] == 'TARGET':
            return self.target(index, part, kind)
        if IO_NAME[what] in KERNEL_INPUTS:
            return self.position(IO_NAME[what], part)
        return self.take(what, index, part, kind)

    def target(self, index, part, kind):
        """What a colour target held before the draw: the renderer passes a copy."""
        b, four = self.b, ('vec', 4, kind)
        key = ('target', index, kind)
        if key not in self.loaded:
            im = Image(2 | (0 if kind == F32 else 2) << 5)
            at = [b.make('ConvertFToU', b.int(), self.take(IO['POSITION'], 0, i, F32)) for i in range(2)]
            image = self.entry(0, self.image_type(im), self.pushed_word(PUSHED['TARGETS'] + index), True)
            self.loaded[key] = b.make('ImageFetch', self.type(four), image, self.gather(('vec', 2, I32), at), 2, b.uint(0))
        return self.extract(four, self.loaded[key], part)

    def call_in_u(self, c):
        return self.call_in_f(c, I32)

    def call_out_f(self, c, kind=F32):
        what, index, part = [self.known(a) for a in c.args[:3]]
        self.put(what, index, part, kind, self.get(c.args[3]))

    def call_out_u(self, c):
        self.call_out_f(c, I32)

    def call_out_i(self, c):
        self.call_out_f(c, 'i')

    def builtin(self, number, n):
        """A component of one of a compute shader's inputs."""
        key = ('builtin', number)
        if key not in self.io:
            i = self.b.variable(INPUT, self.b.vector(self.b.int(), 3 if number in (24, 26, 27) else 1))
            self.b.decorate(i, 11, number)
            self.io[key] = i
        p = self.io[key]
        if number in (24, 26, 27):
            p = self.b.make('AccessChain', self.b.pointer(INPUT, self.b.int()), p, self.b.uint(n))
        return self.b.make('Load', self.b.int(), p)

    def position(self, name, part):
        if name == 'INDEX_IN_GROUP':
            return self.builtin(29, 0)
        if name == 'IN_GROUP':
            return self.builtin(27, part)
        if name in ('GROUP', 'IN_GRID'):
            group = self.add(I32, self.builtin(26, part), self.pushed_word(PUSHED['BASE'] + part))
            if name == 'GROUP':
                return group
            nominal = self.b.make('IMul', self.type(I32), group, self.pushed_word(PUSHED['GROUP_SIZE'] + part))
            return self.b.make('IAdd', self.type(I32), nominal, self.builtin(27, part))
        pushed = self.pushed_word(PUSHED[name] + part)
        if name == 'GROUP_SIZE':
            return pushed
        count = self.builtin(24, part)                   # of a dispatch whose size only the card knows, which pushes 0
        if name == 'GRID_SIZE':
            count = self.b.make('IMul', self.type(I32), count, self.pushed_word(PUSHED['GROUP_SIZE'] + part))
        known = self.b.make('INotEqual', self.b.bool(), pushed, self.b.uint(0))
        return self.b.make('Select', self.type(I32), known, pushed, count)

    def call_ddx(self, c, op='DPdx'):
        if self.stage != FRAGMENT:
            return self.number(c.type, 0)
        return self.b.make(op, self.type(c.type), self.get(c.args[0]))

    def call_ddy(self, c):
        return self.call_ddx(c, 'DPdy')

    def call_discard(self, c):
        self.b.need('DemoteToHelperInvocation')
        self.b.do('DemoteToHelperInvocation')

    def call_helper(self, c):
        if self.stage != FRAGMENT:
            return self.b.uint(0)
        self.b.need('DemoteToHelperInvocation')
        return self.b.make('Select', self.type(I32), self.b.make('IsHelperInvocationEXT', self.b.bool()), self.b.uint(1), self.b.uint(0))

    def call_group_barrier(self, c):
        if self.stage == KERNEL:
            two = self.b.uint(2)
            self.b.do('ControlBarrier', two, two, self.b.uint(0x8 | 0x40 | 0x100 | 0x800))

    # textures

    def uniform(self, a, depth=0):
        """Whether an operand is the same in every invocation of a draw or dispatch, as far as is easy to see."""
        if not isinstance(a, Ref):
            return True
        if a.name not in self.uniforms:
            self.uniforms[a.name] = False                # round a loop: no
            c = self.made.get(a.name)
            if c is None or depth > 200:
                return False
            if c.op == 'call':
                r = c.info == 'bn_args'
            elif c.op == 'load':
                r = self.pointers.of(c.args[0]) in (None, SPECIALIZED) and self.uniform(c.args[0], depth + 1)
            else:
                r = c.op not in ('phi', 'alloca', 'atomicrmw', 'cmpxchg') and all(self.uniform(x, depth + 1) for x in c.args)
            self.uniforms[a.name] = r
        return self.uniforms[a.name]

    def image_type(self, im, image_format=0, sampled=None):
        b = self.b
        flat = self.flat(im)
        element = [b.float(), b.int(32, 1), b.int()][im.kind]
        dim = {1: 0, 2: 1, 3: 2}[im.axes]
        if im.cube and not flat:
            dim = 3
        if im.buffer:
            dim = 5
        array = 1 if im.array or flat else 0
        kept = im.stored if sampled is None else not sampled
        if dim == 0:
            b.need('Image1D' if kept else 'Sampled1D')
        if dim == 3 and array:
            b.need('ImageCubeArray' if kept else 'SampledCubeArray')
        if dim == 5:
            b.need('ImageBuffer' if kept else 'SampledBuffer')
        if im.many and im.array and kept:
            b.need('ImageMSArray')
        return b.once('TypeImage', element, dim, 1 if im.depth and not kept else 0, array, int(im.many), 2 if kept else 1, image_format)

    def flat(self, im):
        """A cube is read and written by face, as an array of six."""
        return im.cube and getattr(im, 'by_face', False)

    def table(self, binding, type):
        key = (binding, type)
        if key not in self.images:
            b = self.b
            b.need('RuntimeDescriptorArray')
            i = b.variable(CONSTANT if binding != 1 and binding != 4 else CONSTANT, b.once('TypeRuntimeArray', type))
            b.decorate(i, 34, 0)
            b.decorate(i, 33, binding)
            self.images[key] = i
        return self.images[key]

    def slot_of(self, a, more=None):
        """The place in the tables a texture or sampler argument stands for, and whether all invocations have the same."""
        v = self.get(a)
        v = self.place(v) if isinstance(v, Pointer) else v
        i = self.b.make('UConvert', self.type(I32), v)
        if more is not None:
            i = self.add(I32, i, more)
        same = self.uniform(a)
        if not same:
            self.b.need('ShaderNonUniform')
            self.b.decorate(i, 5300)
        return i, same

    def entry(self, binding, type, index, same):
        """What a table holds at an index."""
        b = self.b
        dynamic = {0: 'SampledImageArray', 1: 'StorageImageArray', 3: 'UniformTexelBufferArray', 4: 'StorageTexelBufferArray'}.get(binding)
        if dynamic:
            b.need(dynamic + ('DynamicIndexing' if same else 'NonUniformIndexing'))
        p = b.make('AccessChain', b.pointer(CONSTANT, type), self.table(binding, type), index)
        i = b.make('Load', type, p)
        if not same:
            b.decorate(p, 5300)
            b.decorate(i, 5300)
        return i

    def image(self, c, im, level=None):
        """The texture of a call, whose first two arguments say which."""
        more = self.b.uint(1) if self.flat(im) and not im.stored else level
        index, same = self.slot_of(c.args[1], more)
        t = self.image_type(im)
        return self.entry((4 if im.stored else 3) if im.buffer else 1 if im.stored else 0, t, index, same), t, same

    def sampled(self, c, im, compared):
        """The texture and sampler of a call."""
        b = self.b
        i, t, same = self.image(c, im)
        s = c.args[2]
        k = self.known(s)
        if k is not None:
            if k & PIXEL:                   # the coordinates have been scaled
                k = k & ~PIXEL | (1 << SAMP_MIP_SHIFT if not k >> SAMP_MIP_SHIFT & 3 and c.info.endswith('_level') else 0)
            if k not in self.samplers:
                self.samplers[k] = FIRST_CONSTANT + len(self.constants) + len(self.samplers)
                self.lines.append('sampler %d %x' % (self.samplers[k], k))
            index, alike = b.specialized(self.samplers[k]), True
        else:
            index, alike = self.slot_of(s)
        if compared:                        # each sampler comes twice: for sampling, and for comparing
            index = self.add(I32, index, b.uint(1))
            if not alike:
                b.decorate(index, 5300)
        r = b.make('SampledImage', b.once('TypeSampledImage', t), i, self.entry(2, b.once('TypeSampler'), index, alike))
        if not (same and alike):
            b.decorate(r, 5300)
        return r

    def shape_of(self, c):
        k = self.known(c.args[0])
        if k is None:
            raise Unsupported('a texture whose shape is not constant')
        return Image(k)

    def at(self, im, a, t=F32):
        """The coordinates an image instruction takes, from x, y, z and the layer."""
        v = self.get(a)
        four = ('vec', 4, t)
        parts = [self.extract(four, v, i) for i in range(im.axes)]
        if im.array:
            parts.append(self.extract(four, v, 3))
        return self.gather(('vec', len(parts), t) if len(parts) > 1 else t, parts)

    def moved_by(self, im, a, operands, gathers=False):
        """The offset in texels, as an operand; None when there is none."""
        if isinstance(a, Const):
            if not isinstance(a.value, list) or not any(e.value for e in a.value):
                return
            axes = 2 if im.cube else im.axes
            it = self.b.int(32, 1)
            parts = [self.b.constant(it, e.value or 0) for e in a.value[:axes]]
            operands.append((8, self.b.composite(self.b.vector(it, axes), *parts) if axes > 1 else parts[0]))
            return
        v = self.get(a)
        t = ('vec', im.axes, I32) if im.axes > 1 else I32
        parts = [self.extract(a.type, v, i) for i in range(im.axes)]
        self.b.need('ImageGatherExtended')
        operands.append((16, self.gather(t, parts)))

    def by_texel(self, c):
        """The sampler of a call, when the shader itself has it and it takes texels for coordinates. Vulkan has such
        samplers for textures of one level and no layers alone."""
        k = self.known(c.args[2])
        return k if k is not None and k & PIXEL else None

    def extent(self, c, im, level):
        """A texture's size at a level, as whole numbers: its axes, and its layers."""
        if im.cube:
            raise Unsupported('a cube sampled by its texels')
        n = im.axes + im.array
        t = ('vec', n, I32) if n > 1 else I32
        self.b.need('ImageQuery')
        r = self.b.make('ImageQuerySizeLod', self.type(t), self.image(c, im)[0], level)
        return [self.extract(t, r, i) for i in range(n)]

    def whole_level(self, c, im, operands):
        """The level a sampler of texels takes from: the nearest to the one asked for, or the first."""
        b, u = self.b, self.type(I32)
        found = [o for o in operands if o[0] == 2]
        if not found or found[0][1] == self.scalar(F32, 0):
            return b.uint(0)
        b.need('ImageQuery')
        x = b.math('NMax', self.type(F32), self.add_f(found[0][1], 0x3f000000), self.scalar(F32, 0))
        return b.math('UMin', u, b.make('ConvertFToU', u, x), b.make('ISub', u, b.make('ImageQueryLevels', u, self.image(c, im)[0]), b.uint(1)))

    def add_f(self, x, constant):
        return self.b.make('FAdd', self.type(F32), x, self.scalar(F32, constant))

    def scaled(self, c, im, at, operands):
        """Coordinates in texels as others are."""
        whole = ('vec', im.axes + im.array, F32) if im.axes + im.array > 1 else F32
        size = self.extent(c, im, self.whole_level(c, im, operands))
        f = self.type(F32)
        parts = [self.b.make('FDiv', f, self.extract(whole, at, i), self.b.make('ConvertUToF', f, size[i])) for i in range(im.axes)]
        return self.gather(whole, parts + ([self.extract(whole, at, im.axes)] if im.array else []))

    def nearest(self, c, im, at, operands, k):
        """The one texel that such a sampler takes: exactly, where scaled coordinates could round to the one beside it."""
        b, u, f = self.b, self.type(I32), self.type(F32)
        n = im.axes + im.array
        whole = ('vec', n, F32) if n > 1 else F32
        level = self.whole_level(c, im, operands)
        size = self.extent(c, im, level)
        texel, outside, border = [], None, None
        by = self.get(c.args[4]) if any(o[0] in (8, 16) for o in operands) else None
        for i in range(n):
            x = self.extract(whole, at, i)
            x = b.make('ConvertFToS', u, b.math('Floor', f, x if i < im.axes else self.add_f(x, 0x3f000000)))
            if by is not None and i < im.axes:
                x = self.add(I32, x, self.extract(c.args[4].type, by, i))
            last = b.make('ISub', u, size[i], b.uint(1))
            if i < im.axes and k >> SAMP_S_SHIFT + 3 * i & 7 in (4, 5):
                over = b.make('UGreaterThanEqual', self.type(I1), x, size[i])
                outside = over if outside is None else b.make('LogicalOr', self.type(I1), outside, over)
                border = max(border or 0, (k >> SAMP_BORDER_SHIFT & 3) if k >> SAMP_S_SHIFT + 3 * i & 7 == 5 else 0)
            texel.append(b.math('SClamp', u, x, b.uint(0), last))
        kind = ('vec', 4, F32)
        v = self.result(im, b.make('ImageFetch', self.four(im), self.image(c, im)[0], self.gather(('vec', n, I32) if n > 1 else I32, texel), 2, level))
        if outside is None:
            return v
        one = self.scalar(F32, 0x3f800000 if not im.kind else 1)
        zero = self.scalar(F32, 0)
        value = b.composite(self.type(kind), *[one if border == 2 or border == 1 and i == 3 else zero for i in range(4)])
        return b.make('Select', self.type(kind), self.splat(self.like(kind, I1), outside), value, v)

    def shifted(self, c, im, at, operands):
        """Sampling takes only constant offsets: another moves the coordinates."""
        found = [o for o in operands if o[0] == 16]
        if not found:
            return at
        operands.remove(found[0])
        b = self.b
        t = ('vec', im.axes, F32) if im.axes > 1 else F32
        whole = ('vec', im.axes + im.array, F32) if im.axes + im.array > 1 else F32
        i, it, _ = self.image(c, im)
        b.need('ImageQuery')
        si = ('vec', im.axes + im.array, I32) if im.axes + im.array > 1 else I32
        extent = b.make('ConvertUToF', self.type(whole), b.make('ImageQuerySizeLod', self.type(si), i, b.uint(0)))
        by = b.make('ConvertSToF', self.type(t), found[0][1])
        parts = [b.make('FAdd', self.type(F32), self.extract(whole, at, k),
                        b.make('FDiv', self.type(F32), self.extract(t, by, k), self.extract(whole, extent, k))) for k in range(im.axes)]
        return self.gather(whole, parts + ([self.extract(whole, at, im.axes)] if im.array else []))

    @staticmethod
    def operands(them):
        them.sort(key=lambda o: o[0])
        if not them:
            return []
        mask = 0
        for o in them:
            mask |= o[0]
        return [mask] + [x for o in them for x in o[1:]]

    def zero(self, a):
        return isinstance(a, Const) and not isinstance(a.value, list) and (a.value or 0) in (0, 0x80000000)

    def result(self, im, v, n=4):
        """What an image instruction gives, as four floats' bits."""
        return v if not im.kind else self.b.make('Bitcast', self.type(('vec', 4, F32)), v)

    def four(self, im):
        return self.b.vector([self.b.float(), self.b.int(32, 1), self.b.int()][im.kind], 4)

    def least(self, a, operands):
        if not self.zero(a):
            self.b.need('MinLod')
            operands.append((128, self.get(a)))

    def sample(self, c, im, at, operands, compared=None):
        explicit = any(o[0] in (2, 4) for o in operands)
        if not explicit and self.stage != FRAGMENT:
            bias = [o for o in operands if o[0] == 1]
            operands[:] = [o for o in operands if o[0] not in (1, 128)] + [(2, bias[0][1] if bias else self.scalar(F32, 0))]
            explicit = True
        k = self.by_texel(c)
        if k is not None:
            if compared is None and not k & 3:
                return self.nearest(c, im, at, operands, k)
            at = self.scaled(c, im, at, operands)
        at = self.shifted(c, im, at, operands)
        s = self.sampled(c, im, compared is not None)
        how = 'ExplicitLod' if explicit else 'ImplicitLod'
        if compared is not None:
            return self.b.make('ImageSampleDref' + how, self.b.float(), s, at, compared, *self.operands(operands))
        return self.result(im, self.b.make('ImageSample' + how, self.four(im), s, at, *self.operands(operands)))

    def call_image_sample(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands)
        if not self.zero(c.args[5]):
            operands.append((1, self.get(c.args[5])))
        self.least(c.args[6], operands)
        return self.sample(c, im, self.at(im, c.args[3]), operands)

    def call_image_sample_level(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands)
        operands.append((2, self.get(c.args[5])))
        return self.sample(c, im, self.at(im, c.args[3]), operands)

    def call_image_sample_grad(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands)
        plain = Image(im.type)
        plain.array = False
        operands.append((4, self.at(plain, c.args[5]), self.at(plain, c.args[6])))
        self.least(c.args[7], operands)
        return self.sample(c, im, self.at(im, c.args[3]), operands)

    def call_image_compare(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands)
        if not self.zero(c.args[6]):
            operands.append((1, self.get(c.args[6])))
        self.least(c.args[7], operands)
        return self.sample(c, im, self.at(im, c.args[3]), operands, self.get(c.args[5]))

    def call_image_compare_level(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands)
        operands.append((2, self.get(c.args[6])))
        return self.sample(c, im, self.at(im, c.args[3]), operands, self.get(c.args[5]))

    def call_image_gather(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands, True)
        at = self.at(im, c.args[3])
        at = self.scaled(c, im, at, []) if self.by_texel(c) is not None else at
        return self.result(im, self.b.make('ImageGather', self.four(im), self.sampled(c, im, False), at, self.get(c.args[5]), *self.operands(operands)))

    def call_image_gather_compare(self, c):
        im, operands = self.shape_of(c), []
        self.moved_by(im, c.args[4], operands, True)
        at = self.at(im, c.args[3])
        at = self.scaled(c, im, at, []) if self.by_texel(c) is not None else at
        return self.b.make('ImageDrefGather', self.four(im), self.sampled(c, im, True), at, self.get(c.args[5]), *self.operands(operands))

    def call_image_lod(self, c):
        im = self.shape_of(c)
        if self.stage != FRAGMENT:
            return self.scalar(F32, 0)
        self.b.need('ImageQuery')
        im.array, array = False, im.array
        at = self.at(im, c.args[3])
        im.array = array
        two = ('vec', 2, F32)
        r = self.b.make('ImageQueryLod', self.type(two), self.sampled(c, im, False), at)
        return self.extract(two, r, 0 if self.known(c.args[4]) else 1)

    def texel(self, im, a):
        """The whole coordinates of a texel: a cube's faces are layers."""
        if im.cube:
            im.by_face, im.axes, im.array = True, 2, True
        return self.at(im, a, I32)

    def call_image_read(self, c):
        im = self.shape_of(c)
        at = self.texel(im, c.args[2])
        if im.stored:
            self.b.need('StorageImageReadWithoutFormat')
            i, _, _ = self.image(c, im, None if self.zero(c.args[3]) else self.get(c.args[3]))
            return self.result(im, self.b.make('ImageRead', self.four(im), i, at))
        i, _, _ = self.image(c, im)
        operands = [] if im.buffer else [(64 if im.many else 2, self.get(c.args[3]))]
        return self.result(im, self.b.make('ImageFetch', self.four(im), i, at, *self.operands(operands)))

    def call_image_write(self, c):
        im = self.shape_of(c)
        im.access = im.access if im.stored else 2
        im.stored = True
        at = self.texel(im, c.args[2])
        self.b.need('StorageImageWriteWithoutFormat')
        i, _, _ = self.image(c, im, None if self.zero(c.args[3]) else self.get(c.args[3]))
        v = self.get(c.args[4])
        self.b.do('ImageWrite', i, at, v if not im.kind else self.b.make('Bitcast', self.four(im), v))

    def call_image_atomic(self, c):
        """(shape, texture, at, operation, value)"""
        im, b = self.shape_of(c), self.b
        im.stored = True
        at = self.texel(im, c.args[2])
        op = ['Exchange', 'IAdd', 'ISub', 'And', 'Or', 'Xor', 'min', 'max'][self.known(c.args[3])]
        if op in ('min', 'max'):
            op = ('S' if im.kind == 1 else 'U') + op.capitalize()
        t = self.image_type(im, {1: 24, 2: 33}[im.kind])                     # R32i, R32ui
        element = b.int(32, 1) if im.kind == 1 else b.int()
        index, same = self.slot_of(c.args[1])
        p = b.make('AccessChain', b.pointer(CONSTANT, t), self.table(4 if im.buffer else 1, t), index)
        b.need(('StorageTexelBufferArray' if im.buffer else 'StorageImageArray') + ('DynamicIndexing' if same else 'NonUniformIndexing'))
        place = b.make('ImageTexelPointer', b.pointer(IMAGE, element), p, at, b.uint(0))
        if not same:
            b.decorate(p, 5300)
            b.decorate(place, 5300)
        v = self.get(c.args[4])
        r = b.make('Atomic' + op, element, place, b.uint(1), b.uint(0), v if im.kind == 2 else b.make('Bitcast', element, v))
        return r if im.kind == 2 else b.make('Bitcast', b.int(), r)

    def call_image_size(self, c):
        im, what, b = self.shape_of(c), self.known(c.args[2]), self.b
        b.need('ImageQuery')
        u = self.type(I32)
        if what == 4:                       # levels: a texture that is written shows one
            return b.uint(1) if im.stored or im.many or im.buffer else b.make('ImageQueryLevels', u, self.image(c, im)[0])
        if what == 5:
            return b.make('ImageQuerySamples', u, self.image(c, im)[0]) if im.many else b.uint(1)
        if im.stored and im.cube:
            self.texel(im, Const(('vec', 4, I32), 0))
        axes = 2 if im.cube else im.axes
        n = axes + im.array
        t = ('vec', n, I32) if n > 1 else I32
        if what == 3 and not im.array or what < 3 and what >= axes:
            return b.uint(1)
        i, _, _ = self.image(c, im, None if self.zero(c.args[3]) or not im.stored else self.get(c.args[3]))
        if im.stored or im.many or im.buffer:
            r = b.make('ImageQuerySize', self.type(t), i)
        else:
            r = b.make('ImageQuerySizeLod', self.type(t), i, self.get(c.args[3]))
        r = self.extract(t, r, axes if what == 3 else what)
        if what == 3 and im.type == 6 and not self.flat(im):
            r = b.make('IMul', u, r, b.uint(6))            # shaders count a cube array's faces
        return r


BINARY = {'add': 'IAdd', 'sub': 'ISub', 'mul': 'IMul', 'udiv': 'UDiv', 'sdiv': 'SDiv', 'urem': 'UMod', 'srem': 'SRem', 'shl': 'ShiftLeftLogical',
          'lshr': 'ShiftRightLogical', 'ashr': 'ShiftRightArithmetic', 'and': 'BitwiseAnd', 'or': 'BitwiseOr', 'xor': 'BitwiseXor',
          'fadd': 'FAdd', 'fsub': 'FSub', 'fmul': 'FMul', 'fdiv': 'FDiv', 'frem': 'FRem'}
INTEGERS = {'eq': 'IEqual', 'ne': 'INotEqual', 'ugt': 'UGreaterThan', 'uge': 'UGreaterThanEqual', 'ult': 'ULessThan', 'ule': 'ULessThanEqual',
            'sgt': 'SGreaterThan', 'sge': 'SGreaterThanEqual', 'slt': 'SLessThan', 'sle': 'SLessThanEqual'}
REALS = {a + b: ('FOrd' if a == 'o' else 'FUnord') + name for a in 'ou' for b, name in (
    ('eq', 'Equal'), ('ne', 'NotEqual'), ('lt', 'LessThan'), ('gt', 'GreaterThan'), ('le', 'LessThanEqual'), ('ge', 'GreaterThanEqual'))}
REAL_ONE = {16: 0x3c00, 32: 0x3f800000}
SAME = {'fabs': 'FAbs', 'floor': 'Floor', 'ceil': 'Ceil', 'trunc': 'Trunc', 'sqrt': 'Sqrt', 'round': 'Round', 'roundeven': 'RoundEven',
        'rint': 'RoundEven', 'nearbyint': 'RoundEven', 'sin': 'Sin', 'cos': 'Cos', 'tan': 'Tan', 'asin': 'Asin', 'acos': 'Acos', 'atan': 'Atan',
        'atan2': 'Atan2', 'sinh': 'Sinh', 'cosh': 'Cosh', 'tanh': 'Tanh', 'asinh': 'Asinh', 'acosh': 'Acosh', 'atanh': 'Atanh', 'pow': 'Pow',
        'exp': 'Exp', 'exp2': 'Exp2', 'log': 'Log', 'log2': 'Log2', 'fma': 'Fma', 'minnum': 'NMin', 'maxnum': 'NMax', 'minimum': 'NMin',
        'maximum': 'NMax', 'minimumnum': 'NMin', 'maximumnum': 'NMax', 'fmin': 'NMin', 'fmax': 'NMax'}
KERNEL_INPUTS = ('IN_GRID', 'IN_GROUP', 'GROUP', 'GROUPS', 'GROUP_SIZE', 'GRID_SIZE', 'INDEX_IN_GROUP')


def translate(module, name, stage):
    """(the SPIR-V, the lines that describe it)"""
    s = Shader(module, name, stage)
    s.uniforms = {}
    s.made = {c.name: c for b in s.f.blocks for c in b.phis + b.code if c.name}
    return s.translate(), s.lines


def with_room(f):
    """Run f where recursion can go as deep as a shader's nesting."""
    out = []

    def run():
        try:
            out.append(f())
        except BaseException as e:
            out.append(e)
    sys.setrecursionlimit(100000)
    threading.stack_size(512 << 20)
    t = threading.Thread(target=run)
    t.start()
    t.join()
    if isinstance(out[0], BaseException):
        raise out[0]
    return out[0]
