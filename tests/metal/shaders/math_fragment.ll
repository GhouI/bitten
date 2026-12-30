; A fragment shader of functions that LLVM has no intrinsic for, on numbers
; that come from the interpolated colour (1, 1, 1, 0.5).
target triple = "air64-apple-macosx14.0.0"

define <4 x float> @math_fragment(<4 x float> %pos, <4 x float> %color) {
  %one = extractelement <4 x float> %color, i32 0
  %half = extractelement <4 x float> %color, i32 3
  ; atan2(1, 1) = pi / 4
  %r = tail call fast float @air.fast_atan2.f32(float %one, float %one)
  ; fmod(5.5, 2) - 1 = 0.5
  %big = fadd float %one, 4.5
  %two = fadd float %one, 1.0
  %f = tail call fast float @air.fast_fmod.f32(float %big, float %two)
  %g = fsub float %f, 1.0
  ; tanh(0.5) = 0.4621 of a half, and tanpi(0.25 * 0.5) = 0.4142
  %h = fptrunc <4 x float> %color to <4 x half>
  %t = tail call fast <4 x half> @air.tanh.v4f16(<4 x half> %h)
  %th = extractelement <4 x half> %t, i32 3
  %tf = fpext half %th to float
  %q = fmul float %half, 2.5e-1
  %p = tail call fast float @air.fast_tanpi.f32(float %q)
  %b = fadd float %tf, %p
  ; saturate(0.5 + 1) = 1
  %over = fadd <4 x float> %color, <float 1.0, float 1.0, float 1.0, float 1.0>
  %s = tail call fast <4 x float> @air.fast_saturate.v4f32(<4 x float> %over)
  %a = extractelement <4 x float> %s, i32 3
  %v0 = insertelement <4 x float> poison, float %r, i32 0
  %v1 = insertelement <4 x float> %v0, float %g, i32 1
  %v2 = insertelement <4 x float> %v1, float %b, i32 2
  %v3 = insertelement <4 x float> %v2, float %a, i32 3
  ret <4 x float> %v3
}
declare float @air.fast_atan2.f32(float, float)
declare float @air.fast_fmod.f32(float, float)
declare float @air.fast_tanpi.f32(float)
declare <4 x half> @air.tanh.v4f16(<4 x half>)
declare <4 x float> @air.fast_saturate.v4f32(<4 x float>)

!air.fragment = !{!0}
!0 = !{ptr @math_fragment, !1, !3}
!1 = !{!2}
!2 = !{!"air.render_target", i32 0, i32 0, !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!3 = !{!4, !5}
!4 = !{i32 0, !"air.position", !"air.center", !"air.no_perspective", !"air.arg_type_name", !"float4", !"air.arg_name", !"pos"}
!5 = !{i32 1, !"air.fragment_input", !"generated(5colorDv4_f)", !"air.center", !"air.perspective", !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
