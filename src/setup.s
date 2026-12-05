; ---------------------------------------------------------------------------
; nesp32: set up the nesp32's Wi-Fi and Bluetooth keyboard, with no other ROM.
;
; A screen like the BIOS's.  It does what nesp32's Setup program does, with
; the same services: NET for Wi-Fi (scan, name, password, join, forget) and
; KBD for a keyboard (scan, pair, forget).  The nesp32 keeps both over
; power-off.  While this runs, the hello asks for NET too (net_cfg); every
; hello asks for HTTP and KBD (btkbd.s), so a keyboard paired here types.
;
; This is code in bank 3 (banks.s): it calls only bank 7's routines, which
; read the copy of bank 6's tables at the start of bank 4.  Its exchanges go
; through the mailbox (mailbox.s), as every exchange is the NMI's.
; ---------------------------------------------------------------------------
.segment "OVL3"

NET_STATUS  = $00               ; NET's ops
NET_SCAN    = $01
NET_SCANNED = $02
NET_RESULT  = $03
NET_NAME    = $04
NET_PASS    = $05
NET_JOIN    = $06
NET_FORGET  = $07
KBD_STATE   = $00               ; KBD's
KBD_SCAN    = $02
KBD_FOUND   = $03
KBD_PAIR    = $04
KBD_FORGET  = $05
ST_BUSY     = $83

S          = FILEBUF + $20      ; (FILEBUF's first 32 bytes are far.s's)
s_sel      = S + 0
s_tick     = S + 1
s_wifi     = S + 2              ; NET WIFI_STATUS: WIFI, WHY, SIGNAL, ADDRESS[4]
s_why      = S + 3
s_sig      = S + 4
s_addr     = S + 5              ; 4
s_kbd      = S + 9              ; KBD STATE: KEYBOARD ($FF: no KBD)
s_n        = S + 10             ; entries in the list
s_i        = S + 11
s_auth     = S + 12
s_pwlen    = S + 13
s_nmlen    = S + 14
s_tries    = S + 15
s_name     = S + 16             ; 33: the network's name
s_kname    = S + 49             ; 25: the keyboard's
s_len      = S + 75
LIST       = FILEBUF + $80      ; 12 x 36: name (33), signal, auth, index
L_SIZE     = 36
L_MAX      = 12
PW         = FILEBUF + $250     ; the password (64), wiped after a join
NAMEBUF    = FILEBUF + $290     ; a name being typed (33)

MENU_TOP   = 8
MENU_N     = 6
MSG_ROW    = 15

setup_main:
        lda #1                  ; hello again, with NET and KBD
        sta net_cfg
        jsr s_rehello
        lda #0
        sta s_sel
        PRINT {"looking for the nesp32", KEY_NL}
        lda #30                 ; up to 3 seconds for its hello
        sta s_tries
:       lda net_state
        cmp #NS_LINKED
        bcs @up
        lda #6
        jsr sleep
        dec s_tries
        bne :-
@up:
s_back: jsr s_status
        jsr s_draw
s_loop: jsr pad_pop
        bne @key
        lda #1
        jsr sleep
        inc s_tick              ; the status again every 2 seconds
        lda s_tick
        cmp #120
        bcc s_loop
        lda #0
        sta s_tick
        jsr s_status
        jsr s_draw_status
        jmp s_loop
@key:   sta s_i
        and #BTN_B|BTN_START
        bne @done
        lda s_i
        and #BTN_UP
        beq :+
        dec s_sel
        bpl @menu
        lda #MENU_N-1
        sta s_sel
        bne @menu
:       lda s_i
        and #BTN_DOWN
        beq :+
        inc s_sel
        lda s_sel
        cmp #MENU_N
        bcc @menu
        lda #0
        sta s_sel
        beq @menu
:       lda s_i
        and #BTN_A
        beq s_loop
        lda s_sel
        cmp #MENU_N-1
        beq @done
        asl a
        tax
        lda s_acts+1,x          ; the item's routine, by rts
        pha
        lda s_acts,x
        pha
        rts
@menu:  jsr s_draw_menu
        jmp s_loop
@done:  lda #0                  ; the usual hello again (Bluetooth off)
        sta net_cfg
        jsr s_rehello
        jsr term_clear
        lda #0
        sta term_row
        sta term_col
        rts
s_acts: .word s_join_scan-1, s_join_name-1, s_forget_net-1, s_pair-1, s_forget_kbd-1
; each ends with "jmp s_back"

s_rehello:
        lda #0                  ; NS_NONE, and a hello at once
        sta net_state
        sta net_wait
        sta net_wait+1
        rts

; ---- the screen ------------------------------------------------------------------
s_draw:
        jsr term_clear
        ldx #0
        ldy #0
        jsr s_at
        PRINT "NESP32 SETUP"
        jsr s_draw_status
        jsr s_draw_menu
        ldx #0
        ldy #TERM_ROWS-1
        jsr s_at
        PRINT "U/D choose  A: go  B: done"
        rts

s_draw_menu:
        ldy #MENU_TOP
        ldx #0
@l:     stx s_i
        tya
        pha
        ldx #0
        jsr s_at
        lda #' '
        ldx s_i
        cpx s_sel
        bne :+
        lda #'>'
:       jsr term_putc
        jsr space
        ldx s_i
        lda menu_lo,x
        sta ptr1
        lda menu_hi,x
        sta ptr1+1
        jsr print_str
        pla
        tay
        iny
        ldx s_i
        inx
        cpx #MENU_N
        bne @l
        rts
m_join:   .byte "join a network", 0
m_name:   .byte "join one by its name", 0
m_forget: .byte "forget the network", 0
m_pair:   .byte "pair a keyboard", 0
m_kforget:.byte "forget the keyboard", 0
m_done:   .byte "done", 0
menu_lo: .lobytes m_join, m_name, m_forget, m_pair, m_kforget, m_done
menu_hi: .hibytes m_join, m_name, m_forget, m_pair, m_kforget, m_done

; Rows 2-6: Wi-Fi and the keyboard
s_draw_status:
        ldy #2
        jsr s_clear5
        ldx #0
        ldy #2
        jsr s_at
        lda net_state
        cmp #NS_LINKED
        bcs :+
        cmp #NS_OLD
        beq @old
        PRINT "no nesp32 answers"
        rts
@old:   PRINT "update the nesp32 for this"
        rts
:       PRINT "wi-fi    "
        ldx s_wifi
        cpx #5
        bcc :+
        ldx #0
:       lda wifi_lo,x
        sta ptr1
        lda wifi_hi,x
        sta ptr1+1
        jsr print_str
        lda s_wifi
        cmp #4                  ; failed: why
        bne :+
        ldx s_why
        dex
        cpx #3
        bcs :+
        lda why_lo,x
        sta ptr1
        lda why_hi,x
        sta ptr1+1
        jsr print_str
:       lda s_name              ; the network
        beq @kbd
        ldx #0
        ldy #3
        jsr s_at
        PRINT "network  "
        lda #<s_name
        ldx #>s_name
        jsr s_print21
        lda s_wifi
        cmp #3
        bne @kbd
        ldx #0                  ; joined: its address and signal
        ldy #4
        jsr s_at
        PRINT "address  "
        lda #0
        sta s_i
@a:     ldx s_i
        lda s_addr,x
        jsr print_dec8
        inc s_i
        lda s_i
        cmp #4
        beq :+
        lda #'.'
        jsr term_putc
        jmp @a
:       jsr space
        lda s_sig
        jsr s_dbm
@kbd:   ldx #0
        ldy #5
        jsr s_at
        PRINT "keyboard "
        ldx s_kbd
        cpx #9
        bcc :+
        ldx #9                  ; no KBD
:       lda kbd_lo,x
        sta ptr1
        lda kbd_hi,x
        sta ptr1+1
        jsr print_str
        lda s_kname
        beq :+
        ldx #9
        ldy #6
        jsr s_at
        lda #<s_kname
        ldx #>s_kname
        jsr s_print21
:       rts

w_none:  .byte "not set up", 0
w_not:   .byte "not joined", 0
w_ing:   .byte "joining...", 0
w_yes:   .byte "joined", 0
w_fail:  .byte "failed: ", 0
wifi_lo: .lobytes w_none, w_not, w_ing, w_yes, w_fail
wifi_hi: .hibytes w_none, w_not, w_ing, w_yes, w_fail
y_pass:  .byte "password", 0
y_where: .byte "not found", 0
y_other: .byte "error", 0
why_lo:  .lobytes y_pass, y_where, y_other
why_hi:  .hibytes y_pass, y_where, y_other
k0: .byte "no Bluetooth here", 0
k1: .byte "starting", 0
k2: .byte "none paired", 0
k3: .byte "paired (asleep)", 0
k4: .byte "connected", 0
k5: .byte "looking...", 0
k6: .byte "looked", 0
k7: .byte "pairing...", 0
k8: .byte "pairing failed", 0
k9: .byte "update the nesp32", 0
kbd_lo: .lobytes k0, k1, k2, k3, k4, k5, k6, k7, k8, k9
kbd_hi: .hibytes k0, k1, k2, k3, k4, k5, k6, k7, k8, k9

; Ask the nesp32 how Wi-Fi and the keyboard stand
s_status:
        lda #0
        sta s_name
        sta s_kname
        lda #$FF
        sta s_kbd
        lda net_state
        cmp #NS_LINKED
        bcc @r
        lda #NESP_SVC_NET
        ldx #NET_STATUS
        ldy #0
        jsr nesp_req
        bcs @r
        bne @k
        ldx #6                  ; WIFI WHY SIGNAL ADDRESS[4]
:       lda MB_REP,x
        sta s_wifi,x
        dex
        bpl :-
        ldx #7                  ; NAME_LEN, NAME
        lda #<s_name
        ldy #>s_name
        jsr s_take_name
@k:     lda #NESP_SVC_KBD
        ldx #KBD_STATE
        ldy #0
        jsr nesp_req
        bcs @r
        bne @r
        lda MB_REP
        sta s_kbd
        ldx #2                  ; NAME_LEN, NAME
        lda #<s_kname
        ldy #>s_kname
        jsr s_take_name
@r:     rts

; The name at MB_REP+X (its length first; cut to what came) into Y:A
s_take_name:
        sta ptr1
        sty ptr1+1
        ldy #0
        lda MB_REP,x            ; its length, or the bytes that came
        sta s_len
        txa
        sec
        adc #0                  ; + 1: where the name starts
        sta s_tries
        lda mb_rlen
        sec
        sbc s_tries
        bcc @z
        cmp s_len
        bcs :+
        sta s_len
:       ldx s_tries
:       cpy s_len
        beq @z
        cpy #32
        beq @z
        lda MB_REP,x
        sta (ptr1),y
        inx
        iny
        bne :-
@z:     lda #0
        sta (ptr1),y
        rts

; ---- the actions -----------------------------------------------------------------
s_join_scan:
        jsr s_need_net
        jsr s_msg
        PRINT "looking for networks..."
        lda #NET_SCAN           ; start (again while it is BUSY)
        ldx #NESP_SVC_NET
        jsr s_start
        jcs @out
        lda #0
        sta s_tries
@poll:  lda #30
        jsr sleep
        lda #NESP_SVC_NET
        ldx #NET_SCANNED
        ldy #0
        jsr nesp_req
        jcs @out
        lda MB_REP              ; SCAN: 2 done, 3 failed
        cmp #2
        beq @done
        cmp #3
        beq @fail
        inc s_tries
        lda s_tries
        cmp #40
        bcc @poll
@fail:  jsr s_msg
        PRINT "the scan failed"
        jmp s_wait_back
@done:  lda MB_REP+1            ; COUNT
        cmp #L_MAX+1
        bcc :+
        lda #L_MAX
:       sta s_n
        beq @none
        lda #0
        sta s_i
@get:   lda s_i                 ; SCAN_RESULT i: INDEX SIGNAL AUTH CHANNEL NAME_LEN NAME
        sta MB_REQ
        lda #NESP_SVC_NET
        ldx #NET_RESULT
        ldy #1
        jsr nesp_req
        bcs @out
        jsr s_entry
        lda MB_REP+1
        ldy #33
        sta (ptr0),y
        lda MB_REP+2
        iny
        sta (ptr0),y
        ldx #4
        lda ptr0
        ldy ptr0+1
        jsr s_take_name
        inc s_i
        lda s_i
        cmp s_n
        bne @get
        jsr s_choose
        bcs @out
        jsr s_entry             ; the chosen: its name and how it is locked
        ldy #34
        lda (ptr0),y
        sta s_auth
        ldy #0
:       lda (ptr0),y
        sta NAMEBUF,y
        beq :+
        iny
        bne :-
:       sty s_nmlen
        jmp s_join
@none:  jsr s_msg
        PRINT "no networks found"
        jmp s_wait_back
@out:   jmp s_lost

s_join_name:
        jsr s_need_net
        jsr s_msg
        PRINT {"the network's name:", KEY_NL}
        lda #LINE_MAX
        sta line_lim
        jsr readline
        ldy #0
:       cpy line_len
        beq :+
        lda linebuf,y
        sta NAMEBUF,y
        iny
        bne :-
:       lda #0
        sta NAMEBUF,y
        sty s_nmlen
        cpy #0
        beq s_back_j
        lda #1                  ; ask for a password (none: an open one)
        sta s_auth
        jmp s_join
s_back_j:
        jmp s_back

; Join NAMEBUF (s_nmlen), asking for a password if s_auth is 1
s_join: lda s_auth
        cmp #2
        bne :+
        jsr s_msg
        PRINT "the nesp32 can't join that"
        jmp s_wait_back
:       lda #0
        sta s_pwlen
        lda s_auth
        jeq @send
        jsr term_clear
        ldx #0
        ldy #0
        jsr s_at
        PRINT "password for "
        lda #<NAMEBUF
        ldx #>NAMEBUF
        jsr s_print21
        PRINT {KEY_NL, "type it in pieces if it is", KEY_NL, "long; an empty line ends it", KEY_NL}
@more:  lda #LINE_MAX
        sta line_lim
        jsr readline
        lda line_len
        beq @send
        ldy #0
:       ldx s_pwlen
        cpx #63
        beq @more
        lda linebuf,y
        sta PW,x
        inc s_pwlen
        iny
        cpy line_len
        bne :-
        jmp @more
@send:  lda #NET_NAME           ; the name, then the password, in pieces
        ldx s_nmlen
        lda #<NAMEBUF
        ldy #>NAMEBUF
        stx s_n
        ldx #NET_NAME
        jsr s_pieces
        jcs s_lost
        lda #<PW
        ldy #>PW
        ldx s_pwlen
        stx s_n
        ldx #NET_PASS
        jsr s_pieces
        php
        ldx #63                 ; the password: gone from here at once
        lda #0
:       sta PW,x
        dex
        bpl :-
        plp
        jcs s_lost
        lda s_nmlen             ; JOIN: NAME_LEN, PASSWORD_LEN
        sta MB_REQ
        lda s_pwlen
        sta MB_REQ+1
        lda #NESP_SVC_NET
        ldx #NET_JOIN
        ldy #2
        jsr nesp_req
        jcs s_lost
        jsr s_draw
        jsr s_msg
        PRINT "joining"
        lda #0
        sta s_tries
@wait:  lda #30                 ; how it goes: 20 seconds at most
        jsr sleep
        lda #'.'
        jsr term_putc
        jsr s_status
        lda s_wifi
        cmp #3
        beq @yes
        cmp #4
        beq @no
        inc s_tries
        lda s_tries
        cmp #40
        bcc @wait
@no:    jmp s_back
@yes:   jmp s_back

; Send the text at Y:A, s_n bytes, with op X, in pieces of 24 at OFFSET
; (an empty text: one empty piece).  C set if the nesp32 stopped answering.
s_pieces:
        sta ptr0
        sty ptr0+1
        stx s_tries             ; the op
        lda #0
        sta s_i                 ; offset
@p:     lda s_i
        sta MB_REQ
        ldx #0
        ldy s_i
:       cpy s_n
        beq :+
        cpx #24
        beq :+
        lda (ptr0),y
        sta MB_REQ+1,x
        inx
        iny
        bne :-
:       sty s_i
        inx                     ; + OFFSET
        txa
        tay
        lda #NESP_SVC_NET
        ldx s_tries
        jsr nesp_req
        bcs @r
        lda s_i
        cmp s_n
        bne @p
        clc
@r:     rts

s_forget_net:
        jsr s_need_net
        jsr s_sure
        bcs s_back_f
        lda #NESP_SVC_NET
        ldx #NET_FORGET
        ldy #0
        jsr nesp_req
        bcs s_lost
s_back_f:
        jmp s_back

; No reply, or no nesp32
s_lost: jsr s_msg
        PRINT "the nesp32 stopped answering"
s_wait_back:
        lda #90
        jsr sleep
        jmp s_back

s_pair:
        jsr s_need_net
        lda s_kbd
        jeq @noblue
        cmp #9
        jcs @noblue
        jsr s_msg
        PRINT {"put the keyboard in pairing", KEY_NL, "mode: looking..."}
        lda #KBD_SCAN           ; (BUSY while Bluetooth starts)
        ldx #NESP_SVC_KBD
        jsr s_start
        bcs s_lost
        lda #0
        sta s_tries
@poll:  lda #30
        jsr sleep
        jsr s_kstate
        jcs s_lost
        cmp #6                  ; the scan is over
        beq @over
        inc s_tries
        lda s_tries
        cmp #40
        bcc @poll
@over:  lda MB_REP+1            ; FOUND
        cmp #L_MAX+1
        bcc :+
        lda #L_MAX
:       sta s_n
        bne :+
        jsr s_msg
        PRINT "no keyboard found"
        jmp s_wait_back
:       lda #0
        sta s_i
@get:   lda s_i                 ; FOUND i: INDEX SIGNAL NAME_LEN NAME
        sta MB_REQ
        lda #NESP_SVC_KBD
        ldx #KBD_FOUND
        ldy #1
        jsr nesp_req
        bcs @lost
        jsr s_entry
        lda MB_REP+1
        ldy #33
        sta (ptr0),y
        lda #1                  ; (shown as needing nothing)
        iny
        lda #0
        sta (ptr0),y
        ldx #2
        lda ptr0
        ldy ptr0+1
        jsr s_take_name
        inc s_i
        lda s_i
        cmp s_n
        bne @get
        jsr s_choose
        bcs @back
        lda s_i                 ; PAIR i
        sta MB_REQ
        lda #NESP_SVC_KBD
        ldx #KBD_PAIR
        ldy #1
        jsr nesp_req
        bcs @lost
        jsr s_draw
        jsr s_msg
        PRINT "pairing"
        lda #0
        sta s_tries
@pw:    lda #30
        jsr sleep
        lda #'.'
        jsr term_putc
        jsr s_kstate
        bcs @lost
        cmp #3                  ; paired (and maybe connected)
        bcc :+
        cmp #5
        bcc @back
        cmp #8
        beq @back
:       inc s_tries
        lda s_tries
        cmp #40
        bcc @pw
@back:  jmp s_back
@lost:  jmp s_lost
@noblue:
        jsr s_msg
        PRINT "this nesp32 has no keyboard"
        jmp s_wait_back

s_forget_kbd:
        jsr s_need_net
        jsr s_sure
        bcs :+
        lda #NESP_SVC_KBD
        ldx #KBD_FORGET
        ldy #0
        jsr nesp_req
        bcc :+
        jmp s_lost
:       jmp s_back

; KBD STATE -> A (KEYBOARD); C set if no reply
s_kstate:
        lda #NESP_SVC_KBD
        ldx #KBD_STATE
        ldy #0
        jsr nesp_req
        bcs :+
        lda MB_REP
:       rts

; Start a scan: op A of service X, again a second later while it is BUSY.
; C set if it never starts.
s_start:
        sta s_i
        stx s_n
        lda #10
        sta s_tries
@s:     lda s_n
        ldx s_i
        ldy #0
        jsr nesp_req
        bcs @r
        cmp #ST_BUSY
        bne @ok
        lda #60
        jsr sleep
        dec s_tries
        bne @s
        sec
        rts
@ok:    clc
@r:     rts

; A nesp32 must be there for an action: or back to the screen, saying so
s_need_net:
        lda net_state
        cmp #NS_LINKED
        bcs :+
        pla                     ; (not back to the action)
        pla
        jsr s_msg
        PRINT "no nesp32 answers"
        jmp s_wait_back
:       rts

; "A: yes  B: no" -> C clear for yes
s_sure: jsr s_msg
        PRINT "sure? A: yes  B: no"
:       lda #1
        jsr sleep
        jsr pad_pop
        beq :-
        and #BTN_A
        bne :+
        sec
        rts
:       clc
        rts

; ---- a list to choose from ---------------------------------------------------
; LIST entry s_i -> ptr0
s_entry:
        lda #<LIST
        sta ptr0
        lda #>LIST
        sta ptr0+1
        ldx s_i
        beq @r
:       lda ptr0
        clc
        adc #L_SIZE
        sta ptr0
        bcc :+
        inc ptr0+1
:       dex
        bne :--
@r:     rts

; Choose one of the s_n entries: C clear and s_i, or C set for B
s_choose:
        lda #0
        sta s_sel
@draw:  jsr term_clear
        ldx #0
        ldy #0
        jsr s_at
        PRINT "choose one (B: none)"
        lda #0
        sta s_i
@l:     jsr s_entry
        lda s_i
        clc
        adc #2
        tay
        ldx #0
        jsr s_at
        lda #' '
        ldx s_i
        cpx s_sel
        bne :+
        lda #'>'
:       jsr term_putc
        jsr space
        jsr s_entry             ; (term_putc changes ptr0)
        lda ptr0
        ldx ptr0+1
        jsr s_print20
        lda #22
        sta term_col
        jsr s_entry
        ldy #33                 ; signal
        lda (ptr0),y
        jsr s_dbm
        jsr s_entry
        ldy #34                 ; a password: *
        lda (ptr0),y
        beq :+
        lda #'*'
        jsr term_putc
:       inc s_i
        lda s_i
        cmp s_n
        bne @l
@wait:  lda #1
        jsr sleep
        jsr pad_pop
        beq @wait
        sta s_i
        and #BTN_B
        bne @no
        lda s_i
        and #BTN_A
        bne @yes
        lda s_i
        and #BTN_UP
        beq :+
        dec s_sel
        jpl @draw
        inc s_sel
        jpl @draw
:       lda s_i
        and #BTN_DOWN
        beq @wait
        inc s_sel
        lda s_sel
        cmp s_n
        jcc @draw
        dec s_sel
        jcs @draw
@yes:   lda s_sel
        sta s_i
        clc
        rts
@no:    sec
        rts

; ---- little things ---------------------------------------------------------------
; The cursor to column X, row Y
s_at:   stx term_col
        sty term_row
        rts

; Clear the message line and put the cursor there
s_msg:  ldy #MSG_ROW
        jsr s_clear2
        ldx #0
        ldy #MSG_ROW
        jmp s_at

; Clear rows Y, Y+1 (s_clear2) or Y..Y+4 (s_clear5) of the terminal
s_clear5:
        lda #5
        bne :+
s_clear2:
        lda #2
:       sta s_n
        tya
        clc
        adc #TERM_TOP
        tay
:       lda #' '
        jsr fill_row
        iny
        dec s_n
        bne :-
        rts

; Print the string at X:A, 20 or 21 characters at most
s_print20:
        ldy #20
        bne :+
s_print21:
        ldy #21
:       sty s_tries
        sta ptr1
        stx ptr1+1
        ldy #0
:       lda (ptr1),y
        beq :+
        jsr term_putc
        iny
        cpy s_tries
        bne :-
:       rts

; Print signal A (dBm, signed) as "-60dBm"
s_dbm:  tax
        bpl :+
        lda #'-'
        jsr term_putc
        txa
        eor #$FF
        clc
        adc #1
:       jsr print_dec8
        PRINT "dBm"
        rts

        .include "mailbox_req.s"
