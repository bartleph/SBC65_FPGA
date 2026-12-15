;=====================================================================
; ASMED.S - THE FULL-SCREEN EDITOR
;
; THE CURSOR'S LINE IS EDITED IN LBUF (LLEN CHARACTERS, CX THE CURSOR)
; AND PUT BACK INTO THE TEXT (COMMIT) WHEN THE CURSOR LEAVES IT.
; CURP = WHERE IT STARTS IN THE TEXT, CURLN ITS NUMBER (0 = THE FIRST).
; TOPP/TOPLN: THE FIRST LINE ON THE SCREEN.  NLTOT: LINES IN THE TEXT.
;=====================================================================
        .bss
CURLN:  .res 2
TOPLN:  .res 2
NLTOT:  .res 2
CX:     .res 1
DCOL:   .res 1              ; COLUMN WANTED WHEN MOVING UP/DOWN
CROW:   .res 1
HOFF:   .res 1              ; SIDEWAYS SCROLL OF THE CURSOR'S ROW
LDIRTY: .res 1
INSM:   .res 1              ; 1 = INSERT, 0 = OVERWRITE
BLKB:   .res 2              ; BLOCK: FIRST AND LAST LINE ($FFxx = NOT SET)
BLKE:   .res 2
BLKON:  .res 1
CBUF:   .res LMAX+4         ; A LINE PACKED FOR THE TEXT
CBN:    .res 1
TBUF:   .res LMAX+2         ; A SECOND LINE (JOINING, SPLITTING)
TBN:    .res 1
ROWBUF: .res SW+2
XLEN:   .res 1
FINDS:  .res 42
FLAST:  .res 1
FCOL:   .res 1
FWRAP:  .res 1              ; FIND HAS GONE BACK TO THE TOP
QCH:    .res 1              ; THE QUOTE THAT OPENED A STRING
REDRAW: .res 1
FROMR:  .res 1              ; THE FIRST ROW TO REDRAW
        .code

;---------------------------------------------------------------------
; AN EMPTY TEXT (ONE EMPTY LINE)
NEWTEXT:
        ldx #3
@m:     lda MAGIC,x
        sta KMAGIC,x
        dex
        bpl @m
        lda #CR
        sta TBEG
        lda #<(TBEG+1)
        sta TXTEND
        lda #>(TBEG+1)
        sta TXTEND+1
        stz FNAME
        stz KNAME
        stz KMODF
        stz SYMOK
        lda #$FF
        sta BLKB+1
        stz BLKON
        rts
SETKNAME:                   ; FNAME/FDRV -> THE HEADER
        ldx #16
@l:     lda FNAME,x
        sta KNAME,x
        dex
        bpl @l
        rts

; CURSOR TO THE FIRST LINE; COUNT THE LINES
GOTOP:  lda #<TBEG
        sta CURP
        sta TOPP
        lda #>TBEG
        sta CURP+1
        sta TOPP+1
        stz CURLN
        stz CURLN+1
        stz TOPLN
        stz TOPLN+1
        stz CX
        stz DCOL
        jsr COUNTL
        jmp LDLINE
COUNTL: stz NLTOT
        stz NLTOT+1
        lda #<TBEG
        sta LP
        lda #>TBEG
        sta LP+1
@l:     jsr ATEND
        bcs @r
        inc NLTOT
        bne @n
        inc NLTOT+1
@n:     jsr NXTLINE
        bra @l
@r:     rts

;---------------------------------------------------------------------
; LINE POINTERS
; C=1 IF LP IS AT (OR PAST) THE END OF THE TEXT
ATEND:  lda LP+1
        cmp TXTEND+1
        bne @r
        lda LP
        cmp TXTEND
@r:     rts
; LP -> THE START OF THE NEXT LINE.  C=1 IF THERE IS NONE
NXTLINE:
        KP
        lda (LP)
        inc LP
        bne @1
        inc LP+1
@1:     cmp #CR
        bne NXTLINE
        jmp ATEND
; LP (A LINE START, NOT THE FIRST) -> THE START OF THE LINE BEFORE
PRVLINE:
        jsr LPDEC           ; ONTO THE CR BEFORE
@l:     KP
        lda LP+1
        cmp #>TBEG
        bne @1
        lda LP
        cmp #<TBEG
        beq @r
@1:     jsr LPDEC
        lda (LP)
        cmp #CR
        bne @l
        inc LP
        bne @r
        inc LP+1
@r:     rts
LPDEC:  lda LP
        bne @1
        dec LP+1
@1:     dec LP
        rts
; LP -> LINE NUMBER TMP (FROM THE START).  C=1 IF THERE IS NO SUCH LINE
LINEAT: lda #<TBEG
        sta LP
        lda #>TBEG
        sta LP+1
        lda TMP
        sta TMP3
        lda TMP+1
        sta TMP3+1
@l:     jsr ATEND
        bcs @r
        lda TMP3
        ora TMP3+1
        beq @ok
        lda TMP3
        bne @d
        dec TMP3+1
@d:     dec TMP3
        jsr NXTLINE
        bra @l
@ok:    clc
@r:     rts

;---------------------------------------------------------------------
; UNPACK THE LINE AT LP INTO (GP2), AT MOST A CHARACTERS -> XLEN.
; LP IS LEFT ON THE CR.
EXPLINE:
        sta TMP2
        stz XLEN
        lda #' '
        sta TMP2+1          ; (THE CHARACTER BEFORE)
@l:     KP
        lda (LP)
        cmp #CR
        beq @r
        jsr LPINC
        cmp #$80
        bcs @rep
        sta TMP2+1
        jsr @put
        bra @l
@rep:   eor #$FF            ; 256-N MORE
        inc a
        tax
@rl:    lda TMP2+1
        phx
        jsr @put
        plx
        dex
        bne @rl
        bra @l
@r:     rts
@put:   ldy XLEN
        cpy TMP2
        bcs @full
        sta (GP2),y
        inc XLEN
@full:  rts
LPINC:  inc LP
        bne @r
        inc LP+1
@r:     rts

; THE CURSOR'S LINE INTO LBUF
LDLINE: lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        lda #<LBUF
        sta GP2
        lda #>LBUF
        sta GP2+1
        lda #LMAX
        jsr EXPLINE
        lda XLEN
        sta LLEN
        stz LDIRTY
        rts

; PACK LBUF INTO CBUF (WITH ITS CR) -> CBN
PACK:   ldx #0              ; FROM
        ldy #0              ; TO
@l:     KP
        cpx LLEN
        beq @e
        lda LBUF,x
        sta CBUF,y
        iny
        stx TMP2            ; HOW MANY THE SAME FOLLOW?
@s:     inx
        cpx LLEN
        beq @c
        cmp LBUF,x
        beq @s
@c:     txa
        sec
        sbc TMP2            ; RUN LENGTH (1 = NO REPEAT)
        cmp #3
        bcs @pk
        ldx TMP2            ; SHORT: AS IT IS
        inx
        bra @l
@pk:    dec a               ; REPEATS (2..)
        eor #$FF
        inc a               ; 256-N (N <= 120)
        sta CBUF,y
        iny
        bra @l
@e:     lda #CR
        sta CBUF,y
        iny
        sty CBN
        rts

;---------------------------------------------------------------------
; MOVE MVN BYTES FROM (MV1) TO (MV2), EITHER WAY
MOVE:   lda MVN
        ora MVN+1
        beq @r
        lda MV2+1
        cmp MV1+1
        bne @c
        lda MV2
        cmp MV1
@c:     bcc DOWN
        beq @r
        jmp UP
@r:     rts
DOWN:   ldy #0              ; TO A LOWER ADDRESS: FROM THE FRONT
        ldx MVN+1
        beq @p
@pg:    lda (MV1),y
        sta (MV2),y
        KP
        iny
        bne @pg
        inc MV1+1
        inc MV2+1
        dex
        bne @pg
@p:     ldx MVN
        beq @r
@b:     lda (MV1),y
        sta (MV2),y
        KP
        iny
        dex
        bne @b
@r:     rts
UP:     clc                 ; TO A HIGHER ADDRESS: FROM THE BACK
        lda MV1+1
        adc MVN+1
        sta MV1+1
        clc
        lda MV2+1
        adc MVN+1
        sta MV2+1
        ldy MVN
        beq @pg0
@b:     dey
        lda (MV1),y
        sta (MV2),y
        KP
        cpy #0
        bne @b
@pg0:   ldx MVN+1
        beq @r
@pg:    dec MV1+1
        dec MV2+1
@p2:    dey
        lda (MV1),y
        sta (MV2),y
        KP
        cpy #0
        bne @p2
        dex
        bne @pg
@r:     rts

; OPEN A GAP OF A BYTES AT (LP) (THE TEXT AFTER IT MOVES UP)
GAPAT:  sta TMP2
        lda LP
        sta MV1
        clc
        adc TMP2
        sta MV2
        lda LP+1
        sta MV1+1
        adc #0
        sta MV2+1
        sec
        lda TXTEND
        sbc LP
        sta MVN
        lda TXTEND+1
        sbc LP+1
        sta MVN+1
        jsr MOVE
        clc
        lda TXTEND
        adc TMP2
        sta TXTEND
        bcc @r
        inc TXTEND+1
@r:     rts
; TAKE OUT A BYTES AT (LP)
CUTAT:  sta TMP2
        lda LP
        sta MV2
        clc
        adc TMP2
        sta MV1
        lda LP+1
        sta MV2+1
        adc #0
        sta MV1+1
        sec
        lda TXTEND
        sbc MV1
        sta MVN
        lda TXTEND+1
        sbc MV1+1
        sta MVN+1
        jsr MOVE
        sec
        lda TXTEND
        sbc TMP2
        sta TXTEND
        bcs @r
        dec TXTEND+1
@r:     rts
; ROOM FOR A BYTES MORE?  C=1 IF NOT
ROOM:   clc
        adc TXTEND
        tax
        lda TXTEND+1
        adc #0
        cmp #>(TTOP-$100)   ; (KEEP A PAGE FOR THE SYMBOLS)
        rts

; INSERT CBUF (CBN BYTES) AT (LP); LP MOVES PAST IT.  C=1 NO ROOM
INSCB:  lda CBN
        jsr ROOM
        bcs @r
        lda CBN
        jsr GAPAT
        ldy #0
@c:     lda CBUF,y
        sta (LP),y
        iny
        cpy CBN
        bne @c
        clc
        lda LP
        adc CBN
        sta LP
        bcc @1
        inc LP+1
@1:     lda #1
        sta KMODF
        stz SYMOK
        clc
@r:     rts

; PUT THE CURSOR'S LINE BACK INTO THE TEXT, IF IT CHANGED
COMMIT: lda LDIRTY
        beq @r
        stz LDIRTY
        lda CURP            ; TAKE THE OLD ONE OUT
        sta LP
        lda CURP+1
        sta LP+1
        ldy #0
@n:     lda (LP),y
        iny
        cmp #CR
        bne @n
        tya
        jsr CUTAT
        jsr PACK            ; AND PUT THE NEW ONE IN (THERE IS ROOM: A
        lda CURP            ; LINE WAS ONLY LENGTHENED IF ROOM ALLOWED)
        sta LP
        lda CURP+1
        sta LP+1
        jsr INSCB
@r:     rts

;---------------------------------------------------------------------
; THE SCREEN
;---------------------------------------------------------------------
FULLSCR:
        lda #1
        sta REDRAW
        stz FROMR
        rts
; REDRAW ONLY FROM THE CURSOR'S ROW DOWN (UNLESS MORE IS DUE ALREADY)
PARTSCR:
        lda REDRAW
        bne @r
        lda #1
        sta REDRAW
        lda CROW
        sta FROMR
@r:     rts
; BRING THE SCREEN UP TO DATE AND PUT THE CURSOR IN PLACE
SHOW:   jsr KEEPON          ; CURSOR STILL ON THE SCREEN?
        lda REDRAW
        beq @c
        stz REDRAW
        jsr DRAWALL
        stz FROMR
        bra @st
@c:     lda CX              ; SIDEWAYS SCROLL CHANGED?
        jsr HOFFOF
        cmp HOFF
        beq @st
        jsr DRAWCUR
@st:    jsr STATUS
        lda CROW
        inc a
        tax
        lda CX
        sec
        sbc HOFF
        inc a
        tay
        jmp GOTO
HOFFOF: cmp #SW-1           ; A = CX -> ITS SIDEWAYS SCROLL
        bcs @s
        lda #0
        rts
@s:     sbc #SW-2
        rts

; KEEP THE CURSOR'S LINE ON THE SCREEN: SCROLL BY HALF A SCREEN
KEEPON: sec
        lda CURLN
        sbc TOPLN
        tax
        lda CURLN+1
        sbc TOPLN+1
        bcc @mv             ; ABOVE THE TOP
        bne @mv             ; FAR BELOW
        cpx ROWS
        bcs @mv
        stx CROW
        rts
@mv:    lda ROWS            ; TOP = CURLN - ROWS/2 (NOT BELOW 0)
        lsr a
        sta TMP
        sec
        lda CURLN
        sbc TMP
        sta TOPLN
        lda CURLN+1
        sbc #0
        sta TOPLN+1
        bcs @1
        stz TOPLN
        stz TOPLN+1
@1:     sec                 ; CROW = CURLN - TOPLN
        lda CURLN
        sbc TOPLN
        sta CROW
        lda CURP            ; TOPP: CROW LINES BACK FROM CURP
        sta LP
        lda CURP+1
        sta LP+1
        ldx CROW
@b:     cpx #0
        beq @2
        phx
        jsr PRVLINE
        plx
        dex
        bra @b
@2:     lda LP
        sta TOPP
        lda LP+1
        sta TOPP+1
        jmp FULLSCR

DRAWALL:
        lda TOPP            ; LP = TOPP, TMP3 = TOPLN
        sta LP
        lda TOPP+1
        sta LP+1
        lda TOPLN
        sta TMP3
        lda TOPLN+1
        sta TMP3+1
        ldx #0
@sk:    cpx FROMR           ; (ROWS ABOVE FROMR ARE AS THEY WERE)
        bcs @r
        phx
        jsr ATEND
        bcs @ns
        jsr NXTLINE
@ns:    plx
        inc TMP3
        bne @s1
        inc TMP3+1
@s1:    inx
        bra @sk
@r:     phx
        jsr DRAWROW
        plx
        inc TMP3
        bne @1
        inc TMP3+1
@1:     inx
        cpx ROWS
        bne @r
        rts
; DRAW SCREEN ROW X (0-BASED) FROM THE LINE AT LP (LINE NUMBER TMP3);
; LP MOVES TO THE NEXT LINE
DRAWROW:
        phx
        inx
        ldy #1
        jsr GOTO
        plx
        jsr ATEND
        bcc @t
        jmp CLEOL           ; PAST THE END
@t:     cpx CROW
        bne @other
        jsr DRAWCUR1        ; THE CURSOR'S ROW: FROM LBUF
        jmp NXTLINE
@other: jsr COLRST
        jsr INBLK
        bcs @n
        jsr REVON
        stz CENA            ; (NO COLOURS IN THE BLOCK)
@n:     lda #<ROWBUF
        sta GP2
        lda #>ROWBUF
        sta GP2+1
        lda #SW-1
        jsr EXPLINE         ; (LP ENDS ON THE CR)
        ldx #0
@o:     cpx XLEN
        beq @e
        lda ROWBUF,x
        jsr COLCH
        jsr OUTC
        inx
        bra @o
@e:     jsr REVOFF
        jsr CLEOL
        jmp NXTLINE
; IS LINE TMP3 IN THE BLOCK?  C=0 YES
INBLK:  lda BLKON
        beq @no
        lda TMP3+1          ; TMP3 >= BLKB
        cmp BLKB+1
        bne @1
        lda TMP3
        cmp BLKB
@1:     bcc @no
        lda BLKE+1          ; BLKE >= TMP3
        cmp TMP3+1
        bne @2
        lda BLKE
        cmp TMP3
@2:     bcc @no
        clc
        rts
@no:    sec
        rts
;---------------------------------------------------------------------
; THE SOURCE IN COLOUR (ANSI CODES): LABELS YELLOW, OPCODES CYAN,
; DIRECTIVES MAGENTA, OPERANDS NORMAL, STRINGS GREEN, COMMENTS DARK GREEN.
; COLRST AT THE START OF EACH ROW, THEN COLCH BEFORE EACH CHARACTER IS
; PRINTED (A, X AND Y ARE KEPT). A CODE IS SENT ONLY WHEN THE COLOUR
; CHANGES (THE ROW STARTS AND ENDS IN NORMAL COLOURS).
;---------------------------------------------------------------------
        .bss
CENA:   .res 1              ; COLOURS FOR THIS ROW
CST:    .res 1              ; WHERE WE ARE IN THE LINE (C_...)
CQS:    .res 1              ; THE QUOTE THAT OPENED A STRING
CLAST:  .res 1              ; THE COLOUR SENT LAST
        .code
C_LAB   = 0                 ; THE LABEL
C_GAP1  = 1                 ; SPACES AFTER IT
C_OPC   = 2                 ; THE OPCODE
C_DIR   = 3                 ; A DIRECTIVE (.BYTE ...)
C_GAP2  = 4
C_OPR   = 5                 ; THE OPERAND
C_STR   = 6                 ; IN A STRING
C_COM   = 7                 ; A COMMENT
; THE COLOUR OF EACH: BIT 7 = BRIGHT, BITS 0-2 = COLOUR, $FF = NORMAL
CTAB:   .byte $83, $FF, $86, $85, $FF, $FF, $82, $02
COLRST: lda COLDEF
        sta CENA
        stz CST             ; (C_LAB)
        lda #$FF
        sta CLAST
        rts
; WHAT CHARACTER A MAKES OF CST (NOTHING IS PRINTED; A, X, Y KEPT)
CLASS:  phx
        pha
        lda CST             ; (BIT 7: A STRING HAS JUST CLOSED)
        and #$7F
        tax
        pla
        pha
        cpx #C_STR
        bcs @in             ; IN A STRING OR A COMMENT
        cmp #';'
        beq @com
        cpx #C_OPR
        beq @opr
        cmp #' '
        beq @sp
        cpx #C_GAP1         ; NOT A SPACE: OUT OF A GAP
        beq @op
        cpx #C_GAP2
        bne @x
        ldx #C_OPR
@opr:   cmp #$27            ; ' OR " STARTS A STRING
        beq @q
        cmp #'"'
        bne @x
@q:     sta CQS
        ldx #C_STR
        bra @x
@op:    ldx #C_OPC
        cmp #'.'
        bne @x
        ldx #C_DIR
        bra @x
@sp:    cpx #C_LAB          ; A SPACE ENDS THE LABEL / THE OPCODE
        beq @g1
        cpx #C_OPC
        beq @g2
        cpx #C_DIR
        bne @x
@g2:    ldx #C_GAP2
        bra @x
@com:   ldx #C_COM
        bra @x
@g1:    ldx #C_GAP1
        bra @x
@in:    cpx #C_STR          ; THE CLOSING QUOTE: BACK TO THE OPERAND
        bne @x              ;  AFTER THIS CHARACTER
        cmp CQS
        bne @x
        ldx #C_OPR | $80
@x:     stx CST
        pla
        plx
        rts
; CLASS, THEN THE COLOUR FOR CHARACTER A IF IT HAS CHANGED
COLCH:  jsr CLASS
        pha
        lda CENA
        beq @p              ; (COLOURS OFF)
        pla
        pha
        cmp #' '            ; (A SPACE SHOWS NO COLOUR)
        beq @p
        phx
        lda CST
        bpl @i
        lda #C_STR          ; (THE CLOSING QUOTE)
@i:     tax
        lda CTAB,x
        cmp CLAST
        beq @s
        sta CLAST
        tax
        jsr ESCB            ; ESC [ 0 ; [1 ;] 3 n m   OR  ESC [ 0 m
        lda #'0'
        jsr OUTC
        cpx #$FF
        beq @m
        lda #';'
        jsr OUTC
        txa
        bpl @d
        lda #'1'
        jsr OUTC
        lda #';'
        jsr OUTC
@d:     lda #'3'
        jsr OUTC
        txa
        and #7
        ora #'0'
        jsr OUTC
@m:     lda #'m'
        jsr OUTC
@s:     plx
@p:     pla
        rts

; REDRAW THE CURSOR'S ROW
DRAWCUR:
        lda CROW
        inc a
        tax
        ldy #1
        jsr GOTO
        lda CURLN
        sta TMP3
        lda CURLN+1
        sta TMP3+1
DRAWCUR1:
        lda CX
        jsr HOFFOF
        sta HOFF
        jsr COLRST
        jsr INBLK
        bcs @n
        jsr REVON
        stz CENA            ; (NO COLOURS IN THE BLOCK)
@n:     ldx #0              ; (THE COLOURS OF ANY PART SCROLLED OFF)
@h:     cpx HOFF
        bcs @h2
        cpx LLEN
        bcs @h2
        lda LBUF,x
        jsr CLASS
        inx
        bra @h
@h2:    ldx HOFF
        ldy #SW-1
@o:     cpx LLEN
        bcs @e
        lda LBUF,x
        jsr COLCH
        jsr OUTC
        inx
        dey
        bne @o
@e:     jsr REVOFF
        jmp CLEOL

; THE STATUS ROW AND THE MESSAGE ROW
STATUS: ldx NLINES
        dex
        ldy #1
        jsr GOTO
        jsr REVON
        jsr PRS
        .byte " ASM65  ",0
        lda FNAME
        bne @nm
        jsr PRS
        .byte "(NO NAME)",0
        bra @1
@nm:    lda FDRV
        ora #$40
        jsr OUTC
        lda #':'
        jsr OUTC
        ldx #0
@n:     lda FNAME,x
        beq @1
        jsr OUTC
        inx
        bra @n
@1:     lda KMODF
        beq @2
        lda #'*'
        jsr OUTC
@2:     jsr PRS
        .byte "   LINE ",0
        lda CURLN
        clc
        adc #1
        sta TMP
        lda CURLN+1
        adc #0
        sta TMP+1
        jsr PRNUM
        lda #'/'
        jsr OUTC
        lda NLTOT
        sta TMP
        lda NLTOT+1
        sta TMP+1
        jsr PRNUM
        jsr PRS
        .byte "  COL ",0
        lda CX
        inc a
        jsr PRDEC
        lda INSM
        bne @3
        jsr PRS
        .byte "  OVERWRITE",0
@3:     jsr PRS
        .byte "  FREE ",0
        sec
        lda #<TTOP
        sbc TXTEND
        sta TMP
        lda #>TTOP
        sbc TXTEND+1
        sta TMP+1
        jsr PRNUM
        jsr CLEOL
        jsr REVOFF
        ldx NLINES          ; THE MESSAGE ROW
        ldy #1
        jsr GOTO
        lda MSGP+1
        beq @e
        lda MSGP
        sta MP
        lda MSGP+1
        sta MP+1
        jsr PRMP
        stz MSGP+1
@e:     jmp CLEOL

;---------------------------------------------------------------------
; THE KEYS
;---------------------------------------------------------------------
MAIN:   ldx MAINSP
        txs
        jsr SHOW
        jsr GETKEY
        ldx #0
@f:     ldy KEYT,x
        beq @ins
        cmp KEYT,x
        beq @go
        inx
        inx
        inx
        bra @f
@go:    jmp (KEYT+1,x)
@ins:   cmp #' '            ; A CHARACTER TO TYPE
        bcc MAIN
        cmp #$7F
        bcs MAIN
        jsr TYPECH
        jmp MAIN
KEYT:   .byte K_UP
        .word K_UPK
        .byte K_DN
        .word K_DNK
        .byte K_LF
        .word K_LFK
        .byte K_RT
        .word K_RTK
        .byte $12           ; ^R
        .word K_PGUP
        .byte $03           ; ^C
        .word K_PGDN
        .byte $0D
        .word K_ENTER
        .byte $08
        .word K_BS
        .byte $07           ; ^G
        .word K_DEL
        .byte $09           ; TAB
        .word K_TAB
        .byte $19           ; ^Y
        .word K_DELLN
        .byte $16           ; ^V
        .word K_INS
        .byte $0C           ; ^L
        .word K_FNEXT
        .byte $11           ; ^Q
        .word K_Q
        .byte $0B           ; ^K
        .word K_K
        .byte $0A           ; ^J
        .word K_HELP
        .byte $01           ; ^A
        .word K_WLEFT
        .byte $06           ; ^F
        .word K_WRIGHT
        .byte 0

; ---- TYPING -----------------------------------------------------------
TYPECH: pha
        lda #LMAX+8
        jsr ROOM
        bcs @full
        lda INSM
        beq @ov
        ldx LLEN            ; INSERT: ROOM ON THE LINE?
        cpx #LMAX
        bcs @long
@sh:    cpx CX              ; OPEN A GAP AT CX
        beq @put
        lda LBUF-1,x
        sta LBUF,x
        dex
        bra @sh
@put:   inc LLEN
@pt:    pla
        ldx CX
        sta LBUF,x
        inc CX
        lda CX
        sta DCOL
        lda #1
        sta LDIRTY
        jmp DRAWCUR
@ov:    ldx CX              ; OVERWRITE
        cpx LLEN
        bcc @pt
        cpx #LMAX
        bcs @long
        inc LLEN
        bra @pt
@full:  pla
        lda #<M_FULL
        ldy #>M_FULL
        jmp SETMSG
@long:  pla
        lda #<M_LONG
        ldy #>M_LONG
        jmp SETMSG
M_FULL: .byte "THE TEXT IS FULL",0
M_LONG: .byte "THE LINE IS AS LONG AS IT CAN BE",0

K_TAB:  lda CX              ; SPACES TO THE NEXT TAB STOP (EVERY 8)
        and #7
        eor #7
        inc a
        sta TMP
@l:     lda #' '
        jsr TYPECH
        dec TMP
        bne @l
        jmp MAIN

K_INS:  lda INSM
        eor #1
        sta INSM
        jmp MAIN

; ---- MOVING -------------------------------------------------------------
K_LFK:  lda CX
        beq @up
        dec CX
        lda CX
        sta DCOL
        jmp MAIN
@up:    lda CURLN           ; TO THE END OF THE LINE ABOVE
        ora CURLN+1
        beq @r
        jsr LINEUP
        lda LLEN
        sta CX
        sta DCOL
@r:     jmp MAIN
K_RTK:  lda CX
        cmp LLEN
        bcs @dn
        inc CX
        lda CX
        sta DCOL
        jmp MAIN
@dn:    jsr LINEDN          ; TO THE START OF THE NEXT LINE
        bcs @r
        stz CX
        stz DCOL
@r:     jmp MAIN
K_UPK:  jsr LINEUP
        jmp MAIN
K_DNK:  jsr LINEDN
        jmp MAIN
K_PGUP: ldx ROWS
        dex
@l:     phx
        jsr LINEUP
        plx
        dex
        bne @l
        jmp MAIN
K_PGDN: ldx ROWS
        dex
@l:     phx
        jsr LINEDN
        plx
        bcs @r
        dex
        bne @l
@r:     jmp MAIN
; WORD LEFT / RIGHT
K_WLEFT:
        ldx CX
@s:     cpx #0
        beq @e
        dex
        lda LBUF,x
        cmp #' '
        beq @s
@w:     cpx #0
        beq @e
        lda LBUF-1,x
        cmp #' '
        beq @e
        dex
        bra @w
@e:     stx CX
        stx DCOL
        jmp MAIN
K_WRIGHT:
        ldx CX
@w:     cpx LLEN
        bcs @e
        lda LBUF,x
        inx
        cmp #' '
        bne @w
@s:     cpx LLEN
        bcs @e
        lda LBUF,x
        cmp #' '
        bne @e
        inx
        bra @s
@e:     stx CX
        stx DCOL
        jmp MAIN

; ONE LINE UP / DOWN (C=1 IF THERE IS NONE)
LINEUP: lda CURLN
        ora CURLN+1
        bne @1
        sec
        rts
@1:     jsr COMMIT
        lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        jsr PRVLINE
        lda LP
        sta CURP
        lda LP+1
        sta CURP+1
        lda CURLN
        bne @2
        dec CURLN+1
@2:     dec CURLN
        bra NEWLN
LINEDN: jsr COMMIT
        lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        jsr NXTLINE
        bcc @1
        rts                 ; (C=1: THE LAST LINE)
@1:     lda LP
        sta CURP
        lda LP+1
        sta CURP+1
        inc CURLN
        bne NEWLN
        inc CURLN+1
NEWLN:  jsr LDLINE          ; CX: THE COLUMN WANTED, IF THE LINE IS LONG ENOUGH
        lda DCOL
        cmp LLEN
        bcc @c
        lda LLEN
@c:     sta CX
        lda CROW            ; THE OLD CURSOR ROW (AND THE NEW ONE) ARE
        pha                 ; REDRAWN IF THE BLOCK SHOWS, OR FOR HOFF
        jsr KEEPON
        pla
        ldx HOFF
        bne @rd
        clc
        rts
@rd:    jsr FULLSCR         ; (SIMPLEST: THE WHOLE SCREEN)
        clc
        rts

; ---- ENTER: SPLIT THE LINE (THE NEW ONE INDENTED LIKE THIS ONE) ------
K_ENTER:
        jsr INDENT          ; -> A = COLUMN TO INDENT THE NEW LINE TO
        sta TMP
        ldx CX              ; THE REST OF THE LINE -> TBUF, AFTER THE INDENT
        ldy #0
@sp:    cpy TMP
        beq @cp
        lda #' '
        sta TBUF,y
        iny
        bra @sp
@cp:    cpx LLEN
        beq @e
        lda LBUF,x
        cpy #LMAX
        bcs @e
        sta TBUF,y
        iny
        inx
        bra @cp
@e:     sty TBN
        lda #LMAX+8
        jsr ROOM
        bcc @ok
        lda #<M_FULL
        ldy #>M_FULL
        jsr SETMSG
        jmp MAIN
@ok:    jsr PARTSCR         ; (FROM THIS ROW DOWN)
        lda CX              ; THIS LINE ENDS AT THE CURSOR
        sta LLEN
        lda #1
        sta LDIRTY
        jsr COMMIT
        jsr NEWAFTER        ; AN EMPTY LINE AFTER IT, THE CURSOR ON IT
        ldx #0
@n:     cpx TBN
        beq @d
        lda TBUF,x
        sta LBUF,x
        inx
        bra @n
@d:     stx LLEN
        lda TMP
        sta CX
        sta DCOL
        lda #1
        sta LDIRTY
        jmp MAIN
; THE COLUMN THE OPCODES START IN ON THIS LINE (OR ITS LEADING SPACES)
INDENT: ldx #0
        lda LLEN
        beq @r
        lda LBUF
        cmp #';'
        beq @lead
        cmp #' '
        beq @lead
@lab:   cpx LLEN            ; A LABEL: SKIP IT AND THE SPACES AFTER
        beq @no
        lda LBUF,x
        cmp #' '
        beq @sp
        inx
        bra @lab
@sp:    cpx LLEN
        beq @no
        lda LBUF,x
        cmp #' '
        bne @r
        inx
        bra @sp
@no:    ldx #8
        bra @r
@lead:  cpx LLEN
        beq @r
        lda LBUF,x
        cmp #' '
        bne @r
        inx
        bra @lead
@r:     txa
        cmp CX              ; (NOT MORE THAN THE CURSOR'S COLUMN)
        bcc @x
        lda CX
@x:     rts
; A NEW EMPTY LINE AFTER THE CURSOR'S LINE (WHICH IS COMMITTED); THE
; CURSOR GOES TO IT
NEWAFTER:
        lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        jsr NXTLINE
        lda #CR
        sta CBUF
        lda #1
        sta CBN
        lda LP
        pha
        lda LP+1
        pha
        jsr INSCB
        pla
        sta CURP+1
        pla
        sta CURP
        inc CURLN
        bne @1
        inc CURLN+1
@1:     inc NLTOT
        bne @2
        inc NLTOT+1
@2:     jsr BLKSHIFT
        jmp LDLINE
; A LINE WAS ADDED BEFORE THE BLOCK?  MOVE IT DOWN ONE
BLKSHIFT:
        lda BLKB+1
        cmp #$FF
        beq @r
        lda CURLN+1
        cmp BLKB+1
        bne @1
        lda CURLN
        cmp BLKB
@1:     beq @s
        bcs @e
@s:     inc BLKB
        bne @e
        inc BLKB+1
@e:     lda CURLN+1
        cmp BLKE+1
        bne @2
        lda CURLN
        cmp BLKE
@2:     beq @t
        bcs @r
@t:     inc BLKE
        bne @r
        inc BLKE+1
@r:     rts

; ---- DELETING -----------------------------------------------------------
K_BS:   ldx CX
        beq @join
@sp:    dex                 ; ONLY SPACES BEFORE THE CURSOR?
        bmi @tab
        lda LBUF,x
        cmp #' '
        beq @sp
        dec CX              ; NO: ONE CHARACTER
        lda CX
        sta DCOL
        jsr DELAT
        jmp MAIN
@tab:   dec CX              ; YES: BACK TO THE TAB STOP BEFORE
        lda CX
        sta DCOL
        jsr DELAT
        lda CX
        and #7
        bne @tab
        jmp MAIN
@join:  lda CURLN           ; AT THE START: ONTO THE END OF THE LINE ABOVE
        ora CURLN+1
        beq @r
        ldx #0              ; THIS LINE -> TBUF
@c:     cpx LLEN
        beq @d
        lda LBUF,x
        sta TBUF,x
        inx
        bra @c
@d:     stx TBN
        stz LDIRTY          ; (UNCHANGED: IT IS ABOUT TO GO)
        jsr LINEUP
        lda LLEN
        clc
        adc TBN
        cmp #LMAX+1
        bcs @long
        lda LLEN
        sta CX
        sta DCOL
        jsr JOINTB
        jsr KEEPON
        jsr PARTSCR
@r:     jmp MAIN
@long:  jsr LINEDN          ; TOO LONG: STAY
        lda #<M_LONG
        ldy #>M_LONG
        jsr SETMSG
        jmp MAIN
; TBUF ONTO THE END OF LBUF, AND THE LINE AFTER THIS ONE OUT
JOINTB: ldx #0
        ldy LLEN
@a:     cpx TBN
        beq @b
        lda TBUF,x
        sta LBUF,y
        iny
        inx
        bra @a
@b:     sty LLEN
        lda #1
        sta LDIRTY
        lda CURP            ; THE NEXT LINE OUT (THIS ONE IS STILL AS IT
        sta LP              ; WAS IN THE TEXT)
        lda CURP+1
        sta LP+1
        jsr NXTLINE
        jsr CUTLINE
        jmp COMMIT
; TAKE THE LINE AT LP OUT OF THE TEXT
CUTLINE:
        ldy #0
@n:     lda (LP),y
        iny
        cmp #CR
        bne @n
        tya
        jsr CUTAT
        lda NLTOT
        bne @1
        dec NLTOT+1
@1:     dec NLTOT
        lda #1
        sta KMODF
        stz SYMOK
        rts
; DELETE THE CHARACTER AT CX
DELAT:  ldx CX
@l:     inx
        cpx LLEN
        bcs @e
        lda LBUF,x
        sta LBUF-1,x
        bra @l
@e:     dec LLEN
        lda #1
        sta LDIRTY
        jmp DRAWCUR
K_DEL:  lda CX
        cmp LLEN
        bcs @join
        jsr DELAT
        jmp MAIN
@join:  lda CURP            ; AT THE END: THE NEXT LINE JOINS THIS ONE
        sta LP
        lda CURP+1
        sta LP+1
        jsr NXTLINE
        bcs @r
        lda #<TBUF
        sta GP2
        lda #>TBUF
        sta GP2+1
        lda #LMAX
        jsr EXPLINE
        lda XLEN
        sta TBN
        clc
        adc LLEN
        cmp #LMAX+1
        bcs @long
        jsr JOINTB
        jsr PARTSCR
@r:     jmp MAIN
@long:  lda #<M_LONG
        ldy #>M_LONG
        jsr SETMSG
        jmp MAIN

; ^Y: DELETE THE LINE
K_DELLN:
        lda NLTOT+1         ; THE ONLY LINE: JUST EMPTY IT
        bne @cut
        lda NLTOT
        cmp #2
        bcs @cut
        stz LLEN
        stz CX
        lda #1
        sta LDIRTY
        jsr DRAWCUR
        jmp MAIN
@cut:   stz LDIRTY
        lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        jsr CUTLINE
        jsr BLKUNSHIFT
        lda CURP            ; THE LAST LINE WENT?  ONTO THE ONE ABOVE
        sta LP
        lda CURP+1
        sta LP+1
        jsr ATEND
        bcc @ok
        jsr PRVLINE
        lda LP
        sta CURP
        lda LP+1
        sta CURP+1
        lda CURLN
        bne @1
        dec CURLN+1
@1:     dec CURLN
@ok:    jsr LDLINE
        lda DCOL
        cmp LLEN
        bcc @c
        lda LLEN
@c:     sta CX
        jsr KEEPON
        jsr PARTSCR
        jmp MAIN
; THE LINE CURLN WENT: THE BLOCK MOVES UP (OR SHRINKS)
BLKUNSHIFT:
        lda BLKB+1
        cmp #$FF
        beq @r
        lda CURLN+1         ; CURLN < BLKB?
        cmp BLKB+1
        bne @1
        lda CURLN
        cmp BLKB
@1:     bcs @e
        lda BLKB
        bne @2
        dec BLKB+1
@2:     dec BLKB
@e:     lda CURLN+1         ; CURLN <= BLKE?
        cmp BLKE+1
        bne @3
        lda CURLN
        cmp BLKE
@3:     beq @d
        bcs @r
@d:     lda BLKE
        bne @4
        dec BLKE+1
@4:     dec BLKE
        lda BLKE+1          ; NOTHING LEFT IN IT?
        cmp BLKB+1
        bne @5
        lda BLKE
        cmp BLKB
@5:     bcs @r
        lda #$FF
        sta BLKB+1
        stz BLKON
@r:     rts

;---------------------------------------------------------------------
; ^Q AND ^K COMMANDS
;---------------------------------------------------------------------
K_Q:    jsr RAWKEY
        jsr UPPER
        ora #$40            ; (^S AND S ALIKE)
        cmp #'S'
        beq @ls
        cmp #'D'
        beq @le
        cmp #'R'
        beq @top
        cmp #'C'
        beq @bot
        cmp #'F'
        bne @1
        jmp K_FIND
@1:     cmp #'G'
        bne @r
        jmp K_GOLN
@r:     jmp MAIN
@ls:    stz CX
        stz DCOL
        jmp MAIN
@le:    lda LLEN
        sta CX
        sta DCOL
        jmp MAIN
@top:   jsr COMMIT
        jsr GOTOP
        jsr FULLSCR
        jmp MAIN
@bot:   lda NLTOT
        sec
        sbc #1
        sta TMP
        lda NLTOT+1
        sbc #0
        sta TMP+1
        jsr GOLINE
        jmp MAIN

; CURSOR TO LINE TMP (0-BASED; PAST THE END = THE LAST LINE)
GOLINE: jsr COMMIT
        jsr LINEAT
        bcc @ok
        lda NLTOT           ; THE LAST LINE
        sec
        sbc #1
        sta TMP
        lda NLTOT+1
        sbc #0
        sta TMP+1
        jsr LINEAT
@ok:    lda LP
        sta CURP
        lda LP+1
        sta CURP+1
        lda TMP
        sta CURLN
        lda TMP+1
        sta CURLN+1
        jsr LDLINE
        stz CX
        stz DCOL
        jsr KEEPON
        jmp FULLSCR

K_GOLN: stz LLEN2
        jsr ASK
        .byte "Go to line:",0
        bcs @r
        jsr GETDEC
        bcs @r
        lda TMP             ; (1-BASED)
        bne @1
        ora TMP+1
        beq @r
        lda TMP
@1:     sec
        sbc #1
        sta TMP
        lda TMP+1
        sbc #0
        sta TMP+1
        jsr GOLINE
@r:     jsr FULLSCR
        jmp MAIN
; ASKBUF -> TMP (DECIMAL).  C=1 IF NONE
GETDEC: stz TMP
        stz TMP+1
        ldx #0
        lda ASKBUF
        beq @bad
@l:     lda ASKBUF,x
        beq @ok
        sec
        sbc #'0'
        cmp #10
        bcs @bad
        pha                 ; TMP = TMP*10 + DIGIT
        lda TMP
        sta TMP2
        lda TMP+1
        sta TMP2+1
        asl TMP
        rol TMP+1
        asl TMP
        rol TMP+1
        clc
        lda TMP
        adc TMP2
        sta TMP
        lda TMP+1
        adc TMP2+1
        sta TMP+1
        asl TMP
        rol TMP+1
        pla
        clc
        adc TMP
        sta TMP
        bcc @n
        inc TMP+1
@n:     inx
        bra @l
@ok:    clc
        rts
@bad:   sec
        rts

; ---- FIND -------------------------------------------------------------
K_FIND: ldx #0              ; THE LAST ONE AS THE SUGGESTION
@c:     lda FINDS,x
        sta ASKBUF,x
        beq @e
        inx
        bra @c
@e:     stx LLEN2
        jsr ASK
        .byte "Find:",0
        bcs @x
        ldx #0
@s:     lda ASKBUF,x
        jsr UPPER
        sta FINDS,x
        cmp #0
        beq @f
        inx
        bra @s
@f:     stx FLAST
        jsr FULLSCR
        jmp FINDNX
@x:     jsr FULLSCR
        jmp MAIN
K_FNEXT:
        lda FLAST
        beq @r
        jmp FINDNX
@r:     jmp MAIN
; FROM THE CHARACTER AFTER THE CURSOR
FINDNX: jsr COMMIT
        stz FWRAP
        lda CURP
        sta LP
        lda CURP+1
        sta LP+1
        lda CURLN
        sta TMP
        lda CURLN+1
        sta TMP+1
        ldx CX              ; START COLUMN
        inx
        stx FCOL
@line:  lda LP              ; THIS LINE INTO ROWBUF (KEEP LP)
        pha
        lda LP+1
        pha
        lda #<TBUF
        sta GP2
        lda #>TBUF
        sta GP2+1
        lda #LMAX
        jsr EXPLINE
        pla
        sta LP+1
        pla
        sta LP
        ldx FCOL
@col:   txa                 ; ENOUGH LEFT?
        clc
        adc FLAST
        bcs @nl
        cmp XLEN
        beq @try
        bcs @nl
@try:   ldy #0
        phx
@cmp:   lda TBUF,x
        jsr UPPER
        cmp FINDS,y
        bne @no
        inx
        iny
        cpy FLAST
        bne @cmp
        plx                 ; FOUND
        stx CX
        stx DCOL
        lda LP
        sta CURP
        lda LP+1
        sta CURP+1
        lda TMP
        sta CURLN
        lda TMP+1
        sta CURLN+1
        jsr LDLINE
        lda CX
        sta DCOL
        jsr KEEPON
        jmp MAIN
@no:    plx
        inx
        bra @col
@nl:    stz FCOL
        jsr NXTLINE
        bcs @none
        inc TMP
        bne @line
        inc TMP+1
        bra @line
@none:  lda FWRAP           ; AT THE END: ONCE ROUND FROM THE TOP
        bne @nf
        inc FWRAP
        lda #<TBEG
        sta LP
        lda #>TBEG
        sta LP+1
        stz TMP
        stz TMP+1
        jmp @line
@nf:    lda #<M_NOTF
        ldy #>M_NOTF
        jsr SETMSG
        jmp MAIN
M_NOTF: .byte "NOT FOUND",0

;---------------------------------------------------------------------
K_K:    jsr RAWKEY
        jsr UPPER
        ora #$40
        ldx #0
@f:     ldy KKT,x
        beq @r
        cmp KKT,x
        beq @go
        inx
        inx
        inx
        bra @f
@go:    jmp (KKT+1,x)
@r:     jmp MAIN
KKT:    .byte 'B'
        .word K_KB
        .byte 'K'
        .word K_KK
        .byte 'H'
        .word K_KH
        .byte 'C'
        .word K_KC
        .byte 'V'
        .word K_KV
        .byte 'Y'
        .word K_KY
        .byte 'L'
        .word K_KL
        .byte 'R'
        .word K_KR
        .byte 'S'
        .word K_KS
        .byte 'X'
        .word QUIT
        .byte 'F'
        .word K_KF
        .byte 'A'
        .word K_KA
        .byte 'G'
        .word K_KG
        .byte 'Z'
        .word K_KZ
        .byte 'O'
        .word K_KO
        .byte 'N'
        .word K_KN
        .byte 'D'
        .word K_KD
        .byte 0

; ---- BLOCKS (WHOLE LINES) ------------------------------------------------
K_KB:   lda CURLN
        sta BLKB
        lda CURLN+1
        sta BLKB+1
        lda BLKE+1          ; NO END YET (OR BEFORE THE START)?  THIS LINE
        cmp #$FF
        beq @e
        jsr BLKOK
        bcc @on
@e:     lda CURLN
        sta BLKE
        lda CURLN+1
        sta BLKE+1
@on:    lda #1
        sta BLKON
        jsr FULLSCR
        jmp MAIN
K_KK:   lda CURLN
        sta BLKE
        lda CURLN+1
        sta BLKE+1
        lda BLKB+1
        cmp #$FF
        beq @s
        jsr BLKOK
        bcc @on
@s:     lda CURLN
        sta BLKB
        lda CURLN+1
        sta BLKB+1
@on:    lda #1
        sta BLKON
        jsr FULLSCR
        jmp MAIN
BLKOK:  lda BLKE+1          ; C=0 IF BLKB <= BLKE
        cmp BLKB+1
        bne @1
        lda BLKE
        cmp BLKB
@1:     bcc @no
        clc
        rts
@no:    sec
        rts
K_KH:   lda BLKON
        eor #1
        sta BLKON
        jsr FULLSCR
        jmp MAIN
NOBLK:  lda BLKON
        beq @no
        lda BLKB+1
        cmp #$FF
        beq @no
        clc
        rts
@no:    lda #<M_NOBLK
        ldy #>M_NOBLK
        jsr SETMSG
        sec
        rts
M_NOBLK: .byte "MARK A BLOCK FIRST: ^KB ON ITS FIRST LINE, ^KK ON ITS LAST",0

; THE BLOCK'S TEXT: MV1 = WHERE, MVN = BYTES, TMP2 = LINES
BLKADR: lda BLKB
        sta TMP
        lda BLKB+1
        sta TMP+1
        jsr LINEAT
        lda LP
        sta MV1
        lda LP+1
        sta MV1+1
        sec
        lda BLKE
        sbc BLKB
        sta TMP2
        lda BLKE+1
        sbc BLKB+1
        sta TMP2+1
        inc TMP2
        bne @1
        inc TMP2+1
@1:     lda TMP2
        sta TMP3
        sta BLKN
        lda TMP2+1
        sta TMP3+1
        sta BLKN+1
@l:     jsr NXTLINE
        lda TMP3
        bne @2
        dec TMP3+1
@2:     dec TMP3
        lda TMP3
        ora TMP3+1
        bne @l
        sec
        lda LP
        sbc MV1
        sta MVN
        lda LP+1
        sbc MV1+1
        sta MVN+1
        rts

; ^KC: COPY THE BLOCK TO BEFORE THE CURSOR'S LINE
K_KC:   jsr NOBLK
        bcs @r
        jsr COMMIT
        jsr BLKCOPY
        bcs @r
        jsr FULLSCR
@r:     jmp MAIN
BLKCOPY:
        jsr BLKADR
        clc                 ; ROOM?
        lda TXTEND
        adc MVN
        tax
        lda TXTEND+1
        adc MVN+1
        bcc :+
        jmp @full
:
        cmp #>(TTOP-$100)
        bcc :+
        jmp @full
:
        lda MVN             ; KEEP THE SIZE
        sta TMP3
        lda MVN+1
        sta TMP3+1
        lda MV1
        pha
        lda MV1+1
        pha
        lda CURP            ; OPEN THE GAP AT CURP
        sta MV1
        clc
        adc TMP3
        sta MV2
        lda CURP+1
        sta MV1+1
        adc TMP3+1
        sta MV2+1
        sec
        lda TXTEND
        sbc CURP
        sta MVN
        lda TXTEND+1
        sbc CURP+1
        sta MVN+1
        jsr MOVE
        clc
        lda TXTEND
        adc TMP3
        sta TXTEND
        lda TXTEND+1
        adc TMP3+1
        sta TXTEND+1
        pla                 ; THE BLOCK MOVED TOO, IF IT WAS AFTER CURP
        sta MV1+1
        pla
        sta MV1
        lda MV1+1
        cmp CURP+1
        bne @1
        lda MV1
        cmp CURP
@1:     bcc @2
        clc
        lda MV1
        adc TMP3
        sta MV1
        lda MV1+1
        adc TMP3+1
        sta MV1+1
@2:     lda CURP
        sta MV2
        lda CURP+1
        sta MV2+1
        lda TMP3
        sta MVN
        lda TMP3+1
        sta MVN+1
        jsr MOVE
        clc                 ; THE LINES ADDED
        lda NLTOT
        adc TMP2
        sta NLTOT
        lda NLTOT+1
        adc TMP2+1
        sta NLTOT+1
        lda BLKB+1          ; THE BLOCK IS NOW THE COPY
        cmp CURLN+1
        bne @3
        lda BLKB
        cmp CURLN
@3:     lda CURLN
        sta BLKB
        clc
        adc TMP2
        sta BLKE
        lda CURLN+1
        sta BLKB+1
        adc TMP2+1
        sta BLKE+1
        lda BLKE
        bne @4
        dec BLKE+1
@4:     dec BLKE
        lda #1
        sta KMODF
        stz SYMOK
        jsr LDLINE
        clc
        rts
@full:  lda #<M_FULL
        ldy #>M_FULL
        jsr SETMSG
        sec
        rts

; ^KY: DELETE THE BLOCK
K_KY:   jsr NOBLK
        bcs @r
        jsr COMMIT
        jsr BLKDEL
        jsr FULLSCR
@r:     jmp MAIN
BLKDEL: jsr BLKADR
        lda NLTOT           ; NOT EVERY LINE: THE TEXT KEEPS ONE
        cmp TMP2
        bne @ok
        lda NLTOT+1
        cmp TMP2+1
        bne @ok
        jsr NEWTEXT
        jsr GOTOP
        lda #1
        sta KMODF
        rts
@ok:    lda MV1             ; THE CURSOR: WHERE THE BLOCK WAS, OR ABOVE IT
        sta LP              ; IF IT WAS IN IT OR AFTER IT (KEEP ITS LINE)
        lda MV1+1
        sta LP+1
        lda MVN
        pha
        lda MVN+1
        pha
        jsr BLKCUT
        pla
        pla
        lda #$FF
        sta BLKB+1
        stz BLKON
        lda #1
        sta KMODF
        stz SYMOK
        lda CURLN           ; KEEP THE CURSOR ON THE SAME LINE NUMBER
        sta TMP             ; IF IT CAN
        lda CURLN+1
        sta TMP+1
        jsr COUNTL
        jmp GOLINE
BLKCUT: lda MV1             ; TAKE OUT MVN BYTES AT MV1
        sta MV2
        lda MV1+1
        sta MV2+1
        clc
        lda MV1
        adc MVN
        sta MV1
        lda MV1+1
        adc MVN+1
        sta MV1+1
        lda MVN
        sta TMP3
        lda MVN+1
        sta TMP3+1
        sec
        lda TXTEND
        sbc MV1
        sta MVN
        lda TXTEND+1
        sbc MV1+1
        sta MVN+1
        jsr MOVE
        sec
        lda TXTEND
        sbc TMP3
        sta TXTEND
        lda TXTEND+1
        sbc TMP3+1
        sta TXTEND+1
        rts

; ^KV: MOVE THE BLOCK TO BEFORE THE CURSOR'S LINE
K_KV:   jsr NOBLK
        bcc :+
        jmp @r
:
        lda CURLN+1         ; NOT INTO ITSELF
        cmp BLKB+1
        bne @1
        lda CURLN
        cmp BLKB
@1:     bcc @ok             ; CURSOR BEFORE THE BLOCK
        beq @ok
        lda BLKE+1
        cmp CURLN+1
        bne @2
        lda BLKE
        cmp CURLN
@2:     bcc :+              ; INSIDE IT
        jmp @r
:
@ok:    jsr COMMIT
        lda BLKB            ; WHERE THE OLD ONE IS
        sta TMPB
        lda BLKB+1
        sta TMPB+1
        lda CURLN
        sta TMPC
        lda CURLN+1
        sta TMPC+1
        jsr BLKCOPY
        bcc :+
        jmp @r
:
        lda TMPB+1          ; THE OLD ONE MOVED DOWN IF IT WAS AFTER
        cmp TMPC+1
        bne @3
        lda TMPB
        cmp TMPC
@3:     bcc @4
        clc
        lda TMPB
        adc BLKN
        sta TMPB
        lda TMPB+1
        adc BLKN+1
        sta TMPB+1
        bra @5
@4:     sec                 ; THE OLD ONE WAS BEFORE: THE COPY MOVES UP
        lda CURLN
        sbc BLKN
        sta CURLN
        lda CURLN+1
        sbc BLKN+1
        sta CURLN+1
@5:     lda BLKB            ; DELETE THE OLD ONE
        pha
        lda BLKB+1
        pha
        lda BLKE
        pha
        lda BLKE+1
        pha
        lda TMPB
        sta BLKB
        clc
        adc BLKN
        sta BLKE
        lda TMPB+1
        sta BLKB+1
        adc BLKN+1
        sta BLKE+1
        lda BLKE
        bne @6
        dec BLKE+1
@6:     dec BLKE
        jsr BLKADR
        jsr BLKCUT
        sec                 ; THE LINES TAKEN OUT
        lda NLTOT
        sbc BLKN
        sta NLTOT
        lda NLTOT+1
        sbc BLKN+1
        sta NLTOT+1
        pla                 ; THE BLOCK IS THE MOVED ONE (AT CURLN NOW)
        pla
        pla
        pla
        lda CURLN
        sta BLKB
        sta TMP
        clc
        adc BLKN
        sta BLKE
        lda CURLN+1
        sta BLKB+1
        sta TMP+1
        adc BLKN+1
        sta BLKE+1
        lda BLKE
        bne @7
        dec BLKE+1
@7:     dec BLKE
        lda #1
        sta BLKON
        jsr GOLINE
@r:     jsr FULLSCR
        jmp MAIN
        .bss
TMPB:   .res 2
BLKN:   .res 2              ; LINES IN THE BLOCK
TMPC:   .res 2
        .code

; ---- ^KZ: SCREEN LINES 24 <-> 32 ------------------------------------------
K_KZ:   lda NLINES
        cmp #MAXLN
        beq @24
        lda #MAXLN
        bra @s
@24:    lda #24
@s:     sta NLDEF
        jsr SETLINES
        jsr CLS
        lda #<M_LINES
        ldy #>M_LINES
        jsr SETMSG
        jsr KEEPON
        jsr FULLSCR
        jmp MAIN
M_LINES: .byte "SCREEN LINES CHANGED (24 OR 32)",0

; ---- ^KO: THE SOURCE IN COLOUR, ON / OFF ---------------------------------------
K_KO:   lda COLDEF
        eor #1
        sta COLDEF
        jsr FULLSCR
        jmp MAIN

; ---- ^KN: A NEW, EMPTY SOURCE -------------------------------------------------
K_KN:   jsr SURELOSE
        bcs @r
        jsr NEWTEXT
        jsr GOTOP
@r:     jsr FULLSCR
        jmp MAIN
; IF THE SOURCE HAS CHANGED, ASK.  C=1 TO STOP
SURELOSE:
        jsr COMMIT
        lda KMODF
        bne @a
        clc
        rts
@a:     jsr ASKKEY
        .byte "THE CHANGES HAVE NOT BEEN SAVED.  LOSE THEM?  (Y/N)",0
        cmp #'Y'
        beq @y
        sec
        rts
@y:     clc
        rts

;---------------------------------------------------------------------
; A ONE-LINE QUESTION ON THE MESSAGE ROW.  TEXT AFTER THE JSR.
; THE ANSWER IS IN ASKBUF (0-ENDED).  C=1 IF ESC.
; ASKBUF MAY ALREADY HOLD A SUGGESTION (LLEN2 > 0).
;---------------------------------------------------------------------
        .bss
ASKBUF: .res 62
LLEN2:  .res 1
ASKP:   .res 2
        .code
ASK:    jsr ASKTXT
@k:     jsr GETKEY
        cmp #$0D
        beq @ok
        cmp #$1B
        beq @esc
        cmp #$08
        beq @bs
        cmp #$15            ; ^U CLEARS
        beq @clr
        cmp #' '
        bcc @k
        cmp #$80
        bcs @k
        ldx LLEN2
        cpx #60
        bcs @k
        sta ASKBUF,x
        inc LLEN2
        jsr OUTC
        bra @k
@bs:    lda LLEN2
        beq @k
        dec LLEN2
        lda #8
        jsr OUTC
        jsr SPACE
        lda #8
        jsr OUTC
        bra @k
@clr:   stz LLEN2
        jsr ASKSHOW
        bra @k
@ok:    ldx LLEN2
        stz ASKBUF,x
        clc
        rts
@esc:   ldx LLEN2
        stz ASKBUF,x
        sec
        rts
; THE QUESTION'S TEXT (AFTER THE CALLER'S JSR) -> ASKP, AND SHOW IT
ASKTXT: pla                 ; OUR RETURN
        sta GP
        pla
        sta GP+1
        pla                 ; THE CALLER'S: ITS TEXT
        sta MP
        pla
        sta MP+1
        inc MP
        bne @1
        inc MP+1
@1:     lda MP
        sta ASKP
        lda MP+1
        sta ASKP+1
@e:     lda (MP)            ; THE CALLER RETURNS PAST THE TEXT
        beq @2
        inc MP
        bne @e
        inc MP+1
        bra @e
@2:     lda MP+1
        pha
        lda MP
        pha
        lda GP+1
        pha
        lda GP
        pha
ASKSHOW:
        ldx NLINES
        ldy #1
        jsr GOTO
        jsr REVON
        lda ASKP
        sta MP
        lda ASKP+1
        sta MP+1
        jsr PRMP
        jsr REVOFF
        jsr SPACE
        ldx #0
@sh:    cpx LLEN2
        beq @sd
        lda ASKBUF,x
        jsr OUTC
        inx
        bra @sh
@sd:    jmp CLEOL

; ONE KEY (UPPER CASE) TO A QUESTION ON THE MESSAGE ROW
ASKKEY: stz LLEN2
        jsr ASKTXT
        jsr GETKEY
        jsr UPPER
        pha
        ldx NLINES
        ldy #1
        jsr GOTO
        jsr CLEOL
        pla
        rts

;---------------------------------------------------------------------
; ^J: HELP
;---------------------------------------------------------------------
K_HELP: jsr CLS
        lda #<HELPT
        sta MP
        lda #>HELPT
        sta MP+1
@l:     lda (MP)
        beq @e
        cmp #CR
        bne @o
        jsr CRLF
        bra @n
@o:     cmp #$80            ; $80+N: N SPACES
        bcc @c
        and #$7F
        jsr SPACES
        bra @n
@c:     jsr OUTC
@n:     inc MP
        bne @l
        inc MP+1
        bra @l
@e:     jsr GETKEY
        jsr FULLSCR
        jmp MAIN
; (IN THE HELP TEXT A BYTE $80+N IS N SPACES)
HELPT:  .byte "ASM65 - EDITOR AND 65C02 MACRO ASSEMBLER",CR,CR
        .byte "MOVING",$98,"EDITING",CR
        .byte " ARROWS OR ^E ^X ^S ^D",$88,"TAB",$84,"TO THE NEXT TAB STOP",CR
        .byte " ^A ^F  WORD LEFT/RIGHT",$87,"ENTER  SPLIT / NEW LINE",CR
        .byte " ^R ^C  PAGE UP/DOWN",$8A,"BS ^G  DELETE LEFT / HERE",CR
        .byte " ^QS ^QD  START/END OF LINE",$83,"^Y",$85,"DELETE THE LINE",CR
        .byte " ^QR ^QC  TOP/END OF TEXT",$85,"^V",$85,"INSERT/OVERWRITE",CR
        .byte " ^QG  GO TO A LINE",CR
        .byte " ^QF  FIND",$84,"^L  FIND AGAIN",CR,CR
        .byte "BLOCKS (WHOLE LINES)",$8A,"FILES (NAMES CAN START B:)",CR
        .byte " ^KB ^KK  MARK FIRST/LAST",$85,"^KL  LOAD",$84,"^KS  SAVE",CR
        .byte " ^KC  COPY HERE  ^KV  MOVE",$84,"^KR  READ A FILE IN HERE",CR
        .byte " ^KY  DELETE IT  ^KH  HIDE IT ^KF  DIRECTORY  ^KN  NEW",CR
        .byte $9E,"^KD  A DOS COMMAND (MO, DE, RN...)",CR,CR
        .byte "ASSEMBLING",CR
        .byte " ^KA  ASSEMBLE: M INTO MEMORY, D TO A DISK FILE, L LISTING",CR
        .byte " ^KG  RUN THE CODE (AN RTS COMES BACK)",CR
        .byte " ^KZ  24/32 LINES",$83,"^KO  COLOUR",$83,"^KX  QUIT TO THE DOS",CR,CR
        .byte "PRESS A KEY",0
