#!/usr/bin/env python3
"""Compile a Metal library (.metallib) for bitten's software Metal device.

    metal-compile.py LIBRARY OUTDIR [CLANG] [--gpu]

A metallib holds one AIR module per function; AIR is LLVM bitcode, which
clang compiles for x86-64 as it is. For each function this writes, in
OUTDIR:
  shaders.so     every function, plus:
                   - the air.* intrinsics it calls, defined in LLVM IR
                     (math, conversions) or in metal-runtime.c (textures);
                   - bn_call_<name>(const void *args, void *out): the
                     function called with its arguments read from 16-byte
                     slots in args and its results stored to 16-byte
                     slots in out;
  manifest.txt   per function: its kind, arguments and outputs, e.g.
                   function text_vertex vertex
                   arg 0 vertex_id
                   arg 1 attribute 3 ushort2
                   arg 2 buffer 0
                   out 0 position
                   out 1 user color float4
With --gpu the functions are for Vulkan instead, as metal/source.py leaves
them (metal/air.py).
Exit status 0 on success; diagnostics on stderr."""
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def functions(path):
    """(name, bitcode) for each module in the library."""
    b = open(path, 'rb').read()
    if b[:4] != b'MTLB':
        raise SystemExit('not a metallib')
    out = []
    pos = 0
    while True:
        o = b.find(b'\xde\xc0\x17\x0b', pos)
        if o < 0 or o + 20 > len(b):
            break
        _, _, off, size, _ = struct.unpack('<IIIII', b[o:o + 20])
        if off >= 20 and size > 0 and o + off + size <= len(b):
            out.append(b[o:o + off + size])
            pos = o + off + size
        else:
            pos = o + 4
    return out


def split_args(s):
    """Top-level comma-separated parts of an argument list."""
    parts, depth, cur = [], 0, ''
    for ch in s:
        if ch in '<{([':
            depth += 1
        elif ch in '>})]':
            depth -= 1
        if ch == ',' and depth == 0:
            parts.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        parts.append(cur.strip())
    return parts


def arg_type(a):
    """The IR type of a parameter declaration, without attributes."""
    m = re.match(r'(<\d+ x \w+>|\{[^}]*\}|<\{[^}]*\}>|ptr addrspace\(\d+\)|ptr|i\d+|float|half|double)', a)
    return m.group(1)


def ret_types(t):
    t = t.strip()
    if t.startswith('<{') and t.endswith('}>'):
        return split_args(t[2:-2])
    if t.startswith('{') and t.endswith('}'):
        return split_args(t[1:-1])
    return [t]


# ---- the intrinsics ----

def vec(t):
    m = re.match(r'<(\d+) x (\w+)>', t)
    return (int(m.group(1)), m.group(2)) if m else (1, t)


def llvm_suffix(t):
    n, e = vec(t)
    base = {'float': 'f32', 'half': 'f16', 'double': 'f64'}.get(e, e)
    return 'v%d%s' % (n, base) if n > 1 else base


def splat(t, scalar_value):
    """The value in each lane, as an operand without its type."""
    n, e = vec(t)
    if n == 1:
        return scalar_value
    return '<' + ', '.join('%s %s' % (e, scalar_value) for _ in range(n)) + '>'


# The C library's functions, for one float at a time.
LIBM = {f: f + 'f' for f in ('tan', 'asin', 'acos', 'atan', 'atan2', 'sinh', 'cosh', 'tanh', 'asinh', 'acosh', 'atanh', 'nextafter')}


def by_lane(t, function, count):
    """A body that gives each lane of count arguments to a C function of floats."""
    n, e = vec(t)
    lines, whole = [], 'poison'
    for i in range(n):
        given = []
        for a in range(count):
            x = '%%a%d' % a
            if n > 1:
                lines.append('%%x%d_%d = extractelement %s %s, i32 %d' % (a, i, t, x, i))
                x = '%%x%d_%d' % (a, i)
            if e == 'half':
                lines.append('%%w%d_%d = fpext half %s to float' % (a, i, x))
                x = '%%w%d_%d' % (a, i)
            given.append('float ' + x)
        lines.append('%%r%d = call float @%s(%s)' % (i, function, ', '.join(given)))
        r = '%%r%d' % i
        if e == 'half':
            lines.append('%%h%d = fptrunc float %s to half' % (i, r))
            r = '%%h%d' % i
        if n == 1:
            whole = r
        else:
            lines.append('%%v%d = insertelement %s %s, %s %s, i32 %d' % (i, t, whole, e, r, i))
            whole = '%%v%d' % i
    return ''.join('  %s\n' % x for x in lines + ['ret %s %s' % (t, whole)])


def define_intrinsic(decl):
    """An IR definition for an air.* declaration, or None."""
    m = re.match(r'declare (.+?) @(air\.[\w.]+)\((.*)\)', decl)
    if not m:
        return None
    rt, name, params = m.group(1).strip(), m.group(2), split_args(m.group(3))
    rt = re.sub(r'^(noundef |nonnull |signext |zeroext |noalias )+', '', rt).strip()
    ptypes = [arg_type(p) for p in params]
    args = ', '.join('%s %%a%d' % (t, i) for i, t in enumerate(ptypes))
    head = 'define internal %s @%s(%s) alwaysinline {\n' % (rt, name, args)
    op = name.split('.')[1]
    sfx = llvm_suffix(rt)
    body = None
    if op.startswith('fast_'):
        op = op[5:]
    if op in ('clamp',):
        body = ('  %%m = call %s @llvm.maxnum.%s(%s %%a0, %s %%a1)\n  %%r = call %s @llvm.minnum.%s(%s %%m, %s %%a2)\n  ret %s %%r\n'
                % (rt, sfx, rt, rt, rt, sfx, rt, rt, rt))
    elif op in ('fmax', 'fmin'):
        f = 'maxnum' if op == 'fmax' else 'minnum'
        body = '  %%r = call %s @llvm.%s.%s(%s %%a0, %s %%a1)\n  ret %s %%r\n' % (rt, f, sfx, rt, rt, rt)
    elif op in ('fabs', 'floor', 'sqrt', 'exp', 'sin', 'cos', 'ceil', 'trunc', 'exp2', 'log', 'log2', 'round'):
        f = {'fabs': 'fabs', 'round': 'round'}.get(op, op)
        body = '  %%r = call %s @llvm.%s.%s(%s %%a0)\n  ret %s %%r\n' % (rt, f, sfx, rt, rt)
    elif op == 'rsqrt':
        body = ('  %%s = call %s @llvm.sqrt.%s(%s %%a0)\n  %%r = fdiv %s %s, %%s\n  ret %s %%r\n'
                % (rt, sfx, rt, rt, splat(rt, '1.0'), rt))
    elif op == 'pow':
        body = '  %%r = call %s @llvm.pow.%s(%s %%a0, %s %%a1)\n  ret %s %%r\n' % (rt, sfx, rt, rt, rt)
    elif op == 'mix':
        body = ('  %%d = fsub %s %%a1, %%a0\n  %%p = fmul %s %%d, %%a2\n  %%r = fadd %s %%a0, %%p\n  ret %s %%r\n'
                % (rt, rt, rt, rt))
    elif op == 'saturate':
        body = ('  %%m = call %s @llvm.maxnum.%s(%s %%a0, %s %s)\n  %%r = call %s @llvm.minnum.%s(%s %%m, %s %s)\n  ret %s %%r\n'
                % (rt, sfx, rt, rt, splat(rt, '0.0'), rt, sfx, rt, rt, splat(rt, '1.0'), rt))
    elif op == 'dot':
        t = ptypes[0]
        n, e = vec(t)
        body = '  %%p = fmul %s %%a0, %%a1\n' % t
        acc = None
        for i in range(n):
            body += '  %%e%d = extractelement %s %%p, i32 %d\n' % (i, t, i)
            if acc is None:
                acc = '%%e%d' % i
            else:
                body += '  %%s%d = fadd %s %s, %%e%d\n' % (i, e, acc, i)
                acc = '%%s%d' % i
        body += '  ret %s %s\n' % (e, acc)
    elif op in ('all', 'any'):
        f = 'and' if op == 'all' else 'or'
        body = '  %%r = call i1 @llvm.vector.reduce.%s.%s(%s %%a0)\n  ret i1 %%r\n' % (f, llvm_suffix(ptypes[0]), ptypes[0])
    elif op == 'convert':
        # air.convert.<to kind>.<to type>.<from kind>.<from type>
        parts = name.split('.')
        to_k, from_k = parts[2], parts[4]
        src = ptypes[0]
        _, se = vec(src)
        _, de = vec(rt)
        if to_k == 'f' and from_k in ('u', 's'):
            ins = 'uitofp' if from_k == 'u' else 'sitofp'
        elif to_k in ('u', 's') and from_k == 'f':
            ins = 'fptoui' if to_k == 'u' else 'fptosi'
        elif to_k == 'f' and from_k == 'f':
            fbits = {'half': 16, 'float': 32, 'double': 64}
            sb, db = fbits.get(se, 32), fbits.get(de, 32)
            ins = 'fpext' if db > sb else 'fptrunc' if db < sb else 'bitcast'
        else:
            sb, db = int(se[1:]), int(de[1:])
            ins = 'trunc' if db < sb else ('sext' if from_k == 's' else 'zext') if db > sb else 'bitcast'
        body = '  %%r = %s %s %%a0 to %s\n  ret %s %%r\n' % (ins, src, rt, rt)
    elif op == 'get_height_texture_2d' or op == 'get_width_texture_2d':
        which = 'height' if 'height' in op else 'width'
        body = '  %%r = call i32 @bn_tex_%s(ptr addrspace(1) %%a0)\n  ret i32 %%r\n' % which
    elif op == 'read_texture_2d':
        # (texture, coord <2 x i32>, lod, ...) -> { <4 x T>, i8 }
        vtype = ret_types(rt)[0]
        _, ve = vec(vtype)
        conv = ''
        val = '%v'
        if vtype == '<4 x half>':
            conv = '  %vc = fptrunc <4 x float> %v to <4 x half>\n'
            val = '%vc'
        elif ve.startswith('i'):
            conv = '  %%vc = fptosi <4 x float> %%v to %s\n' % vtype
            val = '%vc'
        body = ('  %%x = extractelement <2 x i32> %%a1, i32 0\n  %%y = extractelement <2 x i32> %%a1, i32 1\n'
                '  %%buf = alloca <4 x float>, align 16\n'
                '  call void @bn_tex_read(ptr addrspace(1) %%a0, i32 %%x, i32 %%y, ptr %%buf)\n'
                '  %%v = load <4 x float>, ptr %%buf, align 16\n%s'
                '  %%r0 = insertvalue %s poison, %s %s, 0\n  %%r = insertvalue %s %%r0, i8 0, 1\n  ret %s %%r\n'
                % (conv, rt, vtype, val, rt, rt))
    elif op == 'sample_texture_2d':
        # (texture, sampler, coord <2 x float>, ...) -> { <4 x T>, i8 }
        vtype = ret_types(rt)[0]
        _, ve = vec(vtype)
        conv = ''
        val = '%v'
        if vtype == '<4 x half>':
            conv = '  %vc = fptrunc <4 x float> %v to <4 x half>\n'
            val = '%vc'
        elif ve.startswith('i'):
            conv = '  %%vc = fptosi <4 x float> %%v to %s\n' % vtype
            val = '%vc'
        body = ('  %%u = extractelement <2 x float> %%a2, i32 0\n  %%v0 = extractelement <2 x float> %%a2, i32 1\n'
                '  %%buf = alloca <4 x float>, align 16\n'
                '  call void @bn_tex_sample(ptr addrspace(1) %%a0, ptr addrspace(2) %%a1, float %%u, float %%v0, ptr %%buf)\n'
                '  %%v = load <4 x float>, ptr %%buf, align 16\n%s'
                '  %%r0 = insertvalue %s poison, %s %s, 0\n  %%r = insertvalue %s %%r0, i8 0, 1\n  ret %s %%r\n'
                % (conv, rt, vtype, val, rt, rt))
    elif op in LIBM and rt == ptypes[0]:
        body = by_lane(rt, LIBM[op], len(ptypes))
    if body is None:
        # The rest of the arithmetic is defined for graphics cards, some of it with functions only they have.
        sys.path.insert(1, os.path.join(HERE, 'metal'))
        import air
        needs = {}
        text = air.definition(decl, needs)
        if text.startswith('define') and '@bn_' not in text and all(n.startswith('@llvm.') for n in needs):
            return text + '\n'
        sys.stderr.write('metal-compile: no definition for %s\n' % name)
        return None
    return head + body + '}\n'


RUNTIME_DECLS = '''
declare i32 @bn_tex_height(ptr addrspace(1))
declare i32 @bn_tex_width(ptr addrspace(1))
declare void @bn_tex_read(ptr addrspace(1), i32, i32, ptr)
declare void @bn_tex_sample(ptr addrspace(1), ptr addrspace(2), float, float, ptr)
''' + ''.join('declare float @%s(%s) memory(none)\n' % (f, 'float, float' if op in ('atan2', 'nextafter') else 'float') for op, f in LIBM.items())


# ---- the metadata ----

def parse_metadata(ll):
    """{id: text} for the module's numbered metadata."""
    md = {}
    for m in re.finditer(r'^!(\d+) = (?:distinct )?!\{(.*)\}$', ll, re.M):
        md[m.group(1)] = m.group(2)
    return md


def entries(text):
    return split_args(text)


def describe(ll, name):
    """(kind, args, outputs) for the module's entry point."""
    md = parse_metadata(ll)
    kind = None
    ref = None
    for k in ('vertex', 'fragment', 'kernel'):
        m = re.search(r'^!air\.%s = !\{(.*)\}' % k, ll, re.M)
        if m:
            for candidate in entries(m.group(1)):
                cid = candidate.lstrip('!')
                if cid in md and re.search(r'\bptr @%s\b' % re.escape(name), md[cid]):
                    kind = k
                    ref = cid
                    break
            if kind:
                break
    if not kind:
        return None
    top = entries(md[ref])
    outs_ref, ins_ref = top[1].lstrip('!'), top[2].lstrip('!')
    outs = []
    if kind == 'fragment' or kind == 'vertex':
        for e in entries(md[outs_ref]) if outs_ref in md else []:
            fields = entries(md[e.lstrip('!')])
            tag = fields[0].strip('!"')
            tname = arg_name = ''
            for i, f in enumerate(fields):
                if f == '!"air.arg_type_name"':
                    tname = fields[i + 1].strip('!"')
                if f == '!"air.arg_name"':
                    arg_name = fields[i + 1].strip('!"')
            if tag == 'air.position':
                outs.append('position')
            elif tag == 'air.vertex_output':
                outs.append('user %s %s' % (fields[1].strip('!"'), tname))
            elif tag == 'air.render_target':
                outs.append('color %s' % fields[1].split()[-1] if len(fields) > 1 else 'color 0')
            else:
                outs.append('other %s' % tag)
    args = []
    for e in entries(md[ins_ref]) if ins_ref in md else []:
        fields = entries(md[e.lstrip('!')])
        idx = fields[0].split()[-1]
        tag = fields[1].strip('!"')
        if tag in ('air.vertex_id', 'air.instance_id', 'air.position', 'air.front_facing', 'air.sample_id',
                   'air.base_vertex', 'air.base_instance'):
            args.append('arg %s %s' % (idx, tag[4:]))
        elif tag == 'air.buffer' or tag == 'air.texture' or tag == 'air.sampler':
            loc = '0'
            for i, f in enumerate(fields):
                if f == '!"air.location_index"':
                    loc = fields[i + 1].split()[-1]
            size = ''
            for i, f in enumerate(fields):
                if f == '!"air.arg_type_size"':
                    size = ' ' + fields[i + 1].split()[-1]
            args.append('arg %s %s %s%s' % (idx, tag[4:], loc, size))
        elif tag == 'air.fragment_input':
            args.append('arg %s input %s' % (idx, fields[2].strip('!"')))
        elif tag == 'air.vertex_input':
            loc = tname = '0'
            for i, f in enumerate(fields):
                if f == '!"air.location_index"':
                    loc = fields[i + 1].split()[-1]
                if f == '!"air.arg_type_name"':
                    tname = fields[i + 1].strip('!"')
            args.append('arg %s attribute %s %s' % (idx, loc, tname))
        elif tag == 'air.stage_in':
            args.append('arg %s stage_in' % idx)
        else:
            args.append('arg %s other %s' % (idx, tag))
    return kind, args, outs


# ---- putting it together ----

def wrapper(ll, name):
    m = re.search(r'^define (.+?) @%s\((.*)\) [^{]*\{' % re.escape(name), ll, re.M)
    rt, params = m.group(1), split_args(m.group(2))
    rt = re.sub(r'^(noundef |nonnull |signext |zeroext )+', '', rt).strip()
    ptypes = [arg_type(p) for p in params]
    w = 'define void @bn_call_%s(ptr %%args, ptr %%out) {\n' % name
    names = []
    for i, t in enumerate(ptypes):
        w += '  %%p%d = getelementptr i8, ptr %%args, i64 %d\n' % (i, 16 * i)
        w += '  %%v%d = load %s, ptr %%p%d, align 1\n' % (i, t, i)
        names.append('%s %%v%d' % (t, i))
    if rt == 'void':
        w += '  call void @%s(%s)\n' % (name, ', '.join(names))
    else:
        w += '  %%r = call %s @%s(%s)\n' % (rt, name, ', '.join(names))
        elems = ret_types(rt)
        if len(elems) == 1 and not (rt.startswith('<{') or rt.startswith('{')):
            w += '  store %s %%r, ptr %%out, align 1\n' % rt
        else:
            for j, t in enumerate(elems):
                w += '  %%e%d = extractvalue %s %%r, %d\n' % (j, rt, j)
                w += '  %%o%d = getelementptr i8, ptr %%out, i64 %d\n' % (j, 16 * j)
                w += '  store %s %%e%d, ptr %%o%d, align 1\n' % (t, j, j)
    w += '  ret void\n}\n'
    return w


def buffer_masks(ll, name, slots):
    """Four-byte words read through a uniform pointer. Unknown uses keep the full binding."""
    m = re.search(r'^define [^\n]* @' + re.escape(name) + r'\(([^\n]*)\) [^\n]*\{\n([\s\S]*?)^}', ll, re.M)
    if not m or '%"' in m[2] or re.search(r'\b(inttoptr|ptrtoint|asm|store|atomicrmw|cmpxchg|invoke|callbr|va_arg)\b', m[2]):
        return {}
    scalar = r'i8|i16|i32|i64|half|float|double'
    uses = {}
    var = r'%[-\w.$]+'
    for line in m[2].splitlines():
        op = re.fullmatch(r'\s*(?:(' + var + r') = )?(.*)', line)
        lhs, rhs = op.groups()
        if 'load ' in rhs and not re.match(r'load (?:<\d+ x (?:' + scalar + r')>|(?:' + scalar + r')), ptr ', rhs):
            return {}
        if re.search(r'\bcall\b', rhs) and not re.match(
                r'(?:tail )?call [^@()]+ @llvm\.(?:exp|floor|maxnum|minnum|pow|sqrt)\.(?:v\d+)?f\d+\(', rhs):
            return {}
        for operand in re.findall(var, rhs):
            uses.setdefault(operand, []).append((lhs, rhs))
    def read_words(root):
        todo = [(root, 0)]
        mask = 0
        while todo:
            ptr, off = todo.pop()
            addr = r'ptr addrspace\(2\) ' + re.escape(ptr)
            for lhs, rhs in uses.get(ptr, []):
                gep = re.fullmatch(r'getelementptr(?: inbounds| nuw| nusw)* i8, ' + addr + r', i64 (\d+)', rhs)
                if gep and lhs and int(gep[1]) + off < 256:
                    todo.append((lhs, int(gep[1]) + off))
                    continue
                load = re.fullmatch(r'load (?:<([248]) x )?(i8|i16|i32|i64|half|float|double)>?, ' + addr +
                                    r'(?:, align \d+)?(?:, ![\w.]+ !\d+)*', rhs)
                if not load:
                    return 0
                size = {'i8': 1, 'i16': 2, 'half': 2, 'i32': 4, 'float': 4, 'i64': 8, 'double': 8}[load[2]]
                end = off + int(load[1] or 1) * size
                if end > 256:
                    return 0
                mask |= (1 << ((end + 3) // 4)) - (1 << (off // 4))
        return mask

    masks = {}
    for slot, arg in enumerate(split_args(m[1])):
        if 'ptr' in arg and (slot not in slots or not arg.startswith('ptr addrspace(2) ')):
            return {}
        p = re.fullmatch(r'ptr addrspace\(2\) .*?\breadonly\b.* (' + var + r')', arg)
        if p:
            mask = read_words(p[1])
            if mask:
                masks[slot] = mask
    return masks


def main():
    args = [a for a in sys.argv[1:] if a != '--gpu']
    lib, out = args[0], args[1]
    clang = args[2] if len(args) > 2 else os.environ.get('BITTEN_CLANG', 'clang')
    os.makedirs(out, exist_ok=True)
    if '--gpu' in sys.argv:
        sys.path.insert(0, os.path.join(HERE, 'metal'))
        import air
        return air.compile_library(functions(lib), out, clang)
    manifest = []
    objects = []
    for i, bc in enumerate(functions(lib)):
        bcp = os.path.join(out, 'f%d.bc' % i)
        open(bcp, 'wb').write(bc)
        llp = os.path.join(out, 'f%d.ll' % i)
        subprocess.run([clang, '-S', '-emit-llvm', '-x', 'ir', bcp, '-o', llp, '-Wno-override-module'], check=True,
                       stderr=subprocess.DEVNULL)
        ll = open(llp).read()
        names = [n for n in re.findall(r'^define [^@]*@(\w+)\(', ll, re.M)
                 if re.search(r'^!air\.(vertex|fragment|kernel) = !\{!(\d+)\}', ll, re.M)]
        d = None
        name = None
        for n in names:
            d = describe(ll, n)
            if d and re.search(r'!\{ptr @%s,' % re.escape(n), ll):
                name = n
                break
        if not name:
            continue
        kind, args, outs = d
        # strip the air module metadata that names functions in other modules; define intrinsics
        body = re.sub(r'^declare [^@]*@air\..*$', '', ll, flags=re.M)
        defs = [define_intrinsic(dl) for dl in re.findall(r'^declare [^@]*@air\..*$', ll, re.M)]
        body += '\n' + RUNTIME_DECLS + '\n'.join(x for x in defs if x) + '\n' + wrapper(ll, name)
        # internalize everything but the wrapper so modules link together
        body = re.sub(r'^define (?!internal|void @bn_call_)', 'define internal ', body, flags=re.M)
        body = body.replace('section "air.static_init"', '')
        if kind == 'fragment' and any(' buffer ' in a for a in args) and not any(' texture ' in a or ' sampler ' in a for a in args):
            signature = r'^define internal ([^\n]* @' + re.escape(name) + r'\()'
            visible, exported = re.subn(signature, r'define \1', body, flags=re.M)
            opt = subprocess.run([clang, '-O2', '-fPIC', '-S', '-emit-llvm', '-x', 'ir', '-', '-o', '-',
                                  '-Wno-override-module'], input=visible, capture_output=True, text=True)
            if exported == 1 and opt.returncode == 0:
                masks = buffer_masks(opt.stdout, name, {int(a.split()[1]) for a in args if ' buffer ' in a})
                args = [a + (' words:%x' % masks[int(a.split()[1])] if ' buffer ' in a and int(a.split()[1]) in masks else '')
                        for a in args]
        sig = re.search(r'^define [^\n]* @' + re.escape(name) + r'\([^\n]*\) [^{}\n]*#(\d+) \{', ll, re.M)
        attrs = re.search(r'^attributes #' + sig[1] + r' = \{ ([^"\n]*)', ll, re.M) if sig else None
        pure_vertex = kind == 'vertex' and attrs and re.search(r'\bmemory\(none\)', attrs[1])
        manifest.append('function %s %s%s' % (name, kind, ' memory-free' if pure_vertex else ''))
        manifest += args
        manifest += ['out %d %s' % (j, o) for j, o in enumerate(outs)]
        open(llp, 'w').write(body)
        o = os.path.join(out, 'f%d.o' % i)
        subprocess.run([clang, '-c', '-O2', '-fPIC', '-x', 'ir', llp, '-o', o, '-Wno-override-module'], check=True)
        objects.append(o)
    rt = os.path.join(HERE, 'metal-runtime.c')
    so = os.path.join(out, 'shaders.so')
    subprocess.run([clang, '-O2', '-fPIC', '-shared', '-o', so, rt] + objects + ['-lm'], check=True)
    open(os.path.join(out, 'manifest.txt'), 'w').write('\n'.join(manifest) + '\n')


if __name__ == '__main__':
    main()
