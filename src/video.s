; ---------------------------------------------------------------------------
; Video: nametable shadow in WRAM.  Tasks only ever write the shadow and set
; row_dirty; the NMI streams dirty rows to the PPU during vblank, so no task
; ever touches PPU registers while rendering is on.
; ---------------------------------------------------------------------------
.segment "CODE"

; put_char: A = tile, X = column, Y = row.  Preserves X and Y.
; Clobbers ptr0, tmp0, tmp1.
put_char:
        sta tmp0
        sty tmp1
        lda row_lo,y
        sta ptr0
        lda row_hi,y
        sta ptr0+1
        txa
        tay
        lda tmp0
        sta (ptr0),y
        ldy tmp1
        lda #1                  ; mark dirty *after* the write
        sta row_dirty,y
        rts

; put_str: ptr1 = string, X = column, Y = row, tmp2 = OR mask.
; Returns X = column after the string; Y preserved.
put_str:
        sty tmp1
        lda row_lo,y
        sta ptr0
        lda row_hi,y
        sta ptr0+1
        txa
        clc
        adc ptr0
        sta ptr0
        ldy #0
@l:     lda (ptr1),y
        beq @d
        ora tmp2
        sta (ptr0),y
        iny
        inx
        bne @l
@d:     ldy tmp1
        lda #1
        sta row_dirty,y
        rts

; put_hex8: A = value at (X, Y), OR mask tmp2.  X advances by 2.
put_hex8:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr hexdig
        ora tmp2
        jsr put_char
        inx
        pla
        and #$0F
        jsr hexdig
        ora tmp2
        jsr put_char
        inx
        rts

; put_dec2: A = 0..99 as two digits at (X, Y), OR mask tmp2.  X += 2.
put_dec2:
        sta tmp3
        lda #'0'
        sta tmp0
@t:     lda tmp3
        cmp #10
        bcc @o
        sbc #10
        sta tmp3
        inc tmp0
        bne @t
@o:     lda tmp0
        ora tmp2
        jsr put_char
        inx
        lda tmp3
        ora #'0'
        ora tmp2
        jsr put_char
        inx
        rts

hexdig:
        cmp #10
        bcc :+
        adc #6                  ; carry is set: +7
:       adc #'0'
        rts

; fill_row: A = tile, Y = row.  Fills all 32 columns.
fill_row:
        pha
        lda row_lo,y
        sta ptr0
        lda row_hi,y
        sta ptr0+1
        pla
        sty tmp1
        ldy #31
@l:     sta (ptr0),y
        dey
        bpl @l
        ldy tmp1
        lda #1
        sta row_dirty,y
        rts

; load_theme: A = theme number -> palette_buf
load_theme:
        asl a
        asl a
        asl a
        asl a
        asl a
        tax
        ldy #0
@l:     lda themes,x
        sta palette_buf,y
        inx
        iny
        cpy #32
        bne @l
        rts

; set_theme: A = theme number, uploaded at next vblank
set_theme:
        sta theme
        jsr load_theme
        lda #1
        sta pal_req
        rts

; video_init: runs at boot with rendering off; draws the static UI and
; copies everything to the PPU directly.
video_init:
        lda #<SCREEN
        sta ptr0
        lda #>SCREEN
        sta ptr0+1
        ldx #4
        ldy #0
        lda #' '
@f:     sta (ptr0),y
        iny
        bne @f
        inc ptr0+1
        dex
        bne @f

        lda #' '|$80
        ldy #STATUS_ROW
        jsr fill_row
        lda #$02
        ldy #RULE1_ROW
        jsr fill_row
        lda #$02
        ldy #RULE2_ROW
        jsr fill_row

        lda #$80
        sta tmp2
        lda #<str_title
        sta ptr1
        lda #>str_title
        sta ptr1+1
        ldx #1
        ldy #STATUS_ROW
        jsr put_str

        ; nametable 0 from shadow (1 KB, attribute area rewritten below)
        bit PPUSTATUS
        lda #$20
        sta PPUADDR
        lda #$00
        sta PPUADDR
        lda #>SCREEN
        sta ptr0+1
        lda #0
        sta ptr0
        ldx #4
        ldy #0
@nt:    lda (ptr0),y
        sta PPUDATA
        iny
        bne @nt
        inc ptr0+1
        dex
        bne @nt

        lda #$23
        sta PPUADDR
        lda #$C0
        sta PPUADDR
        ldx #0
@at:    lda attr_table,x
        sta PPUDATA
        inx
        cpx #64
        bne @at

        ldx #29
        lda #0
@cd:    sta row_dirty,x
        dex
        bpl @cd

        lda theme
        jsr load_theme
        lda #$3F
        sta PPUADDR
        lda #$00
        sta PPUADDR
        ldx #0
@pal:   lda palette_buf,x
        sta PPUDATA
        inx
        cpx #32
        bne @pal
        rts
