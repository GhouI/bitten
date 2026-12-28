"""Any reducible control flow as the nested blocks SPIR-V wants.

The order comes from the dominator tree, after Ramsey, "Beyond Relooper"
(ICFP 2022): a block that several others go to follows, in the output, the
construct that holds all of them. Leaving such a construct is a selection's
end when every way out is the last thing in its branch; else the construct
becomes a switch with one case, which can be left from inside. Where even
that cannot reach the target, a variable says where to go from the merge.
"""
from llvmir import Unsupported


def dominators(order, before):
    """{block: its immediate dominator}, for blocks in reverse postorder (Cooper, Harvey, Kennedy)."""
    at = {b: i for i, b in enumerate(order)}
    idom = {order[0]: order[0]}
    changed = True
    while changed:
        changed = False
        for b in order[1:]:
            new = None
            for p in before[b]:
                if p not in idom:
                    continue
                if new is None:
                    new = p
                    continue
                q = p
                while q != new:
                    while at[q] > at[new]:
                        q = idom[q]
                    while at[new] > at[q]:
                        new = idom[new]
            if idom.get(b) != new:
                idom[b] = new
                changed = True
    return idom


def reverse_postorder(start, after):
    seen, out, stack = {start}, [], [(start, iter(after(start)))]
    while stack:
        b, rest = stack[-1]
        for s in rest:
            if s not in seen:
                seen.add(s)
                stack.append((s, iter(after(s))))
                break
        else:
            out.append(b)
            stack.pop()
    out.reverse()
    return out


class Piece:
    """A block of the output. `code` has ('block', name) for a block's
    instructions, ('edge', from, to) for the values its phis take, and
    ('set', n) for the variable; `merge` is None, ('selection', piece) or
    ('loop', piece, continue piece); `end` is ('go', piece),
    ('if', condition, piece, piece), ('inside', piece), ('return',) or
    ('unreachable',). A condition is ('value', v), ('cases', v, constants)
    or ('chosen', n)."""
    __slots__ = ('code', 'merge', 'end', 'number')

    def __init__(self):
        self.code, self.merge, self.end, self.number = [], None, None, 0

    def after(self):
        e = self.end
        return [e[1]] if e[0] in ('go', 'inside') else [e[2], e[3]] if e[0] == 'if' else []


class Frame:
    __slots__ = ('kind', 'target', 'merge', 'again', 'arrivals', 'arrived')

    def __init__(self, kind, target=None, merge=None, again=None):
        self.kind, self.target, self.merge, self.again = kind, target, merge, again
        self.arrivals, self.arrived = [], None


class Structure:
    def __init__(self, blocks):
        self.blocks = {b.name: b for b in blocks}
        start = blocks[0].name
        self.order = reverse_postorder(start, lambda n: dict.fromkeys(self.blocks[n].after))
        self.at = {n: i for i, n in enumerate(self.order)}
        before = {n: [p for p in dict.fromkeys(self.blocks[n].before) if p in self.at] for n in self.order}
        self.idom = dominators(self.order, before)
        self.loops, self.merges = {}, set()
        for n in self.order:
            forward = 0
            for p in before[n]:
                if self.at[p] >= self.at[n]:
                    if not self.dominates(n, p):
                        raise Unsupported('a loop with two ways in')
                    self.loop(n, p, before)
                else:
                    forward += self.blocks[p].after.count(n) if self.blocks[p].end.op == 'br' else 1
            if forward > 1:
                self.merges.add(n)
        # What a block dominates that several blocks go to, and, for a loop, what follows it.
        self.children, self.outside = {n: [] for n in self.order}, {n: [] for n in self.loops}
        for n in self.order[1:]:
            left = [h for h, body in self.loops.items() if self.idom[n] in body and n not in body]
            if left:
                self.merges.add(n)
                self.outside[min(left, key=self.at.get)].append(n)
            elif n in self.merges:
                self.children[self.idom[n]].append(n)
        for some in list(self.children.values()) + list(self.outside.values()):
            some.sort(key=self.at.get, reverse=True)
        self.breakable = set()
        while True:
            self.again, self.pieces, self.frames, self.chooses = False, [], [], False
            self.tree(start, self.piece())
            if not self.again:
                break

    def loop(self, head, last, before):
        """Add what goes round from `last` to the loop at `head`."""
        body, todo = self.loops.setdefault(head, {head}), [last]
        while todo:
            n = todo.pop()
            if n not in body:
                body.add(n)
                todo.extend(before[n])

    def dominates(self, a, b):
        while self.at[b] > self.at[a]:
            b = self.idom[b]
        return a == b

    def piece(self):
        p = Piece()
        p.number = len(self.pieces)
        self.pieces.append(p)
        return p

    # ---- the walk ----

    def tree(self, x, now):
        """Everything x dominates, starting in the piece `now`."""
        if x in self.loops:
            self.within(x, self.outside[x], now, self.round)
        else:
            self.within(x, self.children[x], now, self.own)

    def round(self, x, now):
        """The loop at x."""
        head = self.piece()
        now.end = ('go', head)
        body = self.piece()
        again, merge = Piece(), Piece()
        head.merge, head.end = ('loop', merge, again), ('go', body)
        f = Frame('loop', x, merge, again)
        self.frames.append(f)
        self.within(x, self.children[x], body, self.own)
        self.frames.pop()
        self.place(again)
        again.end = ('go', head)
        self.place(merge)
        self.close(f, None)

    def place(self, p):
        p.number = len(self.pieces)
        self.pieces.append(p)

    def own(self, x, now):
        now.code.append(('block', x))
        self.finish(x, now)

    def within(self, x, following, now, first):
        """`first`, then the blocks `following` it, of which the last comes first."""
        if not following:
            first(x, now)
            return
        y = following[0]
        if y not in self.breakable:
            f = Frame('block', y)
            self.frames.append(f)
            self.within(x, following[1:], now, first)
            self.frames.pop()
            if f.arrived is None:
                f.arrived = self.piece()          # only in a round that will be repeated
            self.tree(y, f.arrived)
            return
        merge, body = Piece(), self.piece()
        now.merge, now.end = ('selection', merge), ('inside', body)
        f = Frame('block', y, merge)
        self.frames.append(f)
        self.within(x, following[1:], body, first)
        self.frames.pop()
        self.place(merge)
        self.close(f, lambda p: self.tree(y, p))

    def finish(self, x, now):
        end = self.blocks[x].end
        if end.op in ('ret', 'unreachable'):
            now.end = ('return',) if end.op == 'ret' else ('unreachable',)
        elif end.op == 'br':
            targets = end.info
            if len(targets) == 1 or targets[0] == targets[1]:
                self.edge(x, targets[0], now)
            else:
                self.choice(now, ('value', end.args[0]), lambda p: self.edge(x, targets[0], p), lambda p: self.edge(x, targets[1], p))
        else:
            default, cases = end.info
            groups = {}
            for c, t in cases:
                if t != default:
                    groups.setdefault(t, []).append(c)
            groups = list(groups.items())

            def rest(p, i=0):
                if i == len(groups):
                    self.edge(x, default, p)
                    return
                t, constants = groups[i]
                self.choice(p, ('cases', end.args[0], constants), lambda q: self.edge(x, t, q), lambda q: rest(q, i + 1))
            rest(now)

    def edge(self, x, y, now):
        if self.blocks[y].phis:
            now.code.append(('edge', x, y))
        if self.at[y] <= self.at[x]:
            self.jump(now, ('again', y))
        elif y in self.merges:
            self.jump(now, ('to', y))
        else:
            self.tree(y, now)

    def choice(self, now, condition, yes, no):
        a, merge = self.piece(), Piece()
        now.merge = ('selection', merge)
        f = Frame('if', merge=merge)
        self.frames.append(f)
        yes(a)
        b = self.piece()
        now.end = ('if', condition, a, b)
        no(b)
        self.frames.pop()
        self.place(merge)
        if f.arrivals:
            self.jump(merge, f.arrivals[0])
        else:
            merge.end = ('unreachable',)

    # ---- leaving ----

    def jump(self, now, to):
        """End the piece `now` by going to `to`, by way of the constructs it is in."""
        top = self.frames[-1]
        nearest = next(f for f in reversed(self.frames) if f.kind != 'if')
        wanted = nearest.kind == 'block' and to == ('to', nearest.target)
        if top.kind == 'if' and wanted:
            now.end = ('go', top.merge)
            top.arrivals.append(to)
            return
        if top.kind == 'block' and wanted and not top.merge:
            top.arrived = now
            return
        blocked = None
        for f in reversed(self.frames):
            if f.kind == 'block' and to == ('to', f.target):
                if blocked:
                    f = blocked
                elif not f.merge:
                    self.breakable.add(f.target)
                    self.again = True
                    now.end = ('unreachable',)
                    return
                break
            if f.kind == 'block' and f.merge and not blocked:
                blocked = f
            if f.kind == 'loop':
                if to == ('again', f.target):
                    now.end = ('go', f.again)
                    return
                break
        now.end = ('go', f.merge)
        f.arrivals.append((now, to))

    def close(self, f, following):
        """Go on from a construct's merge to where its ways out meant to go."""
        wanted = list(dict.fromkeys(to for _, to in f.arrivals))
        own = ('to', f.target) if f.kind == 'block' else None
        if not wanted:
            f.merge.end = ('unreachable',)
            if own:
                following(self.piece())          # only in a round that will be repeated
            return
        wanted.sort(key=lambda to: to == own)

        def go(p, to):
            if to == own:
                following(p)
            else:
                self.jump(p, to)

        def rest(p, i=0):
            if i == len(wanted) - 1:
                go(p, wanted[i])
            else:
                self.choice(p, ('chosen', i), lambda q: go(q, wanted[i]), lambda q: rest(q, i + 1))
        if len(wanted) > 1:
            self.chooses = True
            for p, to in f.arrivals:
                p.code.append(('set', wanted.index(to)))
        rest(f.merge)
