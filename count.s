; count: counts as fast as it can and never sleeps or yields, to show the
; scheduler taking the CPU away from it every frame (preemption).
.include "sys.inc"
.segment "CODE"

main:   lda #<name
        ldx #>name
        jsr SYS_LABEL
@l:     inc local0              ; a 16-bit count in local0/local1
        bne :+
        inc local1
:       jsr SYS_CELL            ; shown as 4 hex digits after "n="
        clc
        adc #4
        tax
        ldy #WIDGET_ROW
        lda local1
        jsr SYS_HEXXY
        lda local0
        jsr SYS_HEXXY
        jmp @l

name:   .byte "n=", 0
