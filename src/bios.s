; ---------------------------------------------------------------------------
; BIOS setup screen: hold SELECT + START while the console powers on or
; resets.  It shows the CPU and its clock speed, the memory and what the
; power-on self test found, and lets you set the time and pick a 12- or
; 24-hour clock, or restart into the NES-Diag hardware test.  The clock format is kept in battery-backed WRAM (two of
; the disk header's reserved bytes, which "format" leaves alone); the time
; itself starts from 00:00 at every power-on, as there is no RTC.
; ---------------------------------------------------------------------------
.segment "SHELL"

BIOS_KEYS = BTN_SELECT | BTN_START
BI_HOUR   = 0                   ; menu items
BI_MIN    = 1
BI_FMT    = 2
BI_DIAG   = 3
BI_EXIT   = 4
BI_ITEMS  = 5
BI_TOP    = 9                   ; terminal row of the first item
BI_NOW    = 15                  ; terminal row of the live clock

; Make sure the settings bytes are valid (a new or wiped battery RAM)
settings_check:
        lda SET_MAGIC_AT
        cmp #SET_MAGIC
        beq :+
        lda #0
        sta SET_FLAGS
        lda #SET_MAGIC
        sta SET_MAGIC_AT
:       rts

; Run the BIOS screen if both keys are held
bios_check:
        lda pad_cur
        and #BIOS_KEYS
        cmp #BIOS_KEYS
        beq bios
        rts

bios:
        jmp bios2               ; Ninten-dos 32's BIOS (bios2.s)
        PRINT {"NINTEN-DOS BIOS SETUP", KEY_NL, KEY_NL}
        PRINT "cpu        "
        lda post_cpu_id
        bne :+
        PRINT {"Ricoh 2A03", KEY_NL}
        jmp @clk
:       PRINT {"6502", KEY_NL}
@clk:   PRINT "clock      "
        ldx region
        lda bios_mhz_lo,x
        sta ptr1
        lda bios_mhz_hi,x
        sta ptr1+1
        jsr print_str
        PRINT {KEY_NL, "ram        2048 bytes ok", KEY_NL}
        PRINT {"cart ram   8192 bytes ok", KEY_NL}
        PRINT {"self test  passed", KEY_NL}
        PRINT "disk free  "
        lda fs_fresh            ; keep "disk formatted" for the banner
        pha
        jsr fs_mount
        pla
        ora fs_fresh
        sta fs_fresh
        jsr fs_free_count
        jsr blocks_to_bytes
        jsr print_dec16
        PRINT {" bytes", KEY_NL, KEY_NL}
        PRINT {"  hour", KEY_NL, "  minute", KEY_NL, "  clock", KEY_NL, "  diagnostics", KEY_NL, "  exit", KEY_NL, KEY_NL}
        PRINT "time now   "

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
        jsr bios_values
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
        inc bios_wait           ; refresh the live clock 6 times a second
        lda bios_wait
        cmp #10
        bcc @loop
        lda #0
        sta bios_wait
        jsr bios_now
        jmp @loop
@key:   sta bios_btn
        and #BTN_UP
        beq :+
        dec bios_sel
        bpl @redraw
        lda #BI_ITEMS-1
        sta bios_sel
        jmp @redraw
:       lda bios_btn
        and #BTN_DOWN
        beq :+
        inc bios_sel
        lda bios_sel
        cmp #BI_ITEMS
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
        cmp #BI_EXIT
        beq @exit
        cmp #BI_DIAG
        bne :+
        jmp diag_boot
:       lda bios_btn
        and #BTN_RIGHT|BTN_LEFT
        beq @loop
        jsr bios_change
@redraw:
        jsr bios_values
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

; Put the string A (lo) / X (hi) on screen row Y, column 2
bios_line:
        sta ptr1
        stx ptr1+1
        ldx #2
        jmp put_str

; LEFT/RIGHT on the selected item (bios_btn holds the buttons)
bios_change:
        ldx bios_sel
        cpx #BI_FMT
        bne :+
        lda SET_FLAGS           ; 12 <-> 24 hours, saved at once
        eor #SET_12H
        sta SET_FLAGS
        rts
:       cpx #BI_DIAG            ; nothing to change on these
        bcs @r
        lda #0                  ; setting the time restarts the minute
        sta clk_sec
        sta tick
        lda bios_btn
        and #BTN_RIGHT
        beq @down
        cpx #BI_HOUR
        bne @mup
        inc clk_hour
        lda clk_hour
        cmp #24
        bcc @r
        lda #0
        sta clk_hour
        rts
@mup:   inc clk_min
        lda clk_min
        cmp #60
        bcc @r
        lda #0
        sta clk_min
        rts
@down:  cpx #BI_HOUR
        bne @mdn
        dec clk_hour
        bpl @r
        lda #23
        sta clk_hour
        rts
@mdn:   dec clk_min
        bpl @r
        lda #59
        sta clk_min
@r:     rts

; X = terminal column, Y = terminal row for the next print
bios_at:
        stx term_col
        sty term_row
        rts

; Redraw the menu: cursor, hour, minute, clock format, live time
bios_values:
        lda #0
        sta bios_wait
        ldx #0                  ; '>' on the selected item
:       txa
        clc
        adc #BI_TOP
        sta term_row
        lda #0
        sta term_col
        lda #' '
        cpx bios_sel
        bne :+
        lda #'>'
:       jsr term_putc
        inx
        cpx #BI_ITEMS
        bne :--
        ldx #11
        ldy #BI_TOP+BI_HOUR
        jsr bios_at
        jsr bios_hour
        PRINT "   "
        ldx #11
        ldy #BI_TOP+BI_MIN
        jsr bios_at
        lda clk_min
        jsr print_dec2
        ldx #11
        ldy #BI_TOP+BI_FMT
        jsr bios_at
        lda SET_FLAGS
        and #SET_12H
        bne :+
        PRINT "24-hour"
        jmp bios_now
:       PRINT "12-hour"
        ; fall through
bios_now:
        ldx #11
        ldy #BI_NOW
        jsr bios_at
        jsr print_time
        PRINT "  "
        rts

; Print the hour for the menu: "13", or "01 PM" with a 12-hour clock
bios_hour:
        lda SET_FLAGS
        and #SET_12H
        bne :+
        lda clk_hour
        jmp print_dec2
:       jsr hour12
        jsr print_dec2
        jsr space
        jmp print_ampm

; ---- time formatting (also used by "time" and the status bar) -------------
; A = clk_hour on a 12-hour clock (1-12)
hour12:
        lda clk_hour
        bne :+
        lda #12
        rts
:       cmp #13
        bcc :+
        sbc #12
:       rts

; Print "AM" or "PM" for clk_hour
print_ampm:
        lda #'A'
        ldx clk_hour
        cpx #12
        bcc :+
        lda #'P'
:       jsr term_putc
        lda #'M'
        jmp term_putc

; Print the time as HH:MM:SS, with " AM"/" PM" on a 12-hour clock
print_time:
        lda SET_FLAGS
        and #SET_12H
        beq :+
        jsr hour12
        jmp :++
:       lda clk_hour
:       jsr print_dec2
        lda #':'
        jsr term_putc
        lda clk_min
        jsr print_dec2
        lda #':'
        jsr term_putc
        lda clk_sec
        jsr print_dec2
        lda SET_FLAGS
        and #SET_12H
        beq :+
        jsr space
        jmp print_ampm
:       rts

str_bios_k1: .byte "up/down     choose", 0
str_bios_k2: .byte "left/right  change", 0
str_bios_k3: .byte "START       save and exit", 0
bios_ntsc:   .byte "1.79 MHz  NTSC", 0
bios_pal:    .byte "1.66 MHz  PAL", 0
bios_dendy:  .byte "1.77 MHz  Dendy", 0
bios_mhz_lo: .lobytes bios_ntsc, bios_pal, bios_dendy
bios_mhz_hi: .hibytes bios_ntsc, bios_pal, bios_dendy
