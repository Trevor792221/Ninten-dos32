; ---------------------------------------------------------------------------
; BASIC: a small integer BASIC interpreter, run by the shell's "basic"
; command.
;
;   * The program is plain text in FILEBUF ("10 print x", one line per
;     newline, sorted by line number), so SAVE and LOAD are ordinary files
;     and a program can also be written with "edit".
;   * It is interpreted straight from the text.  Values are signed 16-bit
;     integers, variables are the letters A-Z.
;   * State is in zero page $80-$FF (see nesos.inc); the GOSUB and FOR
;     stacks sit at the top of FILEBUF, above the BAS_MAX bytes a program
;     may use.
;
; Statements:  PRINT (?)  LET  IF..THEN  GOTO  GOSUB  RETURN  FOR..TO..STEP
;              NEXT  END  STOP  REM (')  INPUT  CLS  POKE  WAIT  RUN  LIST
;              NEW  SAVE  LOAD  CSAVE  CLOAD  BYE
; Functions:   RND(n)  ABS(n)  PEEK(addr)  PAD(0)
; SELECT stops a running program.
; Operators:   + - * / %  = <> < <= > >=  ( )
; ---------------------------------------------------------------------------
.segment "BASIC"

BAS_MAX   = $03A0                 ; program bytes
BGSTK     = FILEBUF + BAS_MAX     ; GOSUB stack: 8 x (text ptr, line)
BG_MAX    = 8
BFSTK     = BGSTK + BG_MAX * 4    ; FOR stack: 6 x 9 bytes
BF_MAX    = 6
BF_SIZE   = 9                     ; var, limit, step, text ptr, line
BV_MAX    = 3                     ; ( nesting
BVSTK_SZ  = $100 - bvstk

; error numbers (index into berr_lo/hi)
E_SYNTAX  = 0
E_LINE    = 1
E_DIV0    = 2
E_MEM     = 3
E_RETURN  = 4
E_NEXT    = 5
E_DEEP    = 6
E_NAME    = 7
E_FILE    = 8
E_BIG     = 9

.macro BERR n
        ldx #n
        jmp berr
.endmacro

; ---- entry ------------------------------------------------------------------
; basic          start the BASIC prompt with an empty program
; basic FILE     run FILE, then return to the shell
cmd_basic:
        tsx
        stx bsp
        stx brsp
        lda #0
        sta brun
        sta bmode
        sta fsize
        sta fsize+1
        jsr bclear
        jsr get_word
        bcs @prompt
        lda #1
        sta bmode
        jsr bload_named
        jmp bas_run
@prompt:
        PRINT {"NES BASIC  928 bytes free", KEY_NL}
        PRINT {"bye returns to the shell", KEY_NL}
bas_prompt:
        PRINT "] "
        jsr readline
        ldx #0
@sp:    lda linebuf,x
        cmp #' '
        bne :+
        inx
        bne @sp
:       cmp #0
        beq bas_prompt
        sec
        sbc #'0'
        cmp #10
        bcs @direct
        jsr bas_edit
        jmp bas_prompt
@direct:
        jsr bas_direct
        jmp bas_prompt

; Run linebuf as a direct-mode statement.  The line is copied to PATBUF
; first because INPUT reuses linebuf.
bas_direct:
        ldx #31
@c:     lda linebuf,x
        sta PATBUF,x
        dex
        bpl @c
        lda #<PATBUF
        sta bp
        lda #>PATBUF
        sta bp+1
        lda #0
        sta bcur
        sta bcur+1
        sta brun
        tsx
        stx brsp
        jmp bas_stmts

; ---- program execution -------------------------------------------------------
; RUN: clear variables and start at the first line.
bas_run:
        jsr bclear
        lda #<FILEBUF
        sta bp
        lda #>FILEBUF
        sta bp+1
        ; fall through
bas_go:                         ; continue running at bp (start of a line)
        lda #1
        sta brun
        ldx brsp
        txs
bas_line:
        jsr pad_pop             ; SELECT stops the program (B is
        and #BTN_SELECT         ; free for games that read PAD)
        beq :+
        PRINT "break"
        jsr bat_line
        jmp bas_end
:       jsr bendp               ; past the last line?
        lda bp
        cmp ptr1
        lda bp+1
        sbc ptr1+1
        bcs bas_end
        lda #0
        sta bcur
        sta bcur+1
        jsr bskip
        jsr bisdigit
        bcs :+
        jsr bnum
        lda bacc
        sta bcur
        lda bacc+1
        sta bcur+1
:       jsr bas_stmts
        jsr bpeek               ; 0: back in a direct-mode line
        beq bas_end
        jsr binc                ; skip the newline
        jmp bas_line

bas_end:
        lda #0
        sta brun
        sta bvsp
        sta bdepth
        ldx bsp
        txs
        lda bmode
        beq :+
        rts                     ; "basic FILE": back to the shell
:       jmp bas_prompt

; Execute statements from bp up to the end of the line.  bp is left on the
; terminating 0 or newline.
bas_stmts:
@next:  jsr bskip
        beq @eol
        cmp #KEY_NL
        beq @eol
        cmp #':'
        bne :+
        jsr binc
        jmp @next
:       ldx #0
@kw:    lda bkw_lo,x
        sta ptr1
        lda bkw_hi,x
        sta ptr1+1
        txa
        pha
        jsr bmatch
        pla
        tax
        bcc @found
        inx
        cpx #BKW_COUNT
        bne @kw
        jsr bpeek               ; no keyword: "A = 1"
        jsr bisletter
        bcs bsyntax
        jsr stmt_let
        jmp @next
@found: jsr bdispatch
        jmp @next
@eol:   rts
bdispatch:                      ; jump to statement handler X
        lda bst_hi,x
        pha
        lda bst_lo,x
        pha
        rts

bsyntax:
        BERR E_SYNTAX

; Print " in LINE" when a program is running, then a newline.
bat_line:
        lda brun
        beq :+
        lda bcur
        ora bcur+1
        beq :+
        PRINT " in "
        lda bcur
        sta num
        lda bcur+1
        sta num+1
        jsr print_dec16
:       jmp newline

; X = error number.  Report it and stop.
berr:
        lda berr_lo,x
        sta ptr1
        lda berr_hi,x
        sta ptr1+1
        lda #'?'
        jsr term_putc
        jsr print_str
        jsr bat_line
        jmp bas_end

; ---- statements --------------------------------------------------------------
stmt_print:
@item:  jsr bskip
        jsr biseos
        beq @nl
        cmp #'"'
        bne @expr
        jsr binc
@str:   jsr bpeek
        beq @sep
        cmp #KEY_NL
        beq @sep
        jsr binc
        cmp #'"'
        beq @sep
        jsr term_putc
        jmp @str
@expr:  jsr bexpr
        jsr bprint_num
@sep:   jsr bskip
        cmp #';'
        beq @semi
        cmp #','
        beq @tab
        jsr biseos
        beq @nl
        jmp bsyntax
@tab:   lda #' '
        jsr term_putc
        lda term_col
        and #7
        bne @tab
@semi:  jsr binc
        jsr bskip
        jsr biseos
        bne @item
        rts
@nl:    jmp newline

stmt_let:
        jsr bgetvar
        stx bvar
        jsr bexpect_eq
        jsr bexpr
        ldx bvar
        lda bacc
        sta bvars,x
        lda bacc+1
        sta bvars+1,x
        rts

stmt_if:
        jsr bexpr
        lda bacc
        ora bacc+1
        beq stmt_rem            ; false: skip the rest of the line
        lda #<bk_then
        sta ptr1
        lda #>bk_then
        sta ptr1+1
        jsr bmatch
        jsr bskip
        jsr bisdigit
        bcc stmt_goto           ; IF .. THEN 100
        rts                     ; IF .. THEN statement

stmt_rem:
@l:     jsr bpeek
        beq @r
        cmp #KEY_NL
        beq @r
        jsr binc
        jmp @l
@r:     rts

stmt_goto:
        jsr bexpr
bgoto:                          ; jump to line bacc
        jsr bfind
        bcs :+
        jmp bas_go
:       BERR E_LINE

stmt_gosub:
        jsr bexpr
        lda bgsp
        cmp #BG_MAX
        bcc :+
        BERR E_DEEP
:       asl a
        asl a
        tax
        lda bp                  ; return to the rest of this line
        sta BGSTK,x
        lda bp+1
        sta BGSTK+1,x
        lda bcur
        sta BGSTK+2,x
        lda bcur+1
        sta BGSTK+3,x
        inc bgsp
        jmp bgoto

stmt_return:
        lda bgsp
        bne :+
        BERR E_RETURN
:       dec bgsp
        lda bgsp
        asl a
        asl a
        tax
        lda BGSTK,x
        sta bp
        lda BGSTK+1,x
        sta bp+1
        lda BGSTK+2,x
        sta bcur
        lda BGSTK+3,x
        sta bcur+1
        rts

; FOR V = start TO limit [STEP step]
stmt_for:
        jsr stmt_let
        lda #<bk_to
        sta ptr1
        lda #>bk_to
        sta ptr1+1
        jsr bmatch
        bcc :+
        jmp bsyntax
:       jsr bexpr               ; limit
        jsr bvpush
        lda #1
        sta bacc
        lda #0
        sta bacc+1
        lda #<bk_step
        sta ptr1
        lda #>bk_step
        sta ptr1+1
        jsr bmatch
        bcs :+
        jsr bexpr
:       jsr bvpop               ; bt = limit, bacc = step
        lda bvar                ; a FOR on the same variable replaces it
        jsr bffind
        bcs :+
        stx bfsp
:       lda bfsp
        cmp #BF_MAX
        bcc :+
        BERR E_DEEP
:       jsr bframe
        lda bvar
        sta BFSTK,x
        lda bt
        sta BFSTK+1,x
        lda bt+1
        sta BFSTK+2,x
        lda bacc
        sta BFSTK+3,x
        lda bacc+1
        sta BFSTK+4,x
        lda bp
        sta BFSTK+5,x
        lda bp+1
        sta BFSTK+6,x
        lda bcur
        sta BFSTK+7,x
        lda bcur+1
        sta BFSTK+8,x
        inc bfsp
        rts

; NEXT [V]
stmt_next:
        lda bfsp
        beq @err
        jsr bskip
        jsr bisletter
        bcs @top
        jsr bgetvar
        txa
        jsr bffind              ; drop inner loops
        bcs @err
        inx
        stx bfsp
@top:   ldx bfsp
        dex
        txa
        jsr bframe
        ldy BFSTK,x             ; Y = variable
        clc                     ; v = v + step
        lda bvars,y
        adc BFSTK+3,x
        sta bvars,y
        sta bacc
        lda bvars+1,y
        adc BFSTK+4,x
        sta bvars+1,y
        sta bacc+1
        lda BFSTK+1,x           ; bt = limit
        sta bt
        lda BFSTK+2,x
        sta bt+1
        lda BFSTK+4,x
        bmi @down
        jsr bcmp                ; up: loop while limit >= v
        bcs @again
        bcc @done
@down:  jsr bcmp                ; down: loop while limit <= v
        bcc @again
        beq @again
@done:  dec bfsp
        rts
@again: lda BFSTK+5,x
        sta bp
        lda BFSTK+6,x
        sta bp+1
        lda BFSTK+7,x
        sta bcur
        lda BFSTK+8,x
        sta bcur+1
        rts
@err:   BERR E_NEXT

; INPUT ["prompt";] V
stmt_input:
        jsr bskip
        cmp #'"'
        bne @var
        jsr stmt_print_str
@var:   jsr bgetvar
        stx bvar
@ask:   PRINT "? "
        jsr readline
        lda bp                  ; parse linebuf with bp, then put bp back
        pha
        lda bp+1
        pha
        lda #<linebuf
        sta bp
        lda #>linebuf
        sta bp+1
        jsr bskip
        cmp #'-'
        php
        bne :+
        jsr binc
:       jsr bpeek
        jsr bisdigit
        bcs @bad
        jsr bnum
        plp
        bne :+
        jsr bneg
:       pla
        sta bp+1
        pla
        sta bp
        ldx bvar
        lda bacc
        sta bvars,x
        lda bacc+1
        sta bvars+1,x
        rts
@bad:   plp
        pla
        sta bp+1
        pla
        sta bp
        PRINT {"number please", KEY_NL}
        jmp @ask

; Print a "string" at bp, then skip a ; or , after it.
stmt_print_str:
        jsr binc
@l:     jsr bpeek
        beq @e
        cmp #KEY_NL
        beq @e
        jsr binc
        cmp #'"'
        beq @e
        jsr term_putc
        jmp @l
@e:     jsr bskip
        cmp #';'
        beq :+
        cmp #','
        bne @r
:       jsr binc
@r:     rts

stmt_cls:
        jmp term_clear

; POKE addr, value -- RAM ($0000-$1FFF) and WRAM ($6000-$7FFF) only
stmt_poke:
        jsr bexpr
        jsr bvpush
        jsr bskip
        cmp #','
        beq :+
        jmp bsyntax
:       jsr binc
        jsr bexpr
        jsr bvpop
        lda bt+1
        cmp #$20
        bcc @ok
        cmp #$60
        bcc @r
        cmp #$80
        bcs @r
@ok:    ldy #0
        lda bacc
        sta (bt),y
@r:     rts

; WAIT n -- pause n frames (1-255)
stmt_wait:
        jsr bexpr
        lda bacc+1
        beq :+
        lda #255
        sta bacc
:       lda bacc
        jmp sleep

stmt_list:
        jmp print_filebuf

stmt_new:
        lda #0
        sta fsize
        sta fsize+1
        jsr bclear
        jmp bas_end

stmt_save:
        jsr bgetname
        jmp save_file

stmt_load:
        jsr bgetname
        jsr bload_named
        PRINT {"loaded", KEY_NL}
        jmp bas_end

; CSAVE name: save the program to the data recorder
stmt_csave:
        jsr bgetname
        jmp tape_save

; CLOAD [name]: load a program from the data recorder
stmt_cload:
        ldx #8
        lda #0
:       sta wordbuf,x
        dex
        bpl :-
        jsr bskip
        jsr biseos
        beq :+
        jsr bgetname
:       jsr tape_load
        bcs @r
        jsr bfit
        PRINT {"loaded", KEY_NL}
@r:     jmp bas_end

stmt_bye:
        ldx bsp
        txs
        rts

; ---- expressions ---------------------------------------------------------
; bacc = value of the expression at bp.
bexpr:
        jsr bsum
        jsr bskip
        ldx #2                  ; outcome mask: 1 <, 2 =, 4 >
        cmp #'='
        beq @op1
        ldx #1
        cmp #'<'
        beq @lt
        ldx #4
        cmp #'>'
        beq @gt
        rts
@lt:    jsr binc
        jsr bpeek
        ldy #3
        cmp #'='
        beq @op2
        ldy #5
        cmp #'>'
        beq @op2
        bne @op0
@gt:    jsr binc
        jsr bpeek
        ldy #6
        cmp #'='
        beq @op2
        bne @op0
@op2:   tya
        tax
@op1:   jsr binc
@op0:   txa
        pha
        jsr bvpush
        jsr bsum
        jsr bvpop               ; bt = left
        jsr bcmp                ; outcome of left vs right
        bcc @less
        beq @same
        lda #4
        bne @have
@less:  lda #1
        bne @have
@same:  lda #2
@have:  sta tmp0
        pla
        and tmp0
        beq :+
        lda #1
:       sta bacc
        lda #0
        sta bacc+1
        rts

; + and -
bsum:
        jsr bterm
@l:     jsr bskip
        cmp #'+'
        beq @op
        cmp #'-'
        beq @op
        rts
@op:    pha
        jsr binc
        jsr bvpush
        jsr bterm
        jsr bvpop
        pla
        cmp #'+'
        bne @sub
        clc
        lda bt
        adc bacc
        sta bacc
        lda bt+1
        adc bacc+1
        sta bacc+1
        jmp @l
@sub:   sec
        lda bt
        sbc bacc
        sta bacc
        lda bt+1
        sbc bacc+1
        sta bacc+1
        jmp @l

; * / %
bterm:
        jsr bfactor
@l:     jsr bskip
        cmp #'*'
        beq @op
        cmp #'/'
        beq @op
        cmp #'%'
        beq @op
        rts
@op:    pha
        jsr binc
        jsr bvpush
        jsr bfactor
        jsr bvpop
        pla
        cmp #'*'
        bne @div
        lda bt
        sta num2
        lda bt+1
        sta num2+1
        lda bacc
        sta num
        lda bacc+1
        sta num+1
        jsr mul16
        jmp @res
@div:   sta local0              ; operator
        lda bacc
        ora bacc+1
        bne :+
        BERR E_DIV0
:       lda bt+1                ; signs: quotient and remainder
        eor bacc+1
        sta local1
        lda bt+1
        sta local2
        jsr babs
        lda bacc
        sta num
        lda bacc+1
        sta num+1
        lda bt
        sta bacc
        lda bt+1
        sta bacc+1
        jsr babs
        lda bacc
        sta num2
        lda bacc+1
        sta num2+1
        jsr div16
        lda local0
        cmp #'%'
        beq @mod
        lda num2
        sta bacc
        lda num2+1
        sta bacc+1
        lda local1
        jmp @sign
@mod:   lda tmp0
        sta bacc
        lda tmp1
        sta bacc+1
        lda local2
@sign:  bpl :+
        jsr bneg
:       jmp @l
@res:   lda num
        sta bacc
        lda num+1
        sta bacc+1
        jmp @l

bfactor:
        jsr bskip
        cmp #'-'
        bne :+
        jsr binc
        jsr bfactor
        jmp bneg
:       cmp #'('
        bne :+
        jsr binc
        jmp bparen
:       jsr bisdigit
        bcs :+
        jmp bnum
:       ldx #0                  ; functions
@fn:    lda bfn_lo,x
        sta ptr1
        lda bfn_hi,x
        sta ptr1+1
        txa
        pha
        jsr bmatch
        pla
        tax
        bcc @call
        inx
        cpx #BFN_COUNT
        bne @fn
        jsr bgetvar             ; a variable
        lda bvars,x
        sta bacc
        lda bvars+1,x
        sta bacc+1
        rts
@call:  txa
        pha
        jsr bparen
        pla
        tax
        lda bfx_hi,x
        pha
        lda bfx_lo,x
        pha
        rts

; Expression up to ")", the "(" already read.
bparen:
        inc bdepth
        lda bdepth
        cmp #BV_MAX+1
        bcc :+
        BERR E_DEEP
:       jsr bexpr
        jsr bskip
        cmp #')'
        beq :+
        jmp bsyntax
:       jsr binc
        dec bdepth
        rts

fn_rnd:
        lda bacc+1
        bmi @zero
        ora bacc
        beq @zero
        lda bacc
        sta num
        lda bacc+1
        sta num+1
        jsr rand_below
        lda tmp0
        sta bacc
        lda tmp1
        sta bacc+1
        rts
@zero:  lda #0
        sta bacc
        sta bacc+1
        rts

fn_abs:
        jmp babs

fn_peek:
        lda bacc
        sta num
        lda bacc+1
        sta num+1
        jsr is_io               ; no reads with side effects
        lda #0
        bcs :+
        tay
        lda (num),y
:       sta bacc
        lda #0
        sta bacc+1
        rts

fn_pad:
        lda pad_cur
        sta bacc
        lda #0
        sta bacc+1
        rts

; ---- helpers ---------------------------------------------------------------
; A = character at bp (Z set if it is 0)
bpeek:
        ldy #0
        lda (bp),y
        rts

binc:
        inc bp
        bne :+
        inc bp+1
:       rts

; Skip spaces; A = next character, Z set if it is 0
bskip:
        jsr bpeek
        cmp #' '
        bne :+
        jsr binc
        jmp bskip
:       cmp #0
        rts

; Z set if A ends a statement (0, newline or :)
biseos:
        cmp #0
        beq :+
        cmp #KEY_NL
        beq :+
        cmp #':'
:       rts

; C clear if A is a digit
bisdigit:
        cmp #'0'
        bcc @no
        cmp #'9'+1
        rts
@no:    sec
        rts

; C clear if A is a letter
bisletter:
        ora #$20
        cmp #'a'
        bcc @no
        cmp #'z'+1
        rts
@no:    sec
        rts

; Parse the variable letter at bp: X = its offset in bvars
bgetvar:
        jsr bskip
        jsr bisletter
        bcc :+
        jmp bsyntax
:       ora #$20
        sec
        sbc #'a'
        asl a
        tax
        jmp binc

bexpect_eq:
        jsr bskip
        cmp #'='
        beq :+
        jmp bsyntax
:       jmp binc

; Match the keyword at ptr1 (lower case, 0-terminated) against bp, case
; blind.  C clear: matched and skipped.  C set: no match, bp unchanged.
bmatch:
        jsr bskip
        ldy #0
@l:     lda (ptr1),y
        beq @yes
        lda (bp),y
        cmp #'A'
        bcc :+
        cmp #'Z'+1
        bcs :+
        ora #$20
:       cmp (ptr1),y
        bne @no
        iny
        bne @l
@yes:   tya
        clc
        adc bp
        sta bp
        bcc :+
        inc bp+1
:       clc
        rts
@no:    sec
        rts

; Decimal number at bp -> bacc (the first character is a digit)
bnum:
        lda #0
        sta bacc
        sta bacc+1
@l:     jsr bpeek
        jsr bisdigit
        bcs @r
        and #$0F
        pha
        lda bacc                ; bacc = bacc * 10 + digit
        sta local4
        lda bacc+1
        sta local5
        asl bacc
        rol bacc+1
        asl bacc
        rol bacc+1
        clc
        lda bacc
        adc local4
        sta bacc
        lda bacc+1
        adc local5
        sta bacc+1
        asl bacc
        rol bacc+1
        pla
        clc
        adc bacc
        sta bacc
        bcc :+
        inc bacc+1
:       jsr binc
        jmp @l
@r:     rts

bneg:
        sec
        lda #0
        sbc bacc
        sta bacc
        lda #0
        sbc bacc+1
        sta bacc+1
        rts

babs:
        lda bacc+1
        bmi bneg
        rts

; Signed compare bt with bacc: C clear if bt < bacc, Z set if equal.
; Preserves X.
bcmp:
        lda bt
        cmp bacc
        bne @ne
        lda bt+1
        cmp bacc+1
        beq @r                  ; equal: Z and C set
@ne:    lda bt
        cmp bacc
        lda bt+1
        sbc bacc+1
        bvc :+
        eor #$80
:       bmi @lt
        lda #1                  ; greater: Z clear, C set
        sec
        rts
@lt:    lda #1                  ; less: Z clear, C clear
        clc
@r:     rts

bvpush:
        ldx bvsp
        cpx #BVSTK_SZ
        bcc :+
        BERR E_DEEP
:       lda bacc
        sta bvstk,x
        lda bacc+1
        sta bvstk+1,x
        inx
        inx
        stx bvsp
        rts

; bt = popped value
bvpop:
        ldx bvsp
        dex
        dex
        stx bvsp
        lda bvstk,x
        sta bt
        lda bvstk+1,x
        sta bt+1
        rts

; Print bacc as a signed number
bprint_num:
        lda bacc+1
        bpl :+
        lda #'-'
        jsr term_putc
        jsr bneg
:       lda bacc
        sta num
        lda bacc+1
        sta num+1
        jmp print_dec16

; X = A * BF_SIZE
bframe:
        sta tmp0
        asl a
        asl a
        asl a
        clc
        adc tmp0
        tax
        rts

; Find the FOR frame of variable A.  C clear: X = frame number.
bffind:
        sta tmp1
        ldx bfsp
@l:     dex
        bmi @no
        txa
        pha
        jsr bframe
        lda BFSTK,x
        tay
        pla
        tax
        cpy tmp1
        bne @l
        clc
        rts
@no:    sec
        rts

; Clear variables and the GOSUB, FOR and expression stacks
bclear:
        lda #0
        ldx #52
:       sta bvars-1,x
        dex
        bne :-
        sta bgsp
        sta bfsp
        sta bvsp
        sta bdepth
        rts

; ptr1 = end of the program text
bendp:
        clc
        lda #<FILEBUF
        adc fsize
        sta ptr1
        lda #>FILEBUF
        adc fsize+1
        sta ptr1+1
        rts

; Find line bacc.  bp = start of the first line numbered >= bacc (or the
; end of the program); C clear if it is exactly bacc.
bfind:
        lda bacc
        sta bt
        lda bacc+1
        sta bt+1
        lda #<FILEBUF
        sta bp
        lda #>FILEBUF
        sta bp+1
@line:  jsr bendp
        lda bp
        cmp ptr1
        lda bp+1
        sbc ptr1+1
        bcs @end
        lda bp
        sta ptr0
        lda bp+1
        sta ptr0+1
        lda #0
        sta bacc
        sta bacc+1
        jsr bskip
        jsr bisdigit
        bcs :+
        jsr bnum
:       lda bacc+1              ; line >= target? (unsigned)
        cmp bt+1
        bne :+
        lda bacc
        cmp bt
:       bcs @stop
@skip:  jsr bpeek               ; next line
        beq @end
        jsr binc
        cmp #KEY_NL
        bne @skip
        jmp @line
@stop:  lda ptr0
        sta bp
        lda ptr0+1
        sta bp+1
        lda bacc
        cmp bt
        bne @end
        lda bacc+1
        cmp bt+1
        bne @end
        clc
        rts
@end:   sec
        rts

; File name at bp -> wordbuf.  Quotes are optional.
bgetname:
        ldx #8
        lda #0
:       sta wordbuf,x
        dex
        bpl :-
        jsr bskip
        cmp #'"'
        bne :+
        jsr binc
:       ldx #0
@c:     jsr bpeek
        jsr biseos
        beq @e
        cmp #' '
        beq @e
        cmp #'"'
        beq @q
        cpx #8
        bcs :+
        sta wordbuf,x
        inx
:       jsr binc
        jmp @c
@q:     jsr binc
@e:     cpx #0
        bne :+
        BERR E_NAME
:       rts

; Load the file named in wordbuf as the program
bload_named:
        jsr fs_find
        bcc :+
        BERR E_FILE
:       jsr fs_load
        ; fall through
; Check the program in FILEBUF fits, and that its last line ends.
bfit:
        lda fsize+1
        cmp #>BAS_MAX
        bcc @fits
        bne @big
        lda fsize
        cmp #<BAS_MAX
        bcc @fits
@big:   lda #0
        sta fsize
        sta fsize+1
        BERR E_BIG
@fits:  lda fsize               ; make sure the last line ends
        ora fsize+1
        beq @r
        jsr bendp
        lda ptr1
        bne :+
        dec ptr1+1
:       dec ptr1
        ldy #0
        lda (ptr1),y
        cmp #KEY_NL
        beq @r
        lda #KEY_NL
        jmp append_byte
@r:     rts

; ---- program editing -------------------------------------------------------
; linebuf,X starts with a line number: add, replace or delete that line.
bas_edit:
        txa
        clc
        adc #<linebuf
        sta bp
        sta local0              ; local0/1 = the text to store
        lda #>linebuf
        adc #0
        sta bp+1
        sta local1
        jsr bnum
        jsr bskip
        sta local2              ; 0: just a number, delete the line
        ldy #0                  ; local3 = length to store, newline included
:       lda (local0),y
        beq :+
        iny
        bne :-
:       iny
        sty local3
        jsr bfind
        bcs @ins
        lda bp                  ; delete the old line: ptr1 = its end
        sta ptr0
        lda bp+1
        sta ptr0+1
:       jsr bpeek
        jsr binc
        cmp #KEY_NL
        bne :-
        lda bp
        sta ptr1
        lda bp+1
        sta ptr1+1
        lda ptr0                ; fsize -= ptr1 - ptr0
        sta bp
        lda ptr0+1
        sta bp+1
        sec
        lda ptr1
        sbc ptr0
        sta tmp0
        sec
        lda fsize
        sbc tmp0
        sta fsize
        bcs :+
        dec fsize+1
:       jsr bmove_down
@ins:   lda local2
        bne :+
        rts
:       clc                     ; room?
        lda fsize
        adc local3
        sta tmp0
        lda fsize+1
        adc #0
        cmp #>BAS_MAX
        bcc @room
        bne @full
        lda tmp0
        cmp #<BAS_MAX
        bcc @room
        beq @room
@full:  BERR E_MEM
@room:  jsr bendp               ; move bp..end up by local3
        lda ptr1
        sta ptr0
        lda ptr1+1
        sta ptr0+1
        clc
        lda ptr1
        adc local3
        sta ptr1
        bcc :+
        inc ptr1+1
:       ldy #0
@up:    lda ptr0                ; while ptr0 > bp
        cmp bp
        bne :+
        lda ptr0+1
        cmp bp+1
        beq @copy
:       lda ptr0
        bne :+
        dec ptr0+1
:       dec ptr0
        lda ptr1
        bne :+
        dec ptr1+1
:       dec ptr1
        lda (ptr0),y
        sta (ptr1),y
        jmp @up
@copy:  ldy #0
:       lda (local0),y
        beq :+
        sta (bp),y
        iny
        bne :-
:       lda #KEY_NL
        sta (bp),y
        clc
        lda fsize
        adc local3
        sta fsize
        bcc :+
        inc fsize+1
:       rts

; Move the text from ptr1 down to ptr0, until ptr0 reaches the program
; end (fsize already excludes the removed bytes).
bmove_down:
        clc
        lda #<FILEBUF
        adc fsize
        sta local4
        lda #>FILEBUF
        adc fsize+1
        sta local5
        ldy #0
@l:     lda ptr0
        cmp local4
        lda ptr0+1
        sbc local5
        bcs @r
        lda (ptr1),y
        sta (ptr0),y
        inc ptr0
        bne :+
        inc ptr0+1
:       inc ptr1
        bne @l
        inc ptr1+1
        bne @l
@r:     rts

; ---- tables ----------------------------------------------------------------
bk_print:  .byte "print", 0
bk_qm:     .byte "?", 0
bk_let:    .byte "let", 0
bk_if:     .byte "if", 0
bk_goto:   .byte "goto", 0
bk_gosub:  .byte "gosub", 0
bk_return: .byte "return", 0
bk_for:    .byte "for", 0
bk_next:   .byte "next", 0
bk_end:    .byte "end", 0
bk_stop:   .byte "stop", 0
bk_rem:    .byte "rem", 0
bk_apos:   .byte "'", 0
bk_input:  .byte "input", 0
bk_cls:    .byte "cls", 0
bk_poke:   .byte "poke", 0
bk_wait:   .byte "wait", 0
bk_run:    .byte "run", 0
bk_list:   .byte "list", 0
bk_new:    .byte "new", 0
bk_save:   .byte "save", 0
bk_load:   .byte "load", 0
bk_bye:    .byte "bye", 0
bk_csave:  .byte "csave", 0
bk_cload:  .byte "cload", 0
bk_then:   .byte "then", 0
bk_to:     .byte "to", 0
bk_step:   .byte "step", 0

bkw_lo: .lobytes bk_print, bk_qm, bk_let, bk_if, bk_goto, bk_gosub, bk_return, bk_for, bk_next, bk_end, bk_stop, bk_rem, bk_apos, bk_input, bk_cls, bk_poke, bk_wait, bk_run, bk_list, bk_new, bk_save, bk_load, bk_bye, bk_csave, bk_cload
bkw_hi: .hibytes bk_print, bk_qm, bk_let, bk_if, bk_goto, bk_gosub, bk_return, bk_for, bk_next, bk_end, bk_stop, bk_rem, bk_apos, bk_input, bk_cls, bk_poke, bk_wait, bk_run, bk_list, bk_new, bk_save, bk_load, bk_bye, bk_csave, bk_cload
bst_lo: .lobytes stmt_print-1, stmt_print-1, stmt_let-1, stmt_if-1, stmt_goto-1, stmt_gosub-1, stmt_return-1, stmt_for-1, stmt_next-1, bas_end-1, bas_end-1, stmt_rem-1, stmt_rem-1, stmt_input-1, stmt_cls-1, stmt_poke-1, stmt_wait-1, bas_run-1, stmt_list-1, stmt_new-1, stmt_save-1, stmt_load-1, stmt_bye-1, stmt_csave-1, stmt_cload-1
bst_hi: .hibytes stmt_print-1, stmt_print-1, stmt_let-1, stmt_if-1, stmt_goto-1, stmt_gosub-1, stmt_return-1, stmt_for-1, stmt_next-1, bas_end-1, bas_end-1, stmt_rem-1, stmt_rem-1, stmt_input-1, stmt_cls-1, stmt_poke-1, stmt_wait-1, bas_run-1, stmt_list-1, stmt_new-1, stmt_save-1, stmt_load-1, stmt_bye-1, stmt_csave-1, stmt_cload-1
BKW_COUNT = 25

bf_rnd:    .byte "rnd(", 0
bf_abs:    .byte "abs(", 0
bf_peek:   .byte "peek(", 0
bf_pad:    .byte "pad(", 0
bfn_lo: .lobytes bf_rnd, bf_abs, bf_peek, bf_pad
bfn_hi: .hibytes bf_rnd, bf_abs, bf_peek, bf_pad
bfx_lo: .lobytes fn_rnd-1, fn_abs-1, fn_peek-1, fn_pad-1
bfx_hi: .hibytes fn_rnd-1, fn_abs-1, fn_peek-1, fn_pad-1
BFN_COUNT = 4

be_0: .byte "syntax error", 0
be_1: .byte "no such line", 0
be_2: .byte "division by zero", 0
be_3: .byte "out of memory", 0
be_4: .byte "return without gosub", 0
be_5: .byte "next without for", 0
be_6: .byte "too deep", 0
be_7: .byte "file name?", 0
be_8: .byte "file not found", 0
be_9: .byte "program too big", 0
berr_lo: .lobytes be_0, be_1, be_2, be_3, be_4, be_5, be_6, be_7, be_8, be_9
berr_hi: .hibytes be_0, be_1, be_2, be_3, be_4, be_5, be_6, be_7, be_8, be_9
