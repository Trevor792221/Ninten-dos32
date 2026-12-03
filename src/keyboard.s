; ---------------------------------------------------------------------------
; On-screen keyboard driven by controller 1.
;   D-pad  move      A  press key      B  backspace
;   START  enter     SELECT  toggle shift (caps/symbols)
; The selected key is highlighted by sprite 0 drawn *behind* the background,
; so the key's glyph appears on a coloured block.
; ---------------------------------------------------------------------------
.segment "CODE"

; Draw all keys for the current shift state plus the hint line
kb_draw:
        lda #0
        sta idx
        ldy #KB_TOP
@row:   ldx #2
@col:   stx cnt
        ldx idx
        lda kb_shift
        beq @lo
        lda kb_upper,x
        jmp @m
@lo:    lda kb_lower,x
@m:     jsr key_tile
        ldx cnt
        jsr put_char
        inc idx
        inx
        inx
        cpx #2+KB_COLS*2
        bne @col
        iny
        cpy #KB_TOP+KB_ROWS
        bne @row

        lda #0
        sta tmp2
        lda #<str_hint
        sta ptr1
        lda #>str_hint
        sta ptr1+1
        ldx #2
        ldy #HINT_ROW
        jmp put_str

; key code -> display tile
key_tile:
        cmp #KEY_BS
        bne :+
        lda #$06
        rts
:       cmp #KEY_ENTER
        bne :+
        lda #$05
        rts
:       cmp #KEY_SHIFT
        bne :+
        lda #$07
        rts
:       cmp #' '
        bne :+
        lda #$08
:       rts

; Position the highlight sprite over the selected key
kb_sprite:
        lda kb_row
        clc
        adc #KB_TOP
        asl a
        asl a
        asl a
        sbc #0
        sta OAM+0
        lda #$01
        sta OAM+1
        lda #$20                ; behind background, sprite palette 0
        sta OAM+2
        lda kb_col
        asl a
        adc #2
        asl a
        asl a
        asl a
        sta OAM+3
        rts

; A = key code under the cursor
kb_code:
        ldx kb_row
        lda kb_rowbase,x
        clc
        adc kb_col
        tax
        lda kb_shift
        beq :+
        lda kb_upper,x
        rts
:       lda kb_lower,x
        rts

kb_toggle_shift:
        lda kb_shift
        eor #1
        sta kb_shift
        jsr key_click
        jmp kb_draw

; getkey: block (sleeping) until the user enters a key; returns its code.
getkey:
@loop:  jsr term_cursor
        jsr kbq_pop             ; Family BASIC keyboard first
        bne @ret
        jsr pad_pop
        bne @ev
        lda #1
        jsr sleep
        jmp @loop
@ev:    sta op
        and #BTN_A
        beq @notA
        jsr kb_code
        cmp #KEY_SHIFT
        bne @ret
        jsr kb_toggle_shift
        jmp @loop
@notA:  lda op
        and #BTN_B
        beq @notB
        lda #KEY_BS
        bne @ret
@notB:  lda op
        and #BTN_START
        beq @notSt
        lda #KEY_ENTER
        bne @ret
@notSt: lda op
        and #BTN_SELECT
        beq @dirs
        jsr kb_toggle_shift
        jmp @loop
@ret:   pha
        lda frame_lo            ; key timing seeds the random generator
        eor rng
        sta rng
        jsr key_click
        pla
        rts

@dirs:  lda op
        and #BTN_UP
        beq :+
        dec kb_row
        bpl :+
        lda #KB_ROWS-1
        sta kb_row
:       lda op
        and #BTN_DOWN
        beq :+
        inc kb_row
        lda kb_row
        cmp #KB_ROWS
        bcc :+
        lda #0
        sta kb_row
:       lda op
        and #BTN_LEFT
        beq :+
        dec kb_col
        bpl :+
        lda #KB_COLS-1
        sta kb_col
:       lda op
        and #BTN_RIGHT
        beq :+
        inc kb_col
        lda kb_col
        cmp #KB_COLS
        bcc :+
        lda #0
        sta kb_col
:       jsr kb_sprite
        jmp @loop

; readline: edit a line into linebuf (max 27 chars).  line_len = length.
LINE_MAX = 27
readline:
        lda #0
        sta line_len
@k:     jsr getkey
        cmp #KEY_ENTER
        beq @enter
        cmp #KEY_BS
        beq @bs
        ldx line_len
        cpx line_lim            ; v1.7: #LINE_MAX (the shell's is shorter)
        bcs @k
        sta linebuf,x
        inc line_len
        jsr term_putc
        jmp @k
@bs:    lda line_len
        beq @k
        dec line_len
        lda #KEY_BS
        jsr term_putc
        jmp @k
@enter: ldx line_len
        lda #0
        sta linebuf,x
        jsr cursor_off
        jmp newline
