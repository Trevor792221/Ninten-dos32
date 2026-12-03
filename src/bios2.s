; ---------------------------------------------------------------------------
; Ninten-dos 32's BIOS setup, date command and version banner (segment
; CODE2: bank 7, after v1.7's code).  v1.7's "bios" now jumps here.
;
; The BIOS adds the time zone and the summer time rule, both kept in
; battery-backed WRAM beside the clock format, and shows whether a nesp32
; on controller port 2 is setting the clock.  Hour and minute can still be
; set by hand; with a nesp32 that knows the time, they are set again from
; it within a minute.
; ---------------------------------------------------------------------------
.segment "CODE2"                ; bank 7 (bank 6 is full)

SET_MAGIC2_AT = FS_HDR + 12     ; zone and rule bytes are good
SET_MAGIC2    = $D3

B2_HOUR   = 0                   ; menu items
B2_MIN    = 1
B2_FMT    = 2
B2_ZONE   = 3
B2_DST    = 4
B2_DIAG   = 5
B2_EXIT   = 6
B2_ITEMS  = 7
B2_NET    = 8                   ; terminal row of the nesp32 line
B2_TOP    = 9                   ; terminal row of the first item
B2_NOW    = 17                  ; terminal row of the live clock
B2_COL    = 14                  ; column of the values

; v1.7's check, then the zone and rule (new, or from a WRAM that only v1.7
; has used, whose reserved bytes may hold anything)
settings_check2:
        jsr disk_36
        jsr settings_check
        lda SET_MAGIC2_AT
        cmp #SET_MAGIC2
        beq @range
        lda #0
        sta SET_TZ
        sta SET_DST
        lda #SET_MAGIC2
        sta SET_MAGIC2_AT
@range: lda SET_DST
        cmp #DST_RULES
        bcc :+
        lda #DST_OFF
        sta SET_DST
:       lda SET_TZ              ; signed: TZ_MIN..TZ_MAX
        bmi @neg
        cmp #TZ_MAX+1
        bcc @ok
        bcs @zero
@neg:   cmp #TZ_MIN
        bcs @ok
@zero:  lda #0
        sta SET_TZ
@ok:    rts

; v1.7's disk had 48 blocks; Ninten-dos 32's has 36, and the last 12 are
; program slots.  A v1.7 disk that uses none of them is kept as it is;
; one that does is formatted when it is mounted (its magic is spoiled
; here).  Done once: DISK36_AT says so.
DISK36_AT = FS_HDR + 14
DISK36    = 36
disk_36:
        lda DISK36_AT
        cmp #DISK36
        beq @r
        ldx #47-36              ; the old FAT's blocks 36-47: all free?
:       lda FS_FAT+36,x
        cmp #FAT_FREE
        bne @spoil
        dex
        bpl :-
        ldx #0                  ; and no file starts in them
:       jsr fs_entry
        ldy #0
        lda (ptr0),y
        beq :+
        ldy #8
        lda (ptr0),y
        cmp #FS_NBLK
        bcs @spoil
:       inx
        cpx #FS_NDIR
        bne :--
        beq @done
@spoil: lda #0
        sta FS_HDR
@done:  lda #DISK36
        sta DISK36_AT
@r:     rts

bios2:
        jsr term_clear
        PRINT {"NINTEN-DOS 32 BIOS SETUP", KEY_NL, KEY_NL}
        PRINT "cpu           "
        lda post_cpu_id
        bne :+
        PRINT {"Ricoh 2A03", KEY_NL}
        jmp @clk
:       PRINT {"6502", KEY_NL}
@clk:   PRINT "clock         "
        ldx region
        lda bios_mhz_lo,x
        sta ptr1
        lda bios_mhz_hi,x
        sta ptr1+1
        jsr print_str
        PRINT {KEY_NL, "ram           2048 bytes ok", KEY_NL}
        PRINT {"cart ram      8192 bytes ok", KEY_NL}
        PRINT {"self test     passed", KEY_NL}
        PRINT "disk free     "
        lda fs_fresh            ; keep "disk formatted" for the banner
        pha
        jsr fs_mount
        pla
        ora fs_fresh
        sta fs_fresh
        jsr fs_free_count
        jsr blocks_to_bytes
        jsr print_dec16
        PRINT {" bytes", KEY_NL}
        PRINT {"nesp32", KEY_NL}
        PRINT {"  hour", KEY_NL, "  minute", KEY_NL, "  clock", KEY_NL, "  time zone", KEY_NL}
        PRINT {"  summer time", KEY_NL, "  diagnostics", KEY_NL, "  exit", KEY_NL, KEY_NL}
        PRINT "time now"

        lda #0                  ; help along the bottom
        sta tmp2
        ldy #KB_TOP+1
        lda #<str_bios_k1
        ldx #>str_bios_k1
        jsr bios_line
        ldy #KB_TOP+2
        lda #<str_bios_k2
        ldx #>str_bios_k2
        jsr bios_line
        ldy #KB_TOP+3
        lda #<str_bios_k3
        ldx #>str_bios_k3
        jsr bios_line

        lda #0
        sta bios_sel
        sta bios_wait
        jsr b2_values
:       lda #1                  ; wait for SELECT + START to be let go, and
        jsr sleep               ; forget those presses
        lda pad_cur
        bne :-
:       jsr pad_pop
        bne :-
@loop:  jsr pad_pop
        bne @key
        lda #1
        jsr sleep
        inc bios_wait           ; refresh the live lines 6 times a second
        lda bios_wait
        cmp #10
        bcc @loop
        lda #0
        sta bios_wait
        jsr b2_live
        jmp @loop
@key:   sta bios_btn
        and #BTN_UP
        beq :+
        dec bios_sel
        bpl @redraw
        lda #B2_ITEMS-1
        sta bios_sel
        jmp @redraw
:       lda bios_btn
        and #BTN_DOWN
        beq :+
        inc bios_sel
        lda bios_sel
        cmp #B2_ITEMS
        bcc @redraw
        lda #0
        sta bios_sel
        jmp @redraw
:       lda bios_btn
        and #BTN_START
        bne @exit
        lda bios_btn
        and #BTN_A
        beq :+
        lda bios_sel
        cmp #B2_EXIT
        beq @exit
        cmp #B2_DIAG
        bne :+
        jmp diag_boot
:       lda bios_btn
        and #BTN_RIGHT|BTN_LEFT
        beq @loop
        jsr b2_change
@redraw:
        jsr b2_values
        jmp @loop

@exit:  jsr term_clear
        ldy #KB_TOP
:       lda #' '
        jsr fill_row
        iny
        cpy #HINT_ROW+2
        bne :-
:       jsr pad_pop             ; drop presses left in the queue
        bne :-
        rts

; LEFT/RIGHT on the selected item (bios_btn holds the buttons)
b2_change:
        ldx bios_sel
        cpx #B2_FMT
        bne :+
        lda SET_FLAGS           ; 12 <-> 24 hours, saved at once
        eor #SET_12H
        sta SET_FLAGS
        rts
:       cpx #B2_ZONE
        bne @dst
        lda bios_btn            ; 15 minutes a press, UTC-12:00..UTC+14:00
        and #BTN_RIGHT
        beq @west
        lda SET_TZ
        cmp #TZ_MAX
        beq @conv
        inc SET_TZ
        jmp @conv
@west:  lda SET_TZ
        cmp #TZ_MIN
        beq @conv
        dec SET_TZ
        jmp @conv
@dst:   cpx #B2_DST
        bne @time
        lda bios_btn
        and #BTN_RIGHT
        beq @back
        ldx SET_DST
        inx
        cpx #DST_RULES
        bcc :+
        ldx #0
:       stx SET_DST
        jmp @conv
@back:  ldx SET_DST
        dex
        bpl :+
        ldx #DST_RULES-1
:       stx SET_DST
@conv:  jmp net_reconvert       ; the clock follows at once

@time:  cpx #B2_DIAG            ; nothing to change on these
        bcs @r
        jmp bios_change         ; hour and minute: v1.7's own code
@r:     rts

; Redraw the menu: cursor and every value
b2_values:
        lda #0
        sta bios_wait
        ldx #0                  ; '>' on the selected item
:       txa
        clc
        adc #B2_TOP
        sta term_row
        lda #0
        sta term_col
        lda #' '
        cpx bios_sel
        bne :+
        lda #'>'
:       jsr term_putc
        inx
        cpx #B2_ITEMS
        bne :--
        ldx #B2_COL
        ldy #B2_TOP+B2_FMT
        jsr bios_at
        lda SET_FLAGS
        and #SET_12H
        bne :+
        PRINT "24-hour"
        jmp :++
:       PRINT "12-hour"
:       ldx #B2_COL
        ldy #B2_TOP+B2_ZONE
        jsr bios_at
        jsr print_zone
        PRINT "   "
        ldx #B2_COL
        ldy #B2_TOP+B2_DST
        jsr bios_at
        jsr print_dst
        ; fall through: hour, minute, nesp32 and the time, which change
b2_live:
        ldx #B2_COL
        ldy #B2_TOP+B2_HOUR
        jsr bios_at
        jsr bios_hour
        PRINT "   "
        ldx #B2_COL
        ldy #B2_TOP+B2_MIN
        jsr bios_at
        lda clk_min
        jsr print_dec2
        ldx #B2_COL
        ldy #B2_NET
        jsr bios_at
        jsr print_net_state
        ldx #B2_COL
        ldy #B2_NOW
        jsr bios_at
        jsr print_time
        PRINT "  "
        rts

; "UTC+5:30", "UTC-6:00"
print_zone:
        PRINT "UTC"
        lda SET_TZ
        ldx #'+'
        cmp #0
        bpl :+
        ldx #'-'
        eor #$FF
        clc
        adc #1
:       pha
        txa
        jsr term_putc
        pla
        ldx #0                  ; quarters -> hours, quarter
:       cmp #4
        bcc :+
        sbc #4
        inx
        bne :-
:       pha
        txa
        jsr print_dec8
        lda #':'
        jsr term_putc
        pla
        tax
        lda zone_mins,x
        jmp print_dec2
zone_mins: .byte 0, 15, 30, 45

print_dst:
        ldx SET_DST
        lda dst_lo,x
        sta ptr1
        lda dst_hi,x
        sta ptr1+1
        jmp print_str
dstn_off: .byte "off    ", 0
dstn_on:  .byte "on     ", 0
dstn_us:  .byte "US rule", 0
dstn_eu:  .byte "EU rule", 0
dst_lo:  .lobytes dstn_off, dstn_on, dstn_us, dstn_eu
dst_hi:  .hibytes dstn_off, dstn_on, dstn_us, dstn_eu

; date: the date, the time and where they came from
cmd_date:
        lda net_known
        bne :+
        PRINT {"date unknown: no nesp32 has", KEY_NL, "set the clock yet", KEY_NL}
        jmp @time
:       ldx date_wday
        lda wday_lo,x
        sta ptr1
        lda wday_hi,x
        sta ptr1+1
        jsr print_str
        jsr space
        lda date_year
        sta num
        lda date_year+1
        sta num+1
        jsr print_dec16
        lda #'-'
        jsr term_putc
        lda date_mon
        jsr print_dec2
        lda #'-'
        jsr term_putc
        lda date_day
        jsr print_dec2
        jsr newline
@time:  PRINT "time "
        jsr print_time
        jsr newline
        PRINT "zone "
        jsr print_zone
        lda date_dst
        beq :+
        PRINT " summer"
:       jsr newline
        PRINT "nesp32 "
        jsr print_net_state
        jmp newline
wd_sun: .byte "Sun", 0
wd_mon: .byte "Mon", 0
wd_tue: .byte "Tue", 0
wd_wed: .byte "Wed", 0
wd_thu: .byte "Thu", 0
wd_fri: .byte "Fri", 0
wd_sat: .byte "Sat", 0
wday_lo: .lobytes wd_sun, wd_mon, wd_tue, wd_wed, wd_thu, wd_fri, wd_sat
wday_hi: .hibytes wd_sun, wd_mon, wd_tue, wd_wed, wd_thu, wd_fri, wd_sat

; ver: Ninten-dos 32's banner in place of v1.7's, which follows the jsr
; and is skipped
ver_banner:
        PRINT {.sprintf("NINTEN-DOS 32 beta build %d", BUILD), KEY_NL, "nesp32 "}
        jsr print_net_state
        PRINT {KEY_NL, "cpu "}
        pla                     ; past v1.7's inline string
        sta ptr1
        pla
        sta ptr1+1
        ldy #0
@s:     inc ptr1
        bne :+
        inc ptr1+1
:       lda (ptr1),y
        bne @s
        lda ptr1+1
        pha
        lda ptr1
        pha
        rts

; kill: v1.7's parse_dec, then a word for the system tasks (0 idle,
; 1 shell, 2 clock), which can't be killed.  For those the kill command
; is left out: the return into it is dropped.
kill_parse:
        jsr parse_dec
        bcs @r
        lda num+1
        bne @ok
        lda num
        cmp #FIRST_USER
        bcs @ok
        pla
        pla
        PRINT "task "
        lda num
        ora #'0'
        jsr term_putc
        PRINT {" is a system task", KEY_NL, "and can't be killed", KEY_NL}
@ok:    clc
@r:     rts
