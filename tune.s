; tune: plays "Ode to Joy" on pulse 2, over and over, showing each note's
; name in its cell.  Silent while sound is off ("snd off").
.include "sys.inc"
.segment "CODE"

main:   lda #<name
        ldx #>name
        jsr SYS_LABEL
        lda #0
        sta local0              ; where it is in the tune
@l:     ldx local0
        lda notes,x
        cmp #$FF
        bne @n
        lda #0                  ; the end: from the start
        sta local0
        beq @l
@n:     sta local1              ; the note (0: a rest)
        beq @rest
        jsr SYS_INFO            ; X = sound on?
        cpx #0
        beq @rest
        ldy local1
        lda #$B6                ; 50% duty, no length counter, volume 6
        sta SQ2_VOL
        lda note_lo,y
        sta SQ2_LO
        lda note_hi,y
        sta SQ2_HI
@rest:  jsr SYS_CELL            ; the note's name, column 7
        clc
        adc #7
        tax
        ldy local1
        lda note_name,y
        ldy #WIDGET_ROW
        jsr SYS_PUTXY
        ldx local0
        lda lens,x
        sec
        sbc #3
        jsr SYS_SLEEP
        lda #$30                ; silence between notes
        sta SQ2_VOL
        lda #3
        jsr SYS_SLEEP
        inc local0
        jmp @l

name:   .byte "tune", 0
; Pulse periods (NTSC tuning): rest, C4 D4 E4 F4 G4 A4 B4 C5
note_lo:    .byte $00, <$1AB, <$17C, <$152, <$13F, <$11C, <$0FD, <$0E2, <$0D5
note_hi:    .byte $00, >$1AB, >$17C, >$152, >$13F, >$11C, >$0FD, >$0E2, >$0D5
note_name:  .byte "-CDEFGABC"
; note number and length in frames; $FF ends
notes:  .byte 3,3,4,5, 5,4,3,2, 1,1,2,3, 3,2,2
        .byte 3,3,4,5, 5,4,3,2, 1,1,2,3, 2,1,1, 0
        .byte $FF
lens:   .byte 16,16,16,16, 16,16,16,16, 16,16,16,16, 24,8,32
        .byte 16,16,16,16, 16,16,16,16, 16,16,16,16, 24,8,32, 32
