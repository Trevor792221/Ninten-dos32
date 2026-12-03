; ---------------------------------------------------------------------------
; Shell: command interpreter (task slot 1)
; ---------------------------------------------------------------------------
.segment "SHELL"

shell_main:
        jsr boot_screen
        jsr kb_draw
        jsr kb_sprite
        jsr term_clear
        PRINT {"NINTEN-DOS 32 for the NES.", KEY_NL}
        PRINT "self test ok: CPU "
        jsr print_cpu
        PRINT {" RAM 10K", KEY_NL}
        lda fs_fresh
        beq :+
        PRINT {"disk formatted", KEY_NL}
:       PRINT {"type help for commands", KEY_NL}
        lda #0
        sta LASTLINE
        jsr autorun
@loop:  jsr shell_prompt        ; v1.7: PRINT "> " (nav.s prints C:\X>
        .byte "> ", 0           ; and skips this)
        jsr shell_readline      ; v1.7: jsr readline
        lda linebuf             ; "!" repeats the previous command
        cmp #'!'
        bne @save
        lda linebuf+1
        bne @save
        ldx #0
@rc:    lda LASTLINE,x
        sta linebuf,x
        beq :+
        jsr term_putc
        inx
        cpx #LINE_MAX
        bne @rc
        lda #0
        sta linebuf,x
:       jsr newline
        jmp @run
@save:  lda line_len
        beq @run
        ldx #LINE_MAX
@sv:    lda linebuf,x
        sta LASTLINE,x
        dex
        bpl @sv
@run:   jsr execute
        jmp @loop

; ---- line parsing -----------------------------------------------------------

skip_sp:
        ldx ap
@l:     lda linebuf,x
        cmp #' '
        bne @d
        inx
        bne @l
@d:     stx ap
        rts

; Copy the next word into wordbuf (8 chars max, zero padded).
; C set if there was no word.
get_word:
        ldy #8
        lda #0
@z:     sta wordbuf,y
        dey
        bpl @z
        jsr skip_sp
        ldy #0
@c:     lda linebuf,x
        beq @e
        cmp #' '
        beq @e
        cpy #8
        bcs @skip
        sta wordbuf,y
        iny
@skip:  inx
        bne @c
@e:     stx ap
        jsr skip_sp
        cpy #0
        beq ret_sec
        clc
        rts
ret_sec:
        sec
        rts

; num = decimal number at ap.  C set if no digits.
parse_dec:
        jsr skip_sp
        lda #0
        sta num
        sta num+1
        sta cnt
@l:     lda linebuf,x
        sec
        sbc #'0'
        cmp #10
        bcs @e
        pha
        jsr mul10
        pla
        clc
        adc num
        sta num
        bcc :+
        inc num+1
:       inc cnt
        inx
        bne @l
@e:     stx ap
        jsr skip_sp
        lda cnt
        beq ret_sec
        clc
        rts

mul10:
        lda num
        sta tmp0
        lda num+1
        sta tmp1
        asl num
        rol num+1
        asl num
        rol num+1
        clc
        lda num
        adc tmp0
        sta num
        lda num+1
        adc tmp1
        sta num+1
        asl num
        rol num+1
        rts

; num = hex number at ap (optional leading '$').  C set if no digits.
parse_hex:
        jsr skip_sp
        lda linebuf,x
        cmp #'$'
        bne :+
        inx
:       lda #0
        sta num
        sta num+1
        sta cnt
@l:     lda linebuf,x
        jsr hexval
        bcs @e
        ldy #4
@sh:    asl num
        rol num+1
        dey
        bne @sh
        ora num
        sta num
        inc cnt
        inx
        bne @l
@e:     stx ap
        jsr skip_sp
        lda cnt
        bne :+
        sec
        rts
:
        clc
        rts

; A = ASCII hex digit -> value, C clear.  C set if not a hex digit.
hexval:
        cmp #'0'
        bcc @no
        cmp #'9'+1
        bcc @dig
        ora #$20
        cmp #'a'
        bcc @no
        cmp #'f'+1
        bcs @no
        sbc #'a'-11             ; carry clear: A - 'a' + 10
        clc
        rts
@dig:   sbc #'0'-1              ; carry clear: A - '0'
        clc
        rts
@no:    sec
        rts

; ---- command dispatch -------------------------------------------------------

execute:
        lda #0
        sta ap
        jsr get_word
        bcc :+
        rts
:       jsr find_cmd2           ; v1.7: jsr find_cmd (nav.s)
        bcs @unknown
        lda cmd_hi,x
        pha
        lda cmd_lo,x
        pha
        rts
@unknown:
        jsr ext_command         ; v1.7: PRINT; ext_command prints it if
        .byte "unknown command: ", 0    ; no added command has the name
        jsr print_word
        jmp newline

; Look up the command named in wordbuf: C clear and X = index if found
find_cmd:
        lda #<cmd_names
        sta ptr0
        lda #>cmd_names
        sta ptr0+1
        ldx #0
@cmd:   ldy #0
        lda (ptr0),y
        beq @none
@cmp:   lda (ptr0),y
        cmp wordbuf,y
        bne @next
        iny
        cpy #8
        bne @cmp
        clc
        rts
@next:  lda ptr0
        clc
        adc #8
        sta ptr0
        bcc :+
        inc ptr0+1
:       inx
        bne @cmd
@none:  sec
        rts

print_word:
        lda #<wordbuf
        sta ptr1
        lda #>wordbuf
        sta ptr1+1
        jmp print_str

; Common messages
err_notfound:
        jsr print_word
        PRINT {": no such file", KEY_NL}
        rts

; ---- commands ---------------------------------------------------------------

cmd_cls:
        jmp term_clear

cmd_ver:
        jsr ver_banner          ; v1.7: PRINT; ver_banner skips this
        .byte "NINTEN-DOS 1.0", KEY_NL, "cpu ", 0
        jsr print_cpu
        PRINT " @ "
        ldx region
        lda region_lo,x
        sta ptr1
        lda region_hi,x
        sta ptr1+1
        jsr print_str
        PRINT {KEY_NL, "mapper 1 (MMC1)  WRAM 8K", KEY_NL}
        PRINT {"tasks 6  disk 6K  RAM 2K", KEY_NL}
        PRINT "keyboard: "
        lda kbd_present
        bne :+
        PRINT {"pad only", KEY_NL}
        rts
:       PRINT {"Family BASIC", KEY_NL}
        rts

; Print the CPU found by the boot self test.
print_cpu:
        ldx post_cpu_id
        lda cpu_lo,x
        sta ptr1
        lda cpu_hi,x
        sta ptr1+1
        jmp print_str

cmd_ls:
        lda #0
        sta idx
        sta cnt
@e:     ldx idx
        jsr fs_entry
        ldy #0
        lda (ptr0),y
        beq @n
        inc cnt
@cp:    lda (ptr0),y
        sta wordbuf,y
        iny
        cpy #8
        bne @cp
        lda #0
        sta wordbuf+8
        ldy #9
        lda (ptr0),y
        sta num
        iny
        lda (ptr0),y
        sta num+1
        jsr print_word
@pad:   lda term_col
        cmp #10
        bcs :+
        jsr space
        jmp @pad
:       jsr print_dec16
        jsr newline
@n:     inc idx
        lda idx
        cmp #FS_NDIR
        bne @e
        lda cnt
        jsr print_dec8
        PRINT " files, "
        jsr fs_free_count
        jsr blocks_to_bytes
        jsr print_dec16
        PRINT {" bytes free", KEY_NL}
        rts

; num = A * 128
blocks_to_bytes:
        lsr a
        sta num+1
        lda #0
        ror a
        sta num
        rts

cmd_df:
        jsr fs_free_count
        pha
        jsr print_dec8
        PRINT "/48 blocks free ("
        pla
        jsr blocks_to_bytes
        jsr print_dec16
        PRINT {")", KEY_NL}
        rts

; Load the file named by the next argument.  C set (and message) on error.
load_arg:
        jsr get_word
        bcc :+
        PRINT {"file name?", KEY_NL}
        sec
        rts
:       jsr fs_find
        bcc :+
        jsr err_notfound
        sec
        rts
:       jsr fs_load
        clc
        rts

cmd_cat:
        jsr load_arg
        bcs @r
        jsr print_filebuf
@r:     rts

; Print FILEBUF[0..fsize)
print_filebuf:
        lda #<FILEBUF
        sta fptr
        lda #>FILEBUF
        sta fptr+1
        lda fsize
        sta frem
        lda fsize+1
        sta frem+1
@l:     lda frem
        ora frem+1
        beq @end
        ldy #0
        lda (fptr),y
        cmp #KEY_NL
        beq @out
        cmp #' '
        bcc @dot
        cmp #$7F
        bcc @out
@dot:   lda #'.'
@out:   jsr term_putc
        inc fptr
        bne :+
        inc fptr+1
:       lda frem
        bne :+
        dec frem+1
:       dec frem
        jmp @l
@end:   lda term_col
        beq :+
        jsr newline
:       rts

cmd_rm:
        jsr get_word
        bcc :+
        PRINT {"file name?", KEY_NL}
        rts
:       jsr fs_find
        bcc :+
        jmp err_notfound
:       jsr fs_delete
        PRINT {"deleted", KEY_NL}
        rts

; Append A to FILEBUF.  C set if the buffer is full.
append_byte:
        pha
        lda fsize+1
        cmp #>FILEMAX
        bcs @full
        lda #<FILEBUF
        clc
        adc fsize
        sta ptr1
        lda #>FILEBUF
        adc fsize+1
        sta ptr1+1
        pla
        ldy #0
        sta (ptr1),y
        inc fsize
        bne :+
        inc fsize+1
:       clc
        rts
@full:  pla
        sec
        rts

; Append linebuf[X..op) followed by a newline.  C set if full.
append_text:
@l:     cpx op
        beq @nl
        lda linebuf,x
        stx idx
        jsr append_byte
        bcs @r
        ldx idx
        inx
        bne @l
@nl:    lda #KEY_NL
        jmp append_byte
@r:     rts

; Save with error reporting
save_file:
        jsr fs_save
        bcs save_error
        PRINT "saved "
        lda fsize
        sta num
        lda fsize+1
        sta num+1
        jsr print_dec16
        PRINT {" bytes", KEY_NL}
        rts

save_error:
        cmp #2
        beq @dir
        PRINT {"disk full", KEY_NL}
        rts
@dir:   PRINT {"directory full", KEY_NL}
        rts

; echo TEXT            print TEXT
; echo TEXT > FILE     write TEXT to FILE
; echo TEXT >> FILE    append TEXT to FILE
cmd_echo:
        lda ap
        sta cnt                 ; text start
        ldx ap
@f:     lda linebuf,x
        beq @plain
        cmp #'>'
        beq @redir
        inx
        bne @f
@plain: ldx cnt
@p:     lda linebuf,x
        beq @pe
        jsr term_putc
        inx
        bne @p
@pe:    jmp newline

@redir: stx op                  ; text end (exclusive)
        lda #0
        sta num2                ; append flag
        inx
        lda linebuf,x
        cmp #'>'
        bne :+
        inc num2
        inx
:       stx ap
        jsr get_word
        bcc :+
        PRINT {"file name?", KEY_NL}
        rts
:
@trim:  ldx op                  ; drop spaces before '>'
        cpx cnt
        beq @tdone
        lda linebuf-1,x
        cmp #' '
        bne @tdone
        dec op
        jmp @trim
@tdone: lda #0
        sta fsize
        sta fsize+1
        lda num2
        beq @write
        jsr fs_find
        bcs @write
        jsr fs_load
@write: ldx cnt
        jsr append_text
        bcc :+
        PRINT {"file too big", KEY_NL}
        rts
:       jmp save_file

; edit FILE: line editor.  Typed lines are appended.
;   .   save and exit      .q  quit without saving
;   .l  list buffer        .d  delete last line
cmd_edit:
        jsr get_word
        bcc :+
        PRINT {"file name?", KEY_NL}
        rts
:       lda #0
        sta fsize
        sta fsize+1
        jsr fs_find
        bcs :+
        jsr fs_load
:       PRINT {"'.' save '.q' quit '.l' list", KEY_NL}
        PRINT {"'.d' delete last line", KEY_NL}
        jsr print_filebuf
@loop:  PRINT "* "
        jsr readline
        lda linebuf
        cmp #'.'
        bne @text
        lda linebuf+1
        bne :+
        jmp save_file
:       ldx linebuf+2
        bne @text
        cmp #'q'
        bne :+
        rts
:       cmp #'l'
        bne :+
        jsr print_filebuf
        jmp @loop
:       cmp #'d'
        bne @text
        jsr delete_line
        jmp @loop
@text:  lda line_len
        sta op
        ldx #0
        jsr append_text
        bcc @loop
        PRINT {"buffer full", KEY_NL}
        jmp @loop

dec_fsize:
        lda fsize
        bne :+
        dec fsize+1
:       dec fsize
        rts

delete_line:
        lda fsize
        ora fsize+1
        beq @r
        jsr dec_fsize           ; the line's newline
@l:     lda fsize
        ora fsize+1
        beq @r
        lda #<(FILEBUF-1)
        clc
        adc fsize
        sta ptr1
        lda #>(FILEBUF-1)
        adc fsize+1
        sta ptr1+1
        ldy #0
        lda (ptr1),y
        cmp #KEY_NL
        beq @r
        jsr dec_fsize
        jmp @l
@r:     rts

cmd_ps:
        PRINT {"ID NAME   STATE", KEY_NL}
        lda #0
        sta idx
@l:     ldx idx
        lda task_state,x
        beq @n
        txa
        ora #'0'
        jsr term_putc
        jsr space
        jsr space
        ldx idx
        lda task_name_lo,x
        sta ptr1
        lda task_name_hi,x
        sta ptr1+1
        jsr print_str
@pad:   lda term_col
        cmp #10
        bcs :+
        jsr space
        jmp @pad
:       ldx idx
        beq @idle
        lda task_state,x
        cmp #TS_SLEEP
        beq @slp
        PRINT {"run", KEY_NL}
        jmp @n
@slp:   PRINT {"sleep", KEY_NL}
        jmp @n
@idle:  PRINT {"idle", KEY_NL}
@n:     inc idx
        lda idx
        cmp #MAX_TASKS
        bne @l
        rts

cmd_run:
        jsr get_word
        bcs @list
        lda #0
        sta idx
@p:     lda idx                 ; compare wordbuf with prog_names[idx*8]
        asl a
        asl a
        asl a
        tax
        lda prog_names,x
        beq @list
        ldy #0
@c:     lda prog_names,x
        cmp wordbuf,y
        bne @nx
        inx
        iny
        cpy #8
        bne @c
        ldx idx
        lda prog_lo,x
        sta ptr0
        lda prog_hi,x
        sta ptr0+1
        lda prog_name_lo,x
        sta ptr1
        lda prog_name_hi,x
        sta ptr1+1
        jsr task_spawn
        bcs @full
        pha
        PRINT "started as task "
        pla
        jsr print_dec8
        jmp newline
@full:  PRINT {"no free task slot", KEY_NL}
        rts
@nx:    inc idx
        jmp @p
@list:  PRINT {"run: spin count tune ball", KEY_NL}
        rts

cmd_kill:
        jsr kill_parse          ; v1.7: jsr parse_dec (bios2.s)
        bcs @bad
        lda num+1
        bne @bad
        lda num
        cmp #FIRST_USER         ; v1.7: #2 -- the clock can't be killed
        bcc @bad
        cmp #MAX_TASKS
        bcs @bad
        tax
        lda task_state,x
        beq @none
        lda #TS_FREE
        sta task_state,x
        cpx #FIRST_USER
        bcc :+
        txa
        jsr prog_cleanup
:       PRINT {"killed", KEY_NL}
        rts
@none:  PRINT {"no such task", KEY_NL}
        rts
@bad:   PRINT {"kill 3-5 (see ps)", KEY_NL}
        rts

; mem ADDR: hex dump 64 bytes (PPU/APU registers are shown as --)
cmd_mem:
        jsr parse_hex
        bcc :+
        PRINT {"mem ADDR (hex)", KEY_NL}
        rts
:       lda #8
        sta cnt
@line:  jsr print_hex16
        lda #':'
        jsr term_putc
        lda #8
        sta idx
@b:     jsr space
        jsr is_io
        bcs @io
        ldy #0
        lda (num),y
        jsr print_hex8
        jmp @nx
@io:    PRINT "--"
@nx:    inc num
        bne :+
        inc num+1
:       dec idx
        bne @b
        jsr newline
        dec cnt
        bne @line
        rts

; C set if num is a register address with read side effects
is_io:
        lda num+1
        cmp #$20
        bcc @no
        cmp #$40
        bcc @yes
        bne @no
        lda num
        cmp #$20
        bcc @yes
@no:    clc
        rts
@yes:   sec
        rts

; poke ADDR VAL: write RAM ($0000-$1FFF) or WRAM ($6000-$7FFF)
cmd_poke:
        jsr parse_hex
        bcs @bad
        lda num
        sta num2
        lda num+1
        sta num2+1
        jsr parse_hex
        bcs @bad
        lda num2+1
        cmp #$20
        bcc @ok
        cmp #$60
        bcc @prot
        cmp #$80
        bcs @prot
@ok:    ldy #0
        lda num
        sta (num2),y
        PRINT {"ok", KEY_NL}
        rts
@prot:  PRINT {"protected address", KEY_NL}
        rts
@bad:   PRINT {"poke ADDR VAL (hex)", KEY_NL}
        rts

; calc A op B: 16-bit unsigned arithmetic, op is + - * / %
cmd_calc:
        lda #0
        sta idx                 ; negative-result flag
        jsr parse_dec
        bcs @bad
        lda num
        sta num2
        lda num+1
        sta num2+1
        ldx ap
        lda linebuf,x
        sta op
        inc ap
        jsr parse_dec
        bcs @bad
        lda op
        cmp #'+'
        beq @add
        cmp #'-'
        beq @sub
        cmp #'*'
        beq @mul
        cmp #'/'
        beq @div
        cmp #'%'
        beq @div
@bad:   PRINT {"calc A op B  (op: + - * / %)", KEY_NL}
        rts
@add:   clc
        lda num2
        adc num
        sta num
        lda num2+1
        adc num+1
        sta num+1
        jmp @show
@sub:   sec
        lda num2
        sbc num
        sta num
        lda num2+1
        sbc num+1
        sta num+1
        bcs @show
        inc idx                 ; negative: show -(result)
        sec
        lda #0
        sbc num
        sta num
        lda #0
        sbc num+1
        sta num+1
        jmp @show
@mul:   jsr mul16
        jmp @show
@div:   lda num
        ora num+1
        bne :+
        PRINT {"division by zero", KEY_NL}
        rts
:       jsr div16
        lda op
        cmp #'%'
        beq :+
        lda num2
        sta num
        lda num2+1
        sta num+1
        jmp @show
:       lda tmp0
        sta num
        lda tmp1
        sta num+1
@show:  PRINT "= "
        lda idx
        beq :+
        lda #'-'
        jsr term_putc
:       jsr print_dec16
        jmp newline

; num = num2 * num (low 16 bits)
mul16:
        lda #0
        sta tmp0
        sta tmp1
        ldx #16
@l:     asl tmp0
        rol tmp1
        asl num2
        rol num2+1
        bcc @n
        clc
        lda tmp0
        adc num
        sta tmp0
        lda tmp1
        adc num+1
        sta tmp1
@n:     dex
        bne @l
        lda tmp0
        sta num
        lda tmp1
        sta num+1
        rts

; num2 = num2 / num, tmp0/tmp1 = remainder
div16:
        lda #0
        sta tmp0
        sta tmp1
        ldx #16
@l:     asl num2
        rol num2+1
        rol tmp0
        rol tmp1
        lda tmp0
        sec
        sbc num
        tay
        lda tmp1
        sbc num+1
        bcc @n
        sta tmp1
        sty tmp0
        inc num2
@n:     dex
        bne @l
        rts

; time [HH:MM]
cmd_time:
        ldx ap
        lda linebuf,x
        beq @show
        jsr parse_dec
        bcs @bad
        lda num
        cmp #24
        bcs @bad
        sta num2
        ldx ap
        lda linebuf,x
        cmp #':'
        bne @bad
        inc ap
        jsr parse_dec
        bcs @bad
        lda num
        cmp #60
        bcs @bad
        sta clk_min
        lda num2
        sta clk_hour
        lda #0
        sta clk_sec
        sta tick
@show:  PRINT "time "
        jsr print_time
        jmp newline
@bad:   PRINT {"time HH:MM", KEY_NL}
        rts

cmd_up:
        PRINT "up "
        lda up_hour
        sta num
        lda up_hour+1
        sta num+1
        jsr print_dec16
        lda #':'
        jsr term_putc
        lda up_min
        jsr print_dec2
        lda #':'
        jsr term_putc
        lda up_sec
        jsr print_dec2
        PRINT "  frames "
        lda frame_lo
        sta num
        lda frame_hi
        sta num+1
        jsr print_dec16
        jmp newline

cmd_theme:
        jsr parse_dec
        bcs @bad
        lda num
        cmp #5
        bcs @bad
        jmp set_theme
@bad:   PRINT {"theme 0-4", KEY_NL}
        rts

cmd_snd:
        lda sound_on
        eor #1
        sta sound_on
        bne :+
        lda #$30
        sta SQ2_VOL
        PRINT {"sound off", KEY_NL}
        rts
:       PRINT {"sound on", KEY_NL}
        rts

cmd_format:
        jsr get_word
        lda wordbuf
        cmp #'y'
        bne @ask
        lda wordbuf+1
        cmp #'e'
        bne @ask
        lda wordbuf+2
        cmp #'s'
        bne @ask
        lda wordbuf+3
        bne @ask
        jsr fs_format
        PRINT {"disk formatted", KEY_NL}
        rts
@ask:   PRINT {"erases all files: format yes", KEY_NL}
        rts

cmd_reboot:
        lda #0
        sta PPUCTRL             ; NMI off
        sta ppu_ctrl
        jmp ($FFFC)

; ---- tables -----------------------------------------------------------------
.macro CMD name
        .byte name
        .res 8 - .strlen(name), 0
.endmacro

; command names (8 bytes each), handlers and 'help CMD' text, same order
cmd_names:
        CMD "help"
        CMD "cls"
        CMD "ver"
        CMD "ls"
        CMD "dir"
        CMD "cat"
        CMD "type"
        CMD "new"
        CMD "touch"
        CMD "edit"
        CMD "echo"
        CMD "cp"
        CMD "copy"
        CMD "mv"
        CMD "ren"
        CMD "rm"
        CMD "del"
        CMD "wc"
        CMD "grep"
        CMD "df"
        CMD "format"
        CMD "sh"
        CMD "wait"
        CMD "ps"
        CMD "run"
        CMD "kill"
        CMD "mem"
        CMD "poke"
        CMD "calc"
        CMD "hex"
        CMD "dec"
        CMD "rand"
        CMD "guess"
        CMD "time"
        CMD "up"
        CMD "uptime"
        CMD "theme"
        CMD "snd"
        CMD "reboot"
        CMD "basic"
        CMD "tsave"
        CMD "tload"
        CMD "diag"
        .byte 0

cmd_lo: .lobytes cmd_help-1, cmd_cls-1, cmd_ver-1, cmd_ls-1, cmd_ls-1, cmd_cat-1, cmd_cat-1, cmd_new-1, cmd_new-1, cmd_edit-1, cmd_echo-1, cmd_cp-1, cmd_cp-1, cmd_mv-1, cmd_mv-1, cmd_rm-1, cmd_rm-1, cmd_wc-1, cmd_grep-1, cmd_df-1, cmd_format-1, cmd_sh-1, cmd_wait-1, cmd_ps-1, cmd_run-1, cmd_kill-1, cmd_mem-1, cmd_poke-1, cmd_calc-1, cmd_hex-1, cmd_dec-1, cmd_rand-1, cmd_guess-1, cmd_time-1, cmd_up-1, cmd_up-1, cmd_theme-1, cmd_snd-1, cmd_reboot-1, cmd_basic-1, cmd_tsave-1, cmd_tload-1, diag_boot-1
cmd_hi: .hibytes cmd_help-1, cmd_cls-1, cmd_ver-1, cmd_ls-1, cmd_ls-1, cmd_cat-1, cmd_cat-1, cmd_new-1, cmd_new-1, cmd_edit-1, cmd_echo-1, cmd_cp-1, cmd_cp-1, cmd_mv-1, cmd_mv-1, cmd_rm-1, cmd_rm-1, cmd_wc-1, cmd_grep-1, cmd_df-1, cmd_format-1, cmd_sh-1, cmd_wait-1, cmd_ps-1, cmd_run-1, cmd_kill-1, cmd_mem-1, cmd_poke-1, cmd_calc-1, cmd_hex-1, cmd_dec-1, cmd_rand-1, cmd_guess-1, cmd_time-1, cmd_up-1, cmd_up-1, cmd_theme-1, cmd_snd-1, cmd_reboot-1, cmd_basic-1, cmd_tsave-1, cmd_tload-1, diag_boot-1
cmd_use_lo: .lobytes use_0, use_1, use_2, use_3, use_4, use_5, use_6, use_7, use_8, use_9, use_10, use_11, use_12, use_13, use_14, use_15, use_16, use_17, use_18, use_19, use_20, use_21, use_22, use_23, use_24, use_25, use_26, use_27, use_28, use_29, use_30, use_31, use_32, use_33, use_34, use_35, use_36, use_37, use_38, use_39, use_40, use_41, use_42
cmd_use_hi: .hibytes use_0, use_1, use_2, use_3, use_4, use_5, use_6, use_7, use_8, use_9, use_10, use_11, use_12, use_13, use_14, use_15, use_16, use_17, use_18, use_19, use_20, use_21, use_22, use_23, use_24, use_25, use_26, use_27, use_28, use_29, use_30, use_31, use_32, use_33, use_34, use_35, use_36, use_37, use_38, use_39, use_40, use_41, use_42
use_0: .byte "help [CMD]", KEY_NL, "list commands or explain one", KEY_NL, 0
use_1: .byte "cls", KEY_NL, "clear the screen", KEY_NL, 0
use_2: .byte "ver", KEY_NL, "system information", KEY_NL, 0
use_3: .byte "ls", KEY_NL, "list files and free space", KEY_NL, 0
use_4: .byte "dir", KEY_NL, "same as ls", KEY_NL, 0
use_5: .byte "cat FILE", KEY_NL, "show a file", KEY_NL, 0
use_6: .byte "type FILE", KEY_NL, "same as cat", KEY_NL, 0
use_7: .byte "new FILE", KEY_NL, "create an empty file,", KEY_NL, "then add text: edit FILE", KEY_NL, 0
use_8: .byte "touch FILE", KEY_NL, "same as new", KEY_NL, 0
use_9: .byte "edit FILE", KEY_NL, "open or create FILE. each line", KEY_NL, "you type is added. then:", KEY_NL, ".  save and exit", KEY_NL, ".q quit without saving", KEY_NL, ".l list   .d delete last line", KEY_NL, 0
use_10: .byte "echo TEXT", KEY_NL, "print TEXT", KEY_NL, "echo TEXT > FILE  write file", KEY_NL, "echo TEXT >> FILE add a line", KEY_NL, 0
use_11: .byte "cp FROM TO", KEY_NL, "copy a file", KEY_NL, 0
use_12: .byte "copy FROM TO", KEY_NL, "same as cp", KEY_NL, 0
use_13: .byte "mv OLD NEW", KEY_NL, "rename a file", KEY_NL, 0
use_14: .byte "ren OLD NEW", KEY_NL, "same as mv", KEY_NL, 0
use_15: .byte "rm FILE", KEY_NL, "delete a file", KEY_NL, 0
use_16: .byte "del FILE", KEY_NL, "same as rm", KEY_NL, 0
use_17: .byte "wc FILE", KEY_NL, "count lines, words and bytes", KEY_NL, 0
use_18: .byte "grep WORD FILE", KEY_NL, "show lines containing WORD", KEY_NL, 0
use_19: .byte "df", KEY_NL, "free disk space", KEY_NL, 0
use_20: .byte "format yes", KEY_NL, "erase all files", KEY_NL, 0
use_21: .byte "sh FILE", KEY_NL, "run each line of FILE as a", KEY_NL, "command. # starts a comment,", KEY_NL, "B stops it. A file named", KEY_NL, "autorun runs at boot (hold a", KEY_NL, "button while booting to skip)", KEY_NL, 0
use_22: .byte "wait N", KEY_NL, "pause N seconds", KEY_NL, 0
use_23: .byte "ps", KEY_NL, "list tasks", KEY_NL, 0
use_24: .byte "run PROGRAM", KEY_NL, "start a background program:", KEY_NL, "spin count tune ball", KEY_NL, 0
use_25: .byte "kill N", KEY_NL, "stop task N (see ps)", KEY_NL, 0
use_26: .byte "mem ADDR", KEY_NL, "hex dump memory (ADDR in hex)", KEY_NL, 0
use_27: .byte "poke ADDR VALUE", KEY_NL, "write a byte (hex)", KEY_NL, 0
use_28: .byte "calc A op B", KEY_NL, "16-bit math, op: + - * / %", KEY_NL, 0
use_29: .byte "hex N", KEY_NL, "decimal to hex", KEY_NL, 0
use_30: .byte "dec N", KEY_NL, "hex to decimal", KEY_NL, 0
use_31: .byte "rand [N]", KEY_NL, "random number 0..N-1 (100)", KEY_NL, 0
use_32: .byte "guess", KEY_NL, "guess-the-number game", KEY_NL, 0
use_33: .byte "time [HH:MM]", KEY_NL, "show or set the clock (set it", KEY_NL, "in 24-hour time). 12 or 24", KEY_NL, "hour display: BIOS setup", KEY_NL, 0
use_34: .byte "up", KEY_NL, "time since power-on", KEY_NL, 0
use_35: .byte "uptime", KEY_NL, "same as up", KEY_NL, 0
use_36: .byte "theme N", KEY_NL, "colours: 0 black and white,", KEY_NL, "1 green, 2 white/blue,", KEY_NL, "3 amber, 4 ocean", KEY_NL, 0
use_37: .byte "snd", KEY_NL, "sound on/off", KEY_NL, 0
use_38: .byte "reboot", KEY_NL, "restart (files are kept)", KEY_NL, 0
use_39: .byte "basic [FILE]", KEY_NL, "BASIC interpreter. with FILE:", KEY_NL, "run it, then return. keywords:", KEY_NL, "print ? let if then goto gosub", KEY_NL, "return for to step next end", KEY_NL, "rem input cls poke wait run", KEY_NL, "list new save load csave cload", KEY_NL, "bye", KEY_NL, "rnd() abs() peek() pad()", KEY_NL, "SELECT stops a program", KEY_NL, 0
use_40: .byte "tsave FILE", KEY_NL, "save FILE to the Famicom Data", KEY_NL, "Recorder. start recording", KEY_NL, "first", KEY_NL, 0
use_41: .byte "tload [FILE]", KEY_NL, "load FILE, or the next file,", KEY_NL, "from the Data Recorder onto", KEY_NL, "the disk. press PLAY to start,", KEY_NL, "B cancels", KEY_NL, 0
use_42: .byte "diag", KEY_NL, "restart into NES-Diag, the", KEY_NL, "hardware test. press RESET to", KEY_NL, "come back (files are kept)", KEY_NL, 0
