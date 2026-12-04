; ---------------------------------------------------------------------------
; Kernel: boot, interrupt handlers, preemptive scheduler, controller driver,
; clock, VRAM update planner and task API.
;
; Scheduling model
;   * Up to MAX_TASKS tasks, each with its own slice of the 6502 stack page
;     and its own copy of zero page $00-$0F.
;   * NMI (once per frame) does the vblank-critical PPU work, then preempts
;     the running task and round-robins to the next runnable one.
;   * BRK is the "yield" system call: it enters the same switch path, so a
;     task can give up the CPU or go to sleep at any time.
;   * A frame on a task's stack is always: PCH PCL P A X Y (top to bottom),
;     so NMI-saved and BRK-saved contexts resume the same way.
; ---------------------------------------------------------------------------

.segment "BSS"
task_state:   .res MAX_TASKS
task_sp:      .res MAX_TASKS
task_sleep:   .res MAX_TASKS
task_name_lo: .res MAX_TASKS
task_name_hi: .res MAX_TASKS
task_zp:      .res MAX_TASKS * SCRATCH
row_dirty:    .res 30
plan_ppuhi:   .res 3
plan_ppulo:   .res 3
plan_ptrhi:   .res 3
padq:         .res 8
palette_buf:  .res 32
linebuf:      .res 32
wordbuf:      .res 9

; ---------------------------------------------------------------------------
; Reset stub, duplicated at the end of every 16 KB bank but bank 0.  Whatever
; bank the MMC1 has mapped at $C000 on power-up, this code is there; writing
; a value with bit 7 set resets the MMC1 into "fixed last bank" mode, after
; which the real reset handler in bank 7 is reachable.  The copy in bank 1,
; NES-Diag's top half, keeps NES-Diag's NMI and IRQ vectors, so its reset
; button leads back to NESOS.
; NMI is disabled first: on a Famicom the reset button does not reset the
; PPU, so NMIs would otherwise keep firing into the half-initialised kernel.
; ---------------------------------------------------------------------------
.macro RESET_STUB nmi_at, irq_at
        lda #$00
        sta PPUCTRL
        sei
        ldx #$FF
        txs
        stx MMC1_CTRL
        jmp reset
        .res 11, $FF
        .addr nmi_at, $FFE0, irq_at
.endmacro

.segment "STUB1"
        RESET_STUB DIAG_NMI, DIAG_IRQ
.segment "STUB2"
        RESET_STUB nmi, irq
.segment "STUB3"
        RESET_STUB nmi, irq
.segment "STUB4"
        RESET_STUB nmi, irq
.segment "STUB5"
        RESET_STUB nmi, irq
.segment "STUB6"
        RESET_STUB nmi, irq
.segment "STUB7"
        RESET_STUB nmi, irq

; Write A to an MMC1 register (5 serial writes, LSB first).
.macro MMC1_WRITE reg
        sta reg
        lsr a
        sta reg
        lsr a
        sta reg
        lsr a
        sta reg
        lsr a
        sta reg
.endmacro

.segment "CODE"

; Per-slot stack tops (low byte within page 1)
;   0 idle  $0100-$0117   1 shell $01B0-$01FF   2 clock $0190-$01AF
;   3 user  $0168-$018F   4 user  $0140-$0167   5 user  $0118-$013F
stack_top:
        .byte $17, $FF, $AF, $8F, $67, $3F

; ---------------------------------------------------------------------------
reset:
        cld
        jsr reset_line          ; APU frame IRQ off, OUT0 at mark (ext.s)
        nop                     ; (same size as v1.7's ldx/stx)
        nop
        ldx #$00
        stx PPUCTRL             ; NMI off
        stx PPUMASK             ; rendering off
        stx DMC_FREQ            ; DMC IRQ off
        stx APUSTATUS           ; silence
        bit APUSTATUS           ; ack any pending frame IRQ
        bit PPUSTATUS

@vb1:   bit PPUSTATUS           ; PPU warm-up: wait for 1st vblank
        bpl @vb1

        ; --- MMC1: vertical mirroring, PRG mode 3, 8 KB CHR, WRAM on ---
        ; (registers only: needed by the self test's error screen)
        lda #$0E
        MMC1_WRITE MMC1_CTRL
        lda #$00
        MMC1_WRITE MMC1_CHR0
        lda #$00
        MMC1_WRITE MMC1_CHR1
        lda #NESOS_BANK         ; NESOS at $8000, bit 4 = 0: WRAM enabled
        MMC1_WRITE MMC1_PRG

        ; --- self test, part 1: internal RAM (see post.s) ---
        POST_INTERNAL_RAM

        lda #$00                ; clear internal RAM (stack included,
        tax                     ; nothing has been pushed yet)
@clr:   sta $0000,x
        sta $0100,x
        sta $0300,x
        sta $0400,x
        sta $0500,x
        sta $0600,x
        sta $0700,x
        inx
        bne @clr
        lda #$FF                ; all sprites off-screen
@oam:   sta OAM,x
        inx
        bne @oam

        bit PPUSTATUS           ; the RAM test took several frames: drop
                                ; a stale flag so @vb2 sees a vblank start
@vb2:   bit PPUSTATUS           ; 2nd vblank: PPU is now ready
        bpl @vb2

        ; --- region detection: count 12-cycle loops until next vblank ---
        ; NTSC ~2481 ($9B1), PAL ~2770 ($AD2), Dendy ~2955 ($B8B)
        ldx #$00
        ldy #$00
@rd:    inx
        bne @rd1
        iny
@rd1:   bit PPUSTATUS
        bpl @rd
        lda #0                  ; assume NTSC
        cpy #$0A
        bcc @reg
        bne @rdhi
        cpx #$40
        bcc @reg
        lda #1                  ; PAL
        bne @reg
@rdhi:  cpy #$0B
        bne @reg                ; way too long: missed a vblank -> NTSC
        lda #1
        cpx #$30
        bcc @reg
        lda #2                  ; Dendy
@reg:   sta region
        ldx #60
        cmp #0
        beq @fps
        ldx #50
@fps:   stx fps

        ; --- self test, part 2: cartridge WRAM and the CPU ---
        jsr post_mem            ; v1.7: post_wram (and the RAM's size, memsize.s)
        jsr post_cpu

        ; --- upload font to CHR-RAM (both pattern tables) ---
        bit PPUSTATUS
        lda #$00
        sta PPUADDR
        sta PPUADDR
        lda #2
        sta tmp0
@tbl:   lda #<font_chr
        sta ptr0
        lda #>font_chr
        sta ptr0+1
        ldx #16
        ldy #0
@chr:   lda (ptr0),y
        sta PPUDATA
        iny
        bne @chr
        inc ptr0+1
        dex
        bne @chr
        dec tmp0
        bne @tbl

        ; --- defaults ---
        lda #1
        sta sound_on
        lda #0
        sta theme
        lda #$1E                ; BG + sprites, including left 8 px
        sta ppu_mask

        jsr sound_init
        jsr video_init
        jsr kbd_init_net        ; v1.7: jsr kbd_init

        ; --- tasks: boot code becomes the idle task (slot 0) ---
        ldx stack_top
        txs
        lda #TS_RUN
        sta task_state
        lda #<name_idle
        sta task_name_lo
        lda #>name_idle
        sta task_name_hi

        lda #<shell_main
        sta ptr0
        lda #>shell_main
        sta ptr0+1
        lda #<name_shell
        sta ptr1
        lda #>name_shell
        sta ptr1+1
        ldx #1
        jsr task_create

        lda #0                  ; the shell mounts the disk and starts the
        sta cur_task            ; clock from its boot screen (boot.s)

        ; --- go: enable NMI at the start of a vblank ---
@vb3:   bit PPUSTATUS
        bpl @vb3
        lda #$88                ; NMI on, BG table 0, sprite table 1
        sta ppu_ctrl
        sta PPUCTRL

idle_loop:
        jmp idle_loop

; ---------------------------------------------------------------------------
; NMI: vblank work first (must finish within ~2270 CPU cycles on NTSC),
; then housekeeping, then preemptive task switch.
; ---------------------------------------------------------------------------
nmi:
        pha
        txa
        pha
        tya
        pha

        bit PPUSTATUS           ; reset address latch
        lda #$00
        sta OAMADDR
        lda #>OAM
        sta OAMDMA              ; 513 cycles

        lda pal_now
        bne :+
        jmp @nopal
:       lda #$3F
        sta PPUADDR
        lda #$00
        sta PPUADDR
        .repeat 32, i
        lda palette_buf+i
        sta PPUDATA
        .endrepeat
        lda #0
        sta pal_now
@nopal:
        ldx #0
@rows:  cpx plan_cnt
        bne :+
        jmp @rdone
:       lda plan_ppuhi,x
        sta PPUADDR
        lda plan_ppulo,x
        sta PPUADDR
        sta nmi_ptr
        lda plan_ptrhi,x
        sta nmi_ptr+1
        ldy #0
        .repeat 32
        lda (nmi_ptr),y
        sta PPUDATA
        iny
        .endrepeat
        inx
        jmp @rows
@rdone:
        lda #0
        sta plan_cnt
        sta PPUSCROLL
        sta PPUSCROLL
        lda ppu_ctrl
        sta PPUCTRL
        lda ppu_mask
        sta PPUMASK
        ; ---- end of vblank-critical section ----

        jsr read_input          ; v1.7: jsr read_pad / jsr read_keyboard
        nop
        nop
        nop
        jsr tick_clock
        jsr wake_sleepers
        jsr plan_rows_net       ; v1.7: jsr plan_rows
        inc frame_lo
        bne :+
        inc frame_hi
:
        lda in_kernel
        bne nmi_exit
        inc in_kernel
        jmp task_switch
nmi_exit:
        pla
        tay
        pla
        tax
        pla
        rti

; ---------------------------------------------------------------------------
; IRQ/BRK.  BRK = yield.  No mapper IRQs exist; a stray APU IRQ is acked.
; ---------------------------------------------------------------------------
irq:
        pha
        txa
        pha
        tya
        pha
        tsx
        lda $0104,x             ; pushed P
        and #$10                ; B flag
        beq @hw
        inc in_kernel
        jmp task_switch
@hw:    bit APUSTATUS
        lda #0
        sta DMC_FREQ
        jmp nmi_exit

; ---------------------------------------------------------------------------
; task_switch: entered with A/X/Y pushed and in_kernel incremented.
; Saves the current context, picks the next runnable task (round robin over
; slots 1..MAX_TASKS-1, falling back to idle), restores it.
; ---------------------------------------------------------------------------
task_switch:
        tsx
        txa
        ldx cur_task
        sta task_sp,x

        ldy #MAX_TASKS-1        ; candidates: slots 1..MAX_TASKS-1
@next:  inx
        cpx #MAX_TASKS
        bcc @chk
        ldx #1
@chk:   lda task_state,x
        cmp #TS_RUN
        beq @found
        dey
        bne @next
        ldx #0                  ; nothing runnable: idle
@found: cpx cur_task
        beq @same
        stx sw_next

        lda cur_task            ; save scratch zero page
        asl a
        asl a
        asl a
        asl a
        tay
        ldx #0
@sv:    lda $00,x
        sta task_zp,y
        iny
        inx
        cpx #SCRATCH
        bne @sv

        lda sw_next             ; load scratch zero page
        sta cur_task
        asl a
        asl a
        asl a
        asl a
        tay
        ldx #0
@ld:    lda task_zp,y
        sta $00,x
        iny
        inx
        cpx #SCRATCH
        bne @ld

@same:  ldx cur_task
        jsr sw_bank             ; v1.7: lda task_sp,x (and the task's bank)
        tax
        txs
        dec in_kernel
        pla
        tay
        pla
        tax
        pla
        rti

; ---------------------------------------------------------------------------
; Task API
; ---------------------------------------------------------------------------

; task_create: X = slot, ptr0 = entry point, ptr1 = name string
task_create:
        LOCK
        lda #TS_FREE
        sta task_state,x
        lda ptr1
        sta task_name_lo,x
        lda ptr1+1
        sta task_name_hi,x
        lda #0
        sta task_sleep,x
        stx tmp0
        txa
        asl a
        asl a
        asl a
        asl a
        tay
        lda #0
        ldx #SCRATCH
@z:     sta task_zp,y
        iny
        dex
        bne @z
        ldx tmp0
        ldy stack_top,x
        lda #>(task_exit-1)     ; returning from the entry point exits
        sta $0100,y
        dey
        lda #<(task_exit-1)
        sta $0100,y
        dey
        lda ptr0+1              ; PCH
        sta $0100,y
        dey
        lda ptr0                ; PCL
        sta $0100,y
        dey
        lda #$00                ; P
        sta $0100,y
        dey
        sta $0100,y             ; A
        dey
        sta $0100,y             ; X
        dey
        sta $0100,y             ; Y
        dey
        tya
        sta task_sp,x
        lda #TS_RUN
        sta task_state,x
        UNLOCK
        rts

; task_spawn: start a user task.  ptr0 = entry, ptr1 = name.
; Returns C clear and A = slot, or C set if no slot is free.
task_spawn:
        ldx #FIRST_USER
@f:     lda task_state,x
        beq @ok
        inx
        cpx #MAX_TASKS
        bne @f
        sec
        rts
@ok:    txa
        pha
        jsr task_create
        pla
        clc
        rts

; task_exit: terminate the calling task
task_exit:
        ldx cur_task
        lda #TS_FREE
        sta task_state,x
@hang:  YIELD
        jmp @hang

; sleep: suspend the calling task for A frames (0 is treated as 1)
sleep:
        bne @nz
        lda #1
@nz:    ldx cur_task
        sta task_sleep,x
        lda #TS_SLEEP
        sta task_state,x
        YIELD
        rts

; yield: give the rest of this time slice away
yield:
        YIELD
        rts

; ---------------------------------------------------------------------------
; NMI helpers (use only nmi_* zero page, never task scratch)
; ---------------------------------------------------------------------------

; Read controller 1 and queue button events (with auto-repeat on the d-pad
; and B so the on-screen keyboard and backspace can be held).
REPEAT_MASK = BTN_B | BTN_UP | BTN_DOWN | BTN_LEFT | BTN_RIGHT
read_pad:
        lda pad_cur
        sta pad_prev
        lda #$01
        sta JOY1
        sta pad_cur             ; ring counter: done when the 1 falls out
        lsr a
        sta JOY1
@bit:   lda JOY1
        and #$03                ; bit 0 = NES pad, bit 1 = Famicom expansion
        cmp #$01
        rol pad_cur
        bcc @bit

read_pad_events:                ; Ninten-dos 32 reads the pad in ext.s
        lda pad_prev
        eor #$FF
        and pad_cur
        sta nmi_tmp             ; newly pressed
        lda pad_cur
        and #REPEAT_MASK
        beq @queue
        lda nmi_tmp
        and #REPEAT_MASK
        beq @held
        lda #20                 ; initial repeat delay
        sta rep_timer
        bne @queue
@held:  dec rep_timer
        bne @queue
        lda #5                  ; repeat rate
        sta rep_timer
        lda pad_cur
        and #REPEAT_MASK
        ora nmi_tmp
        sta nmi_tmp
@queue: lda nmi_tmp
        beq @done
        ldx padq_head
        sta padq,x
        inx
        txa
        and #7
        cmp padq_tail
        beq @done               ; queue full: drop
        sta padq_head
@done:  rts

tick_clock:
        inc tick
        lda tick
        cmp fps
        bcc @r
        jsr tick_second         ; v1.7: lda #0 / sta tick
        nop
        inc clk_sec
        lda clk_sec
        cmp #60
        bcc @up
        lda #0
        sta clk_sec
        inc clk_min
        lda clk_min
        cmp #60
        bcc @up
        lda #0
        sta clk_min
        inc clk_hour
        lda clk_hour
        cmp #24
        bcc @up
        lda #0
        sta clk_hour
@up:    inc up_sec
        lda up_sec
        cmp #60
        bcc @r
        lda #0
        sta up_sec
        inc up_min
        lda up_min
        cmp #60
        bcc @r
        lda #0
        sta up_min
        inc up_hour
        bne @r
        inc up_hour+1
@r:     rts

wake_sleepers:
        ldx #MAX_TASKS-1
@l:     lda task_state,x
        cmp #TS_SLEEP
        bne @n
        dec task_sleep,x
        bne @n
        lda #TS_RUN
        sta task_state,x
@n:     dex
        bpl @l
        rts

; Choose up to 3 dirty shadow rows (1 if a palette upload is due) for the
; next vblank.  Scanning resumes where it stopped so every row gets a turn.
plan_rows:
        lda #3
        ldx pal_req
        beq @np
        ldx #0
        stx pal_req
        inx
        stx pal_now
        lda #1
@np:    sta nmi_tmp             ; row limit
        lda #30
        sta nmi_ptr             ; rows left to scan
        ldy #0
        ldx plan_scan
@l:     lda row_dirty,x
        beq @n
        lda #0
        sta row_dirty,x
        txa
        lsr a
        lsr a
        lsr a
        pha
        ora #$20
        sta plan_ppuhi,y
        pla
        ora #>SCREEN
        sta plan_ptrhi,y
        txa
        asl a
        asl a
        asl a
        asl a
        asl a
        sta plan_ppulo,y
        iny
        cpy nmi_tmp
        beq @full
@n:     inx
        cpx #30
        bcc @c
        ldx #0
@c:     dec nmi_ptr
        bne @l
        beq @end
@full:  inx
        cpx #30
        bcc @end
        ldx #0
@end:   stx plan_scan
        sty plan_cnt
        rts

; ---------------------------------------------------------------------------
; Sound
; ---------------------------------------------------------------------------
sound_init:
        lda #$03                ; pulse 1 + pulse 2
        sta APUSTATUS
        lda #$08                ; sweep off (negate set avoids muting)
        sta SQ1_SWEEP
        sta SQ2_SWEEP
        lda #$30
        sta SQ1_VOL
        sta SQ2_VOL
        rts

; Short key click on pulse 1 (length counter stops it in hardware)
key_click:
        lda sound_on
        beq @r
        lda #$94
        sta SQ1_VOL
        lda #$40
        sta SQ1_LO
        lda #$28
        sta SQ1_HI
@r:     rts

; Pop one controller event.  A = buttons (Z set if queue empty).
pad_pop:
        ldx padq_tail
        cpx padq_head
        beq @none
        lda padq,x
        pha
        inx
        txa
        and #7
        sta padq_tail
        pla
        rts
@none:  lda #0
        rts
