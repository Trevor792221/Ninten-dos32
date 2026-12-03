; The rest of the nesp32 download (fetch_a.s)
fb_quiet: jmp f_quiet           ; (in fetch_a.s)
fb_bad:   jmp f_bad
fb_fail:  jmp f_fail

f_read: lda f_off               ; OFFSET, COUNT
        sta nesp_request
        lda f_off+1
        sta nesp_request+1
        lda f_len               ; COUNT = the rest, 28 at most
        sec
        sbc f_off
        tax
        lda f_len+1
        sbc f_off+1
        bne :+
        cpx #READ_PIECE
        bcc :++
:       ldx #READ_PIECE
:       stx nesp_request+2
        ldy #3
        lda #NESP_SVC_HTTP
        ldx #HTTP_READ
        jsr nesp_call
        bcs fb_quiet
        lda nesp_status
        bne fb_bad
        sta f_miss
        lda nesp_reply+1        ; the piece asked for?
        cmp f_off
        bne @r
        lda nesp_reply+2
        cmp f_off+1
        bne @r
        lda #<FILEBUF           ; FILEBUF + offset
        clc
        adc f_off
        sta nmi_ptr
        lda #>FILEBUF
        adc f_off+1
        sta nmi_ptr+1
        lda nesp_reply_len      ; the bytes that came (not past COUNT)
        sec
        sbc #3
        cmp nesp_request+2
        bcc :+
        lda nesp_request+2
:       sta f_n
        ldy #0
:       cpy f_n
        beq :+
        lda nesp_reply+3,y
        sta (nmi_ptr),y
        iny
        bne :-
:       tya
        clc
        adc f_off
        sta f_off
        bcc :+
        inc f_off+1
:       lda f_off               ; all of it?
        cmp f_len
        lda f_off+1
        sbc f_len+1
        bcc @r
        lda #F_DONE
        sta f_state
@r:     rts

