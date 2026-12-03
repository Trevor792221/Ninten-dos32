; Test program (foreground): asks for a number and prints it doubled; "x"
; ends it with SYS_EXIT from inside a subroutine.
.include "sys.inc"
.segment "CODE"
main:   lda #<q
        ldx #>q
        jsr SYS_PRINT
        jsr SYS_READLINE
        sta ptr0
        stx ptr0+1
        ldy #0
        lda (ptr0),y
        cmp #'x'
        bne :+
        jsr deep
:       jsr SYS_NUMBER
        bcs main
        asl a
        jsr SYS_DEC8
        jmp SYS_NEWLINE
deep:   jsr deeper
        rts
deeper: lda #<bye
        ldx #>bye
        jsr SYS_PRINT
        jmp SYS_EXIT
q:      .byte "n? ", 0
bye:    .byte "bye", KEY_NL, 0
