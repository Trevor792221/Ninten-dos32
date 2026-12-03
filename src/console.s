; ---------------------------------------------------------------------------
; Terminal console (used by the shell task): 30x18 text window with
; wrapping, backspace and scrolling.
; ---------------------------------------------------------------------------
.segment "CODE"

; term_putc: print A.  Handles KEY_NL and KEY_BS.  Preserves A, X, Y, ptr1.
term_putc:
        sta tmp3
        txa
        pha
        tya
        pha
        lda tmp3
        cmp #KEY_NL
        beq @nl
        cmp #KEY_BS
        beq @bs
        ldx term_col
        cpx #TERM_COLS
        bcc @put
        jsr term_newline
@put:   jsr term_xy
        lda tmp3
        jsr put_char
        inc term_col
        jmp @out
@bs:    lda term_col
        beq @out
        dec term_col
        jsr term_xy
        lda #' '
        jsr put_char
        jmp @out
@nl:    jsr term_newline
@out:   pla
        tay
        pla
        tax
        lda tmp3
        rts

; X, Y = screen position of the terminal cursor
term_xy:
        lda term_col
        clc
        adc #TERM_LEFT
        tax
        lda term_row
        clc
        adc #TERM_TOP
        tay
        rts

term_newline:
        lda #0
        sta term_col
        inc term_row
        lda term_row
        cmp #TERM_ROWS
        bcc @r
        dec term_row
        jsr term_scroll
@r:     rts

; Scroll the terminal window up one line (preserves ptr1 and tmp3)
term_scroll:
        lda ptr1
        pha
        lda ptr1+1
        pha
        ldy #TERM_TOP
        lda row_lo,y
        sta ptr0
        lda row_hi,y
        sta ptr0+1
        ldy #TERM_TOP+1
        lda row_lo,y
        sta ptr1
        lda row_hi,y
        sta ptr1+1
        ldx #>((TERM_ROWS-1)*32)        ; whole pages
        ldy #0
@pg:    lda (ptr1),y
        sta (ptr0),y
        iny
        bne @pg
        inc ptr0+1
        inc ptr1+1
        dex
        bne @pg
@rest:  lda (ptr1),y
        sta (ptr0),y
        iny
        cpy #<((TERM_ROWS-1)*32)
        bne @rest
        lda #' '
        ldy #TERM_TOP+TERM_ROWS-1
        jsr fill_row
        ldx #TERM_TOP
        lda #1
@d:     sta row_dirty,x
        inx
        cpx #TERM_TOP+TERM_ROWS
        bne @d
        pla
        sta ptr1+1
        pla
        sta ptr1
        rts

; Clear the terminal window and home the cursor
term_clear:
        ldy #TERM_TOP
@r:     lda #' '
        jsr fill_row
        iny
        cpy #TERM_TOP+TERM_ROWS
        bne @r
        lda #0
        sta term_col
        sta term_row
        rts

; Blinking underline cursor (sprite 1)
term_cursor:
        lda frame_lo
        and #$10
        beq @show
        lda #$FF
        sta OAM+4
        rts
@show:  lda term_row
        clc
        adc #TERM_TOP
        asl a
        asl a
        asl a
        sbc #0                  ; carry clear: -1 (sprites are 1 line late)
        sta OAM+4
        lda #$03
        sta OAM+5
        lda #$01
        sta OAM+6
        lda term_col
        clc
        adc #TERM_LEFT
        asl a
        asl a
        asl a
        sta OAM+7
        rts

cursor_off:
        lda #$FF
        sta OAM+4
        rts

; print_str: ptr1 = zero-terminated string.  Returns Y = length (ptr1
; moves on by 256 for each full page of a longer string).
print_str:
        ldy #0
@l:     lda (ptr1),y
        beq @d
        jsr term_putc
        iny
        bne @l
        inc ptr1+1              ; strings may be longer than 255
        bne @l
@d:     rts

; print_inline: prints the string that follows the JSR
print_inline:
        pla
        sta ptr1
        pla
        sta ptr1+1
        ldy #1
@l:     lda (ptr1),y
        beq @d
        jsr term_putc
        iny
        bne @l
@d:     tya
        clc
        adc ptr1
        sta ptr1
        lda ptr1+1
        adc #0
        pha
        lda ptr1
        pha
        rts

newline:
        lda #KEY_NL
        jmp term_putc

space:
        lda #' '
        jmp term_putc

print_hex8:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr hexdig
        jsr term_putc
        pla
        and #$0F
        jsr hexdig
        jmp term_putc

print_hex16:
        lda num+1
        jsr print_hex8
        lda num
        jmp print_hex8

; print_dec16: print num (destroyed) in decimal
print_dec16:
        lda #0
        sta tmp2                ; non-zero once a digit was printed
        ldx #0
@p:     ldy #0
@s:     lda num
        sec
        sbc pow10_lo,x
        sta tmp0
        lda num+1
        sbc pow10_hi,x
        bcc @dig
        sta num+1
        lda tmp0
        sta num
        iny
        bne @s
@dig:   tya
        bne @emit
        lda tmp2
        beq @skip
@emit:  tya
        ora #'0'
        jsr term_putc
        lda #1
        sta tmp2
@skip:  inx
        cpx #4
        bne @p
        lda num
        ora #'0'
        jmp term_putc

print_dec8:
        sta num
        lda #0
        sta num+1
        jmp print_dec16

; print_dec2: A = 0..99 with leading zero
print_dec2:
        ldx #'0'
@t:     cmp #10
        bcc @o
        sbc #10
        inx
        bne @t
@o:     pha
        txa
        jsr term_putc
        pla
        ora #'0'
        jmp term_putc
