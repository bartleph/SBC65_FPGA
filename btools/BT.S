;***********************************************************************
;* BTOOLS - BASIC TOOLS FOR THE 65C02 FPGA COMPUTER (65C02D V4.2)      *
;*                                                                     *
;*   !NUM [START[,STEP]]   RENUMBER THE PROGRAM (DEFAULT 10,10)        *
;*   !AUTO [START[,STEP]]  LINE NUMBERS AS YOU TYPE (RETURN ENDS IT)   *
;*   !VARS                 VARIABLES AND THEIR VALUES, AND ARRAYS      *
;*   !XREF                 EVERY VARIABLE, AND THE LINES THAT USE IT   *
;*   !TRACE [ON|STEP|OFF]  SHOW EACH LINE NUMBER AS THE PROGRAM RUNS   *
;*   !PEN N  !PAPER N      TEXT COLOUR 0-15 (8-15 BRIGHT), BACKGROUND  *
;*   !NORMAL               0-7: BLACK RED GREEN YELLOW BLUE MAGENTA    *
;*                         CYAN WHITE.  !NORMAL: BACK TO NORMAL        *
;*                                                                     *
;* LOAD IT WITH !MR BTOOLS (OR MR BTOOLS AT THE DOS PROMPT). IT LIVES  *
;* AT $B000-$BFFF AND TAKES THAT 4K FROM BASIC. THE ROM PASSES DOS     *
;* COMMANDS IT DOESN'T KNOW TO THE JMP AT $BFF4 WHEN $BFF0 HOLDS "BT65"*
;*                                                                     *
;* MADE FOR THE OS-65D 9-DIGIT BASIC: PROGRAM AT $3A7F, ITS ZERO PAGE  *
;* SAVED AT $2F79 WHILE A DOS COMMAND RUNS.                            *
;***********************************************************************
        .setcpu "65C02"

; ---- ROM AND DOS ----
OUTCH   = $E0C7         ; PRINT A (KEEPS X,Y)
CRLF    = $EACD
ERROR   = $E7C8         ; DOS ERROR A
ACIN    = $E27E         ; WAIT FOR A KEY FROM THE ACIA
CHRSAV  = $2363
INTAB   = $2301         ; INPUT DEVICE 1 ROUTINE (ADDRESS-1)
RAMTOP  = $2300         ; TOP RAM PAGE, FOR BASIC'S COLD START
ACIAS   = $C080
ACIAD   = $C081
INBUF   = $E1           ; DOS COMMAND LINE POINTER
ZPSAVE  = $2F79         ; BASIC'S ZERO PAGE DURING A DOS COMMAND

; ---- BASIC (ITS ZERO PAGE, AS SAVED AT ZPSAVE) ----
TXTTAB  = ZPSAVE+$78
VARTAB  = ZPSAVE+$7A
ARYTAB  = ZPSAVE+$7C
STREND  = ZPSAVE+$7E
FRETOP  = ZPSAVE+$80
MEMSIZ  = ZPSAVE+$84
PGHDR   = $3A79         ; BASIC'S HEADER: START, END, TRACKS
PGEND   = PGHDR+2
PGTRK   = PGHDR+4
MOVFM   = $1A9D         ; FAC = 5 BYTES AT A/Y
FOUT    = $1CEC         ; FAC AS TEXT AT $0100
FBUFFR  = $0100

; ---- TOKENS ----
T_DATA  = $83
T_GOTO  = $88
T_RUN   = $89
T_GOSUB = $8C
T_REM   = $8E
T_FN    = $9E
T_THEN  = $A0

; ---- OUR ZERO PAGE (DOS COMMAND TEMPORARIES) ----
P       = $10           ; OLD PROGRAM POINTER
Q       = $12           ; NEW PROGRAM / WORK POINTER
R       = $14           ; WORK POINTER
NUM     = $16           ; NUMBER BEING READ OR PRINTED
NUM2    = $18
PP      = $1A           ; PRINT'S POINTER

TOP     = $B000
        .org TOP
        jmp INSTALL

;=====================================================================
; THE ROM COMES HERE WITH A COMMAND IT DOESN'T KNOW: (INBUF),Y=0
;=====================================================================
DISPAT: ldy #0
        ldx #0
@w:     lda WORDS,x
        beq @bad
        jsr MATCH
        bcs @go
@n:     inx                     ; NEXT WORD IN THE TABLE
        lda WORDS,x
        bne @n
        inx
        inx
        inx
        bra @w
@go:    sty CPOS
        lda WORDS+2,x           ; X IS ON THE 0 AFTER THE WORD
        pha
        lda WORDS+1,x
        pha
        rts
@bad:   lda #7
        jmp ERROR
; DOES THE WORD AT WORDS,X MATCH THE LINE?  C=1 YES, Y PAST IT, X ON
; ITS 0.  C=0 NO, X ON THE WORD STILL
MATCH:  stx MX
        ldy #0
@l:     lda WORDS,x
        beq @end
        lda (INBUF),y
        cmp #'a'
        bcc @u
        sbc #$20
@u:     cmp WORDS,x
        bne @no
        inx
        iny
        bra @l
@end:   lda (INBUF),y           ; THE WORD MUST END THERE
        cmp #'A'
        bcc @yes
@no:    ldx MX
        clc
        rts
@yes:   sec
        rts
WORDS:  .byte "NUM",0
        .word CNUM-1
        .byte "AUTO",0
        .word CAUTO-1
        .byte "VARS",0
        .word CVARS-1
        .byte "XREF",0
        .word CXREF-1
        .byte "TRACE",0
        .word CTRACE-1
        .byte "PEN",0
        .word CPEN-1
        .byte "PAPER",0
        .word CPAPER-1
        .byte "NORMAL",0
        .word CNORM-1
        .byte 0

; ---- READING THE COMMAND LINE ----
; NEXT NON-SPACE CHARACTER (NOT TAKEN), Z=1 AT THE END
PEEKC:  ldy CPOS
@l:     lda (INBUF),y
        cmp #' '
        bne @r
        iny
        sty CPOS
        bra @l
@r:     cmp #$0D
        rts
; A NUMBER INTO NUM, C=1 IF THERE IS ONE (DEFAULT LEFT ALONE)
GETNUM: jsr PEEKC
        beq @none
        cmp #','
        bne @d
        iny                     ; SKIP THE COMMA
        sty CPOS
        jsr PEEKC
@d:     jsr ISDIG
        bcc @none
        stz NUM
        stz NUM+1
@l:     ldy CPOS
        lda (INBUF),y
        jsr ISDIG
        bcc @done
        and #$0F
        pha
        jsr MUL10
        pla
        clc
        adc NUM
        sta NUM
        bcc @c
        inc NUM+1
@c:     inc CPOS
        bra @l
@done:  sec
        rts
@none:  clc
        rts
; C=1 IF A IS 0-9
ISDIG:  cmp #'0'
        bcc @n
        cmp #'9'+1
        bcs @n
        sec
        rts
@n:     clc
        rts
; NUM = NUM * 10
MUL10:  lda NUM+1
        pha
        lda NUM
        asl NUM
        rol NUM+1
        asl NUM
        rol NUM+1
        clc
        adc NUM
        sta NUM
        pla
        adc NUM+1
        sta NUM+1
        asl NUM
        rol NUM+1
        rts

; ---- PRINTING ----
; THE TEXT AFTER THE JSR, UP TO A 0
PRINT:  pla
        sta PP
        pla
        sta PP+1
@l:     inc PP
        bne @g
        inc PP+1
@g:     lda (PP)
        beq @x
        jsr OUTCH
        bra @l
@x:     lda PP+1
        pha
        lda PP
        pha
        rts
; NUM IN DECIMAL, NO SPACES.  DIGITS ALSO GO TO DBUF (DLEN OF THEM)
PRNUM:  stz DLEN
        ldx #4
        stz DFLAG
@p:     ldy #0
@s:     lda NUM
        sec
        sbc P10L,x
        pha
        lda NUM+1
        sbc P10H,x
        bcc @d
        sta NUM+1
        pla
        sta NUM
        iny
        bra @s
@d:     pla
        tya
        bne @show
        cpx #0
        beq @show
        bit DFLAG
        bmi @show
        bra @nx
@show:  dec DFLAG
        ora #'0'
        phx
        ldx DLEN
        sta DBUF,x
        inc DLEN
        plx
        jsr OUTCHX
@nx:    dex
        bpl @p
        rts
OUTCHX: bit QUIET
        bmi @q
        jsr OUTCH
@q:     rts
P10L:   .byte <1,<10,<100,<1000,<10000
P10H:   .byte >1,>10,>100,>1000,>10000
; PRINT A SPACE
SPACE:  lda #' '
        jmp OUTCH
; ESC OR CTRL-C STOP A LISTING (C=1); SPACE PAUSES UNTIL THE NEXT KEY
STOPCK: lda ACIAS
        lsr a
        bcc @no
        lda ACIAD
        and #$7F
        cmp #$1B
        beq @yes
        cmp #3
        beq @yes
        cmp #' '
        bne @no
@w:     lda ACIAS
        lsr a
        bcc @w
        lda ACIAD
@no:    clc
        rts
@yes:   sec
        rts

;=====================================================================
; INSTALL: PUT THE HOOK IN, AND TAKE $B000-$BFFF AWAY FROM BASIC
;=====================================================================
INSTALL:
        ldx #3
@m:     lda MAGIC,x
        sta HOOK,x
        dex
        bpl @m
        lda #$4C                ; JMP DISPAT
        sta HOOK+4
        lda #<DISPAT
        sta HOOK+5
        lda #>DISPAT
        sta HOOK+6
        lda #>TOP-1             ; BASIC STARTED LATER STOPS AT $AFFF
        sta RAMTOP
        lda TXTTAB+1            ; IN BASIC NOW?  ($3A7F IN ITS ZERO PAGE)
        cmp #$3A
        bne @msg
        lda TXTTAB
        cmp #$7F
        bne @msg
        lda MEMSIZ+1            ; SO ITS STRINGS STOP BELOW US TOO
        cmp #>TOP
        bcc @msg
        lda #<(TOP-1)
        sta MEMSIZ
        sta FRETOP
        lda #>(TOP-1)
        sta MEMSIZ+1
        sta FRETOP+1
@msg:   jsr PRINT
        .byte "BTOOLS: !NUM !AUTO !VARS !XREF !TRACE !PEN !PAPER !NORMAL",$0D,$0A,0
        rts
MAGIC:  .byte "BT65"

;=====================================================================
; !NUM [START[,STEP]] - RENUMBER
;=====================================================================
CNUM:   lda #10
        sta NUM
        stz NUM+1
        jsr GETNUM
        lda NUM
        sta NSTART
        lda NUM+1
        sta NSTART+1
        lda #10
        sta NUM
        stz NUM+1
        jsr GETNUM
        lda NUM
        sta NSTEP
        lda NUM+1
        sta NSTEP+1
        ora NSTEP
        bne @s
        jmp BADNUM
@s:     jsr PGMCHK
        bcc @ok
        rts
@ok:    ; THE LAST NEW NUMBER MUST BE 63999 AT MOST
        jsr COUNT               ; NLINES
        lda NLINES
        ora NLINES+1
        bne @has
        jsr PRINT
        .byte "NO PROGRAM",$0D,$0A,0
        rts
@has:
        lda NSTART
        sta NUM
        lda NSTART+1
        sta NUM+1
        ldx NLINES
        ldy NLINES+1
@c:     cpx #1
        bne @c1
        cpy #0
        beq @cok
@c1:    clc
        lda NUM
        adc NSTEP
        sta NUM
        lda NUM+1
        adc NSTEP+1
        sta NUM+1
        bcs @big
        cmp #>64000
        bcs @big
        txa
        bne @c2
        dey
@c2:    dex
        bra @c
@big:   jmp BADNUM
@cok:   lda NUM+1
        cmp #>64000
        bcc @room
        bne @big
        lda NUM
        cmp #<64000
        bcs @big
@room:  ; BUILD THE NEW PROGRAM AFTER THE OLD ONE (AT ITS END, VARTAB)
        lda VARTAB
        sta Q
        sta NEWP
        lda VARTAB+1
        sta Q+1
        sta NEWP+1
        lda TXTTAB
        sta P
        lda TXTTAB+1
        sta P+1
        lda NSTART
        sta CURN
        lda NSTART+1
        sta CURN+1
@line:  ldy #1
        lda (P),y               ; LINK HIGH 0: THE END
        bne @l1
        jmp @fin
@l1:    lda #0                  ; LINK, FILLED IN LATER
        jsr PUTQ
        jsr PUTQ
        lda CURN
        jsr PUTQ
        lda CURN+1
        jsr PUTQ
        ldy #2                  ; OLD NUMBER, FOR WARNINGS
        lda (P),y
        sta OLDN
        iny
        lda (P),y
        sta OLDN+1
        lda P                   ; P TO THE TEXT
        clc
        adc #4
        sta P
        bcc @b
        inc P+1
@b:     stz INQ
@tx:    lda (P)
        bne @t1
        jsr PUTQ                ; THE 0 AT THE END OF THE LINE
        jsr INCP
        clc                     ; NEXT NUMBER
        lda CURN
        adc NSTEP
        sta CURN
        lda CURN+1
        adc NSTEP+1
        sta CURN+1
        jsr ROOMCK
        bcc @line
        jmp NOROOM
@t1:    jsr INCP
        jsr PUTQ
        cmp #'"'
        bne @t2
        lda INQ
        eor #1
        sta INQ
        bra @tx
@t2:    ldx INQ
        bne @tx
        cmp #T_REM              ; REM: THE REST AS IT IS
        beq @rem
        cmp #T_DATA
        beq @data
        cmp #T_GOTO
        beq @ref
        cmp #T_GOSUB
        beq @ref
        cmp #T_THEN
        beq @ref
        cmp #T_RUN
        beq @ref
        bra @tx
@rem:   lda (P)
        beq @tx
        jsr INCP
        jsr PUTQ
        bra @rem
@data:  lda (P)                 ; DATA: UP TO A : OUTSIDE QUOTES
        beq @tx
        jsr INCP
        jsr PUTQ
        cmp #'"'
        bne @d1
        lda INQ
        eor #1
        sta INQ
        bra @data
@d1:    ldx INQ
        bne @data
        cmp #':'
        bne @data
        jmp @tx
@ref:   ; LINE NUMBERS: N  OR  N,N,N (ON ... GOTO)
@sp:    lda (P)
        cmp #' '
        bne @r1
        jsr INCP
        jsr PUTQ
        bra @sp
@r1:    jsr ISDIG
        bcs :+
        jmp @tx
:
        stz NUM
        stz NUM+1
@rd:    lda (P)
        jsr ISDIG
        bcc @rx
        jsr INCP
        and #$0F
        pha
        jsr MUL10
        pla
        clc
        adc NUM
        sta NUM
        bcc @rd
        inc NUM+1
        bra @rd
@rx:    jsr NEWNUM              ; NUM -> ITS NEW NUMBER (C=0 NOT FOUND)
        lda #$FF
        sta QUIET
        jsr PRNUM               ; THE DIGITS INTO DBUF
        stz QUIET
        ldx #0
@wd:    lda DBUF,x
        jsr PUTQ
        inx
        cpx DLEN
        bne @wd
@sp2:   lda (P)
        cmp #' '
        bne @cm
        jsr INCP
        jsr PUTQ
        bra @sp2
@cm:    cmp #','
        beq @cm2
        jmp @tx
@cm2:   jsr INCP
        jsr PUTQ
        jmp @sp
@fin:   lda #0                  ; THE END: LINK 0
        jsr PUTQ
        jsr PUTQ
        ; MOVE THE NEW PROGRAM DOWN TO TXTTAB, FIXING THE LINKS
        lda NEWP
        sta P
        lda NEWP+1
        sta P+1
        lda TXTTAB
        sta R
        lda TXTTAB+1
        sta R+1
@mv:    lda NLINES              ; COPY EACH LINE: NUMBER, TEXT, 0
        ora NLINES+1
        beq @end
        ldy #2
        lda (P),y
        sta (R),y
        iny
        lda (P),y
        sta (R),y
        iny
@cp:    lda (P),y
        sta (R),y
        iny
        cmp #0
        bne @cp
        sty LEN
        tya                     ; LINK = R + LENGTH
        clc
        adc R
        sta Q
        lda R+1
        adc #0
        sta Q+1
        lda Q
        sta (R)
        ldy #1
        lda Q+1
        sta (R),y
        lda P                   ; P ON BY THE LENGTH TOO
        clc
        adc LEN
        sta P
        bcc @p1
        inc P+1
@p1:    lda Q
        sta R
        lda Q+1
        sta R+1
        lda NLINES
        bne @dn
        dec NLINES+1
@dn:    dec NLINES
        bra @mv
@end:   lda #0
        sta (R)
        ldy #1
        sta (R),y
        lda R                   ; VARIABLES START AFTER THE END MARK
        clc
        adc #2
        sta VARTAB
        sta ARYTAB
        sta STREND
        lda R+1
        adc #0
        sta VARTAB+1
        sta ARYTAB+1
        sta STREND+1
        lda MEMSIZ
        sta FRETOP
        lda MEMSIZ+1
        sta FRETOP+1
        lda VARTAB              ; THE HEADER BEFORE THE PROGRAM HAS ITS
        sta PGEND               ; END TOO (BASIC TAKES VARTAB FROM IT
        lda VARTAB+1            ; AFTER A DOS COMMAND), AND HOW MANY
        sta PGEND+1             ; TRACKS IT NEEDS: (END-$3A79+$7FF)/$800
        lda VARTAB              ; LENGTH IN PAGES, ROUNDED UP
        sec
        sbc #<PGHDR
        tax
        lda VARTAB+1
        sbc #>PGHDR
        cpx #0
        beq @pg
        inc a
@pg:    clc
        adc #7
        lsr a
        lsr a
        lsr a
        sta PGTRK
        jsr PRINT
        .byte "RENUMBERED; VARIABLES CLEARED",$0D,$0A,0
        rts

; LINE NUMBER NUM -> ITS NEW NUMBER.  NOT IN THE PROGRAM: LEFT AS IT IS,
; WITH A WARNING
NEWNUM: lda TXTTAB
        sta R
        lda TXTTAB+1
        sta R+1
        lda NSTART
        sta NUM2
        lda NSTART+1
        sta NUM2+1
@l:     ldy #1
        lda (R),y
        beq @nf
        ldy #2
        lda (R),y
        cmp NUM
        bne @nx
        iny
        lda (R),y
        cmp NUM+1
        bne @nx
        lda NUM2
        sta NUM
        lda NUM2+1
        sta NUM+1
        sec
        rts
@nx:    clc
        lda NUM2
        adc NSTEP
        sta NUM2
        lda NUM2+1
        adc NSTEP+1
        sta NUM2+1
        lda (R)
        tax
        ldy #1
        lda (R),y
        sta R+1
        stx R
        bra @l
@nf:    jsr PRINT
        .byte "NO LINE ",0
        lda NUM+1
        pha
        lda NUM
        pha
        jsr PRNUM
        jsr PRINT
        .byte " (IN LINE ",0
        lda OLDN
        sta NUM
        lda OLDN+1
        sta NUM+1
        jsr PRNUM
        jsr PRINT
        .byte ")",$0D,$0A,0
        pla
        sta NUM
        pla
        sta NUM+1
        clc
        rts

; NLINES = THE NUMBER OF LINES
COUNT:  stz NLINES
        stz NLINES+1
        lda TXTTAB
        sta R
        lda TXTTAB+1
        sta R+1
@l:     ldy #1
        lda (R),y
        beq @x
        inc NLINES
        bne @n
        inc NLINES+1
@n:     lda (R)
        tax
        lda (R),y
        sta R+1
        stx R
        bra @l
@x:     rts

INCP:   inc P
        bne @x
        inc P+1
@x:     rts
; STORE A AT Q AND MOVE ON (KEEPS A, X)
PUTQ:   sta (Q)
        inc Q
        bne @x
        inc Q+1
@x:     rts
; C=1 IF THE NEW PROGRAM IS NEAR THE TOP OF MEMORY
ROOMCK: lda Q+1
        clc
        adc #1
        cmp MEMSIZ+1
        rts
NOROOM: jsr PRINT
        .byte "NO ROOM TO RENUMBER",$0D,$0A,0
        rts
BADNUM: jsr PRINT
        .byte "LINE NUMBERS WOULD PASS 63999",$0D,$0A,0
        rts
; C=0 IF BASIC'S PROGRAM IS THERE (C=1 AND A MESSAGE IF NOT)
PGMCHK: lda TXTTAB+1
        cmp #$3A
        bne @no
        lda TXTTAB
        cmp #$7F
        bne @no
        clc
        rts
@no:    jsr PRINT
        .byte "ONLY FROM BASIC (!NUM)",$0D,$0A,0
        sec
        rts

;=====================================================================
; !AUTO [START[,STEP]]
;=====================================================================
CAUTO:  lda #10
        sta NUM
        stz NUM+1
        jsr GETNUM
        lda NUM
        sta ANUM
        lda NUM+1
        sta ANUM+1
        lda #10
        sta NUM
        stz NUM+1
        jsr GETNUM
        lda NUM
        sta ASTEP
        lda NUM+1
        sta ASTEP+1
        lda INTAB               ; HOOK THE ACIA INPUT (ONCE)
        cmp #<(AUTOIN-1)
        bne @h
        lda INTAB+1
        cmp #>(AUTOIN-1)
        beq @set
@h:     lda INTAB
        sta OLDIN
        lda INTAB+1
        sta OLDIN+1
        lda #<(AUTOIN-1)
        sta INTAB
        lda #>(AUTOIN-1)
        sta INTAB+1
@set:   lda #1
        sta APEND
        stz AMODE
        stz AQN
        stz AOUR
        rts

; THE ACIA INPUT ROUTINE WHILE AUTO IS ON.  IT IS CALLED AS ACIN IS,
; WITH BASIC'S ZERO PAGE IN USE, SO ONLY ABSOLUTE ADDRESSES HERE, AND
; X AND Y ARE KEPT
AUTOIN: phx
        phy
@again: lda AQN                 ; DIGITS STILL TO GIVE?
        beq @k
        ldx AQP
        lda AQ,x
        inc AQP
        dec AQN
        bra @ret
@k:     lda APEND
        beq @key
        jsr DIRECT              ; BASIC'S OWN LINE INPUT, NOT INPUT?
        bcc @key
        stz APEND
        jsr AMAKE               ; "NNNN " INTO AQ
        lda #1
        sta AMODE
        sta AOUR
        bra @again
@key:   jsr ACIN
        and #$7F
        ldx AMODE
        beq @ret0
        stz AMODE               ; THE FIRST KEY ON A NUMBERED LINE
        cmp #$0D
        beq @stop
        cmp #$1B
        beq @stop
        bra @ret
@ret0:  cmp #$0D                ; THE END OF ONE OF OUR LINES:
        bne @ret                ; NEXT NUMBER NEXT TIME
        ldx AOUR
        beq @ret
        stz AOUR
        pha
        clc
        lda ANUM
        adc ASTEP
        sta ANUM
        lda ANUM+1
        adc ASTEP+1
        sta ANUM+1
        bcs @off
        cmp #>64000
        bcs @off
        lda #1
        sta APEND
        pla
        bra @ret
@off:   jsr AOFF
        pla
        bra @ret
@stop:  jsr AOFF                ; RETURN ON AN EMPTY NUMBERED LINE:
        lda #'@'                ; @ THROWS THE LINE AWAY. AUTO IS OFF
@ret:   sta CHRSAV
        ply
        plx
        rts
AOFF:   pha
        lda OLDIN
        sta INTAB
        lda OLDIN+1
        sta INTAB+1
        stz APEND
        stz AMODE
        stz AQN
        stz AOUR
        pla
        rts
; C=1 IF THIS INPUT IS FOR BASIC'S DIRECT MODE: THEN THE RETURN ADDRESS
; INTO ITS MAIN LOOP ($047F) IS AT THIS PLACE ON THE STACK
DIRECT: tsx
        lda $0111,x
        cmp #$7F
        bne @no
        lda $0112,x
        cmp #$04
        bne @no
        sec
        rts
@no:    clc
        rts
; THE DIGITS OF ANUM AND A SPACE INTO AQ (WITHOUT TOUCHING ZERO PAGE)
AMAKE:  lda ANUM
        sta AT
        lda ANUM+1
        sta AT+1
        stz AQN
        stz AQP
        ldx #4
        stz DFLAG
@p:     ldy #0
@s:     lda AT
        sec
        sbc P10L,x
        pha
        lda AT+1
        sbc P10H,x
        bcc @d
        sta AT+1
        pla
        sta AT
        iny
        bra @s
@d:     pla
        tya
        bne @sh
        cpx #0
        beq @sh
        bit DFLAG
        bpl @nx
@sh:    dec DFLAG
        ora #'0'
        phx
        ldx AQN
        sta AQ,x
        inc AQN
        plx
@nx:    dex
        bpl @p
        lda #' '
        ldx AQN
        sta AQ,x
        inc AQN
        rts

;=====================================================================
; !VARS - VARIABLES WITH THEIR VALUES, THEN THE ARRAYS
;=====================================================================
CVARS:  jsr PGMCHK
        bcc @ok
        rts
@ok:    lda VARTAB
        sta P
        lda VARTAB+1
        sta P+1
        stz CNT
@v:     lda P                   ; UP TO ARYTAB
        cmp ARYTAB
        lda P+1
        sbc ARYTAB+1
        bcc @v1
        jmp @arr
@v1:    jsr STOPCK
        bcc @v2
        rts
@v2:    lda (P)
        bmi @next               ; FN DEFINITIONS: NOT SHOWN
        inc CNT
        jsr PRNAME              ; NAME, $ AND " = "
        ldy #1
        lda (P),y
        bmi @str
        jsr PRVAL               ; THE NUMBER AT P+2
        bra @eol
@str:   lda #'"'
        jsr OUTCH
        ldy #3
        lda (P),y
        sta R
        iny
        lda (P),y
        sta R+1
        ldy #2
        lda (P),y
        tax
        ldy #0
@sc:    cpx #0
        beq @sq
        lda (R),y
        jsr OUTCH
        iny
        dex
        bra @sc
@sq:    lda #'"'
        jsr OUTCH
@eol:   jsr CRLF
@next:  lda P
        clc
        adc #7
        sta P
        bcc @v
        inc P+1
        bra @v
@arr:   lda CNT
        bne @a0
        jsr PRINT
        .byte "NO VARIABLES",$0D,$0A,0
@a0:    lda ARYTAB              ; ARRAYS: NAME(SIZES)
        sta P
        lda ARYTAB+1
        sta P+1
@a:     lda P
        cmp STREND
        lda P+1
        sbc STREND+1
        bcc @a1
        rts
@a1:    jsr STOPCK
        bcc @a2
        rts
@a2:    jsr PRNAM2              ; NAME AND $ ONLY
        lda #'('
        jsr OUTCH
        ldy #4                  ; NUMBER OF DIMENSIONS
        lda (P),y
        sta CNT
        asl a                   ; THEY ARE KEPT LAST FIRST: Y = THE
        clc                     ; FIRST ONE'S LOW BYTE, AT 4+2*N
        adc #4
        tay
@dm:    lda (P),y               ; EACH SIZE (HIGH FIRST), LESS 1
        sta NUM
        dey
        lda (P),y
        sta NUM+1
        dey
        dey
        phy
        lda NUM
        bne @dd
        dec NUM+1
@dd:    dec NUM
        jsr PRNUM
        ply
        dec CNT
        beq @dz
        lda #','
        jsr OUTCH
        iny
        bra @dm
@dz:    jsr PRINT
        .byte ")",$0D,$0A,0
        ldy #2                  ; ON BY ITS SIZE
        lda (P),y
        clc
        adc P
        tax
        iny
        lda (P),y
        adc P+1
        sta P+1
        stx P
        bra @a
; NAME AT P ("A", "AB", "A$") THEN " = "
PRNAME: jsr PRNAM2
        jsr PRINT
        .byte " = ",0
        rts
PRNAM2: lda (P)
        and #$7F
        jsr OUTCH
        ldy #1
        lda (P),y
        and #$7F
        beq @s
        jsr OUTCH
@s:     lda (P),y
        bpl @x
        lda #'$'
        jsr OUTCH
@x:     rts
; THE 5-BYTE NUMBER AT P+2, PRINTED BY BASIC'S OWN FOUT.  BASIC'S ZERO
; PAGE GOES IN FOR THE CALL, THEN OURS COMES BACK
PRVAL:  lda P
        clc
        adc #2
        sta VPTR
        lda P+1
        adc #0
        sta VPTR+1
        ldx #0
@sw:    lda $00,x               ; OURS OUT, BASIC'S IN
        sta ZD,x
        lda ZPSAVE,x
        sta $00,x
        inx
        bne @sw
        lda VPTR
        ldy VPTR+1
        jsr MOVFM
        jsr FOUT
        ldx #0
@cp:    lda FBUFFR,x            ; THE TEXT, BEFORE ANYTHING ELSE USES $0100
        sta VTXT,x
        beq @b
        inx
        cpx #20
        bne @cp
@b:     ldx #0
@sb:    lda ZD,x                ; OUR ZERO PAGE BACK
        sta $00,x
        inx
        bne @sb
        ldx #0
        lda VTXT                ; (NO LEADING SPACE)
        cmp #' '
        bne @pr
        inx
@pr:    lda VTXT,x
        beq @x
        jsr OUTCH
        inx
        bra @pr
@x:     rts

;=====================================================================
; !XREF - EACH VARIABLE, AND THE LINES THAT USE IT
;=====================================================================
; A NAME IS 3 BYTES: 2 LETTERS (THE 2ND 0 IF ONE), AND ITS KIND:
; 0 NUMBER  1 STRING  2 NUMBER ARRAY  3 STRING ARRAY  4 FN
MAXN    = 160
CXREF:  jsr PGMCHK
        bcc @ok
        rts
@ok:    stz NN                  ; PASS 1: COLLECT THE NAMES
        lda #<ADDNAM
        sta ACTION
        lda #>ADDNAM
        sta ACTION+1
        jsr SCANPG
        lda NN
        bne @p2
        jsr PRINT
        .byte "NO VARIABLES",$0D,$0A,0
        rts
@p2:    stz CUR                 ; PASS 2: FOR EACH NAME, ITS LINES
@nm:    lda CUR
        cmp NN
        bne @n1
        rts
@n1:    jsr STOPCK
        bcc @n2
        rts
@n2:    jsr SETWANT             ; WANT = NAME NUMBER CUR
        jsr PRWANT              ; NAME, PADDED TO 6
        lda #8
        sta COL
        lda #$FF                ; NO LINE PRINTED YET
        sta LASTL
        sta LASTL+1
        lda #<HITNAM
        sta ACTION
        lda #>HITNAM
        sta ACTION+1
        jsr SCANPG
        jsr CRLF
        inc CUR
        bra @nm

; SCAN THE PROGRAM, CALLING (ACTION) FOR EACH NAME FOUND, WITH THE NAME
; IN FN1/FN2/FK AND THE LINE NUMBER IN LNUM
SCANPG: lda TXTTAB
        sta P
        lda TXTTAB+1
        sta P+1
@line:  ldy #1
        lda (P),y
        bne @l1
        rts
@l1:    lda (P)
        sta NXT
        lda (P),y
        sta NXT+1
        ldy #2
        lda (P),y
        sta LNUM
        iny
        lda (P),y
        sta LNUM+1
        lda P
        clc
        adc #4
        sta P
        bcc @b
        inc P+1
@b:     stz INQ
        stz PREV
@ch:    lda (P)
        bne @c1
        lda NXT                 ; NEXT LINE
        sta P
        lda NXT+1
        sta P+1
        bra @line
@c1:    jsr INCP
        ldx INQ
        beq @c2
        cmp #'"'
        beq :+
        jmp @pv
:
        stz INQ
        jmp @pv
@c2:    cmp #'"'
        bne @c3
        inc INQ
        jmp @pv
@c3:    cmp #T_REM
        bne @c4
@rem:   lda (P)                 ; REM: SKIP THE REST OF THE LINE
        beq @ch
        jsr INCP
        bra @rem
@c4:    cmp #T_DATA
        bne @c5
@dat:   lda (P)                 ; DATA: SKIP TO A : OUTSIDE QUOTES
        beq @ch
        jsr INCP
        cmp #'"'
        bne @d1
        lda INQ
        eor #1
        sta INQ
        bra @dat
@d1:    ldx INQ
        bne @dat
        cmp #':'
        bne @dat
        bra @pv
@c5:    cmp #'A'
        bcc @pv
        cmp #'Z'+1
        bcs @pv
        ldx PREV                ; AFTER A DIGIT OR ., E IS AN EXPONENT
        cpx #'.'
        beq @pv
        cpx #'0'
        bcc @nam
        cpx #'9'+1
        bcs @nam
        bra @pv
@nam:   sta FN1                 ; A NAME: LETTER, THEN LETTERS/DIGITS
        stz FN2
        stz FK
        lda PREV
        cmp #T_FN
        bne @n0
        lda #4
        sta FK
@n0:    lda (P)
        cmp #'0'
        bcc @n2
        cmp #'9'+1
        bcc @n1
        cmp #'A'
        bcc @n2
        cmp #'Z'+1
        bcs @n2
@n1:    ldx FN2                 ; ONLY THE FIRST TWO COUNT
        bne @n1b
        sta FN2
@n1b:   jsr INCP
        bra @n0
@n2:    ldx FK
        bne @call
        cmp #'$'
        bne @n3
        inc FK
        jsr INCP
        lda (P)
@n3:    cmp #'('
        bne @call
        inc FK
        inc FK
@call:  jsr DOACT
        lda #'A'                ; (SO A FOLLOWING E ISN'T AN EXPONENT)
@pv:    sta PREV
        jmp @ch
DOACT:  jmp (ACTION)

; PASS 1: ADD FN1/FN2/FK TO THE SORTED TABLE IF IT ISN'T THERE
ADDNAM: ldy #0
@l:     cpy NN
        beq @ins
        jsr CMPNAM              ; C=0 BEFORE IT, Z=1 THE SAME
        beq @x
        bcc @ins
        iny
        bra @l
@ins:   lda NN
        cmp #MAXN
        bcs @x                  ; FULL: LEFT OUT
        sty INSY
        ldx NN                  ; MOVE THE REST UP ONE
@mv:    cpx INSY
        beq @put
        lda NA-1,x
        sta NA,x
        lda NB-1,x
        sta NB,x
        lda NK-1,x
        sta NK,x
        dex
        bra @mv
@put:   lda FN1
        sta NA,x
        lda FN2
        sta NB,x
        lda FK
        sta NK,x
        inc NN
@x:     rts

; C=0 IF FN1/FN2/FK SORTS BEFORE NAME Y;  Z=1 IF THE SAME
CMPNAM: lda FN1
        cmp NA,y
        bne @r
        lda FN2
        cmp NB,y
        bne @r
        lda FK
        cmp NK,y
@r:     rts

; PASS 2: IS IT THE NAME WE WANT?  THEN PRINT THE LINE (ONCE)
HITNAM: lda FN1
        cmp W1
        bne @x
        lda FN2
        cmp W2
        bne @x
        lda FK
        cmp WK
        bne @x
        lda LNUM
        cmp LASTL
        bne @new
        lda LNUM+1
        cmp LASTL+1
        beq @x
@new:   lda LNUM
        sta LASTL
        sta NUM
        lda LNUM+1
        sta LASTL+1
        sta NUM+1
        lda COL                 ; ROOM ON THIS LINE?  (64 COLUMNS)
        cmp #58
        bcc @pr
        jsr CRLF
        ldx #8
@ind:   jsr SPACE
        dex
        bne @ind
        lda #8
        sta COL
@pr:    jsr PRNUM
        jsr SPACE
        lda COL
        sec
        adc DLEN
        sta COL
@x:     rts
SETWANT:
        ldx CUR
        lda NA,x
        sta W1
        lda NB,x
        sta W2
        lda NK,x
        sta WK
        rts
; THE NAME AS WRITTEN: A  AB  A$  A()  A$()  FNA, PADDED TO 8 COLUMNS
PRWANT: ldy #8
        lda WK
        cmp #4
        bne @a
        lda #'F'
        jsr OUTCH
        lda #'N'
        jsr OUTCH
        dey
        dey
@a:     lda W1
        jsr OUTCH
        dey
        lda W2
        beq @b
        jsr OUTCH
        dey
@b:     lda WK
        cmp #4
        beq @pad
        and #1
        beq @c
        lda #'$'
        jsr OUTCH
        dey
@c:     lda WK
        and #2
        beq @pad
        lda #'('
        jsr OUTCH
        lda #')'
        jsr OUTCH
        dey
        dey
@pad:   jsr SPACE
        dey
        bne @pad
        rts

;=====================================================================
; DATA
;=====================================================================
CPOS:   .res 1
MX:     .res 1
DLEN:   .res 1
DFLAG:  .res 1
DBUF:   .res 6
QUIET:  .byte 0
NSTART: .res 2
NSTEP:  .res 2
NLINES: .res 2
NEWP:   .res 2
CURN:   .res 2
OLDN:   .res 2
LEN:    .res 1
INQ:    .res 1
CNT:    .res 1
VPTR:   .res 2
VTXT:   .res 21
ANUM:   .res 2
ASTEP:  .res 2
APEND:  .byte 0
AMODE:  .byte 0
AQ:     .res 7
AQN:    .byte 0
AQP:    .byte 0
AOUR:   .byte 0
AT:     .res 2
OLDIN:  .res 2
NN:     .res 1
CUR:    .res 1
ACTION: .res 2
NXT:    .res 2
LNUM:   .res 2
PREV:   .res 1
FN1:    .res 1
FN2:    .res 1
FK:     .res 1
W1:     .res 1
W2:     .res 1
WK:     .res 1
LASTL:  .res 2
COL:    .res 1
INSY:   .res 1
;=====================================================================
; !TRACE [ON|STEP|OFF] - EACH LINE'S NUMBER, [10], AS IT STARTS
;=====================================================================
; BASIC'S CHRGET ENDS WITH JMP $17BE (AT $CD IN ITS ZERO PAGE).  WHILE
; TRACING THAT JMP COMES HERE FIRST.  A LINE IS STARTING WHEN THE TWO
; BYTES BEFORE THE TEXT POINTER ARE THE LINE NUMBER (CURLIN)
BCURLN  = $86                   ; (BASIC'S ZERO PAGE, IN USE THEN)
BTXTP   = $C7
BCHRJ   = $CE                   ; THE ADDRESS IN CHRGET'S JMP
CHRGOT2 = $17BE
CTRACE: jsr PEEKC               ; ON, STEP OR OFF (ON IF NOTHING)
        and #$DF                ; (SMALL LETTERS TOO)
        cmp #'S'
        beq @st
        cmp #'O'
        bne @on
        iny
        lda (INBUF),y
        and #$DF
        cmp #'F'
        beq @off
@on:    ldx #0
        bra @set
@st:    ldx #$80
@set:   stx TSTEP
        stz TLAST
        stz TLAST+1
        lda #<TRHOOK
        sta ZPSAVE+BCHRJ
        lda #>TRHOOK
        sta ZPSAVE+BCHRJ+1
        rts
@off:   lda #<CHRGOT2
        sta ZPSAVE+BCHRJ
        lda #>CHRGOT2
        sta ZPSAVE+BCHRJ+1
        rts
TRHOOK: pha
        lda BCURLN+1            ; DIRECT MODE ($FFxx): NOTHING
        cmp #$FF
        beq @out
        lda BTXTP               ; THE TWO BYTES BEFORE (TXTPTR)
        sec
        sbc #2
        sta @rd+1
        lda BTXTP+1
        sbc #0
        sta @rd+2
        phx
        ldx #0
@rd:    lda $FFFF,x             ; (ADDRESS FILLED IN ABOVE)
        cmp BCURLN,x
        bne @not
        inx
        cpx #2
        bne @rd
        lda BTXTP               ; A LINE START: SHOWN ALREADY?
        cmp TLAST
        bne @show
        lda BTXTP+1
        cmp TLAST+1
        beq @x
@show:  lda BTXTP
        sta TLAST
        lda BTXTP+1
        sta TLAST+1
        phy
        lda #'['
        jsr OUTCH
        lda BCURLN              ; (TRDEC KEEPS ZERO PAGE ALONE)
        sta AT
        lda BCURLN+1
        sta AT+1
        jsr TRDEC
        lda #']'
        jsr OUTCH
        ply
        bit TSTEP               ; STEP: WAIT FOR A KEY.  ESC: TRACE OFF
        bpl @x
@k:     lda ACIAS
        lsr a
        bcc @k
        lda ACIAD
        and #$7F
        cmp #$1B
        bne @x
        lda #<CHRGOT2
        sta BCHRJ
        lda #>CHRGOT2
        sta BCHRJ+1
        bra @x
@not:   stz TLAST               ; NOT A LINE START: A LOOP BACK TO THIS
        stz TLAST+1             ; LINE WILL SHOW AGAIN
@x:     plx
@out:   pla
        jmp CHRGOT2
; AT IN DECIMAL, NO ZERO PAGE USED (THE DIGITS OF AMAKE, PRINTED)
TRDEC:  lda AT
        sta ANUM2
        lda AT+1
        sta ANUM2+1
        lda ANUM                ; (AMAKE WORKS ON ANUM)
        pha
        lda ANUM+1
        pha
        lda ANUM2
        sta ANUM
        lda ANUM2+1
        sta ANUM+1
        jsr AMAKE
        pla
        sta ANUM+1
        pla
        sta ANUM
        ldx #0
@p:     lda AQ,x
        cmp #' '
        beq @r
        jsr OUTCH
        inx
        bra @p
@r:     stz AQN
        rts
;=====================================================================
; !PEN N, !PAPER N, !NORMAL (NOT !INK: "IN" IS THE DOS INIT COMMAND) - COLOURS ON THE VGA SCREEN AND TERA TERM
; (ANSI CODES: ESC [ ... m)
;=====================================================================
CPEN:   jsr CNUM16              ; 0-15
        cmp #16
        bcs BADN
        jsr CSI
        lda NUM
        cmp #8
        bcc @n
        jsr PRINT
        .byte "1;3",0           ; 8-15: BRIGHT
        lda NUM
        sec
        sbc #8
        bra CDIG
@n:     jsr PRINT
        .byte "22;3",0          ; 0-7: NOT BRIGHT
        lda NUM
        bra CDIG
CPAPER: jsr CNUM16              ; 0-7
        cmp #8
        bcs BADN
        jsr CSI
        lda #'4'
        jsr OUTCH
        lda NUM
        bra CDIG
CNORM:  jsr CSI
        lda #0
CDIG:   ora #'0'                ; THE LAST DIGIT, THEN m
        jsr OUTCH
        lda #'m'
        jmp OUTCH
CSI:    lda #$1B
        jsr OUTCH
        lda #'['
        jmp OUTCH
; THE NUMBER AFTER THE COMMAND INTO A (ERR #8 IF NONE OR OVER 255)
CNUM16: jsr GETNUM
        bcc BADN
        lda NUM+1
        bne BADN
        lda NUM
        rts
BADN:   lda #8
        jmp ERROR

TSTEP:  .byte 0
TLAST:  .res 2
ANUM2:  .res 2

ENDCODE:
        .assert * <= $BE00, error, "CODE PAST $BDFF (MS B000 BDFF SAVES IT)"
NA:     .res MAXN               ; THE NAME TABLE: 1ST LETTERS,
NB:     .res MAXN               ; 2ND LETTERS,
NK:     .res MAXN               ; KINDS
        .assert * <= $BFF0, error, "TOO BIG"
        .assert NA + 256 <= $BFF0, error, "NO ROOM FOR ZD"
ZD      = NA                    ; OUR ZERO PAGE WHILE BASIC'S IS IN
                                ; (SHARES THE NAME TABLE: !VARS ONLY)
        .res $BFF0-*
HOOK:   .res 7                  ; "BT65", JMP DISPAT
