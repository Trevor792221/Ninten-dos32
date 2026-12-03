; spin: a spinner in its cell of the status area, a step every 6 frames.
; It sleeps between steps, so it costs the other tasks almost nothing.
.include "sys.inc"
.segment "CODE"

main:   lda #<name
        ldx #>name
        jsr SYS_LABEL
@l:     jsr SYS_CELL            ; column 7 of my cell
        clc
        adc #7
        tax
        lda local0
        and #3
        tay
        lda chars,y
        ldy #WIDGET_ROW
        jsr SYS_PUTXY
        inc local0
        lda #6
        jsr SYS_SLEEP
        jmp @l

name:   .byte "spin", 0
chars:  .byte "|/-", $5C
