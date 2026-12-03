; ---------------------------------------------------------------------------
; Ninten-dos 32's changes to the kernel, after v1.7's code (segment CODE2).
;
; v1.7's code keeps every byte at its v1.7 address: NESOS v1.8 moved it by
; a few bytes and stopped booting on a real console (see NESOS v1.9's
; notes), so the changes are same-size jumps into the routines here.
;
; The nesp32 line.  OUT0 ($4016 bit 0) is controller 1's latch, the Family
; BASIC keyboard's row reset and the nesp32's receive line at once.  The
; nesp32 needs it to rest high (mark), so:
;
;   * it is set high at reset;
;   * the controller is read with OUT0 dropped for the eight reads and
;     raised again, no strobe pulse (high keeps the pads loading);
;   * the keyboard matrix is scanned only once a keyboard is there.  v1.7
;     scanned every frame, which held OUT0 low for ~1,400 cycles and left
;     it low.  Now it is looked for 4 times a second with OUT0 high
;     (kbd_probe), and while one is there the pad is read inside the scan,
;     so OUT0 still falls once a frame, as with the pad alone;
;   * tape I/O leaves it high when it is done.
; ---------------------------------------------------------------------------
.segment "CODE2"

; reset: v1.7's first two instructions, and OUT0 to mark
reset_line:
        ldx #$40
        stx JOY2                ; APU frame IRQ off
        lda #OUT0_MARK
        sta JOY1
        rts

kbd_init_net:
        lda #NESOS_BANK         ; every task in bank 6 (banks.s)
        sta prg_now
        ldx #MAX_TASKS-1
:       sta task_bank,x
        dex
        bpl :-
        lda #0                  ; the nesp32 mailbox empty
        sta mb_state
        sta net_cfg
        lda #LINE_MAX           ; readline's limit
        sta line_lim
        lda #0                  ; the shell starts in C:\
        sta nav_cwd
        jsr kbd_init
        jmp net_init

; NMI: plan the rows, then the link's turn
plan_rows_net:
        jsr plan_rows
        jmp net_poll

; tick_clock: a second has gone by
tick_second:
        lda #0
        sta tick
        jmp net_second

; NMI: controller 1 (and the keyboard, if there is one), events queued
read_input:
        lda kbd_present
        beq @pad
        jsr read_keyboard       ; reads the pad inside its scan
        jmp read_pad_events
@pad:   lda pad_cur
        sta pad_prev
        lda #$00                ; latch
        sta JOY1
        jsr pad_bits
        lda #OUT0_MARK
        sta JOY1
        jsr read_pad_events
        lda frame_lo            ; look for a keyboard 4 times a second
        and #$0F
        bne :+
        jmp kbd_probe
:       rts

; The 8 buttons into pad_cur.  OUT0 must already be low.
pad_bits:
        lda #$01
        sta pad_cur             ; ring counter: done when the 1 falls out
@bit:   lda JOY1
        and #$03                ; bit 0 = NES pad, bit 1 = Famicom expansion
        cmp #$01
        rol pad_cur
        bcc @bit
        rts

; Look for a keyboard without dropping OUT0: switch the matrix on (row 0,
; column 0) and off, and see whether $4017's four lines follow.  Nothing
; there, or a controller, reads 0 both times.  Three looks in a row that
; find one, and the scans begin (read_keyboard drops it again at once if
; its own checks fail).
kbd_probe:
        lda #$05                ; matrix on, row 0, OUT0 high
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        sta kbd_tmp
        lda #OUT0_MARK          ; matrix off
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        bne @no
        lda kbd_tmp
        beq @no
        inc kbd_seen
        lda kbd_seen
        cmp #3
        bcc @r
        lda #1
        sta kbd_present
@r:     rts
@no:    lda #0
        sta kbd_seen
        rts

; v1.7's read_keyboard (famikey.s), with the pad read inside the scan and
; OUT0 left at mark.  Called only while kbd_present is set.
read_keyboard:
        lda #$05                ; enable + reset to row 0
        sta JOY1
        nop                     ; >= 12 cycles before the first column select
        nop
        nop
        nop
        nop
        nop
        lda #$04                ; row 0 column 0, and OUT0 falls: the pads
        sta JOY1                ; are latched
        lda pad_cur
        sta pad_prev
        jsr pad_bits            ; > 50 cycles: the column's settle time too
        ldx #0
        beq @col0
@row:   lda #$04                ; column 0 (advances row after column 1)
        sta JOY1
        jsr kbd_delay
@col0:  lda JOY2
        and #$1E
        eor #$1E                ; 1 = held
        sta KBD_CUR,x
        inx
        lda #$06                ; column 1
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        eor #$1E
        sta KBD_CUR,x
        inx
        cpx #KBD_ROWS*2
        bne @row

        ; presence: row 9 has no keys (reads $1E), disabled matrix reads $00
        lda #$04
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        cmp #$1E
        bne @absent
        lda #OUT0_MARK          ; matrix off, and OUT0 back at mark
        sta JOY1
        jsr kbd_delay
        lda JOY2
        and #$1E
        bne @absent

        ; a real user does not hold more than 6 keys: reject garbage
        ldy #0
        ldx #KBD_ROWS*2-1
@cnt:   lda KBD_CUR,x
        lsr a
@bits:  beq @nx
        lsr a
        bcc @bits
        iny
        bcs @bits
@nx:    dex
        bpl @cnt
        cpy #7
        bcs @absent
        lda #1
        sta kbd_present
        jmp @scan

@absent:
        lda #OUT0_MARK
        sta JOY1                ; leave the matrix disabled, OUT0 at mark
        lda #0
        sta kbd_seen
        sta kbd_present
        sta kbd_rmask
        ldx #KBD_ROWS*2-1
@cp:    lda KBD_CUR,x
        sta KBD_PREV,x
        dex
        bpl @cp
        rts

@scan:  lda KBD_CUR+1           ; right shift: row 0 column 1 bit 2
        and #$04
        sta kbd_shift
        lda KBD_CUR+15          ; left shift: row 7 column 1 bit 1
        and #$02
        ora kbd_shift
        sta kbd_shift

        ldx #KBD_ROWS*2-1
@nib:   lda KBD_PREV,x
        eor #$FF
        and KBD_CUR,x
        beq @next
        sta kbd_tmp             ; newly pressed keys in this nibble
        stx kbd_nib
        txa
        asl a
        asl a
        sta kbd_idx
        lda #$02
        sta kbd_mask
@bit:   lda kbd_tmp
        and kbd_mask
        beq @nb
        ldy kbd_idx
        lda kbd_map,y
        beq @nb                 ; modifier / unmapped key
        lda kbd_nib
        sta kbd_rnib
        lda kbd_mask
        sta kbd_rmask
        sty kbd_ridx
        lda #20                 ; repeat delay
        sta kbd_rtime
        tya
        jsr kbd_emit
@nb:    inc kbd_idx
        asl kbd_mask
        lda kbd_mask
        cmp #$20
        bne @bit
        ldx kbd_nib
@next:  lda KBD_CUR,x
        sta KBD_PREV,x
        dex
        bpl @nib

        lda kbd_rmask           ; auto-repeat the last key while held
        beq @done
        ldx kbd_rnib
        and KBD_CUR,x
        beq @stop
        dec kbd_rtime
        bne @done
        lda #4                  ; repeat rate
        sta kbd_rtime
        lda kbd_ridx
        jmp kbd_emit
@stop:  lda #0
        sta kbd_rmask
@done:  rts

