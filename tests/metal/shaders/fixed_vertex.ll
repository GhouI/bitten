target triple = "air64-apple-macosx14.0.0"

define <{ <4 x float>, <4 x float> }> @fixed_vertex(i32 %vid) #0 {
  %right = icmp eq i32 %vid, 1
  %bottom = icmp eq i32 %vid, 2
  %x = select i1 %right, float 1.0, float -1.0
  %y = select i1 %bottom, float -1.0, float 1.0
  %p0 = insertelement <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, float %x, i32 0
  %p1 = insertelement <4 x float> %p0, float %y, i32 1
  %r = insertvalue <{ <4 x float>, <4 x float> }> <{ <4 x float> zeroinitializer, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0> }>, <4 x float> %p1, 0
  ret <{ <4 x float>, <4 x float> }> %r
}
attributes #0 = { memory(none) }
!air.vertex = !{!0}
!0 = !{ptr @fixed_vertex, !1, !4}
!1 = !{!2, !3}
!2 = !{!"air.position", !"air.arg_type_name", !"float4", !"air.arg_name", !"position"}
!3 = !{!"air.vertex_output", !"generated(5colorDv4_f)", !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!4 = !{!5}
!5 = !{i32 0, !"air.vertex_id", !"air.arg_type_name", !"uint", !"air.arg_name", !"vid"}
