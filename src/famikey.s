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

; v1.7's matrix scan was here (260 bytes); ext.s has Ninten-dos 32's, which
; leaves OUT0 high.  Part of the nesp32 download has the space (the NMI
; runs it, so it must be in this bank).
famikey_hole:
        .include "fetch_b.s"
        .include "mailbox.s"
        .res 260 - (* - famikey_hole), $FF
.assert * - famikey_hole = 260, error, "the hole is v1.7's size"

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
