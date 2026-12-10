;=====================================================================
; XM65 - XMODEM FILE TRANSFER FOR THE SBC65 (FPGA) UNDER THE OS-65D
;        V3.3 ROM DOS, OVER THE SERIAL CONSOLE (TERA TERM ON THE PC).
;
; BUILD:  ca65 --cpu 65C02 XM.S -o XM.o ; ld65 -C xm.cfg XM.o -o XM.BIN
; RUN:    HL (XM65.HEX), GO 3B00.   SAVE: MS 3B00 52FF XM65
;
;  S  SEND AN EXACT COPY OF ANY FILE (BACKUP).  THE PC FILE IS:
;       "X65",1, TRACKS, NAME (14), THEN FOR EACH TRACK THE DOS "EX"
;       IMAGE ("CW" TRACK "X", THEN $76 SECTOR PAGES DATA "GS" FOR EACH
;       SECTOR) AND A 0.  PADDED WITH $1A.
;  R  RECEIVE SUCH A COPY: THE FILE IS MADE WITH MS, EACH TRACK IS
;     FORMATTED AND ITS SECTORS WRITTEN WITH SA.
;  T  SEND A WP65 DOCUMENT, ASSEMBLER OR BASIC FILE AS PLAIN TEXT.
;  U  RECEIVE A PLAIN TEXT FILE AS A WP65 DOCUMENT.
;
; XMODEM: 128-BYTE BLOCKS SENT, 128 OR 1024 RECEIVED, CRC-16 OR
; CHECKSUM.  NOTHING IS PRINTED WHILE A TRANSFER IS RUNNING (THE
; CONSOLE IS THE LINE).
;
; MEMORY: $3B00 PROGRAM, $5A00 DIRECTORY, $5C00-$BFFF TRACK / TEXT.
;=====================================================================
        .setcpu "65C02"

ACIAS   = $C080
ACIAD   = $C081
DOCMD   = $E801
SETERR  = $E7FA
SEEK    = $E435             ; ROM DOS: A = TRACK (BCD), CURRENT DRIVE
INITTRK = $E4F6             ;          FORMAT THE TRACK SEEKED TO
INBUF   = $E1
CMDPOS  = $2CE5
CMDLEN  = $2CED
CMDBUF  = $2E1E
DRIVE   = $265C
KWTAB   = $0284

DIRB    = $5A00
TBUF    = $5C00
TRKBUF  = TBUF
TEXTMAX = $C000

ZPBASE  = $30
ZPSIZE  = $10
CR      = $0D
LF      = $0A

SOH     = $01
C_STX   = $02
EOT     = $04
ACK     = $06
NAK     = $15
CAN     = $18
SUB     = $1A

K_UP    = $80
K_DN    = $81
K_RT    = $82
K_LF    = $83

        .zeropage
MP:     .res 2
GP:     .res 2
GP2:    .res 2
BP:     .res 2

        .code
        jmp START

        .bss
ZPSAVE: .res ZPSIZE
SAVESP: .res 1
MAINSP: .res 1
PBK:    .res 1
LCOUNT: .res 1
CPOS:   .res 1
FNAME:  .res 16
FDRV:   .res 1
ODRV:   .res 1
DEFDRV: .res 1
FTRK0:  .res 1
FTRKN:  .res 1
LBUF:   .res 34
LLEN:   .res 1
TMP:    .res 2
XACT:   .res 1              ; A TRANSFER IS RUNNING
XCRC:   .res 1              ; 1 = CRC-16, 0 = CHECKSUM
BLKN:   .res 1              ; BLOCK NUMBER (SENDING: THIS ONE, RECEIVING: EXPECTED)
STARTED: .res 1
BI:     .res 2              ; POSITION IN BLK
BLEN:   .res 2
TRIES:  .res 1
CRC:    .res 2
SUM:    .res 1
RBLK:   .res 1
RNBLK:  .res 1
RCH:    .res 1
RCL:    .res 1
DPG:    .res 1
BLK:    .res 1024
KIDX:   .res 1
PAGES:  .res 1
SECT:   .res 1
TRK:    .res 1
NTRK:   .res 1
USEHDR: .res 1
COL:    .res 1
PREV:   .res 1
EOFSEEN: .res 1
UTYPE:  .res 1              ; U: 0 DOCUMENT, 1 ASSEMBLER, 2 BASIC
UHI:    .res 1
TLINES: .res 2
LNUM:   .res 2
PRVNUM: .res 2
PRVSET: .res 1
LB2:    .res 252
LBL:    .res 1
TOKB:   .res 252
TLN:    .res 1
TI:     .res 1
TQ:     .res 1
TD:     .res 1
TOKREM: .res 1
TOKDAT: .res 1
TOKPRT: .res 1
KTOK:   .res 1
KCH:    .res 1
        .code

        .include "XMIO.S"

;=====================================================================
; START, THE MENU, QUIT
;=====================================================================
START:  tsx
        stx SAVESP
        cld
        ldx #ZPSIZE-1
@z:     lda ZPBASE,x
        sta ZPSAVE,x
        dex
        bpl @z
        stz PBK
        stz XACT
        lda DRIVE
        sta ODRV
        sta DEFDRV
        tsx
        stx MAINSP
MENU:   ldx MAINSP
        txs
        stz XACT
        lda #<DSKERR
        ldy #>DSKERR
        jsr SETERR
        jsr PRS
        .byte CR,LF,CR,LF,"XM65 - XMODEM FILE TRANSFER   (Tera Term: File > Transfer > XMODEM)",CR,LF,CR,LF
        .byte "  S  Send a file to the PC - an exact copy, for backup",CR,LF
        .byte "  R  Receive an exact copy back from the PC",CR,LF
        .byte "  T  Send a document, assembler or BASIC file as text",CR,LF
        .byte "  U  Receive a text file as a WP65 document",CR,LF
        .byte "  D  Directory      Q  Quit",CR,LF,CR,LF
        .byte "Choose: ",0
        jsr GETKEY
        jsr UPPER
        cmp #' '
        bcc @n
        jsr OUTC
@n:     ldx #0
@f:     ldy MTAB,x
        bne :+
        jmp MENU
:
        cmp MTAB,x
        beq @go
        inx
        inx
        inx
        bra @f
@go:    jsr CRLF
        lda MTAB+2,x
        pha
        lda MTAB+1,x
        pha
        rts
MTAB:   .byte 'S'
        .word M_SEND-1
        .byte 'R'
        .word M_RECV-1
        .byte 'T'
        .word M_TSEND-1
        .byte 'U'
        .word M_TRECV-1
        .byte 'D'
        .word M_DIR-1
        .byte 'Q'
        .word M_QUIT-1
        .byte 0

M_QUIT: lda ODRV            ; THE DOS GETS ITS OWN DRIVE BACK
        jsr SETDRV
        jsr CRLF
        ldx #ZPSIZE-1
@z:     lda ZPSAVE,x
        sta ZPBASE,x
        dex
        bpl @z
        ldx SAVESP
        txs
        rts

; A MESSAGE (A/Y), THEN BACK TO THE MENU
DONE:   sta MP
        sty MP+1
        stz XACT
        jsr DRAIN
        jsr CRLF
DONE2:  jsr PRMP
        jmp MENU

; A DOS ERROR (THE DOS HAS PRINTED ITS NUMBER)
DSKERR: lda XACT
        beq @m
        jsr SENDCAN
@m:     lda #<M_DISK
        ldy #>M_DISK
        jmp DONE
M_DISK: .byte " - DISK ERROR",0

; STOP A TRANSFER: CANCEL IT AT THE OTHER END TOO
XABORT: pha
        phy
        jsr SENDCAN
        ply
        pla
        jmp DONE
SENDCAN: ldx #5
@c:     lda #CAN
        jsr SEROUT
        dex
        bne @c
        rts
; THROW AWAY WHATEVER ARRIVES FOR A SECOND OR SO
DRAIN:  lda #2
        jsr RXB
        bcc DRAIN
        rts

M_DIR:  jsr PRS
        .byte "Directory of which drive?  A-P  (RETURN = the default) ",0
        jsr GETKEY
        jsr UPPER
        cmp #CR
        bne @l
        lda DEFDRV
        bra @s
@l:     sec
        sbc #'A'-1
        beq @x
        cmp #17           ; A-P
        bcs @x
        sta DEFDRV          ; (IT BECOMES THE DRIVE FOR NAMES WITHOUT ONE)
@s:     jsr SETDRV
        jsr CRLF
        lda #<DICMD
        sta MP
        lda #>DICMD
        sta MP+1
        jsr CMDSTART
        jsr DOSCALL
@x:     jmp MENU
DICMD:  .byte "DI",CR,0

;=====================================================================
; FILE NAMES.  A NAME CAN START WITH ITS DRIVE: B:NAME
;=====================================================================
; LINE INPUT INTO LBUF (0-ENDED).  C=1 IF ESC
LINEIN: stz LLEN
@k:     jsr GETKEY
        cmp #CR
        beq @ok
        cmp #$1B
        beq @esc
        cmp #8
        beq @bs
        cmp #' '
        bcc @k
        cmp #$7F
        bcs @k
        ldx LLEN
        cpx #30
        bcs @k
        sta LBUF,x
        inc LLEN
        jsr OUTC
        bra @k
@bs:    lda LLEN
        beq @k
        dec LLEN
        jsr PRS
        .byte 8," ",8,0
        bra @k
@ok:    ldx LLEN
        stz LBUF,x
        jsr CRLF
        clc
        rts
@esc:   jsr CRLF
        sec
        rts

; ASK FOR A NAME (PROMPT AT MP) -> FNAME, FDRV.  C=1: NONE (OR ESC)
ASKNAME: jsr PRMP
        jsr LINEIN
        bcc SETNAME
        rts
; LBUF -> FNAME, FDRV
SETNAME: ldx #0
        ldy #0
@sk:    lda LBUF,x
        cmp #' '
        bne @d
        inx
        bra @sk
@d:     lda DEFDRV
        sta FDRV
        lda LBUF+1,x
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
        clc
@r:     rts
@bad:   lda #<M_DRV
        ldy #>M_DRV
        jmp DONE
M_DRV:  .byte "THE DRIVE MUST BE A TO P",0

; A NAME THAT MUST BE THERE: C=0 OK, ELSE BACK TO THE MENU
NEEDNAME:
        jsr ASKNAME
        bcs @x              ; (ESC)
        lda FNAME
        beq @x
        clc
        rts
@x:     jmp MENU

; FIND IT ON ITS DRIVE, OR SAY SO
OPENF:  lda FDRV
        jsr SETDRV
        jsr FINDFILE
        bcs @no
        rts
@no:    lda #<M_NOF
        ldy #>M_NOF
        jmp DONE
M_NOF:  .byte "THERE IS NO FILE OF THAT NAME ON THAT DRIVE",0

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

; MAKE THE FILE FNAME WITH NTRK TRACKS ("MS 0000 xxFF NAME") AND FIND IT
MAKEF:  lda FDRV
        jsr SETDRV
        lda #<MSCMD
        sta MP
        lda #>MSCMD
        sta MP+1
        jsr CMDSTART
        lda NTRK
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
        bcs @bad
        rts
@bad:   lda #<M_DISK
        ldy #>M_DISK
        jmp XABORT
MSCMD:  .byte "MS 0000 ",0
MSFF:   .byte "FF ",0

; "SA TT,S=HHLL/P": TRACK A, SECTOR SECT, MEMORY BP, PAGES PAGES
SAVESEC: pha
        lda #<SACMD
        sta MP
        lda #>SACMD
        sta MP+1
        jsr CMDSTART
        pla
        jsr CMDHEX
        lda #','
        jsr CMDCH
        lda SECT
        ora #'0'
        cmp #'9'+1
        bcc @s
        adc #6              ; (10-15 AS A-F)
@s:     jsr CMDCH
        lda #'='
        jsr CMDCH
        lda BP+1
        jsr CMDHEX
        lda BP
        jsr CMDHEX
        lda #'/'
        jsr CMDCH
        lda PAGES
        ora #'0'
        jsr CMDCH
        jsr CMDEND
        jmp DOSCALL
SACMD:  .byte "SA ",0

;=====================================================================
; S - SEND AN EXACT COPY
;=====================================================================
M_SEND: lda #<P_SEND
        sta MP
        lda #>P_SEND
        sta MP+1
        jsr NEEDNAME
        jsr OPENF
        jsr GOSEND          ; (WAITS FOR THE PC)
        lda #'X'            ; HEADER
        jsr PUTX
        lda #'6'
        jsr PUTX
        lda #'5'
        jsr PUTX
        lda #1
        jsr PUTX
        lda FTRKN
        jsr PUTX
        ldx #0              ; THE NAME, SPACE-PADDED
@nm:    lda FNAME,x
        beq @np
        jsr PUTX
        inx
        bra @nm
@np:    cpx #14
        beq @tr
        lda #' '
        jsr PUTX
        inx
        bra @np
@tr:    stz KIDX
@t:     lda KIDX            ; EACH TRACK: "EX 5C00=TT"
        cmp FTRKN
        beq @end
        jsr TRKNUM
        pha
        lda #<EXCMD
        sta MP
        lda #>EXCMD
        sta MP+1
        jsr CMDSTART
        pla
        jsr CMDHEX
        jsr CMDEND
        jsr DOSCALL
        lda #<TBUF          ; ITS LENGTH: 4, THEN $76 S P DATA "GS" ...
        sta BP
        lda #>TBUF
        sta BP+1
        lda #<(TBUF+4)
        sta GP
        lda #>(TBUF+4)
        sta GP+1
@sec:   lda (GP)
        cmp #$76
        bne @len
        ldy #2
        lda (GP),y          ; PAGES
        clc
        adc GP+1
        sta GP+1
        clc
        lda GP
        adc #5
        sta GP
        bcc @sec
        inc GP+1
        bra @sec
@len:   lda BP              ; SEND TBUF..GP
        cmp GP
        bne @b
        lda BP+1
        cmp GP+1
        beq @tz
@b:     lda (BP)
        jsr PUTX
        inc BP
        bne @len
        inc BP+1
        bra @len
@tz:    lda #0              ; END OF THE TRACK
        jsr PUTX
        inc KIDX
        bra @t
@end:   jsr SXEND
        lda #<M_SENT
        ldy #>M_SENT
        jmp DONE
P_SEND: .byte "File to send: ",0
EXCMD:  .byte "EX 5C00=",0
M_SENT: .byte "SENT",0

; READY THE PC, THEN WAIT FOR IT
GOSEND: jsr PRS
        .byte "Now start the XMODEM receive in Tera Term (ESC stops)...",CR,LF,0
        jmp SXSTART
GORECV: jsr PRS
        .byte "Now start the XMODEM send in Tera Term (ESC stops)...",CR,LF,0
        jmp RXSTART

;=====================================================================
; R - RECEIVE AN EXACT COPY
;=====================================================================
M_RECV: lda #<P_RECV
        sta MP
        lda #>P_RECV
        sta MP+1
        jsr ASKNAME
        bcc @1
        jmp MENU
@1:     stz USEHDR
        lda FNAME
        bne @2
        inc USEHDR
@2:     jsr GORECV
        ldx #0              ; "X65",1
@h:     jsr GETXE
        cmp X65SIG,x
        beq :+
        jmp @notx
:
        inx
        cpx #4
        bne @h
        jsr GETXE           ; TRACKS
        sta NTRK
        cmp #1
        bcs :+
        jmp @notx
:
        cmp #32
        bcc :+
        jmp @notx
:
        ldx #0              ; THE NAME IT WAS SENT WITH
@n:     jsr GETXE
        ldy USEHDR
        beq @n2
        cmp #' '
        bne @n1
        lda #0
@n1:    sta FNAME,x
@n2:    inx
        cpx #14
        bne @n
        stz FNAME+14
        lda FNAME
        bne :+
        jmp @notx
:
        jsr MAKEF
        stz KIDX
@t:     lda KIDX            ; EACH TRACK
        cmp NTRK
        bne :+
        jmp @end
:
        jsr TRKNUM
        sta TRK
        jsr GETXE           ; "CW" TRACK "X"
        cmp #'C'
        beq :+
        jmp @notx
:
        jsr GETXE
        cmp #'W'
        beq :+
        jmp @notx
:
        jsr GETXE
        jsr GETXE
        cmp #'X'
        beq :+
        jmp @notx
:
        lda TRK             ; FORMAT IT
        jsr SEEK
        jsr INITTRK
@s:     jsr GETXE           ; $76 SECTOR PAGES DATA "GS", OR 0
        cmp #0
        beq @tn
        cmp #$76
        beq :+
        jmp @notx
:
        jsr GETXE
        sta SECT
        cmp #1
        bcs :+
        jmp @notx
:
        cmp #16
        bcc :+
        jmp @notx
:
        jsr GETXE
        sta PAGES
        cmp #1
        bcc @notx
        cmp #9
        bcs @notx
        lda #<TBUF
        sta BP
        lda #>TBUF
        sta BP+1
        lda PAGES
        sta DPG
        ldy #0
@d:     jsr GETXE
        sta (BP),y
        iny
        bne @d
        inc BP+1
        dec DPG
        bne @d
        jsr GETXE
        cmp #'G'
        bne @notx
        jsr GETXE
        cmp #'S'
        bne @notx
        lda #<TBUF
        sta BP
        lda #>TBUF
        sta BP+1
        lda TRK
        jsr SAVESEC
        bra @s
@tn:    inc KIDX
        jmp @t
@end:   jsr RXREST          ; (THE PADDING AND THE END)
        jmp SAYRCVD
@notx:  lda #<M_NOTX
        ldy #>M_NOTX
        jmp XABORT
P_RECV: .byte "Save it as (RETURN = the name it was sent with): ",0
X65SIG: .byte "X65",1
M_NOTX: .byte "THAT IS NOT AN XM65 COPY (USE U FOR A TEXT FILE)",0
M_RCVD: .byte " RECEIVED",0

; "B:NAME RECEIVED", BACK TO THE MENU
SAYRCVD: stz XACT
        jsr DRAIN
        jsr CRLF
        lda FDRV
        ora #$40
        jsr OUTC
        lda #':'
        jsr OUTC
        lda #<FNAME
        sta MP
        lda #>FNAME
        sta MP+1
        jsr PRMP
        lda #<M_RCVD
        sta MP
        lda #>M_RCVD
        sta MP+1
        jmp DONE2

; THE NEXT BYTE; THE END OF THE TRANSFER HERE IS AN ERROR
GETXE:  phx
        phy
        jsr GETX
        ply
        plx
        bcs @short
        rts
@short: lda #<M_SHORT
        ldy #>M_SHORT
        jmp DONE
M_SHORT: .byte "THE TRANSFER ENDED TOO SOON",0
; READ TO THE END OF THE TRANSFER
RXREST: jsr GETX
        bcc RXREST
        rts

;=====================================================================
; T - SEND A DOCUMENT, ASSEMBLER OR BASIC FILE AS TEXT
;=====================================================================
        .bss
LTYP:   .res 1
LBSPG:  .res 1
DST:    .res 2
DEN:    .res 2
RDOFF:  .res 2
RDIDX:  .res 1
LAST:   .res 1
RCNT:   .res 1
NUMB:   .res 7
NZ:     .res 1
NDIG:   .res 1
        .code
M_TSEND: lda #<P_TSEND
        sta MP
        lda #>P_TSEND
        sta MP+1
        jsr NEEDNAME
        jsr OPENF
        lda #$FF            ; ITS HEADER
        sta RDIDX
        lda #0
        jsr LOADTRK
        lda TRKBUF
        sec
        sbc #$7D
        cmp #3
        bcs @badf
        sta LTYP
        lda TRKBUF+1
        sta LBSPG
        lda #5
        ldx LTYP
        cpx #2
        bne @d
        lda #6
@d:     sta DST
        stz DST+1
        sec
        lda TRKBUF+2
        sbc #$79
        sta DEN
        lda TRKBUF+3
        sbc LBSPG
        sta DEN+1
        bcc @badf
        lda FTRKN           ; INSIDE THE FILE?
        asl a
        asl a
        asl a
        cmp DEN+1
        bcc @badf
        lda DST
        sta RDOFF
        stz RDOFF+1
        lda LTYP
        cmp #2
        bne @go
        jsr KWCHECK
@go:    jsr GOSEND
        lda LTYP
        beq @tx
        cmp #1
        beq @as
        jsr TXBAS
        bra @e
@as:    jsr TXASM
        bra @e
@tx:    jsr TXTEXT
@e:     jsr SXEND
        lda #<M_SENT
        ldy #>M_SENT
        jmp DONE
@badf:  lda #<M_BADF
        ldy #>M_BADF
        jmp DONE
P_TSEND: .byte "File to send as text: ",0
M_BADF: .byte "THAT IS NOT A DOCUMENT, ASSEMBLER OR BASIC FILE (USE S FOR A COPY)",0

KWCHECK: lda KWTAB
        cmp #'E'
        bne @no
        lda KWTAB+1
        cmp #'N'
        bne @no
        lda KWTAB+2
        cmp #'D'|$80
        bne @no
        rts
@no:    lda #<M_NOKW
        ldy #>M_NOKW
        jmp DONE
M_NOKW: .byte "FOR BASIC FILES, RUN BASIC (BA) ONCE FIRST, THEN EXIT AND RUN XM65",0

; READ TRACK A OF THE FILE INTO TRKBUF ("CA 5C00=TT,1")
LOADTRK: cmp RDIDX
        beq @r
        sta RDIDX
        jsr TRKNUM
        pha
        lda #<CACMD
        sta MP
        lda #>CACMD
        sta MP+1
        jsr CMDSTART
        pla
        jsr CMDHEX
        lda #<SEC1
        sta MP
        lda #>SEC1
        sta MP+1
        jsr CMDSTR
        jsr CMDEND
        jmp DOSCALL
@r:     rts
CACMD:  .byte "CA 5C00=",0
SEC1:   .byte ",1",0

; THE NEXT BYTE OF THE FILE'S TEXT.  C=1 AT THE END
FGETB:  lda RDOFF
        cmp DEN
        bne @1
        lda RDOFF+1
        cmp DEN+1
        bne @1
        sec
        rts
@1:     lda RDOFF+1
        lsr a
        lsr a
        lsr a
        jsr LOADTRK
        lda RDOFF
        sta GP2
        lda RDOFF+1
        and #$07
        clc
        adc #>TRKBUF
        sta GP2+1
        lda (GP2)
        inc RDOFF
        bne @2
        inc RDOFF+1
@2:     clc
        rts

; TEXT OUT: A CR BECOMES CR LF
PUTT:   cmp #CR
        bne @p
        jsr PUTX
        lda #LF
@p:     jmp PUTX

TXTEXT: jsr FGETB
        bcs @r
        cmp #0
        beq TXTEXT
        cmp #LF
        beq TXTEXT
        jsr PUTT
        bra TXTEXT
@r:     rts

TXASM:
@line:  jsr FGETB           ; LINE NUMBER (DROPPED)
        bcs @r
        jsr FGETB
        bcs @r
        lda #' '
        sta LAST
@ch:    jsr FGETB
        bcs @r
        cmp #CR
        beq @eol
        cmp #$80
        bcs @rep
        cmp #' '
        bcc @ch
        sta LAST
        jsr PUTT
        bra @ch
@eol:   jsr PUTT
        bra @line
@rep:   eor #$FF
        inc a
        sta RCNT
@rl:    lda LAST
        jsr PUTT
        dec RCNT
        bne @rl
        bra @ch
@r:     rts

TXBAS:
@line:  jsr FGETB           ; LINK: 0 ENDS IT
        bcc :+
        jmp @r
:
        sta TMP
        jsr FGETB
        bcs @r
        ora TMP
        beq @r
        jsr FGETB           ; LINE NUMBER
        bcs @r
        sta TMP
        jsr FGETB
        bcs @r
        sta TMP+1
        jsr NUMSTR
        ldx #0
@n:     lda NUMB,x
        beq @n2
        jsr PUTT
        inx
        bra @n
@n2:    lda #' '
        jsr PUTT
@ch:    jsr FGETB
        bcs @r
        cmp #0
        beq @eol
        cmp #$80
        bcs @kw
        jsr PUTT
        bra @ch
@eol:   lda #CR
        jsr PUTT
        bra @line
@kw:    and #$7F
        tax
        lda #<KWTAB
        sta GP
        lda #>KWTAB
        sta GP+1
@sk:    cpx #0
        beq @out
@s2:    lda (GP)
        beq @unk
        jsr GPINC
        cmp #$80
        bcc @s2
        dex
        bra @sk
@out:   lda (GP)
        beq @unk
        pha
        and #$7F
        jsr PUTT
        jsr GPINC
        pla
        bpl @out
        bra @ch
@unk:   lda #'?'
        jsr PUTT
        bra @ch
@r:     rts
GPINC:  inc GP
        bne @r
        inc GP+1
@r:     rts

; 16-BIT TMP -> DECIMAL TEXT IN NUMB (0-ENDED)
NUMSTR: ldy #0
        ldx #4
        stz NZ
@p:     stz NDIG
@s:     lda TMP+1
        cmp P10H,x
        bne @c
        lda TMP
        cmp P10L,x
@c:     bcc @dg
        lda TMP
        sbc P10L,x
        sta TMP
        lda TMP+1
        sbc P10H,x
        sta TMP+1
        inc NDIG
        bra @s
@dg:    lda NDIG
        ora NZ
        bne @put
        cpx #0
        bne @nx
@put:   lda NDIG
        ora #'0'
        sta NUMB,y
        iny
        sta NZ
@nx:    dex
        bpl @p
        lda #0
        sta NUMB,y
        rts
P10L:   .byte <1,<10,<100,<1000,<10000
P10H:   .byte >1,>10,>100,>1000,>10000
; A (0-255) IN DECIMAL (FOR GOTO)
PRDEC:  sta TMP
        stz TMP+1
        jsr NUMSTR
        ldx #0
@l:     lda NUMB,x
        beq @r
        jsr OUTC
        inx
        bra @l
@r:     rts

;=====================================================================
; U - RECEIVE A TEXT FILE AS A WP65 DOCUMENT
;=====================================================================
M_TRECV: lda #<P_TRECV
        sta MP
        lda #>P_TRECV
        sta MP+1
        jsr NEEDNAME
        jsr PRS
        .byte "Type:  D WP65 document,  A assembler source,  B BASIC program? ",0
        jsr GETKEY
        jsr UPPER
        ldx #0
        cmp #'D'
        beq @ty
        inx
        cmp #'A'
        beq @ty
        inx
        cmp #'B'
        beq @ty
        jmp MENU
@ty:    stx UTYPE
        jsr OUTC
        jsr CRLF
        ldx UTYPE
        lda #$3A            ; WHERE THE IMAGE STARTS ($XX79)
        cpx #1
        bne @hi
        lda #$32
@hi:    sta UHI
        cpx #2
        bne @nb
        jsr KWCHECK         ; BASIC: ITS KEYWORDS
        jsr KWTOKS
@nb:    lda #<(TBUF+5)
        sta BP
        lda #>(TBUF+5)
        sta BP+1
        stz COL
        stz PREV
        stz EOFSEEN
        stz LBL
        stz PRVSET
        stz TLINES
        stz TLINES+1
        lda #10
        sta LNUM
        stz LNUM+1
        lda UTYPE
        cmp #2
        bne @go
        lda #0              ; BASIC: $XX7E = 0
        jsr OPUT
@go:    jsr GORECV
@l:     jsr GETX
        bcs @end
        ldx EOFSEEN         ; (NOTHING AFTER A ^Z)
        bne @l
        cmp #SUB
        bne @1
        inc EOFSEEN
        bra @l
@1:     cmp #LF             ; CR LF, LF AND CR ALL END A LINE
        bne @2
        ldx PREV
        sta PREV
        cpx #CR
        beq @l
        lda #CR
        bra @put
@2:     sta PREV
        cmp #CR
        beq @put
        cmp #9              ; TAB: SPACES TO THE NEXT 8
        bne @3
@tab:   lda #' '
        jsr EMIT
        lda COL
        and #7
        bne @tab
        bra @l
@3:     cmp #' '
        bcc @l
        cmp #$7F
        bcs @l
@put:   jsr EMIT
        bra @l
@end:   lda UTYPE           ; THE LAST LINE, IF IT HAD NO CR
        beq @sz
        lda LBL
        beq @fin
        jsr LINEDONE
@fin:   lda UTYPE
        cmp #2
        bne @sz
        lda #0              ; BASIC ENDS WITH A LINK OF 0
        jsr OPUT
        lda #0
        jsr OPUT
@sz:    sec                 ; SIZE = BP - TBUF
        lda BP
        sbc #<TBUF
        sta TMP
        lda BP+1
        sbc #>TBUF
        sta TMP+1
        lda UTYPE           ; THE HEADER: START, END, TRACKS
        clc
        adc #$7D
        sta TBUF
        lda UHI
        sta TBUF+1
        clc
        lda TMP
        adc #$79
        sta TBUF+2
        lda TMP+1
        adc UHI
        sta TBUF+3
        lda TMP             ; TRACKS = (SIZE-1)/2048 + 1
        sec
        sbc #1
        lda TMP+1
        sbc #0
        lsr a
        lsr a
        lsr a
        inc a
        sta NTRK
        sta TBUF+4
        jsr MAKEF
        stz KIDX
        lda #<TBUF
        sta BP
        lda #>TBUF
        sta BP+1
        lda #1
        sta SECT
        lda #8
        sta PAGES
@w:     lda KIDX            ; "SA TT,1=MMMM/8" FOR EACH TRACK
        cmp NTRK
        beq @ok
        jsr TRKNUM
        jsr SAVESEC
        clc
        lda BP+1
        adc #8
        sta BP+1
        inc KIDX
        bra @w
@ok:    jmp SAYRCVD
P_TRECV: .byte "Save it as: ",0

; A CHARACTER OF THE TEXT: A DOCUMENT TAKES IT AS IT IS; ASSEMBLER AND
; BASIC ARE BUILT A LINE AT A TIME
EMIT:   ldx UTYPE
        bne @ln
        jmp TSTORE
@ln:    cmp #CR
        bne @c
        stz COL
        jmp LINEDONE
@c:     inc COL
        ldx LBL
        cpx #250
        bcs @long
        sta LB2,x
        inc LBL
        rts
@long:  lda #<M_LONG
        ldy #>M_LONG
        jmp LINEERR
M_LONG: .byte "IS TOO LONG (250 CHARACTERS AT MOST)",0

; ONE BYTE OF THE FILE IMAGE
OPUT:   ldx BP+1
        cpx #>TEXTMAX
        bcs @full
        sta (BP)
        inc BP
        bne @r
        inc BP+1
@r:     rts
@full:  lda #<M_FULL
        ldy #>M_FULL
        jmp XABORT

; STOP: "LINE n OF THE TEXT " AND THE REASON (A/Y)
LINEERR: pha
        phy
        jsr SENDCAN
        stz XACT
        jsr DRAIN
        jsr PRS
        .byte CR,LF,"LINE ",0
        clc
        lda TLINES
        adc #1
        sta TMP
        lda TLINES+1
        adc #0
        sta TMP+1
        jsr NUMSTR
        ldx #0
@n:     lda NUMB,x
        beq @n2
        jsr OUTC
        inx
        bra @n
@n2:    jsr PRS
        .byte " OF THE TEXT ",0
        ply
        pla
        sta MP
        sty MP+1
        jmp DONE2

; A WHOLE LINE IS IN LB2/LBL: PUT IT IN THE FILE
LINEDONE:
        lda UTYPE
        cmp #1
        beq @as
        jsr BASLINE
        bra @nx
@as:    jsr ASMLINE
@nx:    stz LBL
        inc TLINES
        bne @r
        inc TLINES+1
@r:     rts

; ASSEMBLER: NUMBER (10, 20, ...), THE TEXT WITH RUNS OF SPACES PACKED, CR.
; A LINE NUMBER AT THE START OF THE TEXT, AS AN AS LISTING SHOWS IT
; ("00010 ; ...", THE NUMBER AND ONE SPACE), IS LEFT OUT: AS SOURCE
; NEVER STARTS WITH A DIGIT
ASMLINE: lda LNUM
        jsr OPUT
        lda LNUM+1
        jsr OPUT
        ldx #0
@dg:    cpx LBL             ; PAST ANY DIGITS
        beq @nd
        lda LB2,x
        cmp #'0'
        bcc @nd
        cmp #'9'+1
        bcs @nd
        inx
        bra @dg
@nd:    txa                 ; NONE: THE LINE AS IT IS
        beq @ch
        cpx LBL             ; ONLY A NUMBER: AN EMPTY LINE
        beq @ch
        lda LB2,x           ; THE NUMBER AND ITS SPACE GO
        cmp #' '
        bne @all
        inx
        bra @ch
@all:   ldx #0
@ch:    cpx LBL
        beq @eol
        lda LB2,x
        cmp #' '
        bne @put
        stx TI              ; A RUN OF SPACES?
@run:   inx
        cpx LBL
        beq @re
        lda LB2,x
        cmp #' '
        beq @run
@re:    txa
        sec
        sbc TI
        cmp #3
        bcs @pack
        ldx TI
        lda #' '
@put:   phx
        jsr OPUT
        plx
        inx
        bra @ch
@pack:  dec a               ; ONE SPACE, THEN K-1 REPEATS (128 A BYTE)
        sta RCNT
        phx
        lda #' '
        jsr OPUT
@pk:    lda RCNT
        cmp #129
        bcc @p1
        lda #128
@p1:    pha
        eor #$FF
        inc a
        jsr OPUT
        pla
        eor #$FF
        sec
        adc RCNT
        sta RCNT
        bne @pk
        plx
        bra @ch
@eol:   lda #CR
        jsr OPUT
        clc
        lda LNUM
        adc #10
        sta LNUM
        bcc @r
        inc LNUM+1
@r:     rts

; BASIC: LINK, LINE NUMBER, TOKENS, 0.  A BLANK LINE IS LEFT OUT
BASLINE: ldx #0
@sp:    cpx LBL
        beq @r
        lda LB2,x
        cmp #' '
        bne @num
        inx
        bra @sp
@r:     rts
@num:   stz LNUM
        stz LNUM+1
        jsr ISDIG
        bcs @nonum
@dg:    cpx LBL
        beq @dn
        lda LB2,x
        jsr ISDIG
        bcs @dn
        pha                 ; LNUM = LNUM*10 + DIGIT
        lda LNUM
        sta TMP
        lda LNUM+1
        sta TMP+1
        asl LNUM
        rol LNUM+1
        asl LNUM
        rol LNUM+1
        clc
        lda LNUM
        adc TMP
        sta LNUM
        lda LNUM+1
        adc TMP+1
        sta LNUM+1
        asl LNUM
        rol LNUM+1
        pla
        and #$0F
        clc
        adc LNUM
        sta LNUM
        bcc @d2
        inc LNUM+1
@d2:    lda LNUM+1
        cmp #$FA
        bcs @big
        inx
        bra @dg
@nonum: lda #<M_NONUM
        ldy #>M_NONUM
        jmp LINEERR
@big:   lda #<M_BIG
        ldy #>M_BIG
        jmp LINEERR
@order: lda #<M_ORDER
        ldy #>M_ORDER
        jmp LINEERR
@dn:    lda PRVSET          ; IN ORDER?
        beq @o1
        lda PRVNUM+1
        cmp LNUM+1
        bne @o0
        lda PRVNUM
        cmp LNUM
@o0:    bcs @order
@o1:    lda #1
        sta PRVSET
        lda LNUM
        sta PRVNUM
        lda LNUM+1
        sta PRVNUM+1
        cpx LBL             ; ONE SPACE AFTER THE NUMBER IS DROPPED
        beq @tk
        lda LB2,x
        cmp #' '
        bne @tk
        inx
@tk:    stx TI
        jsr TOKEN
        sec                 ; LINK = $XX79 + (BP - TBUF) + 4 + TLN + 1
        lda BP
        sbc #<TBUF
        sta TMP
        lda BP+1
        sbc #>TBUF
        sta TMP+1
        clc
        lda TMP
        adc #$79+5
        sta TMP
        lda TMP+1
        adc UHI
        sta TMP+1
        clc
        lda TMP
        adc TLN
        sta TMP
        bcc @l1
        inc TMP+1
@l1:    lda TMP
        jsr OPUT
        lda TMP+1
        jsr OPUT
        lda LNUM
        jsr OPUT
        lda LNUM+1
        jsr OPUT
        ldx #0
@out:   cpx TLN
        beq @o2
        lda TOKB,x
        phx
        jsr OPUT
        plx
        inx
        bra @out
@o2:    lda #0
        jmp OPUT
M_NONUM: .byte "HAS NO BASIC LINE NUMBER",0
M_BIG:  .byte "HAS A LINE NUMBER OF 64000 OR MORE",0
M_ORDER: .byte "IS OUT OF ORDER (BASIC LINE NUMBERS MUST GO UP)",0
ISDIG:  cmp #'0'
        bcc @no
        cmp #'9'+1
        bcs @no
        clc
        rts
@no:    sec
        rts

; THE TOKENS FOR REM, DATA AND PRINT (FOR ?)
KWTOKS: ldx #<S_REM
        ldy #>S_REM
        jsr KWFIND
        sta TOKREM
        ldx #<S_DATA
        ldy #>S_DATA
        jsr KWFIND
        sta TOKDAT
        ldx #<S_PRINT
        ldy #>S_PRINT
        jsr KWFIND
        sta TOKPRT
        rts
S_REM:  .byte "REM",0
S_DATA: .byte "DATA",0
S_PRINT: .byte "PRINT",0
KWFIND: stx MP
        sty MP+1
        ldy #0
@c:     lda (MP),y
        sta LB2,y
        beq @e
        iny
        bra @c
@e:     sty LBL
        stz TI
        jsr KWMATCH
        bcc @r
        lda #0
@r:     stz LBL
        rts

; IS A KEYWORD AT LB2,TI?  C=0: A = TOKEN, TI MOVED PAST IT
KWMATCH: lda #<KWTAB
        sta GP
        lda #>KWTAB
        sta GP+1
        lda #$80
        sta KTOK
@kw:    lda (GP)
        beq @no
        ldy #0
        ldx TI
@c:     cpx LBL
        beq @miss
        lda LB2,x
        jsr UPPER
        sta KCH
        lda (GP),y
        and #$7F
        cmp KCH
        bne @miss
        lda (GP),y
        bmi @hit
        iny
        inx
        bra @c
@hit:   inx
        stx TI
        lda KTOK
        clc
        rts
@miss:  lda (GP),y
        bmi @m2
        iny
        bra @miss
@m2:    tya
        sec
        adc GP
        sta GP
        bcc @m3
        inc GP+1
@m3:    inc KTOK
        bra @kw
@no:    sec
        rts

; LB2 FROM TI -> TOKENS IN TOKB/TLN, AS BASIC DOES IT
TOKEN:  stz TLN
        stz TQ
        stz TD
@l:     ldx TI
        cpx LBL
        beq @r
        lda LB2,x
        ldy TQ
        beq @1
        cmp #'"'
        bne @cp
        stz TQ
        bra @cp
@1:     cmp #'"'
        bne @2
        inc TQ
        bra @cp
@2:     ldy TD
        beq @3
        cmp #':'
        bne @cp
        stz TD
        bra @cp
@3:     cmp #'?'
        bne @4
        lda TOKPRT
        bne @cp
        lda #'?'
        bra @cp
@4:     cmp #' '
        beq @cp
        cmp #'0'
        bcc @kw
        cmp #'<'
        bcc @cp
@kw:    jsr KWMATCH
        bcs @lit
        jsr TPUT
        cmp TOKDAT
        bne @k2
        lda #1
        sta TD
        bra @l
@k2:    cmp TOKREM
        bne @l
@rem:   ldx TI
        cpx LBL
        beq @r
        lda LB2,x
        jsr TPUT
        inc TI
        bra @rem
@lit:   ldx TI
        lda LB2,x
@cp:    jsr TPUT
        inc TI
        jmp @l
@r:     rts
TPUT:   ldy TLN
        cpy #250
        bcs @long
        sta TOKB,y
        inc TLN
        rts
@long:  lda #<M_LONG
        ldy #>M_LONG
        jmp LINEERR

; STORE A IN THE TEXT
TSTORE: ldx BP+1
        cpx #>TEXTMAX
        bcs @full
        sta (BP)
        inc BP
        bne @c
        inc BP+1
@c:     cmp #CR
        bne @n
        stz COL
        rts
@n:     inc COL
        rts
@full:  lda #<M_FULL
        ldy #>M_FULL
        jmp XABORT
M_FULL: .byte "THE TEXT IS TOO BIG (ABOUT 28K AT MOST)",0

;=====================================================================
; XMODEM
;=====================================================================
; ONE BYTE FROM THE LINE, WAITING ABOUT A*0.85 S.  C=1 IF NOTHING CAME
RXB:    sta TMP+1
        ldy #0
        ldx #0
@w:     lda ACIAS
        lsr a
        bcs @g
        dex
        bne @w
        dey
        bne @w
        dec TMP+1
        bne @w
        sec
        rts
@g:     lda ACIAD
        clc
        rts
SEROUT: pha
@w:     lda ACIAS
        and #2
        beq @w
        pla
        sta ACIAD
        rts

; CRC-16 (XMODEM) OF A INTO CRC
CRCUPD: eor CRC+1
        sta CRC+1
        ldx #8
@b:     asl CRC
        rol CRC+1
        bcc @n
        lda CRC
        eor #$21
        sta CRC
        lda CRC+1
        eor #$10
        sta CRC+1
@n:     dex
        bne @b
        rts

; ---- SENDING ------------------------------------------------------------
; WAIT FOR THE RECEIVER: "C" = CRC, NAK = CHECKSUM.  ESC STOPS
SXSTART:
        lda #1
        sta BLKN
        stz BI
        stz BI+1
        lda #1
        sta XACT
        lda #70             ; ABOUT A MINUTE
        sta TRIES
@w:     lda #1
        jsr RXB
        bcs @t
        cmp #'C'
        beq @crc
        cmp #NAK
        beq @sum
        cmp #$1B
        beq @esc
        cmp #CAN
        beq @esc
        bra @w
@t:     dec TRIES
        bne @w
        lda #<M_NORESP
        ldy #>M_NORESP
        jmp DONE
@esc:   lda #<M_STOP
        ldy #>M_STOP
        jmp DONE
@crc:   lda #1
        sta XCRC
        rts
@sum:   stz XCRC
        rts
M_NORESP: .byte "NO REPLY FROM THE PC",0
M_STOP: .byte "STOPPED",0

; ADD A TO THE BLOCK; A FULL BLOCK IS SENT
PUTX:   phx
        phy
        ldx BI
        sta BLK,x
        inx
        stx BI
        cpx #128
        bne @r
        jsr SNDBLK
@r:     ply
        plx
        rts

; SEND BLK (128 BYTES) AS BLOCK BLKN UNTIL IT IS ACCEPTED
SNDBLK: lda #10
        sta TRIES
@s:     lda #SOH
        jsr SEROUT
        lda BLKN
        jsr SEROUT
        lda BLKN
        eor #$FF
        jsr SEROUT
        stz CRC
        stz CRC+1
        stz SUM
        ldy #0
@d:     lda BLK,y
        jsr SEROUT
        pha
        clc
        adc SUM
        sta SUM
        pla
        jsr CRCUPD
        iny
        cpy #128
        bne @d
        lda XCRC
        beq @cs
        lda CRC+1
        jsr SEROUT
        lda CRC
        jsr SEROUT
        bra @wt
@cs:    lda SUM
        jsr SEROUT
@wt:    lda #12             ; ABOUT 10 S FOR AN ANSWER
        jsr RXB
        bcs @again
        cmp #ACK
        beq @ok
        cmp #CAN
        beq @can
        cmp #NAK
        bne @wt
@again: dec TRIES
        bne @s
        lda #<M_FAIL
        ldy #>M_FAIL
        jmp XABORT
@can:   lda #<M_CANC
        ldy #>M_CANC
        jmp DONE
@ok:    inc BLKN
        stz BI
        rts
M_FAIL: .byte "TOO MANY ERRORS - THE TRANSFER STOPPED",0
M_CANC: .byte "THE PC CANCELLED THE TRANSFER",0

; THE LAST BLOCK (PADDED WITH ^Z), THEN EOT
SXEND:  lda BI
        beq @eot
@p:     lda #SUB
        jsr PUTX
        lda BI
        bne @p
@eot:   lda #10
        sta TRIES
@e:     lda #EOT
        jsr SEROUT
        lda #6
        jsr RXB
        bcs @n
        cmp #ACK
        beq @r
@n:     dec TRIES
        bne @e
@r:     stz XACT
        rts

; ---- RECEIVING ------------------------------------------------------------
RXSTART:
        lda #1
        sta BLKN
        stz STARTED
        stz BI
        stz BI+1
        stz BLEN
        stz BLEN+1
        lda #1
        sta XACT
        sta XCRC
        rts

; THE NEXT BYTE OF THE TRANSFER.  C=1 AT THE END
GETX:   lda BI
        cmp BLEN
        bne @g
        lda BI+1
        cmp BLEN+1
        bne @g
        lda STARTED
        cmp #2              ; (2 = THE END HAS COME)
        beq @end
        jsr RXBLK
        bcs @end
        stz BI
        stz BI+1
@g:     clc                 ; BLK + BI
        lda #<BLK
        adc BI
        sta GP2
        lda #>BLK
        adc BI+1
        sta GP2+1
        lda (GP2)
        inc BI
        bne @r
        inc BI+1
@r:     clc
        rts
@end:   sec
        rts

; THE NEXT BLOCK INTO BLK/BLEN.  C=1 AT THE END (EOT)
RXBLK:  lda STARTED
        beq @first
        lda #ACK            ; THE LAST ONE WAS FINE: ASK FOR THE NEXT
        jsr SEROUT
        lda #10
        sta TRIES
        bra @wait
@first: lda #20             ; START: "C" (CRC) A FEW TIMES, THEN NAK
        sta TRIES
@hello: lda TRIES
        cmp #15
        lda #'C'
        ldx #1
        bcs @h1
        lda #NAK
        ldx #0
@h1:    stx XCRC
        jsr SEROUT
@wait:  lda #4              ; WAITING FOR A BLOCK
        ldx STARTED
        bne @w1
        lda #4
@w1:    jsr RXB
        bcs @tmo
        cmp #SOH
        beq @s128
        cmp #C_STX
        beq @s1k
        cmp #EOT
        beq @eot
        cmp #CAN
        beq @can
        ldx STARTED
        bne @wait
        cmp #$1B            ; (ESC BEFORE IT STARTS)
        bne @wait
        lda #<M_STOP
        ldy #>M_STOP
        jmp XABORT
@tmo:   dec TRIES
        bne @t1
        lda #<M_NORESP
        ldy #>M_NORESP
        jmp XABORT
@t1:    lda STARTED
        beq @hello
@nak:   lda #NAK
        jsr SEROUT
        bra @wait
@eot:   lda #ACK
        jsr SEROUT
        lda #2
        sta STARTED
        sec
        rts
@can:   lda #<M_CANC
        ldy #>M_CANC
        jmp DONE
@s128:  lda #<128
        sta BLEN
        lda #>128
        sta BLEN+1
        bra @blk
@s1k:   lda #<1024
        sta BLEN
        lda #>1024
        sta BLEN+1
@blk:   lda #2              ; BLOCK NUMBER, ITS COMPLEMENT
        jsr RXB
        bcc :+
        jmp @bad
:
        sta RBLK
        lda #2
        jsr RXB
        bcc :+
        jmp @bad
:
        sta RNBLK
        lda #<BLK           ; THE DATA
        sta GP2
        lda #>BLK
        sta GP2+1
        lda BLEN+1
        sta TMP             ; (PAGES; 0 = HALF A PAGE)
        ldy #0
@d:     phy
        lda #2
        jsr RXB
        ply
        bcs @bad
        sta (GP2),y
        iny
        lda TMP
        bne @dp
        cpy #128
        beq @dd
        bra @d
@dp:    cpy #0
        bne @d
        inc GP2+1
        dec TMP
        bne @d
@dd:    lda #2              ; CRC OR CHECKSUM
        jsr RXB
        bcs @bad
        sta RCH
        lda XCRC
        beq @chk
        lda #2
        jsr RXB
        bcs @bad
        sta RCL
@chk:   lda RBLK            ; BLOCK NUMBERS MATCH?
        eor RNBLK
        cmp #$FF
        bne @bad
        jsr BLKSUM          ; DATA RIGHT?
        bcs @bad
        lda STARTED
        bne @st
        inc STARTED         ; (THE FIRST GOOD BLOCK: THE MODE IS FIXED)
@st:    lda RBLK
        cmp BLKN
        beq @new
        clc                 ; THE LAST ONE AGAIN: ACK IT, WAIT ON
        adc #1
        cmp BLKN
        bne @seq
        lda #ACK
        jsr SEROUT
        lda #10
        sta TRIES
        jmp @wait
@seq:   lda #<M_FAIL
        ldy #>M_FAIL
        jmp XABORT
@new:   inc BLKN
        clc
        rts
@bad:   lda #1              ; THROW THE REST AWAY, ASK AGAIN
        jsr RXB
        bcc @bad
        dec TRIES
        bne @bn
        lda #<M_FAIL
        ldy #>M_FAIL
        jmp XABORT
@bn:    lda STARTED
        beq :+
        jmp @nak
:
        jmp @hello

; CHECK THE BLOCK AGAINST RCH/RCL (CRC) OR RCH (CHECKSUM).  C=1 BAD
BLKSUM: stz CRC
        stz CRC+1
        stz SUM
        lda #<BLK
        sta GP2
        lda #>BLK
        sta GP2+1
        lda BLEN+1
        sta TMP
        ldy #0
@l:     lda (GP2),y
        pha
        clc
        adc SUM
        sta SUM
        pla
        jsr CRCUPD
        iny
        lda TMP
        bne @p
        cpy #128
        beq @e
        bra @l
@p:     cpy #0
        bne @l
        inc GP2+1
        dec TMP
        bne @l
@e:     lda XCRC
        beq @cs
        lda RCL
        cmp CRC
        bne @no
        lda RCH
        cmp CRC+1
        bne @no
        clc
        rts
@cs:    lda RCH
        cmp SUM
        bne @no
        clc
        rts
@no:    sec
        rts

        .import __BSS_RUN__, __BSS_SIZE__
        .assert __BSS_RUN__+__BSS_SIZE__ <= DIRB, lderror, "PROGRAM TOO BIG"
