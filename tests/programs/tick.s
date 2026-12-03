; Test program (background): counts 0-4 in its cell, a step every 30 frames,
; then ends itself with SYS_EXIT.  Its count is in BSS, which must start 0.
.include "sys.inc"
.segment "CODE"
main:   lda #<name
        ldx #>name
        jsr SYS_LABEL
@l:     jsr SYS_CELL
        clc
        adc #7
        tax
        lda count
        clc
        adc #'0'
        ldy #WIDGET_ROW
        jsr SYS_PUTXY
        jsr wait                ; a subroutine of its own (relocated jsr)
        inc count
        lda count
        cmp #5
        bne @l
        jmp SYS_EXIT
wait:   lda #30
        jmp SYS_SLEEP
name:   .byte "tick", 0
.segment "BSS"
count:  .res 1
