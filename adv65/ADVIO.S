;=====================================================================
; ADVIO.S - CONSOLE, DOS CALLS AND FILES (MOSTLY FROM WP65)
;=====================================================================

; ---- CONSOLE --------------------------------------------------------
OUTC:   pha
@w:     lda ACIAS
        and #2
        beq @w
        pla
        sta ACIAD
        rts

RAWKEY: lda PBK
        beq @w
        stz PBK
        rts
@w:     inc SEED            ; (THE WAIT STIRS THE RANDOM NUMBERS)
        bne @1
        inc SEED+1
@1:     lda ACIAS
        lsr a
        bcc @w
        lda ACIAD
        and #$7F
        rts

GETKEYU: jsr RAWKEY
UPPER:  cmp #'a'
        bcc @r
        cmp #'z'+1
        bcs @r
        and #$DF
@r:     rts

; TYPE A LINE INTO LBUF (0-ENDED, LLEN LONG).  BACKSPACE/DELETE RUB OUT,
; ESC CLEARS THE LINE.
GETLINE: stz LLEN
@k:     jsr RAWKEY
        cmp #CR
        beq @e
        cmp #$08
        beq @bs
        cmp #$7F
        beq @bs
        cmp #$1B
        beq @esc
        cmp #' '
        bcc @k
        ldx LLEN
        cpx #76
        bcs @k
        sta LBUF,x
        inc LLEN
        jsr OUTC
        bra @k
@bs:    lda LLEN
        beq @k
        dec LLEN
        jsr RUBOUT
        bra @k
@esc:   lda LLEN
        beq @k
        dec LLEN
        jsr RUBOUT
        bra @esc
@e:     ldx LLEN
        stz LBUF,x
        jsr CRLF
        stz COL
        rts
RUBOUT: lda #$08
        jsr OUTC
        lda #' '
        jsr OUTC
        lda #$08
        jmp OUTC

CRLF:   lda #$0D
        jsr OUTC
        lda #$0A
        jmp OUTC

; ---- NUMBERS ---------------------------------------------------------
; PRINT A (0-255) IN DECIMAL, NO SPACES
PRDEC:  sta TMP
        stz TMP+1
; PRINT TMP (0-65535) IN DECIMAL THROUGH THE TEXT PRINTER
PRNUM:  ldx #0              ; DIGITS ONTO THE STACK
@d:     phx
        jsr DIV10           ; TMP = TMP/10, A = REMAINDER
        plx
        clc
        adc #'0'
        pha
        inx
        lda TMP
        ora TMP+1
        bne @d
@p:     pla
        phx
        jsr WCH
        plx
        dex
        bne @p
        rts
DIV10:  ldx #16
        lda #0
@l:     asl TMP
        rol TMP+1
        rol a
        cmp #10
        bcc @n
        sbc #10
        inc TMP
@n:     dex
        bne @l
        rts

; ---- RANDOM NUMBERS --------------------------------------------------
; A = 0-99
RND100: jsr RND
        and #$7F
        cmp #100
        bcs RND100
        rts
; A = 0-255 (16-BIT XORSHIFT)
RND:    lda SEED+1
        lsr a
        lda SEED
        ror a
        eor SEED+1
        sta SEED+1
        ror a
        eor SEED
        sta SEED
        eor SEED+1
        sta SEED+1
        rts

;=====================================================================
; DOS CALLS.  THE COMMAND LINE IS BUILT IN CMDBUF; A DOS ERROR GOES TO
; DSKERR.
;=====================================================================
CMDSTART:
        stz CPOS
CMDSTR: ldy #0              ; APPEND 0-ENDED TEXT AT (MP)
@l:     lda (MP),y
        beq @r
        jsr CMDCH
        iny
        bra @l
@r:     rts
CMDCH:  ldx CPOS
        sta CMDBUF,x
        inc CPOS
        rts
CMDHEX: pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @n
        pla
        and #$0F
@n:     cmp #10
        bcc @d
        adc #6
@d:     adc #'0'
        jmp CMDCH
CMDNAME: ldx #0             ; THE FILE NAME IN FNAME, THEN CR
@l:     lda FNAME,x
        beq @e
        phx
        jsr CMDCH
        plx
        inx
        bra @l
@e:     lda #$0D
        jmp CMDCH
CMDEND: lda #$0D
        jmp CMDCH
CMDTXT: sta MP              ; START A COMMAND WITH THE TEXT AT A/Y
        sty MP+1
        jmp CMDSTART

DOSCALL: lda #<CMDBUF
        sta INBUF
        lda #>CMDBUF
        sta INBUF+1
        stz CMDPOS
        lda #$28
        sta CMDLEN
        jsr DOCMD
        clc
        rts

; FIND THE FILE NAMED IN FNAME BY READING THE DIRECTORY (TRACK 12,
; SECTORS 1 AND 2) INTO DIRB.  C=0 FOUND: FTRK0 = START TRACK (BCD),
; FTRKN = NUMBER OF TRACKS.  C=1 NOT THERE.
FINDFILE:
        lda #0
        jsr DIRSEC
        lda #1
        jsr DIRSEC
        lda #<DIRB
        sta GP
        lda #>DIRB
        sta GP+1
@e:     ldy #0              ; COMPARE 14 CHARACTERS (NAME SPACE-PADDED)
        ldx #0
@c:     lda FNAME,x
        beq @pad
        inx
        bra @cmp
@pad:   lda #' '
@cmp:   cmp (GP),y
        bne @next
        iny
        cpy #14
        bne @c
        lda (GP),y          ; FOUND
        sta FTRK0
        iny
        lda (GP),y
        sed
        sec
        sbc FTRK0
        cld
        jsr BCDBIN
        inc a
        sta FTRKN
        clc
        rts
@next:  clc
        lda GP
        adc #16
        sta GP
        bcc @e
        inc GP+1
        lda GP+1
        cmp #>(DIRB+512)
        bne @e
        sec
        rts
DIRSEC: pha                 ; READ DIRECTORY SECTOR A+1 TO DIRB+A*256
        lda #<DIRCA
        ldy #>DIRCA
        jsr CMDTXT
        pla
        pha
        clc
        adc #>DIRB
        jsr CMDHEX
        lda #0
        jsr CMDHEX
        lda #<DIRTS
        sta MP
        lda #>DIRTS
        sta MP+1
        jsr CMDSTR
        pla
        clc
        adc #'1'
        jsr CMDCH
        jsr CMDEND
        jmp DOSCALL
DIRCA:  .byte "CA ",0
DIRTS:  .byte "=12,",0

; SELECT DRIVE A (1-16 = A-P) WITH THE DOS "SE" COMMAND, IF IT ISN'T ALREADY
SETDRV: cmp DRIVE
        beq @r
        pha
        lda #<SECMD
        ldy #>SECMD
        jsr CMDTXT
        pla
        ora #$40
        jsr CMDCH
        jsr CMDEND
        jmp DOSCALL
@r:     rts
SECMD:  .byte "SE ",0

BCDBIN: pha                 ; BCD A -> BINARY
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        pla
        and #$0F
@l:     cpx #0
        beq @r
        clc
        adc #10
        dex
        bra @l
@r:     rts

; LBUF -> FNAME (UPPER CASE, AT MOST 14) AND FDRV.  A NAME CAN START
; WITH A DRIVE, "B:NAME"; WITHOUT ONE IT IS THE CURRENT DRIVE.
; C=1 IF THERE IS NO NAME (OR A BAD DRIVE)
SETNAME: ldx #0
        ldy #0
@sk:    lda LBUF,x
        cmp #' '
        bne @d
        inx
        bra @sk
@d:     lda DRIVE
        sta FDRV
        lda LBUF+1,x        ; "X:" FIRST?
        cmp #':'
        bne @c
        lda LBUF,x
        jsr UPPER
        sec
        sbc #'A'-1
        beq @bad
        cmp #17           ; A-P
        bcs @bad
        sta FDRV
        inx
        inx
@c:     lda LBUF,x
        beq @e
        cmp #' '
        beq @e
        jsr UPPER
        sta FNAME,y
        inx
        iny
        cpy #14
        bne @c
@e:     lda #0
        sta FNAME,y
        cpy #0
        bne @ok
        sec
        rts
@ok:    clc
        rts
@bad:   jsr PRS
        .byte "THE DRIVE MUST BE A TO P",CR,0
        sec
        rts

; TRACK FTRK0 + A (BCD) -> A
TRKNUM: tax
        lda FTRK0
        sed
@l:     cpx #0
        beq @r
        clc
        adc #1
        dex
        bra @l
@r:     cld
        rts
; READ TRACK X OF THE FILE TO PAGE A ("CA PP00=TT,1")
CATRK:  pha
        txa
        jsr TRKNUM
        sta CTRK
        lda #<CACMD
        ldy #>CACMD
        jsr CMDTXT
        pla
        jsr CMDHEX
        lda #0
        jsr CMDHEX
        lda #'='
        jsr CMDCH
        lda CTRK
        jsr CMDHEX
        lda #<SEC1
        sta MP
        lda #>SEC1
        sta MP+1
        jsr CMDSTR
        jsr CMDEND
        jmp DOSCALL
CACMD:  .byte "CA ",0
SEC1:   .byte ",1",0
; WRITE PAGE A (8 PAGES) AS TRACK TMP2 OF THE FILE ("SA TT,1=PP00/8")
SATRK:  pha
        lda TMP2
        jsr TRKNUM
        sta CTRK
        lda #<SACMD
        ldy #>SACMD
        jsr CMDTXT
        lda CTRK
        jsr CMDHEX
        lda #<SEC1
        sta MP
        lda #>SEC1
        sta MP+1
        jsr CMDSTR
        lda #'='
        jsr CMDCH
        pla
        jsr CMDHEX
        lda #0
        jsr CMDHEX
        lda #<SATAIL
        sta MP
        lda #>SATAIL
        sta MP+1
        jsr CMDSTR
        jsr CMDEND
        jmp DOSCALL
SACMD:  .byte "SA ",0
SATAIL: .byte "/8",0
; MAKE (OR REMAKE) THE FILE FNAME, TMP TRACKS LONG ("MS 0000 xxFF NAME",
; xx = 8*TRACKS-2), AND FIND IT
MKFILE: lda #<MSCMD
        ldy #>MSCMD
        jsr CMDTXT
        lda TMP
        asl a
        asl a
        asl a
        sec
        sbc #2
        jsr CMDHEX
        lda #<MSFF
        sta MP
        lda #>MSFF
        sta MP+1
        jsr CMDSTR
        jsr CMDNAME
        jsr DOSCALL
        jsr FINDFILE
        bcc @r
        jmp DSKERR
@r:     rts
MSCMD:  .byte "MS 0000 ",0
MSFF:   .byte "FF ",0
