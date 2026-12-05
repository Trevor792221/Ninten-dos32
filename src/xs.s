; ---------------------------------------------------------------------------
; jacktest and xs: the Family BASIC keyboard's tape jacks, and XS-1 on them.
;
; XS-1 is a storage board (a Raspberry Pi Pico) on the data recorder jacks,
; with its own protocol, XSP.  Its spec, wiring and firmware are on the
; repo's hardware/external-storage branch.  Here is the console's side of
; the speed tests, for XS-1's speed-test firmware (no SD card yet):
;
;   jacktest [wide]      time the tones XS-1 (or a phone) plays into LOAD:
;                        NESOS's linktest, renamed.  XS-1 is asked to play.
;   jacktest out [wide]  play the tones on SAVE; XS-1 times them and sends
;                        back what it measured
;   xs                   hello: XS-1's version, card, timing
;   xs speed [N]         N blocks of 512 bytes from XS-1 (its PATTERN)
;   xs echo [N]          N blocks of 512 bytes there and back (ECHO)
;   xs stream [N]        read N blocks XS-1 sends on its own ("stream")
;   xs stats             what XS-1 has lost, and where
;   xs profile 0|1       down timing from the table (HELLO picks it)
;   xs profile B E D     any down timing, in CPU cycles (SETPROFILE)
;   xs up B D            the console's own sending timing
;
; XSP (hardware/external-storage/README.md, sections 3-4): every half cycle
; carries 2 bits by its length, B + kD (plus E on the first half of a
; byte).  The console reads with a 16-cycle polling loop and a table from
; count to symbol (TABF, TABN), and sends with cycle-counted delays.
; $4016 bit 2 stays set for a whole session: a real keyboard's recorder
; input reads wrong for about a millisecond after it is switched back on.
; The NMI is off for the session, as for tape: the clock waits, and the
; nesp32's resync puts it right.
;
; Code in bank 4 (banks.s), like setup.s: it calls only bank 7's routines.
; tape_cancel2, at the end, is in bank 7.
; ---------------------------------------------------------------------------
.segment "OVL"

; ---- jacktest's listening: NESOS's linktest (src/linktest.s) --------------------
LT_BUF    = FILEBUF + $20       ; 256 half-cycle lengths, in counts (far.s
                                ; has FILEBUF's first 32 bytes)
LT_HALVES = 256
LT_SETTLE = 8                   ; halves skipped as a tone starts
LT_TONE   = 16                  ; halves in a row that make a tone
LT_QUIET  = 8                   ; timeouts (2.3 ms each) that make silence
LT_KL256  = 256                 ; 256 x the counts a half loses to the work
                                ; between measurements (tests/linktest_test.py)

; zero page, shared with the tape and video drivers (never at the same time)
ld        = thdr                ; 24 bit dividend, then quotient
lv        = thdr + 3            ; 24 bit divisor
lr        = thdr + 6            ; 24 bit remainder
la        = thdr + 9            ; 24 bit: even halves added up
lb        = tsum                ; 16 bit... (see lt_analyse: a 3rd byte below)
lb2       = tcnt                ; 3rd byte of lb
lmin      = tcnt + 1            ; shortest cycle (16 bit: tbyte is the hi)
lmaxl     = tptr                ; longest cycle, 16 bit
lcnt      = twant               ; timeouts / halves in a row
lfreq     = twant + 1           ; 16 bit, Hz

; ---- listening ---------------------------------------------------------------
; Wait for a tone: LT_TONE halves in a row without a timeout.  C set if B.
lt_wait_tone:
        lda #0
        sta lcnt
@l:     jsr tape_half
        txa
        bne @edge
        lda #0                  ; silence: B?
        sta lcnt
        jsr xs_cancel
        bcc @l
        rts
@edge:  inc lcnt
        lda lcnt
        cmp #LT_TONE
        bne @l
        clc
        rts

; Wait for LT_QUIET timeouts in a row.  C set if B.
lt_wait_quiet:
        lda #0
        sta lcnt
@l:     jsr xs_cancel
        bcs @r
@h:     jsr tape_half
        txa
        bne lt_wait_quiet       ; still sounding
        inc lcnt
        lda lcnt
        cmp #LT_QUIET
        bne @l
        clc
@r:     rts

; Time LT_HALVES halves into LT_BUF.  C set if the tone stopped first.
lt_capture:
        ldy #LT_SETTLE
:       jsr tape_half
        txa
        beq @lost
        dey
        bne :-
        ldy #0
@cap:   ldx #0
@w:     inx
        beq @lost
        lda JOY1
        and #$02
        cmp tlev
        beq @w
        .assert >@w = >*, error, "lt_capture loop crosses a page"
        sta tlev
        txa
        sta LT_BUF,y
        iny
        bne @cap
        clc
        rts
@lost:  sec
        rts

; ---- arithmetic --------------------------------------------------------------
; ld = ld / lv (24 bit), rounded
lt_div:
        lda lv+2                ; ld += lv / 2 first
        lsr a
        sta lr+2
        lda lv+1
        ror a
        sta lr+1
        lda lv
        ror a
        clc
        adc ld
        sta ld
        lda lr+1
        adc ld+1
        sta ld+1
        lda lr+2
        adc ld+2
        sta ld+2
        lda #0
        sta lr
        sta lr+1
        sta lr+2
        ldx #24
@l:     asl ld
        rol ld+1
        rol ld+2
        rol lr
        rol lr+1
        rol lr+2
        lda lr
        sec
        sbc lv
        tay
        lda lr+1
        sbc lv+1
        sta tmp0
        lda lr+2
        sbc lv+2
        bcc @n
        sta lr+2
        lda tmp0
        sta lr+1
        sty lr
        inc ld
@n:     dex
        bne @l
        rts

; ld = A x 100 (A < 256... any 16 bit value in lr..lr+1): ld = lr x 100
lt_x100:
        lda #0
        sta ld
        sta ld+1
        sta ld+2
        ldx #100
@l:     lda ld
        clc
        adc lr
        sta ld
        lda ld+1
        adc lr+1
        sta ld+1
        lda ld+2
        adc #0
        sta ld+2
        dex
        bne @l
        rts

; lv = the 256 halves added up, corrected (24 bit)
lt_total:
        lda la
        clc
        adc lb
        sta lv
        lda la+1
        adc lb+1
        sta lv+1
        lda la+2
        adc lb2
        sta lv+2
        lda lv
        clc
        adc #<LT_KL256
        sta lv
        lda lv+1
        adc #>LT_KL256
        sta lv+1
        bcc :+
        inc lv+2
:       rts

; Work out and print one line from LT_BUF
lt_analyse:
        lda #0                  ; la: even halves, lb: odd halves
        ldx #8
:       sta thdr+4,x            ; clears la (thdr+9..11) and more
        dex
        bpl :-
        sta lb
        sta lb+1
        sta lb2
        sta lmaxl
        sta lmaxl+1
        lda #$FF
        sta lmin
        sta tbyte
        ldy #0
@sum:   lda LT_BUF,y            ; even
        clc
        adc la
        sta la
        bcc :+
        inc la+1
        bne :+
        inc la+2
:       lda LT_BUF+1,y          ; odd
        clc
        adc lb
        sta lb
        bcc :+
        inc lb+1
        bne :+
        inc lb2
:       lda LT_BUF,y            ; the cycle: both halves
        clc
        adc LT_BUF+1,y
        sta tmp1
        lda #0
        adc #0
        sta tmp2
        cmp tbyte               ; shortest?
        bcc @lo
        bne @nlo
        lda tmp1
        cmp lmin
        bcs @nlo
@lo:    lda tmp1
        sta lmin
        lda tmp2
        sta tbyte
@nlo:   lda tmp2                ; longest?
        cmp lmaxl+1
        bcc @nhi
        bne @hi
        lda tmp1
        cmp lmaxl
        bcc @nhi
@hi:    lda tmp1
        sta lmaxl
        lda tmp2
        sta lmaxl+1
@nhi:   iny
        iny
        bne @sum

        ; frequency = CPU clock x 8 / total
        ldx region
        lda lt_clk8_lo,x
        sta ld
        lda lt_clk8_mid,x
        sta ld+1
        lda lt_clk8_hi,x
        sta ld+2
        jsr lt_total
        jsr lt_div
        lda ld
        sta lfreq
        lda ld+1
        sta lfreq+1
        lda lfreq
        sta num
        lda lfreq+1
        sta num+1
        ldx #6
        jsr lt_print_num
        PRINT " Hz"

        ; skew = |even - odd| x 100 / total
        lda la
        sec
        sbc lb
        sta lr
        lda la+1
        sbc lb+1
        sta lr+1
        lda la+2
        sbc lb2
        bcs :+
        lda #0                  ; negative: lb - la instead
        sec
        sbc lr
        sta lr
        lda #0
        sbc lr+1
        sta lr+1
:       jsr lt_x100
        jsr lt_total
        jsr lt_div
        jsr lt_print_pct

        ; jitter = (longest - shortest) x 100 x 128 / total
        lda lmaxl
        sec
        sbc lmin
        sta lr
        lda lmaxl+1
        sbc tbyte
        sta lr+1
        jsr lt_x100
        ldx #7                  ; x 128
:       asl ld
        rol ld+1
        rol ld+2
        dex
        bne :-
        jsr lt_total
        jsr lt_div
        jsr lt_verdict
        jmp newline

; Print the jitter in ld and the verdict: ok, poor or bad
lt_verdict:
        lda ld
        pha
        jsr lt_print_pct
        PRINT "  "
        pla
        ldx ld+1                ; over 255%: bad
        bne @bad
        cmp #21
        bcs :+
        PRINT "ok"
        rts
:       cmp #41
        bcs @bad
        PRINT "poor"
        rts
@bad:   PRINT "bad"
        rts

; ---- fast tones --------------------------------------------------------------
; Above about 9 kHz the half-cycle timer (16 cycles a count, and work between
; halves) is too coarse, so the input is copied every 8 cycles for 256
; samples (1.1 ms) and the edges are found afterwards.  Lines measured this
; way end in *.  Times are in samples of 8 CPU cycles.
LT_FAST   = FILEBUF + $120
LT_FASTMIN = 20                 ; edges in the samples that make a fast tone
fT        = twant               ; edges
fFirst    = twant + 1           ; sample of the first and last edge
fLast     = twant + 2
fPrevI    = twant + 3           ; the half before
fPar      = twant + 4           ; which half: adds to fE or fO
fE        = twant + 5           ; halves added up, alternately
fO        = twant + 6
fMin      = twant + 7           ; shortest and longest cycle (two halves)
fMax      = tcyc

; Find the edges in LT_FAST.  C set if there are too few for a fast tone.
lt_fast_count:
        lda #0
        sta fT
        sta fE
        sta fO
        sta fPar
        sta fPrevI
        sta fMax
        lda #$FF
        sta fMin
        lda LT_FAST
        and #$02
        sta tmp1
        ldx #1
@l:     lda LT_FAST,x
        and #$02
        cmp tmp1
        beq @n
        sta tmp1
        lda fT                  ; an edge at sample x
        bne @more
        stx fFirst
        stx fLast
        inc fT
        bne @n
@more:  txa
        sec
        sbc fLast               ; the half that just ended
        stx fLast
        sta tmp2
        lda fPar
        eor #1
        sta fPar
        beq @odd
        lda tmp2
        clc
        adc fE
        sta fE
        jmp @cyc
@odd:   lda tmp2
        clc
        adc fO
        sta fO
@cyc:   lda fPrevI              ; a whole cycle: this half and the one before
        beq @np
        clc
        adc tmp2
        cmp fMin
        bcs :+
        sta fMin
:       cmp fMax
        bcc @np
        sta fMax
@np:    lda tmp2
        sta fPrevI
        inc fT
@n:     inx
        bne @l
        lda fT
        cmp #LT_FASTMIN
        rts                     ; C set: enough edges for a fast tone

; ld = lr (24 bit) x A
lt_mul8:
        sta tmp2
        lda #0
        sta ld
        sta ld+1
        sta ld+2
        ldx tmp2
        beq @r
@l:     lda ld
        clc
        adc lr
        sta ld
        lda ld+1
        adc lr+1
        sta ld+1
        lda ld+2
        adc lr+2
        sta ld+2
        dex
        bne @l
@r:     rts

; lv = A (8 bit)
lt_lv8:
        sta lv
        lda #0
        sta lv+1
        sta lv+2
        rts

; Print the line for a fast tone (after lt_fast_count found one)
lt_fast_print:
        ldx region              ; frequency = halves x CPU / 16 / span
        lda lt_clk32_lo,x       ;   = 2 x (halves x CPU / 32) / span
        sta lr
        lda lt_clk32_mid,x
        sta lr+1
        lda lt_clk32_hi,x
        sta lr+2
        ldx fT
        dex
        txa
        jsr lt_mul8
        lda fLast
        sec
        sbc fFirst
        jsr lt_lv8
        jsr lt_div
        asl ld
        rol ld+1
        lda ld
        sta num
        lda ld+1
        sta num+1
        ldx #6
        jsr lt_print_num
        PRINT " Hz"

        lda fE                  ; skew = (|E - O| - its sampling error,
        sec                     ;   up to a sample a cycle) x 100 / span
        sbc fO
        bcs :+
        eor #$FF
        adc #1
:       sta tmp2
        lda fT
        sec
        sbc #1
        lsr a                   ; cycles
        sta tmp3
        lda tmp2
        sec
        sbc tmp3
        bcs :+
        lda #0
:       sta lr
        lda #0
        sta lr+1
        jsr lt_x100
        lda fLast
        sec
        sbc fFirst
        jsr lt_lv8
        jsr lt_div
        jsr lt_print_pct

        lda fMax                ; jitter = (longest - shortest - 1 sample,
        sec                     ;   the sampling's own) x 100 x halves
        sbc fMin                ;   / (2 x span)
        bcc @zero
        beq @zero
        sbc #1
        bcs :+
@zero:  lda #0
:       sta lr
        lda #0
        sta lr+1
        jsr lt_x100
        lda ld
        sta lr
        lda ld+1
        sta lr+1
        lda ld+2
        sta lr+2
        ldx fT
        dex
        txa
        jsr lt_mul8
        lda fLast
        sec
        sbc fFirst
        asl a
        sta lv
        lda #0
        rol a
        sta lv+1
        lda #0
        sta lv+2
        jsr lt_div
        jsr lt_verdict
        PRINT {" *", KEY_NL}
        rts

; CPU clock / 32 for NTSC, PAL, Dendy
lt_clk32_lo:  .byte <(1789773/32), <(1662607/32), <(1773448/32)
lt_clk32_mid: .byte >(1789773/32), >(1662607/32), >(1773448/32)
lt_clk32_hi:  .byte ^(1789773/32), ^(1662607/32), ^(1773448/32)

; Copy the input every 8 CPU cycles, 256 times: lt_sample, in bank 5
jt_sample:
        lda #<lt_sample
        sta cf_vec
        lda #>lt_sample
        sta cf_vec+1
        lda #5
        jmp call_far

; Print ld as " NNN%" (5 wide; over 1023 shows 999)
lt_print_pct:
        lda ld+1
        cmp #4
        bcs :+
        lda ld+2
        beq :++
:
        lda #<999
        sta ld
        lda #>999
        sta ld+1
:       lda ld
        sta num
        lda ld+1
        sta num+1
        ldx #4
        jsr lt_print_num
        lda #'%'
        jmp term_putc

; Print num right-aligned in X columns
lt_print_num:
        stx tmp3
        ldy #1                  ; digits
        lda num+1
        bne @big
        lda num
        cmp #10
        bcc @pad
        iny
        cmp #100
        bcc @pad
        iny
        bne @pad
@big:   ldy #3
        lda num+1               ; >= 1000 ($03E8)?
        cmp #>1000
        bcc @pad
        bne :+
        lda num
        cmp #<1000
        bcc @pad
:       iny
        lda num+1               ; >= 10000 ($2710)?
        cmp #>10000
        bcc @pad
        bne :+
        lda num
        cmp #<10000
        bcc @pad
:       iny
@pad:   sty tmp2
        lda tmp3
        sec
        sbc tmp2
        beq @n
        bcc @n
        tax
:       lda #' '
        jsr term_putc
        dex
        bne :-
@n:     jmp print_dec16

; CPU clock x 8 for NTSC, PAL, Dendy
lt_clk8_lo:  .byte <(1789773*8), <(1662607*8), <(1773448*8)
lt_clk8_mid: .byte >(1789773*8), >(1662607*8), >(1773448*8)
lt_clk8_hi:  .byte ^(1789773*8), ^(1662607*8), ^(1773448*8)



; ---- memory -------------------------------------------------------------------
XBUF      = FILEBUF + $20       ; a packet: header, payload, CRC ($0420-$062F)
XQ        = FILEBUF + $230      ; the request: command, then up to 23 args
XQ_N      = XQ + 24             ; args
XQ_PAT    = XQ + 25             ; 16 bit: pattern bytes after the args
XQ_SEED   = XQ + 27
XQ_SRC    = XQ + 28             ; 1: XQ_PAT bytes from C:\ (drive_d.s)
XQ_BLK    = XQ + 29             ;    from this block on (xs_fill)
XT0       = FILEBUF + $250      ; 4: XS-1's clock (us) at a test's start
XT1       = FILEBUF + $254      ; 4: and at its end
TABF      = FILEBUF + $280      ; 64: count -> symbol, a byte's first half
TABN      = FILEBUF + $2C0      ; 64: its other halves

; zero page: the tape driver's ($E0-$FE), never in use at the same time
xs_len    = thdr + 0            ; 16 bit: payload length
xs_t      = thdr + 2
xs_run    = thdr + 3            ; preamble halves in a row
xs_quiet  = thdr + 4            ; 16 bit: timeouts the hunt may still see
xs_flag   = thdr + 6            ; jacktest: bit 0 out, bit 1 wide
xs_found  = thdr + 7
tout      = thdr + 8            ; last value written to $4016 ($04 / $05)
updly     = thdr + 9            ; 4: up delay counts, halves 1-3 of a byte
updly4    = twant               ; 4: and half 4 (its next byte costs 55 more)
xs_neg    = twant + 4           ; 16 bit: minus the body's bytes
xs_try    = twant + 6
jt_n      = tsum                ; jacktest out: halves left (16 bit)
jt_dly    = tcnt                ; delay count, and 1280-cycle loops
jt_big    = tcnt + 1

; ---- XSP ---------------------------------------------------------------------
XSP_MAGIC = $58
XSP_REQ   = $51
XSP_REP   = $52
XSP_KEY   = $A5
XSP_NEED  = 12                  ; preamble halves before a sync counts
XC_HELLO  = $01
XC_SWEEP  = $0C
XC_ECHO   = $40
XC_PATTERN = $41
XC_STATS  = $42
XC_SETPROF = $43
XC_TIME   = $45
; Counts of the polling loops (16 cycles each) for the preamble (P = 200
; cycles), the sync (600) and the guard (200)
HP_LO     = 8
HP_HI     = 15
HS_LO     = 24
HS_HI     = 52
GD_LO     = 6
GD_HI     = 16
; What the data loop's count stands for: h = 16 (c - 1) + K, K from the
; cycles between the edge being seen and the loop starting again
K_N       = 42
K_F       = 80
UP_X4     = 11                  ; half 4's delay count is 11 less (55 cycles)
Q_REPLY   = 130                 ; timeouts (2.3 ms) to wait for a reply
Q_LONG    = 1750                ; 4 s: jacktest out's results, stream

; Down profiles: the same as XS-1's (xsp.c)
xs_prof_B: .byte 128, 96
xs_prof_E: .byte  48, 32
xs_prof_D: .byte  68, 40

; ---- timing macros -------------------------------------------------------------
; A branch whose target must be on the same page (a page crossing costs 1)
.macro BSAME op, target
        op target
        .assert >(target) = >*, error, "timed branch crosses a page"
.endmacro

; Y x 5 - 1 cycles (Y >= 1; Y = 0 is 256)
.macro XDELAY
        dey
        bne *-1
        .assert >(*-3) = >*, error, "delay loop crosses a page"
.endmacro

; Time a half: X = $C0 + its length in 16-cycle counts.  Leaves via lost
; after 64 counts.
.macro XHALF lost
        ldx #$C0
        inx                     ; the loop: 16 cycles a count
        beq lost
        lda JOY1
        and #$02
        cmp tlev
        beq *-10
        .assert >(*-12) = >*, error, "XHALF loop crosses a page"
        sta tlev
.endmacro

; Toggle OUT0 (an edge on SAVE), recorder input left on
.macro TOGGLE
        lda tout
        eor #$01
        sta tout
        sta JOY1
.endmacro

; ---- the commands' way in ---------------------------------------------------------
; From the shell's unknown-word path (nav.s): xs_ran = 1 if wordbuf was ours
xs_cmd:
        lda #0
        sta xs_ran
        lda xs_magic
        cmp #XS_MAGIC
        beq :+
        jsr xs_defaults
:       lda #<ext_jack
        ldx #>ext_jack
        jsr word_is
        bne :+
        inc xs_ran
        jmp cmd_jacktest
:       lda #<ext_xs
        ldx #>ext_xs
        jsr word_is
        bne :+
        inc xs_ran
        jmp cmd_xs
:       rts

xs_defaults:
        lda #0
        sta xs_seq
        jsr xs_set_prof
        lda #19                 ; up: B = 5 x 19 + 33 = 128, D = 5 x 14 = 70
        sta xs_un0
        lda #14
        sta xs_udn
        lda #XS_MAGIC
        sta xs_magic
        rts

; Down profile A (0 or 1) from the table
xs_set_prof:
        sta xs_prof
        tax
        lda xs_prof_B,x
        sta xs_B
        lda xs_prof_E,x
        sta xs_E
        lda xs_prof_D,x
        sta xs_D
        rts

; ---- the line's arguments ----------------------------------------------------------
; The next word into wordbuf (8 characters, zero padded).  Z set if none.
xs_word:
        ldy #8
        lda #0
:       sta wordbuf,y
        dey
        bpl :-
        ldx ap
:       lda linebuf,x
        cmp #' '
        bne :+
        inx
        bne :-
:       ldy #0
@c:     lda linebuf,x
        beq @e
        cmp #' '
        beq @e
        cpy #8
        bcs :+
        sta wordbuf,y
        iny
:       inx
        bne @c
@e:     stx ap
        cpy #0
        rts

; num = the next decimal number (16 bit).  C set if there is none.
xs_num:
        jsr xs_word
        beq @no
        lda #0
        sta num
        sta num+1
        ldy #0
@l:     lda wordbuf,y
        beq @ok
        sec
        sbc #'0'
        cmp #10
        bcs @no
        pha
        lda num                 ; num x 10
        asl a
        sta tmp0
        lda num+1
        rol a
        sta tmp1
        asl num
        rol num+1
        asl num
        rol num+1
        asl num
        rol num+1
        lda num
        clc
        adc tmp0
        sta num
        lda num+1
        adc tmp1
        sta num+1
        pla
        clc
        adc num
        sta num
        bcc :+
        inc num+1
:       iny
        cpy #8
        bne @l
@ok:    clc
        rts
@no:    sec
        rts

; A = num (1 to max in X), or the default in Y if there's no number
xs_count:
        sty tmp2
        stx tmp3
        jsr xs_num
        bcs @def
        lda num+1
        bne @max
        lda num
        beq @def
        cmp tmp3
        bcc @r
        beq @r
@max:   lda tmp3
        rts
@def:   lda tmp2
@r:     rts

; ---- a session -------------------------------------------------------------------
; Stop the NMI, recorder input on, and let it settle (about 4 ms)
xs_on:
        jsr tape_on
        lda #$05
        sta JOY1
        sta tout
        ldx #6
        ldy #0
:       dey
        bne :-
        dex
        bne :-
        lda JOY1
        and #$02
        sta tlev
        jmp xs_tables

xs_off:
        jsr tape_off
        lda pad_cur             ; B held now must not count as a new press
        ora #BTN_B
        sta pad_cur
        rts

; C set if B is pressed on controller 1.  The pad is strobed with $4016
; bit 2 left set, and OUT0 goes back up.  Leaves tlev at the input's level.
xs_cancel:
        lda #$05
        sta JOY1
        lda #$04
        sta JOY1
        lda JOY1                ; A
        lda JOY1                ; B
        and #$01
        cmp #$01
        lda #$05
        sta JOY1
        sta tout
        lda JOY1
        and #$02
        sta tlev
        rts

; ---- the reader's tables ----------------------------------------------------------
; TABN and TABF from xs_B, xs_E, xs_D: for count c, h = 16 (c - 1) + K;
; its symbol is (h - (Bp - D/2)) / D if that is 0-3, otherwise $80.
xs_tables:
        lda #<TABN
        sta ptr0
        lda #>TABN
        sta ptr0+1
        lda xs_B
        ldx #K_N
        jsr tb_fill
        lda #<TABF
        sta ptr0
        lda #>TABF
        sta ptr0+1
        lda xs_B
        clc
        adc xs_E
        ldx #K_F
        ; fall through
; A = the half's base length (B, or B + E), X = K, ptr0 = the table
tb_fill:
        sta tmp0
        stx tmp2                ; h, 16 bit (c = 1)
        lda #0
        sta tmp3
        lda xs_D
        lsr a
        sta tmp1
        lda tmp0                ; lo = base - D/2, 16 bit signed
        sec
        sbc tmp1
        sta tmp0
        lda #0
        sbc #0
        sta tmp1
        ldy #0
        lda #$80
        sta (ptr0),y
        iny
@c:     lda tmp2                ; x = h - lo
        sec
        sbc tmp0
        sta local0
        lda tmp3
        sbc tmp1
        sta local1
        bmi @bad
        ldx #0
@d:     lda local1
        bne @sub
        lda local0
        cmp xs_D
        bcc @got
@sub:   lda local0
        sec
        sbc xs_D
        sta local0
        lda local1
        sbc #0
        sta local1
        inx
        cpx #4
        bne @d
@bad:   lda #$80
        bne @st
@got:   txa
@st:    sta (ptr0),y
        lda tmp2
        clc
        adc #16
        sta tmp2
        bcc :+
        inc tmp3
:       iny
        cpy #64
        bne @c
        rts

; The up delays from xs_un0 and xs_udn: updly[k] = n0 + k dn, updly4 11 less
xs_upset:
        ldx #0
        lda xs_un0
:       sta updly,x
        sec
        sbc #UP_X4
        sta updly4,x
        clc
        adc #UP_X4
        adc xs_udn
        inx
        cpx #4
        bne :-
        rts

; ---- CRC-16/CCITT ($1021, from $FFFF) ---------------------------------------------
; tsum (lo), tsum+1 (hi) = the CRC of tcnt bytes at tptr
xs_crc:
        lda #$FF
        sta tsum
        sta tsum+1
        ldy #0
@l:     lda tcnt
        ora tcnt+1
        beq @r
        lda (tptr),y
        eor tsum+1
        tax
        lda tsum
        eor crc_hi,x
        sta tsum+1
        lda crc_lo,x
        sta tsum
        inc tptr
        bne :+
        inc tptr+1
:       lda tcnt
        bne :+
        dec tcnt+1
:       dec tcnt
        jmp @l
@r:     rts

; tptr = XBUF + 6 + xs_len (where a packet's CRC is), tcnt = 6 + xs_len
xs_crc_at:
        lda xs_len
        clc
        adc #6
        sta tcnt
        lda xs_len+1
        adc #0
        sta tcnt+1
        lda tcnt
        clc
        adc #<XBUF
        sta tptr
        lda tcnt+1
        adc #>XBUF
        sta tptr+1
        rts

; A = the header check: XBUF's first 5 bytes added, plus $A5
xs_hsum:
        lda #XSP_KEY
        ldx #4
:       clc
        adc XBUF,x
        dex
        bpl :-
        rts

; ---- sending ----------------------------------------------------------------------
; The request in XQ into XBUF: header, payload, CRC
xs_build:
        ldx XQ_N                ; command and args
:       lda XQ,x
        sta XBUF+6,x
        dex
        bpl :-
        ldx XQ_N
        inx
        txa
        clc
        adc XQ_PAT
        sta xs_len
        lda #0
        adc XQ_PAT+1
        sta xs_len+1
        txa                     ; the pattern after them: seed, +37 a byte,
        clc                     ; +1 more at byte 256
        adc #<(XBUF+6)
        sta tptr
        lda #>(XBUF+6)
        adc #0
        sta tptr+1
        lda XQ_PAT
        sta tcnt
        lda XQ_PAT+1
        sta tcnt+1
        lda XQ_SEED
        sta xs_t
        ldx #0                  ; bytes so far, low byte
        ldy #0
@p:     lda tcnt
        ora tcnt+1
        beq xs_hdr
        lda xs_t
        sta (tptr),y
        clc
        adc #37
        sta xs_t
        inx
        bne :+
        inc xs_t                ; byte 256
:       inc tptr
        bne :+
        inc tptr+1
:       lda tcnt
        bne :+
        dec tcnt+1
:       dec tcnt
        jmp @p
xs_hdr:    lda #$00                ; training, sent just before the header
        sta XBUF-2
        lda #$FF
        sta XBUF-1
        lda #XSP_MAGIC
        sta XBUF
        lda #XSP_REQ
        sta XBUF+1
        lda xs_seq
        sta XBUF+2
        lda xs_len
        sta XBUF+3
        lda xs_len+1
        sta XBUF+4
        jsr xs_hsum
        sta XBUF+5
        jsr xs_crc_at
        lda #<XBUF
        sta tptr
        lda #>XBUF
        sta tptr+1
        jsr xs_crc
        jsr xs_crc_at
        ldy #0
        lda tsum+1
        sta (tptr),y
        iny
        lda tsum
        sta (tptr),y
        rts

; Send XBUF as an up packet: preamble, sync, guard, training and header,
; gap, payload and CRC, tail.  Every half starts with an edge.
xs_send:
        jsr xs_upset
        ldx #16                 ; preamble: 16 halves of exactly 200 cycles
@p:     TOGGLE
        ldy #36
        XDELAY
        nop
        dex
        BSAME bne, @p
        TOGGLE                  ; sync: about 600
        ldy #117
        XDELAY
        TOGGLE                  ; guard: about 200 with what comes next
        ldy #14
        XDELAY
        lda #<(XBUF-1)          ; training (2 bytes) and header (6)
        sta tptr
        lda #>(XBUF-1)
        sta tptr+1
        lda XBUF-2
        sta tbyte
        lda #<-7
        sta tcnt
        lda #>-7
        sta tcnt+1
        ldy #0
        jsr sb_run
        TOGGLE                  ; the gap: 4 halves of about 200
        ldx #3
@g:     ldy #36
        XDELAY
        nop
        TOGGLE
        dex
        bne @g
        ldy #24
        XDELAY
        lda XBUF+6              ; payload and CRC: xs_len + 2 bytes
        sta tbyte
        lda #<(XBUF+7)
        sta tptr
        lda #>(XBUF+7)
        sta tptr+1
        lda xs_len              ; minus (len + 1): the bytes after the first
        eor #$FF
        sta tcnt
        lda xs_len+1
        eor #$FF
        sta tcnt+1
        ldy #0
        jsr sb_run
        TOGGLE                  ; the tail
        ldy #36
        XDELAY
        TOGGLE
        ldy #36
        XDELAY
        rts

; Send bytes: tbyte = the first, tptr at the next, tcnt = minus the bytes
; after the first, Y = 0.  Every half is updly[k] x 5 + 33 cycles from edge
; to edge; half 4's next byte is fetched in its time.  Returns with the
; last half 12 cycles short: the caller's TOGGLE ends it.
sb_run:
@b:     lda #0                  ; half 1
        asl tbyte
        rol a
        asl tbyte
        rol a
        tax
        ldy updly,x
        TOGGLE
        XDELAY
        lda #0                  ; half 2
        asl tbyte
        rol a
        asl tbyte
        rol a
        tax
        ldy updly,x
        TOGGLE
        XDELAY
        lda #0                  ; half 3
        asl tbyte
        rol a
        asl tbyte
        rol a
        tax
        ldy updly,x
        TOGGLE
        XDELAY
        lda #0                  ; half 4
        asl tbyte
        rol a
        asl tbyte
        rol a
        tax
        ldy updly4,x
        TOGGLE
        XDELAY
        lda tcnt                ; 55 cycles, every way through
        ora tcnt+1
        BSAME bne, @go
        ldy #11                 ; the last: 63 cycles, so that with the rts
        XDELAY                  ;   and the caller's TOGGLE it is as long as
        lda $00                 ;   the way on to a half 1
        nop
        nop
        rts
@go:    lda (tptr),y            ; Y = 0
        sta tbyte
        inc tptr
        BSAME bne, @a
        inc tptr+1
        jmp @c
@a:     nop
        nop
        bit $00
@c:     inc tcnt
        BSAME bne, @d
        inc tcnt+1
        jmp @e
@d:     nop
        nop
        bit $00
@e:     nop
        bit $00
        jmp @b

; ---- receiving ---------------------------------------------------------------------
; Hunt for a down packet and read it into XBUF.  xs_quiet: how many
; timeouts (2.3 ms of silence each) to allow.  C clear: a good packet,
; xs_len its payload.  C set: none (or B).
xs_recv:
        lda #0
        sta xs_run
@h:     ldx #0
@l:     inx
        beq @to
        lda JOY1
        and #$02
        cmp tlev
        beq @l
        .assert >@l = >*, error, "hunt loop crosses a page"
        sta tlev
        cpx #HP_LO
        bcc @odd
        cpx #HP_HI+1
        bcc @pre
        cpx #HS_LO
        bcc @odd
        cpx #HS_HI+1
        bcs @odd
        lda xs_run
        cmp #XSP_NEED
        bcs @sync
@odd:   lda #0
        sta xs_run
        beq @h
@pre:   inc xs_run
        bne @h
        dec xs_run
        bne @h
@to:    lda #0
        sta xs_run
        lda xs_quiet
        and #$1F                ; B, now and then
        bne :+
        jsr xs_cancel
        bcs @fail
:       lda xs_quiet
        bne :+
        lda xs_quiet+1
        beq @fail
        dec xs_quiet+1
:       dec xs_quiet
        jmp @h
@fail:  sec
        rts
@sync:  jsr rb_header
        bcs @fail
        lda XBUF                ; the header
        cmp #XSP_MAGIC
        bne @fail
        lda XBUF+1
        cmp #XSP_REP
        bne @fail
        lda XBUF+4
        sta xs_len+1
        cmp #>521
        bcc :+
        bne @fail
        lda XBUF+3
        cmp #<521
        bcs @fail
:       lda XBUF+3
        sta xs_len
        jsr xs_hsum
        cmp XBUF+5
        bne @fail
        lda xs_len              ; minus (len + 2)
        eor #$FF
        sec
        sbc #1
        sta xs_neg
        lda xs_len+1
        eor #$FF
        sbc #0
        sta xs_neg+1
        jsr rb_body
        bcs @fail
        jsr xs_crc_at           ; the CRC
        ldy #0
        lda (tptr),y
        pha
        iny
        lda (tptr),y
        pha
        lda #<XBUF
        sta tptr
        lda #>XBUF
        sta tptr+1
        jsr xs_crc
        pla
        cmp tsum
        bne @bad
        pla
        cmp tsum+1
        bne @fail
        clc
        rts
@bad:   pla
        sec
        rts

; The guard, then the header's 6 bytes into XBUF.  From the guard's edge to
; the data loop starting again: 73 cycles, as after a byte.
rb_header:
        XHALF @lost
        cpx #$C0+GD_LO
        bcc @lost
        cpx #$C0+GD_HI+1
        bcs @lost
        lda #<XBUF
        sta tptr
        lda #>XBUF
        sta tptr+1
        lda #<-6
        sta tcnt
        lda #>-6
        sta tcnt+1
        ldy #0
        nop                     ; 27 cycles
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        bit $00
        jmp rb_h1
@lost:  sec
        rts

; The gap's 4 halves, then the body (xs_neg = minus its bytes) after the
; header.  The first gap half's start was spent checking the header.
rb_body:
        lda #4
        sta xs_t
:       XHALF @lost
        dec xs_t
        bne :-
        lda xs_neg
        sta tcnt
        lda xs_neg+1
        sta tcnt+1
        .repeat 19              ; 38 cycles
        nop
        .endrepeat
        jmp rb_h1
@lost:  sec
        rts


; Read bytes into (tptr),y until tcnt (minus the count) reaches 0.  Every
; half's work, from its edge being seen to the loop starting again, is 35
; cycles; after half 4 (storing the byte) it is 73.
        .align 256              ; every timed branch on one page
rb_lost:
        sec
        rts
rb_h1:
        XHALF rb_lost
        lda TABF-$C0,x          ; 5 (it crosses a page)
        bmi rb_lost
        sta tbyte
        nop                     ; 12, as the other halves' work
        nop
        nop
        nop
        nop
        nop
        XHALF rb_lost
        lda TABN-$C0,x          ; 4
        bmi rb_lost
        asl tbyte
        asl tbyte
        ora tbyte
        sta tbyte
        XHALF rb_lost2
        lda TABN-$C0,x
        bmi rb_lost2
        asl tbyte
        asl tbyte
        ora tbyte
        sta tbyte
        XHALF rb_lost2
        lda TABN-$C0,x
        bmi rb_lost2
        asl tbyte
        asl tbyte
        ora tbyte
        sta tbyte
        sta (tptr),y            ; 38 cycles from here to rb_h1, every way
        iny
        BSAME bne, @same
        inc tptr+1
        jmp @pg
@same:  nop
        nop
        bit $00
@pg:    inc tcnt
        BSAME bne, @more
        inc tcnt+1
        beq rb_done
        jmp @cnt
@more:  nop
        nop
        nop
        bit $00
@cnt:   jmp rb_h1
rb_lost2:
        sec
        rts
rb_done:
        clc
        rts

; ---- a request and its reply ----------------------------------------------------
; Send XQ and get the reply.  C clear: the reply is in XBUF, A = its status.
; C set: no reply in 3 tries, or B.  xc_again counts the tries again.
xs_ask:
        lda #3
        sta xs_try
@t:     jsr xs_build2       ; (xs_build, and drive_d.s's data)
        jsr xs_send
        lda #<Q_REPLY
        sta xs_quiet
        lda #>Q_REPLY
        sta xs_quiet+1
        jsr xs_recv
        bcs @again
        lda XBUF+2
        cmp xs_seq
        bne @again
        inc xs_seq
        lda XBUF+6
        clc
        rts
@again: inc xc_again
        jsr xs_cancel
        bcs @stop
        dec xs_try
        bne @t
@stop:  inc xs_seq
        sec
        rts

; XQ = just the command A, with X args to follow (set by the caller)
xs_q:
        sta XQ
        stx XQ_N
        lda #0
        sta XQ_PAT
        sta XQ_PAT+1
        sta XQ_SRC              ; (drive_d.s: data from C:\ in its place)
        rts

; Z set if XBUF+7.. holds 512 pattern bytes from seed A (and the reply is
; status OK with 513 bytes)
xs_pat_ok:
        sta xs_t
        lda xs_len
        cmp #<513
        bne @r
        lda xs_len+1
        cmp #>513
        bne @r
        lda XBUF+6
        bne @r
        lda #<(XBUF+7)
        sta tptr
        lda #>(XBUF+7)
        sta tptr+1
        ldx #2
        ldy #0
@l:     lda (tptr),y
        cmp xs_t
        bne @r
        lda xs_t
        clc
        adc #37
        sta xs_t
        iny
        bne @l
        inc tptr+1
        inc xs_t                ; byte 256
        dex
        bne @l
        lda #0                  ; Z set
@r:     rts

; XS-1's clock into 4 bytes at X:A (low, high).  C set if no reply.
xs_time:
        sta ptr1
        stx ptr1+1
        lda #XC_TIME
        ldx #0
        jsr xs_q
        jsr xs_ask
        bcs @r
        ldy #3
:       lda XBUF+7,y
        sta (ptr1),y
        dey
        bpl :-
        clc
@r:     rts

; ---- xs ----------------------------------------------------------------------
cmd_xs:
        jsr xs_word
        bne :+
        jmp xs_hello
:       ldx #0
@w:     lda xs_sub_lo,x
        sta ptr1
        lda xs_sub_hi,x
        sta ptr1+1
        ldy #0
:       lda (ptr1),y
        cmp wordbuf,y
        bne @n
        iny
        cmp #0
        bne :-
        lda xs_sub_go_hi,x
        pha
        lda xs_sub_go_lo,x
        pha
        rts
@n:     inx
        cpx #XS_NSUB
        bne @w
        PRINT {"xs: speed echo stream stats", KEY_NL, "profile up (help xs)", KEY_NL}
        rts

xs_s_speed:   .byte "speed", 0
xs_s_echo:    .byte "echo", 0
xs_s_stream:  .byte "stream", 0
xs_s_stats:   .byte "stats", 0
xs_s_profile: .byte "profile", 0
xs_s_up:      .byte "up", 0
xs_s_hello:   .byte "hello", 0
xs_sub_lo:    .lobytes xs_s_speed, xs_s_echo, xs_s_stream, xs_s_stats, xs_s_profile, xs_s_up, xs_s_hello
xs_sub_hi:    .hibytes xs_s_speed, xs_s_echo, xs_s_stream, xs_s_stats, xs_s_profile, xs_s_up, xs_s_hello
xs_sub_go_lo: .lobytes xs_speed-1, xs_echo-1, xs_stream-1, xs_stats-1, xs_profile-1, xs_up-1, xs_hello-1
xs_sub_go_hi: .hibytes xs_speed-1, xs_echo-1, xs_stream-1, xs_stats-1, xs_profile-1, xs_up-1, xs_hello-1
XS_NSUB = 7

xs_none:
        PRINT {"no XS-1: no answer on LOAD", KEY_NL}
        rts

; xs, xs hello: HELLO, asking for profile 0 (the one proven on hardware;
; "xs profile 1" asks for 1)
xs_hello:
        lda #1
xs_hello_mask:
        sta XQ+2
        lda #1
        sta XQ+1                ; XSP version
        lda #0                  ; HELLO is answered in profile 0
        jsr xs_set_prof
        jsr xs_on
        lda #XC_HELLO
        ldx #2
        jsr xs_q
        jsr xs_ask
        php
        jsr xs_off
        plp
        bcs xs_none
        lda XBUF+14             ; the profile from now on
        and #1
        jsr xs_set_prof
        PRINT "XS-1: XSP "
        lda XBUF+7
        jsr print_dec8
        PRINT ", firmware "
        lda XBUF+8
        jsr print_dec8
        lda #'.'
        jsr term_putc
        lda XBUF+9
        jsr print_dec8
        jsr newline
        lda XBUF+10
        and #1
        bne :+
        PRINT {"no card", KEY_NL}
        jmp xs_timing
:       PRINT "card in, "
        lda XBUF+11
        sta local2
        lda XBUF+12
        sta local3
        lda XBUF+13
        sta local4
        lda #0
        jsr print_u24
        PRINT {" KB free", KEY_NL}
        ; fall through
xs_timing:
        PRINT "down: "
        lda xs_prof
        bmi :+
        PRINT "profile "
        lda xs_prof
        jsr print_dec8
        jsr newline
:       PRINT " B "
        lda xs_B
        jsr print_dec8
        PRINT " E "
        lda xs_E
        jsr print_dec8
        PRINT " D "
        lda xs_D
        jsr print_dec8
        PRINT {" cycles", KEY_NL, "up: B "}
        jsr xs_up_B
        jsr print_dec8
        PRINT " D "
        lda xs_udn
        jsr xs_x5
        jsr print_dec8
        jmp newline

; A = the up B (5 n0 + 33), and A x 5
xs_up_B:
        lda xs_un0
        jsr xs_x5
        clc
        adc #33
        rts
xs_x5:
        sta tmp0
        asl a
        asl a
        clc
        adc tmp0
        rts

; xs profile 0|1  /  xs profile B E D
xs_profile:
        jsr xs_num
        bcs @show
        lda num+1
        bne @bad
        lda num
        sta XQ+1                ; B (or the profile)
        jsr xs_num
        bcs @one
        lda num
        sta XQ+3                ; E
        jsr xs_num
        bcs @bad
        lda num
        sta XQ+5                ; D
        lda XQ+1
        cmp #32
        bcc @bad
        lda XQ+5
        cmp #8
        bcc @bad
        lda #0
        sta XQ+2
        sta XQ+4
        sta XQ+6
        jsr xs_on
        lda #XC_SETPROF
        ldx #6
        jsr xs_q
        jsr xs_ask              ; answered in the old timing
        php
        jsr xs_off
        plp
        bcs @none
        lda XQ+1
        sta xs_B
        lda XQ+3
        sta xs_E
        lda XQ+5
        sta xs_D
        lda #$FF
        sta xs_prof
        jmp xs_timing
@one:   lda XQ+1
        cmp #2
        bcs @bad
        tax
        lda #1
        cpx #0
        beq :+
        lda #2
:       jmp xs_hello_mask
@show:  jmp xs_timing
@bad:   PRINT {"xs profile 0|1  or  B E D", KEY_NL}
        rts
@none:  jmp xs_none

; xs up B D: the console's sending timing (B 93-1300, D 10-1275, steps of 5)
xs_up:
        jsr xs_num
        bcs @show
        lda num                 ; n0 = (B - 33 + 2) / 5
        sec
        sbc #31
        sta num
        lda num+1
        sbc #0
        sta num+1
        jsr xs_div5
        bcs @bad
        cmp #12
        bcc @bad
        sta tmp2
        jsr xs_num
        bcs @bad
        lda num                 ; dn = (D + 2) / 5
        clc
        adc #2
        sta num
        bcc :+
        inc num+1
:       jsr xs_div5
        bcs @bad
        cmp #2
        bcc @bad
        sta xs_udn
        clc                     ; n0 + 3 dn must fit a byte
        adc xs_udn
        adc xs_udn
        bcs @bad
        adc tmp2
        bcs @bad
        lda tmp2
        sta xs_un0
@show:  jmp xs_timing
@bad:   PRINT {"xs up B D  (B 93+, D 10+)", KEY_NL}
        rts

; A = num / 5 (C set if over 255 or num negative)
xs_div5:
        lda num+1
        bmi @no
        ldx #0
@l:     lda num
        sec
        sbc #5
        tay
        lda num+1
        sbc #0
        bcc @r
        sta num+1
        sty num
        inx
        bne @l
@no:    sec
        rts
@r:     txa
        clc
        rts

; xs stats: XS-1's counters
xs_stats:
        jsr xs_on
        lda #XC_STATS
        ldx #0
        jsr xs_q
        jsr xs_ask
        php
        jsr xs_off
        plp
        bcc :+
        jmp xs_none
:       PRINT "XS-1 read "
        ldx #36                 ; good packets
        jsr xs_stat
        PRINT {" good", KEY_NL, "lost: guard "}
        ldx #12
        jsr xs_stat
        PRINT " train "
        ldx #16
        jsr xs_stat
        PRINT {KEY_NL, " symbol "}
        ldx #20
        jsr xs_stat
        PRINT " header "
        ldx #24
        jsr xs_stat
        PRINT {KEY_NL, " gap "}
        ldx #28
        jsr xs_stat
        PRINT " crc "
        ldx #32
        jsr xs_stat
        PRINT {KEY_NL, "preambles "}
        ldx #4
        jsr xs_stat
        PRINT " syncs "
        ldx #8
        jsr xs_stat
        PRINT {KEY_NL, "XS-1 sent "}
        ldx #40
        jsr xs_stat
        PRINT {" packets", KEY_NL}
        rts

; Print the counter at XBUF+7+X (24 bits of its 32)
xs_stat:
        lda XBUF+7,x
        sta local2
        lda XBUF+8,x
        sta local3
        lda XBUF+9,x
        sta local4
        lda #0
        jmp print_u24

; ---- the speed tests ---------------------------------------------------------------
; xs speed [N]: N x PATTERN (512 bytes, seed = the block)
xs_speed:
        lda #XC_PATTERN
        bne xs_test
; xs echo [N]: N x ECHO of 512 pattern bytes
xs_echo:
        lda #XC_ECHO
xs_test:
        sta xc_cmd
        ldy #10                 ; 10 blocks unless asked, 30 at most
        ldx #30
        jsr xs_count
        sta xc_n
        lda #0
        sta xc_i
        sta xc_good
        sta xc_bad
        sta xc_again
        jsr xs_on
        lda #<XT0
        ldx #>XT0
        jsr xs_time
        bcs @none
@blk:   lda xc_cmd
        cmp #XC_ECHO
        beq @echo
        ldx #3                  ; PATTERN seed, 512
        jsr xs_q
        lda xc_i
        sta XQ+1
        lda #<512
        sta XQ+2
        lda #>512
        sta XQ+3
        jmp @ask
@echo:  ldx #0
        jsr xs_q
        lda #<512
        sta XQ_PAT
        lda #>512
        sta XQ_PAT+1
        lda xc_i
        sta XQ_SEED
@ask:   jsr xs_ask
        bcs @lost
        lda xc_i
        jsr xs_pat_ok
        bne @lost
        inc xc_good
        bne @next
@lost:  inc xc_bad
        jsr xs_cancel
        bcs @end
@next:  inc xc_i
        lda xc_i
        cmp xc_n
        bne @blk
@end:   lda #<XT1
        ldx #>XT1
        jsr xs_time
        php
        jsr xs_off
        plp
        jsr xs_report
        bcs :+
        jsr xs_rate
:       rts
@none:  jsr xs_off
        jmp xs_none

; "N blocks: G good, B bad", and how many were sent again
xs_report:
        php
        lda xc_i
        jsr print_dec8
        PRINT " blocks: "
        lda xc_good
        jsr print_dec8
        PRINT " good, "
        lda xc_bad
        jsr print_dec8
        PRINT {" bad", KEY_NL}
        lda xc_again
        beq :+
        jsr print_dec8
        PRINT {" sent again", KEY_NL}
:       plp
        rts

; The time between XT0 and XT1, and bytes a second (good blocks x 512)
xs_rate:
        sec                     ; ld = XT1 - XT0 (us, 24 bits)
        ldx #0
:       lda XT1,x
        sbc XT0,x
        sta ld,x
        inx
        cpx #3
        bne :-
        lda #<1000              ; ms
        sta lv
        lda #>1000
        sta lv+1
        lda #0
        sta lv+2
        jsr lt_div
        lda ld
        sta local2
        sta lv
        lda ld+1
        sta local3
        sta lv+1
        lda ld+2
        sta local4
        sta lv+2
        ora lv
        ora lv+1
        beq @r
        lda #0
        jsr print_u24
        PRINT " ms, "
        lda xc_good             ; ld = good x 125 x 4096 (good x 512000)
        sta lr
        lda #0
        sta lr+1
        sta lr+2
        lda #125
        jsr lt_mul8
        ldx #12
:       asl ld
        rol ld+1
        rol ld+2
        dex
        bne :-
        jsr lt_div
        lda ld
        sta local2
        lda ld+1
        sta local3
        lda ld+2
        sta local4
        lda #0
        jsr print_u24
        PRINT " bytes/s"
        lda xc_cmd
        cmp #XC_ECHO
        bne :+
        PRINT " each way"
:       jmp newline
@r:     rts

; xs stream [N]: read what XS-1's "stream" command sends
xs_stream:
        ldy #20
        ldx #200
        jsr xs_count
        sta xc_n
        lda #0
        sta xc_i
        sta xc_good
        sta xc_bad
        sta xc_again
        PRINT {"waiting for XS-1's stream", KEY_NL, "(B stops)", KEY_NL}
        jsr xs_on
@blk:   lda #<Q_LONG
        sta xs_quiet
        lda #>Q_LONG
        sta xs_quiet+1
        jsr xs_recv
        bcs @end
        inc xc_i
        lda XBUF+2              ; the seed is the block's number
        jsr xs_pat_ok
        bne :+
        inc xc_good
        bne @n
:       inc xc_bad
@n:     lda xc_i
        cmp xc_n
        bne @blk
@end:   jsr xs_off
        sec
        jmp xs_report

; ---- jacktest ------------------------------------------------------------------
; jacktest [out] [wide]
cmd_jacktest:
        lda #0
        sta xs_flag
@w:     jsr xs_word
        beq @go
        lda #<jt_s_out
        ldx #>jt_s_out
        jsr word_is
        bne :+
        lda #1
        ora xs_flag
        sta xs_flag
        bne @w
:       lda #<jt_s_wide
        ldx #>jt_s_wide
        jsr word_is
        bne @use
        lda #2
        ora xs_flag
        sta xs_flag
        bne @w
@use:   PRINT {"jacktest [out] [wide]", KEY_NL}
        rts
@go:    jsr xs_on               ; ask XS-1 to play, or to listen
        lda #XC_SWEEP
        ldx #1
        jsr xs_q
        lda xs_flag
        sta XQ+1
        jsr xs_ask
        lda #0
        rol a
        eor #1
        sta xs_found            ; 1: XS-1 answered
        lda xs_flag
        and #1
        bne jt_out
        jsr xs_off
        lda xs_found
        beq :+
        PRINT {"XS-1 plays the tones", KEY_NL}
        jmp jt_listen
:       PRINT {"no XS-1: play the link test", KEY_NL}
        jmp jt_listen

jt_s_out:  .byte "out", 0
jt_s_wide: .byte "wide", 0

; jacktest out: the tones on SAVE, then XS-1's results
jt_out:
        lda #5                  ; half a second first
        jsr jt_quiet
        ldx #0
@t:     txa
        pha
        lda jt_dly_t,x
        sta jt_dly
        lda jt_big_t,x
        sta jt_big
        lda jt_lo_t,x
        sta jt_n
        lda jt_hi_t,x
        sta jt_n+1
        jsr jt_tone
        lda #4                  ; 0.4 s of silence
        jsr jt_quiet
        pla
        tax
        inx
        cpx #11
        bcc @t
        lda xs_flag
        and #2
        beq @done
        cpx #JT_TONES
        bcc @t
@done:  lda #$05                ; OUT0 up, still
        sta JOY1
        sta tout
        lda xs_found
        beq @none
        lda #<Q_LONG            ; XS-1 sends its results after 1.5 s quiet
        sta xs_quiet
        lda #>Q_LONG
        sta xs_quiet+1
        jsr xs_recv
        php
        jsr xs_off
        plp
        bcc :+
        jmp @lost
:       PRINT {"XS-1 heard:", KEY_NL, "     tone skew jitter", KEY_NL}
        lda XBUF+7
        beq @nil
        sta xc_n
        lda #0
        sta xc_i
@l:     jsr jt_result
        inc xc_i
        lda xc_i
        cmp xc_n
        bne @l
        rts
@nil:   PRINT {"no tones", KEY_NL}
        rts
@none:  jsr xs_off
        PRINT {"tones played on SAVE (no XS-1", KEY_NL, "answered: see its measure)", KEY_NL}
        rts
@lost:  PRINT {"no results from XS-1", KEY_NL}
        rts

; One tone of XS-1's results (xc_i): Hz, skew and jitter in 0.1 %
jt_result:
        lda xc_i                ; X = 6 i
        asl a
        sta tmp0
        asl a
        clc
        adc tmp0
        tax
        lda XBUF+8,x
        sta num
        lda XBUF+9,x
        sta num+1
        txa
        pha
        ldx #6
        jsr lt_print_num
        PRINT " Hz"
        pla
        pha
        tax
        lda XBUF+10,x           ; |skew|
        sta ld
        lda XBUF+11,x
        sta ld+1
        bpl :+
        lda #0
        sec
        sbc ld
        sta ld
        lda #0
        sbc ld+1
        sta ld+1
:       jsr jt_tenth
        jsr lt_print_pct
        pla
        tax
        lda XBUF+12,x           ; jitter
        sta ld
        lda XBUF+13,x
        sta ld+1
        jsr jt_tenth
        jsr lt_verdict
        jmp newline

; ld (16 bit) = ld / 10, rounded
jt_tenth:
        lda #0
        sta ld+2
        sta lv+1
        sta lv+2
        lda #10
        sta lv
        jmp lt_div

; A tone on SAVE: jt_n halves, each about 5 x jt_dly + 28 cycles
; (+ 1284 for jt_big = 1)
jt_tone:
@h:     TOGGLE
        ldx jt_big
        beq @s
@b:     ldy #0
        XDELAY
        dex
        bne @b
@s:     ldy jt_dly
        XDELAY
        dec jt_n
        BSAME bne, @h
        dec jt_n+1
        bpl @h
        rts

; A tenths of a second with no edges
jt_quiet:
        tax
@t:     lda #140                ; 140 x 1280 cycles
        sta tmp0
@l:     ldy #0
        XDELAY
        dec tmp0
        bne @l
        dex
        bne @t
        rts

; The link test's tones (44, 28 ... 2 samples a half at 44.1 kHz), then
; 13, 16, 19 and 22 kHz: half cycles in CPU cycles (NTSC), 0.6 s each
.define JT_HALF 1786, 1136, 812, 568, 406, 325, 244, 203, 162, 122, 81, 69, 56, 47, 41
JT_TONES = 15
jt_big_t:
.repeat JT_TONES, i
        .byte .mid(i * 2, 1, {JT_HALF}) > 1300
.endrepeat
jt_dly_t:
.repeat JT_TONES, i
        .if .mid(i * 2, 1, {JT_HALF}) > 1300
        .byte (.mid(i * 2, 1, {JT_HALF}) - 28 - 1283) / 5
        .else
        .byte (.mid(i * 2, 1, {JT_HALF}) - 28 + 2) / 5
        .endif
.endrepeat
jt_lo_t:
.repeat JT_TONES, i
        .byte <(1073864 / .mid(i * 2, 1, {JT_HALF}))
.endrepeat
jt_hi_t:
.repeat JT_TONES, i
        .byte >(1073864 / .mid(i * 2, 1, {JT_HALF}))
.endrepeat

; ---- jacktest's listening: NESOS's linktest ------------------------------------------
jt_listen:
        PRINT {"     tone skew jitter (B stops)", KEY_NL}
        lda #0
        sta xc_good
        jsr tape_on
@next:  jsr lt_wait_tone
        bcs @stop
        jsr jt_sample           ; a fast tone?
        jsr lt_fast_count
        bcc @slow
        jsr tape_off
        jsr lt_fast_print
        jmp @shown
@slow:  jsr lt_capture
        bcs @quiet              ; too short to measure: skip it
        jsr tape_off
        jsr lt_analyse
@shown: inc xc_good
        jsr tape_on
@quiet: jsr lt_wait_quiet
        bcc @next
@stop:  jsr xs_off
        lda xc_good
        jsr print_dec8
        PRINT {" tones measured", KEY_NL}
        rts

; ---- CRC table -----------------------------------------------------------------
; CRC-16/CCITT of each byte value, worked out by the assembler
.macro CRCTAB part
.repeat 256, i
        crcv .set i << 8
        .repeat 8
        .if crcv & $8000
        crcv .set ((crcv << 1) ^ $1021) & $FFFF
        .else
        crcv .set (crcv << 1) & $FFFF
        .endif
        .endrepeat
        .if part
        .byte >crcv
        .else
        .byte <crcv
        .endif
.endrepeat
.endmacro
crc_hi: CRCTAB 1
crc_lo: CRCTAB 0

; ---- tape_cancel, with the recorder input left on (bank 7) -------------------------
; v1.7's tape_cancel strobed the pad with $4016 bit 2 clear, which switches
; the keyboard's recorder input off; a real keyboard's input then reads
; wrong for about a millisecond, so tload never found a signal (NESOS
; v1.10's fix).  The strobe keeps bit 2 set, and B is read every 4th call
; (NESOS: every 16th, up to 130 ms apart with no signal, which a quick
; press of B can fall between).
; In bank 7, so tape.s works whatever bank is at $8000.
.segment "CODE2"
tape_cancel2:
        inc tcrate
        lda tcrate
        and #$03
        clc
        bne @on
        lda #$05                ; strobe, recorder input still on
        sta JOY1
        lda #$04
        sta JOY1
        lda JOY1                ; A
        lda JOY1                ; B
        and #$01
        cmp #$01
@on:    lda #$04
        sta JOY1
        lda JOY1
        and #$02
        sta tlev
        rts

; ---- jacktest's sampler (bank 5, run with call_far: there's room) -------------------
.segment "FARCODE"
; Copy the input every 8 CPU cycles, 256 times
lt_sample:
        .repeat 256, i
        lda JOY1
        sta LT_FAST + i
        .endrepeat
        rts
