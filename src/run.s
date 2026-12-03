; run [PROGRAM]: start a program from the disk; alone, list them.
; (shell.s puts this where v1.7's run was.)  Typing a program's name does
; the same (nav.s, ext_command).
        jsr get_word
        bcs @list
        jsr run_program
        bcc :+
        PRINT {"no such program", KEY_NL}
:       rts
@list:  PRINT "programs:"
        lda #0
        sta idx
@e:     ldx idx
        jsr fs_entry            ; ptr0 = entry X
        ldy #0
        lda (ptr0),y
        beq @n
        jsr is_program
        bne @n
        lda ptr0                ; (printing changes ptr0)
        sta local0
        lda ptr0+1
        sta local1
        jsr space
        ldy #0
:       lda (local0),y
        beq @n
        jsr term_putc
        iny
        cpy #8
        bne :-
@n:     inc idx
        lda idx
        cmp #FS_NDIR
        bne @e
        jmp newline

; Z set if directory entry ptr0's file starts "NX" (a program)
is_program:
        ldy #8                  ; its first block: FS_DATA + block x 128
        lda (ptr0),y
        lsr a
        sta ptr1+1
        lda #0
        ror a
        sta ptr1
        lda ptr1+1
        clc
        adc #>FS_DATA
        sta ptr1+1
        ldy #0
        lda (ptr1),y
        cmp #'N'
        bne :+
        iny
        lda (ptr1),y
        cmp #'X'
:       rts
