; ---------------------------------------------------------------------------
; install NAME [URL]: download a program with the nesp32 and save it.
;
; Without a URL it comes from the program's branch of the Ninten-dos32
; repository: <url_base>NAME/NAME.nxe.  (GitHub serves that only while the
; repository is public: the nesp32 cannot sign in.)  This is v1.7's "guess"
; command's place: commands.s puts it there, at cmd_guess.
; ---------------------------------------------------------------------------
cmd_install:
        jsr get_word
        bcc :+
        PRINT {"install NAME [URL]", KEY_NL}
        rts
:       jsr skip_sp
        ldy #0
        lda linebuf,x
        beq @base
:       lda linebuf,x           ; the URL given
        jsr name_end
        beq @go
        sta FETCH_URL,y
        inx
        iny
        bne :-
@base:  lda url_base,y          ; the branch's raw file
        beq :+
        sta FETCH_URL,y
        iny
        bne @base
:       jsr install_name
        lda #'/'
        sta FETCH_URL,y
        iny
        jsr install_name
        ldx #0
:       lda url_ext,x
        sta FETCH_URL,y
        iny
        inx
        cpx #4
        bne :-
@go:    sty f_urllen
        lda #0
        sta f_at
        sta f_miss
        sta f_tick
        inc f_id
        lda #F_URL
        sta f_state
        PRINT "downloading"
@w:     lda #20
        jsr sleep
        lda #'.'
        jsr term_putc
        lda f_state
        bpl :+
        jmp install_fail
:
        cmp #F_DONE
        bne @w
        jmp install_done
