; ---------------------------------------------------------------------------
; nesp32 link: the clock set from the internet.
;
; A nesp32 (https://github.com/Armitage64/nesp32) on controller port 2 is an
; ESP32 on Wi-Fi that answers small requests over a serial line: the
; console sends on OUT0 ($4016 bit 0) and hears on D0 of $4017.  The nesp32
; keeps the time of day from NTP (SYS TIME: seconds since 1970, UTC).
;
; Every exchange is made inside the NMI, after its other work, with the
; counting receiver (build/link.inc), so the scheduler never has an
; exchange cut in half.  At most one exchange is made in a frame, and only
; now and then:
;
;   no nesp32 yet     a hello every NET_RETRY (5 s)
;   hello answered    SYS TIME at once, then every NET_RESYNC (60 s);
;                     every 2 s while the nesp32 does not know the time
;   3 misses in a row back to saying hello
;
; A good SYS TIME sets net_utc and restarts the second.  net_utc counts on
; with the clock (tick_clock).  The NMI after it works out the local time
; (time zone and summer time from the BIOS) and sets the clock and the
; date.  The NES's frame rate is not exactly 60 Hz, so the clock drifts by
; seconds an hour on its own: the resync puts it right every minute.
;
; Line rules this needs from the rest of NESOS: OUT0 rests high (OUT0_MARK)
; everywhere, the controller is read with OUT0 dropped for the reads and
; raised again, and the Family BASIC keyboard is scanned only while one is
; there (famikey.s).
; ---------------------------------------------------------------------------

; ---- what nesp.inc is built for --------------------------------------------
NESP_RX_MASK     = $1F          ; replies of up to 31 bytes of payload
NESP_TX_MAX      = 25           ; the longest request: an HTTP URL piece
NESP_CRC_NIBBLE  = 1            ; 32 bytes of table in RXTX (build/link.inc)
NESP_TIMEOUT     = 1            ; wait up to 4.15 ms for a reply (as netplay)
NESP_NMI_ONLY    = 1            ; every exchange is inside the NMI
NESP_OWN_MEMORY  = 1            ; zero page in nesos.inc, buffers here
.define NESP_APP "ND32"
NESP_APP_VERSION = 1

nesp_rx    = NESP_WRAM                          ; 39 bytes
nesp_tx    = nesp_rx + NESP_RX_MASK + 1 + 7     ; 32 bytes
nesp_rng   = nesp_tx + NESP_TX_MAX + 7          ; 2 bytes

; ---- our own state (WRAM, NMI only unless said) ----------------------------
NET        = NESP_WRAM + $50
net_state  = NET + 0            ; NS_*
net_wait   = NET + 1            ; 16 bit: frames until the next exchange
net_miss   = NET + 3            ; exchanges in a row with no reply
net_known  = NET + 4            ; 1 once the clock has been set from it
net_conv   = NET + 5            ; 1: work out the local time next NMI
net_utc    = NET + 6            ; 32 bit, seconds since 1970 (UTC)
date_year  = NET + 10           ; 16 bit
date_mon   = NET + 12           ; 1-12
date_day   = NET + 13           ; 1-31
date_wday  = NET + 14           ; 0 Sunday .. 6 Saturday
date_dst   = NET + 15           ; 1 while summer time is on
cv         = NET + 16           ; 32 bit, the seconds being taken apart
cv_div     = NET + 20
cv_sec     = NET + 21
cv_min     = NET + 22
cv_hour    = NET + 23
cv_days    = NET + 24           ; 16 bit, days since 1970, then of the year
cv_year    = NET + 26           ; 16 bit
cv_mon     = NET + 28
cv_wday    = NET + 29
cv_leap    = NET + 30
cv_n       = NET + 31

; a download, for "install" (fetch.s)
FETCH      = NESP_WRAM + $A2    ; $65E2-$65EF
f_state    = FETCH + 0          ; F_*: 1-4 under way, F_DONE, $80 + F_E* failed
f_at       = FETCH + 1          ; URL: sent so far
f_urllen   = FETCH + 2
f_id       = FETCH + 3
f_len      = FETCH + 4          ; 16 bit: the body's length
f_off      = FETCH + 6          ; 16 bit: read so far
f_status   = FETCH + 8          ; 16 bit: the server's
f_tick     = FETCH + 10
f_miss     = FETCH + 11
f_n        = FETCH + 12
FETCH_URL  = FILEBUF + $300     ; the URL; the body goes in FILEBUF
FETCH_MAX  = $300               ; so it can be 768 bytes at most

NS_NONE    = 0                  ; no nesp32 answers
NS_OLD     = 1                  ; one answers, but not our protocol
NS_LINKED  = 2                  ; hello answered
NS_NOTIME  = 3                  ; answering, but it does not know the time

NET_RETRY  = 300                ; frames between hellos with nothing there
NET_AGAIN  = 120                ; and between asks while it has no time
NET_MISSES = 3

.include "nesp/nesp.inc"

.segment "CODE2"

; Called once from reset, before NMIs start.  WRAM keeps garbage from
; whatever ran before.
net_init:
        lda #0
        ldx #32
:       sta NET-1,x
        dex
        bne :-
        lda #$5A                ; nesp_rng must not be 0
        sta nesp_rng
        lda #30                 ; the first hello half a second in
        sta net_wait
        rts

; ---- NMI: at most one exchange, or the local time worked out ----------------
net_poll:
        lda net_conv
        beq :+
        lda #0
        sta net_conv
        jmp net_local
:       lda f_state             ; a download under way goes first
        beq :+
        cmp #F_DONE
        bcs :+
        jmp net_fetch
:       lda mb_state            ; then a request from a task (mailbox.s):
        lsr a                   ; 1 or 3
        bcc @wait
        lda net_state
        cmp #NS_LINKED
        bcc @wait
        jmp net_mailbox
@wait:  lda net_wait            ; count down to the next exchange
        bne @dec
        lda net_wait+1
        beq @go
        dec net_wait+1
@dec:   dec net_wait
        rts

@go:    lda net_state
        cmp #NS_LINKED
        bcs @time

        lda #NESP_SVC_HTTP      ; SYS HELLO, with HTTP for "install"
        sta nesp_request + NESP_HELLO_FIXED
        ldy #1
        lda net_cfg             ; and NET and KBD while "nesp32" sets it up
        beq :+
        lda #NESP_SVC_NET
        sta nesp_request + NESP_HELLO_FIXED + 1
        lda #NESP_SVC_KBD
        sta nesp_request + NESP_HELLO_FIXED + 2
        ldy #3
:       jsr nesp_hello
        bcs @miss
        lda #0
        sta net_miss
        lda nesp_status
        beq @hi
        lda #NS_OLD             ; NO_SERVICE or VERSION: update the nesp32
        sta net_state
        jmp @retry
@hi:    lda #NS_LINKED
        sta net_state
        rts                     ; net_wait is 0: SYS TIME next frame

@time:  lda #NESP_SVC_SYS
        ldx #NESP_SYS_TIME
        ldy #0
        jsr nesp_call
        bcs @miss
        lda #0
        sta net_miss
        lda nesp_status
        beq @ok
        lda #NS_NONE            ; it restarted and forgot us: hello again
        sta net_state
        lda #2
        sta net_wait
        rts
@ok:    lda nesp_reply          ; KNOWN
        bne @known
        lda #NS_NOTIME          ; on no network yet, or NTP not done
        sta net_state
        lda #<NET_AGAIN
        sta net_wait
        lda #>NET_AGAIN
        sta net_wait+1
        rts
@known: ldx #3
:       lda nesp_reply+1,x
        sta net_utc,x
        dex
        bpl :-
        lda #0                  ; the second starts now
        sta tick
        lda #NS_LINKED
        sta net_state
        lda #1
        sta net_known
        sta net_conv
        lda fps                 ; again in 60 s (fps x 60)
        jsr net_minute
        rts

@miss:  inc net_miss
        lda net_miss
        cmp #NET_MISSES
        bcc @soon
        lda #NS_NONE
        sta net_state
        lda #0
        sta net_miss
@retry: lda #<NET_RETRY
        sta net_wait
        lda #>NET_RETRY
        sta net_wait+1
        rts
@soon:  lda #20
        sta net_wait
        rts

; net_wait = A x 60
net_minute:
        sta net_wait
        lda #0
        sta net_wait+1
        ldx #5                  ; x 64 ...
:       asl net_wait
        rol net_wait+1
        dex
        bpl :-
        lda fps                 ; ... less x 4
        asl a
        asl a
        sta cv_n
        lda net_wait
        sec
        sbc cv_n
        sta net_wait
        bcs :+
        dec net_wait+1
:       rts

; One second more of UTC (tick_clock, while the time is known)
net_second:
        lda net_known
        beq @r
        inc net_utc
        bne @r
        inc net_utc+1
        bne @r
        inc net_utc+2
        bne @r
        inc net_utc+3
@r:     rts

; ---- local time --------------------------------------------------------------
; From net_utc, the time zone and the summer time rule: the clock and the
; date.  About 12,000 cycles, in an NMI that makes no exchange.
net_local:
        jsr cv_from_utc         ; local standard time
        jsr cv_add_zone
        lda #0
        sta date_dst
        lda SET_DST
        cmp #DST_ON
        beq @on
        cmp #DST_US
        bne @eu
        jsr cv_save             ; US: decided on local standard time
        jsr civil
        jsr cv_restore
        jsr dst_us
        jmp @dst
@eu:    cmp #DST_EU
        bne @set
        jsr cv_save             ; EU: decided on UTC
        jsr cv_from_utc
        jsr civil
        jsr cv_restore
        jsr dst_eu
@dst:   bcc @set
@on:    lda #1
        sta date_dst
        lda #<3600
        ldx #>3600
        jsr cv_add16
@set:   jsr civil
        lda cv_hour
        sta clk_hour
        lda cv_min
        sta clk_min
        lda cv_sec
        sta clk_sec
        lda cv_year
        sta date_year
        lda cv_year+1
        sta date_year+1
        lda cv_mon
        sta date_mon
        lda cv_days
        clc
        adc #1
        sta date_day
        lda cv_wday
        sta date_wday
        rts

; cv_save / cv_restore: a copy of cv, while a rule takes another apart
CV_KEEP = NET + 32
cv_save:
        ldx #3
:       lda cv,x
        sta CV_KEEP,x
        dex
        bpl :-
        rts
cv_restore:
        ldx #3
:       lda CV_KEEP,x
        sta cv,x
        dex
        bpl :-
        rts

cv_from_utc:
        ldx #3
:       lda net_utc,x
        sta cv,x
        dex
        bpl :-
        rts

; cv += SET_TZ x 900 (signed)
cv_add_zone:
        lda SET_TZ
        beq @r
        bmi @west
        sta cv_n
:       lda #<900
        ldx #>900
        jsr cv_add16
        dec cv_n
        bne :-
@r:     rts
@west:  eor #$FF
        clc
        adc #1
        sta cv_n
:       sec
        lda cv
        sbc #<900
        sta cv
        lda cv+1
        sbc #>900
        sta cv+1
        lda cv+2
        sbc #0
        sta cv+2
        lda cv+3
        sbc #0
        sta cv+3
        dec cv_n
        bne :-
        rts

; cv += X:A
cv_add16:
        clc
        adc cv
        sta cv
        txa
        adc cv+1
        sta cv+1
        lda cv+2
        adc #0
        sta cv+2
        lda cv+3
        adc #0
        sta cv+3
        rts

; cv /= A, remainder in A (A <= 127).  Destroys X.
cv_divide:
        sta cv_div
        lda #0
        ldx #32
@l:     asl cv
        rol cv+1
        rol cv+2
        rol cv+3
        rol a
        cmp cv_div
        bcc @n
        sbc cv_div
        inc cv
@n:     dex
        bne @l
        rts

; Take cv (seconds since 1970) apart: cv_sec, cv_min, cv_hour, cv_wday,
; cv_year, cv_mon, and cv_days = day of the month less one.  Good from
; 1970 to 2099.  cv is lost.
civil:
        lda #60
        jsr cv_divide
        sta cv_sec
        lda #60
        jsr cv_divide
        sta cv_min
        lda #24
        jsr cv_divide
        sta cv_hour
        lda cv                  ; days since 1970, 16 bits
        sta cv_days
        lda cv+1
        sta cv_days+1
        lda #7                  ; 1 January 1970 was a Thursday
        jsr cv_divide
        clc
        adc #4
        cmp #7
        bcc :+
        sbc #7
:       sta cv_wday

        lda #<1970
        sta cv_year
        lda #>1970
        sta cv_year+1
        lda cv_days+1           ; from 2024 on, start there (19723 days)
        cmp #>19723
        bcc @year
        bne @y24
        lda cv_days
        cmp #<19723
        bcc @year
@y24:   lda cv_days
        sec
        sbc #<19723
        sta cv_days
        lda cv_days+1
        sbc #>19723
        sta cv_days+1
        lda #<2024
        sta cv_year
        lda #>2024
        sta cv_year+1

@year:  lda cv_year             ; leap: divisible by 4 (1970-2099)
        and #3
        beq :+
        lda #$FF
:       clc
        adc #1                  ; 1 in a leap year, 0 if not
        sta cv_leap
        clc
        adc #<365
        sta cv_n                ; the year's days, low byte (high is 1)
        lda cv_days+1
        cmp #>365
        bcc @month
        bne @next
        lda cv_days
        cmp cv_n
        bcc @month
@next:  lda cv_days
        sec
        sbc cv_n
        sta cv_days
        lda cv_days+1
        sbc #>365
        sta cv_days+1
        inc cv_year
        bne @year
        inc cv_year+1
        bne @year

@month: ldx #0                  ; cv_days < 366 here
@ml:    lda month_days,x
        cpx #1
        bne :+
        clc
        adc cv_leap
:       sta cv_n
        lda cv_days+1
        bne @sub
        lda cv_days
        cmp cv_n
        bcc @found
@sub:   lda cv_days
        sec
        sbc cv_n
        sta cv_days
        lda cv_days+1
        sbc #0
        sta cv_days+1
        inx
        cpx #11
        bne @ml
@found: inx
        stx cv_mon
        rts

month_days:
        .byte 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31

; ---- summer time rules (carry set: in summer time) ---------------------------
; With the civil fields of the time the rule is reckoned in.  cv_days is
; the day of the month less one, cv_wday 0 for Sunday.  "The Sunday on or
; before today" is day (cv_days + 1 - cv_wday).

; United States: from 2:00 standard time on the second Sunday of March to
; 2:00 summer time (1:00 standard) on the first Sunday of November.
dst_us:
        lda cv_mon
        cmp #3
        bcc @no
        beq @mar
        cmp #11
        beq @nov
        bcs @no
        sec                     ; April to October
        rts
@mar:   jsr last_sunday         ; A = date of the Sunday on or before today
        bmi @no
        cmp #8
        bcc @no                 ; before the second Sunday
        lda cv_wday
        bne @yes                ; a later day than that Sunday
        lda cv_days
        cmp #14                 ; today is the 3rd+ Sunday (date 15+)
        bcs @yes
        lda cv_hour             ; the second Sunday itself
        cmp #2
        rts                     ; carry set from 2:00
@nov:   jsr last_sunday
        bmi @yes                ; before the first Sunday
        beq @yes
        lda cv_wday
        bne @no                 ; after the first Sunday
        lda cv_days
        cmp #7
        bcs @no                 ; a later Sunday
        lda cv_hour             ; the first Sunday: until 1:00 standard
        cmp #1
        bcc @yes
@no:    clc
        rts
@yes:   sec
        rts

; European Union (and the UK): from 1:00 UTC on the last Sunday of March to
; 1:00 UTC on the last Sunday of October.  Reckoned in UTC.
dst_eu:
        lda cv_mon
        cmp #3
        bcc @no
        beq @mar
        cmp #10
        beq @oct
        bcs @no
        sec
        rts
@mar:   jsr last_sunday
        bmi @no
        cmp #25                 ; the last Sunday falls on the 25th-31st
        bcc @no
        lda cv_wday
        bne @yes
        lda cv_hour
        cmp #1
        rts
@oct:   jsr last_sunday
        bmi @yes
        cmp #25
        bcc @yes
        lda cv_wday
        bne @no
        lda cv_hour
        cmp #1
        bcc @yes
@no:    clc
        rts
@yes:   sec
        rts

; A = date of the Sunday on or before today (day + 1 - wday), N set if it
; is in the month before (0 or less shows as Z or N).
last_sunday:
        lda cv_days
        clc
        adc #1
        sec
        sbc cv_wday
        rts

; ---- for the BIOS, ver and date ------------------------------------------------
; Ask for the local time to be worked out again (a new zone or rule)
net_reconvert:
        lda net_known
        beq :+
        sta net_conv
:       rts

; Print what the nesp32 link is doing, 13 characters
print_net_state:
        ldx net_state
        lda net_known           ; answering and synced
        beq :+
        cpx #NS_LINKED
        bne :+
        ldx #4
:       lda net_str_lo,x
        sta ptr1
        lda net_str_hi,x
        sta ptr1+1
        jmp print_str
net_s_none:   .byte "not found    ", 0
net_s_old:    .byte "update it    ", 0
net_s_linked: .byte "asking...    ", 0
net_s_notime: .byte "no time yet  ", 0
net_s_synced: .byte "time synced  ", 0
net_str_lo: .lobytes net_s_none, net_s_old, net_s_linked, net_s_notime, net_s_synced
net_str_hi: .hibytes net_s_none, net_s_old, net_s_linked, net_s_notime, net_s_synced
