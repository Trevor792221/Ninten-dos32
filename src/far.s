; ---------------------------------------------------------------------------
; Reading other banks (segment CODE2, bank 7, which is always there).
;
; NESOS keeps bank 6 at $8000.  To read bank 0-5, it is switched in for a
; moment and bank 6 put back.  The NMI reads bank 6's tables (the keyboard
; map, the screen's row tables), so it must not come while another bank is
; in: NMI is turned off across the switch, and on again after.  If the
; vblank began meanwhile, the NMI comes as soon as it is on again, a few
; hundred cycles late at most (a read is 32 bytes or fewer).  No task can be
; switched in meanwhile either: that happens only in the NMI.
;
; Banks 6 and 7 are read where they are; bank 7 is at $C000, the others at
; $8000.  FAR_CPU ($FF) means "the address as the CPU sees it", for RAM and
; the cartridge's RAM.
; ---------------------------------------------------------------------------
.segment "CODE2"

FAR_CPU   = $FF
FAR_BANK  = 5                   ; Ninten-dos 32's own data
FAR_BUF   = FILEBUF             ; 32 bytes; the shell's file buffer is free
                                ; while a command of ours runs

; Copy Y bytes (1-32) from bank A, address far_ptr, to FAR_BUF.  far_ptr is
; the address the bytes have in their bank's place ($8000-$BFFF for banks
; 0-6, $C000-$FFFF for bank 7; bank 1's NES-Diag addresses $C000-$FFFF
; are read at $8000 + the same offset).  Destroys A, X, Y.
far_read:
        sty far_n
        cmp #FAR_CPU
        beq @near
        cmp #7
        beq @near
        tax
        lda far_ptr+1           ; the bank's place at $8000
        and #$3F
        ora #$80
        sta far_ptr+1
        cpx prg_now             ; the bank that is in already
        beq @near
        lda ppu_ctrl            ; NMI off
        and #$7F
        sta PPUCTRL
        txa
        jsr mmc1_prg
        jsr @copy
        ldx cur_task            ; the task's own bank back (banks.s)
        lda task_bank,x
        jsr mmc1_prg
        lda ppu_ctrl            ; NMI on (at once, if a vblank began)
        sta PPUCTRL
        rts
@near:
@copy:  ldy #0
:       lda (far_ptr),y
        sta FAR_BUF,y
        iny
        cpy far_n
        bne :-
        rts

; One byte: bank A, far_ptr -> A
far_byte:
        ldy #1
        jsr far_read
        lda FAR_BUF
        rts

; Print the zero-ended string at far_ptr in bank 5
far_print:
@next:  lda #FAR_BANK
        ldy #16
        jsr far_read
        ldx #0
:       lda FAR_BUF,x
        beq @r
        stx far_x
        jsr term_putc
        ldx far_x
        inx
        cpx #16
        bne :-
        lda far_ptr             ; on 16 bytes (far_read made it $8000-based)
        clc
        adc #16
        sta far_ptr
        bcc @next
        inc far_ptr+1
        bne @next
@r:     rts

; far_print, the string's address in X:A
far_print_at:
        sta far_ptr
        stx far_ptr+1
        jmp far_print
