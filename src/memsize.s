; ---------------------------------------------------------------------------
; How much RAM there really is, found at power-on (reset, after post_wram).
;
; A stock NES has 2 KB of internal RAM, repeated four times in $0000-$1FFF
; (the chip has no A11 or A12).  An expanded console can have 8 KB there
; (a 6264 with A11 and A12 wired), and the cartridge has 8 KB at $6000-$7FFF.
; Writing to the same place in each 2 KB part tells them apart: four parts
; are written last-first, and each that still holds its own value is real
; RAM, not the part below it again.  So internal RAM is 2, 4 or 8 KB
; (ram_kb), whatever is real from $0000 up.  Internal RAM past 2 KB then
; gets the same tests as the first 2 KB had: $55 and $AA in every byte, then
; a value of its own in every byte (two addresses on one byte show up).
; Ninten-dos 32 uses only the first 2 KB itself.
;
; Cartridge RAM must be all 8 KB: the disk, the programs and the nesp32 link
; fill it.  Less (a 2 KB chip repeated, say) stops the console at the first
; part that isn't its own, as "cartridge WRAM error at $6800".  Its probes
; put every byte back: the battery-backed disk is untouched.
; ---------------------------------------------------------------------------
.segment "SHELL2"

PROBE_RAM = $3F                 ; the byte probed in each internal 2 KB part

; reset's "jsr post_wram" (a same-size patch) comes here
post_mem:
        jsr post_wram
        ; cartridge RAM: 4 parts of 2 KB, put back after
        ldx #3
:       lda wram_part_hi,x      ; keep what each part's first byte holds
        sta ptr0+1
        ldy #0
        sty ptr0
        lda (ptr0),y
        sta FILEBUF,x
        dex
        bpl :-
        jsr wram_mark
        jsr wram_count
        pha
        ldx #0                  ; back as they were (last-first, so a part
:       lda wram_part_hi,x      ; that is another's again ends up right)
        sta ptr0+1
        lda FILEBUF,x
        ldy #0
        sta (ptr0),y
        inx
        cpx #4
        bne :-
        pla
        cmp #4
        beq :+
        tax                     ; not its own: "error at $6800" (or $7000..)
        ldy wram_part_hi,x
        jmp post_halt
:       lda #8
        sta wram_kb

        ; internal RAM: 2, 4 or 8 KB (the probes only ever land on $3F)
        ldx #3
:       lda ram_part_hi,x
        sta ptr0+1
        lda #PROBE_RAM
        sta ptr0
        txa
        ora #$C0
        ldy #0
        sta (ptr0),y
        dex
        bpl :-
        ldx #0
:       lda ram_part_hi,x
        sta ptr0+1
        txa
        ora #$C0
        ldy #0
        cmp (ptr0),y
        bne :+
        inx
        cpx #4
        bne :-
:       txa                     ; 1, 2 or 4 parts of its own
        cmp #3                  ; (3 is 2 again: 6 KB can't be wired)
        bne :+
        lda #2
:       asl a
        sta ram_kb
        lda #0
        sta PROBE_RAM
        lda ram_kb
        cmp #4
        bcs ram_more
        rts

; Internal RAM past $07FF, as POST_INTERNAL_RAM tests the first 2 KB
ram_more:
        asl a                   ; KB * 4 = the first page past it
        asl a
        sta local0
        lda #$55
        jsr ram_fill_check
        lda #$AA
        jsr ram_fill_check
        lda #0                  ; a value of its own in every byte...
        jsr ram_start
:       jsr ram_value
        sta (ptr0),y
        jsr ram_next
        bne :-
        lda #0                  ; ...still there once all are written
        jsr ram_start
:       jsr ram_value
        cmp (ptr0),y
        bne ram_bad
        jsr ram_next
        bne :-
        rts

; Every byte past $07FF to A, checked as it's written
ram_fill_check:
        sta local1
        jsr ram_start
:       lda local1
        sta (ptr0),y
        cmp (ptr0),y
        bne ram_bad
        jsr ram_next
        bne :-
        rts

ram_bad:
        ldy ptr0+1              ; "internal RAM error at $0800" and so on
        jmp post_halt

; ptr0 = $0800, Y = 0
ram_start:
        ldy #0
        sty ptr0
        lda #$08
        sta ptr0+1
        rts

; The byte's own value: its address's low byte, its page mixed in
ram_value:
        lda ptr0+1
        asl a
        adc ptr0+1
        eor ptr0
        eor #$5B
        rts

; The next byte; Z set past the last
ram_next:
        inc ptr0
        bne :+
        inc ptr0+1
:       lda ptr0+1
        cmp local0
        rts

; Each cartridge 2 KB part's first byte to $C0+its number, the last first
wram_mark:
        ldx #3
:       lda wram_part_hi,x
        sta ptr0+1
        txa
        ora #$C0
        ldy #0
        sty ptr0
        sta (ptr0),y
        dex
        bpl :-
        rts

; How many parts, from the first, still hold their own value -> A
wram_count:
        ldx #0
:       lda wram_part_hi,x
        sta ptr0+1
        txa
        ora #$C0
        ldy #0
        cmp (ptr0),y
        bne :+
        inx
        cpx #4
        bne :-
:       txa
        rts

ram_part_hi:  .byte $00, $08, $10, $18
wram_part_hi: .byte $60, $68, $70, $78

; ---- what the boot log and the BIOS show -----------------------------------
; boot.s's boot_ram and boot_wram jump here (same-size patches)
boot_ram2:
        lda ram_kb
        bne boot_kb
boot_wram2:
        lda wram_kb
boot_kb:
        jsr print_dec8
        PRINT "K ok"
        rts

; The shell's first line: " RAM 10K", the RAM found (internal + cartridge)
shell_ram:
        PRINT " RAM "
        lda ram_kb
        clc
        adc wram_kb
        jsr print_dec8
        PRINT {"K", KEY_NL}
        rts

; bios2.s: "ram           2048 bytes ok" and "cart ram      8192 bytes ok"
bios_mem:
        PRINT {KEY_NL, "ram           "}
        lda ram_kb
        jsr bios_bytes
        PRINT "cart ram      "
        lda wram_kb
bios_bytes:
        asl a                   ; KB * 1024
        asl a
        sta num+1
        lda #0
        sta num
        jsr print_dec16
        PRINT {" bytes ok", KEY_NL}
        rts

.segment "BSS2"
ram_kb:  .res 1                 ; internal RAM: 2, 4 or 8 (KB)
wram_kb: .res 1                 ; cartridge RAM: 8
