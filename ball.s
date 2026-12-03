; ball: a sprite bouncing around the terminal, a pixel a frame.  It uses
; sprite (task + 8), which the OS hides again when the program ends.
.include "sys.inc"
.segment "CODE"

main:   lda #<name
        ldx #>name
        jsr SYS_LABEL
        jsr SYS_INFO            ; A = my task
        sta local4
        asl a                   ; start x: 20 + task x 32
        asl a
        asl a
        asl a
        asl a
        adc #20
        sta local0              ; x
        lda #64
        sta local1              ; y
        lda #1
        sta local2              ; dx
        sta local3              ; dy
@l:     lda local0
        clc
        adc local2
        sta local0
        cmp #2
        bcs :+
        lda #1
        sta local2
:       lda local0
        cmp #240
        bcc :+
        lda #$FF
        sta local2
:       lda local1
        clc
        adc local3
        sta local1
        cmp #TERM_TOP*8+1
        bcs :+
        lda #1
        sta local3
:       lda local1
        cmp #(TERM_TOP+TERM_ROWS)*8-9
        bcc :+
        lda #$FF
        sta local3
:       lda local4              ; sprite (task + 8)
        clc
        adc #8
        asl a
        asl a
        tax
        lda local1
        sta OAM,x
        lda #$09                ; the ball's tile
        sta OAM+1,x
        lda #$02                ; sprite palette 2
        sta OAM+2,x
        lda local0
        sta OAM+3,x
        lda #1
        jsr SYS_SLEEP
        jmp @l

name:   .byte "ball", 0
