; The loader (prog.s has the format): programs.s puts this where v1.7's
; demo programs were.

; ---- loading -------------------------------------------------------------------

; Run the program named in wordbuf.  C set (and nothing printed) if there
; is no file of that name; anything else is said here.
run_program:
        jsr fs_find
        bcc :+
        rts
:       jsr fs_load             ; FILEBUF, fsize
run_loaded:                     ; (run D:\NAME: FILEBUF, fsize and wordbuf set)
        lda FILEBUF             ; "NX", version 1
        cmp #'N'
        bne @notprog
        lda FILEBUF+1
        cmp #'X'
        bne @notprog
        lda FILEBUF+2
        cmp #1
        bne @notprog
        lda FILEBUF+6           ; memory: at most PROG_MAX
        cmp #<(PROG_MAX+1)
        lda FILEBUF+7
        sbc #>(PROG_MAX+1)
        bcs @big
        lda FILEBUF+3
        and #NX_FG
        beq @bg
        lda #>FILEBUF           ; the foreground: in FILEBUF, in the shell's
        sta ld_page             ; task, until it returns or calls SYS_EXIT
        jsr ld_copy
        tsx
        stx ld_sp
        jsr @go
        clc
        rts
@go:    jmp (ld_entry)
@notprog:
        PRINT {"not a program", KEY_NL}
        clc
        rts
@big:   PRINT {"too big for a slot", KEY_NL}
        clc
        rts
@bg:    ldx #FIRST_USER         ; the background: a free user task, and its slot
:       lda task_state,x
        beq @slot
        inx
        cpx #MAX_TASKS
        bne :-
        PRINT {"no free task slot", KEY_NL}
        clc
        rts
@slot:  txa
        jsr slot_page
        sta ld_page
        jsr ld_copy
        lda #<PROG_INFO         ; its name (for ps) and entry, at the slot's end
        sta ptr1
        lda ld_page
        clc
        adc #>PROG_INFO
        sta ptr1+1
        ldy #7
:       lda wordbuf,y
        sta (ptr1),y
        dey
        bpl :-
        ldy #8
        lda #0
        sta (ptr1),y
        ldy #PROG_ENTRY-PROG_INFO
        lda ld_entry
        sta (ptr1),y
        iny
        lda ld_entry+1
        sta (ptr1),y
        lda #<prog_start        ; a task (ptr1: its name)
        sta ptr0
        lda #>prog_start
        sta ptr0+1
        jsr task_spawn
        pha
        PRINT "started as task "
        pla
        jsr print_dec8
        jsr newline
        clc
        rts

; Put the program in FILEBUF at page ld_page: copy the code down from
; FILEBUF+12 (which is safe when that page is FILEBUF's own: the copy moves
; down, and stops short of the relocations), relocate it, zero its data,
; and set ld_entry
ld_copy:
        lda #0
        sta ptr0
        lda ld_page
        sta ptr0+1
        lda #<(FILEBUF+NX_HDR)
        sta ptr1
        lda #>(FILEBUF+NX_HDR)
        sta ptr1+1
        lda FILEBUF+4
        sta ld_len
        lda FILEBUF+5
        sta ld_len+1
        lda FILEBUF+10
        sta ld_rel
        lda FILEBUF+11
        sta ld_rel+1
        lda FILEBUF+8           ; the entry
        sta ld_entry
        lda FILEBUF+9
        clc
        adc ld_page
        sta ld_entry+1
        lda FILEBUF+6           ; data to zero: memory - code
        sec
        sbc FILEBUF+4
        sta ld_mem
        lda FILEBUF+7
        sbc FILEBUF+5
        sta ld_mem+1
        ldy #0
@copy:  lda ld_len
        ora ld_len+1
        beq @rel
        lda (ptr1),y
        sta (ptr0),y
        iny
        bne :+
        inc ptr0+1
        inc ptr1+1
:       lda ld_len
        bne :+
        dec ld_len+1
:       dec ld_len
        jmp @copy
@rel:   tya                     ; ptr1+Y: the relocations; ptr0+Y: the data
        clc
        adc ptr1
        sta ptr1
        bcc :+
        inc ptr1+1
:       tya
        clc
        adc ptr0
        sta tmp2                ; (the data's start, for later)
        lda ptr0+1
        adc #0
        sta tmp3
@r:     lda ld_rel
        ora ld_rel+1
        beq @zero
        ldy #1                  ; offset (in the slot: < $200)
        lda (ptr1),y
        cmp #>PROG_SIZE
        bcs @skip
        clc
        adc ld_page
        sta ptr0+1
        dey
        lda (ptr1),y
        sta ptr0
        lda (ptr0),y            ; + (slot page - $10)
        clc
        adc ld_page
        sec
        sbc #$10
        sta (ptr0),y
@skip:  lda ptr1
        clc
        adc #2
        sta ptr1
        bcc :+
        inc ptr1+1
:       lda ld_rel
        bne :+
        dec ld_rel+1
:       dec ld_rel
        jmp @r
@zero:  ldy #0                  ; its data: zeroed
:       lda ld_mem
        ora ld_mem+1
        beq @r2
        tya
        sta (tmp2),y
        inc tmp2
        bne :+
        inc tmp3
:       lda ld_mem
        bne :+
        dec ld_mem+1
:       dec ld_mem
        jmp :---
@r2:    rts
