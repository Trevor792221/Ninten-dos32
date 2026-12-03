; ---------------------------------------------------------------------------
; Code in other banks: each task has its bank at $8000.
;
; NESOS has bank 6 at $8000 for good.  Ninten-dos 32 also runs code from
; bank 4 (the nesp32 setup, ovl.s): call_far maps a bank in for the task
; that calls it, and task_bank remembers it, so the task switch (sw_bank,
; in v1.7's task_switch) puts each task's own bank back.  Every other task,
; the NMI included, still finds bank 6's tables: bank 4 begins with an
; exact copy of bank 6's first $14EA bytes (the font and RODATA: the row
; tables, the keyboard maps, the messages), made after the link by
; tools/dupbank.py.  Code in bank 4 can call bank 7's routines, which read
; those tables, but none of bank 6's code.
;
; MMC1 is written serially, and an NMI can switch tasks in the middle of a
; write.  So every write here starts by resetting MMC1's shift register,
; and the bank is noted in task_bank before it is written: whatever is cut
; short, the switch back writes the whole bank again.
; ---------------------------------------------------------------------------
.segment "CODE3"                ; bank 7, $FF87-$FFDF

; Map bank A at $8000
mmc1_prg:
        sta prg_now
        pha
        lda #$80                ; reset the shift register (and PRG mode 3)
        sta MMC1_PRG
        pla
        MMC1_WRITE MMC1_PRG
        rts

; task_switch, for the task it goes to (X): its bank, then v1.7's
; lda task_sp,x.  X is kept.
sw_bank:
        lda task_bank,x
        cmp prg_now
        beq :+
        jsr mmc1_prg
        ldx cur_task
:       lda task_sp,x
        rts

; Call the routine at cf_vec in bank A, then put the caller's bank back
call_far:
        ldx cur_task
        ldy task_bank,x
        sta task_bank,x
        jsr mmc1_prg
        tya
        pha
        jsr @go
        pla
        ldx cur_task
        sta task_bank,x
        jmp mmc1_prg
@go:    jmp (cf_vec)
