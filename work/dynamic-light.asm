; Required Notice: 3Dvibe64. PolyForm Noncommercial 1.0.0.
dl_tick:
.if DL_PATH_COUNT > 1
 dec dl_path_delay
 bne dl_tick_done
 lda #DL_STEP_TICKS
 sta dl_path_delay
 ldx dl_path_index
 inx
 cpx #DL_PATH_COUNT
 bcc dl_path_set
 ldx #0
dl_path_set:
 stx dl_path_index
 lda dl_path_x,x
 sta dl_position
 lda dl_path_y,x
 sta dl_position+1
 lda dl_path_z,x
 sta dl_position+2
dl_tick_done:
.endif
 rts

dl_prepare:
.if DL_CAMERA
 ldx #2
dl_camera_position_loop:
 ldy dl_camera_pos,x
 lda explorer_cam_x_hi,y
 sta dl_position,x
 asl
 cmp #$80
 ror
 cmp dl_position,x
 bne dl_camera_out
 lda dl_camera_ext_lo,x
 sta dl_read_extension+1
 lda dl_camera_ext_hi,x
 sta dl_read_extension+2
 lda dl_position,x
 cmp #$80
 lda #0
 bcc dl_extension_check
 lda #$ff
dl_extension_check:
dl_read_extension:
 cmp $ffff
 bne dl_camera_out
 dex
 bpl dl_camera_position_loop
 ldx explorer_cam_pitch
 lda sintab,x
 eor #255
 clc
 adc #1
 sta dl_direction+1
 txa
 clc
 adc #64
 tax
 lda sintab,x
 sta dl_cos_pitch
 ldx explorer_cam_yaw
 lda sintab,x
 eor #255
 clc
 adc #1
 ldx dl_cos_pitch
 jsr mul_s6
 sta dl_direction
 lda explorer_cam_yaw
 clc
 adc #64
 tax
 lda sintab,x
 ldx dl_cos_pitch
 jsr mul_s6
 sta dl_direction+2
.endif
 ldx #2
dl_bias_position:
 lda dl_position,x
 clc
 adc #64
 sta sh_lamp,x
 dex
 bpl dl_bias_position
 lda #1
 sta dl_light_valid
 rts
.if DL_CAMERA
dl_camera_out:
 lda #0
 sta dl_light_valid
 rts
dl_camera_pos: .byte 0,explorer_cam_y_hi-explorer_cam_x_hi,explorer_cam_z_hi-explorer_cam_x_hi
dl_camera_ext_lo: .byte <explorer_cam_x_ext,<explorer_cam_y_ext,<explorer_cam_z_ext
dl_camera_ext_hi: .byte >explorer_cam_x_ext,>explorer_cam_y_ext,>explorer_cam_z_ext
dl_cos_pitch: .byte 0
.endif

dl_update_shades:
 ldx #0
 stx dl_vertex
dl_shade_next:
 ldy dl_vertex
 lda #DL_AMBIENT
 sta gouraud_shade_value,y
 lda dl_light_valid
 beq dl_shade_increment
 ldy dl_vertex
 lda gouraud_geom_vertex,y
 tay
 ldx vert_xi,y
 lda xcoord,x
 sec
 sbc dl_position
 sta dl_vector
 ldx vert_yi,y
 lda ycoord,x
 sec
 sbc dl_position+1
 sta dl_vector+1
 ldx vert_zi,y
 lda zcoord,x
 sec
 sbc dl_position+2
 sta dl_vector+2
 ldy dl_vertex
 lda dl_normal,y
 and #3
 tay
 lda dl_vector,y
 beq dl_shade_increment
 eor #128 ; reverse the vertex-to-light sign
 ldy dl_vertex
 eor dl_normal,y
 bmi dl_shade_increment
 lda dl_normal,y
 and #3
 tax
 lda dl_vector,x
 jsr dl_abs
 sta dl_incidence
 lda dl_vector
 jsr dl_abs
 sta dl_distance
 lda dl_vector+1
 jsr dl_abs
 clc
 adc dl_distance
 sta dl_distance
 lda dl_vector+2
 jsr dl_abs
 clc
 adc dl_distance
 bcs dl_shade_increment
 cmp #DL_RANGE
 bcs dl_shade_increment
 tax
 lda dl_falloff,x
 sta dl_attenuation
.if DL_SPOT
 jsr dl_cone
 bcc dl_shade_increment
.endif
 lda dl_incidence
 ldx dl_attenuation
 jsr mul_s6
 clc
 adc #DL_AMBIENT
 cmp #33
 bcc dl_shade_store
 lda #32
dl_shade_store:
 ldy dl_vertex
 sta gouraud_shade_value,y
dl_shade_increment:
 inc dl_vertex
 lda dl_vertex
 cmp #SHADE_VERT_COUNT
 bne dl_shade_next
 rts

dl_abs:
 cmp #128
 bcc dl_abs_ready
 eor #255
 adc #0
dl_abs_ready:
 rts

.if DL_SPOT
; Quantize deltas to half-WU units so every signed square and dot fits.
; The lookup bounds squared distance by floor(dot)^2 / cos(angle)^2.
dl_cone:
 lda #0
 sta dotlo
 sta dothi
 sta dl_norm
 sta dl_norm+1
 sta dl_cone_axis
dl_cone_next:
 ldy dl_cone_axis
 lda dl_vector,y
 cmp #128
 ror
 sta dl_component
 tax
 jsr mul_s8_16
 clc
 lda prodlo
 adc dl_norm
 sta dl_norm
 lda prodhi
 adc dl_norm+1
 sta dl_norm+1
 ldy dl_cone_axis
 ldx dl_direction,y
 lda dl_component
 jsr mul_s8_16
 jsr add_dot_product
 inc dl_cone_axis
 lda dl_cone_axis
 cmp #3
 bne dl_cone_next
 lda dothi
 bmi dl_cone_out
 asl dotlo
 rol dothi
 asl dotlo
 rol dothi
 ldx dothi
 beq dl_cone_out
 lda dl_cone_hi,x
 cmp dl_norm+1
 bne dl_cone_result
 lda dl_cone_lo,x
 cmp dl_norm
dl_cone_result:
 rts
dl_cone_out:
 clc
 rts
dl_norm: .word 0
dl_cone_axis: .byte 0
dl_component: .byte 0
.endif

dl_vector: .fill 3,0
dl_vertex: .byte 0
dl_incidence: .byte 0
dl_distance: .byte 0
dl_attenuation: .byte 0
dl_light_valid: .byte 0
dl_path_delay: .byte DL_STEP_TICKS
dl_path_index: .byte 0
