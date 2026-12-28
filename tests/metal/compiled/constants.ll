; A kernel with function constants, as Metal's compiler writes them: each has a
; global that the library's user sets, which an initializer copies to the one
; the code reads, with what else is made of them.
target triple = "air64-apple-macosx14.0.0"

@_ZL4gate = internal unnamed_addr addrspace(2) global i8 undef, align 1
@_Z4gate.MTL_FC_INIT_0_b = linkonce_odr hidden local_unnamed_addr addrspace(2) externally_initialized constant i8 undef, section "air.fc_initializer", align 1
@_ZL5count = internal unnamed_addr addrspace(2) global i32 undef, align 4
@_Z5count.MTL_FC_INIT_1_i = linkonce_odr hidden addrspace(2) externally_initialized constant i32 undef, section "air.fc_initializer", align 4
@_ZL5scale = internal unnamed_addr addrspace(2) global <2 x float> undef, align 8
@_Z5scale.MTL_FC_INIT_7_Dv2_f = linkonce_odr hidden local_unnamed_addr addrspace(2) externally_initialized constant <2 x float> undef, section "air.fc_initializer", align 8
@_ZL5twice = internal unnamed_addr addrspace(2) global i32 0, align 4
@__metal_implicit_fc_pred_0 = internal addrspace(2) global i8 0, align 1
@llvm.global_ctors = appending global [1 x { i32, ptr, ptr }] [{ i32, ptr, ptr } { i32 65535, ptr @_GLOBAL__sub_I__, ptr null }]

define void @constants(ptr addrspace(1) %out, ptr addrspace(1) %gated, i32 %i) {
  %gate = load i8, ptr addrspace(2) @_ZL4gate, align 1
  %on = icmp ne i8 %gate, 0
  br i1 %on, label %yes, label %end
yes:
  %there = load i32, ptr addrspace(1) %gated, align 4
  br label %end
end:
  %a = phi i32 [ %there, %yes ], [ -1, %0 ]
  store i32 %a, ptr addrspace(1) %out, align 4
  %twice = load i32, ptr addrspace(2) @_ZL5twice, align 4
  %p1 = getelementptr i32, ptr addrspace(1) %out, i64 1
  store i32 %twice, ptr addrspace(1) %p1, align 4
  %scale = load <2 x float>, ptr addrspace(2) @_ZL5scale, align 8
  %y = extractelement <2 x float> %scale, i32 1
  %yi = tail call i32 @air.convert.u.i32.f.f32(float %y)
  %p2 = getelementptr i32, ptr addrspace(1) %out, i64 2
  store i32 %yi, ptr addrspace(1) %p2, align 4
  %given = tail call i1 @air.is_function_constant_defined(ptr addrspace(2) nocapture @_Z5count.MTL_FC_INIT_1_i)
  %g = zext i1 %given to i32
  %p3 = getelementptr i32, ptr addrspace(1) %out, i64 3
  store i32 %g, ptr addrspace(1) %p3, align 4
  ret void
}
declare i1 @air.is_function_constant_defined(ptr addrspace(2) nocapture)
declare i32 @air.convert.u.i32.f.f32(float)
declare i8 @air.normalize_function_constant_predicate.i8(i8)

define internal void @_GLOBAL__sub_I__() section "air.static_init" {
  %1 = load i8, ptr addrspace(2) @_Z4gate.MTL_FC_INIT_0_b, align 1
  store i8 %1, ptr addrspace(2) @_ZL4gate, align 1
  %2 = load i32, ptr addrspace(2) @_Z5count.MTL_FC_INIT_1_i, align 4
  store i32 %2, ptr addrspace(2) @_ZL5count, align 4
  %3 = load <2 x float>, ptr addrspace(2) @_Z5scale.MTL_FC_INIT_7_Dv2_f, align 8
  store <2 x float> %3, ptr addrspace(2) @_ZL5scale, align 8
  %4 = shl i32 %2, 1
  store i32 %4, ptr addrspace(2) @_ZL5twice, align 4
  %5 = tail call i8 @air.normalize_function_constant_predicate.i8(i8 %1)
  store i8 %5, ptr addrspace(2) @__metal_implicit_fc_pred_0, align 1
  ret void
}

!air.kernel = !{!0}
!air.function_constants = !{!7, !8, !9}
!0 = !{ptr @constants, !1, !2}
!1 = !{}
!2 = !{!3, !4, !6}
!3 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"uint", !"air.arg_name", !"out"}
!4 = !{i32 1, !"air.function_constant", !5, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"uint", !"air.arg_name", !"gated"}
!5 = !{ptr addrspace(2) @__metal_implicit_fc_pred_0, !"bool", !"gate"}
!6 = !{i32 2, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"i"}
!7 = !{ptr addrspace(2) @_Z4gate.MTL_FC_INIT_0_b, !"bool", !"gate", i32 0}
!8 = !{ptr addrspace(2) @_Z5count.MTL_FC_INIT_1_i, !"int", !"count", i32 1}
!9 = !{ptr addrspace(2) @_Z5scale.MTL_FC_INIT_7_Dv2_f, !"float2", !"scale", i32 7}
