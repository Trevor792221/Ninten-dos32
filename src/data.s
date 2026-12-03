; ---------------------------------------------------------------------------
; Read-only data
; ---------------------------------------------------------------------------
.segment "FONT"
font_chr:
        .incbin "build/font.chr"        ; 4 KB pattern table (copied twice)

.segment "RODATA"

; Shadow-row address of each of the 30 nametable rows
row_lo:
        .repeat 30, r
        .byte <(SCREEN + r * 32)
        .endrepeat
row_hi:
        .repeat 30, r
        .byte >(SCREEN + r * 32)
        .endrepeat

; Attribute table: status bar rows 0-1 use palette 1, keyboard rows 24-29
; use palette 2, everything else palette 0.
attr_table:
        .res 8, $05
        .res 40, $00
        .res 8, $AA
        .res 8, $0A

; Themes: 5 x 32-byte palettes.  Byte 16 must equal byte 0 ($3F10 mirrors
; the universal background colour).
;        BG0: text       BG1: status bar  BG2: keyboard    BG3
;        SP0: key hilite SP1: cursor      SP2: ball        SP3
themes:
        ; 0: black and white
        .byte $0F,$30,$10,$20, $0F,$0F,$10,$30, $0F,$30,$10,$20, $0F,$10,$00,$30
        .byte $0F,$00,$0F,$0F, $0F,$30,$0F,$0F, $0F,$30,$0F,$0F, $0F,$30,$0F,$0F
        ; 1: phosphor green
        .byte $0F,$2A,$1A,$3A, $0F,$0F,$1A,$2A, $0F,$3A,$1A,$2A, $0F,$10,$00,$30
        .byte $0F,$1A,$0F,$0F, $0F,$3A,$0F,$0F, $0F,$28,$0F,$0F, $0F,$30,$0F,$0F
        ; 2: classic white on black, blue bar
        .byte $0F,$30,$10,$21, $0F,$30,$10,$12, $0F,$30,$21,$10, $0F,$10,$00,$30
        .byte $0F,$12,$0F,$0F, $0F,$30,$0F,$0F, $0F,$16,$0F,$0F, $0F,$30,$0F,$0F
        ; 3: amber
        .byte $0F,$27,$17,$37, $0F,$0F,$17,$27, $0F,$37,$17,$27, $0F,$10,$00,$30
        .byte $0F,$17,$0F,$0F, $0F,$37,$0F,$0F, $0F,$2A,$0F,$0F, $0F,$30,$0F,$0F
        ; 4: ocean blue
        .byte $01,$30,$21,$31, $01,$30,$21,$11, $01,$31,$21,$11, $01,$10,$00,$30
        .byte $01,$11,$01,$01, $01,$31,$01,$01, $01,$27,$01,$01, $01,$30,$01,$01

; Family BASIC keyboard: ASCII for matrix index (row*8 + column*4 + bit),
; bit 0..3 = $4017 D1..D4.  0 = key produces no character.
; Matrix order:
;   row 0: F8 Return [ ] Kana RShift Yen Stop
;   row 1: F7 @ : ; _ / - ^
;   row 2: F6 o l k . , p 0
;   row 3: F5 i u j m n 9 8
;   row 4: F4 y g h b v 7 6
;   row 5: F3 t r d f c 5 4
;   row 6: F2 w s a x z e 3
;   row 7: F1 Esc q Ctrl LShift Grph 1 2
;   row 8: ClrHome Up Right Left Down Space Del Ins
kbd_map:
        .byte 0, KEY_ENTER, $5B, $5D, 0, 0, $5C, 0
        .byte 0, $40, $3A, $3B, $5F, $2F, $2D, $5E
        .byte 0, $6F, $6C, $6B, $2E, $2C, $70, $30
        .byte 0, $69, $75, $6A, $6D, $6E, $39, $38
        .byte 0, $79, $67, $68, $62, $76, $37, $36
        .byte 0, $74, $72, $64, $66, $63, $35, $34
        .byte 0, $77, $73, $61, $78, $7A, $65, $33
        .byte 0, 0, $71, 0, 0, 0, $31, $32
        .byte 0, 0, 0, 0, 0, ' ', KEY_BS, 0
kbd_map_shift:
        .byte 0, KEY_ENTER, $7B, $7D, 0, 0, $7C, 0
        .byte 0, $60, $2A, $2B, $5F, $3F, $3D, $7E
        .byte 0, $4F, $4C, $4B, $3E, $3C, $50, $30
        .byte 0, $49, $55, $4A, $4D, $4E, $29, $28
        .byte 0, $59, $47, $48, $42, $56, $27, $26
        .byte 0, $54, $52, $44, $46, $43, $25, $24
        .byte 0, $57, $53, $41, $58, $5A, $45, $23
        .byte 0, 0, $51, 0, 0, 0, $21, $22
        .byte 0, 0, 0, 0, 0, ' ', KEY_BS, 0

; On-screen keyboard (4 rows x 14 keys)
kb_rowbase:
        .byte 0, 14, 28, 42
kb_lower:
        .byte "1234567890-=/", KEY_BS
        .byte "qwertyuiop[];'"
        .byte "asdfghjkl,.?!", KEY_ENTER
        .byte KEY_SHIFT, "zxcvbnm<>*+_", ' '
kb_upper:
        .byte "!@#$%^&*()_+", $5C, KEY_BS
        .byte "QWERTYUIOP{}:", $22
        .byte "ASDFGHJKL`~|!", KEY_ENTER
        .byte KEY_SHIFT, "ZXCVBNM<>*+_", ' '

str_title:  .byte "NINTEN-DOS", 0
str_tasks:  .byte "TASKS:", 0
str_hint:   .byte "A:key B:del START:ret SEL:aA", 0

str_help:
        .byte "files: ls new edit cat echo", KEY_NL
        .byte "       cp mv rm wc grep df", KEY_NL
        .byte "       format", KEY_NL
        .byte "tasks: ps run kill sh wait", KEY_NL
        .byte "math:  calc hex dec rand", KEY_NL
        .byte "misc:  time up mem poke guess", KEY_NL
        .byte "       theme snd ver cls", KEY_NL
        .byte "       reboot diag", KEY_NL
        .byte "basic: basic [FILE]", KEY_NL
        .byte "tape:  tsave tload", KEY_NL
        .byte "! repeats the last command", KEY_NL
        .byte "help CMD explains a command", KEY_NL
        .byte 0
str_autorun:
        .byte "autorun"


region_lo:  .lobytes str_ntsc, str_pal, str_dendy
region_hi:  .hibytes str_ntsc, str_pal, str_dendy
str_post_fail: .byte "POWER-ON SELF TEST FAILED", 0
str_post_ram:  .byte "internal RAM error at $", 0
str_post_wram: .byte "cartridge WRAM error at $", 0
str_post_cpu:  .byte "CPU error in test ", 0
str_post_halt: .byte "system halted", 0
post_hex:      .byte "0123456789ABCDEF"
str_2a03:      .byte "2A03", 0
str_6502:      .byte "6502", 0
cpu_lo:        .lobytes str_2a03, str_6502
cpu_hi:        .hibytes str_2a03, str_6502

str_ntsc:   .byte "NTSC 60Hz", 0
str_pal:    .byte "PAL 50Hz", 0
str_dendy:  .byte "Dendy 50Hz", 0

pow10_lo:   .byte <10000, <1000, <100, <10
pow10_hi:   .byte >10000, >1000, >100, >10

; ---- tasks and programs ----
name_idle:  .byte "idle", 0
name_shell: .byte "shell", 0
name_clock: .byte "clock", 0
name_count: .byte "count", 0
str_spin:   .byte "spin", 0
str_cnt:    .byte "n=", 0
str_tune:   .byte "tune", 0
str_ball:   .byte "ball", 0

prog_names:
        .byte "spin", 0, 0, 0, 0
        .byte "count", 0, 0, 0
        .byte "tune", 0, 0, 0, 0
        .byte "ball", 0, 0, 0, 0
        .byte 0
prog_lo:      .lobytes spin_task, count_task, tune_task, ball_task
prog_hi:      .hibytes spin_task, count_task, tune_task, ball_task
prog_name_lo: .lobytes str_spin, name_count, str_tune, str_ball
prog_name_hi: .hibytes str_spin, name_count, str_tune, str_ball

widget_cols:
        .byte 1, 11, 21
spin_chars:
        .byte "|/-", $5C

; Pulse periods (NTSC tuning): rest, C4 D4 E4 F4 G4 A4 B4 C5
note_lo:    .byte $00, <$1AB, <$17C, <$152, <$13F, <$11C, <$0FD, <$0E2, <$0D5
note_hi:    .byte $00, >$1AB, >$17C, >$152, >$13F, >$11C, >$0FD, >$0E2, >$0D5
note_name:  .byte "-CDEFGABC"

; "Ode to Joy" (note index, length in frames), $FF ends
tune_notes:
        .byte 3,3,4,5, 5,4,3,2, 1,1,2,3, 3,2,2
        .byte 3,3,4,5, 5,4,3,2, 1,1,2,3, 2,1,1, 0
        .byte $FF
tune_lens:
        .byte 16,16,16,16, 16,16,16,16, 16,16,16,16, 24,8,32
        .byte 16,16,16,16, 16,16,16,16, 16,16,16,16, 24,8,32, 32
