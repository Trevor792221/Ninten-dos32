; ---------------------------------------------------------------------------
; More shell commands: file management, scripts, numbers, games.
; ---------------------------------------------------------------------------
.segment "SHELL"

; new FILE: create an empty file
cmd_new:
        jsr get_word
        bcc :+
        jmp no_name
:       jsr fs_find
        bcs @create
        jsr print_word
        PRINT {": already exists", KEY_NL}
        rts
@create:
        lda #0
        sta fsize
        sta fsize+1
        jsr fs_save
        bcc :+
        jmp save_error
:       PRINT "created "
        jsr print_word
        jsr newline
        PRINT "add text with: edit "
        jsr print_word
        jmp newline

no_name:
        PRINT {"file name?", KEY_NL}
        rts

; cp SRC DST: copy a file
cmd_cp:
        jsr load_arg
        bcs @r
        jsr get_word
        bcs no_name
        jmp save_file
@r:     rts

; mv OLD NEW: rename a file
cmd_mv:
        jsr get_word
        bcs no_name
        jsr fs_find
        bcc :+
        jmp err_notfound
:       stx fidx
        jsr get_word
        bcs no_name
        jsr fs_find
        bcs :+
        jsr print_word
        PRINT {": already exists", KEY_NL}
        rts
:       ldx fidx
        jsr fs_entry
        ldy #7                  ; byte 0 (the "in use" byte) written last
@n:     lda wordbuf,y
        sta (ptr0),y
        dey
        bpl @n
        PRINT {"renamed", KEY_NL}
        rts

; wc FILE: count lines, words and bytes
cmd_wc:
        jsr load_arg
        bcc :+
        rts
:       lda #0
        sta num2
        sta num2+1
        sta wc_words
        sta wc_words+1
        sta op                  ; 1 while inside a word
        jsr fbuf_start
@l:     lda frem
        ora frem+1
        beq @done
        ldy #0
        lda (fptr),y
        cmp #KEY_NL
        bne :+
        inc num2
        bne :+
        inc num2+1
:       cmp #' '+1
        bcs @inword
        lda #0
        sta op
        beq @adv
@inword:
        lda op
        bne @adv
        inc op
        inc wc_words
        bne @adv
        inc wc_words+1
@adv:   jsr fbuf_next
        jmp @l
@done:  lda num2
        sta num
        lda num2+1
        sta num+1
        jsr print_dec16
        PRINT " lines "
        lda wc_words
        sta num
        lda wc_words+1
        sta num+1
        jsr print_dec16
        PRINT " words "
        lda fsize
        sta num
        lda fsize+1
        sta num+1
        jsr print_dec16
        PRINT {" bytes", KEY_NL}
        rts

; fptr/frem = whole FILEBUF
fbuf_start:
        lda #<FILEBUF
        sta fptr
        lda #>FILEBUF
        sta fptr+1
        lda fsize
        sta frem
        lda fsize+1
        sta frem+1
        rts

; advance fptr by one byte, frem minus one
fbuf_next:
        inc fptr
        bne :+
        inc fptr+1
:       lda frem
        bne :+
        dec frem+1
:       dec frem
        rts

; grep WORD FILE: print the lines of FILE that contain WORD
cmd_grep:
        jsr get_word
        bcc :+
        PRINT {"grep WORD FILE", KEY_NL}
        rts
:       ldx #0                  ; keep the pattern
@cp:    lda wordbuf,x
        sta PATBUF,x
        beq :+
        inx
        cpx #8
        bne @cp
:       stx plen
        jsr load_arg
        bcc :+
        rts
:       lda #0
        sta cnt                 ; matches
        jsr fbuf_start
@line:  lda frem
        ora frem+1
        bne :+
        jmp @end
:       ldy #0                  ; op = line length (max 255)
@len:   cpy frem
        bne :+
        lda frem+1
        beq @gotlen
:       lda (fptr),y
        cmp #KEY_NL
        beq @gotlen
        iny
        bne @len
        dey
@gotlen:
        sty op
        ldx #0                  ; idx = candidate start
@try:   txa
        clc
        adc plen
        bcs @skip
        cmp op
        beq :+
        bcs @skip
:       stx idx
        ldy #0
@cmp:   cpy plen
        beq @match
        sty tmp2
        tya
        clc
        adc idx
        tay
        lda (fptr),y
        ldy tmp2
        cmp PATBUF,y
        bne @no
        iny
        bne @cmp
@no:    ldx idx
        inx
        bne @try
        beq @skip
@match: inc cnt
        ldy #0
@pr:    cpy op
        beq :+
        lda (fptr),y
        jsr term_putc
        iny
        bne @pr
:       jsr newline
@skip:  ldx op                  ; advance past the line and its newline
        cpx #255                ; (an over-long line is consumed in pieces)
        beq @adv
        inx
@adv:   txa
        beq @line2
        lda frem
        ora frem+1
        beq @line2
        txa
        pha
        jsr fbuf_next
        pla
        tax
        dex
        jmp @adv
@line2: jmp @line
@end:   lda cnt
        bne :+
        PRINT {"no match", KEY_NL}
:       rts

; ---- scripts ----------------------------------------------------------------

; sh FILE: run each line of FILE as a command ('#' starts a comment)
cmd_sh:
        jsr get_word
        bcc run_script_named
        jmp no_name

; Run the script named in wordbuf
run_script_named:
        lda sh_on
        beq :+
        PRINT {"scripts cannot nest", KEY_NL}
        rts
:       jsr fs_find
        bcc :+
        jmp err_notfound
:       jsr fs_load
        lda fsize+1             ; must fit SCRIPTBUF
        cmp #>SCRIPTMAX
        bcc @fits
        bne @big
        lda fsize
        cmp #<SCRIPTMAX
        bcc @fits
        beq @fits
@big:   PRINT {"script too big (max 448)", KEY_NL}
        rts
@fits:  jsr fbuf_start          ; copy FILEBUF -> SCRIPTBUF
        lda #<SCRIPTBUF
        sta sh_ptr
        lda #>SCRIPTBUF
        sta sh_ptr+1
@copy:  lda frem
        ora frem+1
        beq @run
        ldy #0
        lda (fptr),y
        sta (sh_ptr),y
        inc sh_ptr
        bne :+
        inc sh_ptr+1
:       jsr fbuf_next
        jmp @copy
@run:   lda #<SCRIPTBUF
        sta sh_ptr
        lda #>SCRIPTBUF
        sta sh_ptr+1
        lda fsize
        sta sh_rem
        lda fsize+1
        sta sh_rem+1
        lda #1
        sta sh_on
@next:  lda sh_rem
        ora sh_rem+1
        beq @done
        jsr pad_pop             ; B aborts a running script
        and #BTN_B
        beq :+
        PRINT {"script stopped", KEY_NL}
        jmp @done
:       ldx #0
@ch:    lda sh_rem
        ora sh_rem+1
        beq @eol
        ldy #0
        lda (sh_ptr),y
        inc sh_ptr
        bne :+
        inc sh_ptr+1
:       pha
        lda sh_rem
        bne :+
        dec sh_rem+1
:       dec sh_rem
        pla
        cmp #KEY_NL
        beq @eol
        cpx #LINE_MAX
        bcs @ch
        sta linebuf,x
        inx
        bne @ch
@eol:   lda #0
        sta linebuf,x
        lda linebuf
        cmp #'#'
        beq @next
        jsr execute
        jmp @next
@done:  lda #0
        sta sh_on
        rts

; Boot hook: run the file "autorun" unless a button is held
autorun:
        lda pad_cur
        bne @skip
        ldx #8
        lda #0
@z:     sta wordbuf,x
        dex
        bpl @z
        ldx #6
@c:     lda str_autorun,x
        sta wordbuf,x
        dex
        bpl @c
        jsr fs_find
        bcs @skip
        PRINT {"running autorun", KEY_NL}
        jmp run_script_named
@skip:  rts

; wait N: pause for N seconds (handy in scripts)
cmd_wait:
        jsr parse_dec
        bcc :+
        PRINT {"wait SECONDS", KEY_NL}
        rts
:       lda num+1
        beq :+
        lda #255
        sta num
:       lda num
        beq @r
        lda fps
        jsr sleep
        dec num
        jmp :-
@r:     rts

; ---- numbers ------------------------------------------------------------------

; hex N: decimal -> hex
cmd_hex:
        jsr parse_dec
        bcc :+
        PRINT {"hex NUMBER", KEY_NL}
        rts
:       lda #'$'
        jsr term_putc
        jsr print_hex16
        jmp newline

; dec N: hex -> decimal
cmd_dec:
        jsr parse_hex
        bcc :+
        PRINT {"dec HEXNUMBER", KEY_NL}
        rts
:       jsr print_dec16
        jmp newline

; 16-bit Galois LFSR; key-press timing is mixed into rng by getkey
rand16:
        lda rng
        ora rng+1
        bne :+
        lda frame_lo
        ora #1
        sta rng
:       ldx #8
@l:     asl rng
        rol rng+1
        bcc :+
        lda rng
        eor #$2D
        sta rng
:       dex
        bne @l
        rts

; tmp0/tmp1 = random number below num (num must be non-zero)
rand_below:
        jsr rand16
        lda rng
        sta num2
        lda rng+1
        sta num2+1
        jmp div16

; rand [N]: random number 0..N-1 (default 100)
cmd_rand:
        jsr parse_dec
        bcs @def
        lda num
        ora num+1
        bne @go
@def:   lda #100
        sta num
        lda #0
        sta num+1
@go:    jsr rand_below
        lda tmp0
        sta num
        lda tmp1
        sta num+1
        jsr print_dec16
        jmp newline

; guess: guess a number from 1 to 100
cmd_guess:
        lda #100
        sta num
        lda #0
        sta num+1
        jsr rand_below
        ldx tmp0
        inx
        stx gtarget
        lda #0
        sta gtries
        PRINT {"I picked 1-100. q quits", KEY_NL}
@loop:  PRINT "guess? "
        jsr readline
        lda linebuf
        cmp #'q'
        bne :+
        PRINT "it was "
        lda gtarget
        jsr print_dec8
        jmp newline
:       lda #0
        sta ap
        jsr parse_dec
        bcs @loop
        inc gtries
        lda num+1
        bne @high
        lda num
        cmp gtarget
        beq @win
        bcs @high
        PRINT {"too low", KEY_NL}
        jmp @loop
@high:  PRINT {"too high", KEY_NL}
        jmp @loop
@win:   PRINT "got it in "
        lda gtries
        jsr print_dec8
        PRINT {" tries!", KEY_NL}
        rts

; help [CMD]
cmd_help:
        jsr get_word
        bcc @one
        lda #<str_help
        sta ptr1
        lda #>str_help
        sta ptr1+1
        jmp help_all            ; v1.7: jmp print_str (nav.s)
@one:   jsr help_find           ; v1.7: jsr find_cmd
        bcc :+
        PRINT {"no such command", KEY_NL}
        rts
:       lda cmd_use_lo,x
        sta ptr1
        lda cmd_use_hi,x
        sta ptr1+1
        jmp print_str
