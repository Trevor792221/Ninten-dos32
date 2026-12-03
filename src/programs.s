; ---------------------------------------------------------------------------
; Built-in programs.  The clock is a system task; the others are user
; programs started with "run" and stopped with "kill".  Each keeps its
; state in local0..local5, which the scheduler saves per task.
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

; ---- spin: a spinner, sleeps between frames --------------------------------
spin_task:
        lda #<str_spin
        ldx #>str_spin
        jsr widget_label
@l:     jsr widget_col
        clc
        adc #7
        tax
        lda local0
        and #3
        tay
        lda spin_chars,y
        ldy #WIDGET_ROW
        jsr put_char
        inc local0
        lda #6
        jsr sleep
        jmp @l

; ---- count: a busy loop that never yields; shows preemption at work ---------
count_task:
        lda #<str_cnt
        ldx #>str_cnt
        jsr widget_label
@l:     inc local0
        bne :+
        inc local1
:       jsr widget_col
        clc
        adc #4
        tax
        ldy #WIDGET_ROW
        lda #0
        sta tmp2
        lda local1
        jsr put_hex8
        lda local0
        jsr put_hex8
        jmp @l

; ---- tune: plays a melody on pulse 2 ---------------------------------------
tune_task:
        lda #<str_tune
        ldx #>str_tune
        jsr widget_label
        lda #0
        sta local0
@l:     ldx local0
        lda tune_notes,x
        cmp #$FF
        bne @n
        lda #0
        sta local0
        beq @l
@n:     sta local1
        tay
        beq @rest
        lda sound_on
        beq @rest
        lda #$B6                ; 50% duty, no length counter, volume 6
        sta SQ2_VOL
        lda note_lo,y
        sta SQ2_LO
        lda note_hi,y
        sta SQ2_HI
@rest:  jsr widget_col          ; show note name
        clc
        adc #7
        tax
        ldy local1
        lda note_name,y
        ldy #WIDGET_ROW
        jsr put_char
        ldx local0
        lda tune_lens,x
        sec
        sbc #3
        jsr sleep
        lda #$30                ; silence between notes
        sta SQ2_VOL
        lda #3
        jsr sleep
        inc local0
        jmp @l

; ---- ball: a sprite bouncing around the terminal area -----------------------
ball_task:
        lda #<str_ball
        ldx #>str_ball
        jsr widget_label
        lda cur_task
        asl a
        asl a
        asl a
        asl a
        asl a
        adc #20
        sta local0              ; x
        lda #64
        sta local1              ; y
        lda #1
        sta local2              ; dx
        sta local3              ; dy
@l:     lda local0
        clc
        adc local2
        sta local0
        cmp #2
        bcs :+
        lda #1
        sta local2
:       lda local0
        cmp #240
        bcc :+
        lda #$FF
        sta local2
:       lda local1
        clc
        adc local3
        sta local1
        cmp #TERM_TOP*8+1
        bcs :+
        lda #1
        sta local3
:       lda local1
        cmp #(TERM_TOP+TERM_ROWS)*8-9
        bcc :+
        lda #$FF
        sta local3
:       lda cur_task            ; sprite index = slot + 8
        clc
        adc #8
        asl a
        asl a
        tax
        lda local1
        sta OAM,x
        lda #$09
        sta OAM+1,x
        lda #$02                ; sprite palette 2
        sta OAM+2,x
        lda local0
        sta OAM+3,x
        lda #1
        jsr sleep
        jmp @l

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
