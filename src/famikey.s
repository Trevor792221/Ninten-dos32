; ---------------------------------------------------------------------------
; Family BASIC keyboard (HVC-007) driver for the Famicom expansion port.
;
;   $4016 write: bit 0 = reset to row 0, bit 1 = column, bit 2 = enable.
;                Column 1 -> 0 advances to the next row.
;   $4017 read:  bits 1-4 = 4 keys of the selected row/column, 0 = held.
;
; Scanned from the NMI after the vblank-critical work.  Newly pressed keys
; (and auto-repeat of the last one) are translated to ASCII and queued in
; KBQ; getkey reads them before the controller.  Presence is checked every
; scan (row 9 reads all-released, disabled matrix reads zero), so the
; driver stays silent on an NES, with a Zapper, or with nothing attached.
; ---------------------------------------------------------------------------
.segment "CODE"

KBD_ROWS = 9

kbd_init:
        ldx #KBD_ROWS*2-1
        lda #0
@l:     sta KBD_PREV,x
        dex
        bpl @l
        rts

; Wait >= 50 cycles after selecting a column (jsr+rts included: 56)
kbd_delay:
        ldy #9
@l:     dey
        bne @l
        rts

read_keyboard_v17:              ; Ninten-dos 32 scans with read_keyboard (ext.s)
        lda #$05                ; enable + reset to row 0
        sta JOY1
        nop                     ; >= 12 cycles before the first column select
        nop
        nop
        nop
        nop
        nop
        ldx #0
@row:   lda #$04                ; column 0 (advances row after column 1)
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        eor #$1E                ; 1 = held
        sta KBD_CUR,x
        inx
        lda #$06                ; column 1
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        eor #$1E
        sta KBD_CUR,x
        inx
        cpx #KBD_ROWS*2
        bne @row

        ; presence: row 9 has no keys (reads $1E), disabled matrix reads $00
        lda #$04
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        cmp #$1E
        bne @absent
        lda #$00
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        bne @absent

        ; a real user does not hold more than 6 keys: reject garbage
        ldy #0
        ldx #KBD_ROWS*2-1
@cnt:   lda KBD_CUR,x
        lsr a
@bits:  beq @nx
        lsr a
        bcc @bits
        iny
        bcs @bits
@nx:    dex
        bpl @cnt
        cpy #7
        bcs @absent
        lda #1
        sta kbd_present
        jmp @scan

@absent:
        lda #$00
        sta JOY1                ; leave the matrix disabled
        sta kbd_present
        sta kbd_rmask
        ldx #KBD_ROWS*2-1
@cp:    lda KBD_CUR,x
        sta KBD_PREV,x
        dex
        bpl @cp
        rts

@scan:  lda KBD_CUR+1           ; right shift: row 0 column 1 bit 2
        and #$04
        sta kbd_shift
        lda KBD_CUR+15          ; left shift: row 7 column 1 bit 1
        and #$02
        ora kbd_shift
        sta kbd_shift

        ldx #KBD_ROWS*2-1
@nib:   lda KBD_PREV,x
        eor #$FF
        and KBD_CUR,x
        beq @next
        sta kbd_tmp             ; newly pressed keys in this nibble
        stx kbd_nib
        txa
        asl a
        asl a
        sta kbd_idx
        lda #$02
        sta kbd_mask
@bit:   lda kbd_tmp
        and kbd_mask
        beq @nb
        ldy kbd_idx
        lda kbd_map,y
        beq @nb                 ; modifier / unmapped key
        lda kbd_nib
        sta kbd_rnib
        lda kbd_mask
        sta kbd_rmask
        sty kbd_ridx
        lda #20                 ; repeat delay
        sta kbd_rtime
        tya
        jsr kbd_emit
@nb:    inc kbd_idx
        asl kbd_mask
        lda kbd_mask
        cmp #$20
        bne @bit
        ldx kbd_nib
@next:  lda KBD_CUR,x
        sta KBD_PREV,x
        dex
        bpl @nib

        lda kbd_rmask           ; auto-repeat the last key while held
        beq @done
        ldx kbd_rnib
        and KBD_CUR,x
        beq @stop
        dec kbd_rtime
        bne @done
        lda #4                  ; repeat rate
        sta kbd_rtime
        lda kbd_ridx
        jmp kbd_emit
@stop:  lda #0
        sta kbd_rmask
@done:  rts

; Queue the character for matrix index A (shift applied)
kbd_emit:
        tay
        lda kbd_shift
        beq @lo
        lda kbd_map_shift,y
        jmp @q
@lo:    lda kbd_map,y
@q:     ldy kbq_head
        sta KBQ,y
        iny
        tya
        and #7
        cmp kbq_tail
        beq @full
        sta kbq_head
@full:  rts

; Pop a keyboard character: A = char, Z set if none
kbq_pop:
        ldx kbq_tail
        cpx kbq_head
        beq @none
        lda KBQ,x
        pha
        inx
        txa
        and #7
        sta kbq_tail
        pla
        rts
@none:  lda #0
        rts
