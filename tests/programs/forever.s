; Test program (background): writes its task number and a table's letter
; in its cell forever.  Three can run at once, one in each slot.
.include "sys.inc"
.segment "CODE"
main:   lda #<name
        ldx #>name
        jsr SYS_LABEL
        jsr SYS_INFO
        sta local0
@l:     jsr SYS_CELL
        clc
        adc #3
        tax
        ldy local0
        lda letters-3,y         ; task 3: A, 4: B, 5: C
        ldy #WIDGET_ROW
        jsr SYS_PUTXY
        lda #2
        jsr SYS_SLEEP
        jmp @l
name:    .byte "forever", 0
letters: .byte "ABC"
