; Required Notice: 3Dvibe64. PolyForm Noncommercial 1.0.0.
dl_surface_shadows:
 ldx sortj
 lda clip_poly_active
 beq sh_surface_unclipped
 lda clip_a_count
 cmp #3
 bcc sh_surface_done
 bcs sh_surface_ready
sh_surface_unclipped:
 lda xyq2_face_valid
 beq sh_surface_done
sh_surface_ready:
 ldx sortj
sh_surface_load_record:
 lda sh_receiver_lo,x
 sta sh_receiver_read+1
 lda sh_receiver_hi,x
 sta sh_receiver_read+2
 ldy #0
sh_load_receiver_corners:
 jsr sh_receiver_load
 sta sh_receiver+SH_REC_NEAR,y
 iny
 cpy #3
 bcc sh_load_receiver_corners
 jsr sh_receiver_load
 sta sh_receiver_axis
 tax
 lda sh_axis_b,x
 sta sh_receiver+SH_REC_AXIS_U
 lda sh_axis_c,x
 sta sh_receiver+SH_REC_AXIS_V
 lda sh_receiver+SH_REC_NEAR
 jsr sh_world_corner
 ldx #2
sh_receiver_corner:
 lda sh_world_point,x
 sta sh_receiver,x
 sta sh_receiver+3,x
 sta sh_receiver+6,x
 sta sh_receiver+9,x
 dex
 bpl sh_receiver_corner
 lda sh_receiver+SH_REC_VERTEX_U
 jsr sh_world_corner
 ldx sh_receiver+SH_REC_AXIS_U
 lda sh_world_point,x
 sta sh_receiver+3,x
 sta sh_receiver+6,x
 sec
 sbc sh_receiver,x
 sta sh_receiver+SH_REC_LEN_U
 lda sh_receiver+SH_REC_VERTEX_V
 jsr sh_world_corner
 ldx sh_receiver+SH_REC_AXIS_V
 lda sh_world_point,x
 sta sh_receiver+9,x
 sta sh_receiver+6,x
 sec
 sbc sh_receiver,x
 sta sh_receiver+SH_REC_LEN_V
 ldy #SH_REC_PACKED_SIZE
 sty sh_job
 jsr sh_receiver_load
 cmp #255
 beq sh_surface_done
 lda #0
 sta sh_receiver_saved
sh_surface_next:
 ldy sh_job
 inc sh_job
 jsr sh_receiver_load
 cmp #255
 beq sh_surface_done
 tax
.if DL_GROUP_FADE
 jsr dl_caster_visible
 bcc sh_surface_next
.endif
 lda sh_caster_flags,x
 and #3
 sta sh_plane_a
 tay
 lda sh_caster_depth,x
 sta sh_plane_anchor_a
 sec
 sbc sh_lamp,y
 beq sh_surface_next
 sta sh_light_depth
 bpl sh_cast_toward_positive
 lda sh_caster_flags,x
 bmi sh_surface_next
 lda sh_receiver,y
 cmp sh_plane_anchor_a
 bcs sh_surface_next
 lda sh_receiver+6,y
 cmp sh_plane_anchor_a
 bcc sh_depth_unclipped
 beq sh_depth_unclipped
 lda #255
 bne sh_cast_plane
sh_cast_toward_positive:
 lda sh_caster_flags,x
 and #$40
 bne sh_surface_next
 lda sh_receiver+6,y
 cmp sh_plane_anchor_a
 beq sh_surface_next
 bcc sh_surface_next
 lda sh_receiver,y
 cmp sh_plane_anchor_a
 bcs sh_depth_unclipped
 lda #1
 bne sh_cast_plane
sh_depth_unclipped:
 lda #0
sh_cast_plane:
 sta sh_plane_weight_a
 lda #0
 sta sh_plane_weight_b
 sta sh_plane_b
 stx sh_caster
 ldy #11
 ldx #0
sh_seed_polygon:
 txa
 sta sh_vertex_fraction,y
 lda sh_receiver,y
 sta sh_vertices,y
 dey
 bpl sh_seed_polygon
 lda #12
 sta sh_input_end
 lda #0
 sta sh_input_start
 lda sh_plane_weight_a
 beq sh_planes_begin
 jsr sh_clip_plane
 beq sh_surface_next
sh_planes_begin:
 lda #0
 sta sh_plane_index
sh_volume_plane:
 ldx sh_caster
 ldy sh_plane_index
 lda sh_cast_bounds_lo,y
 sta sh_read_caster+1
 lda sh_cast_bounds_hi,y
 sta sh_read_caster+2
sh_read_caster:
 lda $ffff,x
 sta sh_plane_anchor_b
 ldx sh_plane_a
 lda sh_axis_b,x
 cpy #2
 bcc sh_cast_edge_axis
 lda sh_axis_c,x
sh_cast_edge_axis:
 sta sh_plane_b
 tax
 lda sh_lamp,x
 sec
 sbc sh_plane_anchor_b
 ldx sh_light_depth
 bpl sh_cast_edge_positive
 eor #255
 clc
 adc #1
 pha
 txa
 eor #255
 clc
 adc #1
 tax
 pla
sh_cast_edge_positive:
 sta sh_plane_weight_a
 stx sh_plane_weight_b
 tya
 lsr
 bcc sh_cast_edge_clip
 lda sh_plane_weight_a
 eor #255
 clc
 adc #1
 sta sh_plane_weight_a
 lda sh_plane_weight_b
 eor #255
 clc
 adc #1
 sta sh_plane_weight_b
sh_cast_edge_clip:
 jsr sh_clip_plane
 beq sh_surface_next
 inc sh_plane_index
 lda sh_plane_index
 cmp #4
 bcc sh_volume_plane
 jsr sh_project_polygon
 jmp sh_surface_next
sh_surface_done:
 rts
 ; Preserve the opaque receiver only when a shadow can actually reach it.
sh_save_receiver:
 inc sh_receiver_saved
 lda face_ymax
 sta sh_receiver_max
 lda face_ymin
 sta sh_receiver_min
 tax
sh_copy_receiver:
 lda leftb,x
 sta leftshade,x
 lda rightb,x
 sta rightshade,x
 inx
 cpx sh_receiver_max
 bcc sh_copy_receiver
 beq sh_copy_receiver
 rts
sh_receiver_load:
sh_receiver_read:
 lda $ffff,y
 rts

; Reconstruct the receiver's world rectangle from its three mesh corners.
sh_world_corner:
 tay
 ldx vert_xi,y
 lda xcoord,x
 clc
 adc #64
 sta sh_world_point
 ldx vert_yi,y
 lda ycoord,x
 clc
 adc #64
 sta sh_world_point+1
 ldx vert_zi,y
 lda zcoord,x
 clc
 adc #64
 sta sh_world_point+2
 rts

sh_clip_plane:
 jsr sh_prepare_distance
 ; First classify and cache each distance. An untouched polygon can stay
 ; in the same buffer, and a rejected polygon needs no vertex copies.
 lda #0
 sta sh_corner
 sta sh_negative_count
 lda sh_input_start
 sta sh_current
sh_classify_vertex:
 jsr sh_distance
 ldx sh_corner
 lda sh_distance_lo
 sta sh_contact_points,x
 lda sh_distance_hi
 sta sh_contact_flags,x
 bpl sh_classify_next
 inc sh_negative_count
sh_classify_next:
 inc sh_corner
 lda sh_current
 clc
 adc #3
 sta sh_current
 cmp sh_input_end
 bcc sh_classify_vertex
 lda sh_negative_count
 beq sh_clip_nonempty
 cmp sh_corner
 beq sh_clip_empty

 lda sh_input_start
 sta sh_current
 eor #32
 sta sh_output_end
 ldx sh_input_end
 dex
 dex
 dex
 stx sh_previous
 ldx sh_corner
 dex
 lda sh_contact_points,x
 sta sh_previous_lo
 lda sh_contact_flags,x
 sta sh_previous_hi
 lda #0
 sta sh_corner
sh_clip_edge:
 ldx sh_corner
 lda sh_contact_points,x
 sta sh_distance_lo
 lda sh_contact_flags,x
 sta sh_distance_hi
 inc sh_corner
sh_clip_test_distance:
 lda sh_distance_hi
 eor sh_previous_hi
 bpl sh_same_side
 lda sh_distance_lo
 ora sh_distance_hi
 beq sh_same_side
 lda sh_previous_lo
 ora sh_previous_hi
 beq sh_same_side
 jsr sh_clip_intersection
sh_same_side:
 lda sh_distance_hi
 bmi sh_clip_advance
 ldx sh_current
 ldy sh_output_end
 lda sh_vertices,x
 sta sh_vertices,y
 lda sh_vertices+1,x
 sta sh_vertices+1,y
 lda sh_vertices+2,x
 sta sh_vertices+2,y
 lda sh_vertex_fraction,x
 sta sh_vertex_fraction,y
 lda sh_vertex_fraction+1,x
 sta sh_vertex_fraction+1,y
 lda sh_vertex_fraction+2,x
 sta sh_vertex_fraction+2,y
 jsr sh_advance_output
sh_clip_advance:
 lda sh_distance_lo
 sta sh_previous_lo
 lda sh_distance_hi
 sta sh_previous_hi
 lda sh_current
 sta sh_previous
 clc
 adc #3
 sta sh_current
 cmp sh_input_end
 bcc sh_clip_edge
 lda sh_input_start
 eor #32
 sta sh_input_start
 lda sh_output_end
 sta sh_input_end
 sec
 sbc sh_input_start
 cmp #9
 bcs sh_clip_nonempty
sh_clip_empty:
 lda #0
 rts
sh_clip_nonempty:
 lda #1
 rts

sh_advance_output:
 lda sh_output_end
 clc
 adc #3
 sta sh_output_end
 rts

 ; Distance uses a common Q1 scale for signed plane weights. The largest
 ; possible projected triangle in this scene is below 16384 square world units.
sh_distance:
 jmp sh_distance_full
sh_distance_full:
 lda sh_plane_weight_b
 beq sh_distance_skip_b
 ldx sh_plane_anchor_b
 stx sh_eval_anchor
 ldx sh_plane_b
 jsr sh_eval_axis
 lda prodlo
 sta sh_distance_lo
 lda prodhi
 sta sh_distance_hi
 jmp sh_distance_eval_a
sh_distance_skip_b:
 sta sh_distance_lo
 sta sh_distance_hi
sh_distance_eval_a:
 ldx sh_plane_anchor_a
 stx sh_eval_anchor
 ldx sh_plane_a
 lda sh_plane_weight_a
 jsr sh_eval_axis
 clc
 lda prodlo
 adc sh_distance_lo
 sta sh_distance_lo
 lda prodhi
 adc sh_distance_hi
 sta sh_distance_hi
 rts

; A plane's contribution along the receiver normal is constant. Evaluate
; it once, so each polygon vertex only multiplies the varying coordinate.
sh_prepare_distance:
 lda #<sh_distance_full
 sta sh_distance+1
 lda #>sh_distance_full
 sta sh_distance+2
 lda sh_plane_weight_b
 beq sh_prepare_single_a
 ldy sh_receiver_axis
 cpy sh_plane_b
 beq sh_prepare_constant_b
 cpy sh_plane_a
 beq sh_prepare_constant_a
 rts
sh_prepare_single_a:
 sta sh_constant_lo
 sta sh_constant_hi
 beq sh_set_varying_a
sh_prepare_constant_b:
 ldy sh_plane_b
 lda sh_receiver,y
 sec
 sbc sh_plane_anchor_b
 ldx sh_plane_weight_b
 jsr sh_constant_product
sh_set_varying_a:
 lda sh_plane_a
 ldx sh_plane_anchor_a
 ldy sh_plane_weight_a
 jmp sh_set_distance_axis
sh_prepare_constant_a:
 lda sh_receiver,y
 sec
 sbc sh_plane_anchor_a
 ldx sh_plane_weight_a
 jsr sh_constant_product
 lda sh_plane_b
 ldx sh_plane_anchor_b
 ldy sh_plane_weight_b
sh_set_distance_axis:
 sta sh_varying_axis
 stx sh_varying_anchor
 sty sh_varying_weight
 lda #<sh_distance_single
 sta sh_distance+1
 lda #>sh_distance_single
 sta sh_distance+2
 rts
sh_constant_product:
 jsr sh_mul_s8
 asl prodlo
 rol prodhi
 lda prodlo
 sta sh_constant_lo
 lda prodhi
 sta sh_constant_hi
 rts

sh_distance_single:
 lda sh_varying_anchor
 sta sh_eval_anchor
 ldx sh_varying_axis
 lda sh_varying_weight
 jsr sh_eval_axis
 clc
 lda prodlo
 adc sh_constant_lo
 sta sh_distance_lo
 lda prodhi
 adc sh_constant_hi
 sta sh_distance_hi
 rts

sh_eval_axis:
 sta sh_eval_weight
 txa
 clc
 adc sh_current
 tay
 lda sh_vertex_fraction,y
 sta sh_eval_frac
 lda sh_vertices,y
 sec
 sbc sh_eval_anchor
 ldx sh_eval_weight
 jsr sh_mul_s8
 asl prodlo
 rol prodhi
 lda sh_eval_frac
 beq sh_eval_done
 lsr
 beq sh_eval_done
 tay
 lda prodlo
 sta sh_eval_int
 lda prodhi
 sta sh_eval_int+1
 tya
 ldx sh_eval_weight
 jsr sh_mul_s8
 clc
 lda prodlo
 adc #32
 sta prodlo
 lda prodhi
 adc #0
 tax
 asl prodlo
 rol
 asl prodlo
 rol
 ldy #0
 cpx #128
 bcc sh_eval_merge
 dey
sh_eval_merge:
 clc
 adc sh_eval_int
 sta prodlo
 tya
 adc sh_eval_int+1
 sta prodhi
sh_eval_done:
 rts

; Signed a*b = floor((a+b)^2/4) - floor((a-b)^2/4).
; Read the true sign of each eight-bit add/subtract through N and V.
sh_mul_s8:
 sta mula
 stx mulb
 clc
 adc mulb
 bvc sh_sum_in_range
 bmi sh_sum_absolute
 beq sh_sum_256
 bpl sh_sum_negate
sh_sum_in_range:
 bpl sh_sum_absolute
sh_sum_negate:
 eor #255
 clc
 adc #1
sh_sum_absolute:
 tax
 lda sqlo,x
 sta prodlo
 lda sqhi,x
 sta prodhi
 lda mula
 sec
 sbc mulb
 bvc sh_difference_in_range
 bmi sh_difference_absolute
 bpl sh_difference_negate
sh_difference_in_range:
 bpl sh_difference_absolute
sh_difference_negate:
 eor #255
 clc
 adc #1
sh_difference_absolute:
 tax
 sec
 lda prodlo
 sbc sqlo,x
 sta prodlo
 lda prodhi
 sbc sqhi,x
 sta prodhi
 rts
sh_sum_256:
 sta prodlo
 lda #64
 sta prodhi
 rts

; The normalised ratio and camera-space interpolation keep 16-bit weights.
sh_clip_intersection:
 lda sh_previous_hi
 bmi sh_intersect_from_current
 lda sh_previous_lo
 sta clip_num16_lo
 lda sh_previous_hi
 sta clip_num16_hi
 sec
 lda sh_previous_lo
 sbc sh_distance_lo
 sta clip_den16_lo
 lda sh_previous_hi
 sbc sh_distance_hi
 sta clip_den16_hi
 ldx sh_previous
 ldy sh_current
 jmp sh_intersect_ratio
sh_intersect_from_current:
 lda sh_distance_lo
 sta clip_num16_lo
 lda sh_distance_hi
 sta clip_num16_hi
 sec
 lda sh_distance_lo
 sbc sh_previous_lo
 sta clip_den16_lo
 lda sh_distance_hi
 sbc sh_previous_hi
 sta clip_den16_hi
 ldx sh_current
 ldy sh_previous
sh_intersect_ratio:
 stx sh_inside
 sty sh_outside
 jsr lpn_ratio_nearest
 lda #3
 sta sh_intersect_axes
sh_intersect_axis:
 ldx sh_outside
 lda sh_vertex_fraction,x
 ldx sh_inside
 sec
 sbc sh_vertex_fraction,x
 sta p1lo
 ldx sh_outside
 lda sh_vertices,x
 ldx sh_inside
 sbc sh_vertices,x
 sta p1hi
 ora p1lo
 beq sh_intersect_copy
 jsr lpn_mul_nearest
sh_intersect_copy:
 ldx sh_inside
 lda sh_vertex_fraction,x
 clc
 adc p1lo
 ldy sh_output_end
 sta sh_vertex_fraction,y
 lda sh_vertices,x
 adc p1hi
 sta sh_vertices,y
 inc sh_output_end
 inc sh_inside
 inc sh_outside
 dec sh_intersect_axes
 bne sh_intersect_axis
 lda sh_plane_weight_b
 bne sh_intersect_done
 ; A depth cap is axis aligned. Keep an exact shared boundary.
 lda sh_output_end
 sec
 sbc #3
 clc
 adc sh_plane_a
 tay
 lda sh_plane_anchor_a
 sta sh_vertices,y
 lda #0
 sta sh_vertex_fraction,y
sh_intersect_done:
 rts

; Map the world polygon into the native Q4 cache by interpolating along
; the receiver's two basis vectors. A planar face is affine in camera space.
sh_project_polygon:
 lda sh_receiver_saved
 bne sh_project_receiver_ready
 jsr sh_save_receiver
 jsr sh_prepare_basis
sh_project_receiver_ready:
 lda #0
 sta sh_corner
 lda sh_input_start
 sta sh_current
sh_project_vertex:
 ldy sh_receiver+SH_REC_AXIS_U
 lda sh_receiver+SH_REC_LEN_U
 jsr sh_axis_fraction
 lda lps_weightlo
 sta sh_fraction_u
 lda lps_weighthi
 sta sh_fraction_u+1
 ldy sh_receiver+SH_REC_AXIS_V
 lda sh_receiver+SH_REC_LEN_V
 jsr sh_axis_fraction
 lda lps_weightlo
 sta sh_fraction_v
 lda lps_weighthi
 sta sh_fraction_v+1
 lda #0
 sta sh_camera_axis
sh_project_axis:
 ldx sh_camera_axis
 lda sh_camera_lo,x
 sta ptr1lo
 lda sh_camera_hi,x
 sta ptr1hi
 lda sh_basis_u_lo,x
 sta p1lo
 lda sh_basis_u_hi,x
 sta p1hi
 lda sh_fraction_u
 ldy sh_fraction_u+1
 jsr sh_project_component
 lda p1lo
 sta sh_point_lo
 lda p1hi
 sta sh_point_hi
 ldx sh_camera_axis
 lda sh_basis_v_lo,x
 sta p1lo
 lda sh_basis_v_hi,x
 sta p1hi
 lda sh_fraction_v
 ldy sh_fraction_v+1
 jsr sh_project_component
 clc
 lda p1lo
 adc sh_point_lo
 sta p1lo
 lda p1hi
 adc sh_point_hi
 sta p1hi
 lda sh_corner
 clc
 adc #VERT_COUNT
 tay
 ldx sh_camera_axis
 lda p1lo
 clc
 adc sh_basis_origin_lo,x
 sta (ptr1lo),y
 lda p1hi
 adc sh_basis_origin_hi,x
 sta sh_point_hi
 tya
 clc
 adc #SHADOW_STRIDE
 tay
 lda sh_point_hi
 sta (ptr1lo),y
 inc sh_camera_axis
 lda sh_camera_axis
 cmp #3
 bcc sh_project_axis
 ldx sh_corner
 lda #0
 ldy sh_point_hi
 bmi sh_project_valid
 bne sh_project_inside
 lda lpn_zlo+VERT_COUNT,x
 cmp #(CAMERA_FACE_MIN_DEPTH*16)
 bcs sh_project_inside
 lda #0
 beq sh_project_valid
sh_project_inside:
 lda #1
sh_project_valid:
 sta projdone+VERT_COUNT,x
 inc sh_corner
 lda sh_current
 clc
 adc #3
 sta sh_current
 cmp sh_input_end
 bcc sh_project_vertex
 lda sh_corner
 sta loaded_face_vertex_count
 lda #1
 sta dl_shadow_active
 jsr cln_start
 jsr sh_draw_polygon
 lda #0
 sta dl_shadow_active
 rts

sh_axis_fraction:
 sta clip_den16_hi
 lda #0
 sta clip_den16_lo
 tya
 clc
 adc sh_current
 tax
 lda sh_vertex_fraction,x
 sta clip_num16_lo
 lda sh_vertices,x
 sec
 sbc sh_receiver,y
 sta clip_num16_hi
 ora clip_num16_lo
 bne sh_axis_divide
 sta lps_weightlo
 sta lps_weighthi
 rts
sh_axis_divide:
 jmp lpn_ratio_nearest

 ; The camera-space origin and both edge deltas are invariant while
 ; this receiver's shadow polygons are projected.
sh_prepare_basis:
 ldx #2
sh_prepare_camera_axis:
 lda sh_camera_lo,x
 sta ptr1lo
 lda sh_camera_hi,x
 sta ptr1hi
 ldy sh_receiver+SH_REC_NEAR
 lda (ptr1lo),y
 sta sh_basis_origin_lo,x
 tya
 clc
 adc #SHADOW_STRIDE
 tay
 lda (ptr1lo),y
 sta sh_basis_origin_hi,x
 ldy sh_receiver+SH_REC_VERTEX_U
 jsr sh_basis_difference
 lda p1lo
 sta sh_basis_u_lo,x
 lda p1hi
 sta sh_basis_u_hi,x
 ldy sh_receiver+SH_REC_VERTEX_V
 jsr sh_basis_difference
 lda p1lo
 sta sh_basis_v_lo,x
 lda p1hi
 sta sh_basis_v_hi,x
 dex
 bpl sh_prepare_camera_axis
 rts

sh_basis_difference:
 lda (ptr1lo),y
 sec
 sbc sh_basis_origin_lo,x
 sta p1lo
 php
 tya
 clc
 adc #SHADOW_STRIDE
 tay
 plp
 lda (ptr1lo),y
 sbc sh_basis_origin_hi,x
 sta p1hi
 rts

sh_project_component:
 sta lps_weightlo
 sty lps_weighthi
 ora lps_weighthi
 beq sh_component_zero
 lda p1lo
 ora p1hi
 beq sh_component_done
 lda lps_weightlo
 and lps_weighthi
 cmp #255
 beq sh_component_done
 jmp lpn_mul_nearest
sh_component_zero:
 sta p1lo
 sta p1hi
sh_component_done:
 rts

shadow_fill_receiver:
 lda face_ymin
 cmp sh_receiver_min
 bcs shadow_first_row
 lda sh_receiver_min
shadow_first_row:
 tax
shadow_fill_row:
 cpx sh_receiver_max
 bcc shadow_row_range
 bne shadow_fill_done
shadow_row_range:
 cpx face_ymax
 bcc shadow_row_intersection
 bne shadow_fill_done
shadow_row_intersection:
 stx yrow
 lda leftb,x
 cmp leftshade,x
 bcs shadow_left
 lda leftshade,x
shadow_left:
 sta leftval
 lda rightb,x
 cmp rightshade,x
 bcc shadow_right
 lda rightshade,x
shadow_right:
 cmp leftval
 bcc shadow_next_row
 sta rightval
 sta gouraud_scan_end
 lda leftval
 sta gouraud_scan_x
 ldx yrow
 lda drawbuf
 bne shadow_rows_b
 lda row0lo_a,x
 sta row0lo
 lda row0hi_a,x
 bne shadow_rows_ready
shadow_rows_b:
 lda row0lo_b,x
 sta row0lo
 lda row0hi_b,x
shadow_rows_ready:
 sta row0hi
 lda #0
 sta sh_span_ink
 jsr sh_mask_span
shadow_next_row:
 ldx yrow
 inx
 jmp shadow_fill_row
shadow_fill_done:
 rts

dl_shadow_shade:
 lda dl_shadow_active
 bne shadow_shade_zero
 lda gouraud_vshade0,x
 rts
shadow_shade_zero:
 lda #0
 rts

 ; AND only the receiver pixels. This preserves existing black contours
 ; and halves the maximum ink on selected dither pixels.
sh_mask_span:
 ldx gouraud_scan_x
 clc
 lda row0lo
 adc xofflo,x
 sta ptr0lo
 lda row0hi
 adc xoffhi,x
 sta ptr0hi
 lda startmask,x
 sta sh_span_select
 lda xbyte,x
 ldx gouraud_scan_end
 eor #255
 sec
 adc xbyte,x
 sta sh_span_bytes
 beq sh_span_last
 jsr sh_span_apply
 dec sh_span_bytes
 beq sh_span_last_full
 lda #255
 sta sh_span_select
sh_span_bulk_cell:
 jsr sh_span_apply
 dec sh_span_bytes
 bne sh_span_bulk_cell
sh_span_last_full:
 ldx gouraud_scan_end
 lda #255
 sta sh_span_select
sh_span_last:
 lda endmask,x
 and sh_span_select
 sta sh_span_select
sh_span_apply:
 lda sh_span_select
 eor #255
 ora sh_span_ink
 sta sh_span_mask
 ldy #0
 and (ptr0lo),y
 sta (ptr0lo),y
 iny
 lda sh_span_mask
 and (ptr0lo),y
 sta (ptr0lo),y
 clc
 lda ptr0lo
 adc #8
 sta ptr0lo
 bcc sh_span_done
 inc ptr0hi
sh_span_done:
 rts

; Preserve the clipped Q4 screen vertices up to the shadow sample.
; A row uses the interval between its continuous edge intersections.
sh_draw_polygon:
 lda clip_a_count
 cmp #3
 bcc sh_polygon_done
 lda lps_wide
 beq sh_polygon_bounds
 ; The general wide projection clips in whole pixels, then we promote
 ; its bounded coordinates to the same units as the Q4 projector.
 ldx #0
sh_promote_vertex:
 lda clip_a_xlo,x
 jsr sh_promote_component
 sta clip_a_xlo,x
 tya
 sta clip_a_xhi,x
 lda clip_a_ylo,x
 jsr sh_promote_component
 sta clip_a_ylo,x
 tya
 sta clip_a_yhi,x
 inx
 cpx clip_a_count
 bcc sh_promote_vertex
sh_polygon_bounds:
 lda #255
 sta face_ymin
 lda #0
 sta face_ymax
 ldx #0
sh_polygon_vertex:
 lda clip_a_ylo,x
 sta p1lo
 lda clip_a_yhi,x
 sta p1hi
 jsr sh_screen_integer
 cmp face_ymin
 bcs sh_polygon_high
 sta face_ymin
sh_polygon_high:
 cmp face_ymax
 bcc sh_polygon_next
 sta face_ymax
sh_polygon_next:
 inx
 cpx clip_a_count
 bcc sh_polygon_vertex
 ldx face_ymin
 lda #0
sh_polygon_reset:
 sta rightb,x
 lda #255
 sta leftb,x
 lda #0
 cpx face_ymax
 beq sh_polygon_trace
 inx
 bne sh_polygon_reset
sh_polygon_trace:
 lda clip_a_count
 sec
 sbc #1
 sta sh_poly_prev
 lda #0
 sta sh_poly_next
sh_polygon_edge:
 ldx sh_poly_prev
 ldy sh_poly_next
 lda #0
 sta sh_contact_edge
 jsr sh_trace_edge
 lda sh_poly_next
 sta sh_poly_prev
 inc sh_poly_next
 lda sh_poly_next
 cmp clip_a_count
 bcc sh_polygon_edge
 jmp shadow_fill_receiver
sh_polygon_done:
 rts

sh_promote_component:
 ldy #0
 sty p1hi
 asl
 rol p1hi
 asl
 rol p1hi
 asl
 rol p1hi
 asl
 rol p1hi
 ldy p1hi
 rts

sh_screen_integer:
 lda p1hi
 asl
 asl
 asl
 asl
 sta sh_edge_pixel
 lda p1lo
 lsr
 lsr
 lsr
 lsr
 ora sh_edge_pixel
 rts

; Both clipped endpoints are inside the screen rectangle. Normalize the
; DDA to q + r/dy with 0<=r<dy, including negative slopes.
sh_trace_edge:
 lda clip_a_yhi,x
 cmp clip_a_yhi,y
 bcc sh_edge_ordered
 bne sh_edge_swap
 lda clip_a_ylo,x
 cmp clip_a_ylo,y
 bcc sh_edge_ordered
 beq sh_trace_done
sh_edge_swap:
 stx sh_edge_xindex
 tya
 tax
 ldy sh_edge_xindex
sh_edge_ordered:
 sec
 lda clip_a_ylo,y
 sbc clip_a_ylo,x
 sta sh_edge_dy
 lda clip_a_yhi,y
 sbc clip_a_yhi,x
 sta sh_edge_dy+1
 lda clip_a_ylo,y
 sta p1lo
 lda clip_a_yhi,y
 sta p1hi
 jsr sh_screen_integer
 sta sh_edge_end
 lda clip_a_ylo,x
 sta p1lo
 and #15
 beq sh_edge_phase
 eor #15
 clc
 adc #1
sh_edge_phase:
 sta sh_edge_phase_q4
 lda clip_a_yhi,x
 sta p1hi
 jsr sh_screen_integer
 ldy sh_edge_phase_q4
 beq sh_edge_first_row
 clc
 adc #1
sh_edge_first_row:
 cmp sh_edge_end
 bcc sh_edge_setup
 beq sh_edge_setup
sh_trace_done:
 rts
sh_edge_setup:
 sta sh_edge_row
 ; Recover the second endpoint after finding the integer row bounds.
 ldy sh_poly_next
 cpx sh_poly_prev
 beq sh_edge_have_indices
 ldy sh_poly_prev
sh_edge_have_indices:
 lda clip_a_xlo,x
 sta sh_edge_x
 lda clip_a_xhi,x
 sta sh_edge_x+1
 sec
 lda clip_a_xlo,y
 sbc sh_edge_x
 sta sh_edge_dx
 lda clip_a_xhi,y
 sbc sh_edge_x+1
 sta sh_edge_dx+1
 sta sh_edge_sign
 bpl sh_edge_signed_dx
 sec
 lda #0
 sbc sh_edge_dx
 sta sh_edge_dx
 lda #0
 sbc sh_edge_dx+1
 sta sh_edge_dx+1
sh_edge_signed_dx:
 lda #0
 sta sh_edge_remainder
 sta sh_edge_remainder+1
 lda sh_edge_phase_q4
 beq sh_edge_pixel_step
 lda #0
 sta prodlo
 sta prodhi
 lda sh_edge_dx
 sta p1lo
 lda sh_edge_dx+1
 sta p1hi
sh_edge_phase_mul:
 lsr sh_edge_phase_q4
 bcc sh_edge_phase_shift
 clc
 lda prodlo
 adc p1lo
 sta prodlo
 lda prodhi
 adc p1hi
 sta prodhi
sh_edge_phase_shift:
 asl p1lo
 rol p1hi
 lda sh_edge_phase_q4
 bne sh_edge_phase_mul
 jsr sh_edge_divide
 clc
 lda sh_edge_x
 adc prodlo
 sta sh_edge_x
 lda sh_edge_x+1
 adc prodhi
 sta sh_edge_x+1
 lda crosslo
 sta sh_edge_remainder
 lda crosshi
 sta sh_edge_remainder+1
sh_edge_pixel_step:
 lda sh_edge_row
 cmp sh_edge_end
 beq sh_edge_plot
 lda sh_edge_dx
 sta prodlo
 lda sh_edge_dx+1
 sta prodhi
 ldx #4
sh_edge_step_shift:
 asl prodlo
 rol prodhi
 dex
 bne sh_edge_step_shift
 jsr sh_edge_divide
 lda prodlo
 sta sh_edge_step
 lda prodhi
 sta sh_edge_step+1
 lda crosslo
 sta sh_edge_step_r
 lda crosshi
 sta sh_edge_step_r+1
sh_edge_plot:
 ldx sh_edge_row
 jsr sh_edge_store_sample
sh_edge_next_row:
 cpx sh_edge_end
 beq sh_edge_rows_done
 inc sh_edge_row
 clc
 lda sh_edge_x
 adc sh_edge_step
 sta sh_edge_x
 lda sh_edge_x+1
 adc sh_edge_step+1
 sta sh_edge_x+1
 clc
 lda sh_edge_remainder
 adc sh_edge_step_r
 sta sh_edge_remainder
 lda sh_edge_remainder+1
 adc sh_edge_step_r+1
 sta sh_edge_remainder+1
 cmp sh_edge_dy+1
 bcc sh_edge_advanced
 bne sh_edge_carry
 lda sh_edge_remainder
 cmp sh_edge_dy
 bcc sh_edge_advanced
sh_edge_carry:
 sec
 lda sh_edge_remainder
 sbc sh_edge_dy
 sta sh_edge_remainder
 lda sh_edge_remainder+1
 sbc sh_edge_dy+1
 sta sh_edge_remainder+1
 inc sh_edge_x
 bne sh_edge_advanced
 inc sh_edge_x+1
sh_edge_advanced:
 lda sh_contact_edge
 beq sh_edge_plot
 ldx sh_edge_row
 dex
 jsr sh_edge_store_sample
 jmp sh_edge_plot
sh_edge_rows_done:
 rts

sh_edge_store_sample:
 lda sh_edge_x
 sta p1lo
 lda sh_edge_x+1
 sta p1hi
 jsr sh_screen_integer
 cmp rightb,x
 bcc sh_edge_left
 sta rightb,x
sh_edge_left:
 tay
 lda sh_edge_x
 and #15
 ora sh_edge_remainder
 ora sh_edge_remainder+1
 beq sh_edge_left_integer
 iny
sh_edge_left_integer:
 tya
 cmp leftb,x
 bcs sh_edge_sample_done
 sta leftb,x
sh_edge_sample_done:
 rts

sh_edge_divide:
 lda sh_edge_dy
 sta p1lo
 lda sh_edge_dy+1
 sta p1hi
 jsr div16u
 lda sh_edge_sign
 bpl sh_edge_divide_done
 lda crosslo
 ora crosshi
 bne sh_edge_negative_frac
 sec
 bcs sh_edge_negate
sh_edge_negative_frac:
 sec
 lda sh_edge_dy
 sbc crosslo
 sta crosslo
 lda sh_edge_dy+1
 sbc crosshi
 sta crosshi
 clc
sh_edge_negate:
 lda #0
 sbc prodlo
 sta prodlo
 lda #0
 sbc prodhi
 sta prodhi
sh_edge_divide_done:
 rts


sh_axis_b: .byte 1,2,0
sh_axis_c: .byte 2,0,1
sh_camera_lo: .byte <lpn_xlo,<lpn_ylo,<lpn_zlo
sh_camera_hi: .byte >lpn_xlo,>lpn_ylo,>lpn_zlo
dl_shadow_polygon:
 .for corner in range(9)
  .byte VERT_COUNT+corner
 .endfor
dl_shadow_active: .byte 0
sh_lamp: .fill 3,0
sh_receiver: .fill SH_REC_SIZE,0
sh_vertices: .fill 64,0
sh_vertex_fraction: .fill 64,0
sh_job: .byte 0
sh_receiver_min: .byte 0
sh_receiver_max: .byte 0
sh_receiver_saved: .byte 0
sh_caster: .byte 0
sh_light_depth: .byte 0
sh_plane_index: .byte 0
sh_plane_a: .byte 0
sh_plane_b: .byte 0
sh_plane_anchor_a: .byte 0
sh_plane_anchor_b: .byte 0
sh_plane_weight_a: .byte 0
sh_plane_weight_b: .byte 0
sh_input_start: .byte 0
sh_input_end: .byte 0
sh_output_end: .byte 0
sh_previous: .byte 0
sh_current: .byte 0
sh_previous_lo: .byte 0
sh_previous_hi: .byte 0
sh_distance_lo: .byte 0
sh_distance_hi: .byte 0
sh_inside: .byte 0
sh_outside: .byte 0
sh_intersect_axes: .byte 0
sh_corner: .byte 0
sh_camera_axis: .byte 0
sh_fraction_u: .word 0
sh_fraction_v: .word 0
sh_basis_origin_lo: .fill 3,0
sh_basis_origin_hi: .fill 3,0
sh_basis_u_lo: .fill 3,0
sh_basis_u_hi: .fill 3,0
sh_basis_v_lo: .fill 3,0
sh_basis_v_hi: .fill 3,0
sh_point_lo: .byte 0
sh_point_hi: .byte 0

sh_span_ink: .byte 0
sh_span_select: .byte 0
sh_span_mask: .byte 0
sh_span_bytes: .byte 0
sh_eval_anchor: .byte 0
sh_eval_weight: .byte 0
sh_eval_frac: .byte 0
sh_eval_int: .word 0
sh_poly_prev: .byte 0
sh_poly_next: .byte 0
sh_edge_pixel: .byte 0
sh_edge_xindex: .byte 0
sh_edge_end: .byte 0
sh_edge_row: .byte 0
sh_edge_phase_q4: .byte 0
sh_edge_sign: .byte 0
sh_edge_dy: .word 0
sh_edge_dx: .word 0
sh_edge_x: .word 0
sh_edge_remainder: .word 0
sh_edge_step: .word 0
sh_edge_step_r: .word 0
sh_contact_edge: .byte 0
sh_receiver_axis: .byte 0
sh_contact_points: .fill 9,0
sh_contact_flags: .fill 9,0
sh_negative_count: .byte 0
sh_constant_lo: .byte 0
sh_constant_hi: .byte 0
sh_varying_axis: .byte 0
sh_varying_anchor: .byte 0
sh_varying_weight: .byte 0
sh_world_point: .fill 3,0

; Shade the entire visible convex polygon from its perimeter. The clipped
; attributes are already prepared by Mode 6 and boosted for the material.
dl_draw_clipped_gouraud:
 lda clip_a_count
 cmp #3
 bcc dl_clipped_done
 lda clip_a_y
 sta face_ymin
 sta face_ymax
 ldx #1
dl_clip_y_bounds:
 lda clip_a_y,x
 cmp face_ymin
 bcs dl_clip_y_max
 sta face_ymin
dl_clip_y_max:
 cmp face_ymax
 bcc dl_clip_y_next
 sta face_ymax
dl_clip_y_next:
 inx
 cpx clip_a_count
 bcc dl_clip_y_bounds

 ldx face_ymin
dl_clip_init_row:
 lda #$ff
 sta leftb,x
 lda #0
 sta rightb,x
 lda clip_a_shade
 sta leftshade,x
 sta rightshade,x
 cpx face_ymax
 beq dl_clip_bounds_begin
 inx
 bne dl_clip_init_row

dl_clip_bounds_begin:
 ldx #0
 stx dl_clip_pass
dl_clip_pass_begin:
 lda clip_a_count
 sec
 sbc #1
 sta clip_prev_idx
 lda #0
 sta clip_cur_idx
dl_clip_edge:
 ldx clip_prev_idx
 ldy clip_cur_idx
 lda dl_clip_pass
 bne dl_clip_shade_edge
 lda clip_a_x,x
 sta ex0
 lda clip_a_y,x
 sta ey0
 lda clip_a_x,y
 sta ex1
 lda clip_a_y,y
 sta ey1
 jsr trace_edge_convex
 jmp dl_clip_next
dl_clip_shade_edge:
 lda clip_a_x,x
 sta gouraud_edge_x0
 lda clip_a_y,x
 sta gouraud_edge_y0
 lda clip_a_shade,x
 sta gouraud_edge_s0
 lda clip_a_x,y
 sta gouraud_edge_x1
 lda clip_a_y,y
 sta gouraud_edge_y1
 lda clip_a_shade,y
 sta gouraud_edge_s1
 jsr gouraud_trace_shade_edge
dl_clip_next:
 lda clip_cur_idx
 sta clip_prev_idx
 inc clip_cur_idx
 ldx clip_cur_idx
 cpx clip_a_count
 bcc dl_clip_edge
 lda dl_clip_pass
 bne dl_clip_fill
 inc dl_clip_pass
 jmp dl_clip_pass_begin
dl_clip_fill:
 jmp gouraud_fill_bounds
dl_clipped_done:
 rts

dl_clip_pass: .byte 0
