target triple = "air64-apple-macosx14.0.0"

; A square around `at` pixels plus `shift`, in a target 16 pixels wide, with
; its corners from one buffer and the rest from another, once per instance.
define <{ <4 x float>, <4 x float> }> @attribute_vertex(<2 x float> %corner, <2 x i32> %at, <2 x i32> %shift, <2 x i16> %size, <4 x i8> %color, i8 %last) {
  %a = add <2 x i32> %at, %shift
  %af = sitofp <2 x i32> %a to <2 x float>
  %sf = uitofp <2 x i16> %size to <2 x float>
  %c = fmul <2 x float> %corner, %sf
  %p = fadd <2 x float> %af, %c
  %px = extractelement <2 x float> %p, i32 0
  %py = extractelement <2 x float> %p, i32 1
  %x0 = fdiv float %px, 8.0
  %x = fsub float %x0, 1.0
  %y0 = fdiv float %py, 8.0
  %y = fsub float 1.0, %y0
  %q0 = insertelement <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, float %x, i32 0
  %q1 = insertelement <4 x float> %q0, float %y, i32 1
  %cf = uitofp <4 x i8> %color to <4 x float>
  %cn = fdiv <4 x float> %cf, <float 255.0, float 255.0, float 255.0, float 255.0>
  %l = icmp eq i8 %last, 7
  %k = select i1 %l, <4 x float> %cn, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>
  %r0 = insertvalue <{ <4 x float>, <4 x float> }> undef, <4 x float> %q1, 0
  %r1 = insertvalue <{ <4 x float>, <4 x float> }> %r0, <4 x float> %k, 1
  ret <{ <4 x float>, <4 x float> }> %r1
}
!air.vertex = !{!0}
!0 = !{ptr @attribute_vertex, !1, !4}
!1 = !{!2, !3}
!2 = !{!"air.position", !"air.arg_type_name", !"float4", !"air.arg_name", !"position"}
!3 = !{!"air.vertex_output", !"generated(5colorDv4_f)", !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!4 = !{!5, !6, !7, !8, !9, !10}
!5 = !{i32 0, !"air.vertex_input", !"air.location_index", i32 0, i32 1, !"air.arg_type_name", !"float2", !"air.arg_name", !"corner"}
!6 = !{i32 1, !"air.vertex_input", !"air.location_index", i32 1, i32 1, !"air.arg_type_name", !"uint2", !"air.arg_name", !"at"}
!7 = !{i32 2, !"air.vertex_input", !"air.location_index", i32 2, i32 1, !"air.arg_type_name", !"int2", !"air.arg_name", !"shift"}
!8 = !{i32 3, !"air.vertex_input", !"air.location_index", i32 3, i32 1, !"air.arg_type_name", !"ushort2", !"air.arg_name", !"size"}
!9 = !{i32 4, !"air.vertex_input", !"air.location_index", i32 4, i32 1, !"air.arg_type_name", !"uchar4", !"air.arg_name", !"color"}
!10 = !{i32 5, !"air.vertex_input", !"air.location_index", i32 5, i32 1, !"air.arg_type_name", !"uchar", !"air.arg_name", !"last"}
