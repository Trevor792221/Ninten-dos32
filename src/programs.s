; ---------------------------------------------------------------------------
; The status bar clock (a system task), the helpers programs use for their
; cell of the status area, and what "kill" does after a program.  The
; programs themselves are loaded from the disk (prog.s).
; ---------------------------------------------------------------------------
.segment "CODE"

; ---- status bar clock (system task, slot 2) --------------------------------
clock_task:
@l:     lda #$80
        sta tmp2
        ldy #STATUS_ROW
        lda #<str_tasks
        sta ptr1
        lda #>str_tasks
        sta ptr1+1
        ldx #12
        jsr put_str
        ldx #MAX_TASKS-1        ; count tasks other than idle
        lda #0
        sta local0
@c:     lda task_state,x
        beq :+
        inc local0
:       dex
        bne @c
        lda local0
        ora #'0'|$80
        ldx #18
        jsr put_char
        lda SET_FLAGS           ; 24-hour: " HH:MM:SS " in columns 21-30
        and #SET_12H            ; 12-hour: "HH:MM:SSAM"
        beq :+
        ldx #21
        jsr hour12
        jmp :++
:       ldx #21
        lda #' '|$80
        jsr put_char
        inx
        lda clk_hour
:       jsr put_dec2
        lda #':'|$80
        jsr put_char
        inx
        lda clk_min
        jsr put_dec2
        lda #':'|$80
        jsr put_char
        inx
        lda clk_sec
        jsr put_dec2
        lda SET_FLAGS
        and #SET_12H
        bne :+
        lda #' '|$80
        jsr put_char
        jmp @wait
:       lda #'A'|$80
        ldy clk_hour
        cpy #12
        bcc :+
        lda #'P'|$80
:       ldy #STATUS_ROW
        jsr put_char
        inx
        lda #'M'|$80
        jsr put_char
@wait:  lda #10
        jsr sleep
        jmp @l

; ---- widget helpers (user slots 3..5 own a 10-column cell on row 2) -------
; A = widget column of slot A
widget_col_of:
        sec
        sbc #FIRST_USER
        tax
        lda widget_cols,x
        rts

widget_col:
        lda cur_task
        jmp widget_col_of

; Print "N:" + string (A/X = lo/hi) in this task's widget cell
widget_label:
        sta ptr1
        stx ptr1+1
        jsr widget_col
        tax
        ldy #WIDGET_ROW
        lda cur_task
        ora #'0'
        jsr put_char
        inx
        lda #':'
        jsr put_char
        inx
        lda #0
        sta tmp2
        jmp put_str

; Clear the widget cell of slot A
widget_clear:
        jsr widget_col_of
        tax
        ldy #WIDGET_ROW
        lda #10
        sta tmp2
@l:     lda #' '
        jsr put_char
        inx
        dec tmp2
        bne @l
        rts

; ---- v1.7's demo programs were here (285 bytes) ---------------------------
; spin, count, tune and ball are programs on the disk now, each on its own
; branch of the repository (program/<name>).  The nesp32 download has the
; space (it runs in the NMI, so it must be in this bank).
prog_hole:
        .include "fetch_a.s"
        .res 285 - (* - prog_hole), $FF
.assert * - prog_hole = 285, error, "the hole is v1.7's size"

; Called by "kill": release resources a program may hold
prog_cleanup:                   ; A = slot
        pha
        jsr widget_clear
        pla
        clc
        adc #8
        asl a
        asl a
        tax
        lda #$FF
        sta OAM,x
        lda #$30
        sta SQ2_VOL
        rts
