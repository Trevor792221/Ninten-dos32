; ---------------------------------------------------------------------------
; Ninten-dos 32: what a program may use.  Include this in a program's
; source; tools/mknxe.py builds it into an NXE file.
;
; A program reaches the OS only through the table at $FD00, which every
; build keeps where it is (SYS_API says which calls there are).  Calls may
; change A, X, Y and $00-$07; they keep $08-$0F.
;
; Memory: the program runs in a 512-byte slot of the cartridge's RAM, at
; most 496 bytes of code and data (MEMORY in nxe.cfg); what is past the
; code is zeroed when it starts.  Zero page $00-$0F is the program's own
; (every task has its own copy): $08-$0F (local0-local7) keep their values
; across calls, $00-$07 do not.  Nothing else in the zero page or RAM is
; the program's.
;
; A program in the background (the default) is a task: it shares the
; console with the shell, has a 10-column cell on the status area for
; itself (SYS_LABEL, SYS_CELL, SYS_PUTXY on WIDGET_ROW), and runs until it
; returns, calls SYS_EXIT or is killed.  One built with mknxe.py --fg runs
; in the foreground, in the shell's place, and may print and read lines;
; the shell goes on when it returns or calls SYS_EXIT.
; ---------------------------------------------------------------------------

SYS_API      = 1

SYS_EXIT     = $FD00            ; end the program
SYS_PUTC     = $FD03            ; A: print a character (KEY_NL: a new line)
SYS_PRINT    = $FD06            ; A/X: print a zero-ended string
SYS_NEWLINE  = $FD09
SYS_DEC8     = $FD0C            ; A: print 0-255 in decimal
SYS_HEX8     = $FD0F            ; A: print two hex digits
SYS_READLINE = $FD12            ; read a line (foreground): A/X = it, Y = length
SYS_NUMBER   = $FD15            ; the line's number: A/X (lo/hi), C set if none
SYS_RANDOM   = $FD18            ; A: a random number 0..A-1 (A > 0)
SYS_SLEEP    = $FD1B            ; A: sleep that many frames (60 a second)
SYS_YIELD    = $FD1E            ; give the rest of this frame to other tasks
SYS_BUTTONS  = $FD21            ; A: controller buttons newly pressed (BTN_*)
SYS_LABEL    = $FD24            ; A/X: show "N:" and the string in my cell
SYS_CELL     = $FD27            ; A: my cell's first column (on WIDGET_ROW)
SYS_PUTXY    = $FD2A            ; character A at column X, screen row Y
SYS_HEXXY    = $FD2D            ; A as two hex digits at column X, row Y
SYS_INFO     = $FD30            ; A = my task, X = 0 if sound is off, Y = SYS_API
SYS_CLEAR    = $FD33            ; clear my cell

KEY_NL       = $0A

WIDGET_ROW   = 2                ; the status area's row of program cells
TERM_TOP     = 4                ; the terminal's first screen row
TERM_ROWS    = 18

BTN_A        = $80
BTN_B        = $40
BTN_SELECT   = $20
BTN_START    = $10
BTN_UP       = $08
BTN_DOWN     = $04
BTN_LEFT     = $02
BTN_RIGHT    = $01

; The hardware a program may touch itself
OAM          = $0200            ; sprites: a program uses sprite (task + 8)
SQ2_VOL      = $4004            ; pulse 2 (the OS silences it when a program ends)
SQ2_SWEEP    = $4005
SQ2_LO       = $4006
SQ2_HI       = $4007

; Zero page that is the program's
ptr0   = $00
ptr1   = $02
tmp0   = $04
tmp1   = $05
tmp2   = $06
tmp3   = $07
local0 = $08
local1 = $09
local2 = $0A
local3 = $0B
local4 = $0C
local5 = $0D
local6 = $0E
local7 = $0F
