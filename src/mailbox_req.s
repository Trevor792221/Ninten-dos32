; The task's half of the mailbox (mailbox.s), in bank 4 with its one user.
; A task: send a request and wait for its reply.  C clear and A = its
; status (MB_REP, mb_rlen: the reply), or C set: no reply.
nesp_req:
        sta mb_svc
        stx mb_op
        sty mb_len
        lda #30
        sta mb_tries
        lda #1
        sta mb_state
:       lda net_state           ; no nesp32 (any more): no reply
        cmp #NS_LINKED
        bcc @gone
        lda #1
        jsr sleep
        lda mb_state            ; 1 or 3: not answered yet
        lsr a
        bcs :-
        lda mb_state
        asl a                   ; $80: carry set
        lda mb_status
        rts
@gone:  lda #0
        sta mb_state
        sec
        rts
