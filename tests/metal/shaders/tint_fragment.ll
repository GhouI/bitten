; A fragment shader without textures: the interpolated colour times a tint
; read from buffer 0 (what a pass's first draw may be kept for).
target triple = "air64-apple-macosx14.0.0"

define <4 x float> @tint_fragment(<4 x float> %pos, <4 x float> %color, ptr addrspace(2) %tint) {
  %field = getelementptr i8, ptr addrspace(2) %tint, i64 16
  %t = load <4 x float>, ptr addrspace(2) %field, align 16
  %m = fmul <4 x float> %color, %t
  ret <4 x float> %m
}

!air.fragment = !{!0}
!0 = !{ptr @tint_fragment, !1, !3}
!1 = !{!2}
!2 = !{!"air.render_target", i32 0, i32 0, !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!3 = !{!4, !5, !6}
!4 = !{i32 0, !"air.position", !"air.center", !"air.no_perspective", !"air.arg_type_name", !"float4", !"air.arg_name", !"pos"}
!5 = !{i32 1, !"air.fragment_input", !"generated(5colorDv4_f)", !"air.center", !"air.perspective", !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!6 = !{i32 2, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 32, !"air.arg_type_name", !"Uniforms", !"air.arg_name", !"tint"}
