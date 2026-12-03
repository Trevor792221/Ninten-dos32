; The nesp32 link's shared numbers that Ninten-dos 32 uses, copied by hand
; from nesp32's proto/nesp.toml (Armitage64/nesp32, protocol 1). nesp.inc
; includes this file by name. Only what is used is here.

NESP_PROTOCOL       = 1
NESP_PERIOD         = 21        ; CPU cycles a bit
NESP_REQUEST_MARKER = $4E
NESP_REPLY_MARKER   = $A5
NESP_HEADER         = 5         ; marker, service, op/status, sequence, length
NESP_OVERHEAD       = 7         ; the header and two CRC bytes
NESP_CRC_INIT       = $FFFF
NESP_APP_ID         = 4         ; characters in a hello's application id

NESP_SHORT_REQUEST  = $D0       ; short frames (not used, but nesp.inc names them)
NESP_SHORT_REPLY    = $B0
NESP_SHORT_MARK     = $FC

; status
NESP_ST_OK          = $00
NESP_ST_ATTENTION   = $40
NESP_ST_NO_SERVICE  = $80
NESP_ST_BUSY        = $83
NESP_ST_INACTIVE    = $84
NESP_ST_VERSION     = $88

; services Ninten-dos 32 asks for
NESP_SVC_NET        = $01
NESP_SVC_KBD        = $06

; SYS
NESP_SVC_SYS        = $00
NESP_SYS_HELLO      = $00
NESP_SYS_STATUS     = $01       ; WIFI, SIGNAL, ADDRESS[4], BATTERY, EVENTS
NESP_SYS_TIME       = $04       ; KNOWN, SECONDS[4] since 1970 (UTC)

NESP_WIFI_JOINED    = 3

; keys nesp.inc names under NESP_KEY_PAD (not used)
NESP_KEY_ENTER      = $0A
NESP_KEY_ESCAPE     = $1B
NESP_KEY_SELECT     = $18
NESP_KEY_START      = $17
NESP_KEY_UP         = $11
NESP_KEY_DOWN       = $12
NESP_KEY_LEFT       = $13
NESP_KEY_RIGHT      = $14
