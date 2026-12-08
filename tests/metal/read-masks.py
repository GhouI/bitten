import runpy
from pathlib import Path
from unittest import TestCase, main

mask = runpy.run_path(str(Path(__file__).resolve().parents[2] / 'tools/metal-compile.py'))['buffer_masks']


class UniformReads(TestCase):
    def reads(self, ops):
        ir = 'define void @f(ptr addrspace(2) nocapture readonly %p, i64 %i) {\n' + ops + '\n  ret void\n}'
        return mask(ir, 'f', {0})

    def test_offsets_and_widths(self):
        ops = '''  %a = load i8, ptr addrspace(2) %p, align 1
  %q = getelementptr inbounds i8, ptr addrspace(2) %p, i64 16
  %b = load <2 x float>, ptr addrspace(2) %q, align 4'''
        self.assertEqual(self.reads(ops), {0: 0x31})

    def test_unproven_reads_keep_the_whole_buffer(self):
        for op in ['%q = getelementptr i8, ptr addrspace(2) %p, i64 %i',
                   '%q = getelementptr i8, ptr addrspace(2) %p, i64 256',
                   '%a = ptrtoint ptr addrspace(2) %p to i64',
                   '%a = load ptr, ptr addrspace(2) %p, align 8',
                   '%a = load volatile i8, ptr addrspace(2) %p, align 1',
                   'call void @other(ptr addrspace(2) %p)']:
            with self.subTest(op=op):
                self.assertFalse(self.reads('  %v = load i32, ptr addrspace(2) %p, align 4\n  ' + op))


if __name__ == '__main__':
    main()
