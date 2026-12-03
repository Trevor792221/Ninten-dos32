; ---------------------------------------------------------------------------
; Famicom Data Recorder (HVC-008) driver, through the Family BASIC keyboard's
; tape jacks (see the nesdev wiki, "Family BASIC Data Recorder"):
;
;   $4016 write: bit 0 = signal to the recorder
;                bit 2 = 1 to read the recorder back (0 forces bit 1 to 0)
;   $4016 read:  bit 1 = signal from the recorder
;
; On the way back the recorder's signal is filtered (high-passed at 800 Hz)
; before it is turned into a 1-bit level, so its edges can move about.
;
; Bits are whole square-wave cycles:
;
;   0 = ~0.5 ms cycle (2 kHz)      1 = ~1 ms cycle (1 kHz)
;
; The reader times half cycles and adds the two halves of each bit, so the
; recorder may invert the signal or stretch one half.  Bits are aligned by
; the sync cycle, whose halves are three times a 0's: the first pair of
; halves adding up to more than 2.25 leader cycles.  Wherever the playback
; filter moves the edges, no misaligned pair gets that long first.  The
; thresholds are scaled from the leader as it plays, so they follow the
; tape speed.
;
; A block on tape:
;
;   leader  3000 x 0, then a sync cycle (~1.5 ms, 667 Hz) and a guard 0
;   header  "NT", name[8], size lo, size hi, sum of the previous 12 bytes
;   gap     600 x 0, sync cycle, guard 0  (time to show "loading NAME")
;   data    size bytes, then a Fletcher sum: lo = sum of bytes,
;           hi = sum of the running lo values
;   trailer 100 x 0
;
; Bytes go most significant bit first.  The timing is done by counting CPU
; cycles, so NMI (and with it the scheduler, the screen updates and the
; clock) is off during a transfer.  Speed may vary by well over 10% between
; saving and loading, so tapes move between NTSC, PAL and Dendy consoles.
; ---------------------------------------------------------------------------
.segment "CODE"

T_H0      = 85                  ; half-cycle delay loops: 5 cycles each
T_H1      = 175
T_HMIN    = 6                   ; tape_half counts (16 cycles each): a
                                ; short half is ~28, a long one ~56
T_PMIN    = 30                  ; a leader cycle as tape_sync measures it
T_PMAX    = 75                  ; (~46), allowing for tape speed
T_KS      = 10                  ; counts a pair loses to the work between
T_KD      = 4                   ; measurements: in tape_sync, in tape_get
                                ; (measured in tests/tape_test.py)
T_LEADER  = 3000
T_GAP     = 600
T_TRAILER = 100
T_SYNC    = 32                  ; zeros needed before a sync 1

; tape_read_* error codes in A
T_CANCEL  = 1
T_ERROR   = 2
T_CHECK   = 3

; ---- writing ---------------------------------------------------------------
; Write one bit: C = bit.  Preserves X and C.
tape_bit:
        lda #$05                ; bit 0 high (bit 2 stays set)
        sta JOY1
        jsr @half
        lda #$04
        sta JOY1
@half:  ldy #T_H0
        bcc @d
        ldy #T_H1
@d:     dey
        bne @d
        rts

; Write a sync cycle, two halves of three short halves each, and a guard 0
; for the slow cycle's edges to settle into (the reader skips it)
tape_sync_bit:
        jsr @sync
        clc
        jmp tape_bit
@sync:  lda #$05
        sta JOY1
        jsr @half
        lda #$04
        sta JOY1
@half:  ldy #T_H1
:       dey
        bne :-
        ldy #T_H0
:       dey
        bne :-
        rts

; Write the byte in A
tape_byte:
        sta tbyte
        ldx #8
@l:     asl tbyte
        jsr tape_bit
        dex
        bne @l
        rts

; Write tcnt zero bits
tape_zeros:
@l:     clc
        jsr tape_bit
        lda tcnt
        bne :+
        dec tcnt+1
:       dec tcnt
        lda tcnt
        ora tcnt+1
        bne @l
        rts

.macro T_ZEROS n
        lda #<n
        sta tcnt
        lda #>n
        sta tcnt+1
        jsr tape_zeros
.endmacro

; Write FILEBUF (fsize bytes) as a block named wordbuf.
tape_write:
        lda #'N'                ; header
        sta thdr
        lda #'T'
        sta thdr+1
        ldx #7
@nm:    lda wordbuf,x
        sta thdr+2,x
        dex
        bpl @nm
        lda fsize
        sta thdr+10
        lda fsize+1
        sta thdr+11
        lda #0
        ldx #11
        clc
@hs:    adc thdr,x
        dex
        bpl @hs
        sta thdr+12

        T_ZEROS T_LEADER
        jsr tape_sync_bit
        ldx #0
@hdr:   lda thdr,x
        stx tptr
        jsr tape_byte
        ldx tptr
        inx
        cpx #13
        bne @hdr

        T_ZEROS T_GAP
        jsr tape_sync_bit
        lda #<FILEBUF
        sta tptr
        lda #>FILEBUF
        sta tptr+1
        lda fsize
        sta tcnt
        lda fsize+1
        sta tcnt+1
        lda #0
        sta tsum
        sta tsum+1
@data:  lda tcnt
        ora tcnt+1
        beq @sum
        ldy #0
        lda (tptr),y
        jsr tape_sum
        jsr tape_byte
        inc tptr
        bne :+
        inc tptr+1
:       lda tcnt
        bne :+
        dec tcnt+1
:       dec tcnt
        jmp @data
@sum:   lda tsum
        jsr tape_byte
        lda tsum+1
        jsr tape_byte
        T_ZEROS T_TRAILER
        lda #OUT0_MARK          ; v1.7: #$00
        sta JOY1
        rts

; Add A to the Fletcher sum.  Preserves A.
tape_sum:
        pha
        clc
        adc tsum
        sta tsum
        clc
        adc tsum+1
        sta tsum+1
        pla
        rts

; ---- reading ---------------------------------------------------------------
tsync     = tsum                ; tape_sync only, before tsum is needed

; Measure one half cycle: the time until the input level changes from
; tlev.  X = length in 16-cycle steps, 0 if it took too long.  Preserves Y.
tape_half:
        ldx #0
@l:     inx
        beq @to
        lda JOY1
        and #$02
        cmp tlev
        beq @l
        sta tlev
@to:    rts

; Read a byte into A.  Each bit is the sum of its two halves, compared with
; tbit (set from the leader by tape_sync).  C set if the signal was lost.
tape_get:
        ldy #8
@l:     jsr tape_half
        txa
        beq @lost
        stx tcyc
        jsr tape_half
        txa
        beq @lost
        clc
        adc tcyc
        bcs @lost
        cmp tbit
        rol tbyte
        dey
        bne @l
        lda tbyte
        clc
        rts
@lost:  sec
        rts

; C set if B is pressed on controller 1.  Readback is off while the pad is
; read (it shares the port), then on again.  Preserves C on the way out.
tape_cancel:
        lda #$01
        sta JOY1
        lsr a
        sta JOY1
        lda JOY1                ; A
        lda JOY1                ; B
        and #$01
        cmp #$01
        lda #$04
        sta JOY1
        lda JOY1
        and #$02
        sta tlev
        rts

; A = one leader cycle as tape_sync measured it.  P = A + T_KS is the
; cycle's real length; the sync threshold is 2.25 P and the bit threshold
; 1.5 P, each less what a pair loses in the loop that compares with it.
tape_scale:
        clc
        adc #T_KS
        pha                     ; P
        lsr a
        sta tbit                ; P/2
        lsr a
        sta tsync               ; P/4
        pla
        pha
        clc
        adc tsync
        sta tsync               ; P + P/4
        pla
        pha
        clc
        adc tsync
        sec
        sbc #T_KS
        sta tsync               ; 2P + P/4 - T_KS
        pla
        clc
        adc tbit
        sec
        sbc #T_KD
        sta tbit                ; P + P/2 - T_KD
        rts

; Wait for a leader of T_SYNC or more zeros and its sync cycle, and stop at
; the end of the sync: bits are aligned from there.  The loop is kept short
; so that it times halves the way tape_get does.  While searching, B
; cancels: C set, A = T_CANCEL.
tape_sync:
@reset: lda #0
        sta tcnt
        jsr tape_cancel         ; also turns readback on
        bcs @cancel
        jsr tape_half           ; start from an edge
        stx tcyc
@l:     jsr tape_half
        cpx #T_HMIN
        bcc @reset              ; too short, or no signal
        txa
        clc
        adc tcyc                ; A = this half and the one before
        bcs @reset
        stx tcyc
        tax                     ; X = the pair
        clc                     ; tptr: sum of the pairs.  Done every time
        adc tptr                ; so that each half costs the same
        sta tptr
        bcc :+
        inc tptr+1
:       ldy tcnt
        cpy #T_SYNC*2
        bcs @armed
        cpx #T_PMIN             ; the leader must be all 0 cycles (pairs
        bcc @reset              ; of halves: skew can't move those)
        cpx #T_PMAX+1
        bcs @reset
        iny
        sty tcnt
        cpy #T_SYNC*2-16        ; average the last 16 pairs
        bne :+
        lda #0
        sta tptr
        sta tptr+1
:       cpy #T_SYNC*2
        bne @l
        ldx #4                  ; enough leader: scale from the average
:       lsr tptr+1
        ror tptr
        dex
        bne :-
        lda tptr
        jsr tape_scale
        lda #0
        sta tbyte
        jsr tape_half           ; that took a while: start again from an
        stx tcyc                ; edge
        jmp @l
@armed: cpx tsync               ; the first pair this long is the sync
        bcs @sync
        nop                     ; as long as the leader path above
        nop
        nop
        nop
        inc tbyte
        bne @l
        jsr tape_cancel         ; a long leader: let B stop an endless tone
        bcc @l
@cancel:
        lda #T_CANCEL
        rts
@sync:  jsr tape_half           ; skip the guard 0
        jsr tape_half
        clc
        rts

; Find the next block and read its header into thdr.  Noise and broken
; headers are skipped.  C set: A = T_CANCEL.
tape_read_header:
        jsr tape_sync
        bcs @r
        ldx #0
@b:     stx tptr
        jsr tape_get
        ldx tptr
        bcs tape_read_header
        sta thdr,x
        inx
        cpx #13
        bne @b
        lda thdr
        cmp #'N'
        bne tape_read_header
        lda thdr+1
        cmp #'T'
        bne tape_read_header
        lda #0
        ldx #11
        clc
@hs:    adc thdr,x
        dex
        bpl @hs
        cmp thdr+12
        bne tape_read_header
        clc
@r:     rts

; Read the data of the block whose header is in thdr into FILEBUF and set
; fsize.  C set on failure, A = T_CANCEL, T_ERROR or T_CHECK.
tape_read_data:
        lda thdr+11             ; must fit FILEBUF
        cmp #>FILEMAX
        bcc :+
        bne @err
        lda thdr+10
        bne @err
:       jsr tape_sync
        bcs @r
        lda #<FILEBUF
        sta tptr
        lda #>FILEBUF
        sta tptr+1
        lda thdr+10
        sta tcnt
        lda thdr+11
        sta tcnt+1
        lda #0
        sta tsum
        sta tsum+1
@data:  lda tcnt
        ora tcnt+1
        beq @sum
        jsr tape_get
        bcs @err
        ldy #0
        sta (tptr),y
        jsr tape_sum
        inc tptr
        bne :+
        inc tptr+1
:       lda tcnt
        bne :+
        dec tcnt+1
:       dec tcnt
        jmp @data
@sum:   jsr tape_get
        bcs @err
        cmp tsum
        bne @bad
        jsr tape_get
        bcs @err
        cmp tsum+1
        bne @bad
        lda thdr+10
        sta fsize
        lda thdr+11
        sta fsize+1
        clc
        rts
@bad:   lda #T_CHECK
        sec
        rts
@err:   lda #T_ERROR
        sec
@r:     rts

; ---- shell level -----------------------------------------------------------
; Let the NMI show what was printed, then stop it for cycle-exact I/O.
tape_on:
        lda #3
        jsr sleep
        lda ppu_ctrl
        and #$7F
        sta PPUCTRL
        rts

; Back to normal: NMI on from the start of a vblank, as at boot.
tape_off:
        lda #OUT0_MARK          ; v1.7: #$00
        sta JOY1
        bit PPUSTATUS
:       bit PPUSTATUS
        bpl :-
        lda ppu_ctrl
        sta PPUCTRL
        rts

; Print the name in thdr
tape_name:
        ldx #0
:       lda thdr+2,x
        beq :+
        jsr term_putc
        inx
        cpx #8
        bne :-
:       rts

; Save FILEBUF (fsize bytes) to tape as wordbuf.
tape_save:
        PRINT "saving "
        jsr print_word
        PRINT {"...", KEY_NL}
        jsr tape_on
        jsr tape_write
        jsr tape_off
        PRINT "saved "
        lda fsize
        sta num
        lda fsize+1
        sta num+1
        jsr print_dec16
        PRINT {" bytes to tape", KEY_NL}
        rts

; Load a block from tape into FILEBUF: the one named in wordbuf, or the
; first one if wordbuf is empty.  On success C is clear and wordbuf holds
; the block's name.  On failure the reason has been printed and C is set.
tape_load:
        ldx #7
:       lda wordbuf,x
        sta twant,x
        dex
        bpl :-
        PRINT {"press PLAY  (B cancels)", KEY_NL}
@find:  jsr tape_on
        jsr tape_read_header
        bcs @fail
        jsr tape_off
        lda twant
        beq @take
        ldx #7
:       lda twant,x
        cmp thdr+2,x
        bne @skip
        dex
        bpl :-
@take:  PRINT "loading "
        jsr tape_name
        PRINT {"...", KEY_NL}
        jsr tape_on
        jsr tape_read_data
        bcs @fail
        jsr tape_off
        ldx #7
:       lda thdr+2,x
        sta wordbuf,x
        dex
        bpl :-
        lda #0
        sta wordbuf+8
        clc
        rts
@skip:  PRINT "skipping "
        jsr tape_name
        jsr newline
        jmp @find
@fail:  pha
        jsr tape_off
        pla
        cmp #T_CANCEL
        bne :+
        lda pad_cur             ; the NMI must not see B as a new press
        ora #BTN_B
        sta pad_cur
        PRINT {"cancelled", KEY_NL}
        sec
        rts
:       cmp #T_CHECK
        beq :+
        PRINT {"tape error", KEY_NL}
        sec
        rts
:       PRINT {"checksum error", KEY_NL}
        sec
        rts

; tsave FILE: save a file to tape
cmd_tsave:
        jsr load_arg
        bcs :+
        jmp tape_save
:       rts

; tload [FILE]: load a file from tape onto the disk
cmd_tload:
        jsr get_word
        jsr tape_load
        bcs :+
        jmp save_file
:       rts
