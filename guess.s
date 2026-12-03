; guess: guess the number (1-100).  A foreground program: it runs in the
; shell's place, reads your guesses and ends when you get it or type q.
.include "sys.inc"
.segment "CODE"

main:   lda #100
        jsr SYS_RANDOM
        clc
        adc #1
        sta local0              ; the number
        lda #0
        sta local1              ; tries
        lda #<intro
        ldx #>intro
        jsr SYS_PRINT
@loop:  lda #<prompt
        ldx #>prompt
        jsr SYS_PRINT
        jsr SYS_READLINE        ; A/X: the line
        sta ptr0
        stx ptr0+1
        ldy #0
        lda (ptr0),y
        cmp #'q'
        bne :+
        lda #<gave
        ldx #>gave
        jsr SYS_PRINT
        lda local0
        jsr SYS_DEC8
        jmp SYS_NEWLINE
:       jsr SYS_NUMBER
        bcs @loop
        inc local1
        cpx #0
        bne @high
        cmp local0
        beq @win
        bcs @high
        lda #<low
        ldx #>low
        jsr SYS_PRINT
        jmp @loop
@high:  lda #<high
        ldx #>high
        jsr SYS_PRINT
        jmp @loop
@win:   lda #<got
        ldx #>got
        jsr SYS_PRINT
        lda local1
        jsr SYS_DEC8
        lda #<tries
        ldx #>tries
        jmp SYS_PRINT

intro:  .byte "I picked 1-100. q quits", KEY_NL, 0
prompt: .byte "guess? ", 0
gave:   .byte "it was ", 0
low:    .byte "too low", KEY_NL, 0
high:   .byte "too high", KEY_NL, 0
got:    .byte "got it in ", 0
tries:  .byte " tries!", KEY_NL, 0
