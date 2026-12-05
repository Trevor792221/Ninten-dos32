; ---------------------------------------------------------------------------
; D:\, the SD card in XS-1 (hardware/external-storage/README.md, section 6)
;
; Any of these with a D:\ name in it comes here (find_cmd2 and d_check, in
; bank 6, see that), not to v1.7's command:
;
;   dir D:\              the card's files (in its /ND32/ folder), sizes, free
;   type D:\NAME         a file as text (cat too)
;   cp D:\NAME [NAME]    from the card to C:\ (copy too)
;   cp NAME D:\[NAME]    from C:\ to the card; NAME.NXE for a program,
;                        NAME.TXT for anything else, unless the name says
;   del D:\NAME          delete (rm too)
;   ren D:\OLD NEW       rename on the card (mv too)
;   run D:\NAME          run a program of up to 512 bytes, straight from it
;
; NAME with no extension finds NAME, NAME.NXE or NAME.TXT on the card (run
; tries NAME.NXE first).  Each command is one XSP session: the NMI off, a
; HELLO (and SETDATE, with the clock, once the nesp32 has set it), then its
; requests; between blocks the session is paused to print.  C:\ names are 8
; characters with no extension, so a card's GAME.NXE becomes C:\game.
;
; A copy to C:\ is written into blocks of its own and becomes the file only
; once all of it has come: one that fails leaves C:\ as it was (unless the
; disk only had room once the old copy was gone).
;
; Code in bank 4, with xs.s (banks.s): only bank 7's routines.
; ---------------------------------------------------------------------------
.segment "OVL"

XC_DIR    = $02
XC_STAT   = $03
XC_OPEN   = $04
XC_READ   = $05
XC_WRITE  = $06
XC_CLOSE  = $07
XC_CREATE = $08
XC_DELETE = $09
XC_RENAME = $0A
XC_SETDATE = $0B
XS_EXISTS = $03
XS_NOTFOUND = $02


; FILEBUF + $300-$3FF: what xs.s leaves alone ($0700-$07FF)
DV        = FILEBUF + $300
D_OP      = DV + 0              ; d_check: which command (D_DIR ...)
D_RUN     = DV + 1              ; 1: run what is in FILEBUF (d_check does)
D_SP      = DV + 2              ; the stack at d_command, for d_fail
D_ON      = DV + 3              ; 1: in a session
D_CHAIN   = DV + 4              ; C:\ blocks of a copy not yet a file ($FF none)
D_SIZE    = DV + 5              ; 3
D_OFF     = DV + 8              ; 3
D_HANDLE  = DV + 11             ; $FF: none open
D_BLK     = DV + 12
D_OLD     = DV + 13             ; C:\ entry of the old copy ($FF none)
D_SLOT    = DV + 14             ; C:\ entry for the new one
D_NEED    = DV + 15
D_FREE    = DV + 16             ; 3: the card's free KB (HELLO)
D_N       = DV + 19             ; 16 bit: bytes in a reply
D_FB      = DV + 21             ; xs_fill's block
D_TRY     = DV + 22
D_CNT     = DV + 23             ; 16 bit: files listed
D_SES     = DV + 25             ; 1: a session begun (it may be paused)
D_T1      = DV + 26             ; counters kept over term_putc and the like
D_T2      = DV + 27
D_T3      = DV + 28
D_KEEP    = DV + $80            ; 4: run: the file's first bytes, over a CLOSE
P         = DV + $20            ; an argument as it is read
P_DRV     = 0                   ; 1: D:\
P_N11     = 1                   ; 11: NAME    EXT, upper case
P_C8      = 12                  ; 9: name, lower case, zero padded (C:\)
P_EXT     = 21                  ; 1: it had an extension
P_HAS     = 22                  ; 1: a name
P_ANY     = 23                  ; 1: an argument at all
P_SIZE    = 24
A1        = DV + $40
A2        = DV + $60

D_DIR  = 0                      ; d_check's codes
D_TYPE = 1
D_CP   = 2
D_DEL  = 3
D_REN  = 4
D_RUN_ = 5

d_command:
        tsx
        stx D_SP
        lda #0
        sta D_ON
        sta D_SES
        sta D_RUN
        lda #$FF
        sta D_CHAIN
        sta D_HANDLE
        lda xs_magic            ; XS-1's settings (xs.s)
        cmp #XS_MAGIC
        beq :+
        jsr xs_defaults
:       ldx #A1-P               ; the arguments
        jsr d_arg
        ldx #A2-P
        jsr d_arg
        lda D_OP
        asl a
        tax
        lda d_ops+1,x
        pha
        lda d_ops,x
        pha
        rts
d_ops:  .word d_dir-1, d_type-1, d_cp-1, d_del-1, d_ren-1, d_run-1

; Every way out: a file left open closed, the session ended, a copy's
; blocks given back
d_finish:
        lda D_HANDLE
        cmp #$FF
        beq :+
        jsr d_resume
        lda D_HANDLE
        sta XQ+1
        lda #$FF
        sta D_HANDLE
        lda #XC_CLOSE
        ldx #1
        jsr xs_q
        jsr xs_ask              ; (no reply: XS-1 closes it in 2 seconds)
:       jsr d_pause
        lda D_CHAIN
        cmp #$FF
        beq :+
        jsr fs_free_chain
        lda #$FF
        sta D_CHAIN
:       rts

; Print the message at the jsr (PRINT's way), then out of the command
d_fail:
        jsr d_pause
        pla
        tay
        pla
        tax
        tya
        jsr d_inline            ; X:A+1 the text
        ldx D_SP
        txs
        jmp d_finish
d_inline:
        clc
        adc #1
        sta ptr1
        txa
        adc #0
        sta ptr1+1
        jmp print_str

; ---- the line's arguments -------------------------------------------------------
; The next argument into A1 or A2 (X: its offset from P, by way of P)
d_arg:
        stx local0
        ldy #P_SIZE-1
        lda #0
:       sta P,y
        dey
        bpl :-
        ldy #10
        lda #' '
:       sta P+P_N11,y
        dey
        bpl :-
        ldx ap
:       lda linebuf,x           ; spaces
        cmp #' '
        bne :+
        inx
        bne :-
:       cmp #0
        beq @end
        inc P+P_ANY
        lda linebuf+1,x         ; "d:" or "c:"
        cmp #':'
        bne @name
        lda linebuf,x
        ora #$20
        cmp #'d'
        bne :+
        inc P+P_DRV
:       inx
        inx
        lda linebuf,x
        cmp #'\'
        beq :+
        cmp #'/'
        bne @name
:       inx
@name:  ldy #0                  ; the name: 8 at most
@n:     lda linebuf,x
        beq @end
        cmp #' '
        beq @end
        cmp #'.'
        beq @ext
        cpy #8
        bcs :+
        jsr d_up
        sta P+P_N11,y
        lda linebuf,x
        jsr d_low
        sta P+P_C8,y
        iny
        sty P+P_HAS
:       inx
        bne @n
@ext:   inx
        inc P+P_EXT
        ldy #0
@e:     lda linebuf,x
        beq @end
        cmp #' '
        beq @end
        cpy #3
        bcs :+
        jsr d_up
        sta P+P_N11+8,y
        iny
:       inx
        bne @e
@end:   stx ap
        lda P+P_HAS             ; (an extension alone isn't a name)
        beq :+
        lda #1
        sta P+P_HAS
:       ldx local0
        ldy #0
:       lda P,y
        sta P,x
        inx
        iny
        cpy #P_SIZE
        bne :-
        rts

; Letters to upper case (d_up) or lower case (d_low)
d_up:   cmp #'a'
        bcc :+
        cmp #'z'+1
        bcs :+
        and #$DF
:       rts
d_low:  cmp #'A'
        bcc :+
        cmp #'Z'+1
        bcs :+
        ora #$20
:       rts

; ---- a session --------------------------------------------------------------------
; Start one: NMI off, HELLO, a card, SETDATE.  Out by d_fail if not.
d_begin:
        lda #1                  ; profiles the console reads: 0, and 1 if
        ldx xs_prof             ; the last HELLO (or "xs profile 1") chose it
        cpx #1
        bne :+
        lda #3
:       sta XQ+2
        lda #1
        sta XQ+1                ; XSP version
        lda #0                  ; HELLO is answered in profile 0
        jsr xs_set_prof
        lda #1
        sta D_SES
        jsr d_resume
        lda #XC_HELLO
        ldx #2
        jsr xs_q
        jsr xs_ask
        bcc :+
        jsr d_fail
        .byte "no XS-1: no answer on LOAD", KEY_NL, 0
:       lda XBUF+14
        and #1
        jsr xs_set_prof
        lda XBUF+10             ; flags: bit 0 a card
        and #1
        bne :+
        jsr d_fail
        .byte "D:\ has no card", KEY_NL, 0
:       ldx #2
:       lda XBUF+11,x
        sta D_FREE,x
        dex
        bpl :-
        lda date_year           ; the clock, once the nesp32 has set it
        ora date_year+1
        beq @r
        lda date_year           ; date: (year - 1980) << 9 | month << 5 | day
        sec
        sbc #<1980
        asl a
        sta XQ+2
        lda date_mon
        lsr a
        lsr a
        lsr a
        ora XQ+2
        sta XQ+2
        lda date_mon
        and #7
        asl a
        asl a
        asl a
        asl a
        asl a
        ora date_day
        sta XQ+1
        lda clk_hour            ; time: hour << 11 | minute << 5 | second / 2
        asl a
        asl a
        asl a
        sta XQ+4
        lda clk_min
        lsr a
        lsr a
        lsr a
        ora XQ+4
        sta XQ+4
        lda clk_min
        and #7
        asl a
        asl a
        asl a
        asl a
        asl a
        sta XQ+3
        lda clk_sec
        lsr a
        ora XQ+3
        sta XQ+3
        lda #XC_SETDATE
        ldx #4
        jsr xs_q
        jsr d_ask               ; (a card that can't take it: never mind)
@r:     rts

; Between blocks: the session paused (to print), and back
d_pause:
        lda D_ON
        beq :+
        jsr xs_off
        lda #0
        sta D_ON
:       rts
d_resume:
        lda D_SES
        beq :+
        lda D_ON
        bne :+
        jsr xs_on
        inc D_ON
:       rts

; Ask XQ; out by d_fail on no reply or B.  A = the status (Z set: OK).
d_ask:
        jsr xs_ask
        bcc :+
        jsr d_fail
        .byte "D:\: no answer (or B)", KEY_NL, 0
:       lda XBUF+6
        rts

; Ask XQ and want OK; out by d_fail with the status's words if not
d_ok:
        jsr d_ask
        bne d_status
        rts
d_status:
        pha
        jsr d_pause
        pla
        cmp #11
        bcc :+
        lda #11
:       tax
        txa
        pha
        PRINT "D:\: "
        pla
        tax
        lda d_err_lo,x
        sta ptr1
        lda d_err_hi,x
        sta ptr1+1
        jsr print_str
        jsr newline
        ldx D_SP
        txs
        jmp d_finish
de0:  .byte "ok", 0
de1:  .byte "no card", 0
de2:  .byte "file not found", 0
de3:  .byte "that name is in use", 0
de4:  .byte "the card is full", 0
de5:  .byte "too many files open", 0
de7:  .byte "XS-1 can't do that", 0
de8:  .byte "card error", 0
de9:  .byte "the card is read-only", 0
de10: .byte "bad name (8.3)", 0
de11: .byte "error", 0
d_err_lo: .lobytes de0, de1, de2, de3, de4, de5, de11, de7, de8, de9, de10, de11
d_err_hi: .hibytes de0, de1, de2, de3, de4, de5, de11, de7, de8, de9, de10, de11

; The 11-byte name at A1 (or A2: X = 0 or $20) into XQ+Y..
d_name_q:
        lda #11
        sta local1
:       lda A1+P_N11,x
        sta XQ,y
        inx
        iny
        dec local1
        bne :-
        rts

; A1's file on the card, found: with no extension, NAME, NAME.NXE or
; NAME.TXT (run: NAME.NXE first).  D_SIZE its size.  Out if none.
d_find:
        lda A1+P_HAS
        bne :+
        jsr d_fail
        .byte "which file on D:\?", KEY_NL, 0
:       lda #0
        sta D_TRY
@t:     lda A1+P_EXT
        bne @stat               ; the extension given: just that
        ldx D_TRY
        lda D_OP
        cmp #D_RUN_
        bne :+
        inx                     ; run: NXE, then none
        inx
        inx
:       lda d_exts,x
        sta A1+P_N11+8
        lda d_exts+6,x
        sta A1+P_N11+9
        lda d_exts+12,x
        sta A1+P_N11+10
@stat:  ldx #0
        ldy #1
        jsr d_name_q
        lda #XC_STAT
        ldx #11
        jsr xs_q
        jsr d_ask
        beq @got
        cmp #XS_NOTFOUND
        bne @bad
        lda A1+P_EXT
        bne @bad
        inc D_TRY
        lda D_TRY
        cmp #3
        bne @t
        lda #XS_NOTFOUND
@bad:   jmp d_status
@got:   ldx #2
:       lda XBUF+7,x
        sta D_SIZE,x
        dex
        bpl :-
        rts
; The extensions tried, a letter of each a row: none, NXE, TXT, NXE, none
d_exts: .byte ' ', 'N', 'T', 'N', ' ', ' '
        .byte ' ', 'X', 'X', 'X', ' ', ' '
        .byte ' ', 'E', 'T', 'E', ' ', ' '

; OPEN A1's file for reading: D_HANDLE
d_open:
        lda #0
        sta XQ+1
        ldx #0
        ldy #2
        jsr d_name_q
        lda #XC_OPEN
        ldx #12
        jsr xs_q
        jsr d_ok
        lda XBUF+7
        sta D_HANDLE
        lda #0
        sta D_OFF
        sta D_OFF+1
        sta D_OFF+2
        rts

; READ up to 512 bytes at D_OFF: D_N bytes at XBUF+7.  Z set if none left.
d_read:
        lda D_HANDLE
        sta XQ+1
        ldx #2
:       lda D_OFF,x
        sta XQ+2,x
        dex
        bpl :-
        lda #<512
        sta XQ+5
        lda #>512
        sta XQ+6
        lda #XC_READ
        ldx #6
        jsr xs_q
        jsr d_ok
        lda xs_len              ; the bytes: the payload less its status
        sec
        sbc #1
        sta D_N
        lda xs_len+1
        sbc #0
        sta D_N+1
        lda D_OFF
        clc
        adc D_N
        sta D_OFF
        lda D_OFF+1
        adc D_N+1
        sta D_OFF+1
        bcc :+
        inc D_OFF+2
:       lda D_N
        ora D_N+1
        rts

; CLOSE D_HANDLE
d_close:
        lda D_HANDLE
        sta XQ+1
        lda #$FF
        sta D_HANDLE
        lda #XC_CLOSE
        ldx #1
        jsr xs_q
        jmp d_ask

; ptr0 = XBUF+7, for walking a reply
d_rep:  lda #<(XBUF+7)            ; (term_putc changes ptr0: tptr, the
        sta tptr                ; tape driver's, is free between sessions)
        lda #>(XBUF+7)
        sta tptr+1
        rts

; Print the 11-byte name at (tptr) as NAME.EXT; A = the columns used
d_print_n11:
        lda #0
        sta D_T1
        sta D_T2                ; Y
@n:     ldy D_T2
        lda (tptr),y
        cmp #' '
        beq @x
        jsr term_putc
        inc D_T1
        inc D_T2
        lda D_T2
        cmp #8
        bne @n
@x:     lda #8
        sta D_T2
        tay
        lda (tptr),y
        cmp #' '
        beq @r
        lda #'.'
        jsr term_putc
        inc D_T1
@e:     ldy D_T2
        lda (tptr),y
        cmp #' '
        beq @r
        jsr term_putc
        inc D_T1
        inc D_T2
        lda D_T2
        cmp #11
        bne @e
@r:     lda D_T1
        rts

; ---- dir D:\ ------------------------------------------------------------------
d_dir:
        jsr d_begin
        lda #0
        sta D_CNT
        sta D_CNT+1
@more:  lda D_CNT
        sta XQ+1
        lda D_CNT+1
        sta XQ+2
        lda #XC_DIR
        ldx #2
        jsr xs_q
        jsr d_ok
        jsr d_pause
        jsr d_rep
        lda #0
        sta D_T3                ; entries in this reply
        lda xs_len              ; 15 bytes each, after the status
        sec
        sbc #1
        sta D_N
        lda xs_len+1
        sbc #0
        sta D_N+1
@e:     lda D_N+1
        bne :+
        lda D_N
        cmp #15
        bcc @end
:       jsr d_print_n11         ; NAME.EXT, then its size in column 13
        eor #$FF
        sec
        adc #13
        tax
:       jsr space
        dex
        bne :-
        ldy #11
        lda (tptr),y
        pha
        iny
        lda (tptr),y
        tax
        iny
        lda (tptr),y
        tay
        pla
        jsr u24
        lda #6
        jsr print_u24
        jsr newline
        inc D_CNT
        bne :+
        inc D_CNT+1
:       inc D_T3
        lda tptr
        clc
        adc #15
        sta tptr
        bcc :+
        inc tptr+1
:       lda D_N
        sec
        sbc #15
        sta D_N
        bcs @e
        dec D_N+1
        jmp @e
@end:   lda D_T3                ; a full reply: there may be more
        cmp #32
        bne @done
        jsr d_resume
        jmp @more
@done:  lda D_CNT
        sta num
        lda D_CNT+1
        sta num+1
        jsr print_dec16
        PRINT " file(s), "
        lda D_FREE
        ldx D_FREE+1
        ldy D_FREE+2
        jsr u24
        lda #0
        jsr print_u24
        PRINT {" KB free", KEY_NL}
        jmp d_finish

; ---- type D:\NAME ----------------------------------------------------------------
d_type:
        jsr d_begin
        jsr d_find
        jsr d_open
@b:     jsr d_read
        beq @end
        jsr d_pause
        jsr d_rep
        ldy #0
@c:     lda (tptr),y
        cmp #KEY_NL
        beq @put
        cmp #13
        beq @next
        cmp #' '
        bcc @dot
        cmp #$7F
        bcc @put
@dot:   lda #'.'
@put:   sty D_T1
        jsr term_putc
        ldy D_T1
@next:  iny
        bne :+
        inc tptr+1
:       dec D_N
        lda D_N
        cmp #$FF
        bne :+
        dec D_N+1
:       lda D_N
        ora D_N+1
        bne @c
        jsr d_resume
        jmp @b
@end:   jsr d_close
        jsr d_pause
        lda term_col
        beq :+
        jsr newline
:       jmp d_finish

; ---- del D:\NAME ------------------------------------------------------------------
d_del:
        jsr d_begin
        jsr d_find
        ldx #0
        ldy #1
        jsr d_name_q
        lda #XC_DELETE
        ldx #11
        jsr xs_q
        jsr d_ok
        jsr d_pause
        PRINT {"deleted", KEY_NL}
        jmp d_finish

; ---- ren D:\OLD NEW ----------------------------------------------------------------
d_ren:
        lda A2+P_HAS
        bne :+
        jsr d_fail
        .byte "ren D:\OLD NEW", KEY_NL, 0
:       jsr d_begin
        jsr d_find
        lda A2+P_EXT            ; NEW with no extension keeps OLD's
        bne :+
        ldx #2
@x:     lda A1+P_N11+8,x
        sta A2+P_N11+8,x
        dex
        bpl @x
:       ldx #0
        ldy #1
        jsr d_name_q
        ldx #A2-A1
        ldy #12
        jsr d_name_q
        lda #XC_RENAME
        ldx #22
        jsr xs_q
        jsr d_ok
        jsr d_pause
        PRINT {"renamed", KEY_NL}
        jmp d_finish

; ---- run D:\NAME ------------------------------------------------------------------
d_run:
        jsr d_begin
        jsr d_find
        lda D_SIZE+2            ; 512 bytes at most: one block
        jne @big
        lda D_SIZE+1
        cmp #>513
        bcc :+
        bne @big
        lda D_SIZE
        cmp #<513
        bcs @big
:       jsr d_open
        jsr d_read
        ldx #3                  ; CLOSE's request and reply land on the
:       lda XBUF+7,x            ; file's first bytes: kept aside meanwhile
        sta D_KEEP,x
        dex
        bpl :-
        jsr d_close
        jsr d_pause
        ldx #3
:       lda D_KEEP,x
        sta XBUF+7,x
        dex
        bpl :-
        jsr d_rep               ; FILEBUF: the file, as fs_load leaves it
        lda #<FILEBUF           ; (copied up from XBUF+7: it's above FILEBUF)
        sta ptr1
        lda #>FILEBUF
        sta ptr1+1
        lda D_N
        sta D_T1
        lda D_N+1
        sta D_T2
        ldy #0
@cp:    lda D_T1
        ora D_T2
        beq @done
        lda (tptr),y
        sta (ptr1),y
        iny
        bne :+
        inc tptr+1
        inc ptr1+1
:       lda D_T1
        bne :+
        dec D_T2
:       dec D_T1
        jmp @cp
@done:  lda D_N
        sta fsize
        lda D_N+1
        sta fsize+1
        ldx #8                  ; wordbuf: its name, for ps
:       lda A1+P_C8,x
        sta wordbuf,x
        dex
        bpl :-
        inc D_RUN               ; d_check runs it, back in bank 6
        jmp d_finish
@big:   jsr d_fail
        .byte "too big to run from D:\: cp it", KEY_NL, "to C:\ and run it there", KEY_NL, 0

; ---- cp ---------------------------------------------------------------------------
d_cp:
        lda A1+P_DRV
        beq @toD
        lda A2+P_DRV            ; D:\ to D:\: not here
        beq d_to_c
        jsr d_fail
        .byte "cp: one side must be C:\", KEY_NL, 0
@toD:   lda A2+P_DRV
        bne :+
        jsr d_fail
        .byte "cp: one side must be D:\", KEY_NL, 0
:       jmp d_to_d

; D:\NAME to C:\ (its own name, or A2's)
d_to_c:
        ldx #8                  ; the C:\ name
:       lda A1+P_C8,x
        ldy A2+P_HAS
        beq :+
        lda A2+P_C8,x
:       sta wordbuf,x
        dex
        bpl :--
        lda #0
        sta wordbuf+8
        jsr d_begin
        jsr d_find
        lda D_SIZE+2            ; what fits the disk at all
        jne @full
        lda D_SIZE              ; blocks: (size + 127) / 128
        clc
        adc #FS_BLKSZ-1
        sta D_T1
        lda D_SIZE+1
        adc #0
        jcs @full
        asl D_T1                ; (bit 7 into C)
        rol a
        jcs @full
        sta D_NEED
        cmp #FS_NBLK+1
        bcs @full
        lda #$FF
        sta D_OLD
        jsr fs_find             ; an old copy?
        bcs @noold
        stx D_OLD
        stx D_SLOT
        jmp @room
@noold: ldx #0                  ; a free entry for it
:       jsr fs_entry
        ldy #0
        lda (ptr0),y
        beq @slot
        inx
        cpx #FS_NDIR
        bne :-
        jsr d_fail
        .byte "C:\ has no room for another file", KEY_NL, 0
@slot:  stx D_SLOT
@room:  jsr fs_free_count
        cmp D_NEED
        bcs @alloc              ; room with the old copy kept until the end
        sta D_T2
        ldx D_OLD               ; room once the old copy is gone?
        cpx #$FF
        beq @full
        jsr fs_entry
        ldy #8
        lda (ptr0),y
        jsr fs_chain_len
        clc
        adc D_T2
        cmp D_NEED
        bcc @full
        ldx D_OLD
        jsr fs_delete
        lda #$FF
        sta D_OLD
        bne @alloc
@full:  jsr d_fail
        .byte "C:\ is full (df)", KEY_NL, 0
@alloc: lda #FAT_END            ; the chain, linked, not yet a file
        sta D_CHAIN
        sta D_T3                ; the last block so far
        lda D_NEED
        sta D_T2
@a:     lda D_T2
        beq @read
        ldx #0
:       lda FS_FAT,x
        cmp #FAT_FREE
        beq :+
        inx
        bne :-
:       lda #FAT_END
        sta FS_FAT,x
        lda D_T3
        cmp #FAT_END
        bne :+
        stx D_CHAIN
        beq :++
:       tay
        txa
        sta FS_FAT,y
:       stx D_T3
        dec D_T2
        jmp @a
@read:  jsr d_open
        lda D_CHAIN
        sta D_BLK
@b:     jsr d_read
        beq @end
        jsr d_rep               ; 128 bytes a block, the last fewer
@blk:   lda D_BLK
        cmp #FS_NBLK
        bcs @end                ; (more than STAT said: the rest stays)
        jsr blk_ptr
        ldy #0
:       lda (tptr),y
        sta (ptr1),y
        iny
        cpy #FS_BLKSZ
        beq :+
        cpy D_N
        bne :-
        lda D_N+1
        bne :-
:       ldx D_BLK
        lda FS_FAT,x
        sta D_BLK
        lda D_N                 ; D_N -= 128 (the block's worth)
        sec
        sbc #FS_BLKSZ
        sta D_N
        lda D_N+1
        sbc #0
        sta D_N+1
        bcc @b                  ; the reply used up
        ora D_N
        beq @b
        lda tptr
        clc
        adc #FS_BLKSZ
        sta tptr
        bcc @blk
        inc tptr+1
        bne @blk
@end:   jsr d_close
        ldx D_OLD               ; now it's the file: the old copy goes
        cpx #$FF
        beq :+
        jsr fs_delete
:       ldx D_SLOT
        jsr fs_entry
        ldy #8
        lda D_CHAIN
        sta (ptr0),y
        iny
        lda D_SIZE
        sta (ptr0),y
        iny
        lda D_SIZE+1
        sta (ptr0),y
        ldy #7                  ; the name, byte 0 last (fs_save's way)
:       lda wordbuf,y
        sta (ptr0),y
        dey
        bpl :-
        lda #$FF
        sta D_CHAIN
        jsr d_pause
        PRINT {"copied", KEY_NL}
        jmp d_finish

; C:\NAME to D:\ (NAME.NXE or NAME.TXT, or A2's name)
d_to_d:
        ldx #8
:       lda A1+P_C8,x
        sta wordbuf,x
        dex
        bpl :-
        lda #0
        sta wordbuf+8
        lda A1+P_HAS
        beq @nf
        jsr fs_find
        bcc :+
@nf:    jsr d_fail
        .byte "file not found", KEY_NL, 0
:       jsr fs_entry
        ldy #8
        lda (ptr0),y
        sta D_BLK
        iny
        lda (ptr0),y
        sta D_SIZE
        iny
        lda (ptr0),y
        sta D_SIZE+1
        lda #0
        sta D_SIZE+2
        lda A2+P_HAS            ; the card's name: A2's, or A1's
        bne :+
        ldx #7
@cn:    lda A1+P_N11,x
        sta A2+P_N11,x
        dex
        bpl @cn
:       lda A2+P_EXT            ; its extension: given, or NXE / TXT
        bne @named
        lda A1+P_EXT
        beq :+
        ldx #2                  ; (cp game.nxe D:\: the extension typed)
@ce:    lda A1+P_N11+8,x
        sta A2+P_N11+8,x
        dex
        bpl @ce
        bmi @named
:       ldx #3                  ; TXT
        lda D_SIZE+1
        bne :+
        lda D_SIZE
        cmp #3
        bcc @ext
:       lda D_BLK
        jsr blk_ptr
        ldy #0
        lda (ptr1),y
        cmp #'N'
        bne @ext
        iny
        lda (ptr1),y
        cmp #'X'
        bne @ext
        iny
        lda (ptr1),y
        cmp #1
        bne @ext
        ldx #0                  ; NXE
@ext:   lda d_x3,x
        sta A2+P_N11+8
        lda d_x3+1,x
        sta A2+P_N11+9
        lda d_x3+2,x
        sta A2+P_N11+10
@named: jsr d_begin
        lda #2
        sta D_TRY
@cr:    ldx #2                  ; CREATE size name
:       lda D_SIZE,x
        sta XQ+1,x
        dex
        bpl :-
        ldx #A2-A1
        ldy #4
        jsr d_name_q
        lda #XC_CREATE
        ldx #14
        jsr xs_q
        jsr d_ask
        beq @made
        cmp #XS_EXISTS          ; there already: replaced, as cp does on C:\
        bne @bad
        dec D_TRY
        beq @bad
        ldx #A2-A1
        ldy #1
        jsr d_name_q
        lda #XC_DELETE
        ldx #11
        jsr xs_q
        jsr d_ok
        jmp @cr
@bad:   jmp d_status
@made:  lda XBUF+7
        sta D_HANDLE
        lda #0
        sta D_OFF
        sta D_OFF+1
        sta D_OFF+2
@w:     lda D_SIZE              ; what's left: 512 at most a request
        sec
        sbc D_OFF
        sta D_N
        lda D_SIZE+1
        sbc D_OFF+1
        sta D_N+1
        ora D_N
        beq @shut
        lda D_N+1
        cmp #2
        bcc :+
        lda #<512
        sta D_N
        lda #>512
        sta D_N+1
:       lda D_HANDLE            ; WRITE handle offset data
        sta XQ+1
        ldx #2
:       lda D_OFF,x
        sta XQ+2,x
        dex
        bpl :-
        lda #XC_WRITE
        ldx #4
        jsr xs_q
        lda D_N
        sta XQ_PAT
        lda D_N+1
        sta XQ_PAT+1
        lda #1
        sta XQ_SRC
        lda D_BLK
        sta XQ_BLK
        jsr d_ok
        lda #0
        sta XQ_SRC
        ldy #4                  ; the next 4 blocks on
:       ldx D_BLK
        lda FS_FAT,x
        sta D_BLK
        dey
        bne :-
        lda D_OFF
        clc
        adc D_N
        sta D_OFF
        lda D_OFF+1
        adc D_N+1
        sta D_OFF+1
        jmp @w
@shut:  jsr d_close
        jsr d_pause
        PRINT "copied to D:\"
        lda #<(A2+P_N11)
        sta tptr
        lda #>(A2+P_N11)
        sta tptr+1
        jsr d_print_n11
        jsr newline
        jmp d_finish
d_x3:   .byte "NXETXT"

; ---- xs_build's data from C:\ (XQ_SRC) -----------------------------------------------
; xs_ask builds its packet here: xs_build, and for a WRITE from C:\ the data
; put where its pattern went, and the header and CRC again (xs_hdr)
xs_build2:
        jsr xs_build
        lda XQ_SRC
        bne :+
        rts
:       lda XQ_N                ; the data: after the command and its args
        clc
        adc #<(XBUF+7)
        sta tptr
        lda #>(XBUF+7)
        adc #0
        sta tptr+1
        lda XQ_PAT
        sta tcnt
        lda XQ_PAT+1
        sta tcnt+1
        jsr xs_fill
        jmp xs_hdr

; tcnt bytes (16 bit) to (tptr), from the chain at block XQ_BLK
xs_fill:
        lda XQ_BLK
        sta D_FB
@b:     lda tcnt
        ora tcnt+1
        beq @r
        lda D_FB
        cmp #FS_NBLK
        bcs @r
        jsr blk_ptr
        ldy #0
:       lda (ptr1),y
        sta (tptr),y
        iny
        lda tcnt
        bne :+
        dec tcnt+1
:       dec tcnt
        lda tcnt
        ora tcnt+1
        beq @r
        cpy #FS_BLKSZ
        bne :--
        tya
        clc
        adc tptr
        sta tptr
        bcc :+
        inc tptr+1
:       ldx D_FB
        lda FS_FAT,x
        sta D_FB
        jmp @b
@r:     rts

; ---- the shell's way in (bank 6) -------------------------------------------------
.segment "SHELL2"

; find_cmd2, for v1.7's command X: if it's one D:\ has and a word of the line
; starts with "D:", drive_d.s does it (and run's program runs here, in bank
; 6).  C set if it did; C clear: v1.7's command as usual.
d_check:
        ldy #D_NCMD-1
:       txa
        cmp d_cmds,y
        beq @cmd
        dey
        bpl :-
@no:    clc
        rts
@cmd:   lda d_codes,y
        sta D_OP
        ldx ap
@s:     lda linebuf,x
        beq @no
        ora #$20
        cmp #'d'
        bne @n
        lda linebuf+1,x
        cmp #':'
        bne @n
        cpx ap                  ; a word's start
        beq @yes
        lda linebuf-1,x
        cmp #' '
        beq @yes
@n:     inx
        bne @s
        beq @no
@yes:   lda #<d_command
        sta cf_vec
        lda #>d_command
        sta cf_vec+1
        lda #4
        jsr call_far
        lda D_RUN
        beq :+
        jsr run_loaded
:       sec
        rts
; ls dir cat type cp copy mv ren rm del run
d_cmds:  .byte 3, 4, 5, 6, 11, 12, 13, 14, 15, 16, 24
d_codes: .byte D_DIR, D_DIR, D_TYPE, D_TYPE, D_CP, D_CP, D_REN, D_REN, D_DEL, D_DEL, D_RUN_
D_NCMD = * - d_codes
