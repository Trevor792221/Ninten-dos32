; ---------------------------------------------------------------------------
; NES-Diag, the hardware diagnostic ROM (Trevor792221/NES-Diag), carried in
; PRG banks 0-2 and started by the "diag" command or from the BIOS setup.
;
; NES-Diag is an NROM-256 image: 32 KB of PRG at $8000-$FFFF and 8 KB of
; CHR-ROM.  diag_boot copies its CHR into CHR-RAM, then puts the MMC1 in
; 32 KB mode with banks 0-1 mapped, which to NES-Diag looks like its own
; cartridge, and jumps to its reset handler.  NES-Diag never writes to
; $6000-$7FFF, and WRAM is switched off as well where the MMC1 allows it, so
; the disk is safe.  (SNROM's other WRAM switch, CHR bank bit 4, is left
; alone: some emulators map CHR-RAM out of range when it is set.)  Pressing RESET comes back to NESOS
; through the reset stub in bank 1 (kernel.s), with the files kept.
; ---------------------------------------------------------------------------
        .include "diag.inc"

.segment "DIAG_LO"
        .incbin "diag/nesdiag.nes", 16, $4000
.segment "DIAG_HI"
        .incbin "diag/nesdiag.nes", 16 + $4000, $3FE0
.segment "DIAG_CHR"
diag_chr:
        .incbin "diag/nesdiag.nes", 16 + $8000, $2000

.segment "CODE"

; Restart into NES-Diag.  Never returns.
diag_boot:
        sei
        lda #0
        sta PPUCTRL             ; NMI off: no more task switches
        sta PPUMASK             ; rendering off
        sta APUSTATUS           ; silence
        lda #$80                ; empty the MMC1 shift register
        sta MMC1_CTRL
        lda #DIAG_CHR_BANK      ; NES-Diag's CHR at $8000
        MMC1_WRITE MMC1_PRG

        bit PPUSTATUS           ; copy it to CHR-RAM
        lda #0
        sta PPUADDR
        sta PPUADDR
        sta ptr0
        lda #>diag_chr
        sta ptr0+1
        ldx #$20
        ldy #0
:       lda (ptr0),y
        sta PPUDATA
        iny
        bne :-
        inc ptr0+1
        dex
        bne :-

        lda #$10                ; banks 0-1; bit 4: WRAM off (MMC1B)
        MMC1_WRITE MMC1_PRG

        ldx #diag_jump_end - diag_jump - 1
:       lda diag_jump,x         ; the last write swaps out all of the ROM,
        sta FILEBUF,x           ; so it is done from RAM
        dex
        bpl :-
        jmp FILEBUF

diag_jump:
        lda #$02                ; vertical mirroring, 32 KB PRG, 8 KB CHR
        MMC1_WRITE MMC1_CTRL
        jmp DIAG_RESET
diag_jump_end:
