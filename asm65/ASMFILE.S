;=====================================================================
; ASMFILE.S - LOADING AND SAVING SOURCE FILES, AND READING THEM A LINE
; AT A TIME (FOR .INCLUDE).
;
; A FILE IS AN OS-65D WORKSPACE IMAGE OF MEMORY FROM $XX79, ONE 2K
; SECTOR (SECTOR 1) PER TRACK:
;   +0/1 START  +2/3 END  +4 TRACKS
;   START $327E  ASSEMBLER SOURCE (AS): LINES OF  NUMBER(LO,HI) TEXT CR,
;                A BYTE $80-$FF REPEATS THE CHARACTER BEFORE IT
;   START $XX7D  A WP65 DOCUMENT: THE TEXT FROM +5, LINES END IN CR
;=====================================================================
        .zeropage
FPTR:   .res 2              ; WHERE RDOFF IS IN TRKBUF (WHILE FVALID)
        .bss
FVALID: .res 1
LTYP:   .res 1              ; THE FILE BEING READ: 0 DOCUMENT, 1 ASSEMBLER
LBSPG:  .res 1
DST:    .res 2              ;   ITS TEXT: FROM DST TO DEN IN THE IMAGE
DEN:    .res 2
RDOFF:  .res 2
RDIDX:  .res 1              ;   TRACK NOW IN TRKBUF ($FF = NONE)
WOFF:   .res 2              ; WRITING
WIDX:   .res 1
WEND:   .res 2
WT:     .res 1
WMODE:  .res 1
LNUM:   .res 2
        .code

; ---- FILE NAMES ------------------------------------------------------
; ASKBUF -> FNAME (UPPER CASE, AT MOST 14) AND FDRV.  A NAME CAN START
; WITH A DRIVE, "B:NAME"; WITHOUT ONE IT IS THE DRIVE OF THE LAST FILE.
; C=1 IF THERE IS NO NAME (OR A BAD DRIVE)
SETNAME:
        lda #<ASKBUF
        sta GP
        lda #>ASKBUF
        sta GP+1
NAMEAT: ldy #0              ; THE NAME AT (GP),Y -> FNAME/FDRV
@sk:    lda (GP),y
        cmp #' '
        bne @d
        iny
        bra @sk
@d:     iny                 ; "X:" FIRST?
        lda (GP),y
        dey
        cmp #':'
        bne @c
        lda (GP),y
        jsr UPPER
        sec
        sbc #'A'-1
        beq @bad
        cmp #17             ; A-P
        bcs @bad
        sta FDRV
        iny
        iny
@c:     ldx #0
@cl:    lda (GP),y
        beq @e
        cmp #' '
        beq @e
        cmp #'"'
        beq @e
        cmp #';'
        beq @e
        jsr UPPER
        sta FNAME,x
        iny
        inx
        cpx #14
        bne @cl
@e:     stz FNAME,x
        cpx #0
        bne @ok
        sec
        rts
@ok:    clc
        rts
@bad:   lda #<M_DRV
        ldy #>M_DRV
        jsr SETMSG
        sec
        rts
M_DRV:  .byte "THE DRIVE MUST BE A TO P",0
; THE FILE'S NAME AS A SUGGESTION IN ASKBUF ("B:NAME")
SUGGEST:
        ldx #0
        lda FNAME
        beq @e
        lda FDRV
        ora #$40
        sta ASKBUF
        lda #':'
        sta ASKBUF+1
@c:     lda FNAME,x
        sta ASKBUF+2,x
        beq @e2
        inx
        bra @c
@e2:    inx
        inx
@e:     stx LLEN2
        rts
        .bss
ONAME:  .res 17
        .code
KEEPNAME:
        ldx #16
@l:     lda FNAME,x
        sta ONAME,x
        dex
        bpl @l
        rts
BACKNAME:
        ldx #16
@l:     lda ONAME,x
        sta FNAME,x
        dex
        bpl @l
        rts

; ---- OPEN A FILE: FIND IT, READ ITS FIRST TRACK, CHECK THE HEADER -------
; C=1 AND A/Y = A MESSAGE IF IT CAN'T BE READ
OPENRD: lda FDRV
        jsr SETDRV
        jsr FINDFILE
        bcc @f
        lda #<M_NOFILE
        ldy #>M_NOFILE
        sec
        rts
@f:     lda #$FF
        sta RDIDX
        stz FVALID
        lda #0
        jsr LOADTRK
        lda TRKBUF          ; TYPE FROM THE START ADDRESS
        sec
        sbc #$7D
        cmp #2
        bcs @bad
        sta LTYP
        lda TRKBUF+1
        sta LBSPG
        lda #5
        sta DST
        stz DST+1
        sec                 ; END - $XX79
        lda TRKBUF+2
        sbc #$79
        sta DEN
        lda TRKBUF+3
        sbc LBSPG
        sta DEN+1
        bcc @bad
        lda DEN+1           ; DEN >= DST
        bne @2
        lda DEN
        cmp DST
        bcc @bad
@2:     lda FTRKN           ; AND INSIDE THE FILE: DEN <= TRACKS*2048
        asl a
        asl a
        asl a
        cmp DEN+1
        bcc @bad
        bne @3
        lda DEN
        bne @bad
@3:     lda DST
        sta RDOFF
        stz RDOFF+1
        clc
        rts
@bad:   lda #<M_BADF
        ldy #>M_BADF
        sec
        rts
M_NOFILE: .byte "THERE IS NO FILE OF THAT NAME",0
M_BADF: .byte "THAT IS NOT AN ASSEMBLER SOURCE OR WP65 FILE",0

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
; READ TRACK NUMBER A OF THE FILE INTO TRKBUF ("CA 7600=TT,1")
LOADTRK:
        cmp RDIDX
        beq @r
        sta RDIDX
        jsr TRKNUM
        pha
        lda #<CACMD
        sta MP
        lda #>CACMD
        sta MP+1
        jsr CMDSTART
        lda #>TRKBUF
        jsr CMDHEX
        lda #<TRKBUF
        jsr CMDHEX
        lda #'='
        jsr CMDCH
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
CACMD:  .byte "CA ",0
SEC1:   .byte ",1",0

; THE NEXT BYTE OF THE FILE'S TEXT -> A.  C=1 AT THE END.  FPTR FOLLOWS
; RDOFF IN TRKBUF WHILE FVALID IS 1 (IT IS 0 AFTER ANYTHING ELSE USED
; TRKBUF, AND AT EACH NEW TRACK)
FGETB:  lda RDOFF
        cmp DEN
        bne @1
        lda RDOFF+1
        cmp DEN+1
        bne @1
        sec
        rts
@1:     lda FVALID
        beq @slow
@fast:  lda (FPTR)
        tax
        inc FPTR
        bne @2
        inc FPTR+1
@2:     inc RDOFF
        bne @3
        inc RDOFF+1
        lda RDOFF+1         ; A NEW TRACK NEXT TIME?
        and #$07
        bne @3
        stz FVALID
@3:     txa
        clc
        rts
@slow:  lda RDOFF+1         ; READ ITS TRACK, POINT INTO IT
        lsr a
        lsr a
        lsr a
        jsr LOADTRK
        lda RDOFF
        sta FPTR
        lda RDOFF+1
        and #$07
        clc
        adc #>TRKBUF
        sta FPTR+1
        lda #1
        sta FVALID
        bra @fast

; THE NEXT LINE OF THE FILE INTO TBUF/TBN (TABS AND OTHER CONTROL
; CHARACTERS AS SPACES).  C=1 AT THE END OF THE FILE
FLINE:  stz TBN
        lda LTYP
        beq @ch0
        jsr FGETB           ; ASSEMBLER: THE LINE NUMBER (DROPPED)
        bcs @r
        jsr FGETB
        bcs @r
@ch0:   lda #' '
        sta FLAST2
@ch:    jsr FGETB
        bcs @end
        cmp #CR
        beq @eol
        cmp #$80
        bcs @rep
        cmp #' '
        bcs @p
        cmp #$0A            ; (LF AND 0 ARE DROPPED)
        beq @ch
        cmp #0
        beq @ch
        lda #' '
@p:     sta FLAST2
        ldx TBN
        cpx #LMAX
        bcs @ch
        sta TBUF,x
        inc TBN
        bra @ch
@rep:   eor #$FF            ; 256-N MORE
        inc a
        tax
@rl:    lda FLAST2
        phx
        jsr @put
        plx
        dex
        bne @rl
        bra @ch
@end:   lda TBN             ; A LAST LINE WITHOUT ITS CR
        beq @r
@eol:   clc
        rts
@r:     sec
        rts
@put:   ldx TBN
        cpx #LMAX
        bcs @x
        sta TBUF,x
        inc TBN
@x:     rts
        .bss
FLAST2: .res 1
        .code

; TBUF -> PACKED, INSERTED AT LP.  C=1 IF THE TEXT IS FULL
TBINS:  ldx #0
@c:     cpx TBN
        beq @e
        lda TBUF,x
        sta LBUF,x
        inx
        bra @c
@e:     stx LLEN
        jsr PACK
        jmp INSCB

; ---- ^KL LOAD ---------------------------------------------------------
K_KL:   jsr SURELOSE
        bcs @x
        jsr KEEPNAME
        stz LLEN2
        jsr ASK
        .byte "File to load:",0
        bcs @b
        jsr SETNAME
        bcs @b
        jsr OPENRD
        bcs @err
        lda #<TBEG          ; EMPTY TEXT, THEN EACH LINE AT THE END
        sta TXTEND
        sta LP
        lda #>TBEG
        sta TXTEND+1
        sta LP+1
        jsr READALL
        php
        lda TXTEND          ; NOTHING?  ONE EMPTY LINE
        cmp #<TBEG
        bne @1
        lda TXTEND+1
        cmp #>TBEG
        bne @1
        jsr NEWTEXT
@1:     jsr SETKNAME
        stz KMODF
        stz SYMOK
        lda #$FF
        sta BLKB+1
        stz BLKON
        jsr GOTOP
        plp
        bcs @part
        lda #<M_LOADED
        ldy #>M_LOADED
        jsr SETMSG
@x:     jsr FULLSCR
        jmp MAIN
@part:  lda #<M_PART
        ldy #>M_PART
        jsr SETMSG
        bra @x
@err:   pha
        phy
        jsr BACKNAME
        ply
        pla
        jsr SETMSG
        bra @x
@b:     jsr BACKNAME
        bra @x
M_LOADED: .byte "LOADED",0
M_PART: .byte "THE TEXT IS FULL - ONLY PART OF THE FILE WAS READ",0
; EVERY LINE OF THE OPEN FILE, INSERTED AT LP.  C=1 IF IT DIDN'T FIT
READALL:
@l:     jsr FLINE
        bcs @ok
        jsr TBINS
        bcs @full
        inc NLTOT
        bne @l
        inc NLTOT+1
        bra @l
@ok:    clc
        rts
@full:  sec
        rts

; ---- ^KR READ A FILE IN BEFORE THE CURSOR'S LINE ------------------------
K_KR:   jsr COMMIT
        jsr KEEPNAME
        stz LLEN2
        jsr ASK
        .byte "File to read in here:",0
        bcs @b
        jsr SETNAME
        bcs @b
        jsr OPENRD
        bcs @err
        jsr BACKNAME        ; (THE SOURCE KEEPS ITS OWN NAME)
        lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        jsr READALL
        php
        jsr COUNTL
        jsr LDLINE
        lda #1
        sta KMODF
        plp
        bcc @x
        lda #<M_PART
        ldy #>M_PART
        jsr SETMSG
@x:     jsr FULLSCR
        jmp MAIN
@err:   pha
        phy
        jsr BACKNAME
        ply
        pla
        jsr SETMSG
        bra @x
@b:     jsr BACKNAME
        bra @x

; ---- ^KF THE DIRECTORY ----------------------------------------------------
K_KF:   jsr ASKKEY
        .byte "Directory of which drive?  A-P  (RETURN = this one)",0
        cmp #CR
        bne @d
        lda FDRV
        ora #$40
@d:     cmp #'A'
        bcc EDBACK
        cmp #'Q'
        bcs EDBACK
        pha
        jsr CLS
        lda #<DICMD
        sta MP
        lda #>DICMD
        sta MP+1
        jsr CMDSTART
        pla
        jsr CMDCH
        jsr CMDEND
DOSRUN: jsr DOSCALL         ; RUN IT, THEN WAIT FOR A KEY
        jsr PRS
        .byte CR,$0A,"PRESS A KEY",0
        jsr GETKEY
EDBACK: jsr FULLSCR
        jmp MAIN
DICMD:  .byte "DI ",0

; ---- ^KD ANY DOS COMMAND (DI, MO, DE, RN, CO ...) --------------------
K_KD:   stz LLEN2
        jsr ASK
        .byte "DOS command:",0
        bcs EDBACK
        lda ASKBUF          ; (NOTHING TYPED: NO)
        beq EDBACK
        stz ASKBUF+38       ; (THE DOS'S LINE IS SHORT)
        jsr CLS
        lda #<ASKBUF
        sta MP
        lda #>ASKBUF
        sta MP+1
        jsr CMDSTART
        jsr CMDEND
        bra DOSRUN

;=====================================================================
; SAVING.  ASK FOR THE NAME, COUNT THE BYTES, MAKE THE FILE WITH MS,
; THEN WRITE IT A TRACK AT A TIME, AS THE OSI ASSEMBLER'S SOURCE
;=====================================================================
K_KS:   jsr SAVESRC
        jsr FULLSCR
        jmp MAIN
SAVESRC:
        jsr COMMIT
        jsr KEEPNAME
        jsr SUGGEST
        jsr ASK
        .byte "Save as:",0
        bcc :+
        jmp @x
:
        jsr SETNAME
        bcc :+
        jmp @b
:
        lda FDRV
        jsr SETDRV
        stz WMODE           ; PASS 1: HOW BIG?
        jsr ENCODE
        lda WOFF            ; END = $3279 + SIZE
        clc
        adc #$79
        sta WEND
        lda WOFF+1
        adc #$32
        sta WEND+1
        lda WOFF            ; TRACKS = (SIZE-1)/2048 + 1
        sec
        sbc #1
        lda WOFF+1
        sbc #0
        lsr a
        lsr a
        lsr a
        inc a
        sta WT
        cmp #33
        bcs @big
        lda #<MSCMD         ; "MS 0000 xxFF NAME", xx = 8*TRACKS-2
        sta MP
        lda #>MSCMD
        sta MP+1
        jsr CMDSTART
        lda WT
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
        bcs @dsk
        lda #1              ; PASS 2: WRITE IT
        sta WMODE
        jsr ENCODE
        lda WOFF+1
        and #$07
        ora WOFF
        beq @4
        jsr FLUSHTRK
@4:     stz KMODF
        jsr SETKNAME
        lda #<M_SAVED
        ldy #>M_SAVED
        jmp SETMSG
@b:     jsr BACKNAME
@x:     rts
@dsk:   lda #<M_DISK
        ldy #>M_DISK
        jmp ERRMSG
@big:   jsr BACKNAME
        lda #<M_BIG
        ldy #>M_BIG
        jmp SETMSG
M_SAVED: .byte "SAVED",0
M_BIG:  .byte "TOO BIG FOR ONE FILE",0
MSCMD:  .byte "MS 0000 ",0
MSFF:   .byte "FF ",0

; ONE BYTE TO THE FILE
PUTB:   phx
        phy
        ldx WMODE
        beq @inc
        pha
        lda WOFF
        sta GP2
        lda WOFF+1
        and #$07
        clc
        adc #>TRKBUF
        sta GP2+1
        pla
        sta (GP2)
@inc:   inc WOFF
        bne @1
        inc WOFF+1
@1:     lda WMODE
        beq @r
        lda WOFF
        bne @r
        lda WOFF+1
        and #$07
        bne @r
        jsr FLUSHTRK
@r:     ply
        plx
        rts
; WRITE TRKBUF AS THE NEXT TRACK ("SA TT,1=7600/8")
FLUSHTRK:
        lda WIDX
        jsr TRKNUM
        pha
        lda #<SACMD
        sta MP
        lda #>SACMD
        sta MP+1
        jsr CMDSTART
        pla
        jsr CMDHEX
        lda #<SEC1
        sta MP
        lda #>SEC1
        sta MP+1
        jsr CMDSTR
        lda #'='
        jsr CMDCH
        lda #>TRKBUF
        jsr CMDHEX
        lda #<TRKBUF
        jsr CMDHEX
        lda #<SATAIL
        sta MP
        lda #>SATAIL
        sta MP+1
        jsr CMDSTR
        jsr CMDEND
        jsr DOSCALL
        inc WIDX
        rts
SACMD:  .byte "SA ",0
SATAIL: .byte "/8",0

; THE WHOLE FILE, THROUGH PUTB: THE HEADER, THEN EACH LINE AS
; NUMBER (10, 20, ...) AND ITS PACKED TEXT AS IT IS IN MEMORY
ENCODE: stz WOFF
        stz WOFF+1
        stz WIDX
        lda #$7E            ; HEADER: START $327E
        jsr PUTB
        lda #$32
        jsr PUTB
        lda WEND
        jsr PUTB
        lda WEND+1
        jsr PUTB
        lda WT
        jsr PUTB
        lda #10
        sta LNUM
        stz LNUM+1
        lda #<TBEG
        sta LP
        lda #>TBEG
        sta LP+1
@line:  jsr ATEND
        bcs @r
        lda LNUM
        jsr PUTB
        lda LNUM+1
        jsr PUTB
@ch:    lda (LP)
        pha
        jsr PUTB            ; (PUTB DOESN'T KEEP A)
        jsr LPINC
        pla
        cmp #CR
        bne @ch
        clc
        lda LNUM
        adc #10
        sta LNUM
        bcc @line
        inc LNUM+1
        bra @line
@r:     rts

;=====================================================================
; .INCLUDE FILES ARE READ A LINE AT A TIME.  THE STATE OF EACH OPEN ONE
; IS KEPT ON THE SOURCE STACK (ASMA.S): THESE COPY IT IN AND OUT.
;=====================================================================
FSTATE  = 10                ; BYTES OF STATE
; SAVE THE FILE STATE TO (TP)
FSAVE:  ldy #0
        lda LTYP
        sta (TP),y
        iny
        lda FTRK0
        sta (TP),y
        iny
        lda FTRKN
        sta (TP),y
        iny
        lda DEN
        sta (TP),y
        iny
        lda DEN+1
        sta (TP),y
        iny
        lda RDOFF
        sta (TP),y
        iny
        lda RDOFF+1
        sta (TP),y
        iny
        lda FDRV
        sta (TP),y
        rts
; AND BACK (THE TRACK IS READ AGAIN WHEN NEEDED)
FLOAD:  ldy #0
        lda (TP),y
        sta LTYP
        iny
        lda (TP),y
        sta FTRK0
        iny
        lda (TP),y
        sta FTRKN
        iny
        lda (TP),y
        sta DEN
        iny
        lda (TP),y
        sta DEN+1
        iny
        lda (TP),y
        sta RDOFF
        iny
        lda (TP),y
        sta RDOFF+1
        iny
        lda (TP),y
        sta FDRV
        lda #$FF
        sta RDIDX
        stz FVALID
        lda FDRV
        jmp SETDRV
