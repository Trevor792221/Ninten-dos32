; ---------------------------------------------------------------------------
; NOSFS: a tiny FAT-style filesystem in the cartridge's battery-backed WRAM.
;
;   $6400  header   "NOSFS",1  (+10 reserved)
;   $6410  dir      16 entries x 16 bytes: name[8], first block, size lo/hi
;   $6510  FAT      36 bytes: next block, FAT_END ($FF) or FAT_FREE ($FE)
;   $6600  data     36 blocks x 128 bytes (4.5 KB; v1.7 had 48: the last
;                   12 are program slots now, see nesos.inc)
;
; Files are read into / written from FILEBUF (max 1 KB).  Directory entries
; are written name-byte-0 last so a power loss mid-save leaves no half file.
; ---------------------------------------------------------------------------
.segment "CODE"

fs_magic:
        .byte "NOSFS", 1

; Validate the filesystem; format it if the header or FAT is bad.
fs_mount:
        ldx #5
@c:     lda FS_HDR,x
        cmp fs_magic,x
        bne fs_format_fresh
        dex
        bpl @c
        ldx #FS_NBLK-1
@f:     lda FS_FAT,x
        cmp #FS_NBLK
        bcc @ok
        cmp #FAT_FREE
        bcc fs_format_fresh
@ok:    dex
        bpl @f
        lda #0
        sta fs_fresh
        rts

fs_format_fresh:
        lda #1
        sta fs_fresh
fs_format:
        ldx #5
@m:     lda fs_magic,x
        sta FS_HDR,x
        dex
        bpl @m
        ldx #0
        txa
@d:     sta FS_DIR,x
        inx
        bne @d
        lda #FAT_FREE
        ldx #FS_NBLK-1
@f:     sta FS_FAT,x
        dex
        bpl @f
        rts

; ptr0 = address of directory entry X (X preserved)
fs_entry:
        txa
        asl a
        asl a
        asl a
        asl a
        clc
        adc #<FS_DIR
        sta ptr0
        lda #>FS_DIR
        adc #0
        sta ptr0+1
        rts

; ptr1 = address of data block A
blk_ptr:
        pha
        lsr a
        clc
        adc #>FS_DATA
        sta ptr1+1
        pla
        lsr a
        lda #0
        ror a
        sta ptr1
        rts

; Find the file named in wordbuf.  C clear: X = entry.  C set: not found.
fs_find:
        ldx #0
@e:     jsr fs_entry
        ldy #0
@c:     lda (ptr0),y
        cmp wordbuf,y
        bne @n
        iny
        cpy #8
        bne @c
        clc
        rts
@n:     inx
        cpx #FS_NDIR
        bne @e
        sec
        rts

; A = number of free blocks
fs_free_count:
        ldx #FS_NBLK-1
        ldy #0
@l:     lda FS_FAT,x
        cmp #FAT_FREE
        bne :+
        iny
:       dex
        bpl @l
        tya
        rts

; A = length of the chain starting at block A (bounded)
fs_chain_len:
        ldy #0
@l:     cmp #FS_NBLK
        bcs @d
        iny
        cpy #FS_NBLK
        bcs @d
        tax
        lda FS_FAT,x
        jmp @l
@d:     tya
        rts

; Free the chain starting at block A
fs_free_chain:
@l:     cmp #FS_NBLK
        bcs @d
        tax
        lda FS_FAT,x
        pha
        lda #FAT_FREE
        sta FS_FAT,x
        pla
        jmp @l
@d:     rts

; Load entry X into FILEBUF, fsize = length (clamped to FILEMAX)
fs_load:
        jsr fs_entry
        ldy #9
        lda (ptr0),y
        sta fsize
        iny
        lda (ptr0),y
        sta fsize+1
        cmp #>FILEMAX
        bcc :+
        lda #<FILEMAX
        sta fsize
        lda #>FILEMAX
        sta fsize+1
:       ldy #8
        lda (ptr0),y
        sta fblk
        lda #<FILEBUF
        sta fptr
        lda #>FILEBUF
        sta fptr+1
        lda fsize
        sta frem
        lda fsize+1
        sta frem+1
@blk:   lda frem
        ora frem+1
        beq @done
        lda fblk
        cmp #FS_NBLK
        bcs @done
        jsr blk_ptr
        ldy #0
@cp:    lda (ptr1),y
        sta (fptr),y
        iny
        cpy #FS_BLKSZ
        bne @cp
        clc
        lda fptr
        adc #FS_BLKSZ
        sta fptr
        bcc :+
        inc fptr+1
:       sec
        lda frem
        sbc #FS_BLKSZ
        sta frem
        lda frem+1
        sbc #0
        sta frem+1
        bcc @done
        ldx fblk
        lda FS_FAT,x
        sta fblk
        jmp @blk
@done:  rts

; Save FILEBUF (fsize bytes) under the name in wordbuf, replacing any
; existing file.  C clear on success; C set with A = 1 disk full, 2 dir full.
fs_save:
        lda fsize               ; blocks needed = (fsize + 127) / 128
        clc
        adc #FS_BLKSZ-1
        sta tmp0
        lda fsize+1
        adc #0
        asl tmp0
        rol a
        sta fneed
        jsr fs_free_count
        sta fcnt
        jsr fs_find
        bcs @new
        stx fidx
        ldy #8
        lda (ptr0),y
        jsr fs_chain_len
        clc
        adc fcnt
        sta fcnt
        jmp @check
@new:   ldx #0
@s:     jsr fs_entry
        ldy #0
        lda (ptr0),y
        beq @slot
        inx
        cpx #FS_NDIR
        bne @s
        lda #2
        sec
        rts
@slot:  stx fidx
@check: lda fcnt
        cmp fneed
        bcs @ok
        lda #1
        sec
        rts
@ok:    ldx fidx                ; release the old copy, invalidate entry
        jsr fs_entry
        ldy #0
        lda (ptr0),y
        beq @nofree
        lda #0
        sta (ptr0),y
        ldy #8
        lda (ptr0),y
        jsr fs_free_chain
@nofree:
        lda #FAT_END
        sta ffirst
        sta fprev
        lda #<FILEBUF
        sta fptr
        lda #>FILEBUF
        sta fptr+1
        lda fneed
        sta fcnt
@alloc: lda fcnt
        beq @fin
        ldx #0
@fb:    lda FS_FAT,x
        cmp #FAT_FREE
        beq @got
        inx
        cpx #FS_NBLK
        bne @fb
        lda #1
        sec
        rts
@got:   lda #FAT_END
        sta FS_FAT,x
        lda fprev
        cmp #FAT_END
        bne @link
        stx ffirst
        jmp @linked
@link:  tay
        txa
        sta FS_FAT,y
@linked:
        stx fprev
        txa
        jsr blk_ptr
        ldy #0
@cp:    lda (fptr),y
        sta (ptr1),y
        iny
        cpy #FS_BLKSZ
        bne @cp
        clc
        lda fptr
        adc #FS_BLKSZ
        sta fptr
        bcc :+
        inc fptr+1
:       dec fcnt
        jmp @alloc
@fin:   ldx fidx
        jsr fs_entry
        ldy #8
        lda ffirst
        sta (ptr0),y
        iny
        lda fsize
        sta (ptr0),y
        iny
        lda fsize+1
        sta (ptr0),y
        ldy #7
@nm:    lda wordbuf,y
        sta (ptr0),y
        dey
        bpl @nm
        clc
        rts

; Delete entry X
fs_delete:
        jsr fs_entry
        ldy #0
        lda #0
        sta (ptr0),y
        ldy #8
        lda (ptr0),y
        jmp fs_free_chain
