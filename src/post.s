; ---------------------------------------------------------------------------
; Power-on self test (POST): RAM and CPU checks run by the reset handler.
;
;   1. Internal RAM ($0000-$07FF) -- POST_INTERNAL_RAM, before anything has
;      been stored in RAM.  It uses registers only (no stack, no zero page)
;      and is destructive: the reset handler clears RAM straight after.
;   2. Cartridge WRAM ($6000-$7FFF) -- post_wram.  Non-destructive: every
;      byte is saved in a register, tested and put back, so the filesystem
;      in battery-backed WRAM survives.
;   3. CPU -- post_cpu runs the ALU, flags, shifts, compares, addressing
;      modes and the stack against known results.  It also tells a Ricoh
;      2A03 (no decimal mode) from a stock 6502.
;
; Any failure jumps to post_halt with Y = fault code:
;   $00-$07  internal RAM page      $60-$7F  WRAM page
;   $C1-$CF  CPU test number ($C0 + n)
; post_halt draws an error screen straight to the PPU, again using
; registers only because RAM can't be trusted, and stops.
; ---------------------------------------------------------------------------
.macpack longbranch

; Internal RAM: walking $55/$AA in every byte, then a unique value per byte
; (address-line check: catches pages or bytes that alias each other).
.macro POST_INTERNAL_RAM
        .local pat, uniq, verify
        ldx #$00
pat:
        .repeat 8, p
        lda #$55
        sta p * $100,x
        cmp p * $100,x
        beq :+
        ldy #p
        jmp post_halt
:       lda #$AA
        sta p * $100,x
        cmp p * $100,x
        beq :+
        ldy #p
        jmp post_halt
:
        .endrepeat
        inx
        jne pat

uniq:
        .repeat 8, p
        txa
        eor #<(p * $29 + $5B)
        sta p * $100,x
        .endrepeat
        inx
        bne uniq

verify:
        .repeat 8, p
        txa
        eor #<(p * $29 + $5B)
        cmp p * $100,x
        beq :+
        ldy #p
        jmp post_halt
:
        .endrepeat
        inx
        jne verify
.endmacro

.segment "CODE"

; ---- WRAM ------------------------------------------------------------------
; Needs the MMC1 set up with WRAM enabled.  Clobbers A, X, Y, ptr0.
post_wram:
        lda #<$6000
        sta ptr0
        lda #>$6000
        sta ptr0+1
        ldy #0
@l:     lda (ptr0),y
        tax                     ; keep the original byte
        lda #$55
        sta (ptr0),y
        cmp (ptr0),y
        bne @bad
        lda #$AA
        sta (ptr0),y
        cmp (ptr0),y
        bne @bad
        txa
        sta (ptr0),y
        iny
        bne @l
        inc ptr0+1
        lda ptr0+1
        cmp #$80
        bne @l
        rts
@bad:   txa
        sta (ptr0),y
        ldy ptr0+1
        jmp post_halt

; ---- CPU -------------------------------------------------------------------
; A must equal result and N V Z C must equal flags.
.macro CHECK result, flags
        php
        cmp #result
        jne post_halt
        pla
        and #$C3
        cmp #flags
        jne post_halt
        clc                     ; the compare above set C
.endmacro

; N V Z C must equal flags.
.macro CHECKF flags
        php
        pla
        and #$C3
        cmp #flags
        jne post_halt
        clc                     ; the compare above set C
.endmacro

FL_N = $80
FL_V = $40
FL_Z = $02
FL_C = $01

; Y holds the number of the test being run, so a failure lands in
; post_halt with the right code.  Sets post_cpu: 0 = 2A03, 1 = 6502.
; Clobbers A, X, Y, ptr1, tmp1, tmp2.
post_cpu:
        ldy #$C1                ; 1: loads set N and Z
        clc                     ; C and V start clear
        clv
        lda #$00
        CHECK $00, FL_Z
        lda #$80
        CHECK $80, FL_N
        lda #$7F
        CHECK $7F, 0

        iny                     ; 2: ADC carry and overflow
        clc
        lda #$7F
        adc #$01
        CHECK $80, FL_N | FL_V
        sec
        lda #$FF
        adc #$00
        CHECK $00, FL_Z | FL_C
        clc
        lda #$50
        adc #$D0
        CHECK $20, FL_C

        iny                     ; 3: SBC borrow and overflow
        sec
        lda #$80
        sbc #$01
        CHECK $7F, FL_V | FL_C
        sec
        lda #$00
        sbc #$01
        CHECK $FF, FL_N
        clc
        lda #$05
        sbc #$03
        CHECK $01, FL_C

        iny                     ; 4: shifts and rotates
        clc
        lda #$81
        asl a
        CHECK $02, FL_C
        sec
        lda #$02
        ror a
        CHECK $81, FL_N
        clc
        lda #$01
        lsr a
        CHECK $00, FL_Z | FL_C
        sec
        lda #$80
        rol a
        CHECK $01, FL_C

        iny                     ; 5: logic and BIT
        clc
        clv
        lda #$F0
        and #$3C
        CHECK $30, 0
        lda #$F0
        ora #$0F
        CHECK $FF, FL_N
        lda #$AA
        eor #$AA
        CHECK $00, FL_Z
        lda #$C0
        sta tmp1
        lda #$3F
        bit tmp1
        CHECK $3F, FL_N | FL_V | FL_Z

        iny                     ; 6: compares
        clc
        clv
        lda #$40
        cmp #$40
        CHECK $40, FL_Z | FL_C
        lda #$40
        cmp #$41
        CHECK $40, FL_N
        ldx #$10
        cpx #$0F
        CHECKF FL_C
        ldx #$10
        cpx #$11
        CHECKF FL_N

        iny                     ; 7: increment and decrement
        clc
        clv
        ldx #$FF
        inx
        CHECKF FL_Z
        txa
        CHECK $00, FL_Z
        ldx #$00
        dex
        CHECKF FL_N
        txa
        CHECK $FF, FL_N
        lda #$FF
        sta tmp1
        inc tmp1
        CHECKF FL_Z
        dec tmp1
        CHECKF FL_N
        lda tmp1
        CHECK $FF, FL_N

        iny                     ; 8: addressing modes
        clc
        clv
        sty tmp2
        lda #$5A
        sta tmp1
        ldx #tmp1 + 1
        lda $FF,x               ; zero page,x wraps within page 0
        CHECK $5A, 0
        lda #<post_tab
        sta ptr1
        lda #>post_tab
        sta ptr1+1
        ldy #3
        lda (ptr1),y            ; (zp),y
        CHECK $33, 0
        ldx #ptr1
        lda (0,x)               ; (zp,x)
        CHECK $00, FL_Z
        ldx #$F4
        lda post_tab - $F0,x    ; absolute,x across a page
        CHECK $44, 0
        ldy #5
        lda post_tab,y          ; absolute,y
        CHECK $D5, FL_N
        ldy tmp2

        iny                     ; 9: stack and subroutines
        clc
        clv
        tsx
        stx tmp1
        lda #$A5
        pha
        lda #$00
        pla
        CHECK $A5, FL_N
        jsr post_sub
        CHECK $3C, 0
        lda #$C3
        pha
        plp
        CHECKF $C3
        tsx
        cpx tmp1
        jne post_halt

        sed                     ; 2A03: the D flag has no effect
        clc
        lda #$09
        adc #$01
        cld
        ldx #0
        cmp #$10
        bne :+
        inx                     ; BCD result: a 6502 with decimal mode
:       stx post_cpu_id
        rts

post_sub:
        lda #$3C
        rts

post_tab:
        .byte $00, $11, $22, $33, $44, $D5

; ---- failure screen --------------------------------------------------------
.macro HALT_PUTS row, col, str
        .local l, d
        lda #>($2000 + row * 32 + col)
        sta PPUADDR
        lda #<($2000 + row * 32 + col)
        sta PPUADDR
        ldx #0
l:      lda str,x
        beq d
        sta PPUDATA
        inx
        bne l
d:
.endmacro

; Print Y as two hex digits at the PPU address.  Clobbers A, X.
.macro HALT_HEX
        tya
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda post_hex,x
        sta PPUDATA
        tya
        and #$0F
        tax
        lda post_hex,x
        sta PPUDATA
.endmacro

; Y = fault code.  Registers only: no stack, no RAM.
post_halt:
        lda #$00
        sta PPUCTRL
        sta PPUMASK
        bit PPUSTATUS
:       bit PPUSTATUS           ; make sure the PPU has warmed up
        bpl :-

        lda #$00                ; font into pattern table 0
        sta PPUADDR
        sta PPUADDR
        .repeat 16, i
        ldx #0
:       lda font_chr + i * 256,x
        sta PPUDATA
        inx
        bne :-
        .endrepeat

        lda #$20                ; blank nametable 0 and its attributes
        sta PPUADDR
        lda #$00
        sta PPUADDR
        lda #' '
        .repeat 4
        ldx #0
:       sta PPUDATA
        inx
        bne :-
        .endrepeat
        lda #$23
        sta PPUADDR
        lda #$C0
        sta PPUADDR
        lda #$00
        ldx #64
:       sta PPUDATA
        dex
        bne :-

        lda #$3F                ; white on black
        sta PPUADDR
        lda #$00
        sta PPUADDR
        lda #$0F
        sta PPUDATA
        lda #$30
        sta PPUDATA

        HALT_PUTS 9, 3, str_post_fail
        cpy #$C0
        bcs halt_cpu
        cpy #$60
        bcs halt_wram
        HALT_PUTS 12, 3, str_post_ram
        jmp halt_addr
halt_wram:  HALT_PUTS 12, 3, str_post_wram
halt_addr:  HALT_HEX
        lda #'0'
        sta PPUDATA
        sta PPUDATA
        jmp halt_tail
halt_cpu:   HALT_PUTS 12, 3, str_post_cpu
        tya
        and #$3F
        tay
        HALT_HEX
halt_tail:  HALT_PUTS 15, 3, str_post_halt

        bit PPUSTATUS
:       bit PPUSTATUS
        bpl :-
        lda #$00
        sta PPUSCROLL
        sta PPUSCROLL
        sta PPUCTRL
        lda #$0A                ; background only
        sta PPUMASK
post_stop:
        jmp post_stop
