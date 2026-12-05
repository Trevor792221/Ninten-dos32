; ---------------------------------------------------------------------------
; Directories, as in cmd: C:\ and the folders that show what the OS is made
; of (code in CODE2, bank 7; text in SHELL2, bank 6; after v1.7's code).
;
;   C:\            the folders, and your own files (the battery-RAM disk)
;   C:\SYSTEM      the parts of the OS, each with its size in the ROM
;   C:\BIN         the shell's commands, one .COM each
;   C:\APPS        BASIC and the programs "run" starts
;   C:\DIAG        NES-Diag
;
; The folders are read-only views of the ROM.  A file's size is the number
; of ROM bytes that part takes, counted from the build (tools/gen_sizes.py).
; "type" shows what a file is (a command's help text in C:\BIN); a program
; in C:\APPS or C:\DIAG runs when its name is typed there.  Commands that
; read or write your files work in C:\ only.
;
; cd, dir [/w], tree [/f]; the prompt shows where you are (C:\SYSTEM>).
; v1.7's shell reaches this through same-size patches: the prompt, the
; command lookup, readline's limit and help.
; ---------------------------------------------------------------------------
.segment "CODE2"                ; the code in bank 7; the text in bank 5

D_ROOT    = 0
D_SYSTEM  = 1
D_BIN     = 2
D_APPS    = 3
D_DIAG    = 4
D_ROM     = 5
D_COUNT   = 5                   ; folders in C:\

K_FILE    = 0                   ; a file with a size and a description
K_DIR     = 1
K_CMD     = 2                   ; a command in C:\BIN
K_USER    = 3                   ; one of your files

nav_t     = NAV + 1             ; cd: the folder being worked out
it_dir    = NAV + 2             ; the listing's folder
it_pos    = NAV + 3             ; where it is in it
ent_name  = NAV + 4             ; 8, zero padded
ent_ext   = NAV + 12            ; 3, space padded
ent_size  = NAV + 15            ; 16 bit
ent_kind  = NAV + 17
ent_ref   = NAV + 18            ; K_CMD: command number
ent_desc  = NAV + 19            ; 16 bit, K_FILE: description
nav_files = NAV + 21
nav_dirs  = NAV + 22
nav_total = NAV + 23            ; 16 bit
nav_wide  = NAV + 25            ; dir /w, tree /f
nav_x     = NAV + 26
nav_d     = NAV + 27            ; tree: folder
want_name = NAV + 28            ; 8 (type's file)  -> NAV + 35
want_ext  = NAV + 36            ; 3                -> NAV + 38
want_hasext = NAV + 39
ent_bank  = NAV + 40            ; where a file starts: bank ($FF none)
ent_addr  = NAV + 41            ; 16 bit, and address
ent_extp  = NAV + 43            ; 16 bit: K_FILE: its extents, in bank 5
nav_total2 = NAV + 45           ; nav_total's third byte

NCMDS = (cmd_lo - cmd_names - 1) / 8    ; v1.7's command table

NEXT      = 4                   ; commands added after v1.7's table
VREC      = 17                  ; bytes of a file's record (fardata.s)

; ---- the shell's prompt and line --------------------------------------------
; v1.7's loop does PRINT "> ": this prints "C:\SYSTEM>" in its place, sets
; how much fits on the line after it, and skips v1.7's string.
shell_prompt:
        jsr print_cwd
        lda #'>'
        jsr term_putc
        lda #TERM_COLS-1        ; leave the cursor a cell
        sec
        sbc term_col
        cmp #LINE_MAX
        bcc :+
        lda #LINE_MAX
:       sta line_lim
        jmp skip_inline

shell_readline:
        jsr readline
        lda #LINE_MAX           ; editor, BASIC, guess: v1.7's limit
        sta line_lim
        rts

; Return past the string after the caller's jsr (as print_inline would)
skip_inline:
        pla
        sta ptr1
        pla
        sta ptr1+1
        ldy #0
@s:     inc ptr1
        bne :+
        inc ptr1+1
:       lda (ptr1),y
        bne @s
        lda ptr1+1
        pha
        lda ptr1
        pha
        rts

; "C:\" and the folder's name
print_cwd:
        lda #'C'
        jsr term_putc
        lda #':'
        jsr term_putc
        lda #'\'
        jsr term_putc
        lda nav_cwd
        ; fall through
; Print folder A's name (nothing for C:\)
print_dirname:
        beq @r
        sec
        sbc #1
        asl a
        asl a
        asl a
        tax
        ldy #8
:       lda dir_names,x
        beq @r
        jsr term_putc
        inx
        dey
        bne :-
@r:     rts

dir_names:
        .byte "SYSTEM", 0, 0
        .byte "BIN", 0, 0, 0, 0, 0
        .byte "APPS", 0, 0, 0, 0
        .byte "DIAG", 0, 0, 0, 0
        .byte "ROM", 0, 0, 0, 0, 0

; ---- command lookup ----------------------------------------------------------
; v1.7's execute calls this in place of find_cmd.  dir is ours everywhere;
; outside C:\, ls is too, cat and type show the folder's files, and what
; would read or write your files is refused.
find_cmd2:
        jsr find_cmd
        bcs @r                  ; not a command: ext_command
        stx nav_x
        jsr d_check             ; a D:\ name: drive_d.s (in bank 4) did it
        bcc :+
        pla
        pla
        rts
:       ldx nav_x
        cpx #4                  ; dir
        beq @dir
        lda nav_cwd
        beq @ok
        cpx #3                  ; ls
        beq @dir
        cpx #5                  ; cat
        beq @type
        cpx #6                  ; type
        beq @type
        cpx #10                 ; echo: only "echo TEXT > FILE" writes
        beq @echo
        cpx #39                 ; basic: only "basic FILE" reads
        beq @arg
        lda deny,x
        bne @deny
@ok:    ldx nav_x               ; the command, for execute
        clc
@r:     rts
@dir:   pla
        pla
        jmp cmd_dir
@type:  pla
        pla
        jmp cmd_vtype
@arg:   ldx ap
        lda linebuf,x
        beq @ok
        bne @deny
@echo:  ldx #0
:       lda linebuf,x
        beq @ok
        cmp #'>'
        beq @deny
        inx
        bne :-
@deny:  pla
        pla
        PRINT {"access denied:", KEY_NL}
        jsr print_cwd
        PRINT {" is read-only", KEY_NL}
        rts

; v1.7's commands that use your files (1: refused outside C:\)
deny:   .byte 0,0,0,0,0,0,0         ; help cls ver ls dir cat type
        .byte 1,1,1                   ; new touch edit
        .byte 0                       ; echo (see above)
        .byte 1,1,1,1,1,1,1,1         ; cp copy mv ren rm del wc grep
        .byte 0,1,1                   ; df format sh
        .repeat 10                    ; wait .. rand
        .byte 0
        .endrepeat
        .byte 1                       ; install (v1.7: guess)
        .repeat 6                     ; time .. reboot
        .byte 0
        .endrepeat
        .byte 0,1,1,0                 ; basic (see above) tsave tload diag
.assert * - deny = NCMDS, error, "one deny flag per command"

; ---- added commands ---------------------------------------------------------
; The shell's unknown-command path calls this, with v1.7's "unknown
; command: " inline after the jsr.  One of ours runs and returns to the
; shell; anything else goes on to v1.7's message.
ext_command:
        lda #<ext_date
        ldx #>ext_date
        jsr word_is
        bne :+
        pla
        pla
        jmp cmd_date
:       lda #<ext_tree
        ldx #>ext_tree
        jsr word_is
        bne :+
        pla
        pla
        jmp cmd_tree
:       lda #<ext_view
        ldx #>ext_view
        jsr word_is
        bne :+
        pla
        pla
        jmp cmd_view
:       lda #<ext_nesp          ; nesp32: its setup (setup.s, in bank 3)
        ldx #>ext_nesp
        jsr word_is
        bne :+
        pla
        pla
        lda #<setup_main
        sta cf_vec
        lda #>setup_main
        sta cf_vec+1
        lda #3
        jmp call_far
:       lda wordbuf             ; cd, cd.., cd\SYSTEM
        cmp #'c'
        bne @apps
        lda wordbuf+1
        cmp #'d'
        bne @apps
        lda wordbuf+2
        beq @cd
        cmp #'.'
        beq @cd
        cmp #'\'
        bne @apps
@cd:    lda #0
        sta ap
        jsr skip_sp
        inx
        inx
        stx ap
        pla
        pla
        jmp cmd_cd
@apps:  lda #<xs_cmd            ; jacktest, xs (xs.s, in bank 4)
        sta cf_vec
        lda #>xs_cmd
        sta cf_vec+1
        lda #4
        jsr call_far
        lda xs_ran
        beq @prog
        pla
        pla
        rts
@prog:  jsr run_program         ; a program on the disk, by its name
        bcs :+
        pla
        pla
        rts
:       lda nav_cwd
@diag:  cmp #D_DIAG
        bne @no
        lda #<ext_nesdiag
        ldx #>ext_nesdiag
        jsr word_is
        bne @no
        pla
        pla
        jmp diag_boot
@no:    jmp print_inline

; Z set if wordbuf is the zero-ended word at X:A
word_is:
        sta ptr1
        stx ptr1+1
        ldy #0
:       lda (ptr1),y
        cmp wordbuf,y
        bne @r
        iny
        cmp #0
        bne :-
@r:     rts

ext_date:    .byte "date", 0
ext_tree:    .byte "tree", 0
ext_cd:      .byte "cd", 0
ext_nesdiag: .byte "nesdiag", 0
ext_view:    .byte "view", 0
ext_nesp:    .byte "nesp32", 0
ext_jack:    .byte "jacktest", 0
ext_xs:      .byte "xs", 0

; ---- help ---------------------------------------------------------------------
; v1.7's help list, and a line for ours
help_all:
        jsr print_str
        lda #<help_ext          ; in bank 5 (fardata.s)
        ldx #>help_ext
        jmp far_print_at

; help CMD: v1.7's lookup, then ours (and dir's new text)
help_find:
        jsr find_cmd
        bcs @ours
        cpx #4                  ; dir
        beq :+
        clc                     ; v1.7's text (cpx left carry as it liked)
        rts
:       ldx #3                  ; our text for it
        bne @say
@ours:  ldx #0
@w:     lda ext_use_word_lo,x
        sta ptr1
        lda ext_use_word_hi,x
        sta ptr1+1
        ldy #0
:       lda (ptr1),y
        cmp wordbuf,y
        bne @n
        iny
        cmp #0
        bne :-
@say:   pla                     ; past v1.7's help
        pla
        lda ext_use_lo,x        ; the text is in bank 5
        pha
        lda ext_use_hi,x
        tax
        pla
        jmp far_print_at
@n:     inx
        cpx #8
        bne @w
        sec
        rts

ext_dir:  .byte "dir", 0
ext_use_word_lo: .lobytes ext_cd, ext_tree, ext_date, ext_dir, ext_view, ext_nesp, ext_jack, ext_xs
ext_use_word_hi: .hibytes ext_cd, ext_tree, ext_date, ext_dir, ext_view, ext_nesp, ext_jack, ext_xs
ext_use_lo: .lobytes use_cd, use_tree, use_date, use_dir, use_view, use_nesp, use_jack, use_xs   ; fardata.s
ext_use_hi: .hibytes use_cd, use_tree, use_date, use_dir, use_view, use_nesp, use_jack, use_xs

; ---- cd ------------------------------------------------------------------------
; cd [PATH], with PATH like cmd's: [C:][\]NAME, .., ., \  (one level deep)
cmd_cd:
        jsr skip_sp
        lda linebuf,x
        bne @path
        jsr print_cwd
        jmp newline
@path:  lda nav_cwd
        sta nav_t
        lda linebuf,x           ; a drive: C: only
        ora #$20
        cmp #'c'
        bne @root
        lda linebuf+1,x
        cmp #':'
        bne @root
        inx
        inx
@root:  lda linebuf,x
        cmp #'\'
        bne @tok
        lda #D_ROOT
        sta nav_t
        inx
@tok:   lda linebuf,x
        beq @done
        cmp #' '
        beq @done
        cmp #'\'
        bne :+
        inx                     ; an empty part
        bne @tok
:       cmp #'.'
        bne @name
        lda linebuf+1,x
        cmp #'.'
        bne @dot
        lda #D_ROOT             ; ..: up, which is always C:\
        sta nav_t
        inx
@dot:   inx
        bne @tok
@name:  lda nav_t               ; folders are only in C:\
        bne @bad
        jsr match_dir
        bcs @bad
        sta nav_t
        jmp @tok
@done:  lda nav_t
        sta nav_cwd
        rts
@bad:   PRINT {"path not found", KEY_NL}
        rts

; The folder named in linebuf at X (up to \, a space or the end), any
; case: C clear, A = its number and X past the name; C set if none.
match_dir:
        stx nav_x
        lda #1
        sta nav_d
@d:     lda nav_d
        sec
        sbc #1
        asl a
        asl a
        asl a
        sta tmp0                ; offset in dir_names
        ldx nav_x
        ldy #0
@c:     lda linebuf,x
        jsr name_end
        beq @end
        jsr upcase
        sta tmp1
        cpy #8
        bcs @next
        sty tmp2
        tya
        clc
        adc tmp0
        tay
        lda dir_names,y
        ldy tmp2
        cmp tmp1
        bne @next
        inx
        iny
        bne @c
@end:   cpy #8                  ; the name is all there
        beq @yes
        sty tmp2
        tya
        clc
        adc tmp0
        tay
        lda dir_names,y
        ldy tmp2
        cmp #0
        bne @next
@yes:   lda nav_d
        clc
        rts
@next:  inc nav_d
        lda nav_d
        cmp #D_COUNT+1
        bne @d
        ldx nav_x
        sec
        rts

; Z set if A ends a name: 0, a space or \
name_end:
        cmp #0
        beq :+
        cmp #' '
        beq :+
        cmp #'\'
:       rts

upcase:
        cmp #'a'
        bcc :+
        cmp #'z'+1
        bcs :+
        sbc #$1F                ; carry clear: - $20
:       rts

;  ---- the files of a folder, one at a time -------------------------------------
; it_dir, it_pos: the next entry into ent_*, C clear; C set at the end.
; ent_bank/ent_addr say where it starts in the ROM ($FF: nowhere).
nav_get:
        lda #$FF
        sta ent_bank
        lda it_dir
        bne :+
        jmp @root
:       cmp #D_BIN
        bne :+
        jmp @bin
:       tax                     ; a folder of the ROM's parts: bank 5
        lda vdir_lo-1,x
        sta far_ptr
        lda vdir_hi-1,x
        sta far_ptr+1
        ldx it_pos              ; + VREC x it_pos
        beq @rec
:       lda far_ptr
        clc
        adc #VREC
        sta far_ptr
        bcc :+
        inc far_ptr+1
:       dex
        bne :--
@rec:   lda #FAR_BANK
        ldy #VREC
        jsr far_read
        lda FAR_BUF
        bne :+
        sec                     ; the end
        rts
:       ldx #10
:       lda FAR_BUF,x           ; name and ext
        sta ent_name,x
        dex
        bpl :-
        lda FAR_BUF+11
        sta ent_size
        lda FAR_BUF+12
        sta ent_size+1
        lda FAR_BUF+13
        sta ent_desc
        lda FAR_BUF+14
        sta ent_desc+1
        lda FAR_BUF+15
        sta ent_extp
        sta far_ptr
        lda FAR_BUF+16
        sta ent_extp+1
        sta far_ptr+1
        lda #FAR_BANK           ; the first extent: count, bank, address
        ldy #4
        jsr far_read
        lda FAR_BUF+1
        sta ent_bank
        lda FAR_BUF+2
        sta ent_addr
        lda FAR_BUF+3
        sta ent_addr+1
        lda #K_FILE
        sta ent_kind
        inc it_pos
        clc
        rts

@root:  lda it_pos
        cmp #D_COUNT
        bcs @user
        asl a                   ; a folder
        asl a
        asl a
        tax
        ldy #0
:       lda dir_names,x
        sta ent_name,y
        inx
        iny
        cpy #8
        bne :-
        jsr ext_none
        lda #K_DIR
        sta ent_kind
        inc it_pos
        clc
        rts
@user:  sec                     ; your files: directory entry it_pos - D_COUNT
        sbc #D_COUNT
        cmp #FS_NDIR
        bcc :+
        rts                     ; carry set: the end
:       tax
        inc it_pos
        jsr fs_entry            ; ptr0 = entry X
        ldy #0
        lda (ptr0),y
        beq @root               ; empty: the next
:       lda (ptr0),y
        sta ent_name,y
        iny
        cpy #8
        bne :-
        ldy #9
        lda (ptr0),y
        sta ent_size
        iny
        lda (ptr0),y
        sta ent_size+1
        jsr ext_none
        jsr is_program          ; a program: NAME.NXE
        bne :++
        ldx #2
:       lda nxe,x
        sta ent_ext,x
        dex
        bpl :-
:       lda #K_USER
        sta ent_kind
        clc
        rts

@bin:   lda it_pos              ; v1.7's commands, then ours
        cmp #NCMDS+NEXT
        bcc :+
        rts                     ; carry set
:       sta ent_ref
        cmp #NCMDS
        bcs @ours
        tax                     ; where it starts: its dispatch address + 1
        lda cmd_lo,x
        clc
        adc #1
        sta ent_addr
        lda cmd_hi,x
        adc #0
        sta ent_addr+1
        txa
        sta ptr0                ; cmd_names + 8 x pos
        lda #0
        sta ptr0+1
        ldx #3
:       asl ptr0
        rol ptr0+1
        dex
        bne :-
        lda ptr0
        clc
        adc #<cmd_names
        sta ptr0
        lda ptr0+1
        adc #>cmd_names
        sta ptr0+1
        jmp @cmd
@ours:  sec
        sbc #NCMDS
        tax
        lda ext_cmd_lo,x
        sta ptr0
        lda ext_cmd_hi,x
        sta ptr0+1
        lda ext_run_lo,x
        sta ent_addr
        lda ext_run_hi,x
        sta ent_addr+1
@cmd:   lda ent_addr+1          ; bank 7 from $C000, else bank 6
        cmp #$C0
        lda #6
        adc #0
        sta ent_bank
        ldy #0
:       lda (ptr0),y
        jsr upcase
        sta ent_name,y
        iny
        cpy #8
        bne :-
        ldx #2
:       lda com,x
        sta ent_ext,x
        dex
        bpl :-
        lda #K_CMD
        sta ent_kind
        inc it_pos
        clc
        rts
com:    .byte "COM"
nxe:    .byte "NXE"
; the folders' tables, in bank 5 (these pointers must not be: nav reads
; them before it reads bank 5)
vdir_lo: .lobytes vdir_system, 0, vdir_apps, vdir_diag, vdir_rom
vdir_hi: .hibytes vdir_system, 0, vdir_apps, vdir_diag, vdir_rom
ext_cmd_cd:   .byte "cd", 0, 0, 0, 0, 0, 0
ext_cmd_date: .byte "date", 0, 0, 0, 0
ext_cmd_tree: .byte "tree", 0, 0, 0, 0
ext_cmd_view: .byte "view", 0, 0, 0, 0
ext_cmd_lo: .lobytes ext_cmd_cd, ext_cmd_date, ext_cmd_tree, ext_cmd_view
ext_cmd_hi: .hibytes ext_cmd_cd, ext_cmd_date, ext_cmd_tree, ext_cmd_view
ext_run_lo: .lobytes cmd_cd, cmd_date, cmd_tree, cmd_view
ext_run_hi: .hibytes cmd_cd, cmd_date, cmd_tree, cmd_view

ext_none:
        lda #' '
        sta ent_ext
        sta ent_ext+1
        sta ent_ext+2
        rts

; ---- dir --------------------------------------------------------------------------
cmd_dir:
        jsr switch
        cmp #'w'
        beq :+
        lda #0
:       sta nav_wide
        PRINT " Directory of "
        jsr print_cwd
        jsr newline
        jsr newline
        lda nav_cwd
        sta it_dir
        lda #0
        sta it_pos
        sta nav_files
        sta nav_dirs
        sta nav_total
        sta nav_total+1
        sta nav_total2
@l:     jsr nav_get
        bcs @end
        lda ent_kind
        cmp #K_DIR
        bne :+
        inc nav_dirs
        bne @show
:       inc nav_files
        cmp #K_CMD
        beq @show
        lda nav_total
        clc
        adc ent_size
        sta nav_total
        lda nav_total+1
        adc ent_size+1
        sta nav_total+1
        bcc @show
        inc nav_total2
@show:  lda nav_wide
        bne @wide
        jsr print_entry
        jmp @l
@wide:  jsr print_wide
        jmp @l
@end:   lda term_col
        beq :+
        jsr newline
:       lda nav_files
        ldx #0
        ldy #0
        jsr u24
        lda #3
        jsr print_u24
        PRINT " File(s) "
        lda nav_total
        ldx nav_total+1
        ldy nav_total2
        jsr u24
        lda #7
        jsr print_u24
        PRINT {" bytes", KEY_NL}
        lda nav_dirs
        ldx #0
        ldy #0
        jsr u24
        lda #3
        jsr print_u24
        PRINT " Dir(s)  "
        jsr fs_free_count
        jsr blocks_to_bytes
        lda num
        ldx num+1
        ldy #0
        jsr u24
        lda #7
        jsr print_u24
        PRINT {" bytes free", KEY_NL}
        rts

; "KERNEL   SYS 7:C577   2525", "SYSTEM              <DIR>",
; "LS       COM 6:A0F2   <CMD>", "notes                   6"
print_entry:
        jsr print_name8
        jsr space
        jsr print_ext3
        jsr space
        jsr print_where
        lda ent_kind
        cmp #K_DIR
        bne :+
        PRINT {"  <DIR>", KEY_NL}
        rts
:       cmp #K_CMD
        bne :+
        PRINT {"  <CMD>", KEY_NL}
        rts
:       lda ent_size
        ldx ent_size+1
        ldy #0
        jsr u24
        lda #7
        jsr print_u24
        jmp newline

; "7:C577", or 6 spaces for something not in the ROM
print_where:
        lda ent_bank
        cmp #$FF
        bne :+
        PRINT "      "
        rts
:       ora #'0'
        jsr term_putc
        lda #':'
        jsr term_putc
        lda ent_addr+1
        jsr print_hex8
        lda ent_addr
        jmp print_hex8

; A, X, Y (low to high) as the number print_u24 prints
u24:
        sta local2
        stx local3
        sty local4
        rts

; Print local2-4 (24 bits) in A columns, right aligned; local2-4 are lost
print_u24:
        sta local5
        lda #0
        sta tmp2                ; digits
@d:     lda #0                  ; local2-4 /= 10, the rest on the stack
        ldy #24
@b:     asl local2
        rol local3
        rol local4
        rol a
        cmp #10
        bcc :+
        sbc #10
        inc local2
:       dey
        bne @b
        pha
        inc tmp2
        lda local2
        ora local3
        ora local4
        bne @d
        lda local5              ; the padding
        sec
        sbc tmp2
        beq @p
        bcc @p
        tax
:       jsr space
        dex
        bne :-
@p:     pla
        ora #'0'
        jsr term_putc
        dec tmp2
        bne @p
        rts

; dir /w: two to a line, [FOLDER] and NAME.EXT
print_wide:
        lda term_col
        beq :+
        cmp #15
        bcc @pad
        jsr newline
        jmp :+
@pad:   jsr space
        lda term_col
        cmp #15
        bcc @pad
:       lda ent_kind
        cmp #K_DIR
        bne :+
        lda #'['
        jsr term_putc
        jsr print_name
        lda #']'
        jmp term_putc
:       jmp print_dotted

; NAME.EXT, or NAME with no extension
print_dotted:
        jsr print_name
        lda ent_ext
        cmp #' '
        beq :+
        lda #'.'
        jsr term_putc
        jmp print_ext3
:       rts

print_name:
        ldx #0
:       lda ent_name,x
        beq :+
        jsr term_putc
        inx
        cpx #8
        bne :-
:       rts

print_name8:
        ldx #0
:       lda ent_name,x
        bne :+
        lda #' '
:       jsr term_putc
        inx
        cpx #8
        bne :--
        rts

print_ext3:
        ldx #0
:       lda ent_ext,x
        jsr term_putc
        inx
        cpx #3
        bne :-
        rts

; The letter after a / in the command's arguments (lower case), or 0
switch:
        jsr skip_sp
        lda linebuf,x
        cmp #'/'
        bne :+
        lda linebuf+1,x
        ora #$20
        rts
:       lda #0
        rts

; ---- tree -----------------------------------------------------------------------
cmd_tree:
        jsr switch
        cmp #'f'
        beq :+
        lda #0
:       sta nav_wide
        jsr print_cwd
        jsr newline
        lda nav_cwd
        beq @root
        sta it_dir              ; in a folder: its files, no folders
        lda nav_wide
        beq @none
        lda #<tree_in
        ldx #>tree_in
        jsr tree_files
        rts
@none:  PRINT {"no subfolders", KEY_NL}
        rts
@root:  lda nav_wide            ; C:\'s own files first, with /f
        beq @dirs
        lda #D_ROOT
        sta it_dir
        lda #<tree_bar
        ldx #>tree_bar
        jsr tree_user
@dirs:  lda #1
        sta nav_d
@d:     lda nav_d
        cmp #D_COUNT
        bne :+
        PRINT "\---"
        jmp :++
:       PRINT "+---"
:       lda nav_d
        jsr print_dirname
        jsr newline
        lda nav_wide
        beq @nx
        lda nav_d
        sta it_dir
        cmp #D_COUNT
        beq :+
        lda #<tree_mid
        ldx #>tree_mid
        jsr tree_files
        jmp @nx
:       lda #<tree_end
        ldx #>tree_end
        jsr tree_files
@nx:    inc nav_d
        lda nav_d
        cmp #D_COUNT+1
        bne @d
        rts

; The files of folder it_dir, each after the prefix at X:A
tree_files:
        sta local0
        stx local1
        lda #0
        sta it_pos
tree_list:
@l:     jsr nav_get
        bcs @r
        jsr tree_prefix
        jsr print_dotted
        jsr newline
        jmp @l
@r:     rts

; C:\'s own files only (not its folders)
tree_user:
        sta local0
        stx local1
        lda #D_COUNT
        sta it_pos
        jmp tree_list

tree_prefix:
        lda local0
        sta ptr1
        lda local1
        sta ptr1+1
        jmp print_str
tree_bar: .byte "|   ", 0
tree_mid: .byte "|       ", 0
tree_end: .byte "        ", 0
tree_in:  .byte "    ", 0

; ---- type in a folder (bank 6: there is not room for it all in bank 7) -----
.segment "SHELL2"
; find_file: the file named in linebuf at ap ([NAME][.EXT], any case), in
; this folder: C clear and ent_* set, or C set (want_name 0: no name given)
find_file:
        jsr skip_sp             ; the name, upper case, as want_*
        ldy #0
        sty want_hasext
@n:     lda linebuf,x
        jsr name_end
        beq @pad
        cmp #'.'
        beq @dot
        cpy #8
        bcs :+
        jsr upcase
        sta want_name,y
        iny
:       inx
        bne @n
@dot:   inc want_hasext
        inx
@pad:   lda #0
:       cpy #8
        beq :+
        sta want_name,y
        iny
        bne :-
:       ldy #0                  ; the extension, if there is one
        lda want_hasext
        beq @epad
@e:     lda linebuf,x
        jsr name_end
        beq @epad
        cpy #3
        bcs :+
        jsr upcase
        sta want_ext,y
        iny
:       inx
        bne @e
@epad:  lda #' '
:       cpy #3
        beq @find
        sta want_ext,y
        iny
        bne :-

@find:  lda want_name
        bne :+
        sec                     ; no name
        rts
:       lda nav_cwd
        sta it_dir
        lda #0
        sta it_pos
@l:     jsr nav_get
        bcc :+
        rts                     ; carry set: none
:       ldx #7
:       lda ent_name,x
        cmp want_name,x
        bne @l
        dex
        bpl :-
        lda want_hasext
        beq @found
        ldx #2
:       lda ent_ext,x
        cmp want_ext,x
        bne @l
        dex
        bpl :-
@found: clc
        rts

; type NAME[.EXT]: what a file is, where it is in the ROM and its size; a
; command's help text, and where it is
cmd_vtype:
        jsr find_file
        bcc @found
        lda want_name
        bne :+
        PRINT {"type NAME.EXT", KEY_NL}
        rts
:       PRINT {"file not found", KEY_NL}
        rts
@found: lda ent_kind
        cmp #K_CMD
        bne @file
        ldx ent_ref             ; a command: its help text
        cpx #NCMDS
        bcs :+
        lda cmd_use_lo,x
        sta ptr1
        lda cmd_use_hi,x
        sta ptr1+1
        jsr print_str
        jmp @at
:       lda ent_ref
        sec
        sbc #NCMDS
        tay
        lda ext_use2_lo,y
        ldx ext_use2_hi,y
        jsr far_print_at
@at:    PRINT "starts at "
        jmp @where
@file:  lda ent_desc            ; what it is (bank 5)
        ldx ent_desc+1
        jsr far_print_at
        lda ent_extp            ; where it is: each extent
        sta local0
        lda ent_extp+1
        sta local1
        lda local0
        sta far_ptr
        lda local1
        sta far_ptr+1
        lda #FAR_BANK
        jsr far_byte
        sta local4              ; extents
        PRINT "in the ROM at:"
        lda local4
        cmp #2
        bcs :+
        jmp @one
:       jsr newline
@ext:   lda #5                  ; the next: bank, address, length
        clc
        adc local0
        sta local0
        bcc :+
        inc local1
:       lda local0              ; (local0 points 5 before it)
        sec
        sbc #4
        sta far_ptr
        lda local1
        sbc #0
        sta far_ptr+1
        lda #FAR_BANK
        ldy #5
        jsr far_read
        lda FAR_BUF
        ora #'0'
        jsr term_putc
        lda #':'
        jsr term_putc
        lda FAR_BUF+2           ; first address
        jsr print_hex8
        lda FAR_BUF+1
        jsr print_hex8
        lda #'-'
        jsr term_putc
        lda FAR_BUF+1           ; last: first + length - 1
        clc
        adc FAR_BUF+3
        sta num
        lda FAR_BUF+2
        adc FAR_BUF+4
        sta num+1
        lda num
        bne :+
        dec num+1
:       dec num
        jsr print_hex16
        lda local4
        cmp #2
        bcc :+
        jsr space               ; two to a line
        lda term_col
        cmp #20
        bcc :++
:       jsr newline
:       dec local4
        bne @ext
        lda term_col
        beq @size
        jsr newline
@size:  PRINT "size "
        lda ent_size
        sta num
        lda ent_size+1
        sta num+1
        jsr print_dec16
        PRINT {" bytes", KEY_NL}
        rts
@one:   jsr space
        lda #1                  ; one extent: on this line
        sta local4
        jmp @ext
@where: jsr print_where
        jmp newline
ext_use2_lo: .lobytes use_cd, use_date, use_tree, use_view
ext_use2_hi: .hibytes use_cd, use_date, use_tree, use_view
.segment "CODE2"
