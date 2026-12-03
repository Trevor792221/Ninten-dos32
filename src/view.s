; ---------------------------------------------------------------------------
; view: the ROM's own bytes, as hex or as 6502 assembly.
;
;   view FILE        a file of C:\SYSTEM, C:\APPS, C:\DIAG or C:\ROM, or a
;                    command of C:\BIN (from where it starts)
;   view 7:C000      bank 7 from $C000 (banks 0-6 are at $8000-$BFFF)
;   view $C000       the same: $8000-$BFFF is bank 6, $C000 up bank 7
;   view $0300       RAM ($0000-$07FF), or the cartridge's RAM ($6000-$7FFF)
;
; A file is one or more address ranges of the ROM (its extents); the viewer
; runs through them in order, and every line shows the real bank and
; address it starts at.  A switches hex and assembly, Up/Down move a line,
; Left/Right a page, B (or START) ends.  Other banks are read through
; far.s.  The disassembler knows the 151 documented 6502 opcodes; anything
; else shows as ???.
; ---------------------------------------------------------------------------
.segment "SHELL2"

V          = FILEBUF + 32       ; FAR_BUF is FILEBUF's first 32 bytes
v_ext      = V                  ; count, then 12 x (bank, address, length)
v_size     = V + 64             ; 16 bit
v_top      = V + 66             ; 16 bit: the first line's offset in the file
v_mode     = V + 68             ; 0 hex, 1 assembly
v_sp       = V + 69             ; entries in v_hist
v_off      = V + 70             ; 16 bit: the offset being shown
v_bank     = V + 72             ; where v_off is
v_addr     = V + 73             ; 16 bit
v_left     = V + 75             ; 16 bit: bytes left in its extent
v_next1    = V + 77             ; 16 bit: the second line's offset
v_line     = V + 79
v_n        = V + 80             ; bytes on this line
v_b        = V + 81             ; 3: an instruction's bytes
v_mn       = V + 84
v_md       = V + 85
v_name     = V + 86             ; 13, zero ended
v_xs       = V + 100            ; v_byte keeps X here
v_full     = V + 101            ; an instruction's whole size
v_hist     = V + 104            ; 32 x 16 bit: earlier first lines
V_HIST     = 32
V_LINES    = 16                 ; rows 1-16; 0 is the title, 17 the keys
V_HEXN     = 7                  ; bytes on a hex line

cmd_view:
        jsr skip_sp
        lda linebuf,x
        bne :+
        lda #<use_view
        ldx #>use_view
        jmp far_print_at
:       cmp #'$'
        bne :+
        jmp @addr
:       lda linebuf+1,x
        cmp #':'
        bne :+
        jmp @bank
:
        jsr find_file           ; a file of this folder
        bcc @file
        PRINT {"file not found", KEY_NL}
        rts

@file:  lda ent_kind
        cmp #K_FILE
        beq @parts
        cmp #K_CMD
        beq @cmd
        PRINT {"only the ROM's files can be", KEY_NL, "viewed (or view ADDRESS)", KEY_NL}
        rts
@cmd:   lda ent_addr            ; a command: its bank, from where it starts
        sta v_addr
        lda ent_addr+1
        sta v_addr+1
        lda ent_bank
        jmp v_open_bank
@parts: lda ent_extp            ; the file's extents, from bank 5
        sta far_ptr
        lda ent_extp+1
        sta far_ptr+1
        lda #FAR_BANK
        ldy #32
        jsr far_read
        ldx #31
:       lda FAR_BUF,x
        sta v_ext,x
        dex
        bpl :-
        lda ent_extp            ; and the rest (12 extents are 61 bytes)
        clc
        adc #32
        sta far_ptr
        lda ent_extp+1
        adc #0
        sta far_ptr+1
        lda #FAR_BANK
        ldy #29
        jsr far_read
        ldx #28
:       lda FAR_BUF,x
        sta v_ext+32,x
        dex
        bpl :-
        jsr v_name_file
        lda #0
        sta v_top
        sta v_top+1
        jmp v_far

@bank:  lda linebuf,x           ; b:hhhh
        sec
        sbc #'0'
        cmp #8
        bcs @bad
        pha
        inx
        inx
        jsr v_hex
        pla
        bcs @bad
        jmp v_open_bank
@addr:  inx                     ; $hhhh
        jsr v_hex
        bcs @bad
        lda v_addr+1
        cmp #$C0
        bcc :+
        lda #7
        jmp v_open_bank
:       cmp #$80
        bcc :+
        lda #6
        jmp v_open_bank
:       cmp #$08                ; RAM
        bcs :+
        lda #$00
        ldx #$08
        jmp v_open_cpu
:       cmp #$60                ; the cartridge's RAM
        bcc @bad
        lda #$60
        ldx #$20
        jmp v_open_cpu
@bad:   PRINT {"no such address", KEY_NL}
        rts

; Up to 4 hex digits from linebuf at X into v_addr; C set if none or more
v_hex:
        lda #0
        sta v_addr
        sta v_addr+1
        ldy #0
@d:     lda linebuf,x
        jsr name_end
        beq @end
        jsr upcase
        sec
        sbc #'0'
        cmp #10
        bcc @dig
        sbc #7                  ; 'A'-'0'-7 = 10
        cmp #10
        bcc @no
        cmp #16
        bcs @no
@dig:   cpy #4
        bcs @no
        stx v_line
        ldx #4
:       asl v_addr
        rol v_addr+1
        dex
        bne :-
        ora v_addr
        sta v_addr
        ldx v_line
        inx
        iny
        bne @d
@end:   cpy #0
        beq @no                 ; no digit
        clc
        rts
@no:    sec
        rts

; Open bank A whole, at v_addr
v_open_bank:
        sta v_ext+1
        lda #1
        sta v_ext
        lda #0
        sta v_ext+2
        sta v_ext+4
        lda #$40                ; 16 KB
        sta v_ext+5
        ldx #$80
        lda v_ext+1
        cmp #7
        bne :+
        ldx #$C0
:       stx v_ext+3
        lda v_addr+1            ; the address must be in the bank's place
        sec
        sbc v_ext+3
        cmp #$40
        bcc :+
        PRINT {"not in that bank", KEY_NL}
        rts
:       sta v_top+1             ; offset = address - start
        lda v_addr
        sta v_top
        jsr v_bank_name
        jmp v_far

; Open CPU memory: X pages from page A, at v_addr
v_open_cpu:
        sta v_ext+3
        stx v_ext+5
        lda #1
        sta v_ext
        lda #FAR_CPU
        sta v_ext+1
        lda #0
        sta v_ext+2
        sta v_ext+4
        lda v_addr+1
        sec
        sbc v_ext+3
        sta v_top+1
        lda v_addr
        sta v_top
        ldx #0
        lda v_ext+3
        beq :+
        ldx #4
:       ldy #0
:       lda str_ram,x
        sta v_name,y
        beq :+
        inx
        iny
        bne :-
:       jmp v_far
str_ram:   .byte "RAM", 0, "WRAM", 0
str_bank_name: .byte "BANK", 0

; v_name = "BANKn.BIN" for bank v_ext+1
v_bank_name:
        lda v_ext+1
        ora #'0'
        sta v_name+4
        ldx #3
:       lda str_bank_name,x
        sta v_name,x
        dex
        bpl :-
        ldx #4
:       lda str_bin,x
        sta v_name+5,x
        dex
        bpl :-
        rts
str_bin: .byte ".BIN", 0

; v_name = the found file's NAME.EXT
v_name_file:
        ldx #0
        ldy #0
:       lda ent_name,x
        beq :+
        sta v_name,y
        iny
        inx
        cpx #8
        bne :-
:       lda #'.'
        sta v_name,y
        iny
        ldx #0
:       lda ent_ext,x
        sta v_name,y
        iny
        inx
        cpx #3
        bne :-
        lda #0
        sta v_name,y
        rts

; The viewer itself runs in bank 4 (banks.s)
v_far:  lda #<v_run
        sta cf_vec
        lda #>v_run
        sta cf_vec+1
        lda #4
        jmp call_far

.segment "OVL"
; ---- the viewer ---------------------------------------------------------------
v_run:
        lda v_ext
        bne :+
        PRINT {"that file is empty", KEY_NL}
        rts
:       lda #0                  ; the file's size: its extents' lengths
        sta v_size
        sta v_size+1
        sta v_mode
        sta v_sp
        ldx v_ext
        ldy #0
:       lda v_size
        clc
        adc v_ext+4,y
        sta v_size
        lda v_size+1
        adc v_ext+5,y
        sta v_size+1
        tya
        clc
        adc #5
        tay
        dex
        bne :-
        lda v_top+1             ; and v_top in it
        cmp v_size+1
        bcc :+
        bne @zero
        lda v_top
        cmp v_size
        bcc :+
@zero:  lda #0
        sta v_top
        sta v_top+1
:       lda #1                  ; let SELECT/START/RETURN of the command go
        jsr sleep
:       jsr pad_pop
        bne :-

@draw:  jsr v_draw
@wait:  jsr pad_pop
        bne @key
        lda #1
        jsr sleep
        jmp @wait
@key:   sta v_line
        and #BTN_B|BTN_START
        bne @done
        lda v_line
        and #BTN_A
        beq :+
        lda v_mode              ; hex <-> assembly; the history is the other's
        eor #1
        sta v_mode
        lda #0
        sta v_sp
        beq @draw
:       lda v_line
        and #BTN_DOWN
        beq :+
        lda v_next1
        ldx v_next1+1
        jmp @fwd
:       lda v_line
        and #BTN_RIGHT
        beq :+
        lda v_off               ; after the last line shown
        ldx v_off+1
        jmp @fwd
:       lda v_line
        and #BTN_UP|BTN_LEFT
        beq @wait
        jsr v_back
        lda v_line
        and #BTN_LEFT           ; a page: the rest of the lines
        beq @draw
        lda #V_LINES-1
        sta v_n
:       jsr v_back
        dec v_n
        bne :-
        jmp @draw
@fwd:   cpx v_size+1            ; not past the end
        bcc :+
        bne @wait
        cmp v_size
        bcs @wait
:       pha
        txa
        pha
        jsr v_push
        pla
        sta v_top+1
        pla
        sta v_top
        jmp @draw
@done:  jsr term_clear
        lda #0
        sta term_row
        sta term_col
        rts

; Back a line: the history, or a hex line (or a byte in assembly) earlier
v_back:
        lda v_sp
        beq @guess
        dec v_sp
        asl a
        tax
        lda v_hist-2,x
        sta v_top
        lda v_hist-1,x
        sta v_top+1
        rts
@guess: lda v_mode
        bne :+
        lda #V_HEXN
        bne :++
:       lda #1
:       sta v_b
        lda v_top
        sec
        sbc v_b
        sta v_top
        lda v_top+1
        sbc #0
        sta v_top+1
        bcs :+
        lda #0
        sta v_top
        sta v_top+1
:       rts

; v_top onto the history (the oldest goes when it is full)
v_push:
        lda v_sp
        cmp #V_HIST
        bcc :+
        ldx #0                  ; full: shift it down one
@sh:    lda v_hist+2,x
        sta v_hist,x
        inx
        cpx #(V_HIST-1)*2
        bne @sh
        dec v_sp
:       lda v_sp
        asl a
        tax
        lda v_top
        sta v_hist,x
        lda v_top+1
        sta v_hist+1,x
        inc v_sp
        rts

; ---- drawing --------------------------------------------------------------------
v_draw:
        jsr term_clear
        lda #0                  ; the title: NAME  HEX  0000/1234
        sta term_row
        sta term_col
        lda #<v_name
        sta ptr1
        lda #>v_name
        sta ptr1+1
        jsr print_str
        lda #13
        sta term_col
        lda v_mode
        bne :+
        PRINT "HEX "
        jmp :++
:       PRINT "ASM "
:       lda v_top
        sta num
        lda v_top+1
        sta num+1
        jsr print_hex16
        lda #'/'
        jsr term_putc
        lda v_size
        sta num
        lda v_size+1
        sta num+1
        jsr print_hex16
        lda #TERM_ROWS-1        ; the keys
        sta term_row
        lda #0
        sta term_col
        PRINT "A:hex/asm UD LR:move B:done"

        lda v_top
        sta v_off
        lda v_top+1
        sta v_off+1
        lda #1
        sta v_line
@l:     lda v_line
        sta term_row
        lda #0
        sta term_col
        jsr v_locate
        bcs @end                ; past the end of the file
        jsr v_where
        lda v_mode
        bne :+
        jsr v_hexline
        jmp :++
:       jsr v_asmline
:       lda v_off               ; on by the line's bytes
        clc
        adc v_n
        sta v_off
        bcc :+
        inc v_off+1
:       lda v_line
        cmp #1
        bne :+
        lda v_off
        sta v_next1
        lda v_off+1
        sta v_next1+1
:       inc v_line
        lda v_line
        cmp #V_LINES+1
        bne @l
        rts
@end:   lda v_line              ; nothing more: Down stays put
        cmp #2
        bcs :+
        lda v_top
        sta v_next1
        lda v_top+1
        sta v_next1+1
:       rts

; "7:C57E " (bank "-" for RAM)
v_where:
        lda v_bank
        cmp #FAR_CPU
        bne :+
        lda #'-'
        bne :++
:       ora #'0'
:       jsr term_putc
        lda #':'
        jsr term_putc
        lda v_addr+1
        jsr print_hex8
        lda v_addr
        jsr print_hex8
        jmp space

; Where offset v_off is: v_bank, v_addr, v_left (bytes to the extent's end).
; C set if v_off is past the file.
v_locate:
        lda v_off
        sta v_left
        lda v_off+1
        sta v_left+1
        ldx v_ext
        ldy #0
@e:     lda v_left              ; in this extent?
        sec
        sbc v_ext+4,y
        sta v_b
        lda v_left+1
        sbc v_ext+5,y
        bcc @in
        sta v_left+1            ; no: on to the next
        lda v_b
        sta v_left
        tya
        clc
        adc #5
        tay
        dex
        bne @e
        sec
        rts
@in:    lda v_ext+1,y           ; bank; address = start + offset in it
        sta v_bank
        lda v_ext+2,y
        clc
        adc v_left
        sta v_addr
        lda v_ext+3,y
        adc v_left+1
        sta v_addr+1
        lda v_ext+4,y           ; left = length - offset in it
        sec
        sbc v_left
        sta v_left
        lda v_ext+5,y
        sbc v_left+1
        sta v_left+1
        clc
        rts

; Byte X of the line (v_addr + X, in v_bank) -> A
v_byte:
        txa
        clc
        adc v_addr
        sta far_ptr
        lda v_addr+1
        adc #0
        sta far_ptr+1
        stx v_xs
        lda v_bank
        jsr far_byte
        ldx v_xs
        rts

; Up to 7 bytes, not past the extent
v_hexline:
        lda #V_HEXN
        jsr v_fit
        sta v_n
        ldx #0
:       jsr v_byte
        jsr print_hex8
        jsr space
        inx
        cpx v_n
        bne :-
        rts

; A, or v_left if that is less -> A
v_fit:
        ldx v_left+1
        bne :+
        cmp v_left
        bcc :+
        lda v_left
:       rts

; One instruction: "20 1A E7 JSR $E71A"
v_asmline:
        ldx #0
        jsr v_byte
        sta v_b
        sta far_ptr             ; its mnemonic and mode (bank 5)
        lda #0
        sta far_ptr+1
        lda far_ptr
        clc
        adc #<dis_mn
        sta far_ptr
        lda #>dis_mn
        adc #0
        sta far_ptr+1
        lda #FAR_BANK
        jsr far_byte
        sta v_mn
        lda v_b
        clc
        adc #<dis_mode
        sta far_ptr
        lda #>dis_mode
        adc #0
        sta far_ptr+1
        lda #FAR_BANK
        jsr far_byte
        sta v_md
        lda v_mn
        cmp #$FF
        bne :+
        lda #1                  ; not an instruction: one byte, ???
        bne @size
:       lda v_md
        clc
        adc #<dis_size
        sta far_ptr
        lda #>dis_size
        adc #0
        sta far_ptr+1
        lda #FAR_BANK
        jsr far_byte
@size:  jsr v_fit               ; cut at the extent's end: then bytes, ???
        sta v_n
        ldx #1
        cpx v_n
        bcs :+
        jsr v_byte
        sta v_b+1
        inx
        cpx v_n
        bcs :+
        jsr v_byte
        sta v_b+2
:       ldx #0                  ; the bytes, in 9 columns
:       lda v_b,x
        jsr print_hex8
        jsr space
        inx
        cpx v_n
        bne :-
        lda #7+9
        sta term_col
        lda v_mn                ; the mnemonic
        cmp #$FF
        beq @what
        lda v_n                 ; cut short?
        pha
        lda v_md
        clc
        adc #<dis_size
        sta far_ptr
        lda #>dis_size
        adc #0
        sta far_ptr+1
        lda #FAR_BANK
        jsr far_byte
        sta v_full
        pla
        cmp v_full              ; the extent cut it: bytes only
        bne @what
        lda v_mn                ; name: dis_names + 3 x number
        sta far_ptr
        asl a
        clc
        adc far_ptr
        adc #<dis_names
        sta far_ptr
        lda #>dis_names
        adc #0
        sta far_ptr+1
        lda #FAR_BANK
        ldy #3
        jsr far_read
        ldx #0
:       lda FAR_BUF,x
        jsr term_putc
        inx
        cpx #3
        bne :-
        jsr space
        jmp v_operand
@what:  PRINT "???"
        rts

; The operand, by addressing mode
v_operand:
        ldx v_md
        lda op_lo,x
        sta ptr1
        lda op_hi,x
        sta ptr1+1
        jmp (ptr1)
op_lo:  .lobytes op_imp, op_acc, op_imm, op_zp, op_zpx, op_zpy, op_abs, op_abx, op_aby, op_ind, op_izx, op_izy, op_rel
op_hi:  .hibytes op_imp, op_acc, op_imm, op_zp, op_zpx, op_zpy, op_abs, op_abx, op_aby, op_ind, op_izx, op_izy, op_rel
op_imp: rts
op_acc: lda #'A'
        jmp term_putc
op_imm: lda #'#'
        jsr term_putc
op_zp:  jmp v_d8
op_zpx: jsr v_d8
        jmp v_cx
op_zpy: jsr v_d8
        jmp v_cy
op_abs: jmp v_d16
op_abx: jsr v_d16
        jmp v_cx
op_aby: jsr v_d16
        jmp v_cy
op_ind: lda #'('
        jsr term_putc
        jsr v_d16
        lda #')'
        jmp term_putc
op_izx: lda #'('
        jsr term_putc
        jsr v_d8
        jsr v_cx
        lda #')'
        jmp term_putc
op_izy: lda #'('
        jsr term_putc
        jsr v_d8
        lda #')'
        jsr term_putc
        jmp v_cy
op_rel: lda v_addr              ; target = address + 2 + offset
        clc
        adc #2
        sta num
        lda v_addr+1
        adc #0
        sta num+1
        lda v_b+1
        bpl :+
        dec num+1
:       clc
        adc num
        sta num
        bcc :+
        inc num+1
:       lda #'$'
        jsr term_putc
        jmp print_hex16
v_d8:   lda #'$'
        jsr term_putc
        lda v_b+1
        jmp print_hex8
v_d16:  lda #'$'
        jsr term_putc
        lda v_b+2
        jsr print_hex8
        lda v_b+1
        jmp print_hex8
v_cx:   lda #','
        jsr term_putc
        lda #'X'
        jmp term_putc
v_cy:   lda #','
        jsr term_putc
        lda #'Y'
        jmp term_putc
