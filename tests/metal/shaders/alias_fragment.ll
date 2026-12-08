target triple = "air64-apple-macosx14.0.0"

define <4 x float> @alias_fragment(ptr addrspace(2) %p, ptr addrspace(2) %q) {
  %r = load float, ptr addrspace(2) %p, align 4
  %before = getelementptr float, ptr addrspace(2) %q, i64 -1
  %g = load float, ptr addrspace(2) %before, align 4
  %c = insertelement <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, float %r, i32 0
  %out = insertelement <4 x float> %c, float %g, i32 1
  ret <4 x float> %out
}

!air.fragment = !{!0}
!0 = !{ptr @alias_fragment, !1, !3}
!1 = !{!2}
!2 = !{!"air.render_target", i32 0, !"air.arg_type_name", !"float4"}
!3 = !{!4, !5}
!4 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4}
!5 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4}
