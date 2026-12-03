; ---------------------------------------------------------------------------
; NESOS -- shared definitions
; ---------------------------------------------------------------------------

; ---- hardware --------------------------------------------------------------
PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
SQ1_VOL   = $4000
SQ1_SWEEP = $4001
SQ1_LO    = $4002
SQ1_HI    = $4003
SQ2_VOL   = $4004
SQ2_SWEEP = $4005
SQ2_LO    = $4006
SQ2_HI    = $4007
DMC_FREQ  = $4010
OAMDMA    = $4014
APUSTATUS = $4015
JOY1      = $4016
JOY2      = $4017
OUT0_MARK = $01                 ; $4016 bit 0 at rest: the nesp32 line idles high

MMC1_CTRL = $8000
MMC1_CHR0 = $A000
MMC1_CHR1 = $C000
MMC1_PRG  = $E000
NESOS_BANK = 6                  ; PRG bank of segments FONT, RODATA, SHELL
DIAG_CHR_BANK = 2               ; PRG bank holding NES-Diag's CHR

OAM       = $0200               ; sprite shadow, DMA'd every vblank

; ---- controller bits (A is read first -> bit 7) ----------------------------
BTN_A      = $80
BTN_B      = $40
BTN_SELECT = $20
BTN_START  = $10
BTN_UP     = $08
BTN_DOWN   = $04
BTN_LEFT   = $02
BTN_RIGHT  = $01

; ---- tasks -----------------------------------------------------------------
MAX_TASKS  = 6                  ; 0 idle, 1 shell, 2 clock, 3-5 user
FIRST_USER = 3
TS_FREE    = 0
TS_RUN     = 1
TS_SLEEP   = 2
SCRATCH    = 16                 ; bytes of zero page saved per task ($00-$0F)

; ---- screen layout (tile rows/cols) ----------------------------------------
SCREEN     = $6000              ; 32x30 nametable shadow in WRAM
STATUS_ROW = 1
WIDGET_ROW = 2
RULE1_ROW  = 3
TERM_TOP   = 4
TERM_ROWS  = 18
TERM_LEFT  = 1
TERM_COLS  = 30
RULE2_ROW  = 22
KB_TOP     = 24
KB_ROWS    = 4
KB_COLS    = 14
HINT_ROW   = 28

; ---- key codes -------------------------------------------------------------
KEY_BS     = $08
KEY_NL     = $0A
KEY_ENTER  = $0D
KEY_SHIFT  = $0E

; ---- filesystem (battery-backed WRAM) --------------------------------------
FS_HDR     = $6400
SET_MAGIC_AT = FS_HDR + 8       ; settings, in reserved header bytes
SET_FLAGS  = FS_HDR + 9
SET_MAGIC  = $5A
SET_12H    = $01               ; SET_FLAGS: 12-hour clock
SET_TZ     = FS_HDR + 10        ; time zone: signed quarter hours from UTC
SET_DST    = FS_HDR + 11        ; summer time rule (DST_*)
TZ_MIN     = <-48               ; UTC-12:00
TZ_MAX     = 56                 ; UTC+14:00
DST_OFF    = 0
DST_ON     = 1                  ; always one hour ahead
DST_US     = 2                  ; 2nd Sunday of March to 1st Sunday of November
DST_EU     = 3                  ; last Sunday of March to last Sunday of October
DST_RULES  = 4
FS_DIR     = $6410
FS_FAT     = $6510
FS_DATA    = $6600
FS_NBLK    = 36                 ; v1.7: 48. Ninten-dos 32 gives 12 to programs
FS_NDIR    = 16
FS_BLKSZ   = 128
FAT_END    = $FF
FAT_FREE   = $FE
FILEBUF    = $0400              ; 1 KB file/editor buffer in internal RAM
FILEMAX    = $0400

; ---- Family BASIC keyboard buffers (spare WRAM after the screen shadow) ----
KBD_CUR    = $63C0              ; 18 nibbles (9 rows x 2 columns), 1 = held
KBD_PREV   = $63D2
KBQ        = $63E4              ; 8-entry ASCII queue
; $63EC-$63FF: Ninten-dos 32's
task_bank  = $63EE              ; 6 bytes: each task's bank at $8000 (banks.s)
MB         = $63F4              ; the nesp32 mailbox (mailbox.s)
mb_state   = MB + 0             ; 0 idle, 1 to send, 3 again, 2 answered, $80 none
mb_svc     = MB + 1
mb_op      = MB + 2
mb_len     = MB + 3             ; the request's payload
mb_rlen    = MB + 4             ; the reply's
mb_status  = MB + 5
mb_tries   = MB + 6
net_cfg    = MB + 7             ; 1: the hello asks for NET and KBD (setup)
MB_REQ     = FILEBUF + $340     ; 32: the request's payload
MB_REP     = FILEBUF + $360     ; 32: the reply's

; ---- nesp32 link (spare WRAM between the FAT and the file data) ------------
; $6540-$65FF is not part of the filesystem.  None of it needs to survive a
; reset; net_init clears what must start at 0.  All of it is taken:
;   $6540-$6588  nesp_rx, nesp_tx, nesp_rng (nesp.s)
;   $6589-$658F  the Bluetooth keyboard's state (btkbd.s, bk_*)
;   $6590-$65B3  NET, CV_KEEP (nesp.s)
;   $65B4-$65E1  NAV (nav.s)
;   $65E2-$65EF  FETCH (nesp.s)
;   $65F0-$65FF  BK_BUF: the Bluetooth keyboard's keys (btkbd.s)
NESP_WRAM  = $6540
BK_BUF     = NESP_WRAM + $B0    ; 16 bytes

; ---- programs (prog.s) -----------------------------------------------------
; The disk is 36 blocks (4.5 KB) in place of v1.7's 48; the 1.5 KB that
; were its last 12 blocks are three slots for loaded programs, one for each
; user task (3, 4, 5).  A slot's last 16 bytes are the loader's.
PROG_BASE  = $7800              ; task 3's slot; 4 at $7A00, 5 at $7C00
PROG_SIZE  = $0200
PROG_INFO  = $01F0              ; in a slot: the program's name (9 bytes)
PROG_ENTRY = $01FA              ; and its entry address
PROG_MAX   = PROG_INFO          ; a program's code and data, at most
LD         = $6534              ; $6534-$653F: the loader's (was FAT 36-47)

; ---- shell buffers in spare WRAM after the filesystem -----------------------
SCRIPTBUF  = $7E00              ; running script
SCRIPTMAX  = 432                ; v1.7: 448.  Its last 16 bytes are XS-1's (XSW)
PATBUF     = $7FC0              ; grep pattern
LASTLINE   = $7FE0              ; previous command line (for "!")

; ---- zero page -------------------------------------------------------------
; $00-$0F  per-task scratch (saved/restored on every context switch)
;          $00-$07 are clobbered by kernel calls, $08-$0F are task locals.
ptr0      = $00
ptr1      = $02
tmp0      = $04
tmp1      = $05
tmp2      = $06
tmp3      = $07
local0    = $08
local1    = $09
local2    = $0A
local3    = $0B
local4    = $0C
local5    = $0D

; $10-$3F  kernel
nmi_ptr   = $10
nmi_tmp   = $12
in_kernel = $13                 ; >0: scheduler must not switch tasks
cur_task  = $14
frame_lo  = $15
frame_hi  = $16
pad_cur   = $17
pad_prev  = $18
rep_timer = $19
ppu_ctrl  = $1A
ppu_mask  = $1B
pal_req   = $1C                 ; task asks for a palette upload
pal_now   = $1D                 ; NMI will upload palette this vblank
plan_cnt  = $1E
plan_scan = $1F
fps       = $20
region    = $21                 ; 0 NTSC, 1 PAL, 2 Dendy
tick      = $22
clk_sec   = $23
clk_min   = $24
clk_hour  = $25
up_sec    = $26
up_min    = $27
up_hour   = $28                 ; 16 bit
padq_head = $2A
padq_tail = $2B
sound_on  = $2C
theme     = $2D
sw_tmp    = $2E
sw_next   = $2F
fs_fresh  = $30                 ; set at boot when the disk was (re)formatted
kbd_tmp   = $31                 ; Family BASIC keyboard driver (NMI only)
kbd_nib   = $32
kbd_idx   = $33
kbd_mask  = $34
kbd_shift = $35
kbd_rnib  = $36                 ; auto-repeat: nibble, mask, key index, timer
kbd_rmask = $37
kbd_ridx  = $38
kbd_rtime = $39
kbq_head  = $3A
kbq_tail  = $3B
kbd_present = $3C               ; 1 while a Family BASIC keyboard answers
post_cpu_id = $3D               ; set by the boot self test: 0 2A03, 1 6502
kbd_seen  = $3E                 ; probes in a row that found a keyboard

; $40-$7F  shell
term_col  = $40
term_row  = $41
kb_row    = $42
kb_col    = $43
kb_shift  = $44
line_len  = $45
ap        = $46                 ; argument parse index into linebuf
num       = $47                 ; 16 bit
num2      = $49                 ; 16 bit
fsize     = $4B                 ; 16 bit
op        = $4D
cnt       = $4E
idx       = $4F
fptr      = $50                 ; 16 bit, filesystem data pointer
fblk      = $52
frem      = $53                 ; 16 bit
fneed     = $55
fprev     = $56
fidx      = $57
ffirst    = $58
fcnt      = $59
wc_words  = $5A                 ; 16 bit
sh_ptr    = $5C                 ; 16 bit, script read pointer
sh_rem    = $5E                 ; 16 bit, script bytes left
sh_on     = $60                 ; 1 while a script runs
rng       = $61                 ; 16 bit random state
gtarget   = $63
gtries    = $64
plen      = $65
boot_step = $66                 ; boot screen (boot.s)
boot_fill = $67                 ; progress bar cells filled
boot_goal_now = $68
bios_sel  = $69                 ; BIOS screen (bios.s)
bios_wait = $6A
bios_btn  = $6B

; $6C-$79  the nesp32 link's library (src/nesp/nesp.inc, NESP_OWN_MEMORY).
; Used only inside the NMI.  The serial routines count cycles by these
; being zero page.
nesp_rx_data   = $6C
nesp_tx_data   = $6D
nesp_rx_end    = $6E
nesp_tries     = $6F
nesp_ptr       = $70            ; 16 bit
nesp_seq       = $72
nesp_tx_len    = $73
nesp_count     = $74
nesp_index     = $75
nesp_crc_hi    = $76
nesp_crc_lo    = $77
nesp_status    = $78
nesp_attention = $79
line_lim       = $7A            ; readline's limit (shell: what fits after the prompt)
prg_now        = $7B            ; the bank at $8000 now (banks.s)
far_ptr        = $7C            ; 16 bit: far.s's address in another bank
cf_vec         = $7E            ; 16 bit: call_far's routine (banks.s)
far_n          = $63EC          ; far.s: bytes to copy
far_x          = $63ED          ; far.s: far_print's place

; ---- XS-1 and jacktest (xs.s): the script buffer's last 16 bytes -------------
; ($65F0-$65FF, where build 15 had them, is the Bluetooth keyboard's BK_BUF)
XSW        = SCRIPTBUF + SCRIPTMAX   ; $7FB0-$7FBF
xs_magic   = XSW + 0            ; XS_MAGIC once the rest has been set
xs_seq     = XSW + 1            ; the next request's sequence number
xs_B       = XSW + 2            ; down timing (CPU cycles): B, E, D
xs_E       = XSW + 3
xs_D       = XSW + 4
xs_prof    = XSW + 5            ; 0, 1, or $FF: set by "xs profile B E D"
xs_un0     = XSW + 6            ; up timing as delay counts (xs_upset)
xs_udn     = XSW + 7
tcrate     = XSW + 8            ; tape_cancel2's calls: B is read every 4th
xs_ran     = XSW + 9            ; xs_cmd: 1 if the word was one of its
xc_n       = XSW + 10           ; a test: blocks asked for, done,
xc_i       = XSW + 11
xc_good    = XSW + 12           ; good, bad, sent again
xc_bad     = XSW + 13
xc_again   = XSW + 14
xc_cmd     = XSW + 15           ; which test
XS_MAGIC   = $58

; ---- directories (nav.s): spare WRAM after the nesp32 link's ---------------
NAV        = NESP_WRAM + $74    ; $65B4-$65E1
nav_cwd    = NAV + 0            ; 0 C:\, 1 SYSTEM, 2 BIN, 3 APPS, 4 DIAG

; $80-$FF  BASIC interpreter (basic.s)
bp        = $80                 ; 16 bit, text pointer
bcur      = $82                 ; 16 bit, current line number (0: direct)
brun      = $84                 ; 1 while a program runs
bsp       = $85                 ; stack pointer of the BASIC prompt
brsp      = $86                 ; stack pointer of the run loop
bgsp      = $87                 ; GOSUB depth
bfsp      = $88                 ; FOR depth
bdepth    = $89                 ; ( nesting
bvsp      = $8A                 ; expression stack index
bvar      = $8B                 ; variable being assigned (offset)
bacc      = $8C                 ; 16 bit, expression value
bt        = $8E                 ; 16 bit, left operand
bvars     = $90                 ; A-Z, 16 bit each ($90-$C3)
bmode     = $C4                 ; 1: "basic FILE", return to the shell
bvstk     = $C5                 ; expression stack ($C5-$FF)

; $E0-$FE  data recorder (tape.s).  Shares the top of the BASIC expression
; stack, which is empty whenever a tape statement runs.
thdr      = $E0                 ; 13-byte block header
tsum      = $ED                 ; 16 bit, Fletcher sum
tcnt      = $EF                 ; 16 bit, bytes or bits left
tbyte     = $F1                 ; byte being shifted in or out
tptr      = $F2                 ; 16 bit, data pointer
twant     = $F4                 ; 8 bytes, name to load
tlev      = $FC                 ; input level during a half cycle
tcyc      = $FD                 ; first half of a bit
tbit      = $FE                 ; bit threshold, scaled from the leader

; ---- macros ----------------------------------------------------------------
.macro YIELD
        brk
        .byte $00
.endmacro

.macro PRINT str
        jsr print_inline
        .byte str, 0
.endmacro

.macro LOCK
        inc in_kernel
.endmacro

.macro UNLOCK
        dec in_kernel
.endmacro
