; ---------------------------------------------------------------------------
; A download through the nesp32 (its HTTP service), for "install".
;
; The shell puts the URL at FETCH_URL, its length in f_urllen, and sets
; f_state to F_URL; then it waits for F_DONE or a failure ($80 + F_E*).  The
; NMI (net_poll) does one step a frame, as every exchange is made there:
;
;   F_URL   HTTP URL, 24 characters at a time
;   F_GET   HTTP GET with a new id, again until the reply has that id
;   F_WAIT  HTTP STATE every 8th frame until the fetch is done
;   F_READ  HTTP READ, 28 bytes at a time, into FILEBUF
;
; The nesp32 keeps a body's first 2 KB; a program is at most 768 bytes.
; ---------------------------------------------------------------------------
; (fetch_a.s is in programs.s and fetch_b.s in famikey.s: bank 7)

NESP_SVC_HTTP = $07
HTTP_URL      = 0
HTTP_GET      = 1
HTTP_STATE    = 2
HTTP_READ     = 3
FETCH_DONE    = 4               ; the nesp32's fetch states
FETCH_FAILED  = 5
FETCH_NOWIFI  = 1

F_URL      = 1
F_GET      = 2
F_WAIT     = 3
F_READ     = 4
F_DONE     = 5
F_ENONESP  = 1                  ; failures, $80 + these
F_EWIFI    = 2
F_EHTTP    = 3                  ; the server's status was not 200 (f_status)
F_EBIG     = 4
F_EFAIL    = 5
F_EQUIET   = 6
URL_PIECE  = 24
READ_PIECE = 28

net_fetch:
        lda net_state           ; a nesp32 that has answered the hello
        cmp #NS_LINKED
        bcs :+
        lda #F_ENONESP
        jmp f_fail
:       lda f_state
        cmp #F_GET
        bcc f_url
        beq f_get
        cmp #F_WAIT
        bne :+
        jmp f_wait
:       jmp f_read

f_url:  ldx #0                  ; AT, then up to 24 characters
        ldy f_at
        tya
        sta nesp_request
:       cpy f_urllen
        beq :+
        lda FETCH_URL,y
        sta nesp_request+1,x
        iny
        inx
        cpx #URL_PIECE
        bne :-
:       stx f_n
        inx
        txa
        tay
        lda #NESP_SVC_HTTP
        ldx #HTTP_URL
        jsr nesp_call
        bcs f_quiet
        lda nesp_status
        bne f_bad
        lda f_at
        clc
        adc f_n
        sta f_at
        cmp f_urllen
        bcc :+
        lda #F_GET
        sta f_state
:       rts

f_get:  lda f_id
        sta nesp_request
        ldy #1
        lda #NESP_SVC_HTTP
        ldx #HTTP_GET
        jsr nesp_call
        bcs f_quiet
        lda nesp_status
        bne f_bad
        lda nesp_reply+1        ; the reply is to this GET
        cmp f_id
        bne :+
        lda #F_WAIT
        sta f_state
:       rts

f_quiet:
        inc f_miss              ; no reply: again next frame, a second at most
        lda f_miss
        cmp #60
        bcc :+
        lda #F_EQUIET
        jmp f_fail
:       rts
f_bad:  lda #F_EFAIL
f_fail: ora #$80
        sta f_state
        rts

f_wait: inc f_tick
        lda f_tick
        and #7
        beq :+
        rts
:
        ldy #0
        lda #NESP_SVC_HTTP
        ldx #HTTP_STATE
        jsr nesp_call
        bcs f_quiet
        lda nesp_status
        bne f_bad
        sta f_miss
        lda nesp_reply          ; STATE
        cmp #FETCH_NOWIFI
        bne :+
        lda #F_EWIFI
        bne f_fail
:       cmp #FETCH_FAILED
        beq f_bad
        cmp #FETCH_DONE
        beq :+
        rts
:
        lda nesp_reply+2        ; the server's status: 200
        sta f_status
        ldx nesp_reply+3
        stx f_status+1
        cmp #200
        bne :+
        cpx #0
        beq :++
:       lda #F_EHTTP
        bne f_fail
:       lda nesp_reply+8        ; what the nesp32 holds of it
        sta f_len
        ldx nesp_reply+9
        stx f_len+1
        cmp #<(FETCH_MAX+1)
        txa
        sbc #>(FETCH_MAX+1)
        bcc :+
        lda #F_EBIG
        bne f_fail
:       lda #0
        sta f_off
        sta f_off+1
        lda #F_READ
        sta f_state
        rts

