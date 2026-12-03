; ---------------------------------------------------------------------------
; Programs: loading them from the disk, and the calls they make.
;
; A program is a file on the disk in NXE format (Ninten-dos eXecutable):
;
;   0   "NX"
;   2   version (1)
;   3   flags: bit 0 = runs in the foreground (in the shell, with the screen)
;   4   code length L              (16 bit)
;   6   memory it needs M, L <= M <= PROG_MAX (496)
;   8   entry, as an offset in the code
;   10  relocations R
;   12  the code, L bytes, assembled at $1000
;   12+L  R offsets (16 bit): bytes in the code that are the high byte of an
;       address in the program, to which (slot page - $10) is added
;
; It runs in the 512-byte slot of the user task it gets (3: $7800, 4: $7A00,
; 5: $7C00); the slot past the code is zeroed for its data.  A program in
; the background is a task (run, kill, ps); one in the foreground runs in
; the shell's task until it returns or calls SYS_EXIT.  Its zero page is
; $00-$0F, which every task has its own of.  It reaches the OS only through
; the table at $FD00 (sdk/sys.inc), which stays where it is in every build.
;
; tools/mknxe.py builds a program: it assembles it at $1000 and at $2000,
; and the bytes that differ by $10 are the relocations.
; ---------------------------------------------------------------------------

NX_HDR     = 12
NX_FG      = $01

ld_page    = LD + 0             ; the slot's page
ld_task    = LD + 1             ; the task it will be
ld_len     = LD + 2             ; 16 bit
ld_mem     = LD + 4             ; 16 bit
ld_rel     = LD + 6             ; 16 bit: relocations left
ld_sp      = LD + 8             ; the shell's stack, for a foreground SYS_EXIT
ld_flags   = LD + 9
ld_entry   = LD + 10            ; 16 bit

; ---- the system call table: here in every build ---------------------------
.segment "SYSCALL"              ; $FD00, bank 7

SYS_API = 1
sys_table:
        jmp sys_exit            ; $FD00  end the program
        jmp term_putc           ; $FD03  A: print a character
        jmp sys_print           ; $FD06  A/X: print a zero-ended string
        jmp newline             ; $FD09
        jmp print_dec8          ; $FD0C  A: print 0-255
        jmp print_hex8          ; $FD0F  A: print 2 hex digits
        jmp sys_readline        ; $FD12  read a line: A/X = it, Y = its length
        jmp sys_number          ; $FD15  the line's number: A/X, C set if none
        jmp sys_random          ; $FD18  A: 0..A-1 (A > 0)
        jmp sleep               ; $FD1B  A: sleep that many frames
        jmp yield               ; $FD1E  give the rest of the frame away
        jmp pad_pop             ; $FD21  A: buttons newly pressed (0: none)
        jmp widget_label        ; $FD24  A/X: "N:" and the string in my cell
        jmp widget_col          ; $FD27  A: my cell's column on WIDGET_ROW
        jmp sys_putxy           ; $FD2A  A at column X, screen row Y
        jmp sys_hexxy           ; $FD2D  A as hex at column X, row Y
        jmp sys_info            ; $FD30  A = my task, X = sound on, Y = SYS_API
        jmp sys_clear           ; $FD33  clear my cell
.assert * - sys_table = 18 * 3, error, "the table's entries are fixed"

sys_print:
        sta ptr1
        stx ptr1+1
        jmp print_str

sys_readline:
        jsr readline
        lda #<linebuf
        ldx #>linebuf
        ldy line_len
        rts

sys_number:
        lda #0
        sta ap
        jsr parse_dec
        lda num
        ldx num+1
        rts

sys_random:
        sta num
        lda #0
        sta num+1
        jsr rand_below
        lda tmp0
        rts

sys_putxy:
        jmp put_char

sys_hexxy:
        pha
        lda #0
        sta tmp2
        pla
        jmp put_hex8

sys_info:
        lda sound_on
        tax
        ldy #SYS_API
        lda cur_task
        rts

sys_clear:
        lda cur_task
        jmp widget_clear

; The page of task A's slot
slot_page:
        sec
        sbc #FIRST_USER
        asl a
        clc
        adc #>PROG_BASE
        rts

; A background program's task starts here: it calls the program's entry
; and ends when that returns
prog_start:
        lda cur_task
        jsr slot_page
        clc
        adc #>PROG_ENTRY
        sta ptr0+1
        lda #<PROG_ENTRY
        sta ptr0
        ldy #0
        lda (ptr0),y
        tax
        iny
        lda (ptr0),y
        sta ptr0+1
        stx ptr0
        jsr prog_call
        ; fall through: it returned
sys_exit:
        lda cur_task
        cmp #FIRST_USER
        bcc @fg
        jsr prog_cleanup        ; v1.7's: the cell, the sprite, the sound
        jmp task_exit
@fg:    ldx ld_sp               ; a foreground program: back to "run"
        txs
        clc
        rts
prog_call:
        jmp (ptr0)

