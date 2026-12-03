; ---------------------------------------------------------------------------
; The nesp32 mailbox: one request of any service, from a task.
;
; Every exchange with the nesp32 is made in the NMI (nesp.s).  A task puts
; a request's payload at MB_REQ and calls nesp_req (A = service, X = op,
; Y = length); the NMI sends it at its next turn, again for up to half a
; second until a reply comes, and puts the reply at MB_REP.  It sends it
; again with nesp_again, so the nesp32 never does a thing twice.  (famikey.s
; puts this where v1.7's keyboard scan was: the NMI's part must be in bank 7.)
; ---------------------------------------------------------------------------

; NMI: the request, if there is one (net_poll, once the nesp32 is linked)
net_mailbox:
        lda mb_state            ; 3: no reply last time, the same again
        cmp #3
        bne :+
        jsr nesp_again
        jmp @back
:       ldy mb_len
        beq :++
:       lda MB_REQ-1,y
        sta nesp_request-1,y
        dey
        bne :-
:       lda mb_svc
        ldx mb_op
        ldy mb_len
        jsr nesp_call
@back:  bcs @none
        sta mb_status
        ldy nesp_reply_len
        sty mb_rlen
        beq :++
:       lda nesp_reply-1,y
        sta MB_REP-1,y
        dey
        bne :-
:       lda #2
        sta mb_state
        rts
@none:  lda #3                  ; (nesp_again: the nesp32 does it once)
        dec mb_tries
        bne :+
        lda #$80
:       sta mb_state
        rts

