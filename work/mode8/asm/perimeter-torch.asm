; Mode 8 torch profile. Opaque, uniform-height maps and a stock VIC-II.
; Qualified standalone layout. $0200..$07ff no longer KERNAL workspace.
clamp8=$0200
times9=$0300
fx_cos=$0400
fx_negsin=$0600
; Foreground zero page ends at $ff. The raster IRQ owns only video state.
; raycast-stock autonomous 6510 backend. Copyright 2026 librologica.digital.
; PolyForm Noncommercial 1.0.0. No polygon renderer linked.
DIAGNOSTIC = 0
RAYCAST = 1
TEXTURED = 1
INITIAL_X=2406
INITIAL_Y=4864
INITIAL_ANGLE=128
AUTO_RUN=0
ROUTE_LENGTH=2
TORCH_MASK=1
ptr_l=$02
ptr_r=$04
drawbuf=$06
display_buf=$07
ready=$08
video_standard=$0a
video_hz=$0b
pending_ticks=$0c
ntsc_phase=$0d
tick_overflow=$11
frame_count=$12 ; 16-bit complete presented frames
sim_ticks=$14 ; 16-bit simulation ticks
strip_lo=$3800
strip_hi=$3850
depth_lo=$3900
depth_hi=$3950

*=$0801
 .word $080b,10
 .byte $9e
 .text "2061"
 .byte 0
 .word 0
start:
 sei
 cld
 ldx #$ff
 txs
 lda #$7f
 sta $dc0d
 sta $dd0d
 lda $dc0d
 lda $dd0d
 lda #<nmi
 sta $fffa
 lda #>nmi
 sta $fffb
 lda #<irq
 sta $fffe
 lda #>irq
 sta $ffff
 lda #$35
 sta $01
 jsr layout_copy_tables
 lda #$00
 sta $d01a
 sta $d015
 sta $d020
 lda #0
 sta $d021
 lda #0
 sta $d011
 ldx #$15
clear_state:
 sta $02,x
 dex
 bpl clear_state
 jsr init_video_standard
 lda $dd02
 ora #3
 sta $dd02
 lda $dd00
 and #$fc
 ora #2
 sta $dd00
 lda #$ff
 sta $dc02
 sta $dc00
 lda #0
 sta $dc03
 ; Every screen byte outside 0..999, including sprite pointers, is guarded.
 ldx #0
 lda #$a5
init_screens:
 sta $4000,x
 sta $4100,x
 sta $4200,x
 sta $4300,x
 sta $cc00,x
 sta $cd00,x
 sta $ce00,x
 sta $cf00,x
 inx
 bne init_screens
 ldx #0
m8_palette_pages:
 lda #11
 sta $d800,x
 sta $d900,x
 sta $da00,x
 lda #187
 sta $4000,x
 sta $4100,x
 sta $4200,x
 sta $cc00,x
 sta $cd00,x
 sta $ce00,x
 inx
 bne m8_palette_pages
 ldx #231
m8_palette_tail:
 lda #11
 sta $db00,x
 lda #187
 sta $4300,x
 sta $cf00,x
 dex
 cpx #$ff
 bne m8_palette_tail
.if TEXTURED = 0
 ldx #79
init_strips:
 lda synthetic_lo,x
 sta strip_lo,x
 lda synthetic_hi,x
 sta strip_hi,x
 dex
 bpl init_strips
.endif
.if RAYCAST != 0
 jsr init_camera
.endif
.if TEXTURED != 0
 jsr init_simulation
 jsr latch_pose
 jsr raycast_layers
 jsr select_strips
.endif
 jsr vp_clear_frame
 lda #0
 sta drawbuf
 jsr compose_screen
 lda #1
 sta drawbuf
 jsr compose_screen
.if DIAGNOSTIC != 0
 ldx #0
diag_codes:
 txa
 sta $4078,x
 sta $4478,x
 inx
 bne diag_codes
.endif
 nop
 nop
 nop
 lda #$3b
 sta $d011
 lda #$18
 sta $d016
 lda #$08
 sta $d018
 lda #0
 sta $d012
 lda #1
 sta $d019
 sta $d01a
 cli
main_loop:
 jsr consume_video_ticks
 ldx #5
compare_camera:
 lda cam_x,x
 cmp pose_x,x
 bne render_frame_begin
 dex
 bpl compare_camera
wait_tick:
 lda pending_ticks
 beq wait_tick
 jmp main_loop
render_frame_begin:
.if RAYCAST != 0
 jsr latch_pose
 jsr raycast_layers
.if TEXTURED != 0
 jsr select_strips
.endif
.endif
.if DIAGNOSTIC = 0
wait_present:
 lda ready
 bne wait_present
 jsr compose_screen
.endif
render_frame_end:
 ldx #5
m8_publish_pose:
 lda pose_x,x
 sta published_pose,x
 dex
 bpl m8_publish_pose
 lda #1
 sta ready ; publish only after the bitmap and palette are complete
 jmp main_loop

; Adapted from frozen build-3Dvibe64.ps1:10616 detect_video_standard.
; Same high-raster threshold, autonomous state; no KERNAL assumption.
init_video_standard:
detect_low:
 lda $d011
 bmi detect_low
detect_high:
 lda $d011
 bpl detect_high
detect_scan:
 lda $d011
 bpl detect_ntsc
 lda $d012
 cmp #$20
 bcc detect_scan
 lda #0
 sta video_standard
 lda #50
 sta video_hz
 rts
detect_ntsc:
 lda #1
 sta video_standard
 lda #60
 sta video_hz
 rts

; Adapted tick policy from generator:9912, mesh/light updates removed.
consume_video_ticks:
 sei
 lda pending_ticks
 beq ticks_done
 dec pending_ticks
 cli
 lda video_standard
 beq advance_sim_tick
 inc ntsc_phase
 lda ntsc_phase
 cmp #6
 bcc advance_sim_tick
 lda #0
 sta ntsc_phase
 jmp consume_video_ticks
advance_sim_tick:
.if TEXTURED != 0
 jsr simulation_tick
.endif
 inc sim_ticks
 bne tick_next
 inc sim_ticks+1
tick_next:
 jmp consume_video_ticks
ticks_done:
 cli
 rts

; Own RAM-vector IRQ, not KERNAL/bitmap split. No renderer ZP touched.
; One raster interrupt per refresh. Both banks stay in multicolor bitmap mode.
; Switch only after the foreground has finished the inactive bitmap and palette.
irq:
 pha
 txa
 pha
 lda #1
 sta $d019
 lda ready
 beq m8_video_tick
 lda drawbuf
 sta display_buf
 tax
 eor #1
 sta drawbuf
 lda $dd00
 and #$fc
 ora m8_vic_bank,x
 sta $dd00
 lda m8_vic_screen,x
 sta $d018
 inc frame_count
 bne m8_presented
 inc frame_count+1
m8_presented:
 lda #0
 sta ready
presentation_done:
 nop
m8_video_tick:
 inc pending_ticks
 bne m8_irq_return
 dec pending_ticks
 lda #1
 sta tick_overflow
m8_irq_return:
 pla
 tax
 pla
 rti

m8_vic_bank:
 .byte 2,0
m8_vic_screen:
 .byte $08,$38

nmi:
 rti


band_tl=$98
band_tr=$99
band_bl=$9a
band_br=$9b
band_top_end=$9c
band_bottom_start=$9d
band_row=$9e
band_last=$9f
band_shade=$a0
band_tmp=$a1
top_samples=$a2
bottom_samples=$a6
band_count=$aa
fill_ptr=$ab
mask_tl=$ad
mask_tr=$af
mask_bl=$b1
mask_br=$b3
compose_screen:
 jsr torch_restore_half_cells
 lda #IRIS_FIRST
 sta col
 lda lower_owner+2*IRIS_FIRST
 sta m8_previous_owner
ef_col_low=$cc
ef_col_hi=$cd
ef_fill_index=$ce
ef_background=$cf
ef_saved_row=$d0
ef_saved_shade=$d1
 ldx drawbuf
 lda m8_fill_bank,x
 sta ef_fill_index
 lda m8_bitmap_bank,x
 sta ef_col_hi
 lda m8_slot_bank,x
 sta m8_wall_slot
compose_column:
 lda col
 asl
 asl
 asl
 sta ef_col_low
 ldx col
.if !TORCH_MASK
 ldy drawbuf
 lda m8_bitmap_bank,y
 cpx #32
 adc #0
 sta ef_col_hi
.endif
 lda iris_first_row-IRIS_FIRST,x
 sta iris_row_first
 asl
 asl
 asl
 sta m8_outline_first_y
 lda iris_end_row-IRIS_FIRST,x
 sta iris_row_end
 asl
 asl
 asl
 sta m8_outline_end_y
 lda iris_inner_end_row-IRIS_FIRST,x
 sta iris_inner_end
 lda iris_column_lo-IRIS_FIRST,x
 sta iris_column_ptr
 lda iris_column_hi-IRIS_FIRST,x
 sta iris_column_ptr+1
 lda ss_flags,x
 beq ss_regular_column
 jsr ss_refine
 jsr ss_compose
 jmp compose_next_column
ss_regular_column:
 ldx col
 txa
 asl
 tay
 lda lower_side,y
 beq far_white
 lda #$aa
 bne far_set
far_white:
 lda #$ff
far_set:
 tax
 lda lower_owner,y
 cmp m8_previous_owner
 beq m8_same_owner
 sta m8_previous_owner
 txa
 and #$3f
 bne m8_regular_pattern
m8_same_owner:
 txa
m8_regular_pattern:
 jsr m8_wall_pattern
 ldx col
 lda edge_data,x
 sta band_tl
 lda edge_data+40,x
 sta band_tr
 lda edge_data+80,x
 sta band_bl
 lda edge_data+120,x
 sta band_br
 jsr draw_band
compose_next_column:
 inc m8_wall_slot
 inc col
 lda col
 cmp #IRIS_END
 bne compose_column
 jmp torch_paint

draw_band:
 lda band_tl
 ora band_tr
 bne m8_draw_edges
 lda band_bl
 cmp #200
 bne m8_draw_edges
 cmp band_br
 bne m8_draw_edges
 jmp m8_draw_aligned
m8_draw_edges:
 lda band_tr
 sec
 sbc band_tl
 bne +
 lda band_tl
 sta top_samples+0
 sta top_samples+1
 sta top_samples+2
 sta top_samples+3
 jmp sample_top_done
+
 tay
 bcc sample_top_neg
sample_top_pos:
 lda slope_pos_0,y
 clc
 adc band_tl
 sta top_samples+0
 lda slope_pos_1,y
 clc
 adc band_tl
 sta top_samples+1
 lda slope_pos_2,y
 clc
 adc band_tl
 sta top_samples+2
 lda slope_pos_3,y
 clc
 adc band_tl
 sta top_samples+3
 jmp sample_top_done
sample_top_neg:
 lda slope_neg_0,y
 clc
 adc band_tl
 sta top_samples+0
 lda slope_neg_1,y
 clc
 adc band_tl
 sta top_samples+1
 lda slope_neg_2,y
 clc
 adc band_tl
 sta top_samples+2
 lda slope_neg_3,y
 clc
 adc band_tl
 sta top_samples+3
sample_top_done:
 lda band_br
 sec
 sbc band_bl
 bne +
 lda band_bl
 sta bottom_samples+0
 sta bottom_samples+1
 sta bottom_samples+2
 sta bottom_samples+3
 jmp sample_bottom_done
+
 tay
 bcc sample_bottom_neg
sample_bottom_pos:
 lda slope_pos_0,y
 clc
 adc band_bl
 sta bottom_samples+0
 lda slope_pos_1,y
 clc
 adc band_bl
 sta bottom_samples+1
 lda slope_pos_2,y
 clc
 adc band_bl
 sta bottom_samples+2
 lda slope_pos_3,y
 clc
 adc band_bl
 sta bottom_samples+3
 jmp sample_bottom_done
sample_bottom_neg:
 lda slope_neg_0,y
 clc
 adc band_bl
 sta bottom_samples+0
 lda slope_neg_1,y
 clc
 adc band_bl
 sta bottom_samples+1
 lda slope_neg_2,y
 clc
 adc band_bl
 sta bottom_samples+2
 lda slope_neg_3,y
 clc
 adc band_bl
 sta bottom_samples+3
sample_bottom_done:
 lda top_samples
 cmp top_samples+3
 bcc bound_min_top
 lda top_samples+3
bound_min_top:
 lsr
 lsr
 lsr
 sta band_row
 lda top_samples
 cmp top_samples+3
 bcs bound_max_top
 lda top_samples+3
bound_max_top:
 cmp #0
 beq +
 clc
 adc #8
+
 lsr
 lsr
 lsr
 sta band_top_end
 lda bottom_samples
 cmp bottom_samples+3
 bcc bound_min_bottom
 lda bottom_samples+3
bound_min_bottom:
 cmp #200
 beq +
 sec
 sbc #1
+
 lsr
 lsr
 lsr
 sta band_bottom_start
 lda bottom_samples
 cmp bottom_samples+3
 bcs bound_max_bottom
 lda bottom_samples+3
bound_max_bottom:
 clc
 adc #7
 lsr
 lsr
 lsr
 sta band_last
 jsr ef_clear_gaps
band_next_row:
 lda band_row
 cmp band_last
 bcs band_done
 cmp band_top_end
 bcc band_edge
 cmp band_bottom_start
 bcs band_edge
 jsr m8_fill_wall
 lda band_bottom_start
 sta band_row
 jmp band_next_row
band_edge:
 lda band_row
 cmp iris_row_first
 bcc iris_skip_edge
 cmp iris_row_end
 bcc iris_draw_edge
iris_skip_edge:
 jmp band_advance
iris_draw_edge:
 tay
 lda (iris_column_ptr),y
 sta band_tmp
 ldx band_row
 lda bitmap_row_lo,x
 clc
 adc ef_col_low
 sta outptr
 lda bitmap_row_hi,x
 adc ef_col_hi
 sta outptr+1
 lda band_row
 asl
 asl
 asl
 sta rowtop
 lda band_row
 cmp band_top_end
 bcs edge_bottom_only
 jsr build_top_mask
 lda band_row
 cmp band_bottom_start
 bcc m8_top_dispatch
 jsr build_bottom_mask
 ldx band_tmp
 beq +
 jmp edge_both_pixels
+ jmp edge_both_opaque
m8_top_dispatch:
 ldx band_tmp
 beq +
 jmp edge_top_pixels
+ jmp edge_top_opaque
edge_bottom_only:
 jsr build_bottom_mask
 ldx band_tmp
 beq +
 jmp edge_bottom_pixels
+ jmp edge_bottom_opaque
; A partial character row uses two fixed checkerboard phases. Precompute
; each wall/plane difference once and stream the eight masked scanlines.
edge_xor_a = fx_base
edge_xor_b = fx_base+1

paint_top .macro clipped
 ldy #7
_batch:
 .if \clipped
  raster_lines = 8
 .else
  raster_lines = 4
 .endif
 .for line in range(raster_lines-1,-1,-1)
  lda (mask_tl),y
  ora (mask_tr),y
  .if (line & 2) != 0
   and edge_xor_b
   eor #CHECKER_A
  .else
   and edge_xor_a
   eor #CHECKER_B
  .endif
  .if \clipped
   and iris_pattern_planes+line*IRIS_PATTERNS,x
  .endif
  sta (outptr),y
  dey
 .endfor
 .if !\clipped
  bpl _batch
 .endif
 jmp band_advance
 .endmacro

paint_bottom .macro clipped
 ldy #7
_batch:
 .if \clipped
  raster_lines = 8
 .else
  raster_lines = 4
 .endif
 .for line in range(raster_lines-1,-1,-1)
  ; The bottom mask selects the plane, so blend outward from the wall.
  lda (mask_bl),y
  ora (mask_br),y
  .if (line & 2) != 0
   and edge_xor_b
   eor m8_second_shade
  .else
   and edge_xor_a
   eor band_shade
  .endif
  .if \clipped
   and iris_pattern_planes+line*IRIS_PATTERNS,x
  .endif
  sta (outptr),y
  dey
 .endfor
 .if !\clipped
  bpl _batch
 .endif
 jmp band_advance
 .endmacro

paint_both .macro clipped
 .if \clipped
  .for line in range(8)
   lda iris_pattern_planes+line*IRIS_PATTERNS,x
   sta iris_both_masks+line
  .endfor
 .endif
 ldy #7
_pixel:
 lda (mask_tl),y
 ora (mask_tr),y
 sta band_tmp
 lda (mask_bl),y
 ora (mask_br),y
 eor #$ff
 and band_tmp
 sta band_tmp
 lda m8_edge_phase,y
 and m8_wall_key
 ora m8_wall_base
 eor plane_pattern,y
 and band_tmp
 eor plane_pattern,y
 .if \clipped
  and iris_both_masks,y
 .endif
 sta (outptr),y
 dey
 bpl _pixel
 jmp band_advance
 .endmacro

edge_top_pixels:
 .paint_top 1
edge_bottom_pixels:
 .paint_bottom 1
edge_both_pixels:
 .paint_both 1

iris_both_masks: .fill 8,0

plane_pattern:
 .byte CHECKER_B,CHECKER_B,CHECKER_A,CHECKER_A,CHECKER_B,CHECKER_B,CHECKER_A,CHECKER_A


band_advance:
 inc band_row
 jmp band_next_row
band_done:
 jsr m8_record_wall
 jmp m8_outline_column
band_address:
 ldx band_row
 lda bitmap_row_lo,x
 clc
 adc ef_col_low
 sta outptr
 lda bitmap_row_hi,x
 adc ef_col_hi
 sta outptr+1
 rts
ef_page_index:
 .byte 0,22
build_top_mask:
 lda top_samples+0
 sec
 sbc rowtop
 tay
 lda mi_clamp9,y
 sta glyphindex
 lda top_samples+1
 sec
 sbc rowtop
 tay
 lda clamp8,y
 clc
 adc glyphindex
 tay
 lda pair_left_lo,y
 sta mask_tl
 lda pair_left_hi,y
 sta mask_tl+1
 lda top_samples+2
 sec
 sbc rowtop
 tay
 lda mi_clamp9,y
 sta glyphindex
 lda top_samples+3
 sec
 sbc rowtop
 tay
 lda clamp8,y
 clc
 adc glyphindex
 tay
 lda pair_right_lo,y
 sta mask_tr
 lda pair_right_hi,y
 sta mask_tr+1
 rts
build_bottom_mask:
 lda bottom_samples+0
 sec
 sbc rowtop
 tay
 lda mi_clamp9,y
 sta glyphindex
 lda bottom_samples+1
 sec
 sbc rowtop
 tay
 lda clamp8,y
 clc
 adc glyphindex
 tay
 lda pair_left_lo,y
 sta mask_bl
 lda pair_left_hi,y
 sta mask_bl+1
 lda bottom_samples+2
 sec
 sbc rowtop
 tay
 lda mi_clamp9,y
 sta glyphindex
 lda bottom_samples+3
 sec
 sbc rowtop
 tay
 lda clamp8,y
 clc
 adc glyphindex
 tay
 lda pair_right_lo,y
 sta mask_br
 lda pair_right_hi,y
 sta mask_br+1
 rts
fill_rows:
.if TORCH_MASK
 jmp iris_fill_rows
.else
 lda band_count
 beq full_fill_done
 ldx col
 cpx #32
 bcs full_fill_high
 lda band_row
 sta iris_fill_start
 clc
 adc band_count
 jmp iris_plain_span
full_fill_high:
 jsr band_address
 ldx band_count
full_fill_row:
 .for line := 7, line >= 0, line -= 1
 .if (line & 2) != 0
 lda m8_second_shade
 .else
 lda band_shade
 .endif
 ldy #line
 sta (outptr),y
 .endfor
 dex
 beq full_fill_done
 clc
 lda outptr
 adc #<320
 sta outptr
 lda outptr+1
 adc #>320
 sta outptr+1
 jmp full_fill_row
full_fill_done:
 rts
.endif
fill_6000:
 sta $6000,x
 sta $6001,x
 sta $6004,x
 sta $6005,x
 lda m8_second_shade
 sta $6002,x
 sta $6003,x
 sta $6006,x
 sta $6007,x
 dey
 beq fill_done_6000_0_0
 lda band_shade
fill_6140:
 sta $6140,x
 sta $6141,x
 sta $6144,x
 sta $6145,x
 lda m8_second_shade
 sta $6142,x
 sta $6143,x
 sta $6146,x
 sta $6147,x
 dey
 beq fill_done_6000_0_0
 lda band_shade
fill_6280:
 sta $6280,x
 sta $6281,x
 sta $6284,x
 sta $6285,x
 lda m8_second_shade
 sta $6282,x
 sta $6283,x
 sta $6286,x
 sta $6287,x
 dey
 beq fill_done_6000_0_0
 lda band_shade
 jmp fill_63c0
fill_done_6000_0_0:
 rts
fill_63c0:
 sta $63c0,x
 sta $63c1,x
 sta $63c4,x
 sta $63c5,x
 lda m8_second_shade
 sta $63c2,x
 sta $63c3,x
 sta $63c6,x
 sta $63c7,x
 dey
 beq fill_done_6000_0_1
 lda band_shade
fill_6500:
 sta $6500,x
 sta $6501,x
 sta $6504,x
 sta $6505,x
 lda m8_second_shade
 sta $6502,x
 sta $6503,x
 sta $6506,x
 sta $6507,x
 dey
 beq fill_done_6000_0_1
 lda band_shade
fill_6640:
 sta $6640,x
 sta $6641,x
 sta $6644,x
 sta $6645,x
 lda m8_second_shade
 sta $6642,x
 sta $6643,x
 sta $6646,x
 sta $6647,x
 dey
 beq fill_done_6000_0_1
 lda band_shade
 jmp fill_6780
fill_done_6000_0_1:
 rts
fill_6780:
 sta $6780,x
 sta $6781,x
 sta $6784,x
 sta $6785,x
 lda m8_second_shade
 sta $6782,x
 sta $6783,x
 sta $6786,x
 sta $6787,x
 dey
 beq fill_done_6000_0_2
 lda band_shade
fill_68c0:
 sta $68c0,x
 sta $68c1,x
 sta $68c4,x
 sta $68c5,x
 lda m8_second_shade
 sta $68c2,x
 sta $68c3,x
 sta $68c6,x
 sta $68c7,x
 dey
 beq fill_done_6000_0_2
 lda band_shade
fill_6a00:
 sta $6a00,x
 sta $6a01,x
 sta $6a04,x
 sta $6a05,x
 lda m8_second_shade
 sta $6a02,x
 sta $6a03,x
 sta $6a06,x
 sta $6a07,x
 dey
 beq fill_done_6000_0_2
 lda band_shade
 jmp fill_6b40
fill_done_6000_0_2:
 rts
fill_6b40:
 sta $6b40,x
 sta $6b41,x
 sta $6b44,x
 sta $6b45,x
 lda m8_second_shade
 sta $6b42,x
 sta $6b43,x
 sta $6b46,x
 sta $6b47,x
 dey
 beq fill_done_6000_0_3
 lda band_shade
fill_6c80:
 sta $6c80,x
 sta $6c81,x
 sta $6c84,x
 sta $6c85,x
 lda m8_second_shade
 sta $6c82,x
 sta $6c83,x
 sta $6c86,x
 sta $6c87,x
 dey
 beq fill_done_6000_0_3
 lda band_shade
fill_6dc0:
 sta $6dc0,x
 sta $6dc1,x
 sta $6dc4,x
 sta $6dc5,x
 lda m8_second_shade
 sta $6dc2,x
 sta $6dc3,x
 sta $6dc6,x
 sta $6dc7,x
 dey
 beq fill_done_6000_0_3
 lda band_shade
 jmp fill_6f00
fill_done_6000_0_3:
 rts
fill_6f00:
 sta $6f00,x
 sta $6f01,x
 sta $6f04,x
 sta $6f05,x
 lda m8_second_shade
 sta $6f02,x
 sta $6f03,x
 sta $6f06,x
 sta $6f07,x
 dey
 beq fill_done_6000_0_4
 lda band_shade
fill_7040:
 sta $7040,x
 sta $7041,x
 sta $7044,x
 sta $7045,x
 lda m8_second_shade
 sta $7042,x
 sta $7043,x
 sta $7046,x
 sta $7047,x
 dey
 beq fill_done_6000_0_4
 lda band_shade
fill_7180:
 sta $7180,x
 sta $7181,x
 sta $7184,x
 sta $7185,x
 lda m8_second_shade
 sta $7182,x
 sta $7183,x
 sta $7186,x
 sta $7187,x
 dey
 beq fill_done_6000_0_4
 lda band_shade
 jmp fill_72c0
fill_done_6000_0_4:
 rts
fill_72c0:
 sta $72c0,x
 sta $72c1,x
 sta $72c4,x
 sta $72c5,x
 lda m8_second_shade
 sta $72c2,x
 sta $72c3,x
 sta $72c6,x
 sta $72c7,x
 dey
 beq fill_done_6000_0_5
 lda band_shade
fill_7400:
 sta $7400,x
 sta $7401,x
 sta $7404,x
 sta $7405,x
 lda m8_second_shade
 sta $7402,x
 sta $7403,x
 sta $7406,x
 sta $7407,x
 dey
 beq fill_done_6000_0_5
 lda band_shade
fill_7540:
 sta $7540,x
 sta $7541,x
 sta $7544,x
 sta $7545,x
 lda m8_second_shade
 sta $7542,x
 sta $7543,x
 sta $7546,x
 sta $7547,x
 dey
 beq fill_done_6000_0_5
 lda band_shade
 jmp fill_7680
fill_done_6000_0_5:
 rts
fill_7680:
 sta $7680,x
 sta $7681,x
 sta $7684,x
 sta $7685,x
 lda m8_second_shade
 sta $7682,x
 sta $7683,x
 sta $7686,x
 sta $7687,x
 dey
 beq fill_done_6000_0_6
 lda band_shade
fill_77c0:
 sta $77c0,x
 sta $77c1,x
 sta $77c4,x
 sta $77c5,x
 lda m8_second_shade
 sta $77c2,x
 sta $77c3,x
 sta $77c6,x
 sta $77c7,x
 dey
 beq fill_done_6000_0_6
 lda band_shade
fill_7900:
 sta $7900,x
 sta $7901,x
 sta $7904,x
 sta $7905,x
 lda m8_second_shade
 sta $7902,x
 sta $7903,x
 sta $7906,x
 sta $7907,x
 dey
 beq fill_done_6000_0_6
 lda band_shade
 jmp fill_7a40
fill_done_6000_0_6:
 rts
fill_7a40:
 sta $7a40,x
 sta $7a41,x
 sta $7a44,x
 sta $7a45,x
 lda m8_second_shade
 sta $7a42,x
 sta $7a43,x
 sta $7a46,x
 sta $7a47,x
 dey
 beq fill_done_6000_0_7
 lda band_shade
fill_7b80:
 sta $7b80,x
 sta $7b81,x
 sta $7b84,x
 sta $7b85,x
 lda m8_second_shade
 sta $7b82,x
 sta $7b83,x
 sta $7b86,x
 sta $7b87,x
 dey
 beq fill_done_6000_0_7
 lda band_shade
fill_7cc0:
 sta $7cc0,x
 sta $7cc1,x
 sta $7cc4,x
 sta $7cc5,x
 lda m8_second_shade
 sta $7cc2,x
 sta $7cc3,x
 sta $7cc6,x
 sta $7cc7,x
 dey
 beq fill_done_6000_0_7
 lda band_shade
 jmp fill_7e00
fill_done_6000_0_7:
 rts
fill_7e00:
 sta $7e00,x
 sta $7e01,x
 sta $7e04,x
 sta $7e05,x
 lda m8_second_shade
 sta $7e02,x
 sta $7e03,x
 sta $7e06,x
 sta $7e07,x
 rts
fill_done_6000_0_8:
 rts
fill_e000:
 sta $e000,x
 sta $e001,x
 sta $e004,x
 sta $e005,x
 lda m8_second_shade
 sta $e002,x
 sta $e003,x
 sta $e006,x
 sta $e007,x
 dey
 beq fill_done_e000_0_0
 lda band_shade
fill_e140:
 sta $e140,x
 sta $e141,x
 sta $e144,x
 sta $e145,x
 lda m8_second_shade
 sta $e142,x
 sta $e143,x
 sta $e146,x
 sta $e147,x
 dey
 beq fill_done_e000_0_0
 lda band_shade
fill_e280:
 sta $e280,x
 sta $e281,x
 sta $e284,x
 sta $e285,x
 lda m8_second_shade
 sta $e282,x
 sta $e283,x
 sta $e286,x
 sta $e287,x
 dey
 beq fill_done_e000_0_0
 lda band_shade
 jmp fill_e3c0
fill_done_e000_0_0:
 rts
fill_e3c0:
 sta $e3c0,x
 sta $e3c1,x
 sta $e3c4,x
 sta $e3c5,x
 lda m8_second_shade
 sta $e3c2,x
 sta $e3c3,x
 sta $e3c6,x
 sta $e3c7,x
 dey
 beq fill_done_e000_0_1
 lda band_shade
fill_e500:
 sta $e500,x
 sta $e501,x
 sta $e504,x
 sta $e505,x
 lda m8_second_shade
 sta $e502,x
 sta $e503,x
 sta $e506,x
 sta $e507,x
 dey
 beq fill_done_e000_0_1
 lda band_shade
fill_e640:
 sta $e640,x
 sta $e641,x
 sta $e644,x
 sta $e645,x
 lda m8_second_shade
 sta $e642,x
 sta $e643,x
 sta $e646,x
 sta $e647,x
 dey
 beq fill_done_e000_0_1
 lda band_shade
 jmp fill_e780
fill_done_e000_0_1:
 rts
fill_e780:
 sta $e780,x
 sta $e781,x
 sta $e784,x
 sta $e785,x
 lda m8_second_shade
 sta $e782,x
 sta $e783,x
 sta $e786,x
 sta $e787,x
 dey
 beq fill_done_e000_0_2
 lda band_shade
fill_e8c0:
 sta $e8c0,x
 sta $e8c1,x
 sta $e8c4,x
 sta $e8c5,x
 lda m8_second_shade
 sta $e8c2,x
 sta $e8c3,x
 sta $e8c6,x
 sta $e8c7,x
 dey
 beq fill_done_e000_0_2
 lda band_shade
fill_ea00:
 sta $ea00,x
 sta $ea01,x
 sta $ea04,x
 sta $ea05,x
 lda m8_second_shade
 sta $ea02,x
 sta $ea03,x
 sta $ea06,x
 sta $ea07,x
 dey
 beq fill_done_e000_0_2
 lda band_shade
 jmp fill_eb40
fill_done_e000_0_2:
 rts
fill_eb40:
 sta $eb40,x
 sta $eb41,x
 sta $eb44,x
 sta $eb45,x
 lda m8_second_shade
 sta $eb42,x
 sta $eb43,x
 sta $eb46,x
 sta $eb47,x
 dey
 beq fill_done_e000_0_3
 lda band_shade
fill_ec80:
 sta $ec80,x
 sta $ec81,x
 sta $ec84,x
 sta $ec85,x
 lda m8_second_shade
 sta $ec82,x
 sta $ec83,x
 sta $ec86,x
 sta $ec87,x
 dey
 beq fill_done_e000_0_3
 lda band_shade
fill_edc0:
 sta $edc0,x
 sta $edc1,x
 sta $edc4,x
 sta $edc5,x
 lda m8_second_shade
 sta $edc2,x
 sta $edc3,x
 sta $edc6,x
 sta $edc7,x
 dey
 beq fill_done_e000_0_3
 lda band_shade
 jmp fill_ef00
fill_done_e000_0_3:
 rts
fill_ef00:
 sta $ef00,x
 sta $ef01,x
 sta $ef04,x
 sta $ef05,x
 lda m8_second_shade
 sta $ef02,x
 sta $ef03,x
 sta $ef06,x
 sta $ef07,x
 dey
 beq fill_done_e000_0_4
 lda band_shade
fill_f040:
 sta $f040,x
 sta $f041,x
 sta $f044,x
 sta $f045,x
 lda m8_second_shade
 sta $f042,x
 sta $f043,x
 sta $f046,x
 sta $f047,x
 dey
 beq fill_done_e000_0_4
 lda band_shade
fill_f180:
 sta $f180,x
 sta $f181,x
 sta $f184,x
 sta $f185,x
 lda m8_second_shade
 sta $f182,x
 sta $f183,x
 sta $f186,x
 sta $f187,x
 dey
 beq fill_done_e000_0_4
 lda band_shade
 jmp fill_f2c0
fill_done_e000_0_4:
 rts
fill_f2c0:
 sta $f2c0,x
 sta $f2c1,x
 sta $f2c4,x
 sta $f2c5,x
 lda m8_second_shade
 sta $f2c2,x
 sta $f2c3,x
 sta $f2c6,x
 sta $f2c7,x
 dey
 beq fill_done_e000_0_5
 lda band_shade
fill_f400:
 sta $f400,x
 sta $f401,x
 sta $f404,x
 sta $f405,x
 lda m8_second_shade
 sta $f402,x
 sta $f403,x
 sta $f406,x
 sta $f407,x
 dey
 beq fill_done_e000_0_5
 lda band_shade
fill_f540:
 sta $f540,x
 sta $f541,x
 sta $f544,x
 sta $f545,x
 lda m8_second_shade
 sta $f542,x
 sta $f543,x
 sta $f546,x
 sta $f547,x
 dey
 beq fill_done_e000_0_5
 lda band_shade
 jmp fill_f680
fill_done_e000_0_5:
 rts
fill_f680:
 sta $f680,x
 sta $f681,x
 sta $f684,x
 sta $f685,x
 lda m8_second_shade
 sta $f682,x
 sta $f683,x
 sta $f686,x
 sta $f687,x
 dey
 beq fill_done_e000_0_6
 lda band_shade
fill_f7c0:
 sta $f7c0,x
 sta $f7c1,x
 sta $f7c4,x
 sta $f7c5,x
 lda m8_second_shade
 sta $f7c2,x
 sta $f7c3,x
 sta $f7c6,x
 sta $f7c7,x
 dey
 beq fill_done_e000_0_6
 lda band_shade
fill_f900:
 sta $f900,x
 sta $f901,x
 sta $f904,x
 sta $f905,x
 lda m8_second_shade
 sta $f902,x
 sta $f903,x
 sta $f906,x
 sta $f907,x
 dey
 beq fill_done_e000_0_6
 lda band_shade
 jmp fill_fa40
fill_done_e000_0_6:
 rts
fill_fa40:
 sta $fa40,x
 sta $fa41,x
 sta $fa44,x
 sta $fa45,x
 lda m8_second_shade
 sta $fa42,x
 sta $fa43,x
 sta $fa46,x
 sta $fa47,x
 dey
 beq fill_done_e000_0_7
 lda band_shade
fill_fb80:
 sta $fb80,x
 sta $fb81,x
 sta $fb84,x
 sta $fb85,x
 lda m8_second_shade
 sta $fb82,x
 sta $fb83,x
 sta $fb86,x
 sta $fb87,x
 dey
 beq fill_done_e000_0_7
 lda band_shade
fill_fcc0:
 sta $fcc0,x
 sta $fcc1,x
 sta $fcc4,x
 sta $fcc5,x
 lda m8_second_shade
 sta $fcc2,x
 sta $fcc3,x
 sta $fcc6,x
 sta $fcc7,x
 dey
 beq fill_done_e000_0_7
 lda band_shade
 jmp fill_fe00
fill_done_e000_0_7:
 rts
fill_fe00:
 sta $fe00,x
 sta $fe01,x
 sta $fe04,x
 sta $fe05,x
 lda m8_second_shade
 sta $fe02,x
 sta $fe03,x
 sta $fe06,x
 sta $fe07,x
 rts
fill_done_e000_0_8:
 rts
fill_entry_lo:
 .byte <fill_6000,<fill_6140,<fill_6280,<fill_63c0,<fill_6500,<fill_6640,<fill_6780,<fill_68c0,<fill_6a00,<fill_6b40
 .byte <fill_6c80,<fill_6dc0,<fill_6f00,<fill_7040,<fill_7180,<fill_72c0,<fill_7400,<fill_7540,<fill_7680,<fill_77c0
 .byte <fill_7900,<fill_7a40,<fill_7b80,<fill_7cc0,<fill_7e00,<fill_e000,<fill_e140,<fill_e280,<fill_e3c0,<fill_e500
 .byte <fill_e640,<fill_e780,<fill_e8c0,<fill_ea00,<fill_eb40,<fill_ec80,<fill_edc0,<fill_ef00,<fill_f040,<fill_f180
 .byte <fill_f2c0,<fill_f400,<fill_f540,<fill_f680,<fill_f7c0,<fill_f900,<fill_fa40,<fill_fb80,<fill_fcc0,<fill_fe00
fill_entry_hi:
 .byte >fill_6000,>fill_6140,>fill_6280,>fill_63c0,>fill_6500,>fill_6640,>fill_6780,>fill_68c0,>fill_6a00,>fill_6b40
 .byte >fill_6c80,>fill_6dc0,>fill_6f00,>fill_7040,>fill_7180,>fill_72c0,>fill_7400,>fill_7540,>fill_7680,>fill_77c0
 .byte >fill_7900,>fill_7a40,>fill_7b80,>fill_7cc0,>fill_7e00,>fill_e000,>fill_e140,>fill_e280,>fill_e3c0,>fill_e500
 .byte >fill_e640,>fill_e780,>fill_e8c0,>fill_ea00,>fill_eb40,>fill_ec80,>fill_edc0,>fill_ef00,>fill_f040,>fill_f180
 .byte >fill_f2c0,>fill_f400,>fill_f540,>fill_f680,>fill_f7c0,>fill_f900,>fill_fa40,>fill_fb80,>fill_fcc0,>fill_fe00
clear_view:
; This scratch is free once all ray projections for the strip are done.
ef_previous_ceiling = fx_delta

ef_clear_gaps:
 ldx m8_wall_slot
 lda m8_ceiling_end,x
 sta ef_previous_ceiling
 lda band_row
 sta ef_saved_row
 sta m8_ceiling_end,x
 sec
 sbc ef_previous_ceiling
 bcc ef_floor_only
 beq ef_floor_only
 sta band_count
 jsr ef_plane_shades
 lda ef_previous_ceiling
 sta band_row
 jsr fill_rows
 ldx m8_wall_slot
 lda m8_floor_first,x
 sec
 sbc band_last
 bcc ef_restore_shades
 beq ef_restore_shades
 sta band_count
 jmp ef_paint_floor
ef_floor_only:
 lda m8_floor_first,x
 sec
 sbc band_last
 bcc ef_edge_phases
 beq ef_edge_phases
 sta band_count
 jsr ef_plane_shades
ef_paint_floor:
 lda band_last
 sta band_row
 jsr fill_rows
ef_restore_shades:
 lda ef_saved_row
 sta band_row
 lda ef_saved_shade
 sta band_shade
 lda m8_saved_second
 sta m8_second_shade
ef_edge_phases:
 lda band_shade
 eor #CHECKER_B
 sta edge_xor_a
 lda m8_second_shade
 eor #CHECKER_A
 sta edge_xor_b
 rts

ef_plane_shades:
 lda band_shade
 sta ef_saved_shade
 lda m8_second_shade
 sta m8_saved_second
 lda #CHECKER_A
 sta m8_second_shade
 lda #CHECKER_B
 sta band_shade
 rts

bitmap_row_lo:
 .byte $00,$40,$80,$c0,$00,$40,$80,$c0,$00,$40,$80,$c0,$00,$40,$80,$c0
 .byte $00,$40,$80,$c0,$00,$40,$80,$c0,$00
bitmap_row_hi:
 .byte $60,$61,$62,$63,$65,$66,$67,$68,$6a,$6b,$6c,$6d,$6f,$70,$71,$72
 .byte $74,$75,$76,$77,$79,$7a,$7b,$7c,$7e
; Standalone Q8.8 512-direction grid DDA. No polygon code/buffers.
cam_x=$20
cam_y=$22
cam_angle=$24
pose_x=$26
pose_y=$28
pose_angle=$2a
ray_index=$2c
cell_x=$2d
cell_y=$2e
mo_base_lo=cell_x
mo_base_hi=cell_y
map_ptr=$30
delta_x=$32
delta_y=$34
side_x=$36
side_y=$38
hit_t=mul_a
dir_x=$3c
dir_y=$3e
dir_sign=$40
steps=$41
hit_side=$42
hit_u=$43
hit_owner=$43
hit_mat=$44
angle=$45
mul_a=$48
mul_b=$4a
mul_r=$4b
temp=$50
ray_t_lo=$3a00
ray_t_hi=$3a50
ray_u=$3aa0
ray_mat=$3af0
ray_side=$3b40
ray_steps=$3b90

init_camera:
 lda #<INITIAL_X
 sta cam_x
 lda #>INITIAL_X
 sta cam_x+1
 lda #<INITIAL_Y
 sta cam_y
 lda #>INITIAL_Y
 sta cam_y+1
 lda #<INITIAL_ANGLE
 sta cam_angle
 lda #>INITIAL_ANGLE
 sta cam_angle+1
 rts
latch_pose:
 ldx #5
latch_pose_loop:
 lda cam_x,x
 sta pose_x,x
 dex
 bpl latch_pose_loop
 rts

ub_present=$2f95 ; reserved adaptive workspace; coarse hits only
raycast_all:
 jsr dm_patch
 lda #0
 sta ss_active
 sta ub_present
 lda #2*RAY_FIRST
 sta ray_index
ray_next:
 ldx ray_index
 clc
 lda pose_angle
 adc ray_offset_lo,x
 sta angle
 tay
 lda pose_angle+1
 adc ray_offset_hi,x
 and #1
 sta angle+1
 bne load_direction_high
 lda direction_0+0,y
 sta delta_x
 lda direction_1+0,y
 sta delta_x+1
 lda direction_2+0,y
 sta delta_y
 lda direction_3+0,y
 sta delta_y+1
 lda direction_8+0,y
 sta dir_sign
 jmp mo_reload
load_direction_high:
 lda direction_0+256,y
 sta delta_x
 lda direction_1+256,y
 sta delta_x+1
 lda direction_2+256,y
 sta delta_y
 lda direction_3+256,y
 sta delta_y+1
 lda direction_8+256,y
 sta dir_sign
mo_reload:
mo_reload_end:
 jsr dm_x
 jsr dm_y
dda_dispatch:
 ; Keep the cell offset in Y and one owner-map pointer per axis.
 ldy mo_base_lo
 lda dir_sign
 cmp #1
 beq dda_q1
 cmp #2
 beq dda_q2
 cmp #3
 beq dda_q3
 jmp dda_q0
dda_q0:
 lda mo_base_hi
 clc
 adc #(>wall_ids)-$3c+0
 sta map_ptr+1
 adc #8
 sta smooth_ptr+1
 ldx #0
dda_q0_begin:
 inx
 lda side_y+1
 cmp side_x+1
 bcc dda_q0_y
 bne dda_q0_x
 lda side_y
 cmp side_x
 bcc dda_q0_y
dda_q0_x:
 iny
dda_q0_xr:
 lda (map_ptr),y
 bne dda_q0_hit_x
 clc
 lda side_x
 adc delta_x
 sta side_x
 lda side_x+1
 adc delta_x+1
 sta side_x+1
 jmp dda_q0_begin
dda_q0_y:
 tya
 clc
 adc #32
 tay
 bcc dda_q0_yr
 inc map_ptr+1
 inc smooth_ptr+1
dda_q0_yr:
 lda (smooth_ptr),y
 bne dda_q0_hit_y
 clc
 lda side_y
 adc delta_y
 sta side_y
 lda side_y+1
 adc delta_y+1
 sta side_y+1
 jmp dda_q0_begin
dda_q0_hit_x:
 jmp dda_hit_x
dda_q0_hit_y:
 jmp dda_hit_y
dda_q1:
 lda mo_base_hi
 clc
 adc #(>wall_ids)-$3c+4
 sta map_ptr+1
 adc #4
 sta smooth_ptr+1
 ldx #0
dda_q1_begin:
 inx
 lda side_y+1
 cmp side_x+1
 bcc dda_q1_y
 bne dda_q1_x
 lda side_y
 cmp side_x
 bcc dda_q1_y
dda_q1_x:
 dey
dda_q1_xd:
 lda (map_ptr),y
 bne dda_q1_hit_x
 clc
 lda side_x
 adc delta_x
 sta side_x
 lda side_x+1
 adc delta_x+1
 sta side_x+1
 jmp dda_q1_begin
dda_q1_y:
 tya
 clc
 adc #32
 tay
 bcc dda_q1_yr
 inc map_ptr+1
 inc smooth_ptr+1
dda_q1_yr:
 lda (smooth_ptr),y
 bne dda_q1_hit_y
 clc
 lda side_y
 adc delta_y
 sta side_y
 lda side_y+1
 adc delta_y+1
 sta side_y+1
 jmp dda_q1_begin
dda_q1_hit_x:
 jmp dda_hit_x
dda_q1_hit_y:
 jmp dda_hit_y
dda_q2:
 lda mo_base_hi
 clc
 adc #(>wall_ids)-$3c+0
 sta map_ptr+1
 adc #12
 sta smooth_ptr+1
 ldx #0
dda_q2_begin:
 inx
 lda side_y+1
 cmp side_x+1
 bcc dda_q2_y
 bne dda_q2_x
 lda side_y
 cmp side_x
 bcc dda_q2_y
dda_q2_x:
 iny
dda_q2_xr:
 lda (map_ptr),y
 bne dda_q2_hit_x
 clc
 lda side_x
 adc delta_x
 sta side_x
 lda side_x+1
 adc delta_x+1
 sta side_x+1
 jmp dda_q2_begin
dda_q2_y:
 tya
 sec
 sbc #32
 tay
 bcs dda_q2_yr
 dec map_ptr+1
 dec smooth_ptr+1
dda_q2_yr:
 lda (smooth_ptr),y
 bne dda_q2_hit_y
 clc
 lda side_y
 adc delta_y
 sta side_y
 lda side_y+1
 adc delta_y+1
 sta side_y+1
 jmp dda_q2_begin
dda_q2_hit_x:
 jmp dda_hit_x
dda_q2_hit_y:
 jmp dda_hit_y
dda_q3:
 lda mo_base_hi
 clc
 adc #(>wall_ids)-$3c+4
 sta map_ptr+1
 adc #8
 sta smooth_ptr+1
 ldx #0
dda_q3_begin:
 inx
 lda side_y+1
 cmp side_x+1
 bcc dda_q3_y
 bne dda_q3_x
 lda side_y
 cmp side_x
 bcc dda_q3_y
dda_q3_x:
 dey
dda_q3_xd:
 lda (map_ptr),y
 bne dda_q3_hit_x
 clc
 lda side_x
 adc delta_x
 sta side_x
 lda side_x+1
 adc delta_x+1
 sta side_x+1
 jmp dda_q3_begin
dda_q3_y:
 tya
 sec
 sbc #32
 tay
 bcs dda_q3_yr
 dec map_ptr+1
 dec smooth_ptr+1
dda_q3_yr:
 lda (smooth_ptr),y
 bne dda_q3_hit_y
 clc
 lda side_y
 adc delta_y
 sta side_y
 lda side_y+1
 adc delta_y+1
 sta side_y+1
 jmp dda_q3_begin
dda_q3_hit_x:
 jmp dda_hit_x
dda_q3_hit_y:
 jmp dda_hit_y
dda_hit_x:
 sta hit_owner
 stx steps
 lda #0
 sta hit_side
 lda side_x
 ldx side_x+1
 jmp dda_hit_common
dda_hit_y:
 sta hit_owner
 stx steps
 lda #1
 sta hit_side
 lda side_y
 ldx side_y+1
dda_hit_common:
 sta hit_t
 stx hit_t+1
 ldx ray_index
 lda ray_cos_axis,x
 beq depth_multiply
 lda hit_t
 sta mul_r
 lda hit_t+1
 sta mul_r+1
 jmp ray_store
depth_multiply:
 lda ray_cos,x
 sta mul_b
 jsr mul16x8_shift8
ray_store:
 lda torch_casting
 beq torch_camera_ray
 jmp torch_store_hit
torch_camera_ray:
 lda ss_active
 beq rx_coarse_store
 jmp rx_store
rx_coarse_store:
 ldx ray_index
 lda mul_r
 sta depth_lo,x
 lda mul_r+1
 sta depth_hi,x
 lda steps
 sta ray_steps,x
 lda hit_owner
 sta lower_owner,x
 jsr layer_heights
fused_ray_done:
 lda ss_active
 beq ss_main_ray
 rts
ss_main_ray:
 inc ray_index
 inc ray_index
 lda ray_index
 cmp #2*RAY_END
 bne ray_next
raycast_done:
 rts

; Exact floor(unsigned16 * unsigned8 /256). Decimal mode is clear.
; Fixed 8 iterations; carry represents the 17th bit before right shift.
; Exact floor(u16*u8/256). Main-thread only. IRQ never calls this kernel
; or changes operands/ZP. Eight absolute-indexed operands patched atomically
; with respect to main execution; interrupt may occur between patches safely.
; quarter table Q(n)=floor(n*n/4), difference table D(n)=Q(n-255).
; Q(a+b)-D(a+255-b)=a*b. No signed/rounding approximation.
qs_carry=$6d
mul16x8_shift8:
 lda mul_b
 sta low_sum_lo+1
 sta low_sum_hi+1
 sta high_sum_lo+1
 sta high_sum_hi+1
 eor #$ff
 sta low_diff_lo+1
 sta low_diff_hi+1
 sta high_diff_lo+1
 sta high_diff_hi+1
 ldx mul_a
 sec
low_sum_lo:
 lda quarter_lo,x
low_diff_lo:
 sbc difference_lo,x
low_sum_hi:
 lda quarter_hi,x
low_diff_hi:
 sbc difference_hi,x
 sta qs_carry
 ldx mul_a+1
 beq smc_high_zero
 sec
high_sum_lo:
 lda quarter_lo,x
high_diff_lo:
 sbc difference_lo,x
 sta mul_r
high_sum_hi:
 lda quarter_hi,x
high_diff_hi:
 sbc difference_hi,x
 sta mul_r+1
 clc
 lda mul_r
 adc qs_carry
 sta mul_r
 bcc smc_done
 inc mul_r+1
smc_done:
 rts
smc_high_zero:
 lda qs_carry
 sta mul_r
 lda #0
 sta mul_r+1
 rts

dm_patch:
mo_prepare:
 lda pose_y+1
 lsr
 lsr
 lsr
 clc
 adc #$3c
 sta mo_base_hi
 lda pose_y+1
 asl
 asl
 asl
 asl
 asl
 ora pose_x+1
 sta mo_base_lo
mo_prepare_end:
 lda #0
 sta map_ptr
 sta smooth_ptr
 lda pose_x
 sta dm_x_low_sum_lo+1
 sta dm_x_low_sum_hi+1
 sta dm_x_high_sum_lo+1
 sta dm_x_high_sum_hi+1
 eor #$ff
 sta dm_x_low_diff_lo+1
 sta dm_x_low_diff_hi+1
 sta dm_x_high_diff_lo+1
 sta dm_x_high_diff_hi+1
 lda pose_y
 sta dm_y_low_sum_lo+1
 sta dm_y_low_sum_hi+1
 sta dm_y_high_sum_lo+1
 sta dm_y_high_sum_hi+1
 eor #$ff
 sta dm_y_low_diff_lo+1
 sta dm_y_low_diff_hi+1
 sta dm_y_high_diff_lo+1
 sta dm_y_high_diff_hi+1
 rts
dm_x:
 ldx delta_x
 sec
dm_x_low_sum_lo:
 lda quarter_lo,x
dm_x_low_diff_lo:
 sbc difference_lo,x
dm_x_low_sum_hi:
 lda quarter_hi,x
dm_x_low_diff_hi:
 sbc difference_hi,x
 sta qs_carry
 ldx delta_x+1
 cpx #1
 bne dm_x_high_other
 lda dir_sign
 and #1
 bne dm_x_one_negative
 lda delta_x
 sec
 sbc qs_carry
 sbc pose_x
 sta side_x
 lda #1
 sbc #0
 sta side_x+1
 rts
dm_x_one_negative:
 lda qs_carry
 clc
 adc pose_x
 sta side_x
 lda #0
 adc #0
 sta side_x+1
 rts
dm_x_high_other:
 cpx #$ff
 beq dm_x_parallel
 sec
dm_x_high_sum_lo:
 lda quarter_lo,x
dm_x_high_diff_lo:
 sbc difference_lo,x
 sta side_x
dm_x_high_sum_hi:
 lda quarter_hi,x
dm_x_high_diff_hi:
 sbc difference_hi,x
 sta side_x+1
 clc
 lda side_x
 adc qs_carry
 sta side_x
 bcc dm_x_finish_sign
 inc side_x+1
dm_x_finish_sign:
 lda dir_sign
 and #1
 bne dm_x_done
 sec
 lda delta_x
 sbc side_x
 sta side_x
 lda delta_x+1
 sbc side_x+1
 sta side_x+1
dm_x_done:
 rts
dm_x_parallel:
 lda #$ff
 sta side_x
 sta side_x+1
 rts
dm_y:
 ldx delta_y
 sec
dm_y_low_sum_lo:
 lda quarter_lo,x
dm_y_low_diff_lo:
 sbc difference_lo,x
dm_y_low_sum_hi:
 lda quarter_hi,x
dm_y_low_diff_hi:
 sbc difference_hi,x
 sta qs_carry
 ldx delta_y+1
 cpx #1
 bne dm_y_high_other
 lda dir_sign
 and #2
 bne dm_y_one_negative
 lda delta_y
 sec
 sbc qs_carry
 sbc pose_y
 sta side_y
 lda #1
 sbc #0
 sta side_y+1
 rts
dm_y_one_negative:
 lda qs_carry
 clc
 adc pose_y
 sta side_y
 lda #0
 adc #0
 sta side_y+1
 rts
dm_y_high_other:
 cpx #$ff
 beq dm_y_parallel
 sec
dm_y_high_sum_lo:
 lda quarter_lo,x
dm_y_high_diff_lo:
 sbc difference_lo,x
 sta side_y
dm_y_high_sum_hi:
 lda quarter_hi,x
dm_y_high_diff_hi:
 sbc difference_hi,x
 sta side_y+1
 clc
 lda side_y
 adc qs_carry
 sta side_y
 bcc dm_y_finish_sign
 inc side_y+1
dm_y_finish_sign:
 lda dir_sign
 and #2
 bne dm_y_done
 sec
 lda delta_y
 sbc side_y
 sta side_y
 lda delta_y+1
 sbc side_y+1
 sta side_y+1
dm_y_done:
 rts
dm_y_parallel:
 lda #$ff
 sta side_y
 sta side_y+1
 rts
class_ptr=$52
selected_class=$54
; Only height reconstruction. Geometric descriptors remain original duplicated40.
smooth_ids=$3700
smooth_q=$3750
smooth_ptr=$70
smooth_adj=$72
smooth_sum=$73
smooth_hi=$74



layer=$75
lower_top=$3000
lower_bottom=$3050
lower_owner=$30a0
lower_side=$30f0
upper_top=$3140
upper_bottom=$3190
upper_owner=$31e0
upper_side=$3230
saved_lower_depth=depth_lo
saved_lower_depth_hi=depth_hi
exit_depth=$3330
exit_depth_hi=$3380
upper_exit=$3600
edge_data=$3400
; Arrays 4 edges x2 endpoints x40 =320 bytes, plus two shade masks.
col=$76
rowtop=$77
rowcount=$78
rowoffset=$79
edge_index=$7a
shade_far=$7b
shade_near=$7c
scratch_byte=$7d
outptr=$7e
mask0=$80
mask1=$82
mask2=$84
mask3=$86
glyphindex=$88
edge_ptr=$89
edge_owner_ptr=$8b
edge_output_ptr=$8d
portal_inside=$90
exit_side=$91
exit_t=$92
mask4=$94
front_byte=$96
partial_row=$97

raycast_layers:
 jsr torch_cast
 jsr raycast_all
 lda #0
 rts
layer_heights:
 ldy depth_hi,x
 cpy #64
 bcs m8_layer_far
 lda hi_page,y
 sec
 sbc #(>fx_height_lo)-(>wall_top)
 sta class_ptr+1
 lda hi_nibble,y
 ldy depth_lo,x
 ora hi_low,y
 sta class_ptr
 jmp m8_layer_lookup
m8_layer_far:
 lda #$ff
 sta class_ptr
 lda #(>wall_top)+3
 sta class_ptr+1
m8_layer_lookup:
 ldy #0
 lda (class_ptr),y
 sec
 sbc #4
 bcs m8_top_ready
 lda #0
m8_top_ready:
 sta lower_top,x
 clc
 lda class_ptr+1
 adc #4
 sta class_ptr+1
 lda (class_ptr),y
 sec
 sbc #4
 cmp #201
 bcc m8_bottom_ready
 lda #200
m8_bottom_ready:
 sta lower_bottom,x
 lda hit_side
 sta lower_side,x
 rts
select_strips:
 jsr ss_mark
.if TORCH_MASK
 ldx #RAY_FIRST
 ldy #2*RAY_FIRST
.else
 lda lower_top
 sta edge_data
 lda lower_bottom
 sta edge_data+80
 lda lower_top+78
 sta edge_data+79
 lda lower_bottom+78
 sta edge_data+159
 ldx #0
 ldy #0
.endif
ep_pair_0_next:
 lda ss_flags,x
 beq ep_pair_0_average
 lda ss_flags+1,x
 bne ep_pair_0_advance
ep_pair_0_average:
 lda lower_top,y
 clc
 adc lower_top+2,y
 ror
 sta edge_data+40,x
 sta edge_data+1,x
 lda lower_bottom,y
 clc
 adc lower_bottom+2,y
 ror
 sta edge_data+120,x
 sta edge_data+81,x
ep_pair_0_advance:
 inx
 iny
 iny
 cpx #RAY_END-1
 bne ep_pair_0_next
select_strips_done:
 jmp fx_edges
candidate_x=$58
candidate_y=$5a
box_x0=$5c
box_x1=$5d
box_y0=$5e
box_y1=$5f
keys=$60
move_x=$61
move_y=$62
key_row=$67
collision_ptr=$68
input_override=$6a ; $ff normal input; 0..15 deterministic monitor tests
init_simulation:
.if AUTO_RUN != 0
 jsr nav_init
.endif
 lda #$ff
 sta input_override
 rts
simulation_tick:
 jsr read_input
input_sampled:
 lda keys
 and #4
 beq sim_not_left
 sec
 lda cam_angle
 sbc #2
 sta cam_angle
 lda cam_angle+1
 sbc #0
 and #1
 sta cam_angle+1
sim_not_left:
 lda keys
 and #8
 beq sim_not_right
 clc
 lda cam_angle
 adc #2
 sta cam_angle
 lda cam_angle+1
 adc #0
 and #1
 sta cam_angle+1
sim_not_right:
 lda keys
 and #3
 beq simulation_done
 cmp #3
 beq simulation_done
 ldy cam_angle
 lda cam_angle+1
 bne sim_direction_high
 lda movement_x,y
 sta move_x
 lda movement_y,y
 jmp sim_direction_done
sim_direction_high:
 lda movement_x+256,y
 sta move_x
 lda movement_y+256,y
sim_direction_done:
 sta move_y
 lda keys
 and #2
 beq sim_forward
 lda #0
 sec
 sbc move_x
 sta move_x
 lda #0
 sec
 sbc move_y
 sta move_y
sim_forward:
.if AUTO_RUN != 0
 jsr nav_scale_speed
.endif
 ldx #0
 lda move_x
 bpl sim_dx_positive
 dex
sim_dx_positive:
 clc
 adc cam_x
 sta candidate_x
 txa
 adc cam_x+1
 sta candidate_x+1
 lda cam_y
 sta candidate_y
 lda cam_y+1
 sta candidate_y+1
 jsr collision_check
 bcs sim_x_blocked
 lda candidate_x
 sta cam_x
 lda candidate_x+1
 sta cam_x+1
sim_x_blocked:
 lda cam_x
 sta candidate_x
 lda cam_x+1
 sta candidate_x+1
 ldx #0
 lda move_y
 bpl sim_dy_positive
 dex
sim_dy_positive:
 clc
 adc cam_y
 sta candidate_y
 txa
 adc cam_y+1
 sta candidate_y+1
 jsr collision_check
 bcs simulation_done
 lda candidate_y
 sta cam_y
 lda candidate_y+1
 sta cam_y+1
simulation_done:
 rts

read_input:
 lda input_override
 cmp #$ff
 beq input_normal
 sta keys
 rts
input_normal:
.if AUTO_RUN != 0
 jmp nav_input
.else
 ; Joystick port2 active-low directions, no fire action in v1.
 lda #0
 sta $dc02
 lda $dc00
 eor #$ff
 and #15
 sta keys
 lda #$ff
 sta $dc02
 ; Row1: W(bit1), A(bit2), S(bit5). Row2: D(bit2).
 lda #$fd
 sta $dc00
 lda $dc01
 sta key_row
 and #2
 bne input_not_w
 lda keys
 ora #1
 sta keys
input_not_w:
 lda key_row
 and #$20
 bne input_not_s
 lda keys
 ora #2
 sta keys
input_not_s:
 lda key_row
 and #4
 bne input_not_a
 lda keys
 ora #4
 sta keys
input_not_a:
 lda #$fb
 sta $dc00
 lda $dc01
 and #4
 bne input_not_d
 lda keys
 ora #8
 sta keys
input_not_d:
 lda #$ff
 sta $dc00
 rts
.endif

collision_check:
 sec
 lda candidate_x
 sbc #48
 lda candidate_x+1
 sbc #0
 cmp #32
 bcs collision_blocked
 sta box_x0
 clc
 lda candidate_x
 adc #48
 lda candidate_x+1
 adc #0
 cmp #32
 bcs collision_blocked
 sta box_x1
 sec
 lda candidate_y
 sbc #48
 lda candidate_y+1
 sbc #0
 cmp #32
 bcs collision_blocked
 sta box_y0
 clc
 lda candidate_y
 adc #48
 lda candidate_y+1
 adc #0
 cmp #32
 bcs collision_blocked
 sta box_y1
 .if AUTO_RUN != 0
nav_collision_rows:
 lda box_y0
 jsr collision_row
 bcs collision_blocked
 inc box_y0
 lda box_y0
 cmp box_y1
 bcc nav_collision_rows
 beq nav_collision_rows
 clc
 rts
 .else
 lda box_y0
 jsr collision_row
 bcs collision_blocked
 lda box_y1
 jsr collision_row
 rts
 .endif
collision_row:
 pha
 lsr
 lsr
 lsr
 clc
 adc #$3c
 sta collision_ptr+1
 pla
 asl
 asl
 asl
 asl
 asl
 sta collision_ptr
 .if AUTO_RUN != 0
 ldy box_x0
nav_collision_columns:
 lda (collision_ptr),y
 bne collision_blocked
 cpy box_x1
 beq nav_collision_clear
 iny
 bne nav_collision_columns
nav_collision_clear:
 clc
 rts
 .else
 ldy box_x0
 lda (collision_ptr),y
 bne collision_blocked
 ldy box_x1
 lda (collision_ptr),y
 bne collision_blocked
 clc
 rts
 .endif
collision_blocked:
 sec
 rts


; Isolated scratch, never used by IRQ. Cache is reset once per latched view.
fx_base=$b5
fx_delta=$b7
fx_sign=$b9
fx_h=$ba
fx_num=$bc
fx_den=$be
fx_rem=$c0
fx_plane=$c2
fx_index=$c3
fx_comp=$c4
fx_count=$c5
fx_col=$c6
fx_tmp=$c7
fx_near_depth=$3650
fx_near_depth_hi=$36a0
fx_near_plane=$3750
fx_exit_plane=$37a0
fx_cache_lo=$3800
fx_cache_hi=$3880

; A=hit/exit side, X=ray index; map_ptr refers to the entered cell.
fx_capture_plane:
 bne fx_capture_y
 lda dir_sign
 and #1
 sta fx_tmp
 lda map_ptr
 and #31
 clc
 adc fx_tmp
 rts
fx_capture_y:
 lda dir_sign
 and #2
 lsr
 sta fx_tmp
 lda map_ptr+1
 and #3
 asl
 asl
 asl
 sta fx_comp
 lda map_ptr
 lsr
 lsr
 lsr
 lsr
 lsr
 ora fx_comp
 clc
 adc fx_tmp
 ora #64
 rts

fx_edges:
 ldx #31
 lda #0
fx_clear_cache:
 sta fx_cache_hi,x
 sta fx_cache_hi+32,x
 sta fx_cache_hi+64,x
 sta fx_cache_hi+96,x
 dex
 bpl fx_clear_cache
 rts
fx_height:
 cmp #64
 bcc fx_height_index
 lda #63
 ldy #$ff
fx_height_index:
 ; A=clamped high depth0..63,Y=low depth. Preserve caller X exactly.
 stx fx_tmp
 tax
 lda hi_nibble,x
 ora hi_low,y
 sta class_ptr
 lda hi_page,x
 sta class_ptr+1
 ldx fx_tmp
 ldy #0
 lda (class_ptr),y
 sta fx_base
 lda class_ptr+1
 clc
 adc #4
 sta class_ptr+1
 lda (class_ptr),y
 sta fx_base+1
 lda ss_active
 beq rx_height_regular
 sec
 lda fx_base
 sbc fx_delta
 sta fx_h
 lda fx_base+1
 sbc fx_delta+1
 bcc rx_height_regular
 cmp #13
 bcc rx_height_regular
rx_height_clipped:
 lda fx_base
 sta fx_h
 lda fx_base+1
 sta fx_h+1
 rts
rx_height_regular:
 ; Direction LUT rays are angle-quantized, not exactly at the ideal byte centre.
 ; Transfer h to that centre with the plane slope before evaluating endpoints.
 lda fx_delta
 sta mul_a
 pha
 lda fx_delta+1
 sta mul_a+1
 pha
 jsr ss_center_magnitude
 sta mul_b
 jsr mul16x8_shift8
 lda mul_r
 sta fx_delta
 lda mul_r+1
 sta fx_delta+1
 jsr ss_center_signed
 eor #$80
 jsr fx_offset
 lda fx_h
 sta fx_base
 lda fx_h+1
 sta fx_base+1
 pla
 sta fx_delta+1
 pla
 sta fx_delta
 rts

; A bit7 chooses subtraction. Saturate at0; largest sum <24576.
fx_offset:
 bmi fx_subtract
 clc
 lda fx_base
 adc fx_delta
 sta fx_h
 lda fx_base+1
 adc fx_delta+1
 sta fx_h+1
 rts
fx_subtract:
 sec
 lda fx_base
 sbc fx_delta
 sta fx_h
 lda fx_base+1
 sbc fx_delta+1
 sta fx_h+1
 bcs fx_offset_done
 lda #0
 sta fx_h
 sta fx_h+1
fx_offset_done:
 rts

pf_project_floor:
 ldy fx_h+1
 cpy #13
 bcs pf_floor_clipped
 lda hi_nibble,y
 ldy fx_h
 ora hi_low,y
 lsr
 adc #VIEW_HORIZON
 cmp #201
 bcs pf_floor_clipped
 tax
pf_top:
 ldy fx_h+1
 cpy #5
 bcs pf_top_clipped
 lda #VIEW_HORIZON
 sec
 sbc pf_top_page,y
 bcc pf_top_clipped
 ldy fx_h
 sbc pf_top_low,y
 bcc pf_top_clipped
 rts
pf_top_clipped:
 lda #0
 rts
pf_floor_clipped:
 ldx #200
 lda #0
 rts
pf_project_front:
 lda fx_h+1
 cmp #9
 bcs pf_front_clipped
 asl
 asl
 asl
 asl
 sta fx_num
 lda fx_h
 lsr
 lsr
 lsr
 lsr
 ora fx_num
 sta fx_num
 lsr
 sta fx_tmp
 lda fx_h
 and #31
 sta fx_num+1
 lda #16
 cmp fx_num+1
 lda #72
 sbc fx_tmp
 tax
 jmp pf_top
pf_front_clipped:
 ldx #0
 lda #0
 rts
; Q11.5 half-column delta cached by world plane, only at ownership boundaries.
; The divide is outside DDA/compositor. 16 unsigned restoring steps, no SMC.
fx_slope:
 sta fx_plane
 tay
 lda fx_cache_hi,y
 bmi fx_slope_cached
 lda #0
 sta fx_sign
 lda fx_plane
 and #63
 sta fx_comp
 lda fx_plane
 and #64
 bne fx_slope_y
 lda #0
 sec
 sbc pose_x
 sta fx_den
 lda fx_comp
 sbc pose_x+1
 sta fx_den+1
 ldy pose_angle
 lda pose_angle+1
 bne fx_cos_high
 lda fx_cos,y
 jmp fx_component
fx_cos_high:
 lda fx_cos+256,y
 jmp fx_component
fx_slope_y:
 lda #0
 sec
 sbc pose_y
 sta fx_den
 lda fx_comp
 sbc pose_y+1
 sta fx_den+1
 ldy pose_angle
 lda pose_angle+1
 bne fx_sin_high
 lda fx_negsin,y
 jmp fx_component
fx_sin_high:
 lda fx_negsin+256,y
fx_component:
 bpl fx_component_positive
 eor #$ff
 clc
 adc #1
 pha
 lda #$80
 sta fx_sign
 pla
fx_component_positive:
 asl
 sta fx_num+1
 lda #0
 sta fx_num
 lda fx_den+1
 bpl fx_den_positive
 lda fx_sign
 eor #$80
 sta fx_sign
 lda #0
 sec
 sbc fx_den
 sta fx_den
 lda #0
 sbc fx_den+1
 sta fx_den+1
fx_den_positive:
 lda fx_den
 ora fx_den+1
 bne fx_divide
 sta fx_num
 sta fx_num+1
 jmp fx_save_slope
fx_divide:
 lda #0
 sta fx_rem+1
 lda fx_num+1
 ldx fx_den+1
 bne fx_divide_byte
 cmp fx_den
 bcs fx_divide_word
fx_divide_byte:
 sta fx_rem
 lda #0
 sta fx_num+1
 ldx #8
 bne fx_divide_bit
fx_divide_word:
 lda #0
 sta fx_rem
 ldx #16
fx_divide_bit:
 asl fx_num
 rol fx_num+1
 rol fx_rem
 rol fx_rem+1
 lda fx_rem+1
 cmp fx_den+1
 bcc fx_divide_next
 bne fx_divide_sub
 lda fx_rem
 cmp fx_den
 bcc fx_divide_next
fx_divide_sub:
 sec
 lda fx_rem
 sbc fx_den
 sta fx_rem
 lda fx_rem+1
 sbc fx_den+1
 sta fx_rem+1
 inc fx_num
fx_divide_next:
 dex
 bne fx_divide_bit
 lda fx_num+1
 cmp #16
 bcc fx_save_slope
 lda #15
 sta fx_num+1
 lda #$ff
 sta fx_num
fx_save_slope:
 ldy fx_plane
 lda fx_num
 sta fx_cache_lo,y
 lda fx_sign
 lsr
 ora fx_num+1
 ora #$80
 sta fx_cache_hi,y
fx_slope_cached:
 and #15
 sta fx_delta+1
 lda fx_cache_lo,y
 sta fx_delta
 lda fx_cache_hi,y
 and #$40
 asl
 sta fx_sign
 rts

ss_active=$c8
ss_pixel=$c9
ss_sub=$ca
ss_saved_index=$cb
ss_flags=$2f00
ss_save=$2f30
ss_top=$2f70
ss_bottom=$2f74
ss_near_top=$2f78
ss_near_bottom=$2f7c
ss_near_exit=$2f80
ss_far_shade=$2f84
ss_near_shade=$2f85
ss_refined_count=$2f90
ss_steps_lo=$2f91
ss_steps_hi=$2f92
ss_rays=$2f93

sr_hits=$2f94
ss_mark:
 lda #0
 sta ss_active
 sta ss_refined_count
 sta ss_steps_lo
 sta ss_steps_hi
 sta ss_rays
 sta sr_hits
.if TORCH_MASK
 sta ss_flags+IRIS_FIRST-1
 sta ss_flags+IRIS_END
.endif
 ldx #2*IRIS_FIRST
 ldy #IRIS_FIRST
ss_mark_column:
 lda #0
 sta ss_flags,y
 lda lower_owner,x
.if !TORCH_MASK
 cpx #0
 beq ss_mark_right
.endif
 cmp lower_owner-2,x
 bne ss_mark_yes
.if !TORCH_MASK
 cpx #78
 beq ss_mark_next
ss_mark_right:
.endif
 cmp lower_owner+2,x
 beq ss_mark_next
ss_mark_yes:
 lda #1
 sta ss_flags,y
 inc ss_refined_count
ss_mark_next:
 inx
 inx
 iny
 cpy #IRIS_END
 bne ss_mark_column
 rts

ss_center_magnitude:
 lda ss_active
 beq ss_old_magnitude
 ldy ss_pixel
 lda ss_center_mag,y
 rts
ss_old_magnitude:
 ldy fx_col
 lda fx_center_mag,y
 rts
ss_center_signed:
 lda ss_active
 beq ss_old_sign
 ldy ss_pixel
 lda fx_sign
 eor ss_center_sign,y
 rts
ss_old_sign:
 ldy fx_col
 lda fx_sign
 eor fx_center_sign,y
 rts

ss_refine:
 lda col
 asl
 sta ss_saved_index
 sta ray_index
 lda #1
 sta ss_active
 lda #0
 sta ss_sub
 sta ss_far_shade
 sta ss_near_shade
ss_sample:
 lda col
 asl
 asl
 clc
 adc ss_sub
 sta ss_pixel
 tay
 ldx ray_index
 ; Adjacent subpixels may have exactly the same quantized direction. Reuse
 ; that SAME-view geometric result; still project/sample each pixel separately.
 lda ss_offset_lo,y
 cmp ray_offset_lo,x
 bne ss_cast_sample
 lda ss_offset_hi,y
 cmp ray_offset_hi,x
 beq ss_reuse_sample
ss_cast_sample:
 inc ss_rays
 ldx ss_saved_index
 lda ss_offset_lo,y
 cmp ray_offset_lo,x
 bne sr_cast_new
 lda ss_offset_hi,y
 cmp ray_offset_hi,x
 bne sr_cast_new
 stx ray_index
 lda ray_steps,x
 sta steps
 inc sr_hits
 jmp sr_accumulate_steps
sr_cast_new:
 inx
 stx ray_index
 lda ss_offset_lo,y
 sta ray_offset_lo,x
 lda ss_offset_hi,y
 sta ray_offset_hi,x
 lda ss_cos,y
 sta ray_cos,x
 lda ss_cos_axis,y
 sta ray_cos_axis,x
 jsr ray_next
sr_accumulate_steps:
 lda steps
 clc
 adc ss_steps_lo
 sta ss_steps_lo
 bcc ss_steps_done
 inc ss_steps_hi
ss_steps_done:
ss_reuse_sample:
 ldx ray_index
 lda lower_owner,x
 tay
 asl ss_far_shade
 asl ss_far_shade
 cmp m8_previous_owner
 beq m8_fine_same_owner
 sta m8_previous_owner
 bne m8_fine_pattern_ready
m8_fine_same_owner:
 lda lower_side,x
 eor #3
 ora ss_far_shade
 sta ss_far_shade
m8_fine_pattern_ready:
 lda fx_wall_plane,y
 jsr fx_slope
 ldx ray_index
 lda saved_lower_depth_hi,x
 ldy saved_lower_depth,x
 jsr fx_height
 jsr pf_project_floor
 ldy ss_sub
 sta ss_top,y
 txa
 sta ss_bottom,y
 inc ss_sub
 lda ss_sub
 cmp #4
 bne ss_sample
 lda #0
 sta ss_active
 rts
ss_compose:
 ldx #3
ss_copy_0:
 lda ss_top,x
 sta top_samples,x
 lda ss_bottom,x
 sta bottom_samples,x
 dex
 bpl ss_copy_0
 lda ss_far_shade
 jsr m8_wall_pattern
 jmp ss_draw_band
ss_draw_band:
 lda top_samples
 ldx #1
ss_top_min_loop:
 cmp top_samples,x
 bcc ss_top_min_next
 lda top_samples,x
ss_top_min_next:
 inx
 cpx #4
 bne ss_top_min_loop
 lsr
 lsr
 lsr
 sta band_row
 lda top_samples
 ldx #1
ss_top_max_loop:
 cmp top_samples,x
 bcs ss_top_max_next
 lda top_samples,x
ss_top_max_next:
 inx
 cpx #4
 bne ss_top_max_loop
 cmp #0
 beq +
 clc
 adc #8
+
 lsr
 lsr
 lsr
 sta band_top_end
 lda bottom_samples
 ldx #1
ss_bottom_min_loop:
 cmp bottom_samples,x
 bcc ss_bottom_min_next
 lda bottom_samples,x
ss_bottom_min_next:
 inx
 cpx #4
 bne ss_bottom_min_loop
 cmp #200
 beq +
 sec
 sbc #1
+
 lsr
 lsr
 lsr
 sta band_bottom_start
 lda bottom_samples
 ldx #1
ss_bottom_max_loop:
 cmp bottom_samples,x
 bcs ss_bottom_max_next
 lda bottom_samples,x
ss_bottom_max_next:
 inx
 cpx #4
 bne ss_bottom_max_loop
 clc
 adc #7
 lsr
 lsr
 lsr
 sta band_last
 jsr ef_clear_gaps
 jmp band_next_row

; Fine samples: direct final geometry only, no coarse-height projection.
rx_store:
 ldx ray_index
 lda mul_r
 sta saved_lower_depth,x
 lda mul_r+1
 sta saved_lower_depth_hi,x
 lda hit_owner
 sta lower_owner,x
 lda hit_side
 sta lower_side,x
 rts
; Guided full-world curved itinerary, foreground only. Heading is NOT cardinal.
; Eighth-yaw velocity ramps by 1/8 yaw unit per logical tick; maximum 1 yaw/tick.
; Hold counter retained as diagnostic steering state, not a route selector.
; Tight bends advance a subunit Q8 step every fourth logical tick, not frame.
; Original axis-separated collision routine still decides actual displacement.
.if AUTO_RUN != 0
nav_previous=$d3
nav_target=$d4
nav_goal_lo=$d5
nav_goal_hi=$d6
nav_rng=$d7
nav_dir=$d9
nav_diff=$da
nav_visits=$db
nav_velocity=$dd
nav_fraction=$de
nav_slow=$df
nav_dx=$e0
nav_dy=$e2
nav_signs=$e4
nav_den=$e5
nav_rem=$e6
nav_ratio=$e7
nav_tmp=$e8
nav_negative=$e9

nav_node: .byte 0
nav_hold: .byte 0
nav_move_phase: .byte 0

nav_init:
 lda #0
 sta nav_node
 lda #$ff
 sta nav_previous
 sta nav_target
 lda #<3073
 sta nav_rng
 lda #>3073
 sta nav_rng+1
 lda #0
 sta nav_goal_lo
 sta nav_goal_hi
 sta nav_visits
 sta nav_visits+1
 sta nav_velocity
 sta nav_fraction
 sta nav_slow
 sta nav_hold
 sta nav_move_phase
 rts

nav_input:
 ldx nav_target
 cpx #$ff
 beq nav_choose
 jsr nav_difference
 lda nav_dx+1
 ora nav_dy+1
 bne nav_heading
 lda nav_dx
 cmp #64
 bcs nav_heading
 lda nav_dy
 cmp #64
 bcs nav_heading
 lda nav_node
 sta nav_previous
 stx nav_node
 inc nav_visits
 bne nav_choose
 inc nav_visits+1
nav_choose:
 ; Closure returns to node 0 without resetting the camera.
 lda nav_node
 clc
 adc #1
 cmp #ROUTE_LENGTH
 bcc nav_accept
 lda #0
nav_accept:
 sta nav_target
 tax
 jsr nav_difference

nav_heading:
 lda nav_dx+1
 ora nav_dy+1
 beq nav_normalized
 lsr nav_dx+1
 ror nav_dx
 lsr nav_dy+1
 ror nav_dy
 jmp nav_heading
nav_normalized:
 lda nav_dx
 cmp nav_dy
 bcc nav_y_major
 beq nav_equal
 lda nav_signs
 ora #4
 sta nav_signs
 lda nav_dx
 sta nav_den
 lda nav_dy
 jmp nav_ratio_begin
nav_y_major:
 lda nav_dy
 sta nav_den
 lda nav_dx
nav_ratio_begin:
 sta nav_rem
 lda #0
 sta nav_ratio
 ldx #7
nav_ratio_bit:
 asl nav_rem
 bcs nav_ratio_subtract
 lda nav_rem
 cmp nav_den
 bcc nav_ratio_keep
nav_ratio_subtract:
 lda nav_rem
 sec
 sbc nav_den
 sta nav_rem
 sec
nav_ratio_keep:
 rol nav_ratio
 dex
 bne nav_ratio_bit
 ldx nav_ratio
 lda nav_atan,x
 jmp nav_octant
nav_equal:
 lda #64
nav_octant:
 sta nav_goal_lo
 lda nav_signs
 and #4
 beq nav_reflect_y
 lda #128
 sec
 sbc nav_goal_lo
 sta nav_goal_lo
nav_reflect_y:
 lda #0
 sta nav_goal_hi
 lda nav_signs
 and #2
 beq nav_reflect_x
 lda #0
 sec
 sbc nav_goal_lo
 sta nav_goal_lo
 lda #1
 sbc #0
 sta nav_goal_hi
nav_reflect_x:
 lda nav_signs
 and #1
 beq nav_steer
 lda #0
 sec
 sbc nav_goal_lo
 sta nav_goal_lo
 lda #0
 sbc nav_goal_hi
 and #1
 sta nav_goal_hi

nav_steer:
 lda #0
 sta nav_negative
 sec
 lda nav_goal_lo
 sbc cam_angle
 sta nav_diff
 lda nav_goal_hi
 sbc cam_angle+1
 and #1
 beq nav_positive_error
 dec nav_negative
 lda #0
 sec
 sbc nav_diff
 bne nav_abs_error
 lda #255 ; -256: saturate absolute magnitude for speed/turn clamps only
 bne nav_abs_error
nav_positive_error:
 lda nav_diff
nav_abs_error:
 ; Reload hold during a turn; count down only after yaw error is small.
 cmp #17
 bcc nav_hold_count
 ldx #150
 stx nav_hold
 jmp nav_hold_ready
nav_hold_count:
 ldx nav_hold
 beq nav_hold_ready
 dec nav_hold
nav_hold_ready:
 ; Earlier braking preserves safe radius with gentler angular motion.
 ; Hysteresis for translation speed: brake at 9/17, release at 6/12.
 ; Do not alternate speed at a quantized heading threshold.
 ldx nav_slow
 cpx #2
 bne nav_speed_normal
 cmp #13
 bcs nav_speed_chosen
 ldx #1
 cmp #7
 bcs nav_speed_chosen
 ldx #0
 beq nav_speed_chosen
nav_speed_normal:
 cmp #17
 bcc nav_speed_lower
 ldx #2
 bne nav_speed_chosen
nav_speed_lower:
 cpx #1
 bne nav_speed_fast
 cmp #7
 bcs nav_speed_chosen
 ldx #0
 beq nav_speed_chosen
nav_speed_fast:
 cmp #9
 bcc nav_speed_chosen
 ldx #1
nav_speed_chosen:
 stx nav_slow
 ; Ignore +/-2 integer yaw units of atan/coordinate rounding noise.
 ; Keep bounded angular acceleration; never snap the actual camera angle.
 sec
 sbc #2
 bcs nav_deadband_done
 lda #0
nav_deadband_done:
 cmp #9
 bcc nav_desired_magnitude
 lda #8
nav_desired_magnitude:
 ldx nav_negative
 beq nav_desired_signed
 eor #$ff
 clc
 adc #1
nav_desired_signed:
 eor #$80
 sta nav_tmp
 lda nav_velocity
 eor #$80
 cmp nav_tmp
 beq nav_integrate
 bcc nav_accelerate
 dec nav_velocity
 jmp nav_integrate
nav_accelerate:
 inc nav_velocity
nav_integrate:
 lda nav_velocity
 clc
 adc nav_fraction
 sta nav_tmp
 and #7
 sta nav_fraction
 lda nav_tmp
 cmp #$80
 ror
 cmp #$80
 ror
 cmp #$80
 ror
 ldx #0
 cmp #$80
 bcc nav_positive_turn
 dex
nav_positive_turn:
 clc
 adc cam_angle
 sta cam_angle
 txa
 adc cam_angle+1
 and #1
 sta cam_angle+1
 lda nav_move_phase
 clc
 adc #1
 and #3
 sta nav_move_phase
 ldx nav_slow
 cpx #2
 bne nav_move_forward
 cmp #0
 beq nav_move_forward
 lda #0
 sta keys
 rts
nav_move_forward:
 lda #1
 sta keys
 rts

; X remains the target node. Signed differences fit within +/-8191 Q8 units.
nav_difference:
 lda #0
 sta nav_signs
 sec
 lda nav_xlo,x
 sbc cam_x
 sta nav_dx
 lda nav_xhi,x
 sbc cam_x+1
 sta nav_dx+1
 bpl nav_dx_ready
 inc nav_signs
 sec
 lda #0
 sbc nav_dx
 sta nav_dx
 lda #0
 sbc nav_dx+1
 sta nav_dx+1
nav_dx_ready:
 sec
 lda nav_ylo,x
 sbc cam_y
 sta nav_dy
 lda nav_yhi,x
 sbc cam_y+1
 sta nav_dy+1
 bpl nav_difference_done
 inc nav_signs
 inc nav_signs
 sec
 lda #0
 sbc nav_dy
 sta nav_dy
 lda #0
 sbc nav_dy+1
 sta nav_dy+1
nav_difference_done:
 rts

nav_scale_speed:
 ldx nav_slow
 beq nav_scale_done
nav_scale_loop:
 lda move_x
 bpl nav_scale_x_positive
 clc
 adc #1 ; signed half, truncate toward zero
nav_scale_x_positive:
 cmp #$80
 ror
 sta move_x
 lda move_y
 bpl nav_scale_y_positive
 clc
 adc #1
nav_scale_y_positive:
 cmp #$80
 ror
 sta move_y
 dex
 bne nav_scale_loop
nav_scale_done:
 rts
.endif

; The template draws one opaque band per column into alternating VIC buffers.
; Record only complete rows of wall and floor. Edges are repainted.
; The low-code renderer owns this zero page. The IRQ reads no span state.
m8_wall_slot = $d2

m8_fill_bank:
 .byte 0,25
m8_bitmap_bank:
 .byte 0,$80
m8_slot_bank:
 .byte IRIS_FIRST,40+IRIS_FIRST

m8_init_spans:
 ; Make the copied mask clamp signed, like mi_clamp9 in the ROM table.
 lda #0
 ldx #127
m8_init_signed_clamp:
 sta clamp8+128,x
 dex
 bpl m8_init_signed_clamp
 ldx #79
m8_init_span_loop:
 sta m8_wall_shade,x
 sta m8_ceiling_end,x
 sta torch_wall_cache,x
 lda #25
 sta m8_floor_first,x
 lda #0
 dex
 bpl m8_init_span_loop
 lda #0
 sta torch_casting
 rts

; Both vertical edges are level and exactly on character rows.
; No edge samples or masks are needed for this column.
m8_draw_aligned:
 ; A cached opaque band covering all 25 rows owns every pixel in the strip.
 ; If its ink also matches, the two patterns and all pixels are already valid.
 lda band_tl
 bne m8_draw_aligned_emit
 lda band_bl
 cmp #200
 bne m8_draw_aligned_emit
 ldx m8_wall_slot
 lda m8_wall_shade,x
 cmp m8_wall_key
 bne m8_draw_aligned_emit
 lda m8_wall_first,x
 bne m8_draw_aligned_emit
 lda m8_wall_end,x
 cmp #25
 bne m8_draw_aligned_emit
 rts
m8_draw_aligned_emit:
 lda band_tl
 lsr
 lsr
 lsr
 sta band_row
 sta band_top_end
 lda band_bl
 lsr
 lsr
 lsr
 sta band_bottom_start
 sta band_last
 jsr ef_clear_gaps
 jmp band_next_row

m8_fill_wall:
 ldx m8_wall_slot
 lda m8_wall_shade,x
 cmp m8_wall_key
 bne m8_fill_wall_run
 lda m8_wall_first,x
 cmp band_bottom_start
 bcs m8_fill_wall_run
 lda m8_wall_end,x
 cmp band_row
 bcc m8_fill_wall_run
 beq m8_fill_wall_run

 ; The previous solid rows overlap this run. Draw only the prefix and suffix
 ; outside the overlap. Ceiling and floor only clear outside the new run.
 lda m8_wall_first,x
 sec
 sbc band_row
 bcc m8_fill_wall_suffix
 beq m8_fill_wall_suffix
 sta band_count
 jsr fill_rows
 ldx m8_wall_slot
m8_fill_wall_suffix:
 lda m8_wall_end,x
 cmp band_bottom_start
 bcs m8_wall_done
 sta band_row
m8_fill_wall_run:
 lda band_bottom_start
 sec
 sbc band_row
 sta band_count
 jmp fill_rows
m8_wall_done:
 rts

m8_record_wall:
 ldx m8_wall_slot
 lda band_last
 sta m8_floor_first,x
 lda band_top_end
 sta m8_wall_first,x
 cmp band_bottom_start
 bcs m8_invalidate_wall
 lda band_bottom_start
 sta m8_wall_end,x
 lda m8_wall_key
 sta m8_wall_shade,x
 rts
m8_invalidate_wall:
 lda #0
 sta m8_wall_shade,x
 rts

; The edge rows are excluded from the solid-span cache. Clear the first
; and last visible scanline inside each wall sample after drawing the band.
; The torch uses these scratch bytes only after bitmap composition.
m8_outline_first_y = $f8
m8_outline_end_y = $f9

m8_outline_column:
 lda iris_row_first
 cmp band_top_end
 bcs m8_outline_floor
 lda top_samples
 cmp top_samples+1
 bne m8_outline_top_samples
 cmp top_samples+2
 bne m8_outline_top_samples
 cmp top_samples+3
 bne m8_outline_top_samples
 jsr m8_outline_blank
 jmp m8_outline_floor
m8_outline_top_samples:
 ldx #0
m8_outline_top_next:
 lda top_samples,x
 beq m8_outline_top_skip
 jsr m8_outline_top_pixel
m8_outline_top_skip:
 inx
 cpx #4
 bne m8_outline_top_next
m8_outline_floor:
 lda band_bottom_start
 cmp iris_row_end
 bcs m8_outline_done
 lda bottom_samples
 cmp bottom_samples+1
 bne m8_outline_floor_samples
 cmp bottom_samples+2
 bne m8_outline_floor_samples
 cmp bottom_samples+3
 bne m8_outline_floor_samples
 sec
 sbc #1
 jmp m8_outline_blank
m8_outline_floor_samples:
 ; Adjacent identical projections can paint both outline pixels together.
 lda bottom_samples+3
 ldx #5
 cmp bottom_samples+2
 beq m8_outline_right
 ldx #3
 jsr m8_outline_floor_pixel
 lda bottom_samples+2
 ldx #2
m8_outline_right:
 jsr m8_outline_floor_pixel
 lda bottom_samples+1
 ldx #4
 cmp bottom_samples
 beq m8_outline_floor_pixel
 ldx #1
 jsr m8_outline_floor_pixel
 lda bottom_samples
 ldx #0
m8_outline_floor_pixel:
 cmp #200
 beq m8_outline_done
 sec
 sbc #1
 cmp m8_outline_end_y
 bcs m8_outline_done
 bcc m8_outline_pixel
m8_outline_top_pixel:
 cmp m8_outline_first_y
 bcc m8_outline_done
m8_outline_pixel:
 .m8_outline_address
 lda (outptr),y
 and m8_outline_keep,x
 sta (outptr),y
m8_outline_done:
 rts

m8_outline_blank:
 .m8_outline_address
 lda #0
 sta (outptr),y
 rts

m8_outline_address .macro
 tay
 lda m8_outline_address_lo,y
 clc
 adc ef_col_low
 sta outptr
 lda m8_outline_address_hi,y
 adc ef_col_hi
 sta outptr+1
 ldy #0
 .endmacro

; Four individual multicolor pairs followed by the two half-byte masks.
m8_outline_keep:
 .byte $3f,$cf,$f3,$fc,$0f,$f0

VIEW_HORIZON = 100

pf_top_low:
 .byte $00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
 .byte $04,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$06,$06,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$06,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
 .byte $07,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$09,$09,$09,$09,$09
 .byte $09,$09,$09,$09,$09,$09,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a
 .byte $0a,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0c,$0c,$0c,$0c,$0c
 .byte $0c,$0c,$0c,$0c,$0c,$0c,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d
 .byte $0d,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0f,$0f,$0f,$0f,$0f
 .byte $0f,$0f,$0f,$0f,$0f,$0f,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10
 .byte $10,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$12,$12,$12,$12,$12
 .byte $12,$12,$12,$12,$12,$12,$13,$13,$13,$13,$13,$13,$13,$13,$13,$13
 .byte $13,$14,$14,$14,$14,$14,$14,$14,$14,$14,$14,$15,$15,$15,$15,$15
 .byte $15,$15,$15,$15,$15,$15,$16,$16,$16,$16,$16,$16,$16,$16,$16,$16
 .byte $16,$17,$17,$17,$17,$17,$17,$17,$17,$17,$17,$18,$18,$18,$18,$18
pf_top_page:
 .byte $00,$18,$30,$48,$60

; Two-bit multicolor checkerboard. Each phase lasts two scanlines,
; making 2x2 physical squares. Wall ink 3 is fixed dark grey.
CHECKER_A = $44
CHECKER_B = $11
m8_second_shade = $fb
m8_wall_key = $fc
m8_saved_second = $fd
m8_wall_base = $fe
m8_previous_owner = $ff

m8_wall_pattern:
 ; Each two-bit pair is a solid wall, checkerboard wall, or black corner.
 sta m8_wall_key
 and #$aa
 sta m8_wall_base
 lda m8_wall_key
 and #CHECKER_A
 ora m8_wall_base
 sta band_shade
 lda m8_wall_key
 and #CHECKER_B
 ora m8_wall_base
 sta m8_second_shade
 rts

m8_edge_phase:
 .byte CHECKER_A,CHECKER_A,CHECKER_B,CHECKER_B,CHECKER_A,CHECKER_A,CHECKER_B,CHECKER_B

torch_patch_starts: .byte 0,80
torch_patch_end: .byte 0,80
torch_patch_limits: .byte 80,160
torch_patch_lo: .fill 160,0
torch_patch_hi: .fill 160,0
torch_patch_line0: .fill 160,0
torch_patch_line1: .fill 160,0
torch_patch_line2: .fill 160,0
torch_patch_line3: .fill 160,0

.if TORCH_MASK
IRIS_FIRST_UNPAIRED = 45
IRIS_PATTERNS = 101
iris_first_row:
 .byte $08,$06,$05,$03,$03,$02,$01,$01,$01,$00,$00,$00,$00,$00,$00,$00
 .byte $01,$01,$02,$02,$03,$04,$06,$08
iris_end_row:
 .byte $11,$13,$14,$15,$16,$17,$17,$18,$18,$18,$19,$19,$19,$19,$18,$18
 .byte $18,$18,$17,$16,$16,$14,$13,$11
iris_inner_end_row:
 .byte $00,$00,$00,$11,$12,$13,$14,$15,$15,$16,$16,$16,$16,$16,$16,$15
 .byte $15,$14,$14,$13,$11,$0f,$00,$00
iris_column_lo:
 .byte <(iris_column_data+0),<(iris_column_data+25),<(iris_column_data+50),<(iris_column_data+75),<(iris_column_data+100),<(iris_column_data+125),<(iris_column_data+150),<(iris_column_data+175),<(iris_column_data+200),<(iris_column_data+225),<(iris_column_data+250),<(iris_column_data+275),<(iris_column_data+300),<(iris_column_data+325),<(iris_column_data+350),<(iris_column_data+375),<(iris_column_data+400),<(iris_column_data+425),<(iris_column_data+450),<(iris_column_data+475),<(iris_column_data+500),<(iris_column_data+525),<(iris_column_data+550),<(iris_column_data+575)
iris_column_hi:
 .byte >(iris_column_data+0),>(iris_column_data+25),>(iris_column_data+50),>(iris_column_data+75),>(iris_column_data+100),>(iris_column_data+125),>(iris_column_data+150),>(iris_column_data+175),>(iris_column_data+200),>(iris_column_data+225),>(iris_column_data+250),>(iris_column_data+275),>(iris_column_data+300),>(iris_column_data+325),>(iris_column_data+350),>(iris_column_data+375),>(iris_column_data+400),>(iris_column_data+425),>(iris_column_data+450),>(iris_column_data+475),>(iris_column_data+500),>(iris_column_data+525),>(iris_column_data+550),>(iris_column_data+575)
iris_column_data:
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$02,$03,$04,$05,$05,$05,$2d,$03
 .byte $2e,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$02
 .byte $2f,$05,$06,$06,$06,$06,$06,$06,$07,$08,$09,$0a,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$04,$30,$06,$0b,$0c,$0d,$0d,$0d,$0d
 .byte $0d,$31,$0b,$06,$08,$32,$01,$01,$01,$01,$01,$01,$01,$01,$33,$34
 .byte $0e,$0b,$0c,$35,$00,$00,$00,$00,$00,$00,$00,$00,$0d,$0f,$36,$09
 .byte $01,$01,$01,$01,$01,$01,$01,$04,$0e,$0b,$10,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$11,$37,$36,$09,$01,$01,$01,$01,$01,$38
 .byte $39,$0b,$10,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $3a,$0f,$3b,$3c,$01,$01,$01,$02,$12,$13,$3d,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$11,$14,$15,$01,$01,$01
 .byte $38,$3e,$3f,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$40,$16,$17,$01,$01,$18,$41,$19,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$3a,$14,$42
 .byte $01,$43,$1a,$0b,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$44,$15,$01,$1b,$45,$0b,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $1c,$3b,$46,$1b,$47,$48,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$1c,$16,$17,$1b,$47,$48,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$1c,$16,$17,$1b,$1a,$0b,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$1c,$49,$4a,$1b,$4b
 .byte $0b,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$4c,$15,$01,$4d,$18,$4e,$4f,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$50,$51,$1d,$01
 .byte $01,$52,$53,$1e,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$1c,$54,$17,$01,$01,$55,$56,$4e,$1f,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$50,$51,$57
 .byte $58,$01,$01,$01,$20,$4b,$59,$5a,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$21,$22,$5b,$01,$01,$01,$01,$4d,$18,$5c
 .byte $5d,$1f,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$21,$22
 .byte $23,$01,$01,$01,$01,$01,$01,$24,$18,$5e,$25,$26,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$27,$5f,$22,$60,$58,$01,$01,$01,$01,$01,$01
 .byte $01,$24,$52,$28,$61,$25,$26,$1f,$00,$00,$00,$00,$26,$62,$29,$2a
 .byte $23,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$63,$18,$64,$5e
 .byte $2b,$2b,$2b,$2b,$29,$22,$2a,$18,$2c,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$2c,$20,$18,$18,$18,$18,$18,$23,$2c
 .byte $01,$01,$01,$01,$01,$01,$01,$01
iris_pattern_planes:
 .byte $ff,$00,$00,$00,$00,$03,$33,$33,$33,$03,$00,$33,$33,$3f,$03,$33
 .byte $3f,$ff,$00,$33,$33,$33,$33,$00,$00,$33,$00,$00,$ff,$30,$33,$f3
 .byte $00,$f3,$33,$00,$00,$33,$f3,$ff,$00,$33,$30,$33,$00,$03,$00,$00
 .byte $03,$3f,$03,$00,$00,$3f,$33,$3f,$00,$00,$ff,$33,$00,$33,$03,$33
 .byte $ff,$33,$33,$00,$3f,$00,$00,$00,$33,$33,$00,$00,$f3,$00,$33,$33
 .byte $ff,$33,$00,$00,$33,$00,$00,$33,$00,$33,$f3,$00,$30,$33,$30,$f3
 .byte $00,$30,$f3,$00,$00,$ff,$00,$00,$00,$00,$03,$33,$33,$33,$03,$00
 .byte $33,$33,$3f,$03,$33,$3f,$ff,$00,$33,$33,$33,$33,$00,$00,$33,$00
 .byte $00,$ff,$30,$33,$f3,$00,$f3,$33,$00,$00,$33,$f3,$ff,$00,$33,$30
 .byte $33,$00,$00,$00,$00,$03,$3f,$00,$00,$00,$ff,$33,$33,$00,$03,$ff
 .byte $33,$00,$33,$03,$33,$3f,$33,$03,$00,$33,$00,$00,$00,$33,$33,$00
 .byte $00,$33,$00,$33,$f3,$ff,$33,$00,$30,$33,$00,$00,$30,$00,$33,$ff
 .byte $00,$30,$33,$30,$33,$00,$33,$f3,$00,$30,$ff,$00,$00,$0c,$0c,$cc
 .byte $cf,$cf,$cc,$cc,$0c,$ff,$ff,$ff,$cc,$ff,$ff,$ff,$cc,$cf,$ff,$cc
 .byte $cc,$cc,$cc,$ff,$cc,$00,$ff,$cc,$ff,$ff,$c0,$ff,$cc,$cc,$00,$fc
 .byte $ff,$ff,$cc,$fc,$cc,$fc,$c0,$0c,$0c,$0c,$cc,$ff,$cc,$00,$0c,$ff
 .byte $cf,$ff,$00,$cc,$ff,$cc,$cc,$ff,$cc,$ff,$ff,$cc,$cc,$00,$ff,$cc
 .byte $cc,$cc,$ff,$cc,$cc,$cc,$ff,$00,$cc,$ff,$ff,$ff,$c0,$cc,$cc,$00
 .byte $cc,$cc,$c0,$fc,$ff,$cc,$cc,$fc,$cc,$ff,$cc,$cc,$ff,$c0,$cc,$ff
 .byte $00,$00,$0c,$0c,$cc,$cf,$cf,$cc,$cc,$0c,$ff,$ff,$ff,$cc,$ff,$ff
 .byte $ff,$cc,$cf,$ff,$cc,$cc,$cc,$cc,$ff,$cc,$00,$ff,$cc,$ff,$ff,$c0
 .byte $ff,$cc,$cc,$00,$fc,$ff,$ff,$cc,$fc,$cc,$fc,$c0,$0c,$00,$cc,$cc
 .byte $ff,$0c,$00,$cc,$ff,$cc,$ff,$0c,$cc,$ff,$cc,$0c,$ff,$cc,$ff,$ff
 .byte $cf,$cc,$00,$ff,$cc,$00,$cc,$ff,$cc,$c0,$cc,$ff,$00,$fc,$ff,$ff
 .byte $fc,$cc,$cc,$cc,$00,$cc,$cc,$00,$ff,$ff,$cc,$cc,$ff,$cc,$fc,$cc
 .byte $cc,$fc,$c0,$cc,$ff,$00,$00,$00,$00,$03,$33,$33,$03,$00,$00,$33
 .byte $3f,$3f,$33,$33,$ff,$3f,$03,$33,$33,$00,$33,$00,$00,$ff,$33,$00
 .byte $33,$00,$f3,$ff,$00,$33,$30,$00,$00,$33,$f3,$f3,$30,$33,$30,$33
 .byte $00,$00,$00,$00,$03,$3f,$00,$00,$00,$ff,$33,$33,$00,$33,$ff,$33
 .byte $00,$3f,$33,$33,$33,$33,$00,$00,$33,$33,$00,$33,$33,$33,$00,$30
 .byte $33,$00,$33,$ff,$ff,$33,$00,$33,$33,$00,$00,$00,$00,$33,$ff,$00
 .byte $33,$33,$30,$33,$00,$33,$33,$00,$30,$ff,$00,$00,$00,$00,$03,$33
 .byte $33,$03,$00,$00,$33,$3f,$3f,$33,$33,$ff,$3f,$03,$33,$33,$00,$33
 .byte $00,$00,$ff,$33,$00,$33,$00,$f3,$ff,$00,$33,$30,$00,$00,$33,$f3
 .byte $f3,$30,$33,$30,$33,$00,$00,$00,$03,$33,$33,$00,$00,$00,$ff,$33
 .byte $33,$00,$33,$3f,$03,$00,$ff,$33,$3f,$33,$33,$00,$00,$33,$33,$00
 .byte $33,$ff,$00,$00,$33,$33,$00,$33,$ff,$f3,$33,$00,$33,$30,$00,$30
 .byte $00,$00,$33,$ff,$00,$33,$f3,$33,$33,$00,$33,$33,$00,$30,$ff,$00
 .byte $0c,$0c,$cc,$cc,$cf,$cc,$cc,$0c,$00,$ff,$ff,$ff,$cf,$cf,$ff,$ff
 .byte $cc,$ff,$cc,$cc,$cc,$00,$cc,$ff,$cc,$cc,$ff,$cc,$ff,$ff,$cc,$fc
 .byte $cc,$c0,$c0,$ff,$ff,$ff,$cc,$cc,$cc,$fc,$c0,$0c,$00,$cc,$cc,$ff
 .byte $0c,$00,$cc,$ff,$cc,$ff,$cc,$cc,$ff,$cc,$00,$ff,$cf,$ff,$ff,$ff
 .byte $cc,$0c,$cf,$cc,$00,$cc,$ff,$cc,$00,$cc,$fc,$00,$ff,$ff,$ff,$cc
 .byte $cc,$cc,$cc,$c0,$cc,$cc,$00,$ff,$ff,$c0,$cc,$ff,$cc,$fc,$cc,$fc
 .byte $fc,$c0,$cc,$ff,$00,$0c,$0c,$cc,$cc,$cf,$cc,$cc,$0c,$00,$ff,$ff
 .byte $ff,$cf,$cf,$ff,$ff,$cc,$ff,$cc,$cc,$cc,$00,$cc,$ff,$cc,$cc,$ff
 .byte $cc,$ff,$ff,$cc,$fc,$cc,$c0,$c0,$ff,$ff,$ff,$cc,$cc,$cc,$fc,$c0
 .byte $0c,$00,$cc,$cc,$ff,$0c,$0c,$cc,$ff,$cc,$cf,$cc,$cf,$ff,$cc,$00
 .byte $ff,$ff,$ff,$ff,$ff,$0c,$cc,$cc,$cf,$00,$ff,$ff,$cc,$00,$cc,$cc
 .byte $c0,$ff,$ff,$ff,$cc,$cc,$fc,$cc,$cc,$cc,$cc,$00,$ff,$ff,$00,$fc
 .byte $ff,$cc,$fc,$c0,$fc,$fc,$cc,$cc

.else
IRIS_FIRST_UNPAIRED = 1
IRIS_PATTERNS = 1
iris_first_row: .fill 40,0
iris_end_row: .fill 40,25
iris_inner_end_row: .fill 40,25
iris_column_lo: .fill 40,<iris_column_data
iris_column_hi: .fill 40,>iris_column_data
iris_column_data: .fill 25,0
iris_pattern_planes: .fill 8,$ff
.endif

published_pose: .fill 6,0
code_end:
.if code_end > $2f00
 .error "Torch renderer overlaps the strip workspace"
.endif
*=$3600
edge_top_opaque:
 .paint_top 0
edge_bottom_opaque:
 .paint_bottom 0
edge_both_opaque:
 .paint_both 0
.cerror *>$3700,"Opaque edge code overlaps the next workspace"
*=$3c00
 .binary "map.bin"
*=$4000
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$3f,$3f,$3f,$3f,$3f
 .byte $3f,$3f,$3e,$3e,$3e,$3e,$3e,$3d,$3d,$3d,$3d,$3d,$3c,$3c,$3c,$3b
 .byte $3b,$3b,$3b,$3a,$3a,$3a,$39,$39,$38,$38,$38,$37,$37,$36,$36,$36
 .byte $35,$35,$34,$34,$33,$33,$32,$32,$31,$31,$30,$30,$2f,$2f,$2e,$2e
 .byte $2d,$2d,$2c,$2c,$2b,$2a,$2a,$29,$29,$28,$27,$27,$26,$25,$25,$24
 .byte $24,$23,$22,$22,$21,$20,$20,$1f,$1e,$1d,$1d,$1c,$1b,$1b,$1a,$19
 .byte $18,$18,$17,$16,$16,$15,$14,$13,$13,$12,$11,$10,$10,$0f,$0e,$0d
 .byte $0c,$0c,$0b,$0a,$09,$09,$08,$07,$06,$05,$05,$04,$03,$02,$02,$01
 .byte $00,$ff,$fe,$fe,$fd,$fc,$fb,$fb,$fa,$f9,$f8,$f7,$f7,$f6,$f5,$f4
 .byte $f4,$f3,$f2,$f1,$f0,$f0,$ef,$ee,$ed,$ed,$ec,$eb,$ea,$ea,$e9,$e8
 .byte $e8,$e7,$e6,$e5,$e5,$e4,$e3,$e3,$e2,$e1,$e0,$e0,$df,$de,$de,$dd
 .byte $dc,$dc,$db,$db,$da,$d9,$d9,$d8,$d7,$d7,$d6,$d6,$d5,$d4,$d4,$d3
 .byte $d3,$d2,$d2,$d1,$d1,$d0,$d0,$cf,$cf,$ce,$ce,$cd,$cd,$cc,$cc,$cb
 .byte $cb,$ca,$ca,$ca,$c9,$c9,$c8,$c8,$c8,$c7,$c7,$c6,$c6,$c6,$c5,$c5
 .byte $c5,$c5,$c4,$c4,$c4,$c3,$c3,$c3,$c3,$c3,$c2,$c2,$c2,$c2,$c2,$c1
 .byte $c1,$c1,$c1,$c1,$c1,$c1,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0
 .byte $c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c1,$c1,$c1,$c1,$c1
 .byte $c1,$c1,$c2,$c2,$c2,$c2,$c2,$c3,$c3,$c3,$c3,$c3,$c4,$c4,$c4,$c5
 .byte $c5,$c5,$c5,$c6,$c6,$c6,$c7,$c7,$c8,$c8,$c8,$c9,$c9,$ca,$ca,$ca
 .byte $cb,$cb,$cc,$cc,$cd,$cd,$ce,$ce,$cf,$cf,$d0,$d0,$d1,$d1,$d2,$d2
 .byte $d3,$d3,$d4,$d4,$d5,$d6,$d6,$d7,$d7,$d8,$d9,$d9,$da,$db,$db,$dc
 .byte $dc,$dd,$de,$de,$df,$e0,$e0,$e1,$e2,$e3,$e3,$e4,$e5,$e5,$e6,$e7
 .byte $e8,$e8,$e9,$ea,$ea,$eb,$ec,$ed,$ed,$ee,$ef,$f0,$f0,$f1,$f2,$f3
 .byte $f4,$f4,$f5,$f6,$f7,$f7,$f8,$f9,$fa,$fb,$fb,$fc,$fd,$fe,$fe,$ff
 .byte $00,$01,$02,$02,$03,$04,$05,$05,$06,$07,$08,$09,$09,$0a,$0b,$0c
 .byte $0c,$0d,$0e,$0f,$10,$10,$11,$12,$13,$13,$14,$15,$16,$16,$17,$18
 .byte $18,$19,$1a,$1b,$1b,$1c,$1d,$1d,$1e,$1f,$20,$20,$21,$22,$22,$23
 .byte $24,$24,$25,$25,$26,$27,$27,$28,$29,$29,$2a,$2a,$2b,$2c,$2c,$2d
 .byte $2d,$2e,$2e,$2f,$2f,$30,$30,$31,$31,$32,$32,$33,$33,$34,$34,$35
 .byte $35,$36,$36,$36,$37,$37,$38,$38,$38,$39,$39,$3a,$3a,$3a,$3b,$3b
 .byte $3b,$3b,$3c,$3c,$3c,$3d,$3d,$3d,$3d,$3d,$3e,$3e,$3e,$3e,$3e,$3f
 .byte $3f,$3f,$3f,$3f,$3f,$3f,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40
 .byte $00,$09,$12,$1b,$24,$2d,$36,$3f,$48,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
 .byte $a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5,$a5
*=$4400
ss_offset_lo:
 .byte $c6,$c6,$c7,$c7,$c8,$c9,$c9,$ca,$ca,$cb,$cb,$cc,$cc,$cd,$ce,$ce
 .byte $cf,$cf,$d0,$d1,$d1,$d2,$d2,$d3,$d4,$d4,$d5,$d6,$d6,$d7,$d8,$d8
 .byte $d9,$da,$db,$db,$dc,$dd,$dd,$de,$df,$e0,$e0,$e1,$e2,$e3,$e4,$e4
 .byte $e5,$e6,$e7,$e8,$e8,$e9,$ea,$eb,$ec,$ec,$ed,$ee,$ef,$f0,$f1,$f2
 .byte $f2,$f3,$f4,$f5,$f6,$f7,$f8,$f8,$f9,$fa,$fb,$fc,$fd,$fe,$ff,$00
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$08,$08,$09,$0a,$0b,$0c,$0d,$0e
 .byte $0e,$0f,$10,$11,$12,$13,$14,$14,$15,$16,$17,$18,$18,$19,$1a,$1b
 .byte $1c,$1c,$1d,$1e,$1f,$20,$20,$21,$22,$23,$23,$24,$25,$25,$26,$27
 .byte $28,$28,$29,$2a,$2a,$2b,$2c,$2c,$2d,$2e,$2e,$2f,$2f,$30,$31,$31
 .byte $32,$32,$33,$34,$34,$35,$35,$36,$36,$37,$37,$38,$39,$39,$3a,$3a
ss_offset_hi:
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
ss_cos:
 .byte $c2,$c2,$c4,$c4,$c6,$c8,$c8,$ca,$ca,$cc,$cc,$ce,$ce,$cf,$d1,$d1
 .byte $d3,$d3,$d5,$d7,$d7,$d8,$d8,$da,$dc,$dc,$dd,$df,$df,$e0,$e2,$e2
 .byte $e3,$e5,$e6,$e6,$e7,$e9,$e9,$ea,$eb,$ed,$ed,$ee,$ef,$f0,$f1,$f1
 .byte $f2,$f3,$f4,$f5,$f5,$f6,$f7,$f8,$f8,$f8,$f9,$fa,$fa,$fb,$fc,$fc
 .byte $fc,$fd,$fd,$fe,$fe,$fe,$ff,$ff,$ff,$ff,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$ff,$ff,$ff,$ff,$fe,$fe,$fe,$fd,$fd,$fc
 .byte $fc,$fc,$fb,$fa,$fa,$f9,$f8,$f8,$f8,$f7,$f6,$f5,$f5,$f4,$f3,$f2
 .byte $f1,$f1,$f0,$ef,$ee,$ed,$ed,$eb,$ea,$e9,$e9,$e7,$e6,$e6,$e5,$e3
 .byte $e2,$e2,$e0,$df,$df,$dd,$dc,$dc,$da,$d8,$d8,$d7,$d7,$d5,$d3,$d3
 .byte $d1,$d1,$cf,$ce,$ce,$cc,$cc,$ca,$ca,$c8,$c8,$c6,$c4,$c4,$c2,$c2
ss_cos_axis:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
ss_center_mag:
 .byte $0f,$71,$08,$78,$03,$6c,$14,$57,$29,$3d,$43,$20,$60,$02,$58,$28
 .byte $2e,$52,$01,$50,$30,$1d,$63,$1a,$2b,$55,$11,$2f,$51,$14,$28,$58
 .byte $20,$17,$4b,$35,$03,$2c,$54,$26,$06,$31,$4f,$27,$00,$25,$49,$37
 .byte $15,$0c,$2c,$4b,$35,$18,$04,$1f,$39,$47,$2e,$15,$02,$19,$2f,$44
 .byte $3c,$27,$13,$00,$13,$26,$38,$48,$36,$25,$14,$03,$0e,$1f,$2f,$40
 .byte $40,$2f,$1f,$0e,$03,$14,$25,$36,$48,$38,$26,$13,$00,$13,$27,$3c
 .byte $44,$2f,$19,$02,$15,$2e,$47,$39,$1f,$04,$18,$35,$4b,$2c,$0c,$15
 .byte $37,$49,$25,$00,$27,$4f,$31,$06,$26,$54,$2c,$03,$35,$4b,$17,$20
 .byte $58,$28,$14,$51,$2f,$11,$55,$2b,$1a,$63,$1d,$30,$50,$01,$52,$2e
 .byte $28,$58,$02,$60,$20,$43,$3d,$29,$57,$14,$6c,$03,$78,$08,$71,$0f
ss_center_sign:
 .byte $00,$80,$00,$80,$80,$00,$80,$00,$80,$00,$80,$00,$80,$80,$00,$80
 .byte $00,$80,$00,$00,$80,$00,$80,$80,$00,$80,$80,$00,$80,$80,$00,$80
 .byte $80,$00,$00,$80,$80,$00,$80,$80,$00,$00,$80,$80,$00,$00,$00,$80
 .byte $80,$00,$00,$00,$80,$80,$00,$00,$00,$80,$80,$80,$00,$00,$00,$00
 .byte $80,$80,$80,$00,$00,$00,$00,$80,$80,$80,$80,$80,$00,$00,$00,$00
 .byte $80,$80,$80,$80,$00,$00,$00,$00,$00,$80,$80,$80,$80,$00,$00,$00
 .byte $80,$80,$80,$80,$00,$00,$00,$80,$80,$80,$00,$00,$80,$80,$80,$00
 .byte $00,$80,$80,$80,$00,$00,$80,$80,$00,$00,$80,$00,$00,$80,$80,$00
 .byte $00,$80,$00,$00,$80,$00,$00,$80,$00,$00,$80,$00,$80,$80,$00,$80
 .byte $00,$80,$00,$00,$80,$00,$80,$00,$80,$00,$80,$00,$00,$80,$00,$80
ss_table_end:
.if ss_table_end > $4800
 .error "coverage tables overlap edge LUTs"
.endif
*=$4800
slope_pos_0:
 .byte $00,$00,$00,$00,$00,$01,$01,$01,$01,$01,$01,$01,$01,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$03,$04,$04,$04
 .byte $04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05,$05,$05,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$07,$07,$07,$07,$07,$07,$07,$07,$08,$08,$08
 .byte $08,$08,$08,$08,$08,$09,$09,$09,$09,$09,$09,$09,$09,$0a,$0a,$0a
 .byte $0a,$0a,$0a,$0a,$0a,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0c,$0c,$0c
 .byte $0c,$0c,$0c,$0c,$0c,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0e,$0e,$0e
 .byte $0e,$0e,$0e,$0e,$0e,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$10,$10,$10
 .byte $10,$10,$10,$10,$10,$11,$11,$11,$11,$11,$11,$11,$11,$12,$12,$12
 .byte $12,$12,$12,$12,$12,$13,$13,$13,$13,$13,$13,$13,$13,$14,$14,$14
 .byte $14,$14,$14,$14,$14,$15,$15,$15,$15,$15,$15,$15,$15,$16,$16,$16
 .byte $16,$16,$16,$16,$16,$17,$17,$17,$17,$17,$17,$17,$17,$18,$18,$18
 .byte $18,$18,$18,$18,$18,$19,$19,$19,$19,$19,$19,$19,$19,$1a,$1a,$1a
 .byte $1a,$1a,$1a,$1a,$1a,$1b,$1b,$1b,$1b,$1b,$1b,$1b,$1b,$1c,$1c,$1c
 .byte $1c,$1c,$1c,$1c,$1c,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1e,$1e,$1e
 .byte $1e,$1e,$1e,$1e,$1e,$1f,$1f,$1f,$1f,$1f,$1f,$1f,$1f,$20,$20,$20
slope_pos_1:
 .byte $00,$00,$01,$01,$01,$02,$02,$03,$03,$03,$04,$04,$04,$05,$05,$06
 .byte $06,$06,$07,$07,$07,$08,$08,$09,$09,$09,$0a,$0a,$0a,$0b,$0b,$0c
 .byte $0c,$0c,$0d,$0d,$0d,$0e,$0e,$0f,$0f,$0f,$10,$10,$10,$11,$11,$12
 .byte $12,$12,$13,$13,$13,$14,$14,$15,$15,$15,$16,$16,$16,$17,$17,$18
 .byte $18,$18,$19,$19,$19,$1a,$1a,$1b,$1b,$1b,$1c,$1c,$1c,$1d,$1d,$1e
 .byte $1e,$1e,$1f,$1f,$1f,$20,$20,$21,$21,$21,$22,$22,$22,$23,$23,$24
 .byte $24,$24,$25,$25,$25,$26,$26,$27,$27,$27,$28,$28,$28,$29,$29,$2a
 .byte $2a,$2a,$2b,$2b,$2b,$2c,$2c,$2d,$2d,$2d,$2e,$2e,$2e,$2f,$2f,$30
 .byte $30,$30,$31,$31,$31,$32,$32,$33,$33,$33,$34,$34,$34,$35,$35,$36
 .byte $36,$36,$37,$37,$37,$38,$38,$39,$39,$39,$3a,$3a,$3a,$3b,$3b,$3c
 .byte $3c,$3c,$3d,$3d,$3d,$3e,$3e,$3f,$3f,$3f,$40,$40,$40,$41,$41,$42
 .byte $42,$42,$43,$43,$43,$44,$44,$45,$45,$45,$46,$46,$46,$47,$47,$48
 .byte $48,$48,$49,$49,$49,$4a,$4a,$4b,$4b,$4b,$4c,$4c,$4c,$4d,$4d,$4e
 .byte $4e,$4e,$4f,$4f,$4f,$50,$50,$51,$51,$51,$52,$52,$52,$53,$53,$54
 .byte $54,$54,$55,$55,$55,$56,$56,$57,$57,$57,$58,$58,$58,$59,$59,$5a
 .byte $5a,$5a,$5b,$5b,$5b,$5c,$5c,$5d,$5d,$5d,$5e,$5e,$5e,$5f,$5f,$60
slope_pos_2:
 .byte $00,$01,$01,$02,$02,$03,$04,$04,$05,$06,$06,$07,$07,$08,$09,$09
 .byte $0a,$0b,$0b,$0c,$0c,$0d,$0e,$0e,$0f,$10,$10,$11,$11,$12,$13,$13
 .byte $14,$15,$15,$16,$16,$17,$18,$18,$19,$1a,$1a,$1b,$1b,$1c,$1d,$1d
 .byte $1e,$1f,$1f,$20,$20,$21,$22,$22,$23,$24,$24,$25,$25,$26,$27,$27
 .byte $28,$29,$29,$2a,$2a,$2b,$2c,$2c,$2d,$2e,$2e,$2f,$2f,$30,$31,$31
 .byte $32,$33,$33,$34,$34,$35,$36,$36,$37,$38,$38,$39,$39,$3a,$3b,$3b
 .byte $3c,$3d,$3d,$3e,$3e,$3f,$40,$40,$41,$42,$42,$43,$43,$44,$45,$45
 .byte $46,$47,$47,$48,$48,$49,$4a,$4a,$4b,$4c,$4c,$4d,$4d,$4e,$4f,$4f
 .byte $50,$51,$51,$52,$52,$53,$54,$54,$55,$56,$56,$57,$57,$58,$59,$59
 .byte $5a,$5b,$5b,$5c,$5c,$5d,$5e,$5e,$5f,$60,$60,$61,$61,$62,$63,$63
 .byte $64,$65,$65,$66,$66,$67,$68,$68,$69,$6a,$6a,$6b,$6b,$6c,$6d,$6d
 .byte $6e,$6f,$6f,$70,$70,$71,$72,$72,$73,$74,$74,$75,$75,$76,$77,$77
 .byte $78,$79,$79,$7a,$7a,$7b,$7c,$7c,$7d,$7e,$7e,$7f,$7f,$80,$81,$81
 .byte $82,$83,$83,$84,$84,$85,$86,$86,$87,$88,$88,$89,$89,$8a,$8b,$8b
 .byte $8c,$8d,$8d,$8e,$8e,$8f,$90,$90,$91,$92,$92,$93,$93,$94,$95,$95
 .byte $96,$97,$97,$98,$98,$99,$9a,$9a,$9b,$9c,$9c,$9d,$9d,$9e,$9f,$9f
slope_pos_3:
 .byte $00,$01,$02,$03,$03,$04,$05,$06,$07,$08,$09,$0a,$0a,$0b,$0c,$0d
 .byte $0e,$0f,$10,$11,$11,$12,$13,$14,$15,$16,$17,$18,$18,$19,$1a,$1b
 .byte $1c,$1d,$1e,$1f,$1f,$20,$21,$22,$23,$24,$25,$26,$26,$27,$28,$29
 .byte $2a,$2b,$2c,$2d,$2d,$2e,$2f,$30,$31,$32,$33,$34,$34,$35,$36,$37
 .byte $38,$39,$3a,$3b,$3b,$3c,$3d,$3e,$3f,$40,$41,$42,$42,$43,$44,$45
 .byte $46,$47,$48,$49,$49,$4a,$4b,$4c,$4d,$4e,$4f,$50,$50,$51,$52,$53
 .byte $54,$55,$56,$57,$57,$58,$59,$5a,$5b,$5c,$5d,$5e,$5e,$5f,$60,$61
 .byte $62,$63,$64,$65,$65,$66,$67,$68,$69,$6a,$6b,$6c,$6c,$6d,$6e,$6f
 .byte $70,$71,$72,$73,$73,$74,$75,$76,$77,$78,$79,$7a,$7a,$7b,$7c,$7d
 .byte $7e,$7f,$80,$81,$81,$82,$83,$84,$85,$86,$87,$88,$88,$89,$8a,$8b
 .byte $8c,$8d,$8e,$8f,$8f,$90,$91,$92,$93,$94,$95,$96,$96,$97,$98,$99
 .byte $9a,$9b,$9c,$9d,$9d,$9e,$9f,$a0,$a1,$a2,$a3,$a4,$a4,$a5,$a6,$a7
 .byte $a8,$a9,$aa,$ab,$ab,$ac,$ad,$ae,$af,$b0,$b1,$b2,$b2,$b3,$b4,$b5
 .byte $b6,$b7,$b8,$b9,$b9,$ba,$bb,$bc,$bd,$be,$bf,$c0,$c0,$c1,$c2,$c3
 .byte $c4,$c5,$c6,$c7,$c7,$c8,$c9,$ca,$cb,$cc,$cd,$ce,$ce,$cf,$d0,$d1
 .byte $d2,$d3,$d4,$d5,$d5,$d6,$d7,$d8,$d9,$da,$db,$dc,$dc,$dd,$de,$df
slope_neg_0:
 .byte $e0,$e0,$e0,$e0,$e0,$e1,$e1,$e1,$e1,$e1,$e1,$e1,$e1,$e2,$e2,$e2
 .byte $e2,$e2,$e2,$e2,$e2,$e3,$e3,$e3,$e3,$e3,$e3,$e3,$e3,$e4,$e4,$e4
 .byte $e4,$e4,$e4,$e4,$e4,$e5,$e5,$e5,$e5,$e5,$e5,$e5,$e5,$e6,$e6,$e6
 .byte $e6,$e6,$e6,$e6,$e6,$e7,$e7,$e7,$e7,$e7,$e7,$e7,$e7,$e8,$e8,$e8
 .byte $e8,$e8,$e8,$e8,$e8,$e9,$e9,$e9,$e9,$e9,$e9,$e9,$e9,$ea,$ea,$ea
 .byte $ea,$ea,$ea,$ea,$ea,$eb,$eb,$eb,$eb,$eb,$eb,$eb,$eb,$ec,$ec,$ec
 .byte $ec,$ec,$ec,$ec,$ec,$ed,$ed,$ed,$ed,$ed,$ed,$ed,$ed,$ee,$ee,$ee
 .byte $ee,$ee,$ee,$ee,$ee,$ef,$ef,$ef,$ef,$ef,$ef,$ef,$ef,$f0,$f0,$f0
 .byte $f0,$f0,$f0,$f0,$f0,$f1,$f1,$f1,$f1,$f1,$f1,$f1,$f1,$f2,$f2,$f2
 .byte $f2,$f2,$f2,$f2,$f2,$f3,$f3,$f3,$f3,$f3,$f3,$f3,$f3,$f4,$f4,$f4
 .byte $f4,$f4,$f4,$f4,$f4,$f5,$f5,$f5,$f5,$f5,$f5,$f5,$f5,$f6,$f6,$f6
 .byte $f6,$f6,$f6,$f6,$f6,$f7,$f7,$f7,$f7,$f7,$f7,$f7,$f7,$f8,$f8,$f8
 .byte $f8,$f8,$f8,$f8,$f8,$f9,$f9,$f9,$f9,$f9,$f9,$f9,$f9,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fc,$fc,$fc
 .byte $fc,$fc,$fc,$fc,$fc,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fe,$fe,$fe
 .byte $fe,$fe,$fe,$fe,$fe,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$00,$00,$00
slope_neg_1:
 .byte $a0,$a0,$a1,$a1,$a1,$a2,$a2,$a3,$a3,$a3,$a4,$a4,$a4,$a5,$a5,$a6
 .byte $a6,$a6,$a7,$a7,$a7,$a8,$a8,$a9,$a9,$a9,$aa,$aa,$aa,$ab,$ab,$ac
 .byte $ac,$ac,$ad,$ad,$ad,$ae,$ae,$af,$af,$af,$b0,$b0,$b0,$b1,$b1,$b2
 .byte $b2,$b2,$b3,$b3,$b3,$b4,$b4,$b5,$b5,$b5,$b6,$b6,$b6,$b7,$b7,$b8
 .byte $b8,$b8,$b9,$b9,$b9,$ba,$ba,$bb,$bb,$bb,$bc,$bc,$bc,$bd,$bd,$be
 .byte $be,$be,$bf,$bf,$bf,$c0,$c0,$c1,$c1,$c1,$c2,$c2,$c2,$c3,$c3,$c4
 .byte $c4,$c4,$c5,$c5,$c5,$c6,$c6,$c7,$c7,$c7,$c8,$c8,$c8,$c9,$c9,$ca
 .byte $ca,$ca,$cb,$cb,$cb,$cc,$cc,$cd,$cd,$cd,$ce,$ce,$ce,$cf,$cf,$d0
 .byte $d0,$d0,$d1,$d1,$d1,$d2,$d2,$d3,$d3,$d3,$d4,$d4,$d4,$d5,$d5,$d6
 .byte $d6,$d6,$d7,$d7,$d7,$d8,$d8,$d9,$d9,$d9,$da,$da,$da,$db,$db,$dc
 .byte $dc,$dc,$dd,$dd,$dd,$de,$de,$df,$df,$df,$e0,$e0,$e0,$e1,$e1,$e2
 .byte $e2,$e2,$e3,$e3,$e3,$e4,$e4,$e5,$e5,$e5,$e6,$e6,$e6,$e7,$e7,$e8
 .byte $e8,$e8,$e9,$e9,$e9,$ea,$ea,$eb,$eb,$eb,$ec,$ec,$ec,$ed,$ed,$ee
 .byte $ee,$ee,$ef,$ef,$ef,$f0,$f0,$f1,$f1,$f1,$f2,$f2,$f2,$f3,$f3,$f4
 .byte $f4,$f4,$f5,$f5,$f5,$f6,$f6,$f7,$f7,$f7,$f8,$f8,$f8,$f9,$f9,$fa
 .byte $fa,$fa,$fb,$fb,$fb,$fc,$fc,$fd,$fd,$fd,$fe,$fe,$fe,$ff,$ff,$00
slope_neg_2:
 .byte $60,$61,$61,$62,$62,$63,$64,$64,$65,$66,$66,$67,$67,$68,$69,$69
 .byte $6a,$6b,$6b,$6c,$6c,$6d,$6e,$6e,$6f,$70,$70,$71,$71,$72,$73,$73
 .byte $74,$75,$75,$76,$76,$77,$78,$78,$79,$7a,$7a,$7b,$7b,$7c,$7d,$7d
 .byte $7e,$7f,$7f,$80,$80,$81,$82,$82,$83,$84,$84,$85,$85,$86,$87,$87
 .byte $88,$89,$89,$8a,$8a,$8b,$8c,$8c,$8d,$8e,$8e,$8f,$8f,$90,$91,$91
 .byte $92,$93,$93,$94,$94,$95,$96,$96,$97,$98,$98,$99,$99,$9a,$9b,$9b
 .byte $9c,$9d,$9d,$9e,$9e,$9f,$a0,$a0,$a1,$a2,$a2,$a3,$a3,$a4,$a5,$a5
 .byte $a6,$a7,$a7,$a8,$a8,$a9,$aa,$aa,$ab,$ac,$ac,$ad,$ad,$ae,$af,$af
 .byte $b0,$b1,$b1,$b2,$b2,$b3,$b4,$b4,$b5,$b6,$b6,$b7,$b7,$b8,$b9,$b9
 .byte $ba,$bb,$bb,$bc,$bc,$bd,$be,$be,$bf,$c0,$c0,$c1,$c1,$c2,$c3,$c3
 .byte $c4,$c5,$c5,$c6,$c6,$c7,$c8,$c8,$c9,$ca,$ca,$cb,$cb,$cc,$cd,$cd
 .byte $ce,$cf,$cf,$d0,$d0,$d1,$d2,$d2,$d3,$d4,$d4,$d5,$d5,$d6,$d7,$d7
 .byte $d8,$d9,$d9,$da,$da,$db,$dc,$dc,$dd,$de,$de,$df,$df,$e0,$e1,$e1
 .byte $e2,$e3,$e3,$e4,$e4,$e5,$e6,$e6,$e7,$e8,$e8,$e9,$e9,$ea,$eb,$eb
 .byte $ec,$ed,$ed,$ee,$ee,$ef,$f0,$f0,$f1,$f2,$f2,$f3,$f3,$f4,$f5,$f5
 .byte $f6,$f7,$f7,$f8,$f8,$f9,$fa,$fa,$fb,$fc,$fc,$fd,$fd,$fe,$ff,$ff
slope_neg_3:
 .byte $20,$21,$22,$23,$23,$24,$25,$26,$27,$28,$29,$2a,$2a,$2b,$2c,$2d
 .byte $2e,$2f,$30,$31,$31,$32,$33,$34,$35,$36,$37,$38,$38,$39,$3a,$3b
 .byte $3c,$3d,$3e,$3f,$3f,$40,$41,$42,$43,$44,$45,$46,$46,$47,$48,$49
 .byte $4a,$4b,$4c,$4d,$4d,$4e,$4f,$50,$51,$52,$53,$54,$54,$55,$56,$57
 .byte $58,$59,$5a,$5b,$5b,$5c,$5d,$5e,$5f,$60,$61,$62,$62,$63,$64,$65
 .byte $66,$67,$68,$69,$69,$6a,$6b,$6c,$6d,$6e,$6f,$70,$70,$71,$72,$73
 .byte $74,$75,$76,$77,$77,$78,$79,$7a,$7b,$7c,$7d,$7e,$7e,$7f,$80,$81
 .byte $82,$83,$84,$85,$85,$86,$87,$88,$89,$8a,$8b,$8c,$8c,$8d,$8e,$8f
 .byte $90,$91,$92,$93,$93,$94,$95,$96,$97,$98,$99,$9a,$9a,$9b,$9c,$9d
 .byte $9e,$9f,$a0,$a1,$a1,$a2,$a3,$a4,$a5,$a6,$a7,$a8,$a8,$a9,$aa,$ab
 .byte $ac,$ad,$ae,$af,$af,$b0,$b1,$b2,$b3,$b4,$b5,$b6,$b6,$b7,$b8,$b9
 .byte $ba,$bb,$bc,$bd,$bd,$be,$bf,$c0,$c1,$c2,$c3,$c4,$c4,$c5,$c6,$c7
 .byte $c8,$c9,$ca,$cb,$cb,$cc,$cd,$ce,$cf,$d0,$d1,$d2,$d2,$d3,$d4,$d5
 .byte $d6,$d7,$d8,$d9,$d9,$da,$db,$dc,$dd,$de,$df,$e0,$e0,$e1,$e2,$e3
 .byte $e4,$e5,$e6,$e7,$e7,$e8,$e9,$ea,$eb,$ec,$ed,$ee,$ee,$ef,$f0,$f1
 .byte $f2,$f3,$f4,$f5,$f5,$f6,$f7,$f8,$f9,$fa,$fb,$fc,$fc,$fd,$fe,$ff
pair_left:
 .byte $f0,$f0,$f0,$f0,$f0,$f0,$f0,$f0,$c0,$f0,$f0,$f0,$f0,$f0,$f0,$f0
 .byte $c0,$c0,$f0,$f0,$f0,$f0,$f0,$f0,$c0,$c0,$c0,$f0,$f0,$f0,$f0,$f0
 .byte $c0,$c0,$c0,$c0,$f0,$f0,$f0,$f0,$c0,$c0,$c0,$c0,$c0,$f0,$f0,$f0
 .byte $c0,$c0,$c0,$c0,$c0,$c0,$f0,$f0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$f0
 .byte $c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$30,$f0,$f0,$f0,$f0,$f0,$f0,$f0
 .byte $00,$f0,$f0,$f0,$f0,$f0,$f0,$f0,$00,$c0,$f0,$f0,$f0,$f0,$f0,$f0
 .byte $00,$c0,$c0,$f0,$f0,$f0,$f0,$f0,$00,$c0,$c0,$c0,$f0,$f0,$f0,$f0
 .byte $00,$c0,$c0,$c0,$c0,$f0,$f0,$f0,$00,$c0,$c0,$c0,$c0,$c0,$f0,$f0
 .byte $00,$c0,$c0,$c0,$c0,$c0,$c0,$f0,$00,$c0,$c0,$c0,$c0,$c0,$c0,$c0
 .byte $30,$30,$f0,$f0,$f0,$f0,$f0,$f0,$00,$30,$f0,$f0,$f0,$f0,$f0,$f0
 .byte $00,$00,$f0,$f0,$f0,$f0,$f0,$f0,$00,$00,$c0,$f0,$f0,$f0,$f0,$f0
 .byte $00,$00,$c0,$c0,$f0,$f0,$f0,$f0,$00,$00,$c0,$c0,$c0,$f0,$f0,$f0
 .byte $00,$00,$c0,$c0,$c0,$c0,$f0,$f0,$00,$00,$c0,$c0,$c0,$c0,$c0,$f0
 .byte $00,$00,$c0,$c0,$c0,$c0,$c0,$c0,$30,$30,$30,$f0,$f0,$f0,$f0,$f0
 .byte $00,$30,$30,$f0,$f0,$f0,$f0,$f0,$00,$00,$30,$f0,$f0,$f0,$f0,$f0
 .byte $00,$00,$00,$f0,$f0,$f0,$f0,$f0,$00,$00,$00,$c0,$f0,$f0,$f0,$f0
 .byte $00,$00,$00,$c0,$c0,$f0,$f0,$f0,$00,$00,$00,$c0,$c0,$c0,$f0,$f0
 .byte $00,$00,$00,$c0,$c0,$c0,$c0,$f0,$00,$00,$00,$c0,$c0,$c0,$c0,$c0
 .byte $30,$30,$30,$30,$f0,$f0,$f0,$f0,$00,$30,$30,$30,$f0,$f0,$f0,$f0
 .byte $00,$00,$30,$30,$f0,$f0,$f0,$f0,$00,$00,$00,$30,$f0,$f0,$f0,$f0
 .byte $00,$00,$00,$00,$f0,$f0,$f0,$f0,$00,$00,$00,$00,$c0,$f0,$f0,$f0
 .byte $00,$00,$00,$00,$c0,$c0,$f0,$f0,$00,$00,$00,$00,$c0,$c0,$c0,$f0
 .byte $00,$00,$00,$00,$c0,$c0,$c0,$c0,$30,$30,$30,$30,$30,$f0,$f0,$f0
 .byte $00,$30,$30,$30,$30,$f0,$f0,$f0,$00,$00,$30,$30,$30,$f0,$f0,$f0
 .byte $00,$00,$00,$30,$30,$f0,$f0,$f0,$00,$00,$00,$00,$30,$f0,$f0,$f0
 .byte $00,$00,$00,$00,$00,$f0,$f0,$f0,$00,$00,$00,$00,$00,$c0,$f0,$f0
 .byte $00,$00,$00,$00,$00,$c0,$c0,$f0,$00,$00,$00,$00,$00,$c0,$c0,$c0
 .byte $30,$30,$30,$30,$30,$30,$f0,$f0,$00,$30,$30,$30,$30,$30,$f0,$f0
 .byte $00,$00,$30,$30,$30,$30,$f0,$f0,$00,$00,$00,$30,$30,$30,$f0,$f0
 .byte $00,$00,$00,$00,$30,$30,$f0,$f0,$00,$00,$00,$00,$00,$30,$f0,$f0
 .byte $00,$00,$00,$00,$00,$00,$f0,$f0,$00,$00,$00,$00,$00,$00,$c0,$f0
 .byte $00,$00,$00,$00,$00,$00,$c0,$c0,$30,$30,$30,$30,$30,$30,$30,$f0
 .byte $00,$30,$30,$30,$30,$30,$30,$f0,$00,$00,$30,$30,$30,$30,$30,$f0
 .byte $00,$00,$00,$30,$30,$30,$30,$f0,$00,$00,$00,$00,$30,$30,$30,$f0
 .byte $00,$00,$00,$00,$00,$30,$30,$f0,$00,$00,$00,$00,$00,$00,$30,$f0
 .byte $00,$00,$00,$00,$00,$00,$00,$f0,$00,$00,$00,$00,$00,$00,$00,$c0
 .byte $30,$30,$30,$30,$30,$30,$30,$30,$00,$30,$30,$30,$30,$30,$30,$30
 .byte $00,$00,$30,$30,$30,$30,$30,$30,$00,$00,$00,$30,$30,$30,$30,$30
 .byte $00,$00,$00,$00,$30,$30,$30,$30,$00,$00,$00,$00,$00,$30,$30,$30
 .byte $00,$00,$00,$00,$00,$00,$30,$30,$00,$00,$00,$00,$00,$00,$00,$30
 .byte $00,$00,$00,$00,$00,$00,$00,$00
pair_left_lo:
 .byte <(pair_left+0),<(pair_left+8),<(pair_left+16),<(pair_left+24),<(pair_left+32),<(pair_left+40),<(pair_left+48),<(pair_left+56),<(pair_left+64),<(pair_left+72),<(pair_left+80),<(pair_left+88),<(pair_left+96),<(pair_left+104),<(pair_left+112),<(pair_left+120),<(pair_left+128),<(pair_left+136),<(pair_left+144),<(pair_left+152),<(pair_left+160),<(pair_left+168),<(pair_left+176),<(pair_left+184),<(pair_left+192),<(pair_left+200),<(pair_left+208),<(pair_left+216),<(pair_left+224),<(pair_left+232),<(pair_left+240),<(pair_left+248),<(pair_left+256),<(pair_left+264),<(pair_left+272),<(pair_left+280),<(pair_left+288),<(pair_left+296),<(pair_left+304),<(pair_left+312),<(pair_left+320),<(pair_left+328),<(pair_left+336),<(pair_left+344),<(pair_left+352),<(pair_left+360),<(pair_left+368),<(pair_left+376),<(pair_left+384),<(pair_left+392),<(pair_left+400),<(pair_left+408),<(pair_left+416),<(pair_left+424),<(pair_left+432),<(pair_left+440),<(pair_left+448),<(pair_left+456),<(pair_left+464),<(pair_left+472),<(pair_left+480),<(pair_left+488),<(pair_left+496),<(pair_left+504),<(pair_left+512),<(pair_left+520),<(pair_left+528),<(pair_left+536),<(pair_left+544),<(pair_left+552),<(pair_left+560),<(pair_left+568),<(pair_left+576),<(pair_left+584),<(pair_left+592),<(pair_left+600),<(pair_left+608),<(pair_left+616),<(pair_left+624),<(pair_left+632),<(pair_left+640)
pair_left_hi:
 .byte >(pair_left+0),>(pair_left+8),>(pair_left+16),>(pair_left+24),>(pair_left+32),>(pair_left+40),>(pair_left+48),>(pair_left+56),>(pair_left+64),>(pair_left+72),>(pair_left+80),>(pair_left+88),>(pair_left+96),>(pair_left+104),>(pair_left+112),>(pair_left+120),>(pair_left+128),>(pair_left+136),>(pair_left+144),>(pair_left+152),>(pair_left+160),>(pair_left+168),>(pair_left+176),>(pair_left+184),>(pair_left+192),>(pair_left+200),>(pair_left+208),>(pair_left+216),>(pair_left+224),>(pair_left+232),>(pair_left+240),>(pair_left+248),>(pair_left+256),>(pair_left+264),>(pair_left+272),>(pair_left+280),>(pair_left+288),>(pair_left+296),>(pair_left+304),>(pair_left+312),>(pair_left+320),>(pair_left+328),>(pair_left+336),>(pair_left+344),>(pair_left+352),>(pair_left+360),>(pair_left+368),>(pair_left+376),>(pair_left+384),>(pair_left+392),>(pair_left+400),>(pair_left+408),>(pair_left+416),>(pair_left+424),>(pair_left+432),>(pair_left+440),>(pair_left+448),>(pair_left+456),>(pair_left+464),>(pair_left+472),>(pair_left+480),>(pair_left+488),>(pair_left+496),>(pair_left+504),>(pair_left+512),>(pair_left+520),>(pair_left+528),>(pair_left+536),>(pair_left+544),>(pair_left+552),>(pair_left+560),>(pair_left+568),>(pair_left+576),>(pair_left+584),>(pair_left+592),>(pair_left+600),>(pair_left+608),>(pair_left+616),>(pair_left+624),>(pair_left+632),>(pair_left+640)
pair_right:
 .byte $0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0c,$0f,$0f,$0f,$0f,$0f,$0f,$0f
 .byte $0c,$0c,$0f,$0f,$0f,$0f,$0f,$0f,$0c,$0c,$0c,$0f,$0f,$0f,$0f,$0f
 .byte $0c,$0c,$0c,$0c,$0f,$0f,$0f,$0f,$0c,$0c,$0c,$0c,$0c,$0f,$0f,$0f
 .byte $0c,$0c,$0c,$0c,$0c,$0c,$0f,$0f,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0f
 .byte $0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$03,$0f,$0f,$0f,$0f,$0f,$0f,$0f
 .byte $00,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$00,$0c,$0f,$0f,$0f,$0f,$0f,$0f
 .byte $00,$0c,$0c,$0f,$0f,$0f,$0f,$0f,$00,$0c,$0c,$0c,$0f,$0f,$0f,$0f
 .byte $00,$0c,$0c,$0c,$0c,$0f,$0f,$0f,$00,$0c,$0c,$0c,$0c,$0c,$0f,$0f
 .byte $00,$0c,$0c,$0c,$0c,$0c,$0c,$0f,$00,$0c,$0c,$0c,$0c,$0c,$0c,$0c
 .byte $03,$03,$0f,$0f,$0f,$0f,$0f,$0f,$00,$03,$0f,$0f,$0f,$0f,$0f,$0f
 .byte $00,$00,$0f,$0f,$0f,$0f,$0f,$0f,$00,$00,$0c,$0f,$0f,$0f,$0f,$0f
 .byte $00,$00,$0c,$0c,$0f,$0f,$0f,$0f,$00,$00,$0c,$0c,$0c,$0f,$0f,$0f
 .byte $00,$00,$0c,$0c,$0c,$0c,$0f,$0f,$00,$00,$0c,$0c,$0c,$0c,$0c,$0f
 .byte $00,$00,$0c,$0c,$0c,$0c,$0c,$0c,$03,$03,$03,$0f,$0f,$0f,$0f,$0f
 .byte $00,$03,$03,$0f,$0f,$0f,$0f,$0f,$00,$00,$03,$0f,$0f,$0f,$0f,$0f
 .byte $00,$00,$00,$0f,$0f,$0f,$0f,$0f,$00,$00,$00,$0c,$0f,$0f,$0f,$0f
 .byte $00,$00,$00,$0c,$0c,$0f,$0f,$0f,$00,$00,$00,$0c,$0c,$0c,$0f,$0f
 .byte $00,$00,$00,$0c,$0c,$0c,$0c,$0f,$00,$00,$00,$0c,$0c,$0c,$0c,$0c
 .byte $03,$03,$03,$03,$0f,$0f,$0f,$0f,$00,$03,$03,$03,$0f,$0f,$0f,$0f
 .byte $00,$00,$03,$03,$0f,$0f,$0f,$0f,$00,$00,$00,$03,$0f,$0f,$0f,$0f
 .byte $00,$00,$00,$00,$0f,$0f,$0f,$0f,$00,$00,$00,$00,$0c,$0f,$0f,$0f
 .byte $00,$00,$00,$00,$0c,$0c,$0f,$0f,$00,$00,$00,$00,$0c,$0c,$0c,$0f
 .byte $00,$00,$00,$00,$0c,$0c,$0c,$0c,$03,$03,$03,$03,$03,$0f,$0f,$0f
 .byte $00,$03,$03,$03,$03,$0f,$0f,$0f,$00,$00,$03,$03,$03,$0f,$0f,$0f
 .byte $00,$00,$00,$03,$03,$0f,$0f,$0f,$00,$00,$00,$00,$03,$0f,$0f,$0f
 .byte $00,$00,$00,$00,$00,$0f,$0f,$0f,$00,$00,$00,$00,$00,$0c,$0f,$0f
 .byte $00,$00,$00,$00,$00,$0c,$0c,$0f,$00,$00,$00,$00,$00,$0c,$0c,$0c
 .byte $03,$03,$03,$03,$03,$03,$0f,$0f,$00,$03,$03,$03,$03,$03,$0f,$0f
 .byte $00,$00,$03,$03,$03,$03,$0f,$0f,$00,$00,$00,$03,$03,$03,$0f,$0f
 .byte $00,$00,$00,$00,$03,$03,$0f,$0f,$00,$00,$00,$00,$00,$03,$0f,$0f
 .byte $00,$00,$00,$00,$00,$00,$0f,$0f,$00,$00,$00,$00,$00,$00,$0c,$0f
 .byte $00,$00,$00,$00,$00,$00,$0c,$0c,$03,$03,$03,$03,$03,$03,$03,$0f
 .byte $00,$03,$03,$03,$03,$03,$03,$0f,$00,$00,$03,$03,$03,$03,$03,$0f
 .byte $00,$00,$00,$03,$03,$03,$03,$0f,$00,$00,$00,$00,$03,$03,$03,$0f
 .byte $00,$00,$00,$00,$00,$03,$03,$0f,$00,$00,$00,$00,$00,$00,$03,$0f
 .byte $00,$00,$00,$00,$00,$00,$00,$0f,$00,$00,$00,$00,$00,$00,$00,$0c
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$00,$03,$03,$03,$03,$03,$03,$03
 .byte $00,$00,$03,$03,$03,$03,$03,$03,$00,$00,$00,$03,$03,$03,$03,$03
 .byte $00,$00,$00,$00,$03,$03,$03,$03,$00,$00,$00,$00,$00,$03,$03,$03
 .byte $00,$00,$00,$00,$00,$00,$03,$03,$00,$00,$00,$00,$00,$00,$00,$03
 .byte $00,$00,$00,$00,$00,$00,$00,$00
pair_right_lo:
 .byte <(pair_right+0),<(pair_right+8),<(pair_right+16),<(pair_right+24),<(pair_right+32),<(pair_right+40),<(pair_right+48),<(pair_right+56),<(pair_right+64),<(pair_right+72),<(pair_right+80),<(pair_right+88),<(pair_right+96),<(pair_right+104),<(pair_right+112),<(pair_right+120),<(pair_right+128),<(pair_right+136),<(pair_right+144),<(pair_right+152),<(pair_right+160),<(pair_right+168),<(pair_right+176),<(pair_right+184),<(pair_right+192),<(pair_right+200),<(pair_right+208),<(pair_right+216),<(pair_right+224),<(pair_right+232),<(pair_right+240),<(pair_right+248),<(pair_right+256),<(pair_right+264),<(pair_right+272),<(pair_right+280),<(pair_right+288),<(pair_right+296),<(pair_right+304),<(pair_right+312),<(pair_right+320),<(pair_right+328),<(pair_right+336),<(pair_right+344),<(pair_right+352),<(pair_right+360),<(pair_right+368),<(pair_right+376),<(pair_right+384),<(pair_right+392),<(pair_right+400),<(pair_right+408),<(pair_right+416),<(pair_right+424),<(pair_right+432),<(pair_right+440),<(pair_right+448),<(pair_right+456),<(pair_right+464),<(pair_right+472),<(pair_right+480),<(pair_right+488),<(pair_right+496),<(pair_right+504),<(pair_right+512),<(pair_right+520),<(pair_right+528),<(pair_right+536),<(pair_right+544),<(pair_right+552),<(pair_right+560),<(pair_right+568),<(pair_right+576),<(pair_right+584),<(pair_right+592),<(pair_right+600),<(pair_right+608),<(pair_right+616),<(pair_right+624),<(pair_right+632),<(pair_right+640)
pair_right_hi:
 .byte >(pair_right+0),>(pair_right+8),>(pair_right+16),>(pair_right+24),>(pair_right+32),>(pair_right+40),>(pair_right+48),>(pair_right+56),>(pair_right+64),>(pair_right+72),>(pair_right+80),>(pair_right+88),>(pair_right+96),>(pair_right+104),>(pair_right+112),>(pair_right+120),>(pair_right+128),>(pair_right+136),>(pair_right+144),>(pair_right+152),>(pair_right+160),>(pair_right+168),>(pair_right+176),>(pair_right+184),>(pair_right+192),>(pair_right+200),>(pair_right+208),>(pair_right+216),>(pair_right+224),>(pair_right+232),>(pair_right+240),>(pair_right+248),>(pair_right+256),>(pair_right+264),>(pair_right+272),>(pair_right+280),>(pair_right+288),>(pair_right+296),>(pair_right+304),>(pair_right+312),>(pair_right+320),>(pair_right+328),>(pair_right+336),>(pair_right+344),>(pair_right+352),>(pair_right+360),>(pair_right+368),>(pair_right+376),>(pair_right+384),>(pair_right+392),>(pair_right+400),>(pair_right+408),>(pair_right+416),>(pair_right+424),>(pair_right+432),>(pair_right+440),>(pair_right+448),>(pair_right+456),>(pair_right+464),>(pair_right+472),>(pair_right+480),>(pair_right+488),>(pair_right+496),>(pair_right+504),>(pair_right+512),>(pair_right+520),>(pair_right+528),>(pair_right+536),>(pair_right+544),>(pair_right+552),>(pair_right+560),>(pair_right+568),>(pair_right+576),>(pair_right+584),>(pair_right+592),>(pair_right+600),>(pair_right+608),>(pair_right+616),>(pair_right+624),>(pair_right+632),>(pair_right+640)
adaptive_low_end:
.if adaptive_low_end > $5800
 .error "edge LUTs overlap font"
.endif

.if AUTO_RUN != 0
*=$5654
nav_atan:
 .byte $00,$01,$01,$02,$03,$03,$04,$04,$05,$06,$06,$07,$08,$08,$09,$0a
 .byte $0a,$0b,$0b,$0c,$0d,$0d,$0e,$0e,$0f,$10,$10,$11,$12,$12,$13,$13
 .byte $14,$15,$15,$16,$16,$17,$18,$18,$19,$19,$1a,$1a,$1b,$1c,$1c,$1d
 .byte $1d,$1e,$1e,$1f,$1f,$20,$21,$21,$22,$22,$23,$23,$24,$24,$25,$25
 .byte $26,$26,$27,$27,$28,$28,$29,$29,$2a,$2a,$2b,$2b,$2c,$2c,$2d,$2d
 .byte $2e,$2e,$2e,$2f,$2f,$30,$30,$31,$31,$32,$32,$32,$33,$33,$34,$34
 .byte $34,$35,$35,$36,$36,$36,$37,$37,$38,$38,$38,$39,$39,$39,$3a,$3a
 .byte $3b,$3b,$3b,$3c,$3c,$3c,$3d,$3d,$3d,$3e,$3e,$3e,$3f,$3f,$3f,$40
 .byte $40
nav_atan_end:
.if nav_atan_end > $5800
 .error "navigation LUT overlaps font"
.endif
.endif
 .if adaptive_low_end > $5700
 .error "mask LUT overlaps edge tables"
 .endif
 .if AUTO_RUN != 0
 .if nav_atan_end > $5700
 .error "mask LUT overlaps navigation"
 .endif
 .endif
*=$5700
mi_clamp9:
 .byte $00,$09,$12,$1b,$24,$2d,$36,$3f,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48,$48
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
mi_clamp9_end:
.if mi_clamp9_end != $5800
 .error "mask LUT must end at font boundary"
.endif
*=$5800
.if TORCH_MASK
IRIS_FIRST = 8
IRIS_END = 32
RAY_FIRST = IRIS_FIRST-1
RAY_END = IRIS_END+1
TORCH_LAST_COL = 33
.else
IRIS_FIRST = 0
IRIS_END = 40
RAY_FIRST = IRIS_FIRST
RAY_END = IRIS_END
TORCH_LAST_COL = 39
.endif
; The static mask shares the two-bit pixel layout of the VIC-II bitmap.
iris_column_ptr = $e8
; The torch has restored its ray origin before composing the bitmap.
iris_row_first = $f4
iris_row_end = $f5
iris_fill_start = $f6
iris_fill_stop = $f7
iris_inner_end = $ec
iris_run_end = $f2

; Intersect a complete-row run with the column's visible cell rows.
iris_fill_rows:
 lda band_row
 clc
 adc band_count
 cmp iris_row_end
 bcc iris_fill_end
 lda iris_row_end
iris_fill_end:
 sta iris_fill_stop
 lda band_row
 cmp iris_row_first
 bcs iris_fill_begin
 lda iris_row_first
iris_fill_begin:
 cmp iris_fill_stop
 bcs iris_fill_done
 sta iris_fill_start
iris_fill_next:
 ldy iris_fill_start
 lda (iris_column_ptr),y
 beq iris_fill_plain
 tax
 ldy iris_fill_start
 lda bitmap_row_lo,y
 clc
 adc ef_col_low
 sta outptr
 lda bitmap_row_hi,y
 adc ef_col_hi
 sta outptr+1
 ldy #7
 cpx #IRIS_FIRST_UNPAIRED
 bcs iris_fill_unpaired
 ; All four scanline pairs carry the same mask on both lines.
 .for line := 7, line > 0, line -= 2
 .if (line & 2) != 0
 lda m8_second_shade
 .else
 lda band_shade
 .endif
 and iris_pattern_planes+line*IRIS_PATTERNS,x
 sta (outptr),y
 dey
 sta (outptr),y
 .if line != 1
 dey
 .endif
 .endfor
 jmp iris_fill_advance
iris_fill_unpaired:
 .for line := 7, line >= 0, line -= 1
 .if (line & 2) != 0
 lda m8_second_shade
 .else
 lda band_shade
 .endif
 and iris_pattern_planes+line*IRIS_PATTERNS,x
 sta (outptr),y
 .if line != 0
 dey
 .endif
 .endfor
iris_fill_advance:
 inc iris_fill_start
 lda iris_fill_start
 cmp iris_fill_stop
 bcc iris_fill_next
iris_fill_done:
 rts

; Consecutive opaque cells use the unrolled bitmap writer.
iris_fill_plain:
 lda iris_fill_stop
 cmp iris_inner_end
 bcc iris_plain_span
 beq iris_plain_span
 ; A masked tail follows this opaque range.
 lda iris_inner_end
 sta iris_run_end
 jsr iris_plain_span
 lda iris_run_end
 sta iris_fill_start
 jmp iris_fill_next
iris_plain_span:
 sec
 sbc iris_fill_start
 tay
 lda iris_fill_start
 clc
 adc ef_fill_index
 tax
 lda fill_entry_lo,x
 sta fill_ptr
 lda fill_entry_hi,x
 sta fill_ptr+1
 ldx ef_col_low
 lda band_shade
 jmp (fill_ptr)

vp_clear_frame:
 lda #0
 tax
vp_clear_pages:
 sta $6000,x
 sta $e000,x
 sta $6100,x
 sta $e100,x
 sta $6200,x
 sta $e200,x
 sta $6300,x
 sta $e300,x
 sta $6400,x
 sta $e400,x
 sta $6500,x
 sta $e500,x
 sta $6600,x
 sta $e600,x
 sta $6700,x
 sta $e700,x
 sta $6800,x
 sta $e800,x
 sta $6900,x
 sta $e900,x
 sta $6a00,x
 sta $ea00,x
 sta $6b00,x
 sta $eb00,x
 sta $6c00,x
 sta $ec00,x
 sta $6d00,x
 sta $ed00,x
 sta $6e00,x
 sta $ee00,x
 sta $6f00,x
 sta $ef00,x
 sta $7000,x
 sta $f000,x
 sta $7100,x
 sta $f100,x
 sta $7200,x
 sta $f200,x
 sta $7300,x
 sta $f300,x
 sta $7400,x
 sta $f400,x
 sta $7500,x
 sta $f500,x
 sta $7600,x
 sta $f600,x
 sta $7700,x
 sta $f700,x
 sta $7800,x
 sta $f800,x
 sta $7900,x
 sta $f900,x
 sta $7a00,x
 sta $fa00,x
 sta $7b00,x
 sta $fb00,x
 sta $7c00,x
 sta $fc00,x
 sta $7d00,x
 sta $fd00,x
 sta $7e00,x
 sta $fe00,x
 inx
 beq vp_clear_last_page
 jmp vp_clear_pages
vp_clear_last_page:
 ldx #63
vp_clear_tail:
 sta $7f00,x
 sta $ff00,x
 dex
 bpl vp_clear_tail
 sta torch_patch_end
 lda #80
 sta torch_patch_end+1
 rts
; Torch is one horizontal visibility fan, sharing the camera's grid DDA.
; The map has opaque, full-height walls. Visibility in plan view applies to
; the wall, floor and ceiling at the distances projected into the view.
torch_casting = $e6
torch_probe = $e7
torch_palette_slot = $e8
torch_interval = $e9
torch_row_pattern = $ea
torch_attenuated_depth = $eb
torch_palette_base = torch_attenuated_depth ; the attenuated depth is used only while choosing the wall ink
torch_shift = $f0
torch_floor_ink = $f2
torch_depth = $f3
torch_origin = $f4
torch_column = $f8

torch_cast:
 lda #0
 sta torch_casting
 ; Shift the light towards the camera's right hand. Use the existing
 ; quantized movement vector. Six movement units times sixteen is 3/8 cell.
 lda pose_angle
 clc
 adc #128
 tay
 lda pose_angle+1
 adc #0
 and #1
 beq torch_direction_low
 lda movement_x+256,y
 ldx movement_y+256,y
 jmp torch_direction_done
torch_direction_low:
 lda movement_x,y
 ldx movement_y,y
torch_direction_done:
 ldy #0
 jsr torch_add_offset
 txa
 ldy #2
 jsr torch_add_offset
 jsr collision_check
 bcc torch_offset_clear
 ; Near a wall, pull the light back to the eye. All visible surfaces have
 ; direct light from that origin, so the cone needs no separate visibility.
 lda #0
 sta torch_shift
 ldx #TORCH_LAST_COL
 lda #63
torch_clear_probes:
 sta torch_depth_by_column,x
 dex
 bpl torch_clear_probes
 rts
torch_offset_clear:
 ldx #3
torch_switch_origin:
 lda pose_x,x
 sta torch_origin,x
 lda candidate_x,x
 sta pose_x,x
 dex
 bpl torch_switch_origin
 jsr dm_patch
 lda #1
 sta torch_casting
 sta torch_shift
 lda #0
 sta torch_probe
torch_cast_coarse:
 jsr torch_trace_probe
 lda torch_probe
 clc
 adc #3
 sta torch_probe
 cmp #TORCH_LAST_COL+1
 bcc torch_cast_coarse
 jsr torch_refine_probes
 lda #0
 sta torch_casting
 ldx #3
torch_restore_origin:
 lda torch_origin,x
 sta pose_x,x
 dex
 bpl torch_restore_origin
 rts

torch_trace_probe:
 lda torch_probe
 asl
 sta ray_index
 jmp ray_next

; Fill the two columns between each pair of coarse probes. On the same
; wall, interpolate quarter-cell depths. At a wall boundary, cast both rays.
torch_refine_probes:
 lda #0
 sta torch_interval
torch_refine_next:
 ldx torch_interval
 lda torch_probe_owner,x
 cmp torch_probe_owner+3,x
 bne torch_refine_corner
 sta torch_probe_owner+1,x
 sta torch_probe_owner+2,x
 lda torch_depth_by_column,x
 asl
 clc
 adc torch_depth_by_column+3,x
 tay
 lda torch_rounded_third,y
 sta torch_depth_by_column+1,x
 lda torch_depth_by_column+3,x
 asl
 clc
 adc torch_depth_by_column,x
 tay
 lda torch_rounded_third,y
 sta torch_depth_by_column+2,x
 jmp torch_refine_advance
torch_refine_corner:
 inx
 stx torch_probe
 jsr torch_trace_probe
 inc torch_probe
 jsr torch_trace_probe
torch_refine_advance:
 lda torch_interval
 clc
 adc #3
 sta torch_interval
 cmp #TORCH_LAST_COL
 bcc torch_refine_next
 rts

torch_add_offset:
 asl
 asl
 asl
 asl
 sta torch_depth
 bmi torch_offset_negative
 lda #0
 beq torch_offset_high
torch_offset_negative:
 lda #$ff
torch_offset_high:
 sta torch_floor_ink
 lda torch_depth
 clc
 adc pose_x,y
 sta candidate_x,y
 lda torch_floor_ink
 adc pose_x+1,y
 sta candidate_x+1,y
 rts

torch_store_hit:
 lda hit_owner
 ldx torch_probe
 sta torch_probe_owner,x
 ; Convert the Q8.8 hit depth to a saturated number of quarter cells.
 lda mul_r+1
 cmp #16
 bcs torch_depth_clipped
 asl
 asl
 ldy mul_r
 ora torch_depth_low_quarter,y
 sta torch_depth_by_column,x
 rts
torch_depth_clipped:
 lda #63
 sta torch_depth_by_column,x
 rts

torch_wall_colors:
 lda #IRIS_FIRST
 sta torch_column
 ldx #2*IRIS_FIRST
torch_wall_next:
 lda depth_hi,x
 ; At 13 cells the quarter-cell depth already exceeds the beam range.
 cmp #13
 bcs torch_wall_dim
 asl
 asl
 ldy depth_lo,x
 ora torch_depth_low_quarter,y
 sta torch_depth
 ldy torch_column
 clc
 adc torch_off_axis_cost,y
 cmp #50
 bcs torch_wall_dim
 sta torch_attenuated_depth
 lda torch_shift
 beq torch_wall_visible
 ldy torch_depth
 lda torch_column
 sec
 sbc torch_receiver_offset,y
 bcs torch_probe_nonnegative
 lda #0
torch_probe_nonnegative:
 tay
 lda torch_probe_owner,y
 cmp lower_owner,x
 beq torch_wall_visible
 lda torch_depth_by_column,y
 clc
 adc #2
 cmp torch_depth
 bcc torch_wall_dim
torch_wall_visible:
 ldy torch_attenuated_depth
 lda lower_side,x
 bne torch_wall_cross_axis
 lda torch_wall_color_0,y
 bne torch_wall_store
torch_wall_cross_axis:
 lda torch_wall_color_1,y
 bne torch_wall_store
torch_wall_dim:
 lda #TORCH_AMBIENT|11
torch_wall_store:
 ldy torch_column
 sta torch_wall_ink,y
 inx
 inx
 iny
 sty torch_column
 cpy #IRIS_END
 bne torch_wall_next
 rts

torch_paint:
 jsr torch_wall_colors
 lda torch_depth_by_column
 ldx #5
torch_depth_prefix:
 sta torch_depth_by_column-6,x
 dex
 bpl torch_depth_prefix
 jmp torch_columns

; Only replace plane ink 1 with dark ink 3 in the half-cell behind a
; shadow edge. Restore the original bytes before reusing the drawing bank.
torch_patch_first = $ed
torch_patch_limit = $ee
torch_patch_next = $ef
torch_patch_bank = $f1
torch_patch_saved_x = $f8
torch_patch_saved_y = $f9
torch_patch_id = $fa

torch_restore_half_cells:
 ldy drawbuf
 lda torch_patch_starts,y
 sta torch_patch_first
 lda torch_patch_limits,y
 sta torch_patch_limit
 lda m8_bitmap_bank,y
 sta torch_patch_bank
 ldx torch_patch_end,y
 cpx torch_patch_first
 beq torch_restore_done
torch_restore_half_next:
 dex
 lda torch_patch_lo,x
 sta outptr
 lda torch_patch_hi,x
 sta outptr+1
 ldy #0
 lda torch_patch_line0,x
 sta (outptr),y
 iny
 lda torch_patch_line1,x
 sta (outptr),y
 iny
 lda torch_patch_line2,x
 sta (outptr),y
 iny
 lda torch_patch_line3,x
 sta (outptr),y
 cpx torch_patch_first
 bne torch_restore_half_next
torch_restore_done:
 stx torch_patch_next
 ldy drawbuf
 txa
 sta torch_patch_end,y
 rts

; A = half-row index plus one, X = character column, Y = sampled depth.
torch_apply_half:
 sta torch_patch_id
 sec
 sbc #1
 lsr
 cmp iris_first_row-IRIS_FIRST,x
 bcc torch_patch_done
 cmp iris_end_row-IRIS_FIRST,x
 bcs torch_patch_done
 sty torch_patch_saved_y
 ldy torch_palette_slot
 cmp m8_wall_end,y
 bcs torch_patch_visible
 cmp m8_wall_first,y
 bcs torch_patch_skip
torch_patch_visible:
 lda torch_patch_next
 cmp torch_patch_limit
 bcs torch_patch_skip
 stx torch_patch_saved_x
 ldy torch_patch_id
 lda torch_half_lo-1,y
 clc
 adc torch_half_column_lo,x
 sta outptr
 lda torch_half_hi-1,y
 adc torch_half_column_hi,x
 ora torch_patch_bank
 sta outptr+1
 ldx torch_patch_next
 lda outptr
 sta torch_patch_lo,x
 lda outptr+1
 sta torch_patch_hi,x
 ldy #0
 lda (outptr),y
 sta torch_patch_line0,x
 asl
 and #$aa
 ora torch_patch_line0,x
 sta (outptr),y
 iny
 lda (outptr),y
 sta torch_patch_line1,x
 asl
 and #$aa
 ora torch_patch_line1,x
 sta (outptr),y
 iny
 lda (outptr),y
 sta torch_patch_line2,x
 asl
 and #$aa
 ora torch_patch_line2,x
 sta (outptr),y
 iny
 lda (outptr),y
 sta torch_patch_line3,x
 asl
 and #$aa
 ora torch_patch_line3,x
 sta (outptr),y
 inc torch_patch_next
 ldx torch_patch_saved_x
torch_patch_skip:
 ldy torch_patch_saved_y
torch_patch_done:
 rts
torch_wall_color_0:
 .byte $b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1,$b1
 .byte $b1,$b1,$b1,$b1,$b1,$b1,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf
 .byte $bf,$bf,$bf,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc
 .byte $bc,$bc
torch_wall_color_1:
 .byte $bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf
 .byte $bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf,$bf
 .byte $bf,$bf,$bf,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc,$bc
 .byte $bc,$bc
torch_off_axis_cost:
 .byte $0e,$0d,$0b,$0a,$09,$08,$07,$06,$05,$04,$03,$03,$02,$02,$01,$01
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$01,$01,$02,$02,$03,$03,$04,$05
 .byte $06,$07,$08,$09,$0a,$0b,$0d,$0e
torch_receiver_offset:
 .byte $0c,$0c,$0c,$0c,$09,$07,$06,$05,$04,$04,$03,$03,$03,$03,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
torch_depth_low_quarter:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
torch_rounded_third:
 .byte $00,$00,$01,$01,$01,$02,$02,$02,$03,$03,$03,$04,$04,$04,$05,$05
 .byte $05,$06,$06,$06,$07,$07,$07,$08,$08,$08,$09,$09,$09,$0a,$0a,$0a
 .byte $0b,$0b,$0b,$0c,$0c,$0c,$0d,$0d,$0d,$0e,$0e,$0e,$0f,$0f,$0f,$10
 .byte $10,$10,$11,$11,$11,$12,$12,$12,$13,$13,$13,$14,$14,$14,$15,$15
 .byte $15,$16,$16,$16,$17,$17,$17,$18,$18,$18,$19,$19,$19,$1a,$1a,$1a
 .byte $1b,$1b,$1b,$1c,$1c,$1c,$1d,$1d,$1d,$1e,$1e,$1e,$1f,$1f,$1f,$20
 .byte $20,$20,$21,$21,$21,$22,$22,$22,$23,$23,$23,$24,$24,$24,$25,$25
 .byte $25,$26,$26,$26,$27,$27,$27,$28,$28,$28,$29,$29,$29,$2a,$2a,$2a
 .byte $2b,$2b,$2b,$2c,$2c,$2c,$2d,$2d,$2d,$2e,$2e,$2e,$2f,$2f,$2f,$30
 .byte $30,$30,$31,$31,$31,$32,$32,$32,$33,$33,$33,$34,$34,$34,$35,$35
 .byte $35,$36,$36,$36,$37,$37,$37,$38,$38,$38,$39,$39,$39,$3a,$3a,$3a
 .byte $3b,$3b,$3b,$3c,$3c,$3c,$3d,$3d,$3d,$3e,$3e,$3e,$3f,$3f
.cerror *>$5f00,"Torch code overlaps its workspace"
*=$5f00
torch_depth_prefix_data: .fill 6,0
torch_depth_by_column: .fill 40,0
torch_wall_ink: .fill 40,TORCH_AMBIENT|11
torch_wall_cache: .fill 80,0
TORCH_WIDTH = 40
TORCH_AMBIENT = 176
torch_probe_owner: .fill TORCH_WIDTH,0
.cerror *>$6000,"Torch workspace overlaps bitmap A"
*=$8000
 .fill 120,0 ; Preserve the direction table addresses.
direction_0:
 .byte $ff,$7d,$bf,$2b,$61,$4f,$98,$a8,$34,$13,$2b,$6e,$d1,$4c,$d9,$77
 .byte $20,$d4,$90,$54,$1e,$ec,$c0,$97,$72,$50,$30,$13,$f8,$df,$c7,$b1
 .byte $9d,$8a,$78,$67,$57,$48,$39,$2c,$1f,$13,$07,$fc,$f2,$e8,$df,$d5
 .byte $cd,$c5,$bd,$b5,$ae,$a7,$a0,$9a,$94,$8e,$88,$82,$7d,$78,$73,$6f
 .byte $6a,$66,$61,$5d,$5a,$56,$52,$4f,$4b,$48,$45,$42,$3f,$3c,$39,$36
 .byte $34,$31,$2f,$2d,$2a,$28,$26,$24,$22,$20,$1f,$1d,$1b,$1a,$18,$17
 .byte $15,$14,$12,$11,$10,$0f,$0e,$0d,$0c,$0b,$0a,$09,$08,$07,$06,$06
 .byte $05,$04,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$01,$01,$01,$02,$02,$02,$03,$03,$04,$04
 .byte $05,$06,$06,$07,$08,$09,$0a,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$14
 .byte $15,$17,$18,$1a,$1b,$1d,$1f,$20,$22,$24,$26,$28,$2a,$2d,$2f,$31
 .byte $34,$36,$39,$3c,$3f,$42,$45,$48,$4b,$4f,$52,$56,$5a,$5d,$61,$66
 .byte $6a,$6f,$73,$78,$7d,$82,$88,$8e,$94,$9a,$a0,$a7,$ae,$b5,$bd,$c5
 .byte $cd,$d5,$df,$e8,$f2,$fc,$07,$13,$1f,$2c,$39,$48,$57,$67,$78,$8a
 .byte $9d,$b1,$c7,$df,$f8,$13,$30,$50,$72,$97,$c0,$ec,$1e,$54,$90,$d4
 .byte $20,$77,$d9,$4c,$d1,$6e,$2b,$13,$34,$a8,$98,$4f,$61,$2b,$bf,$7d
 .byte $ff,$7d,$bf,$2b,$61,$4f,$98,$a8,$34,$13,$2b,$6e,$d1,$4c,$d9,$77
 .byte $20,$d4,$90,$54,$1e,$ec,$c0,$97,$72,$50,$30,$13,$f8,$df,$c7,$b1
 .byte $9d,$8a,$78,$67,$57,$48,$39,$2c,$1f,$13,$07,$fc,$f2,$e8,$df,$d5
 .byte $cd,$c5,$bd,$b5,$ae,$a7,$a0,$9a,$94,$8e,$88,$82,$7d,$78,$73,$6f
 .byte $6a,$66,$61,$5d,$5a,$56,$52,$4f,$4b,$48,$45,$42,$3f,$3c,$39,$36
 .byte $34,$31,$2f,$2d,$2a,$28,$26,$24,$22,$20,$1f,$1d,$1b,$1a,$18,$17
 .byte $15,$14,$12,$11,$10,$0f,$0e,$0d,$0c,$0b,$0a,$09,$08,$07,$06,$06
 .byte $05,$04,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$01,$01,$01,$02,$02,$02,$03,$03,$04,$04
 .byte $05,$06,$06,$07,$08,$09,$0a,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$14
 .byte $15,$17,$18,$1a,$1b,$1d,$1f,$20,$22,$24,$26,$28,$2a,$2d,$2f,$31
 .byte $34,$36,$39,$3c,$3f,$42,$45,$48,$4b,$4f,$52,$56,$5a,$5d,$61,$66
 .byte $6a,$6f,$73,$78,$7d,$82,$88,$8e,$94,$9a,$a0,$a7,$ae,$b5,$bd,$c5
 .byte $cd,$d5,$df,$e8,$f2,$fc,$07,$13,$1f,$2c,$39,$48,$57,$67,$78,$8a
 .byte $9d,$b1,$c7,$df,$f8,$13,$30,$50,$72,$97,$c0,$ec,$1e,$54,$90,$d4
 .byte $20,$77,$d9,$4c,$d1,$6e,$2b,$13,$34,$a8,$98,$4f,$61,$2b,$bf,$7d
direction_1:
 .byte $ff,$51,$28,$1b,$14,$10,$0d,$0b,$0a,$09,$08,$07,$06,$06,$05,$05
 .byte $05,$04,$04,$04,$04,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$04,$04,$04,$04
 .byte $05,$05,$05,$06,$06,$07,$08,$09,$0a,$0b,$0d,$10,$14,$1b,$28,$51
 .byte $ff,$51,$28,$1b,$14,$10,$0d,$0b,$0a,$09,$08,$07,$06,$06,$05,$05
 .byte $05,$04,$04,$04,$04,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$04,$04,$04,$04
 .byte $05,$05,$05,$06,$06,$07,$08,$09,$0a,$0b,$0d,$10,$14,$1b,$28,$51
direction_2:
 .byte $00,$00,$00,$00,$00,$00,$01,$01,$01,$02,$02,$02,$03,$03,$04,$04
 .byte $05,$06,$06,$07,$08,$09,$0a,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$14
 .byte $15,$17,$18,$1a,$1b,$1d,$1f,$20,$22,$24,$26,$28,$2a,$2d,$2f,$31
 .byte $34,$36,$39,$3c,$3f,$42,$45,$48,$4b,$4f,$52,$56,$5a,$5d,$61,$66
 .byte $6a,$6f,$73,$78,$7d,$82,$88,$8e,$94,$9a,$a0,$a7,$ae,$b5,$bd,$c5
 .byte $cd,$d5,$df,$e8,$f2,$fc,$07,$13,$1f,$2c,$39,$48,$57,$67,$78,$8a
 .byte $9d,$b1,$c7,$df,$f8,$13,$30,$50,$72,$97,$c0,$ec,$1e,$54,$90,$d4
 .byte $20,$77,$d9,$4c,$d1,$6e,$2b,$13,$34,$a8,$98,$4f,$61,$2b,$bf,$7d
 .byte $ff,$7d,$bf,$2b,$61,$4f,$98,$a8,$34,$13,$2b,$6e,$d1,$4c,$d9,$77
 .byte $20,$d4,$90,$54,$1e,$ec,$c0,$97,$72,$50,$30,$13,$f8,$df,$c7,$b1
 .byte $9d,$8a,$78,$67,$57,$48,$39,$2c,$1f,$13,$07,$fc,$f2,$e8,$df,$d5
 .byte $cd,$c5,$bd,$b5,$ae,$a7,$a0,$9a,$94,$8e,$88,$82,$7d,$78,$73,$6f
 .byte $6a,$66,$61,$5d,$5a,$56,$52,$4f,$4b,$48,$45,$42,$3f,$3c,$39,$36
 .byte $34,$31,$2f,$2d,$2a,$28,$26,$24,$22,$20,$1f,$1d,$1b,$1a,$18,$17
 .byte $15,$14,$12,$11,$10,$0f,$0e,$0d,$0c,$0b,$0a,$09,$08,$07,$06,$06
 .byte $05,$04,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$01,$01,$01,$02,$02,$02,$03,$03,$04,$04
 .byte $05,$06,$06,$07,$08,$09,$0a,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$14
 .byte $15,$17,$18,$1a,$1b,$1d,$1f,$20,$22,$24,$26,$28,$2a,$2d,$2f,$31
 .byte $34,$36,$39,$3c,$3f,$42,$45,$48,$4b,$4f,$52,$56,$5a,$5d,$61,$66
 .byte $6a,$6f,$73,$78,$7d,$82,$88,$8e,$94,$9a,$a0,$a7,$ae,$b5,$bd,$c5
 .byte $cd,$d5,$df,$e8,$f2,$fc,$07,$13,$1f,$2c,$39,$48,$57,$67,$78,$8a
 .byte $9d,$b1,$c7,$df,$f8,$13,$30,$50,$72,$97,$c0,$ec,$1e,$54,$90,$d4
 .byte $20,$77,$d9,$4c,$d1,$6e,$2b,$13,$34,$a8,$98,$4f,$61,$2b,$bf,$7d
 .byte $ff,$7d,$bf,$2b,$61,$4f,$98,$a8,$34,$13,$2b,$6e,$d1,$4c,$d9,$77
 .byte $20,$d4,$90,$54,$1e,$ec,$c0,$97,$72,$50,$30,$13,$f8,$df,$c7,$b1
 .byte $9d,$8a,$78,$67,$57,$48,$39,$2c,$1f,$13,$07,$fc,$f2,$e8,$df,$d5
 .byte $cd,$c5,$bd,$b5,$ae,$a7,$a0,$9a,$94,$8e,$88,$82,$7d,$78,$73,$6f
 .byte $6a,$66,$61,$5d,$5a,$56,$52,$4f,$4b,$48,$45,$42,$3f,$3c,$39,$36
 .byte $34,$31,$2f,$2d,$2a,$28,$26,$24,$22,$20,$1f,$1d,$1b,$1a,$18,$17
 .byte $15,$14,$12,$11,$10,$0f,$0e,$0d,$0c,$0b,$0a,$09,$08,$07,$06,$06
 .byte $05,$04,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00,$00,$00,$00,$00
direction_3:
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$04,$04,$04,$04
 .byte $05,$05,$05,$06,$06,$07,$08,$09,$0a,$0b,$0d,$10,$14,$1b,$28,$51
 .byte $ff,$51,$28,$1b,$14,$10,$0d,$0b,$0a,$09,$08,$07,$06,$06,$05,$05
 .byte $05,$04,$04,$04,$04,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$04,$04,$04,$04
 .byte $05,$05,$05,$06,$06,$07,$08,$09,$0a,$0b,$0d,$10,$14,$1b,$28,$51
 .byte $ff,$51,$28,$1b,$14,$10,$0d,$0b,$0a,$09,$08,$07,$06,$06,$05,$05
 .byte $05,$04,$04,$04,$04,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
direction_8:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
ray_offset_lo:
 .byte $c7,$c7,$c9,$c9,$cb,$cb,$cd,$cd,$d0,$d0,$d2,$d2,$d5,$d5,$d7,$d7
 .byte $da,$da,$dd,$dd,$e0,$e0,$e3,$e3,$e6,$e6,$ea,$ea,$ed,$ed,$f0,$f0
 .byte $f4,$f4,$f7,$f7,$fb,$fb,$fe,$fe,$02,$02,$05,$05,$09,$09,$0c,$0c
 .byte $10,$10,$13,$13,$16,$16,$1a,$1a,$1d,$1d,$20,$20,$23,$23,$26,$26
 .byte $29,$29,$2b,$2b,$2e,$2e,$30,$30,$33,$33,$35,$35,$37,$37,$39,$39
ray_offset_hi:
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
ray_cos:
 .byte $c4,$c4,$c8,$c8,$cc,$cc,$cf,$cf,$d5,$d5,$d8,$d8,$dd,$dd,$e0,$e0
 .byte $e5,$e5,$e9,$e9,$ed,$ed,$f0,$f0,$f3,$f3,$f7,$f7,$f9,$f9,$fb,$fb
 .byte $fd,$fd,$fe,$fe,$00,$00,$00,$00,$00,$00,$00,$00,$fe,$fe,$fd,$fd
 .byte $fb,$fb,$f9,$f9,$f7,$f7,$f3,$f3,$f0,$f0,$ed,$ed,$e9,$e9,$e5,$e5
 .byte $e0,$e0,$dd,$dd,$d8,$d8,$d5,$d5,$cf,$cf,$cc,$cc,$c8,$c8,$c4,$c4
ray_cos_axis:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$01,$01,$01,$01,$01,$01,$01,$01,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
movement_x:
 .byte $00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
 .byte $04,$04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
 .byte $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
 .byte $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$04,$04,$04,$04,$04
 .byte $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe
 .byte $fe,$fe,$fe,$fe,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd
 .byte $fd,$fd,$fd,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc
 .byte $fc,$fc,$fc,$fc,$fc,$fc,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb
 .byte $fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb
 .byte $fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fc,$fc,$fc,$fc,$fc
 .byte $fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fd,$fd
 .byte $fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fe,$fe,$fe
 .byte $fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$00,$00,$00,$00,$00,$00
movement_y:
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
 .byte $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$04,$04,$04,$04,$04
 .byte $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe
 .byte $fe,$fe,$fe,$fe,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd
 .byte $fd,$fd,$fd,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc
 .byte $fc,$fc,$fc,$fc,$fc,$fc,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb
 .byte $fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa,$fa
 .byte $fa,$fa,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb
 .byte $fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fb,$fc,$fc,$fc,$fc,$fc
 .byte $fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fc,$fd,$fd
 .byte $fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fd,$fe,$fe,$fe
 .byte $fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$fe,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
 .byte $04,$04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
 .byte $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
auto_keys:
 .byte $00
auto_duration_lo:
 .byte $01
auto_duration_hi:
 .byte $00
 .align 256
quarter_lo:
 .byte $00,$00,$01,$02,$04,$06,$09,$0c,$10,$14,$19,$1e,$24,$2a,$31,$38
 .byte $40,$48,$51,$5a,$64,$6e,$79,$84,$90,$9c,$a9,$b6,$c4,$d2,$e1,$f0
 .byte $00,$10,$21,$32,$44,$56,$69,$7c,$90,$a4,$b9,$ce,$e4,$fa,$11,$28
 .byte $40,$58,$71,$8a,$a4,$be,$d9,$f4,$10,$2c,$49,$66,$84,$a2,$c1,$e0
 .byte $00,$20,$41,$62,$84,$a6,$c9,$ec,$10,$34,$59,$7e,$a4,$ca,$f1,$18
 .byte $40,$68,$91,$ba,$e4,$0e,$39,$64,$90,$bc,$e9,$16,$44,$72,$a1,$d0
 .byte $00,$30,$61,$92,$c4,$f6,$29,$5c,$90,$c4,$f9,$2e,$64,$9a,$d1,$08
 .byte $40,$78,$b1,$ea,$24,$5e,$99,$d4,$10,$4c,$89,$c6,$04,$42,$81,$c0
 .byte $00,$40,$81,$c2,$04,$46,$89,$cc,$10,$54,$99,$de,$24,$6a,$b1,$f8
 .byte $40,$88,$d1,$1a,$64,$ae,$f9,$44,$90,$dc,$29,$76,$c4,$12,$61,$b0
 .byte $00,$50,$a1,$f2,$44,$96,$e9,$3c,$90,$e4,$39,$8e,$e4,$3a,$91,$e8
 .byte $40,$98,$f1,$4a,$a4,$fe,$59,$b4,$10,$6c,$c9,$26,$84,$e2,$41,$a0
 .byte $00,$60,$c1,$22,$84,$e6,$49,$ac,$10,$74,$d9,$3e,$a4,$0a,$71,$d8
 .byte $40,$a8,$11,$7a,$e4,$4e,$b9,$24,$90,$fc,$69,$d6,$44,$b2,$21,$90
 .byte $00,$70,$e1,$52,$c4,$36,$a9,$1c,$90,$04,$79,$ee,$64,$da,$51,$c8
 .byte $40,$b8,$31,$aa,$24,$9e,$19,$94,$10,$8c,$09,$86,$04,$82,$01,$80
 .byte $00,$80,$01,$82,$04,$86,$09,$8c,$10,$94,$19,$9e,$24,$aa,$31,$b8
 .byte $40,$c8,$51,$da,$64,$ee,$79,$04,$90,$1c,$a9,$36,$c4,$52,$e1,$70
 .byte $00,$90,$21,$b2,$44,$d6,$69,$fc,$90,$24,$b9,$4e,$e4,$7a,$11,$a8
 .byte $40,$d8,$71,$0a,$a4,$3e,$d9,$74,$10,$ac,$49,$e6,$84,$22,$c1,$60
 .byte $00,$a0,$41,$e2,$84,$26,$c9,$6c,$10,$b4,$59,$fe,$a4,$4a,$f1,$98
 .byte $40,$e8,$91,$3a,$e4,$8e,$39,$e4,$90,$3c,$e9,$96,$44,$f2,$a1,$50
 .byte $00,$b0,$61,$12,$c4,$76,$29,$dc,$90,$44,$f9,$ae,$64,$1a,$d1,$88
 .byte $40,$f8,$b1,$6a,$24,$de,$99,$54,$10,$cc,$89,$46,$04,$c2,$81,$40
 .byte $00,$c0,$81,$42,$04,$c6,$89,$4c,$10,$d4,$99,$5e,$24,$ea,$b1,$78
 .byte $40,$08,$d1,$9a,$64,$2e,$f9,$c4,$90,$5c,$29,$f6,$c4,$92,$61,$30
 .byte $00,$d0,$a1,$72,$44,$16,$e9,$bc,$90,$64,$39,$0e,$e4,$ba,$91,$68
 .byte $40,$18,$f1,$ca,$a4,$7e,$59,$34,$10,$ec,$c9,$a6,$84,$62,$41,$20
 .byte $00,$e0,$c1,$a2,$84,$66,$49,$2c,$10,$f4,$d9,$be,$a4,$8a,$71,$58
 .byte $40,$28,$11,$fa,$e4,$ce,$b9,$a4,$90,$7c,$69,$56,$44,$32,$21,$10
 .byte $00,$f0,$e1,$d2,$c4,$b6,$a9,$9c,$90,$84,$79,$6e,$64,$5a,$51,$48
 .byte $40,$38,$31,$2a,$24,$1e,$19,$14,$10,$0c,$09,$06,$04,$02,$01,$00
quarter_hi:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $04,$04,$04,$04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05,$05,$06
 .byte $06,$06,$06,$06,$06,$07,$07,$07,$07,$07,$07,$08,$08,$08,$08,$08
 .byte $09,$09,$09,$09,$09,$09,$0a,$0a,$0a,$0a,$0a,$0b,$0b,$0b,$0b,$0c
 .byte $0c,$0c,$0c,$0c,$0d,$0d,$0d,$0d,$0e,$0e,$0e,$0e,$0f,$0f,$0f,$0f
 .byte $10,$10,$10,$10,$11,$11,$11,$11,$12,$12,$12,$12,$13,$13,$13,$13
 .byte $14,$14,$14,$15,$15,$15,$15,$16,$16,$16,$17,$17,$17,$18,$18,$18
 .byte $19,$19,$19,$19,$1a,$1a,$1a,$1b,$1b,$1b,$1c,$1c,$1c,$1d,$1d,$1d
 .byte $1e,$1e,$1e,$1f,$1f,$1f,$20,$20,$21,$21,$21,$22,$22,$22,$23,$23
 .byte $24,$24,$24,$25,$25,$25,$26,$26,$27,$27,$27,$28,$28,$29,$29,$29
 .byte $2a,$2a,$2b,$2b,$2b,$2c,$2c,$2d,$2d,$2d,$2e,$2e,$2f,$2f,$30,$30
 .byte $31,$31,$31,$32,$32,$33,$33,$34,$34,$35,$35,$35,$36,$36,$37,$37
 .byte $38,$38,$39,$39,$3a,$3a,$3b,$3b,$3c,$3c,$3d,$3d,$3e,$3e,$3f,$3f
 .byte $40,$40,$41,$41,$42,$42,$43,$43,$44,$44,$45,$45,$46,$46,$47,$47
 .byte $48,$48,$49,$49,$4a,$4a,$4b,$4c,$4c,$4d,$4d,$4e,$4e,$4f,$4f,$50
 .byte $51,$51,$52,$52,$53,$53,$54,$54,$55,$56,$56,$57,$57,$58,$59,$59
 .byte $5a,$5a,$5b,$5c,$5c,$5d,$5d,$5e,$5f,$5f,$60,$60,$61,$62,$62,$63
 .byte $64,$64,$65,$65,$66,$67,$67,$68,$69,$69,$6a,$6a,$6b,$6c,$6c,$6d
 .byte $6e,$6e,$6f,$70,$70,$71,$72,$72,$73,$74,$74,$75,$76,$76,$77,$78
 .byte $79,$79,$7a,$7b,$7b,$7c,$7d,$7d,$7e,$7f,$7f,$80,$81,$82,$82,$83
 .byte $84,$84,$85,$86,$87,$87,$88,$89,$8a,$8a,$8b,$8c,$8d,$8d,$8e,$8f
 .byte $90,$90,$91,$92,$93,$93,$94,$95,$96,$96,$97,$98,$99,$99,$9a,$9b
 .byte $9c,$9d,$9d,$9e,$9f,$a0,$a0,$a1,$a2,$a3,$a4,$a4,$a5,$a6,$a7,$a8
 .byte $a9,$a9,$aa,$ab,$ac,$ad,$ad,$ae,$af,$b0,$b1,$b2,$b2,$b3,$b4,$b5
 .byte $b6,$b7,$b7,$b8,$b9,$ba,$bb,$bc,$bd,$bd,$be,$bf,$c0,$c1,$c2,$c3
 .byte $c4,$c4,$c5,$c6,$c7,$c8,$c9,$ca,$cb,$cb,$cc,$cd,$ce,$cf,$d0,$d1
 .byte $d2,$d3,$d4,$d4,$d5,$d6,$d7,$d8,$d9,$da,$db,$dc,$dd,$de,$df,$e0
 .byte $e1,$e1,$e2,$e3,$e4,$e5,$e6,$e7,$e8,$e9,$ea,$eb,$ec,$ed,$ee,$ef
 .byte $f0,$f1,$f2,$f3,$f4,$f5,$f6,$f7,$f8,$f9,$fa,$fb,$fc,$fd,$fe,$ff
difference_lo:
 .byte $80,$01,$82,$04,$86,$09,$8c,$10,$94,$19,$9e,$24,$aa,$31,$b8,$40
 .byte $c8,$51,$da,$64,$ee,$79,$04,$90,$1c,$a9,$36,$c4,$52,$e1,$70,$00
 .byte $90,$21,$b2,$44,$d6,$69,$fc,$90,$24,$b9,$4e,$e4,$7a,$11,$a8,$40
 .byte $d8,$71,$0a,$a4,$3e,$d9,$74,$10,$ac,$49,$e6,$84,$22,$c1,$60,$00
 .byte $a0,$41,$e2,$84,$26,$c9,$6c,$10,$b4,$59,$fe,$a4,$4a,$f1,$98,$40
 .byte $e8,$91,$3a,$e4,$8e,$39,$e4,$90,$3c,$e9,$96,$44,$f2,$a1,$50,$00
 .byte $b0,$61,$12,$c4,$76,$29,$dc,$90,$44,$f9,$ae,$64,$1a,$d1,$88,$40
 .byte $f8,$b1,$6a,$24,$de,$99,$54,$10,$cc,$89,$46,$04,$c2,$81,$40,$00
 .byte $c0,$81,$42,$04,$c6,$89,$4c,$10,$d4,$99,$5e,$24,$ea,$b1,$78,$40
 .byte $08,$d1,$9a,$64,$2e,$f9,$c4,$90,$5c,$29,$f6,$c4,$92,$61,$30,$00
 .byte $d0,$a1,$72,$44,$16,$e9,$bc,$90,$64,$39,$0e,$e4,$ba,$91,$68,$40
 .byte $18,$f1,$ca,$a4,$7e,$59,$34,$10,$ec,$c9,$a6,$84,$62,$41,$20,$00
 .byte $e0,$c1,$a2,$84,$66,$49,$2c,$10,$f4,$d9,$be,$a4,$8a,$71,$58,$40
 .byte $28,$11,$fa,$e4,$ce,$b9,$a4,$90,$7c,$69,$56,$44,$32,$21,$10,$00
 .byte $f0,$e1,$d2,$c4,$b6,$a9,$9c,$90,$84,$79,$6e,$64,$5a,$51,$48,$40
 .byte $38,$31,$2a,$24,$1e,$19,$14,$10,$0c,$09,$06,$04,$02,$01,$00,$00
 .byte $00,$01,$02,$04,$06,$09,$0c,$10,$14,$19,$1e,$24,$2a,$31,$38,$40
 .byte $48,$51,$5a,$64,$6e,$79,$84,$90,$9c,$a9,$b6,$c4,$d2,$e1,$f0,$00
 .byte $10,$21,$32,$44,$56,$69,$7c,$90,$a4,$b9,$ce,$e4,$fa,$11,$28,$40
 .byte $58,$71,$8a,$a4,$be,$d9,$f4,$10,$2c,$49,$66,$84,$a2,$c1,$e0,$00
 .byte $20,$41,$62,$84,$a6,$c9,$ec,$10,$34,$59,$7e,$a4,$ca,$f1,$18,$40
 .byte $68,$91,$ba,$e4,$0e,$39,$64,$90,$bc,$e9,$16,$44,$72,$a1,$d0,$00
 .byte $30,$61,$92,$c4,$f6,$29,$5c,$90,$c4,$f9,$2e,$64,$9a,$d1,$08,$40
 .byte $78,$b1,$ea,$24,$5e,$99,$d4,$10,$4c,$89,$c6,$04,$42,$81,$c0,$00
 .byte $40,$81,$c2,$04,$46,$89,$cc,$10,$54,$99,$de,$24,$6a,$b1,$f8,$40
 .byte $88,$d1,$1a,$64,$ae,$f9,$44,$90,$dc,$29,$76,$c4,$12,$61,$b0,$00
 .byte $50,$a1,$f2,$44,$96,$e9,$3c,$90,$e4,$39,$8e,$e4,$3a,$91,$e8,$40
 .byte $98,$f1,$4a,$a4,$fe,$59,$b4,$10,$6c,$c9,$26,$84,$e2,$41,$a0,$00
 .byte $60,$c1,$22,$84,$e6,$49,$ac,$10,$74,$d9,$3e,$a4,$0a,$71,$d8,$40
 .byte $a8,$11,$7a,$e4,$4e,$b9,$24,$90,$fc,$69,$d6,$44,$b2,$21,$90,$00
 .byte $70,$e1,$52,$c4,$36,$a9,$1c,$90,$04,$79,$ee,$64,$da,$51,$c8,$40
 .byte $b8,$31,$aa,$24,$9e,$19,$94,$10,$8c,$09,$86,$04,$82,$01,$80,$00
difference_hi:
 .byte $3f,$3f,$3e,$3e,$3d,$3d,$3c,$3c,$3b,$3b,$3a,$3a,$39,$39,$38,$38
 .byte $37,$37,$36,$36,$35,$35,$35,$34,$34,$33,$33,$32,$32,$31,$31,$31
 .byte $30,$30,$2f,$2f,$2e,$2e,$2d,$2d,$2d,$2c,$2c,$2b,$2b,$2b,$2a,$2a
 .byte $29,$29,$29,$28,$28,$27,$27,$27,$26,$26,$25,$25,$25,$24,$24,$24
 .byte $23,$23,$22,$22,$22,$21,$21,$21,$20,$20,$1f,$1f,$1f,$1e,$1e,$1e
 .byte $1d,$1d,$1d,$1c,$1c,$1c,$1b,$1b,$1b,$1a,$1a,$1a,$19,$19,$19,$19
 .byte $18,$18,$18,$17,$17,$17,$16,$16,$16,$15,$15,$15,$15,$14,$14,$14
 .byte $13,$13,$13,$13,$12,$12,$12,$12,$11,$11,$11,$11,$10,$10,$10,$10
 .byte $0f,$0f,$0f,$0f,$0e,$0e,$0e,$0e,$0d,$0d,$0d,$0d,$0c,$0c,$0c,$0c
 .byte $0c,$0b,$0b,$0b,$0b,$0a,$0a,$0a,$0a,$0a,$09,$09,$09,$09,$09,$09
 .byte $08,$08,$08,$08,$08,$07,$07,$07,$07,$07,$07,$06,$06,$06,$06,$06
 .byte $06,$05,$05,$05,$05,$05,$05,$05,$04,$04,$04,$04,$04,$04,$04,$04
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$03,$03,$03,$03,$03,$03,$03,$03,$04
 .byte $04,$04,$04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05,$05,$06,$06
 .byte $06,$06,$06,$06,$07,$07,$07,$07,$07,$07,$08,$08,$08,$08,$08,$09
 .byte $09,$09,$09,$09,$09,$0a,$0a,$0a,$0a,$0a,$0b,$0b,$0b,$0b,$0c,$0c
 .byte $0c,$0c,$0c,$0d,$0d,$0d,$0d,$0e,$0e,$0e,$0e,$0f,$0f,$0f,$0f,$10
 .byte $10,$10,$10,$11,$11,$11,$11,$12,$12,$12,$12,$13,$13,$13,$13,$14
 .byte $14,$14,$15,$15,$15,$15,$16,$16,$16,$17,$17,$17,$18,$18,$18,$19
 .byte $19,$19,$19,$1a,$1a,$1a,$1b,$1b,$1b,$1c,$1c,$1c,$1d,$1d,$1d,$1e
 .byte $1e,$1e,$1f,$1f,$1f,$20,$20,$21,$21,$21,$22,$22,$22,$23,$23,$24
 .byte $24,$24,$25,$25,$25,$26,$26,$27,$27,$27,$28,$28,$29,$29,$29,$2a
 .byte $2a,$2b,$2b,$2b,$2c,$2c,$2d,$2d,$2d,$2e,$2e,$2f,$2f,$30,$30,$31
 .byte $31,$31,$32,$32,$33,$33,$34,$34,$35,$35,$35,$36,$36,$37,$37,$38
 .byte $38,$39,$39,$3a,$3a,$3b,$3b,$3c,$3c,$3d,$3d,$3e,$3e,$3f,$3f,$40
 .align 256
wall_ids:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$04,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$04,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$04,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$04,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$04,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$04,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$03,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$02
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$05,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$05,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$05,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$05,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$05,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$05,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$09,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$09,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$09,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$09,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$09,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$09,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$0a,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$0c,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$07,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$08,$00,$00,$00,$00,$00,$00,$00,$00,$0b
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$08,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$08,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$08,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$08,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$08,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$0d,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$0e,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$0f,$0f,$0f,$00,$00,$00,$00,$00,$00,$00,$00,$10
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$11,$11,$11,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$12,$12,$12,$12,$12,$12,$12,$12,$12
 .byte $12,$12,$12,$12,$12,$12,$12,$12,$12,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$13,$13,$13,$13,$13,$13,$13
 .byte $13,$13,$13,$13,$13,$13,$13,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$14,$14,$14,$14,$14,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$15,$15,$15,$15,$15,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$16,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$17,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$18
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .align 256
wall_top:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$01,$02,$03,$04,$05,$06,$07,$08,$0a,$0b,$0b
 .byte $0c,$0d,$0e,$0f,$10,$11,$12,$13,$13,$14,$15,$16,$17,$17,$18,$19
 .byte $19,$1a,$1b,$1c,$1c,$1d,$1d,$1e,$1f,$1f,$20,$20,$21,$22,$22,$23
 .byte $23,$24,$24,$25,$25,$26,$26,$27,$27,$28,$28,$29,$29,$2a,$2a,$2a
 .byte $2b,$2b,$2c,$2c,$2d,$2d,$2d,$2e,$2e,$2e,$2f,$2f,$30,$30,$30,$31
 .byte $31,$31,$32,$32,$32,$33,$33,$33,$34,$34,$34,$34,$35,$35,$35,$36
 .byte $36,$36,$37,$37,$37,$37,$38,$38,$38,$38,$39,$39,$39,$39,$3a,$3a
 .byte $3a,$3a,$3b,$3b,$3b,$3b,$3b,$3c,$3c,$3c,$3c,$3d,$3d,$3d,$3d,$3d
 .byte $3e,$3e,$3e,$3e,$3e,$3f,$3f,$3f,$3f,$3f,$40,$40,$40,$40,$40,$40
 .byte $41,$41,$41,$41,$41,$42,$42,$42,$42,$42,$42,$42,$43,$43,$43,$43
 .byte $43,$43,$44,$44,$44,$44,$44,$44,$44,$45,$45,$45,$45,$45,$45,$45
 .byte $46,$46,$46,$46,$46,$46,$46,$46,$47,$47,$47,$47,$47,$47,$47,$47
 .byte $48,$48,$48,$48,$48,$48,$48,$48,$49,$49,$49,$49,$49,$49,$49,$49
 .byte $49,$49,$4a,$4a,$4a,$4a,$4a,$4a,$4a,$4a,$4a,$4b,$4b,$4b,$4b,$4b
 .byte $4b,$4b,$4b,$4b,$4b,$4b,$4c,$4c,$4c,$4c,$4c,$4c,$4c,$4c,$4c,$4c
 .byte $4c,$4d,$4d,$4d,$4d,$4d,$4d,$4d,$4d,$4d,$4d,$4d,$4d,$4e,$4e,$4e
 .byte $4e,$4e,$4e,$4e,$4e,$4e,$4e,$4e,$4e,$4e,$4f,$4f,$4f,$4f,$4f,$4f
 .byte $4f,$4f,$4f,$4f,$4f,$4f,$4f,$4f,$4f,$50,$50,$50,$50,$50,$50,$50
 .byte $50,$50,$50,$50,$50,$50,$50,$50,$51,$51,$51,$51,$51,$51,$51,$51
 .byte $51,$51,$51,$51,$51,$51,$51,$51,$51,$52,$52,$52,$52,$52,$52,$52
 .byte $52,$52,$52,$52,$52,$52,$52,$52,$52,$52,$52,$53,$53,$53,$53,$53
 .byte $53,$53,$53,$53,$53,$53,$53,$53,$53,$53,$53,$53,$53,$53,$53,$54
 .byte $54,$54,$54,$54,$54,$54,$54,$54,$54,$54,$54,$54,$54,$54,$54,$54
 .byte $54,$54,$54,$54,$54,$55,$55,$55,$55,$55,$55,$55,$55,$55,$55,$55
 .byte $55,$55,$55,$55,$55,$55,$55,$55,$55,$55,$55,$55,$55,$55,$56,$56
 .byte $56,$56,$56,$56,$56,$56,$56,$56,$56,$56,$56,$56,$56,$56,$56,$56
 .byte $56,$56,$56,$56,$56,$56,$56,$56,$56,$57,$57,$57,$57,$57,$57,$57
 .byte $57,$57,$57,$57,$57,$57,$57,$57,$57,$57,$57,$57,$57,$57,$57,$57
 .byte $57,$57,$57,$57,$57,$57,$57,$58,$58,$58,$58,$58,$58,$58,$58,$58
 .byte $58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$58
 .byte $58,$58,$58,$58,$58,$58,$58,$58,$58,$58,$59,$59,$59,$59,$59,$59
 .byte $59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59
 .byte $59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59,$59
 .byte $59,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a
 .byte $5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a
 .byte $5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5a,$5b,$5b
 .byte $5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b
 .byte $5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b
 .byte $5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b,$5b
 .byte $5b,$5b,$5b,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c
 .byte $5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c
 .byte $5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c
 .byte $5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c,$5c
 .byte $5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d
 .byte $5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d
 .byte $5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d
 .byte $5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d
 .byte $5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5e,$5e,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f
 .byte $5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f
 .byte $5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f
 .byte $5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f
 .byte $5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f
 .byte $5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f,$5f
wall_bottom:
 .byte $d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0
 .byte $d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$d0,$cf,$cc,$c9,$c5
 .byte $c3,$c0,$bd,$bb,$b9,$b7,$b4,$b3,$b1,$af,$ad,$ac,$aa,$a9,$a7,$a6
 .byte $a5,$a3,$a2,$a1,$a0,$9f,$9e,$9d,$9c,$9b,$9a,$99,$99,$98,$97,$96
 .byte $96,$95,$94,$94,$93,$92,$92,$91,$91,$90,$90,$8f,$8e,$8e,$8e,$8d
 .byte $8d,$8c,$8c,$8b,$8b,$8a,$8a,$8a,$89,$89,$89,$88,$88,$87,$87,$87
 .byte $87,$86,$86,$86,$85,$85,$85,$84,$84,$84,$84,$83,$83,$83,$83,$82
 .byte $82,$82,$82,$81,$81,$81,$81,$81,$80,$80,$80,$80,$80,$7f,$7f,$7f
 .byte $7f,$7f,$7f,$7e,$7e,$7e,$7e,$7e,$7e,$7d,$7d,$7d,$7d,$7d,$7d,$7d
 .byte $7c,$7c,$7c,$7c,$7c,$7c,$7c,$7b,$7b,$7b,$7b,$7b,$7b,$7b,$7b,$7a
 .byte $7a,$7a,$7a,$7a,$7a,$7a,$7a,$7a,$79,$79,$79,$79,$79,$79,$79,$79
 .byte $79,$79,$78,$78,$78,$78,$78,$78,$78,$78,$78,$78,$78,$78,$77,$77
 .byte $77,$77,$77,$77,$77,$77,$77,$77,$77,$77,$77,$76,$76,$76,$76,$76
 .byte $76,$76,$76,$76,$76,$76,$76,$76,$76,$76,$75,$75,$75,$75,$75,$75
 .byte $75,$75,$75,$75,$75,$75,$75,$75,$75,$75,$75,$75,$74,$74,$74,$74
 .byte $74,$74,$74,$74,$74,$74,$74,$74,$74,$74,$74,$74,$74,$74,$74,$74
 .byte $73,$73,$73,$73,$73,$73,$73,$73,$73,$73,$73,$73,$73,$73,$73,$73
 .byte $73,$73,$73,$73,$73,$73,$73,$73,$72,$72,$72,$72,$72,$72,$72,$72
 .byte $72,$72,$72,$72,$72,$72,$72,$72,$72,$72,$72,$72,$72,$72,$72,$72
 .byte $72,$72,$72,$72,$72,$72,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71
 .byte $71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$71
 .byte $71,$71,$71,$71,$71,$71,$71,$71,$71,$71,$70,$70,$70,$70,$70,$70
 .byte $70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70
 .byte $70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70
 .byte $70,$70,$70,$70,$70,$70,$70,$70,$70,$6f,$6f,$6f,$6f,$6f,$6f,$6f
 .byte $6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f
 .byte $6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f
 .byte $6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f
 .byte $6f,$6f,$6f,$6f,$6f,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e
 .byte $6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e
 .byte $6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e
 .byte $6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e
 .byte $6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e
 .byte $6e,$6e,$6e,$6e,$6e,$6e,$6e,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
reserved_payload:
m8_wall_shade: .fill 80,0
torch_palette_cache_0: .fill 80,0
torch_palette_cache_1: .fill 80,0
torch_palette_cache_2: .fill 80,0
torch_bits_0_1:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$01,$01,$03,$03,$83,$87,$87,$87,$87,$8f
 .byte $8f,$8f,$8f,$8f,$9f,$9f,$df,$df,$df,$df,$ff,$ff,$ff,$ff,$ff,$ff
 .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
torch_bits_1_2:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$08,$08,$08,$0c
 .byte $0c,$0c,$0c,$0e,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f
 .byte $0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f
 .byte $0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f
torch_bits_1_3:
 .byte $00,$00,$00,$00,$00,$00,$00,$40,$40,$60,$70,$70,$70,$70,$70,$70
 .byte $70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70
 .byte $70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70
 .byte $70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70,$70
torch_bits_2_4:
 .byte $00,$00,$00,$00,$00,$04,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
 .byte $07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
 .byte $07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
 .byte $07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
torch_columns:
 ldy drawbuf
 lda m8_slot_bank,y
 sta torch_palette_slot
 lda torch_write_dark_lo,y
 sta torch_call_dark+1
 lda torch_write_dark_hi,y
 sta torch_call_dark+2
 lda torch_write_group_0_lo,y
 sta torch_call_group_0+1
 lda torch_write_group_0_hi,y
 sta torch_call_group_0+2
 lda torch_write_group_1_lo,y
 sta torch_call_group_1+1
 lda torch_write_group_1_hi,y
 sta torch_call_group_1+2
 lda torch_write_group_2_lo,y
 sta torch_call_group_2+1
 lda torch_write_group_2_hi,y
 sta torch_call_group_2+2
 ldx #IRIS_FIRST
torch_palette_column:
 ldy torch_palette_slot
 lda torch_wall_ink,x
 sta torch_palette_base
 cmp torch_wall_cache,y
 beq torch_wall_unchanged
 sta torch_wall_cache,y
 lda #254
 sta torch_palette_cache_0,y
 sta torch_palette_cache_1,y
 sta torch_palette_cache_2,y
torch_call_dark:
 jsr torch_write_dark_0
torch_wall_unchanged:
 lda torch_depth_by_column-1,x
 cmp torch_half_reach_cap,x
 bcc +
 lda torch_half_reach_cap,x
+ sta torch_origin+1
 ldy torch_origin+1
 lda torch_bits_0_1,y
 ldy torch_palette_slot
 cmp torch_palette_cache_0,y
 beq torch_keep_mask_0
 sta torch_palette_cache_0,y
 sta torch_row_pattern
torch_call_group_0:
 jsr torch_write_group_0_0
torch_keep_mask_0:
 ldy torch_depth_by_column-2,x
 lda torch_bits_1_2,y
 ldy torch_depth_by_column-3,x
 ora torch_bits_1_3,y
 ldy torch_palette_slot
 cmp torch_palette_cache_1,y
 beq torch_keep_mask_1
 sta torch_palette_cache_1,y
 sta torch_row_pattern
torch_call_group_1:
 jsr torch_write_group_1_0
torch_keep_mask_1:
 ldy torch_depth_by_column-4,x
 lda torch_bits_2_4,y
 ldy torch_palette_slot
 cmp torch_palette_cache_2,y
 beq torch_keep_mask_2
 sta torch_palette_cache_2,y
 sta torch_row_pattern
torch_call_group_2:
 jsr torch_write_group_2_0
torch_keep_mask_2:
 jsr torch_refine_half_column
 inc torch_palette_slot
 inx
 cpx #IRIS_END
 bne torch_palette_column
 ldy drawbuf
 lda torch_patch_next
 sta torch_patch_end,y
 rts
torch_write_dark_0:
 lda torch_palette_base
 sta $4118,x
 sta $4140,x
 sta $4168,x
 sta $4190,x
 sta $41b8,x
 sta $41e0,x
 sta $4208,x
 rts
torch_write_group_0_0:
 lda torch_row_pattern
 and #15
 tay
 lda torch_palette_delta_70_0,y
 eor torch_palette_base
 sta $4028,x
 lda torch_palette_delta_70_1,y
 eor torch_palette_base
 sta $4050,x
 lda torch_palette_delta_70_2,y
 eor torch_palette_base
 sta $4078,x
 lda torch_palette_delta_70_3,y
 eor torch_palette_base
 sta $40a0,x
 lda torch_row_pattern
 lsr
 lsr
 lsr
 lsr
 tay
 lda torch_palette_delta_70_0,y
 eor torch_palette_base
 sta $40c8,x
 lda torch_palette_delta_70_1,y
 eor torch_palette_base
 sta $40f0,x
 lda torch_palette_delta_70_2,y
 eor torch_palette_base
 sta $4230,x
 lda torch_palette_delta_70_3,y
 eor torch_palette_base
 sta $4258,x
 rts
torch_write_group_1_0:
 lda torch_row_pattern
 and #15
 tay
 lda torch_palette_delta_70_0,y
 eor torch_palette_base
 sta $4000,x
 lda torch_palette_delta_70_1,y
 eor torch_palette_base
 sta $4280,x
 lda torch_palette_delta_70_2,y
 eor torch_palette_base
 sta $42a8,x
 lda torch_palette_delta_40_3,y
 eor torch_palette_base
 sta $42d0,x
 lda torch_row_pattern
 lsr
 lsr
 lsr
 lsr
 tay
 lda torch_palette_delta_40_0,y
 eor torch_palette_base
 sta $42f8,x
 lda torch_palette_delta_40_1,y
 eor torch_palette_base
 sta $4320,x
 lda torch_palette_delta_40_2,y
 eor torch_palette_base
 sta $4348,x
 rts
torch_write_group_2_0:
 ldy torch_row_pattern
 lda torch_palette_delta_40_0,y
 eor torch_palette_base
 sta $4370,x
 lda torch_palette_delta_40_1,y
 eor torch_palette_base
 sta $4398,x
 lda torch_palette_delta_40_2,y
 eor torch_palette_base
 sta $43c0,x
 rts
torch_write_dark_1:
 lda torch_palette_base
 sta $cd18,x
 sta $cd40,x
 sta $cd68,x
 sta $cd90,x
 sta $cdb8,x
 sta $cde0,x
 sta $ce08,x
 rts
torch_write_group_0_1:
 lda torch_row_pattern
 and #15
 tay
 lda torch_palette_delta_70_0,y
 eor torch_palette_base
 sta $cc28,x
 lda torch_palette_delta_70_1,y
 eor torch_palette_base
 sta $cc50,x
 lda torch_palette_delta_70_2,y
 eor torch_palette_base
 sta $cc78,x
 lda torch_palette_delta_70_3,y
 eor torch_palette_base
 sta $cca0,x
 lda torch_row_pattern
 lsr
 lsr
 lsr
 lsr
 tay
 lda torch_palette_delta_70_0,y
 eor torch_palette_base
 sta $ccc8,x
 lda torch_palette_delta_70_1,y
 eor torch_palette_base
 sta $ccf0,x
 lda torch_palette_delta_70_2,y
 eor torch_palette_base
 sta $ce30,x
 lda torch_palette_delta_70_3,y
 eor torch_palette_base
 sta $ce58,x
 rts
torch_write_group_1_1:
 lda torch_row_pattern
 and #15
 tay
 lda torch_palette_delta_70_0,y
 eor torch_palette_base
 sta $cc00,x
 lda torch_palette_delta_70_1,y
 eor torch_palette_base
 sta $ce80,x
 lda torch_palette_delta_70_2,y
 eor torch_palette_base
 sta $cea8,x
 lda torch_palette_delta_40_3,y
 eor torch_palette_base
 sta $ced0,x
 lda torch_row_pattern
 lsr
 lsr
 lsr
 lsr
 tay
 lda torch_palette_delta_40_0,y
 eor torch_palette_base
 sta $cef8,x
 lda torch_palette_delta_40_1,y
 eor torch_palette_base
 sta $cf20,x
 lda torch_palette_delta_40_2,y
 eor torch_palette_base
 sta $cf48,x
 rts
torch_write_group_2_1:
 ldy torch_row_pattern
 lda torch_palette_delta_40_0,y
 eor torch_palette_base
 sta $cf70,x
 lda torch_palette_delta_40_1,y
 eor torch_palette_base
 sta $cf98,x
 lda torch_palette_delta_40_2,y
 eor torch_palette_base
 sta $cfc0,x
 rts
torch_palette_delta_70_0:
 .byte $00,$70,$00,$70,$00,$70,$00,$70,$00,$70,$00,$70,$00,$70,$00,$70
torch_palette_delta_70_1:
 .byte $00,$00,$70,$70,$00,$00,$70,$70,$00,$00,$70,$70,$00,$00,$70,$70
torch_palette_delta_70_2:
 .byte $00,$00,$00,$00,$70,$70,$70,$70,$00,$00,$00,$00,$70,$70,$70,$70
torch_palette_delta_70_3:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$70,$70,$70,$70,$70,$70,$70
torch_palette_delta_40_3:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$40,$40,$40,$40,$40,$40,$40,$40
torch_palette_delta_40_0:
 .byte $00,$40,$00,$40,$00,$40,$00,$40,$00,$40,$00,$40,$00,$40,$00,$40
torch_palette_delta_40_1:
 .byte $00,$00,$40,$40,$00,$00,$40,$40,$00,$00,$40,$40,$00,$00,$40,$40
torch_palette_delta_40_2:
 .byte $00,$00,$00,$00,$40,$40,$40,$40,$00,$00,$00,$00,$40,$40,$40,$40
torch_write_dark_lo:
 .byte <torch_write_dark_0,<torch_write_dark_1
torch_write_dark_hi:
 .byte >torch_write_dark_0,>torch_write_dark_1
torch_write_group_0_lo:
 .byte <torch_write_group_0_0,<torch_write_group_0_1
torch_write_group_0_hi:
 .byte >torch_write_group_0_0,>torch_write_group_0_1
torch_write_group_1_lo:
 .byte <torch_write_group_1_0,<torch_write_group_1_1
torch_write_group_1_hi:
 .byte >torch_write_group_1_0,>torch_write_group_1_1
torch_write_group_2_lo:
 .byte <torch_write_group_2_0,<torch_write_group_2_1
torch_write_group_2_hi:
 .byte >torch_write_group_2_0,>torch_write_group_2_1
torch_refine_half_column:
 ldy torch_palette_slot
 lda m8_wall_first,y
 cmp iris_first_row-IRIS_FIRST,x
 bcc torch_half_has_no_ceiling
 bne torch_half_has_ceiling
torch_half_has_no_ceiling:
 lda m8_wall_end,y
 cmp iris_end_row-IRIS_FIRST,x
 bcc torch_half_floor
 rts
torch_half_has_ceiling:
 lda m8_wall_end,y
 cmp iris_end_row-IRIS_FIRST,x
 bcs torch_half_ceiling
torch_half_both:
 ldy torch_origin+1
 lda torch_half_cut_1_1,y
 beq +
 jsr torch_apply_half
+
 lda torch_half_cut_1_0,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-2,x
 lda torch_half_cut_2_1,y
 beq +
 jsr torch_apply_half
+
 lda torch_half_cut_2_0,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-3,x
 lda torch_half_cut_3_0,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-4,x
 lda torch_half_cut_4_0,y
 beq +
 jsr torch_apply_half
+
 rts
torch_half_ceiling:
 ldy torch_origin+1
 lda torch_half_cut_1_1,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-2,x
 lda torch_half_cut_2_1,y
 beq +
 jsr torch_apply_half
+
 rts
torch_half_floor:
 ldy torch_origin+1
 lda torch_half_cut_1_0,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-2,x
 lda torch_half_cut_2_0,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-3,x
 lda torch_half_cut_3_0,y
 beq +
 jsr torch_apply_half
+
 ldy torch_depth_by_column-4,x
 lda torch_half_cut_4_0,y
 beq +
 jsr torch_apply_half
+
 rts
torch_half_cut_2_1:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$02,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
torch_half_cut_1_1:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$04,$00,$06,$06,$00,$08,$08,$00,$00,$0a
 .byte $0a,$00,$00,$00,$0c,$0c,$00,$00,$00,$00,$0e,$0e,$0e,$0e,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
torch_half_cut_1_0:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$1f,$1f,$1f,$1f,$1f,$00
 .byte $00,$00,$00,$00,$00,$00,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d
 .byte $1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d,$1d
torch_half_cut_2_0:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$25,$25,$00,$23
 .byte $23,$00,$00,$21,$21,$21,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
torch_half_cut_3_0:
 .byte $00,$00,$00,$00,$00,$00,$00,$2b,$00,$00,$27,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
torch_half_cut_4_0:
 .byte $00,$00,$00,$00,$00,$00,$2d,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
torch_half_reach_cap:
 .byte $1f,$21,$23,$24,$26,$27,$28,$2a,$2b,$2c,$2d,$2e,$2e,$2f,$30,$30
 .byte $30,$31,$31,$31,$31,$31,$31,$30,$30,$30,$2f,$2e,$2e,$2d,$2c,$2b
 .byte $2a,$28,$27,$26,$24,$23,$21,$1f
torch_half_lo:
 .byte $00,$04,$40,$44,$80,$84,$c0,$c4,$00,$04,$40,$44,$80,$84,$c0,$c4
 .byte $00,$04,$40,$44,$80,$84,$c0,$c4,$00,$04,$40,$44,$80,$84,$c0,$c4
 .byte $00,$04,$40,$44,$80,$84,$c0,$c4,$00,$04,$40,$44,$80,$84,$c0,$c4
 .byte $00,$04
torch_half_hi:
 .byte $60,$60,$61,$61,$62,$62,$63,$63,$65,$65,$66,$66,$67,$67,$68,$68
 .byte $6a,$6a,$6b,$6b,$6c,$6c,$6d,$6d,$6f,$6f,$70,$70,$71,$71,$72,$72
 .byte $74,$74,$75,$75,$76,$76,$77,$77,$79,$79,$7a,$7a,$7b,$7b,$7c,$7c
 .byte $7e,$7e
torch_half_column_lo:
 .byte $00,$08,$10,$18,$20,$28,$30,$38,$40,$48,$50,$58,$60,$68,$70,$78
 .byte $80,$88,$90,$98,$a0,$a8,$b0,$b8,$c0,$c8,$d0,$d8,$e0,$e8,$f0,$f8
 .byte $00,$08,$10,$18,$20,$28,$30,$38
torch_half_column_hi:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $01,$01,$01,$01,$01,$01,$01,$01
.cerror *>$ba00,"Torch palette overlaps projection tables"
.cerror *>$b820,"Torch palette overlaps wall outline tables"
*=$b820
m8_outline_address_lo:
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$40,$41,$42,$43,$44,$45,$46,$47
 .byte $80,$81,$82,$83,$84,$85,$86,$87,$c0,$c1,$c2,$c3,$c4,$c5,$c6,$c7
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$40,$41,$42,$43,$44,$45,$46,$47
 .byte $80,$81,$82,$83,$84,$85,$86,$87,$c0,$c1,$c2,$c3,$c4,$c5,$c6,$c7
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$40,$41,$42,$43,$44,$45,$46,$47
 .byte $80,$81,$82,$83,$84,$85,$86,$87,$c0,$c1,$c2,$c3,$c4,$c5,$c6,$c7
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$40,$41,$42,$43,$44,$45,$46,$47
 .byte $80,$81,$82,$83,$84,$85,$86,$87,$c0,$c1,$c2,$c3,$c4,$c5,$c6,$c7
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$40,$41,$42,$43,$44,$45,$46,$47
 .byte $80,$81,$82,$83,$84,$85,$86,$87,$c0,$c1,$c2,$c3,$c4,$c5,$c6,$c7
 .byte $00,$01,$02,$03,$04,$05,$06,$07,$40,$41,$42,$43,$44,$45,$46,$47
 .byte $80,$81,$82,$83,$84,$85,$86,$87,$c0,$c1,$c2,$c3,$c4,$c5,$c6,$c7
 .byte $00,$01,$02,$03,$04,$05,$06,$07
*=$b900
m8_outline_address_hi:
 .byte $60,$60,$60,$60,$60,$60,$60,$60,$61,$61,$61,$61,$61,$61,$61,$61
 .byte $62,$62,$62,$62,$62,$62,$62,$62,$63,$63,$63,$63,$63,$63,$63,$63
 .byte $65,$65,$65,$65,$65,$65,$65,$65,$66,$66,$66,$66,$66,$66,$66,$66
 .byte $67,$67,$67,$67,$67,$67,$67,$67,$68,$68,$68,$68,$68,$68,$68,$68
 .byte $6a,$6a,$6a,$6a,$6a,$6a,$6a,$6a,$6b,$6b,$6b,$6b,$6b,$6b,$6b,$6b
 .byte $6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6d,$6d,$6d,$6d,$6d,$6d,$6d,$6d
 .byte $6f,$6f,$6f,$6f,$6f,$6f,$6f,$6f,$70,$70,$70,$70,$70,$70,$70,$70
 .byte $71,$71,$71,$71,$71,$71,$71,$71,$72,$72,$72,$72,$72,$72,$72,$72
 .byte $74,$74,$74,$74,$74,$74,$74,$74,$75,$75,$75,$75,$75,$75,$75,$75
 .byte $76,$76,$76,$76,$76,$76,$76,$76,$77,$77,$77,$77,$77,$77,$77,$77
 .byte $79,$79,$79,$79,$79,$79,$79,$79,$7a,$7a,$7a,$7a,$7a,$7a,$7a,$7a
 .byte $7b,$7b,$7b,$7b,$7b,$7b,$7b,$7b,$7c,$7c,$7c,$7c,$7c,$7c,$7c,$7c
 .byte $7e,$7e,$7e,$7e,$7e,$7e,$7e,$7e
 .fill $ba00-*,$00
fx_height_lo:
 .byte $00,$00,$00,$00,$00,$00,$a2,$15,$4f,$c0,$0f,$03,$73,$45,$63,$c0
 .byte $4f,$09,$e6,$e1,$f5,$1f,$5c,$aa,$06,$70,$e4,$63,$eb,$7b,$12,$b0
 .byte $54,$fd,$ac,$5f,$16,$d1,$90,$52,$17,$df,$a9,$76,$46,$17,$eb,$c0
 .byte $97,$70,$4a,$26,$03,$e1,$c1,$a2,$84,$67,$4b,$30,$16,$fc,$e4,$cc
 .byte $b5,$9f,$89,$74,$60,$4c,$39,$26,$14,$02,$f1,$e0,$d0,$c0,$b0,$a1
 .byte $93,$84,$76,$69,$5b,$4e,$41,$35,$29,$1d,$11,$06,$fb,$f0,$e5,$db
 .byte $d1,$c7,$bd,$b3,$aa,$a0,$97,$8f,$86,$7d,$75,$6d,$65,$5d,$55,$4d
 .byte $46,$3e,$37,$30,$29,$22,$1b,$15,$0e,$08,$01,$fb,$f5,$ef,$e9,$e3
 .byte $dd,$d8,$d2,$cd,$c7,$c2,$bd,$b7,$b2,$ad,$a8,$a4,$9f,$9a,$95,$91
 .byte $8c,$88,$83,$7f,$7b,$76,$72,$6e,$6a,$66,$62,$5e,$5a,$56,$53,$4f
 .byte $4b,$48,$44,$40,$3d,$39,$36,$33,$2f,$2c,$29,$25,$22,$1f,$1c,$19
 .byte $16,$13,$10,$0d,$0a,$07,$04,$02,$ff,$fc,$f9,$f7,$f4,$f1,$ef,$ec
 .byte $ea,$e7,$e5,$e2,$e0,$dd,$db,$d8,$d6,$d4,$d1,$cf,$cd,$cb,$c8,$c6
 .byte $c4,$c2,$c0,$be,$bb,$b9,$b7,$b5,$b3,$b1,$af,$ad,$ab,$a9,$a8,$a6
 .byte $a4,$a2,$a0,$9e,$9c,$9b,$99,$97,$95,$94,$92,$90,$8e,$8d,$8b,$89
 .byte $88,$86,$85,$83,$81,$80,$7e,$7d,$7b,$7a,$78,$77,$75,$74,$72,$71
 .byte $6f,$6e,$6d,$6b,$6a,$68,$67,$66,$64,$63,$62,$60,$5f,$5e,$5c,$5b
 .byte $5a,$59,$57,$56,$55,$54,$52,$51,$50,$4f,$4e,$4c,$4b,$4a,$49,$48
 .byte $47,$46,$44,$43,$42,$41,$40,$3f,$3e,$3d,$3c,$3b,$3a,$39,$38,$37
 .byte $35,$34,$33,$32,$31,$30,$30,$2f,$2e,$2d,$2c,$2b,$2a,$29,$28,$27
 .byte $26,$25,$24,$23,$22,$22,$21,$20,$1f,$1e,$1d,$1c,$1b,$1b,$1a,$19
 .byte $18,$17,$16,$16,$15,$14,$13,$12,$12,$11,$10,$0f,$0e,$0e,$0d,$0c
 .byte $0b,$0b,$0a,$09,$08,$08,$07,$06,$05,$05,$04,$03,$03,$02,$01,$00
 .byte $00,$ff,$fe,$fe,$fd,$fc,$fc,$fb,$fa,$fa,$f9,$f8,$f8,$f7,$f6,$f6
 .byte $f5,$f4,$f4,$f3,$f3,$f2,$f1,$f1,$f0,$ef,$ef,$ee,$ee,$ed,$ec,$ec
 .byte $eb,$eb,$ea,$ea,$e9,$e8,$e8,$e7,$e7,$e6,$e6,$e5,$e4,$e4,$e3,$e3
 .byte $e2,$e2,$e1,$e1,$e0,$e0,$df,$df,$de,$dd,$dd,$dc,$dc,$db,$db,$da
 .byte $da,$d9,$d9,$d8,$d8,$d7,$d7,$d6,$d6,$d5,$d5,$d4,$d4,$d4,$d3,$d3
 .byte $d2,$d2,$d1,$d1,$d0,$d0,$cf,$cf,$ce,$ce,$ce,$cd,$cd,$cc,$cc,$cb
 .byte $cb,$ca,$ca,$ca,$c9,$c9,$c8,$c8,$c7,$c7,$c7,$c6,$c6,$c5,$c5,$c5
 .byte $c4,$c4,$c3,$c3,$c3,$c2,$c2,$c1,$c1,$c1,$c0,$c0,$bf,$bf,$bf,$be
 .byte $be,$bd,$bd,$bd,$bc,$bc,$bc,$bb,$bb,$ba,$ba,$ba,$b9,$b9,$b9,$b8
 .byte $b8,$b8,$b7,$b7,$b6,$b6,$b6,$b5,$b5,$b5,$b4,$b4,$b4,$b3,$b3,$b3
 .byte $b2,$b2,$b2,$b1,$b1,$b1,$b0,$b0,$b0,$af,$af,$af,$ae,$ae,$ae,$ad
 .byte $ad,$ad,$ac,$ac,$ac,$ab,$ab,$ab,$ab,$aa,$aa,$aa,$a9,$a9,$a9,$a8
 .byte $a8,$a8,$a8,$a7,$a7,$a7,$a6,$a6,$a6,$a5,$a5,$a5,$a5,$a4,$a4,$a4
 .byte $a3,$a3,$a3,$a3,$a2,$a2,$a2,$a2,$a1,$a1,$a1,$a0,$a0,$a0,$a0,$9f
 .byte $9f,$9f,$9f,$9e,$9e,$9e,$9d,$9d,$9d,$9d,$9c,$9c,$9c,$9c,$9b,$9b
 .byte $9b,$9b,$9a,$9a,$9a,$9a,$99,$99,$99,$99,$98,$98,$98,$98,$97,$97
 .byte $97,$97,$96,$96,$96,$96,$95,$95,$95,$95,$95,$94,$94,$94,$94,$93
 .byte $93,$93,$93,$92,$92,$92,$92,$92,$91,$91,$91,$91,$90,$90,$90,$90
 .byte $90,$8f,$8f,$8f,$8f,$8e,$8e,$8e,$8e,$8e,$8d,$8d,$8d,$8d,$8d,$8c
 .byte $8c,$8c,$8c,$8c,$8b,$8b,$8b,$8b,$8a,$8a,$8a,$8a,$8a,$89,$89,$89
 .byte $89,$89,$88,$88,$88,$88,$88,$87,$87,$87,$87,$87,$87,$86,$86,$86
 .byte $86,$86,$85,$85,$85,$85,$85,$84,$84,$84,$84,$84,$84,$83,$83,$83
 .byte $83,$83,$82,$82,$82,$82,$82,$82,$81,$81,$81,$81,$81,$80,$80,$80
 .byte $80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7e,$7e,$7e,$7e,$7e,$7e,$7d
 .byte $7d,$7d,$7d,$7d,$7d,$7c,$7c,$7c,$7c,$7c,$7c,$7b,$7b,$7b,$7b,$7b
 .byte $7b,$7a,$7a,$7a,$7a,$7a,$7a,$7a,$79,$79,$79,$79,$79,$79,$78,$78
 .byte $78,$78,$78,$78,$78,$77,$77,$77,$77,$77,$77,$76,$76,$76,$76,$76
 .byte $76,$76,$75,$75,$75,$75,$75,$75,$75,$74,$74,$74,$74,$74,$74,$74
 .byte $73,$73,$73,$73,$73,$73,$73,$72,$72,$72,$72,$72,$72,$72,$71,$71
 .byte $71,$71,$71,$71,$71,$71,$70,$70,$70,$70,$70,$70,$70,$6f,$6f,$6f
 .byte $6f,$6f,$6f,$6f,$6f,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6e,$6d,$6d,$6d
 .byte $6d,$6d,$6d,$6d,$6d,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6c,$6b,$6b,$6b
 .byte $6b,$6b,$6b,$6b,$6b,$6a,$6a,$6a,$6a,$6a,$6a,$6a,$6a,$69,$69,$69
 .byte $69,$69,$69,$69,$69,$69,$68,$68,$68,$68,$68,$68,$68,$68,$68,$67
 .byte $67,$67,$67,$67,$67,$67,$67,$66,$66,$66,$66,$66,$66,$66,$66,$66
 .byte $65,$65,$65,$65,$65,$65,$65,$65,$65,$65,$64,$64,$64,$64,$64,$64
 .byte $64,$64,$64,$63,$63,$63,$63,$63,$63,$63,$63,$63,$63,$62,$62,$62
 .byte $62,$62,$62,$62,$62,$62,$62,$61,$61,$61,$61,$61,$61,$61,$61,$61
 .byte $61,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$5f,$5f,$5f,$5f,$5f
 .byte $5f,$5f,$5f,$5f,$5f,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e,$5e
 .byte $5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5d,$5c,$5c,$5c,$5c,$5c
fx_height_hi:
 .byte $40,$40,$40,$40,$40,$40,$38,$31,$2b,$26,$23,$20,$1d,$1b,$19,$17
 .byte $16,$15,$13,$12,$11,$11,$10,$0f,$0f,$0e,$0d,$0d,$0c,$0c,$0c,$0b
 .byte $0b,$0a,$0a,$0a,$0a,$09,$09,$09,$09,$08,$08,$08,$08,$08,$07,$07
 .byte $07,$07,$07,$07,$07,$06,$06,$06,$06,$06,$06,$06,$06,$05,$05,$05
 .byte $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$04,$04,$04,$04,$04,$04
 .byte $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $01,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
fx_wall_plane:
 .byte $00,$0b,$0f,$15,$17,$19,$1c,$04,$07,$09,$0c,$10,$16,$4d,$4f,$56
 .byte $56,$56,$5c,$44,$4a,$4a,$4e,$50,$57,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $00
fx_center_mag:
 .byte $48,$2c,$03,$42,$41,$23,$2f,$54,$29,$14,$0f,$1b,$34,$44,$12,$27
 .byte $2d,$1a,$2c,$21,$21,$2c,$1a,$2d,$27,$12,$44,$34,$1b,$0f,$14,$29
 .byte $54,$2f,$23,$41,$42,$03,$2c,$48
fx_center_sign:
 .byte $00,$00,$80,$80,$00,$80,$00,$80,$80,$80,$80,$80,$80,$00,$00,$80
 .byte $00,$80,$00,$80,$00,$80,$00,$80,$00,$80,$80,$00,$00,$00,$00,$00
 .byte $00,$80,$00,$80,$00,$00,$80,$80
height_index_padding_begin:
 .align 256
height_index_tables_begin:
hi_low:
 .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
 .byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
 .byte $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
 .byte $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
 .byte $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
 .byte $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
 .byte $06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
 .byte $07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
 .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
 .byte $09,$09,$09,$09,$09,$09,$09,$09,$09,$09,$09,$09,$09,$09,$09,$09
 .byte $0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a,$0a
 .byte $0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b,$0b
 .byte $0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c,$0c
 .byte $0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d,$0d
 .byte $0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e,$0e
 .byte $0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f,$0f
hi_nibble:
 .byte $00,$10,$20,$30,$40,$50,$60,$70,$80,$90,$a0,$b0,$c0,$d0,$e0,$f0
 .byte $00,$10,$20,$30,$40,$50,$60,$70,$80,$90,$a0,$b0,$c0,$d0,$e0,$f0
 .byte $00,$10,$20,$30,$40,$50,$60,$70,$80,$90,$a0,$b0,$c0,$d0,$e0,$f0
 .byte $00,$10,$20,$30,$40,$50,$60,$70,$80,$90,$a0,$b0,$c0,$d0,$e0,$f0
hi_page:
 .byte (>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0,(>fx_height_lo)+0
 .byte (>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1,(>fx_height_lo)+1
 .byte (>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2,(>fx_height_lo)+2
 .byte (>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3,(>fx_height_lo)+3
height_index_tables_end:
.if height_index_tables_end-height_index_tables_begin != 384
 .error "height index LUT size must be384bytes"
.endif
.if (hi_low & $ff) != 0 || (hi_nibble & $ff) != 0 || (hi_page & $ff) != 64
 .error "height index LUT alignment contract"
.endif
.if (fx_height_lo & $ff) != 0 || fx_height_hi-fx_height_lo != 1024
 .error "original height table layout changed"
.endif
.if height_index_tables_end > $cb00
 .error "height index LUT exceeds recovered high-table budget"
.endif
table_end:
.if table_end > $cb00
 .error "portal tables overlap second screen"
.endif

.cerror *>$c540,"Floor span cache overlaps direction tables"
*=$c540
m8_floor_first: .fill 80,25
m8_ceiling_end: .fill 80,0
.cerror *>$c600,"Floor span cache overlaps projection tables"
*=$c600
.if AUTO_RUN != 0
nav_xlo:
 .byte $00,$00
nav_xhi:
 .byte $00,$00
nav_ylo:
 .byte $00,$00
nav_yhi:
 .byte $00,$00
.cerror *>$ca00,"Navigation tables overlap layout support"
.endif
*=$ca00
layout_support:
layout_copy_tables:
 ldx #0
layout_copy_loop:
 lda $4000,x
 sta $0200,x
 lda $4100,x
 sta $0400,x
 lda $4200,x
 sta $0500,x
 lda $cc00,x
 sta $0600,x
 lda $cd00,x
 sta $0700,x
 inx
 bne layout_copy_loop
 ldx #8
layout_copy_tail:
 lda $4300,x
 sta $0300,x
 dex
 bpl layout_copy_tail
 jmp m8_init_spans
layout_support_end:
.cerror layout_support_end>$cb00,"Layout support overlaps fine owners"
.cerror code_end>$2f00,"Startup padding overlap renderer workspace"
.cerror reserved_payload!=$b000,"Reserved address changed"
.cerror fx_height_lo!=$ba00,"height table moved unexpectedly"
.cerror layout_support_end>$ca40,"Wall span cache overlaps table initialization"
*=$ca40
m8_wall_first: .fill 80,0
m8_wall_end: .fill 80,0
.cerror *>$cb00,"Wall span cache overlaps fine owners"
*=$cc00
layout_staged_negsin:
 .byte $00,$ff,$fe,$fe,$fd,$fc,$fb,$fb,$fa,$f9,$f8,$f7,$f7,$f6,$f5,$f4
 .byte $f4,$f3,$f2,$f1,$f0,$f0,$ef,$ee,$ed,$ed,$ec,$eb,$ea,$ea,$e9,$e8
 .byte $e8,$e7,$e6,$e5,$e5,$e4,$e3,$e3,$e2,$e1,$e0,$e0,$df,$de,$de,$dd
 .byte $dc,$dc,$db,$db,$da,$d9,$d9,$d8,$d7,$d7,$d6,$d6,$d5,$d4,$d4,$d3
 .byte $d3,$d2,$d2,$d1,$d1,$d0,$d0,$cf,$cf,$ce,$ce,$cd,$cd,$cc,$cc,$cb
 .byte $cb,$ca,$ca,$ca,$c9,$c9,$c8,$c8,$c8,$c7,$c7,$c6,$c6,$c6,$c5,$c5
 .byte $c5,$c5,$c4,$c4,$c4,$c3,$c3,$c3,$c3,$c3,$c2,$c2,$c2,$c2,$c2,$c1
 .byte $c1,$c1,$c1,$c1,$c1,$c1,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0
 .byte $c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c0,$c1,$c1,$c1,$c1,$c1
 .byte $c1,$c1,$c2,$c2,$c2,$c2,$c2,$c3,$c3,$c3,$c3,$c3,$c4,$c4,$c4,$c5
 .byte $c5,$c5,$c5,$c6,$c6,$c6,$c7,$c7,$c8,$c8,$c8,$c9,$c9,$ca,$ca,$ca
 .byte $cb,$cb,$cc,$cc,$cd,$cd,$ce,$ce,$cf,$cf,$d0,$d0,$d1,$d1,$d2,$d2
 .byte $d3,$d3,$d4,$d4,$d5,$d6,$d6,$d7,$d7,$d8,$d9,$d9,$da,$db,$db,$dc
 .byte $dc,$dd,$de,$de,$df,$e0,$e0,$e1,$e2,$e3,$e3,$e4,$e5,$e5,$e6,$e7
 .byte $e8,$e8,$e9,$ea,$ea,$eb,$ec,$ed,$ed,$ee,$ef,$f0,$f0,$f1,$f2,$f3
 .byte $f4,$f4,$f5,$f6,$f7,$f7,$f8,$f9,$fa,$fb,$fb,$fc,$fd,$fe,$fe,$ff
 .byte $00,$01,$02,$02,$03,$04,$05,$05,$06,$07,$08,$09,$09,$0a,$0b,$0c
 .byte $0c,$0d,$0e,$0f,$10,$10,$11,$12,$13,$13,$14,$15,$16,$16,$17,$18
 .byte $18,$19,$1a,$1b,$1b,$1c,$1d,$1d,$1e,$1f,$20,$20,$21,$22,$22,$23
 .byte $24,$24,$25,$25,$26,$27,$27,$28,$29,$29,$2a,$2a,$2b,$2c,$2c,$2d
 .byte $2d,$2e,$2e,$2f,$2f,$30,$30,$31,$31,$32,$32,$33,$33,$34,$34,$35
 .byte $35,$36,$36,$36,$37,$37,$38,$38,$38,$39,$39,$3a,$3a,$3a,$3b,$3b
 .byte $3b,$3b,$3c,$3c,$3c,$3d,$3d,$3d,$3d,$3d,$3e,$3e,$3e,$3e,$3e,$3f
 .byte $3f,$3f,$3f,$3f,$3f,$3f,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40
 .byte $40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$3f,$3f,$3f,$3f,$3f
 .byte $3f,$3f,$3e,$3e,$3e,$3e,$3e,$3d,$3d,$3d,$3d,$3d,$3c,$3c,$3c,$3b
 .byte $3b,$3b,$3b,$3a,$3a,$3a,$39,$39,$38,$38,$38,$37,$37,$36,$36,$36
 .byte $35,$35,$34,$34,$33,$33,$32,$32,$31,$31,$30,$30,$2f,$2f,$2e,$2e
 .byte $2d,$2d,$2c,$2c,$2b,$2a,$2a,$29,$29,$28,$27,$27,$26,$25,$25,$24
 .byte $24,$23,$22,$22,$21,$20,$20,$1f,$1e,$1d,$1d,$1c,$1b,$1b,$1a,$19
 .byte $18,$18,$17,$16,$16,$15,$14,$13,$13,$12,$11,$10,$10,$0f,$0e,$0d
 .byte $0c,$0c,$0b,$0a,$09,$09,$08,$07,$06,$05,$05,$04,$03,$02,$02,$01
