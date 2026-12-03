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
.include "sizes.inc"

.segment "CODE2"                ; the code in bank 7, the text in bank 6

D_ROOT    = 0
D_SYSTEM  = 1
D_BIN     = 2
D_APPS    = 3
D_DIAG    = 4
D_COUNT   = 4                   ; folders in C:\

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

NCMDS = (cmd_lo - cmd_names - 1) / 8    ; v1.7's command table

.macro VFILE name, ext, size, desc
        .byte name
        .res 8 - .strlen(name), 0
        .byte ext
        .word size, desc
        .byte 0
.endmacro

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

; ---- command lookup ----------------------------------------------------------
; v1.7's execute calls this in place of find_cmd.  dir is ours everywhere;
; outside C:\, ls is too, cat and type show the folder's files, and what
; would read or write your files is refused.
find_cmd2:
        jsr find_cmd
        bcs @r                  ; not a command: ext_command
        stx nav_x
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
        .repeat 17                    ; wait .. reboot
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
@apps:  lda nav_cwd             ; a program, by name, in its folder
        cmp #D_APPS
        bne @diag
        ldx #0
@p:     lda prog_names,x
        beq @no
        ldy #0
:       lda prog_names,x
        cmp wordbuf,y
        bne @np
        inx
        iny
        cpy #8
        bne :-
        lda #0                  ; v1.7's run, from the start of the line
        sta ap
        pla
        pla
        jmp cmd_run
@np:    txa
        and #$F8
        clc
        adc #8
        tax
        bne @p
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

; ---- help ---------------------------------------------------------------------
; v1.7's help list, and a line for ours
help_all:
        jsr print_str
        PRINT {"dirs:  cd dir tree date", KEY_NL}
        rts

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
@say:   lda ext_use_lo,x
        sta ptr1
        lda ext_use_hi,x
        sta ptr1+1
        pla                     ; past v1.7's help
        pla
        jmp print_str
@n:     inx
        cpx #4
        bne @w
        sec
        rts

ext_dir:  .byte "dir", 0
ext_use_word_lo: .lobytes ext_cd, ext_tree, ext_date, ext_dir
ext_use_word_hi: .hibytes ext_cd, ext_tree, ext_date, ext_dir
use_cd:   .byte "cd [PATH]", KEY_NL, "change folder: cd system,", KEY_NL
          .byte "cd .., cd \ (the top), cd \bin", KEY_NL, "alone: show where you are", KEY_NL, 0
use_tree: .byte "tree [/f]", KEY_NL, "show the folders (/f: with", KEY_NL
          .byte "the files in them)", KEY_NL, 0
use_date: .byte "date", KEY_NL, "the date and the time, from a", KEY_NL
          .byte "nesp32 on controller port 2", KEY_NL, 0
use_dir:  .byte "dir [/w]", KEY_NL, "list this folder (/w: wide)", KEY_NL, 0
ext_use_lo: .lobytes use_cd, use_tree, use_date, use_dir
ext_use_hi: .hibytes use_cd, use_tree, use_date, use_dir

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

; ---- the files of a folder, one at a time -------------------------------------
; it_dir, it_pos: the next entry into ent_*, C clear; C set at the end.
nav_get:
        lda it_dir
        bne :+
        jmp @root
:       cmp #D_BIN
        bne :+
        jmp @bin
:       tax                     ; a fixed folder
        lda vdir_lo-1,x
        sta ptr0
        lda vdir_hi-1,x
        sta ptr0+1
        lda it_pos
        asl a
        asl a
        asl a
        asl a
        tay
        lda (ptr0),y
        bne :+
        sec
        rts
:       ldx #0
:       lda (ptr0),y            ; name and ext
        sta ent_name,x
        iny
        inx
        cpx #11
        bne :-
        lda (ptr0),y
        sta ent_size
        iny
        lda (ptr0),y
        sta ent_size+1
        iny
        lda (ptr0),y
        sta ent_desc
        iny
        lda (ptr0),y
        sta ent_desc+1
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
@user:  sec                     ; your files: directory entry it_pos - 4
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
        lda #K_USER
        sta ent_kind
        clc
        rts

@bin:   lda it_pos              ; v1.7's commands, then ours
        cmp #NCMDS+3
        bcc :+
        rts                     ; carry set
:       sta ent_ref
        cmp #NCMDS
        bcs @ours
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
@cmd:   ldy #0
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
ext_cmd_cd:   .byte "cd", 0, 0, 0, 0, 0, 0
ext_cmd_date: .byte "date", 0, 0, 0, 0
ext_cmd_tree: .byte "tree", 0, 0, 0, 0
ext_cmd_lo: .lobytes ext_cmd_cd, ext_cmd_date, ext_cmd_tree
ext_cmd_hi: .hibytes ext_cmd_cd, ext_cmd_date, ext_cmd_tree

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
        jsr num8
        lda #3
        jsr print_dec_w
        PRINT " File(s) "
        lda nav_total
        sta num
        lda nav_total+1
        sta num+1
        lda #6
        jsr print_dec_w
        PRINT {" bytes", KEY_NL}
        lda nav_dirs
        jsr num8
        lda #3
        jsr print_dec_w
        PRINT " Dir(s)  "
        jsr fs_free_count
        jsr blocks_to_bytes
        lda #6
        jsr print_dec_w
        PRINT {" bytes free", KEY_NL}
        rts

; "KERNEL   SYS    1793", "SYSTEM       <DIR>", "notes            27"
print_entry:
        jsr print_name8
        jsr space
        jsr print_ext3
        lda ent_kind
        cmp #K_DIR
        bne :+
        PRINT {"   <DIR>", KEY_NL}
        rts
:       cmp #K_CMD
        bne :+
        PRINT {"   <CMD>", KEY_NL}
        rts
:       lda ent_size
        sta num
        lda ent_size+1
        sta num+1
        lda #8
        jsr print_dec_w
        jmp newline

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

num8:
        sta num
        lda #0
        sta num+1
        rts

; Print num in A columns, right aligned (num is lost)
print_dec_w:
        sta tmp1
        ldx #5                  ; digits: 5, less one for each power of ten
        ldy #0                  ; (10000 1000 100 10) num is below
@p:     lda num+1
        cmp pow10_hi,y
        bcc @less
        bne @done
        lda num
        cmp pow10_lo,y
        bcs @done
@less:  dex
        iny
        cpy #4
        bne @p
@done:  stx tmp0
        lda tmp1
        sec
        sbc tmp0
        beq @num
        bcc @num
        tax
:       jsr space
        dex
        bne :-
@num:   jmp print_dec16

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

; ---- type in a folder -------------------------------------------------------
; type NAME[.EXT]: what a file is, and its size; a command's help text
cmd_vtype:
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
        PRINT {"type NAME.EXT", KEY_NL}
        rts
:       lda nav_cwd
        sta it_dir
        lda #0
        sta it_pos
@l:     jsr nav_get
        bcc :+
        jmp @none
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
        jmp print_str
:       lda ent_ref
        sec
        sbc #NCMDS
        tax
        lda cmd_use2_lo,x
        sta ptr1
        lda cmd_use2_hi,x
        sta ptr1+1
        jmp print_str
@file:  lda ent_desc
        sta ptr1
        lda ent_desc+1
        sta ptr1+1
        jsr print_str
        PRINT "size "
        lda ent_size
        sta num
        lda ent_size+1
        sta num+1
        jsr print_dec16
        PRINT {" bytes of ROM", KEY_NL}
        rts
@none:  PRINT {"file not found", KEY_NL}
        rts
cmd_use2_lo: .lobytes use_cd, use_date, use_tree
cmd_use2_hi: .hibytes use_cd, use_date, use_tree

; ---- what is in the folders -----------------------------------------------------
.segment "SHELL2"
vdir_lo: .lobytes vdir_system, 0, vdir_apps, vdir_diag
vdir_hi: .hibytes vdir_system, 0, vdir_apps, vdir_diag

vdir_system:
        VFILE "KERNEL",   "SYS", SZ_KERNEL,   ds_kernel
        VFILE "POST",     "SYS", SZ_POST,     ds_post
        VFILE "BOOT",     "SYS", SZ_BOOT,     ds_boot
        VFILE "BIOS",     "SYS", SZ_BIOS,     ds_bios
        VFILE "VIDEO",    "SYS", SZ_VIDEO,    ds_video
        VFILE "CONSOLE",  "SYS", SZ_CONSOLE,  ds_console
        VFILE "KEYBOARD", "SYS", SZ_KEYBOARD, ds_keyboard
        VFILE "FAMIKEY",  "SYS", SZ_FAMIKEY,  ds_famikey
        VFILE "NESP32",   "SYS", SZ_NESP32,   ds_nesp32
        VFILE "FS",       "SYS", SZ_FS,       ds_fs
        VFILE "TAPE",     "SYS", SZ_TAPE,     ds_tape
        VFILE "SHELL",    "SYS", SZ_SHELL,    ds_shell
        VFILE "CLOCK",    "SYS", SZ_CLOCK,    ds_clock
        VFILE "FONT",     "CHR", SZ_FONT,     ds_font
        VFILE "STRINGS",  "DAT", SZ_STRINGS,  ds_strings
        .byte 0
vdir_apps:
        VFILE "BASIC",    "EXE", SZ_BASIC,    ds_basic
        VFILE "SPIN",     "PRG", SZ_SPIN,     ds_spin
        VFILE "COUNT",    "PRG", SZ_COUNT,    ds_count
        VFILE "TUNE",     "PRG", SZ_TUNE,     ds_tune
        VFILE "BALL",     "PRG", SZ_BALL,     ds_ball
        .byte 0
vdir_diag:
        VFILE "NESDIAG",  "NES", SZ_NESDIAG,  ds_nesdiag
        .byte 0

ds_kernel:   .byte "tasks, the scheduler, the NMI,", KEY_NL, "the controller and the clock", KEY_NL, 0
ds_post:     .byte "power-on self test: RAM, the", KEY_NL, "cartridge's RAM and the CPU", KEY_NL, 0
ds_boot:     .byte "the boot screen", KEY_NL, 0
ds_bios:     .byte "BIOS setup, date and ver", KEY_NL, 0
ds_video:    .byte "the screen: rows and sprites", KEY_NL, 0
ds_console:  .byte "the 30x18 terminal", KEY_NL, 0
ds_keyboard: .byte "on-screen keyboard and the", KEY_NL, "line editor", KEY_NL, 0
ds_famikey:  .byte "Family BASIC keyboard driver", KEY_NL, 0
ds_nesp32:   .byte "the nesp32 link on port 2 and", KEY_NL, "the network clock", KEY_NL, 0
ds_fs:       .byte "the disk: files kept in the", KEY_NL, "cartridge's battery RAM", KEY_NL, 0
ds_tape:     .byte "Famicom Data Recorder", KEY_NL, 0
ds_shell:    .byte "the command line, its", KEY_NL, "commands (C:\BIN) and folders", KEY_NL, 0
ds_clock:    .byte "the status bar clock: task 2", KEY_NL, 0
ds_font:     .byte "the 8x8 font, put in CHR-RAM", KEY_NL, "at power-on", KEY_NL, 0
ds_strings:  .byte "messages, help and tables", KEY_NL, 0
ds_basic:    .byte "integer BASIC. type basic", KEY_NL, 0
ds_spin:     .byte "a spinner. type spin", KEY_NL, 0
ds_count:    .byte "a counter. type count", KEY_NL, 0
ds_tune:     .byte "music. type tune", KEY_NL, 0
ds_ball:     .byte "a bouncing ball. type ball", KEY_NL, 0
ds_nesdiag:  .byte "NES-Diag 1.0 hardware test.", KEY_NL, "type nesdiag; RESET returns", KEY_NL, 0
