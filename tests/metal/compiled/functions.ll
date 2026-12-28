; A kernel that calls functions of Metal's library that are not LLVM's.
target triple = "air64-apple-macosx14.0.0"

define void @functions(ptr addrspace(1) %out, ptr addrspace(1) %sum, i32 %i) {
  %r0 = tail call i32 @air.pack.unorm4x8.v4f32(<4 x float> <float 1.0, float 0.0, float 0.5, float 2.0>)
  %p0 = getelementptr i32, ptr addrspace(1) %out, i64 0
  store i32 %r0, ptr addrspace(1) %p0, align 4
  %r1 = tail call i32 @air.pack.snorm4x8.v4f32(<4 x float> <float -1.0, float 0.0, float 1.0, float -3.0>)
  %p1 = getelementptr i32, ptr addrspace(1) %out, i64 1
  store i32 %r1, ptr addrspace(1) %p1, align 4
  %r2 = tail call i32 @air.pack.unorm4x8.srgb.v4f32(<4 x float> <float 1.0, float 0.0, float 0.5, float 0.5>)
  %p2 = getelementptr i32, ptr addrspace(1) %out, i64 2
  store i32 %r2, ptr addrspace(1) %p2, align 4
  %r3 = tail call i32 @air.add_sat.u.i32(i32 -2, i32 5)
  %p3 = getelementptr i32, ptr addrspace(1) %out, i64 3
  store i32 %r3, ptr addrspace(1) %p3, align 4
  %r4 = tail call i32 @air.add_sat.s.i32(i32 2147483000, i32 5000)
  %p4 = getelementptr i32, ptr addrspace(1) %out, i64 4
  store i32 %r4, ptr addrspace(1) %p4, align 4
  %r5 = tail call i32 @air.sub_sat.s.i32(i32 -2147483000, i32 5000)
  %p5 = getelementptr i32, ptr addrspace(1) %out, i64 5
  store i32 %r5, ptr addrspace(1) %p5, align 4
  %r6 = tail call i32 @air.sub_sat.u.i32(i32 5, i32 6)
  %p6 = getelementptr i32, ptr addrspace(1) %out, i64 6
  store i32 %r6, ptr addrspace(1) %p6, align 4
  %r7 = tail call i32 @air.abs_diff.s.i32(i32 -5, i32 6)
  %p7 = getelementptr i32, ptr addrspace(1) %out, i64 7
  store i32 %r7, ptr addrspace(1) %p7, align 4
  %r8 = tail call i32 @air.hadd.u.i32(i32 -1, i32 -3)
  %p8 = getelementptr i32, ptr addrspace(1) %out, i64 8
  store i32 %r8, ptr addrspace(1) %p8, align 4
  %r9 = tail call i32 @air.rhadd.s.i32(i32 -5, i32 2)
  %p9 = getelementptr i32, ptr addrspace(1) %out, i64 9
  store i32 %r9, ptr addrspace(1) %p9, align 4
  %r10 = tail call i32 @air.extract_bits.u.i32(i32 -559038737, i32 8, i32 12)
  %p10 = getelementptr i32, ptr addrspace(1) %out, i64 10
  store i32 %r10, ptr addrspace(1) %p10, align 4
  %r11 = tail call i32 @air.extract_bits.s.i32(i32 -559038737, i32 8, i32 8)
  %p11 = getelementptr i32, ptr addrspace(1) %out, i64 11
  store i32 %r11, ptr addrspace(1) %p11, align 4
  %r12 = tail call i32 @air.insert_bits.u.i32(i32 -1, i32 5, i32 4, i32 8)
  %p12 = getelementptr i32, ptr addrspace(1) %out, i64 12
  store i32 %r12, ptr addrspace(1) %p12, align 4
  %r13 = tail call i32 @air.median3.s.i32(i32 7, i32 -3, i32 2)
  %p13 = getelementptr i32, ptr addrspace(1) %out, i64 13
  store i32 %r13, ptr addrspace(1) %p13, align 4
  %r14 = tail call i32 @air.mad24.u.i32(i32 1000, i32 1000, i32 7)
  %p14 = getelementptr i32, ptr addrspace(1) %out, i64 14
  store i32 %r14, ptr addrspace(1) %p14, align 4
  %r15 = tail call i32 @air.simd_sum.u.i32(i32 9)
  %p15 = getelementptr i32, ptr addrspace(1) %out, i64 15
  store i32 %r15, ptr addrspace(1) %p15, align 4
  %r16 = tail call i32 @air.simd_prefix_exclusive_sum.u.i32(i32 9)
  %p16 = getelementptr i32, ptr addrspace(1) %out, i64 16
  store i32 %r16, ptr addrspace(1) %p16, align 4
  %v = tail call <4 x float> @air.unpack.unorm4x8.v4f32(i32 -2147418368)
  %w = extractelement <4 x float> %v, i32 3
  %pv = getelementptr float, ptr addrspace(1) %out, i64 17
  store float %w, ptr addrspace(1) %pv, align 4
  %old = tail call float @air.atomic.global.add.f32(ptr addrspace(1) nocapture %sum, float 5.000000e-01, i32 0, i32 2, i1 true)
  ret void
}
declare <4 x float> @air.unpack.unorm4x8.v4f32(i32)
declare float @air.atomic.global.add.f32(ptr addrspace(1) nocapture, float, i32, i32, i1)
declare i32 @air.pack.unorm4x8.v4f32(<4 x float>)
declare i32 @air.pack.snorm4x8.v4f32(<4 x float>)
declare i32 @air.pack.unorm4x8.srgb.v4f32(<4 x float>)
declare i32 @air.add_sat.u.i32(i32, i32)
declare i32 @air.add_sat.s.i32(i32, i32)
declare i32 @air.sub_sat.s.i32(i32, i32)
declare i32 @air.sub_sat.u.i32(i32, i32)
declare i32 @air.abs_diff.s.i32(i32, i32)
declare i32 @air.hadd.u.i32(i32, i32)
declare i32 @air.rhadd.s.i32(i32, i32)
declare i32 @air.extract_bits.u.i32(i32, i32, i32)
declare i32 @air.extract_bits.s.i32(i32, i32, i32)
declare i32 @air.insert_bits.u.i32(i32, i32, i32, i32)
declare i32 @air.median3.s.i32(i32, i32, i32)
declare i32 @air.mad24.u.i32(i32, i32, i32)
declare i32 @air.simd_sum.u.i32(i32)
declare i32 @air.simd_prefix_exclusive_sum.u.i32(i32)

!air.kernel = !{!0}
!0 = !{ptr @functions, !1, !2}
!1 = !{}
!2 = !{!3, !4, !5}
!3 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"uint", !"air.arg_name", !"out"}
!4 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"sum"}
!5 = !{i32 2, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"i"}
