; Required Notice: 3Dvibe64. PolyForm Noncommercial 1.0.0.
; Rounded signed coordinate times an unsigned Q16 weight. Accumulate the
; upper three bytes of the exact four-byte product, adding the half unit
; in byte 1 before carrying into the result.
lpn_mul_nearest:
 lda #0
 sta mul16sign
 lda p1hi
 bpl lpn_product_abs
 sec
 lda #0
 sbc p1lo
 sta p1lo
 lda #0
 sbc p1hi
 sta p1hi
 lda #$80
 sta mul16sign
lpn_product_abs:
 lda p1lo
 sta mul16lo
 lda p1hi
 sta mul16hi
 lda mul16lo
 ldx lps_weightlo
 jsr lpn_mul_unsigned
 clc
 lda prodhi
 adc #$80
 sta lps_mwlo
 lda #0
 adc #0
 sta mul16reslo
 lda #0
 sta mul16reshi
 lda mul16lo
 ldx lps_weighthi
 jsr lpn_mul_unsigned
 jsr lpn_add_cross
 lda mul16hi
 ldx lps_weightlo
 jsr lpn_mul_unsigned
 jsr lpn_add_cross
 lda mul16hi
 ldx lps_weighthi
 jsr lpn_mul_unsigned
 clc
 lda mul16reslo
 adc prodlo
 sta p1lo
 lda mul16reshi
 adc prodhi
 sta p1hi
 ldx #0
 lda mul16sign
 bpl lpn_product_done
 sec
 lda #0
 sbc p1lo
 sta p1lo
 lda #0
 sbc p1hi
 sta p1hi
lpn_product_done:
 rts

lpn_add_cross:
 clc
 lda lps_mwlo
 adc prodlo
 sta lps_mwlo
 lda mul16reslo
 adc prodhi
 sta mul16reslo
 bcc lpn_product_done
 inc mul16reshi
 rts

; The stock 256-entry tables hold floor(n*n/4). If a+b exceeds 255,
; adding 16384+128*k extends the square at k=(a+b) modulo 256.
lpn_mul_unsigned:
 cmp #0
 beq lpn_unsigned_zero
 cpx #0
 beq lpn_unsigned_zero
 sta mula
 stx mulb
 clc
 adc mulb
 tax
 lda sqlo,x
 sta prodlo
 lda sqhi,x
 sta prodhi
 bcc lpn_unsigned_difference
 txa
 lsr
 clc
 adc prodhi
 adc #$40
 sta prodhi
 txa
 lsr
 bcc lpn_unsigned_difference
 lda prodlo
 adc #$7f
 sta prodlo
 bcc lpn_unsigned_difference
 inc prodhi
lpn_unsigned_difference:
 lda mula
 sec
 sbc mulb
 bcs lpn_unsigned_abs_diff
 eor #255
 clc
 adc #1
lpn_unsigned_abs_diff:
 tax
 sec
 lda prodlo
 sbc sqlo,x
 sta prodlo
 lda prodhi
 sbc sqhi,x
 sta prodhi
 rts
lpn_unsigned_zero:
 lda #0
 sta prodlo
 sta prodhi
 rts


 ; With an eight-bit remainder, each input byte doubles as a quotient
 ; byte. Its shifting low bit is free for the next exact quotient bit.
LPN_DIVIDE_BYTE .macro work
 ldx #8
_loop:
 asl \work
 rol
 bcs _subtract
 cmp lpn_ratio_divisor
 bcc _next
_subtract:
 sbc lpn_ratio_divisor
 inc \work
_next:
 dex
 bne _loop
 .endmacro

lpn_ratio_compact:
 ldx #0
 stx lps_weightlo
 cpy #0
 beq lpn_ratio_byte
 sty lpn_ratio_divisor
 lda clip_num16_lo
 sta lps_weighthi
 lda clip_num16_hi
 jmp lpn_ratio_begin
lpn_ratio_byte:
 lda clip_den16_lo
 sta lpn_ratio_divisor
 stx lps_weighthi
 lda clip_num16_lo
lpn_ratio_begin:
 .LPN_DIVIDE_BYTE lps_weighthi
 .LPN_DIVIDE_BYTE lps_weightlo
 cpy #0
 beq lpn_ratio_remainder
 sta prodhi
 stx prodlo
 rts
lpn_ratio_remainder:
 sta prodlo
 stx prodhi
 rts
lpn_ratio_divisor: .byte 0

