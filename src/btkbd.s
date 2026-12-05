; ---------------------------------------------------------------------------
; A Bluetooth keyboard, through the nesp32 (its KBD service).
;
; Every hello asks for KBD (unless the nesp32's firmware has none), so a
; keyboard paired with the nesp32 (the "nesp32" command pairs one) types
; at the prompt, in BASIC and in the editor.  It is one more way into the
; Family BASIC keyboard's queue, KBQ, which getkey reads first.
;
; In the NMI, on a frame with no other exchange: KBD STATE every 2 seconds
; until a keyboard is connected; then KBD KEYS every third frame, and STATE
; again now and then (to see it go).  KEYS is asked only once the last
; reply's keys are all in the queues, so keys typed while the console is
; busy wait on the nesp32.  A KEYS whose reply was lost is sent again with
; nesp_again, which gets the same keys again, not new ones.
;
; Keys: printable ASCII as it is; Enter, Backspace, Tab (a space); the
; arrows, Escape (B), Ctrl+Enter (START) and Ctrl+Escape (SELECT) as the
; controller's buttons, as on nesp32's own cartridge.
;
; This is in bank 6, and bank 4 has a copy (tools/dupbank.py): the NMI can
; come while a task has either one in.
; ---------------------------------------------------------------------------
.segment "NMI6"

KBD_KEYS   = $01
KBD_STATEQ = $00
KB_FAST    = 3                  ; frames between KEYS
KB_SLOW    = 120                ; between STATEs, with no keyboard connected
KB_CHECK   = 64                 ; KEYS, then a STATE
; BK_BUF ($65F0, 16 bytes): the last KEYS reply's keys (nesos.inc)
bk_poll    = NET - 7            ; frames to the next KBD exchange
bk_cnt     = NET - 6            ; KEYS to the next STATE
bk_n       = NET - 5            ; keys in BK_BUF
bk_i       = NET - 4            ; of them, in the queues so far
bk_kb      = NET - 3            ; KBD STATE's KEYBOARD (4: connected)
bk_again   = NET - 2            ; 1: the last KEYS had no reply
net_nokbd  = NET - 1            ; 1: this nesp32 has no KBD service

; net_poll, on a frame with no other exchange
kb_poll:
        jsr kb_drain
        lda net_nokbd
        bne @r
        lda net_state
        cmp #NS_LINKED
        bcc @r
        dec bk_poll
        bne @r
        lda bk_n                ; not all taken yet
        jne @soon
        lda bk_kb
        cmp #4
        bne @state
        dec bk_cnt
        beq @state
        lda bk_again            ; KEYS: again, if the last was ours and lost
        beq @new
        lda nesp_tx+1
        cmp #NESP_SVC_KBD
        bne @new
        lda nesp_tx+2
        cmp #KBD_KEYS
        bne @new
        jsr nesp_again
        jmp @got
@new:   lda #NESP_SVC_KBD
        ldx #KBD_KEYS
        ldy #0
        jsr nesp_call
@got:   lda #1
        sta bk_again
        bcs @soon
        lda #0
        sta bk_again
        lda nesp_status
        bne @off
        lda nesp_reply          ; COUNT, then the keys
        cmp #17
        bcc :+
        lda #16
:       sta bk_n
        tax
        beq @fast
:       lda nesp_reply,x
        sta BK_BUF-1,x
        dex
        bne :-
        stx bk_i
@fast:  lda #KB_FAST
        sta bk_poll
@r:     rts
@state: lda #KB_CHECK
        sta bk_cnt
        lda #NESP_SVC_KBD
        ldx #KBD_STATEQ
        ldy #0
        jsr nesp_call
        bcs @slow
        lda nesp_status
        bne @off
        lda nesp_reply          ; KEYBOARD
        sta bk_kb
        cmp #4
        beq @fast
@slow:  lda #KB_SLOW
        sta bk_poll
        rts
@off:   lda #0                  ; INACTIVE or the like: the next hello sees
        sta bk_kb
        beq @slow
@soon:  lda #1
        sta bk_poll
        rts

; The keys of BK_BUF into KBQ and the controller's queue, while they fit
kb_drain:
        ldx bk_i
@l:     cpx bk_n
        beq @all
        lda BK_BUF,x
        cmp #$7F
        bcs @next               ; (none)
        cmp #' '
        bcs @key
        cmp #$0A                ; Enter
        bne :+
        lda #KEY_ENTER
        bne @key
:       cmp #KEY_BS
        beq @key
        cmp #$09                ; Tab
        bne :+
        lda #' '
        bne @key
:       ldy #BTN_B
        cmp #$1B                ; Escape
        beq @pad
        sec
        sbc #$11                ; $11-$18: arrows, page keys, START, SELECT
        cmp #8
        bcs @next
        tay
        lda kb_btn,y
        beq @next
        tay
@pad:   tya
        ldy padq_head
        sta padq,y
        iny
        tya
        and #7
        cmp padq_tail
        beq @full
        sta padq_head
        bne @next
@key:   ldy kbq_head
        sta KBQ,y
        iny
        tya
        and #7
        cmp kbq_tail
        beq @full
        sta kbq_head
@next:  inx
        bne @l
@full:  stx bk_i
        rts
@all:   lda #0
        sta bk_n
        sta bk_i
        rts
kb_btn: .byte BTN_UP, BTN_DOWN, BTN_LEFT, BTN_RIGHT, 0, 0, BTN_START, BTN_SELECT

; The hello's services: HTTP, KBD if it has it, NET while "nesp32" sets up.
; Y = how many.
kb_hello_svcs:
        ldy #0
        lda #NESP_SVC_HTTP
        sta nesp_request + NESP_HELLO_FIXED,y
        iny
        lda net_nokbd
        bne :+
        lda #NESP_SVC_KBD
        sta nesp_request + NESP_HELLO_FIXED,y
        iny
:       lda net_cfg
        beq :+
        lda #NESP_SVC_NET
        sta nesp_request + NESP_HELLO_FIXED,y
        iny
:       lda #0                  ; a hello starts KBD from nothing
        sta bk_kb
        rts

; The hello's status was not 0: a firmware with no KBD says hello again
; without it; otherwise NS_OLD (update the nesp32)
kb_old: lda nesp_status
        cmp #$80                ; NO_SERVICE
        bne @old
        lda net_nokbd
        bne @old
        inc net_nokbd
        rts                     ; (NS_NONE: hello again)
@old:   lda #NS_OLD
        sta net_state
        rts
