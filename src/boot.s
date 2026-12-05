; ---------------------------------------------------------------------------
; Boot screen: the shell task's first job.  It walks through the boot
; stages one at a time, logging each result on the terminal while a
; progress bar fills along the bottom of the screen (where the on-screen
; keyboard goes afterwards).
;
; The self test, video and keyboard set-up run in the reset handler, before
; the screen is on, so those steps report what was found.  The disk mount
; and the clock task really happen at their steps.  Each step is held for a
; moment so it can be read.
; ---------------------------------------------------------------------------
.segment "SHELL"

BOOT_PAUSE   = 20               ; frames between a step's label and result
BOOT_CELLS   = 24               ; progress bar width
BOOT_STEPS   = 8
BOOT_CAPTION = 25               ; screen rows
BOOT_BAR     = 26
BAR_LEFT     = 1                ; '[' column; the cells follow it

boot_screen:
        jsr settings_check2     ; v1.7: jsr settings_check
        jsr bios_check          ; SELECT + START held: BIOS setup first
        PRINT {"NINTEN-DOS 32 starting up.", KEY_NL, KEY_NL}
        ldy #KB_TOP             ; empty bar: [------------]   0%
:       lda #' '
        jsr fill_row
        iny
        cpy #HINT_ROW+2
        bne :-
        ldy #BOOT_BAR
        ldx #BAR_LEFT
        lda #'['
        jsr put_char
:       inx
        lda #$02                ; rule tile: an empty cell
        jsr put_char
        cpx #BAR_LEFT+BOOT_CELLS
        bne :-
        inx
        lda #']'
        jsr put_char
        lda #0
        sta boot_fill
        jsr boot_pct

        lda #0
        sta boot_step
@step:  ldx boot_step
        lda boot_cap_lo,x       ; what is happening, under the bar...
        sta ptr1
        lda boot_cap_hi,x
        sta ptr1+1
        ldy #BOOT_CAPTION
        jsr boot_caption
        ldx boot_step           ; ...and in the log
        lda boot_log_lo,x
        sta ptr1
        lda boot_log_hi,x
        sta ptr1+1
        jsr print_str
        lda #BOOT_PAUSE
        jsr sleep
        ldx boot_step
        jsr boot_dispatch       ; do the step and print its result
        jsr newline
        ldx boot_step           ; fill the bar up to this step
        lda boot_goal,x
        sta boot_goal_now
@fill:  lda boot_fill
        cmp boot_goal_now
        bcs @next
        inc boot_fill
        clc
        adc #BAR_LEFT+1
        tax
        ldy #BOOT_BAR
        lda #$01                ; solid block: a full cell
        jsr put_char
        jsr boot_pct
        lda #2
        jsr sleep
        jmp @fill
@next:  inc boot_step
        lda boot_step
        cmp #BOOT_STEPS
        bne @step

        lda #<str_boot_done
        sta ptr1
        lda #>str_boot_done
        sta ptr1+1
        ldy #BOOT_CAPTION
        jsr boot_caption
        lda #45
        jsr sleep
        ldy #KB_TOP             ; clear the bar for the keyboard
:       lda #' '
        jsr fill_row
        iny
        cpy #HINT_ROW+2
        bne :-
        rts

boot_dispatch:                  ; jump to step X's routine
        lda boot_run_hi,x
        pha
        lda boot_run_lo,x
        pha
        rts

; Show the string at ptr1 on row Y from column 2, on an otherwise empty row
boot_caption:
        lda #' '
        jsr fill_row
        lda #0
        sta tmp2
        ldx #2
        jmp put_str

; Percentage after the bar: "  0%" .. "100%"
boot_pct:
        ldx boot_fill
        lda boot_pct_tab,x
        ldx #0                  ; X = tens, A = ones
:       cmp #10
        bcc :+
        sbc #10
        inx
        bne :-
:       ora #'0'
        sta local2
        lda #' '
        sta local0              ; hundreds
        sta local1              ; tens
        txa
        beq @put
        cpx #10
        bne :+
        lda #'1'
        sta local0
        lda #0
:       ora #'0'
        sta local1
@put:   ldx #BAR_LEFT+BOOT_CELLS+2
        ldy #BOOT_BAR
        lda local0
        jsr put_char
        inx
        lda local1
        jsr put_char
        inx
        lda local2
        jsr put_char
        inx
        lda #'%'
        jmp put_char

; ---- the steps -------------------------------------------------------------
boot_cpu:
        jsr print_cpu
        PRINT " ok"
        rts

boot_ram:                       ; v1.7: PRINT "2K ok" (the RAM found, memsize.s)
        jmp boot_ram2
        .res 7, $EA

boot_wram:                      ; v1.7: PRINT "8K ok"
        jmp boot_wram2
        .res 7, $EA

boot_video:
        ldx region
        lda region_lo,x
        sta ptr1
        lda region_hi,x
        sta ptr1+1
        jmp print_str

boot_keyboard:                  ; the NMI has been scanning for it
        lda kbd_present
        bne :+
        PRINT "pad only"
        rts
:       PRINT "Family BASIC"
        rts

boot_disk:
        lda fs_fresh            ; the BIOS may have mounted (and formatted)
        pha                     ; it already
        jsr fs_mount
        pla
        ora fs_fresh
        sta fs_fresh
        beq :+
        PRINT "formatted"
        rts
:       jsr fs_free_count
        jsr blocks_to_bytes
        jsr print_dec16
        PRINT " bytes free"
        rts

boot_clock:
        lda #<clock_task
        sta ptr0
        lda #>clock_task
        sta ptr0+1
        lda #<name_clock
        sta ptr1
        lda #>name_clock
        sta ptr1+1
        ldx #2
        jsr task_create
        PRINT "started"
        rts

boot_shell:
        PRINT "ready"
        rts

; ---- tables ----------------------------------------------------------------
bl_cpu:   .byte "cpu ........ ", 0
bl_ram:   .byte "ram ........ ", 0
bl_wram:  .byte "wram ....... ", 0
bl_video: .byte "video ...... ", 0
bl_kbd:   .byte "keyboard ... ", 0
bl_disk:  .byte "disk ....... ", 0
bl_clock: .byte "clock ...... ", 0
bl_shell: .byte "shell ...... ", 0

bc_cpu:   .byte "checking the CPU", 0
bc_ram:   .byte "testing RAM", 0
bc_wram:  .byte "testing cartridge RAM", 0
bc_video: .byte "starting video", 0
bc_kbd:   .byte "looking for a keyboard", 0
bc_disk:  .byte "mounting the disk", 0
bc_clock: .byte "starting the clock", 0
bc_shell: .byte "starting the shell", 0
str_boot_done: .byte "ready", 0

boot_log_lo: .lobytes bl_cpu, bl_ram, bl_wram, bl_video, bl_kbd, bl_disk, bl_clock, bl_shell
boot_log_hi: .hibytes bl_cpu, bl_ram, bl_wram, bl_video, bl_kbd, bl_disk, bl_clock, bl_shell
boot_cap_lo: .lobytes bc_cpu, bc_ram, bc_wram, bc_video, bc_kbd, bc_disk, bc_clock, bc_shell
boot_cap_hi: .hibytes bc_cpu, bc_ram, bc_wram, bc_video, bc_kbd, bc_disk, bc_clock, bc_shell
boot_run_lo: .lobytes boot_cpu-1, boot_ram-1, boot_wram-1, boot_video-1, boot_keyboard-1, boot_disk-1, boot_clock-1, boot_shell-1
boot_run_hi: .hibytes boot_cpu-1, boot_ram-1, boot_wram-1, boot_video-1, boot_keyboard-1, boot_disk-1, boot_clock-1, boot_shell-1

boot_goal:                      ; cells filled after each step
        .repeat BOOT_STEPS, i
        .byte (i + 1) * BOOT_CELLS / BOOT_STEPS
        .endrepeat

boot_pct_tab:
        .repeat BOOT_CELLS + 1, i
        .byte i * 100 / BOOT_CELLS
        .endrepeat
