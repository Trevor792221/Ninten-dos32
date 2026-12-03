; The rest of install (install.s): bios.s puts it where v1.7's
; bios_values was
install_fail:
        pha
        jsr newline
        pla
        and #$7F
        tax
        lda fail_lo-1,x
        sta ptr1
        lda fail_hi-1,x
        sta ptr1+1
        jsr print_str
        cpx #F_EHTTP
        bne :+
        lda f_status
        sta num
        lda f_status+1
        sta num+1
        jsr print_dec16
:       jmp newline
install_name:
        ldx #0                  ; wordbuf into the URL
:       lda wordbuf,x
        beq :+
        sta FETCH_URL,y
        iny
        inx
        cpx #8
        bne :-
:       rts

; Downloaded: a program?  Then save it
install_done:
        jsr newline
        lda FILEBUF
        cmp #'N'
        bne @np
        lda FILEBUF+1
        cmp #'X'
        bne @np
        lda f_len
        sta fsize
        lda f_len+1
        sta fsize+1
        jmp save_file
@np:    PRINT {"not a program", KEY_NL}
        rts
