;=====================================================================
; ASMOUT.S - WHERE THE CODE GOES: INTO MEMORY, TO A DISK FILE (AS MS
; MAKES THEM, SO MR LOADS AND RUNS IT), OR A LISTING ON THE SCREEN.
; ALSO ^KG (RUN) AND THE SYMBOLS FOR BUG65.
;=====================================================================
LOWLO   = $1300             ; FREE FOR CODE IN MEMORY
LOWHI   = $2200

        .zeropage
OBP:    .res 2              ; DISK: WHERE THE NEXT BYTE GOES IN OBUF
        .bss
OUTNM:  .res 17             ; THE CODE FILE'S NAME AND DRIVE
OBUF:   .res 2              ; ITS 2K BUFFER (ABOVE THE SOURCE)
OBN:    .res 2              ; BYTES IN IT
OCHK:   .res 1              ; CHUNKS WRITTEN (0 = THE FIRST, 7 PAGES)
OTRK0:  .res 1
OADR:   .res 2              ; THE ADDRESS THE NEXT BYTE IN THE FILE IS FOR
LNB:    .res 1              ; LISTING: BYTES ON THIS LINE
LBY:    .res 3
LHAS:   .res 1              ;   1 = ADDRESS, 2 = VALUE
LSTOP:  .res 1
LVAL:   .res 2
EXPN:   .res 2
        .code

;---------------------------------------------------------------------
; ONE BYTE OF CODE AT PC
;---------------------------------------------------------------------
EMIT:   pha
        lda PASS
        cmp #2
        beq @p2
        lda CODEANY         ; PASS 1: THE LOWEST AND HIGHEST ADDRESSES
        bne @lh
        lda #1
        sta CODEANY
        lda PC
        sta CODELO
        sta CODEHI
        lda PC+1
        sta CODELO+1
        sta CODEHI+1
        lda RUNSET
        bne @cnt
        lda PC
        sta RUNADR
        lda PC+1
        sta RUNADR+1
        bra @cnt
@lh:    lda PC+1            ; PC < CODELO?
        cmp CODELO+1
        bne @1
        lda PC
        cmp CODELO
@1:     bcs @2
        lda PC
        sta CODELO
        lda PC+1
        sta CODELO+1
@2:     lda CODEHI+1        ; PC > CODEHI?
        cmp PC+1
        bne @3
        lda CODEHI
        cmp PC
@3:     bcs @cnt
        lda PC
        sta CODEHI
        lda PC+1
        sta CODEHI+1
@cnt:   inc NBYTES
        bne @n
        inc NBYTES+1
@n:     pla
        jmp PCINC
@p2:    lda #1              ; PASS 2: THE LISTING
        sta LHAS
        ldx LNB
        cpx #3
        bcs @l
        pla
        pha
        sta LBY,x
@l:     inc LNB
        lda OMODE
        beq @mem
        cmp #1
        beq @dsk
        pla                 ; (LISTING ONLY)
        jmp PCINC
@mem:   jsr MEMOK
        lda PC
        sta OBP
        lda PC+1
        sta OBP+1
        pla
        sta (OBP)
        jmp PCINC
@dsk:   pla
        jsr DSKB
        jmp PCINC

; MAY CODE GO AT PC?  $0200-$21FF, OR BETWEEN THE SOURCE AND THE SYMBOLS
MEMOK:  lda PC+1
        cmp #>LOWLO
        bcc @bad
        cmp #>LOWHI
        bcc @ok
        cmp TXTEND+1        ; PC >= TXTEND
        bcc @bad
        bne @1
        lda PC
        cmp TXTEND
        bcc @bad
@1:     lda PC+1            ; PC < TABBOT
        cmp TABBOT+1
        bcc @ok
        bne @bad
        lda PC
        cmp TABBOT
        bcs @bad
@ok:    rts
@bad:   ldx #0              ; "CODE AT " + "$XXXX WOULD GO OVER ..."
        lda #'$'
        sta ERRNM,x
        inx
        lda PC+1
        jsr HEXNM
        lda PC
        jsr HEXNM
        lda PC+1            ; WHAT IT WOULD HIT -> Y
        ldy #1
        cmp #>LOWLO
        bcc @m
        iny
        cmp #$3B
        bcc @m
        iny
        cmp #>TBEG
        bcc @m
        iny
        cmp #>TTOP
        bcs @m
        iny
        cmp TXTEND+1
        bcc @m
        bne @sy
        lda PC
        cmp TXTEND
        bcc @m
@sy:    iny
@m:     lda REGL-1,y
        sta MP
        lda REGH-1,y
        sta MP+1
        ldy #0
@c:     lda (MP),y
        beq @t
        sta ERRNM,x
        inx
        iny
        bra @c
@t:     ldy #0
@c2:    lda M_OVER2,y
        sta ERRNM,x
        beq @w
        inx
        iny
        bra @c2
@w:     lda #<M_OVER
        ldy #>M_OVER
        jmp ASMERRN
M_OVER: .byte "CODE AT ",0
M_OVER2: .byte ". USE $1300-$21FF OR A DISK FILE (D)",0
REGL:   .byte <M_STACK,<M_DOS,<M_US,<M_IO,<M_SRC,<M_SYM
REGH:   .byte >M_STACK,>M_DOS,>M_US,>M_IO,>M_SRC,>M_SYM
M_STACK: .byte " WOULD GO OVER ASM65'S VARIABLES",0
M_DOS:  .byte " WOULD GO OVER THE DOS",0
M_US:   .byte " WOULD GO OVER ASM65",0
M_IO:   .byte " WOULD GO OVER THE I/O AND ROM",0
M_SRC:  .byte " WOULD GO OVER THE SOURCE",0
M_SYM:  .byte " WOULD GO OVER THE SYMBOLS",0
; A AS 2 HEX DIGITS INTO ERRNM,X
HEXNM:  pha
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
        sta ERRNM,x
        inx
        rts

;---------------------------------------------------------------------
; THE CODE FILE
;---------------------------------------------------------------------
; ASK FOR ITS NAME.  C=1 IF NONE
ASKOUT: stz LLEN2            ; THE LAST ONE AS THE SUGGESTION
        lda OUTNM
        beq @s
        ldx #16
@k:     lda OUTNM,x
        sta FNAME,x
        dex
        bpl @k
        jsr SUGGEST
@s:
        jsr ASK
        .byte "Code file name:",0
        bcs @no
        jsr SETNAME
        bcs @no
        ldx #16
@c:     lda FNAME,x
        sta OUTNM,x
        dex
        bpl @c
        clc
@no:    php
        ldx #16             ; (THE EDITOR'S NAME BACK FOR NOW)
@b:     lda ESAVE,x
        sta FNAME,x
        dex
        bpl @b
        plp
        rts

; AFTER PASS 1: GET READY
OUTSTART:
        lda OMODE
        bne @1
        rts
@1:     cmp #2
        bne @dsk
        stz LSTOP           ; THE LISTING: A CLEAR SCREEN
        jsr CLS
        stz LCOUNT
        rts
@dsk:   lda CODEANY
        bne @2
        lda #<M_NOCODE
        ldy #>M_NOCODE
        jmp ASMERR
@2:     sec                 ; A 2K BUFFER JUST BELOW THE SYMBOLS
        lda TABBOT
        sbc #0
        lda TABBOT+1
        sbc #8
        sta OBUF+1
        stz OBUF
        bcs :+
        jmp @nomem
:
        lda OBUF+1          ; (ABOVE THE SOURCE)
        cmp TXTEND+1
        bcs :+
        jmp @nomem
:
        bne @3
        lda #0
        cmp TXTEND
        bcs :+
        jmp @nomem
:
@3:     ldx #16             ; "MS LLLL HHHH NAME@RRRR" MAKES THE FILE
@n:     lda OUTNM,x
        sta FNAME,x
        dex
        bpl @n
        lda FDRV
        jsr SETDRV
        lda #<MSOUT
        sta MP
        lda #>MSOUT
        sta MP+1
        jsr CMDSTART
        lda CODELO+1
        jsr CMDHEX
        lda CODELO
        jsr CMDHEX
        lda #' '
        jsr CMDCH
        lda CODEHI+1
        jsr CMDHEX
        lda CODEHI
        jsr CMDHEX
        lda #' '
        jsr CMDCH
        ldx #0
@nm:    lda FNAME,x
        beq @at
        phx
        jsr CMDCH
        plx
        inx
        bra @nm
@at:    lda #'@'
        jsr CMDCH
        lda RUNADR+1
        jsr CMDHEX
        lda RUNADR
        jsr CMDHEX
        jsr CMDEND
        jsr DOSCALL
        jsr FINDFILE
        bcc @f
        jmp ASMDERR
@f:     lda FTRK0
        sta OTRK0
        lda CODELO
        sta OADR
        lda CODELO+1
        sta OADR+1
        jsr OBRESET
        stz OCHK
        rts
@nomem: lda #<M_NOOBUF
        ldy #>M_NOOBUF
        jmp ASMERR
MSOUT:  .byte "MS ",0
M_NOCODE: .byte "THERE IS NO CODE TO SAVE",0
M_NOOBUF: .byte "2K OF FREE MEMORY IS NEEDED TO WRITE THE FILE",0
OBRESET:
        lda OBUF
        sta OBP
        lda OBUF+1
        sta OBP+1
        stz OBN
        stz OBN+1
        rts

; ONE BYTE TO THE FILE (FOR ADDRESS PC; THE FILE GOES UP IN ORDER)
DSKB:   pha
        lda PC+1            ; PC < OADR: IT WENT BACK
        cmp OADR+1
        bne @1
        lda PC
        cmp OADR
@1:     bcs @fill
        lda #<M_BACK
        ldy #>M_BACK
        jmp ASMERR
@fill:  lda PC              ; A GAP BEFORE IT: 0S
        cmp OADR
        bne @z
        lda PC+1
        cmp OADR+1
        beq @put
@z:     lda #0
        jsr OBYTE
        bra @fill
@put:   pla
OBYTE:  sta (OBP)
        inc OBP
        bne @1
        inc OBP+1
@1:     inc OADR
        bne @2
        inc OADR+1
@2:     inc OBN
        bne @3
        inc OBN+1
@3:     lda OCHK            ; FULL?  7 PAGES THE FIRST TIME, THEN 8
        bne @8
        lda OBN+1
        cmp #7
        bne @r
        bra OFLUSH
@8:     lda OBN+1
        cmp #8
        bne @r
        jmp OFLUSH
@r:     rts
M_BACK: .byte "A DISK FILE MUST GO UP IN ORDER (A *= WENT BACK)",0
; WRITE THE BUFFER: THE FIRST TIME TO SECTOR 2 OF THE FIRST TRACK (AFTER
; THE HEADER), THEN TO SECTOR 1 OF EACH TRACK AFTER IT
OFLUSH: lda OBN
        ora OBN+1
        beq @r
        lda OUTNM+16        ; (ITS DRIVE)
        jsr SETDRV
        lda #<SACMD
        sta MP
        lda #>SACMD
        sta MP+1
        jsr CMDSTART
        lda OTRK0           ; THE TRACK: OTRK0 + OCHK (BCD)
        ldx OCHK
        sed
@t:     cpx #0
        beq @td
        clc
        adc #1
        dex
        bra @t
@td:    cld
        jsr CMDHEX
        lda #','
        jsr CMDCH
        lda #'1'
        ldx OCHK
        bne @s
        lda #'2'
@s:     jsr CMDCH
        lda #'='
        jsr CMDCH
        lda OBUF+1
        jsr CMDHEX
        lda OBUF
        jsr CMDHEX
        lda #'/'
        jsr CMDCH
        lda OBN+1           ; PAGES (A PART PAGE COUNTS)
        ldx OBN
        beq @p
        inc a
@p:     ora #'0'
        jsr CMDCH
        jsr CMDEND
        jsr DOSCALL
        inc OCHK
        jsr OBRESET
@r:     rts

; AFTER PASS 2
OUTEND: lda OMODE
        cmp #1
        bne @1
        jmp OFLUSH          ; THE LAST PART OF THE FILE
@1:     cmp #2
        bne @r
        jmp LSYMS
@r:     rts
OUTABORT:
        rts

;---------------------------------------------------------------------
; THE LISTING (PASS 2, OMODE 2):
;  LINE ADDR BYTES     SOURCE
;---------------------------------------------------------------------
LSTART: stz LNB
        stz LHAS
        rts
LSETADR:
        lda LHAS
        bne @r
        inc LHAS            ; (0 -> 1)
@r:     rts
LSETVAL:
        lda #2
        sta LHAS
        lda EVAL
        sta LVAL
        lda EVAL+1
        sta LVAL+1
        rts
LEND:   lda PASS
        cmp #2
        bne @r
        lda OMODE
        cmp #2
        bne @r
        lda LSTOP
        beq @go
@r:     rts
@go:    lda SRCT            ; + FOR A MACRO'S LINES, I FOR AN .INCLUDE'S
        tax
        lda LMARK,x
        jsr OUTC
        lda SLN             ; THE LINE NUMBER, 4 WIDE
        sta TMP
        lda SLN+1
        sta TMP+1
        jsr NUMSTR
        ldx #0
@ln:    lda NUMB,x
        beq @lp
        inx
        bra @ln
@lp:    cpx #4
        bcs @lo
        jsr SPACE
        inx
        bra @lp
@lo:    jsr PRNUM2
        jsr SPACE
        lda LHAS
        beq @nada
        cmp #2
        beq @val
        lda LPC+1           ; THE ADDRESS AND UP TO 3 BYTES
        jsr PRHEX
        lda LPC
        jsr PRHEX
        jsr SPACE
        ldx #0
@by:    cpx LNB
        bcs @sp
        cpx #3
        bcs @sp
        lda LBY,x
        phx
        jsr PRHEX
        jsr SPACE
        plx
        inx
        bra @by
@sp:    cpx #3              ; PAD TO 3
        bcs @more
        phx
        lda #3
        jsr SPACES
        plx
        inx
        bra @sp
@more:  lda LNB             ; MORE THAN 3?  A +
        cmp #4
        bcc @src0
        lda #'+'
        jsr OUTC
        bra @src
@val:   lda #'='            ; NAME = VALUE
        jsr OUTC
        lda LVAL+1
        jsr PRHEX
        lda LVAL
        jsr PRHEX
        lda #9
        jsr SPACES
        bra @src0
@nada:  lda #14
        jsr SPACES
@src0:  jsr SPACE
@src:   jsr SPACE
        jsr COLRST          ; (IN COLOUR, AS IN THE EDITOR)
        ldx #0              ; THE SOURCE (TO 79 COLUMNS)
@s:     lda ALB,x
        beq @e
        cpx #SW-1-22
        bcs @e
        jsr COLCH
        jsr OUTC
        inx
        bra @s
@e:     jsr REVOFF          ; (NORMAL COLOURS AGAIN)
        jsr CRLF
        jmp LPAGE
LMARK:  .byte " I+"
PRNUM2: ldx #0
@l:     lda NUMB,x
        beq @r
        phx
        jsr OUTC
        plx
        inx
        bra @l
@r:     rts
; A FULL SCREEN?  WAIT: SPACE = A PAGE, RETURN = A LINE, ESC = NO MORE
LPAGE:  lda LCOUNT
        clc
        adc #1
        cmp NLINES
        bcc @r
        jsr REVON
        jsr PRS
        .byte "-- MORE --  SPACE: A PAGE   RETURN: A LINE   ESC: STOP",0
        jsr REVOFF
        jsr GETKEY
        pha
        lda #CR
        jsr OUTC
        jsr CLEOL
        pla
        cmp #$1B
        beq @stop
        cmp #CR
        beq @line
        stz LCOUNT
@r:     rts
@line:  lda NLINES
        sec
        sbc #2
        sta LCOUNT
        rts
@stop:  lda #1
        sta LSTOP
        rts

; THE SYMBOLS, IN ORDER OF NAME, 4 TO A LINE (NOT @NAMES OR MACROS)
LSYMS:  lda LSTOP
        beq @go
        rts
@go:    jsr CRLF
        jsr LPAGE
        jsr PRS
        .byte "SYMBOLS",0
        jsr CRLF
        jsr LPAGE
        stz SNLEN           ; THE LAST ONE PRINTED: NONE
        stz TMP3            ; COLUMN
@next:  stz TP2+1           ; THE SMALLEST NAME AFTER SNAME -> TP2
        ldx #0
@ch:    lda HASH,x
        sta TP
        lda HASH+1,x
        sta TP+1
@e:     lda TP+1
        beq @nc
        ldy #S_FLAG
        lda (TP),y
        and #F_MAC|F_LOC
        bne @nx
        phx
        jsr NAMEGT          ; AFTER THE LAST ONE?
        plx
        bcc @nx
        lda TP2+1           ; SMALLER THAN THE BEST SO FAR?
        beq @take
        phx
        jsr NAMELT
        plx
        bcc @nx
@take:  lda TP
        sta TP2
        lda TP+1
        sta TP2+1
@nx:    ldy #S_NEXT
        lda (TP),y
        pha
        iny
        lda (TP),y
        sta TP+1
        pla
        sta TP
        bra @e
@nc:    inx
        inx
        cpx #128
        bne @ch
        lda TP2+1           ; NONE LEFT
        bne :+
        jmp @end
:
        lda TP2             ; PRINT IT; IT IS THE LAST ONE NOW
        sta TP
        lda TP2+1
        sta TP+1
        ldy #S_LEN
        lda (TP),y
        sta SNLEN
        inc a               ; ITS WIDTH: NAME + SPACE (AT LEAST 12) + $XXXX
        cmp #12
        bcs @w
        lda #12
@w:     clc
        adc #5
        sta TMP3+1
        lda TMP3            ; WON'T FIT ON THIS LINE?  A NEW ONE
        beq @put
        clc
        adc #3
        adc TMP3+1
        cmp #SW
        bcc @gap
        jsr CRLF
        jsr LPAGE
        stz TMP3
        lda LSTOP
        bne @end
        bra @put
@gap:   lda #3              ; 3 SPACES BETWEEN
        jsr SPACES
        lda TMP3
        clc
        adc #3
        sta TMP3
@put:   lda TMP3
        clc
        adc TMP3+1
        sta TMP3
        ldx #0
        ldy #S_NAME
@cp:    lda (TP),y
        sta SNAME,x
        jsr OUTC
        iny
        inx
        cpx SNLEN
        bne @cp
        lda #12             ; PAD TO 12 (AT LEAST 1 SPACE), THE VALUE
        sec
        sbc SNLEN
        beq @p1
        bcs @pd
@p1:    lda #1
@pd:    jsr SPACES
        lda #'$'
        jsr OUTC
        ldy #S_VAL+1
        lda (TP),y
        jsr PRHEX
        dey
        lda (TP),y
        jsr PRHEX
        jmp @next
@end:   lda TMP3
        beq @k
        jsr CRLF
@k:     jsr PRS
        .byte CR,$0A,"PRESS A KEY",0
        jmp GETKEY
; THE NAME AT TP AGAINST SNAME: C=1 IF IT COMES AFTER (NAMEGT), OR
; NAMELT: C=1 IF IT COMES BEFORE THE ONE AT TP2
NAMEGT: lda SNLEN
        bne @c
        sec                 ; (NOTHING PRINTED YET: EVERY NAME IS AFTER)
        rts
@c:     ldx #0
        ldy #S_NAME
@l:     cpx SNLEN           ; SNAME RAN OUT: TP IS AFTER IF IT IS LONGER
        beq @end
        tya
        sec
        sbc #S_NAME
        phy
        ldy #S_LEN
        cmp (TP),y
        ply
        bcs @no             ; TP RAN OUT FIRST
        lda (TP),y
        cmp SNAME,x
        bne @d
        iny
        inx
        bra @l
@d:     rts                 ; (C=1 IF TP > SNAME)
@end:   phy
        ldy #S_LEN
        lda (TP),y
        ply
        cmp SNLEN
        beq @no
        sec
        rts
@no:    clc
        rts
NAMELT: ldy #S_LEN          ; TP < TP2?
        lda (TP),y
        sta ETMP
        lda (TP2),y
        sta ETMP+1
        ldy #S_NAME
@l:     tya
        sec
        sbc #S_NAME
        cmp ETMP+1
        bcs @no             ; TP2 RAN OUT: NOT SMALLER
        cmp ETMP
        bcs @yes            ; TP RAN OUT FIRST: SMALLER
        lda (TP),y
        cmp (TP2),y
        bne @d
        iny
        bra @l
@d:     bcc @yes
@no:    clc
        rts
@yes:   sec
        rts

;---------------------------------------------------------------------
; THE END OF AN ASSEMBLY: SAY WHAT HAPPENED
;---------------------------------------------------------------------
ASMDONE:
        ldx #0
        lda OMODE
        cmp #2
        bne @n
        ldy #(M_LISTED - M_DONEM)
        bra @m
@n:     lda CODEANY
        bne @c
        ldy #(M_NONE - M_DONEM)
        bra @m
@c:     lda OMODE
        bne @d
        ldy #(M_INMEM - M_DONEM)
        bra @m
@d:     ldy #(M_SAVEDC - M_DONEM)
@m:     jsr EPUT
        lda CODEANY
        beq @sy
        lda #'$'            ; $LLLL-$HHHH
        jsr EPUT1
        lda CODELO+1
        jsr EHEX
        lda CODELO
        jsr EHEX
        lda #'-'
        jsr EPUT1
        lda #'$'
        jsr EPUT1
        lda CODEHI+1
        jsr EHEX
        lda CODEHI
        jsr EHEX
        ldy #(M_RUN - M_DONEM)
        jsr EPUT
        lda RUNADR+1
        jsr EHEX
        lda RUNADR
        jsr EHEX
@sy:    lda #','
        jsr EPUT1
        lda #' '
        jsr EPUT1
        lda NSYMS
        sta TMP
        lda NSYMS+1
        sta TMP+1
        jsr ENUM
        ldy #(M_SYMS - M_DONEM)
        jsr EPUT
        lda OMODE
        bne @x
        lda CODEANY
        beq @x
        ldy #(M_KG - M_DONEM)
        jsr EPUT
@x:     stz ERRBUF,x
        lda #<ERRBUF
        ldy #>ERRBUF
        jsr SETMSG
        jmp ASMEND
M_DONEM:
M_LISTED: .byte "LISTED ",0
M_NONE: .byte "ASSEMBLED: NO CODE",0
M_INMEM: .byte "ASSEMBLED INTO MEMORY ",0
M_SAVEDC: .byte "CODE FILE SAVED ",0
M_RUN:  .byte ", RUNS AT $",0
M_SYMS: .byte " SYMBOLS",0
M_KG:   .byte ".  ^KG RUNS IT",0
; MESSAGE PIECES INTO ERRBUF,X
EPUT:   lda M_DONEM,y
        beq @r
        jsr EPUT1
        iny
        bra EPUT
@r:     rts
EPUT1:  sta ERRBUF,x
        inx
        rts
EHEX:   pha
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
        jmp EPUT1
ENUM:   phx
        jsr NUMSTR
        plx
        ldy #0
@l:     lda NUMB,y
        beq @r
        jsr EPUT1
        iny
        bra @l
@r:     rts

;---------------------------------------------------------------------
; ^KG: RUN THE CODE (JSR TO IT; ITS RTS COMES BACK HERE)
;---------------------------------------------------------------------
K_KG:   jsr COMMIT
        lda SYMOK
        beq @not
        lda OMODE
        bne @not
        lda CODEANY
        bne @ask
@not:   lda #<M_FIRST
        ldy #>M_FIRST
        jsr SETMSG
        jmp MAIN
@ask:   lda #'$'            ; THE SUGGESTION: WHERE IT RUNS FROM
        sta ASKBUF
        ldx #1
        lda RUNADR+1
        jsr HEXAB
        lda RUNADR
        jsr HEXAB
        stx LLEN2
        jsr ASK
        .byte "Run from (an address or a label):",0
        bcc @go
        jmp MAIN
@go:    ldx #0              ; WORK IT OUT AS AN EXPRESSION
@c:     lda ASKBUF,x
        sta ALB,x
        beq @e
        inx
        bra @c
@e:     lda #1              ; (A BAD ONE: JUST A MESSAGE)
        sta KGMODE
        lda #2
        sta PASS
        stz SDEP
        stz PI
        stz SCOPE+1         ; (@NAMES: NOT FOUND)
        lda #$FF
        sta SCOPE
        jsr EXPR
        stz KGMODE
        lda EVAL
        sta RUNGO
        lda EVAL+1
        sta RUNGO+1
        jsr CLS
        ldx #ZPSIZE-1       ; ITS ZERO PAGE IS THE DOS'S
@s1:    lda ZPBASE,x
        sta ZPKG,x
        lda ZPSAVE,x
        sta ZPBASE,x
        dex
        bpl @s1
        jsr @call
        cld
        ldx #ZPSIZE-1
@s2:    lda ZPKG,x
        sta ZPBASE,x
        dex
        bpl @s2
        ldx MAINSP          ; (IN CASE IT LEFT THE STACK MOVED)
        txs
        lda #<DSKERR
        ldy #>DSKERR
        jsr SETERR
        jsr PRS
        .byte CR,$0A,"BACK IN ASM65 - PRESS A KEY",0
        jsr GETKEY
        jsr FULLSCR
        jmp MAIN
@call:  jmp (RUNGO)
KGERR:  lda #<ERRBUF        ; (THE MESSAGE IS ALREADY IN ERRBUF)
        ldy #>ERRBUF
        jsr SETMSG
        jsr FULLSCR
        jmp MAIN
M_FIRST: .byte "ASSEMBLE IT INTO MEMORY FIRST (^KA, M)",0
        .bss
RUNGO:  .res 2
ZPKG:   .res ZPSIZE
        .code
HEXAB:  pha                 ; A AS HEX INTO ASKBUF,X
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
        sta ASKBUF,x
        inx
        stz ASKBUF,x
        rts

;---------------------------------------------------------------------
; LEAVING: THE SYMBOLS IN THE OSI ASSEMBLER'S FORM AT $BFFA DOWN (AND
; $2F83 POINTING AT THE LOWEST), SO BUG65 SHOWS THEM.  ONLY AFTER AN
; ASSEMBLY INTO MEMORY, AND ONLY IF THEY WON'T GO OVER THE CODE.
; THEN A CHECK SUM OF THE SOURCE, SO NEXT TIME WE KNOW IF IT IS INTACT.
;---------------------------------------------------------------------
EXPORT: lda SYMOK
        bne :+
        jmp @sum
:
        lda OMODE
        beq :+
        jmp @sum
:
        stz EXPN            ; 1: COUNT THEM
        stz EXPN+1
        jsr EXWALK
        lda EXPN            ; AT MOST 682 (DOWN TO $B000)
        ora EXPN+1
        bne :+
        jmp @sum
:
        lda EXPN+1
        cmp #>682
        bcc @n
        bne @cap
        lda EXPN
        cmp #<682
        bcc @n
@cap:   lda #<682
        sta EXPN
        lda #>682
        sta EXPN+1
@n:     lda EXPN            ; SIZE = N*6 -> MVN
        asl a
        sta MVN
        lda EXPN+1
        rol a
        sta MVN+1
        clc
        lda MVN
        adc EXPN
        sta MVN
        lda MVN+1
        adc EXPN+1
        sta MVN+1
        asl MVN
        rol MVN+1
        sec                 ; WHERE THEY GO: $C000 - SIZE
        lda #<TTOP
        sbc MVN
        sta MV2
        lda #>TTOP
        sbc MVN+1
        sta MV2+1
        lda CODEHI+1        ; NOT OVER THE CODE (IF IT IS UP HERE)
        cmp #>LOWHI
        bcc @ok
        cmp MV2+1
        bcc @ok
        bne @sum
        lda CODEHI
        cmp MV2
        bcs @sum
@ok:    sec                 ; BUILD THEM ABOVE THE SOURCE (ROOM?)
        lda TABBOT
        sbc TXTEND
        tax
        lda TABBOT+1
        sbc TXTEND+1
        cmp MVN+1
        bcc @sum
        bne @b
        cpx MVN
        bcc @sum
@b:     lda MV2             ; (KEEP WHERE THEY GO)
        pha
        lda MV2+1
        pha
        clc                 ; BUILD FROM THE TOP DOWN: TXTEND+SIZE-6
        lda TXTEND
        adc MVN
        sta OBP
        lda TXTEND+1
        adc MVN+1
        sta OBP+1
        lda #1
        sta EXMODE
        stz EXPN+1          ; (COUNT AGAIN, TO THE SAME CAP)
        stz EXPN
        jsr EXWALK
        pla
        sta MV2+1
        sta ASSYMP+1
        pla
        sta MV2
        sta ASSYMP
        lda TXTEND          ; AND UP INTO PLACE
        sta MV1
        lda TXTEND+1
        sta MV1+1
        jsr MOVE
        lda ASSYMP+1        ; THE SOURCE GONE UNDER THEM?
        cmp TXTEND+1
        bcc @lost
        bne @sum
        lda ASSYMP
        cmp TXTEND
        bcs @sum
@lost:  stz KMAGIC
        rts
@sum:   jsr TXTSUM
        sta KSUM
        stx KSUM+1
        rts
        .bss
EXMODE: .res 1
        .code
; EVERY ORDINARY SYMBOL: EXMODE 0 COUNTS THEM (EXPN), 1 WRITES EACH AT
; OBP-6 (GOING DOWN), STOPPING AT THE COUNT
EXWALK: ldx #0
@ch:    lda HASH,x
        sta TP
        lda HASH+1,x
        sta TP+1
@e:     lda TP+1
        beq @nc
        ldy #S_FLAG
        lda (TP),y
        and #F_MAC|F_LOC
        bne @nx
        lda EXMODE
        beq @cnt
        lda EXPN+1          ; (STOP AT THE CAP)
        cmp #>682
        bcc @w
        lda EXPN
        cmp #<682
        bcs @nx
@w:     phx
        jsr EXONE
        plx
@cnt:   inc EXPN
        bne @nx
        inc EXPN+1
@nx:    ldy #S_NEXT
        lda (TP),y
        pha
        iny
        lda (TP),y
        sta TP+1
        pla
        sta TP
        bra @e
@nc:    inx
        inx
        cpx #128
        bne @ch
        rts
; ONE ENTRY AT OBP-6: TWO WORDS OF 3 LETTERS (C1*1600+C2*40+C3), VALUE
EXONE:  sec
        lda OBP
        sbc #6
        sta OBP
        bcs @1
        dec OBP+1
@1:     ldx #0              ; THE FIRST 6 CHARACTERS (SPACES AFTER)
        ldy #S_LEN
        lda (TP),y
        sta TMP3
        ldy #S_NAME
@c:     lda #0
        cpx TMP3
        bcs @p
        lda (TP),y
        jsr R40
@p:     sta ROWBUF,x
        iny
        inx
        cpx #6
        bne @c
        ldx #0
        jsr @word
        ldy #0
        lda TMP
        sta (OBP),y
        iny
        lda TMP+1
        sta (OBP),y
        ldx #3
        jsr @word
        ldy #2
        lda TMP
        sta (OBP),y
        iny
        lda TMP+1
        sta (OBP),y
        iny
        phy
        ldy #S_VAL
        lda (TP),y
        ply
        sta (OBP),y
        iny
        phy
        ldy #S_VAL+1
        lda (TP),y
        ply
        sta (OBP),y
        rts
@word:  stz TMP             ; TMP = C1*1600 + C2*40 + C3
        stz TMP+1
        jsr @x40
        jsr @x40
@x40:   lda TMP             ; TMP = TMP*40 + ROWBUF,X
        sta TMP2
        lda TMP+1
        sta TMP2+1
        asl TMP             ; *4
        rol TMP+1
        asl TMP
        rol TMP+1
        clc                 ; +1 = *5
        lda TMP
        adc TMP2
        sta TMP
        lda TMP+1
        adc TMP2+1
        sta TMP+1
        asl TMP             ; *8 = *40
        rol TMP+1
        asl TMP
        rol TMP+1
        asl TMP
        rol TMP+1
        clc
        lda TMP
        adc ROWBUF,x
        sta TMP
        bcc @n
        inc TMP+1
@n:     inx
        rts
; A CHARACTER -> RADIX 40 (A-Z 1-26, 0-9 27-36, ANYTHING ELSE 0)
R40:    cmp #'A'
        bcc @d
        cmp #'Z'+1
        bcs @no
        sbc #'A'-2          ; (C=0) A -> 1
        rts
@d:     cmp #'0'
        bcc @no
        cmp #'9'+1
        bcs @no
        sbc #'0'-28         ; (C=0) 0 -> 27
        rts
@no:    lda #0
        rts

; A SUM OF THE SOURCE -> A/X (TO SEE NEXT TIME IF IT IS STILL INTACT)
TXTSUM: lda #<TBEG
        sta LP
        lda #>TBEG
        sta LP+1
        stz TMP
        stz TMP+1
@l:     jsr ATEND
        bcs @r
        lda (LP)
        clc
        adc TMP
        sta TMP
        lda TMP+1           ; (ROTATED, SO ORDER COUNTS)
        adc #0
        asl a
        adc #0
        sta TMP+1
        jsr LPINC
        bra @l
@r:     lda TMP
        ldx TMP+1
        rts
