; Required Notice: 3Dvibe64. PolyForm Noncommercial 1.0.0.
; Sparse world-space scattering samples, composed in the native painter.
dl_volume_prepare:
 lda dl_light_valid
 bne dl_volume_prepare_valid
 rts
dl_volume_prepare_valid:
 jsr er_sphere_begin_view
 lda #0
 sta dl_dust_index
dl_dust_project:
 ldx dl_dust_index
 lda #255
 sta dl_dust_depth,x
 lda dl_dust_dx,x
 sta dl_vector
 lda dl_dust_dy,x
 sta dl_vector+1
 lda dl_dust_dz,x
 sta dl_vector+2
.if DL_SPOT
 jsr dl_cone
 bcc dl_dust_advance
.endif
 ldx #2
dl_dust_pack:
 ldy dl_dust_world_lo,x
 lda dl_vector,x
 clc
 adc dl_position,x
 sta er_sphere_world_x+1,y
 bmi dl_dust_pack_negative
 lda #0
 beq dl_dust_pack_extent
dl_dust_pack_negative:
 lda #255
dl_dust_pack_extent:
 sta er_sphere_world_x+2,y
 dex
 bpl dl_dust_pack
 jsr er_sphere_world_to_camera
 bcc dl_dust_advance
 lda er_sphere_camera_z+1
 bmi dl_dust_advance
 bne dl_dust_near_ok
 lda er_sphere_camera_z
 cmp #CAMERA_FACE_MIN_DEPTH*16
 bcc dl_dust_advance
dl_dust_near_ok:
 lda er_sphere_camera_z
 sta clip_a_vzlo
 lda er_sphere_camera_z+1
 sta clip_a_vzhi
 lda er_sphere_camera_x
 sta clip_a_vxlo
 lda er_sphere_camera_x+1
 sta clip_a_vxhi
 lda er_sphere_camera_y
 sta clip_a_vylo
 lda er_sphere_camera_y+1
 sta clip_a_vyhi
 ldx #0
 jsr clip_project_a_x_from_camera
 lda clip_a_xhi
 cmp #10
 bcs dl_dust_advance
 ldy clip_a_xlo
 jsr dl_dust_pixel
 ldx dl_dust_index
 sta dl_dust_screen_x,x
 ldx #0
 jsr clip_project_a_y_from_camera
 lda clip_a_yhi
 cmp #7
 bcs dl_dust_advance
 ldy clip_a_ylo
 jsr dl_dust_pixel
 cmp #100
 bcs dl_dust_advance
 ldx dl_dust_index
 sta dl_dust_screen_y,x
 ; The polygon bucket divisor is four world units per bucket.
 lda er_sphere_camera_z+1
 cmp #64
 bcs dl_dust_far
 asl
 asl
 sta dl_dust_temp
 lda er_sphere_camera_z
 rol
 rol
 rol
 and #3
 ora dl_dust_temp
 cmp #255
 bcc dl_dust_store_depth
dl_dust_far:
 lda #254
dl_dust_store_depth:
 sta dl_dust_depth,x
 cmp bucket_max
 bcc dl_dust_min
 sta bucket_max
dl_dust_min:
 cmp bucket_min
 bcs dl_dust_advance
 sta bucket_min
dl_dust_advance:
 inc dl_dust_index
 lda dl_dust_index
 cmp #DL_DUST_COUNT
 bne dl_dust_project
 rts

dl_dust_pixel:
 asl
 asl
 asl
 asl
 sta dl_dust_temp
 tya
 lsr
 lsr
 lsr
 lsr
 ora dl_dust_temp
 rts

dl_volume_bucket:
 lda dl_light_valid
 beq dl_dust_done
 lda #0
 sta dl_dust_index
dl_dust_draw_next:
 ldx dl_dust_index
 lda dl_dust_depth,x
 cmp sorti
 bne dl_dust_draw_advance
 ldy dl_dust_screen_y,x
 lda drawbuf
 bne dl_dust_bank_b
 lda row0lo_a,y
 sta ptr0lo
 lda row0hi_a,y
 bne dl_dust_bank_ready
dl_dust_bank_b:
 lda row0lo_b,y
 sta ptr0lo
 lda row0hi_b,y
dl_dust_bank_ready:
 sta ptr0hi
 lda dl_dust_screen_x,x
 tax
 lda startmask,x
 and endmask,x
 and #$55
 sta dl_dust_temp
 clc
 lda ptr0lo
 adc xofflo,x
 sta ptr0lo
 lda ptr0hi
 adc xoffhi,x
 sta ptr0hi
 ldy #0
 lda dl_dust_temp
 ora (ptr0lo),y
 sta (ptr0lo),y
dl_dust_draw_advance:
 inc dl_dust_index
 lda dl_dust_index
 cmp #DL_DUST_COUNT
 bne dl_dust_draw_next
dl_dust_done:
 rts

dl_dust_index: .byte 0
dl_dust_temp: .byte 0
dl_dust_depth: .fill DL_DUST_COUNT,255
dl_dust_screen_x: .fill DL_DUST_COUNT,0
dl_dust_screen_y: .fill DL_DUST_COUNT,0
dl_dust_world_lo: .byte 0,er_sphere_world_y-er_sphere_world_x,er_sphere_world_z-er_sphere_world_x
