;=====================================================================
; ADVP.S - PLAYING THE GAME
;=====================================================================
        .zeropage
OPP:    .res 2              ; THE RULE CODE BEING RUN
        .bss
VSTART: .res 2              ; THE GAME'S OWN WORDS
VEND:   .res 2
CP:     .res 1              ; WHERE WE ARE IN THE TYPED LINE
VERB:   .res 1              ; THE COMMAND: VERB, OBJECTS, PREPOSITION
N1:     .res 1
N2:     .res 1
PREP:   .res 1
NW1:    .res 32             ; THE WORDS FOR THE OBJECTS
NWL:    .res 1
NW2:    .res 32
NWL2:   .res 1
BEST:   .res 1
BRANK:  .res 1
ACTED:  .res 1
CONT:   .res 1
OVER:   .res 1              ; 1 DIED, 2 WON
FULL:   .res 1
OBJN:   .res 1
CNT:    .res 1
PLAYSP: .res 1
        .code

;---------------------------------------------------------------------
; TABLES AND THE STATE
;---------------------------------------------------------------------
; GP = THE RECORD OF ROOM A (1..)
ROOMP:  dec a
        sta GP              ; A*18 = A*16 + A*2
        stz GP+1
        asl GP
        rol GP+1
        lda GP
        ldx GP+1
        asl GP
        rol GP+1
        asl GP
        rol GP+1
        asl GP
        rol GP+1
        clc
        adc GP
        sta GP
        txa
        adc GP+1
        sta GP+1
        clc
        lda GP
        adc G_ROOMS
        sta GP
        lda GP+1
        adc G_ROOMS+1
        sta GP+1
        rts
; GP = THE RECORD OF OBJECT A (1..)
OBJP:   dec a
        sta GP              ; A*12 = A*8 + A*4
        stz GP+1
        asl GP
        rol GP+1
        asl GP
        rol GP+1
        lda GP
        ldx GP+1
        asl GP
        rol GP+1
        clc
        adc GP
        sta GP
        txa
        adc GP+1
        sta GP+1
        clc
        lda GP
        adc G_OBJS
        sta GP
        lda GP+1
        adc G_OBJS+1
        sta GP+1
        rts
; THE PARTS OF THE STATE AT A/Y (AND ITS SIZE -> G_SSIZE)
SETPTRS: sta TMP
        sty TMP+1
        clc
        adc #S_OBJ
        sta ZLOC
        tya
        adc #0
        sta ZLOC+1
        lda G_NOBJ
        ldx #ZLOC
        ldy #ZOST
        jsr @add
        lda G_NOBJ
        ldx #ZOST
        ldy #ZVIS
        jsr @add
        lda G_NROOM
        lsr a
        lsr a
        lsr a
        inc a
        ldx #ZVIS
        ldy #ZFLG
        jsr @add
        lda G_NFLAG
        ldx #ZFLG
        ldy #ZCNT
        jsr @add
        lda G_NCNT          ; SIZE = ZCNT + 2*NCNT - BASE
        asl a
        php
        clc
        adc ZCNT
        sta G_SSIZE
        lda ZCNT+1
        adc #0
        plp
        adc #0
        sta G_SSIZE+1
        sec
        lda G_SSIZE
        sbc TMP
        sta G_SSIZE
        lda G_SSIZE+1
        sbc TMP+1
        sta G_SSIZE+1
        rts
@add:   clc                 ; (Y) = (X) + A
        adc 0,x
        sta 0,y
        lda 1,x
        adc #0
        sta 1,y
        rts
; Y = WHERE COUNTER A IS (FROM ZCNT)
CNTPTR: dec a
        asl a
        tay
        rts
; THE LOCATION OF OBJECT A -> A (Y = A-1)
OLOC:   dec a
        tay
        lda (ZLOC),y
        rts
; THE ROOM THE PLAYER IS IN
ROOM:   lda STATE+S_ROOM
        rts
; IS OBJECT A HERE (CARRIED OR IN THE ROOM)?  Z=1 IF SO
ISHERE: jsr OLOC
        cmp #L_CARR
        beq @r
        cmp STATE+S_ROOM
@r:     rts

; CAN THE PLAYER SEE?  C=1 IF SO
CANSEE: lda STATE+S_ROOM
        jsr ROOMP
        ldy #16
        lda (GP),y
        and #1
        beq @yes
        ldx G_NOBJ          ; DARK: IS A LIT LIGHT HERE?
        beq @no
@l:     txa
        jsr ISHERE
        bne @n
        lda (ZOST),y
        and #1
        beq @n
        txa
        phx
        jsr OBJP
        plx
        ldy #6
        lda (GP),y
        and #OF_LIGHT
        bne @yes
@n:     dex
        bne @l
@no:    clc
        rts
@yes:   sec
        rts

; THE SCORE (WITH THE TREASURES IN THEIR ROOM) -> TMP
SCORE:  lda STATE+S_SCORE
        sta TMP
        lda STATE+S_SCORE+1
        sta TMP+1
        lda G_TREAS
        beq @r
        ldx G_NOBJ
        beq @r
@l:     txa
        jsr OLOC
        cmp G_TREAS
        bne @n
        txa
        phx
        jsr OBJP
        plx
        ldy #7
        lda (GP),y
        clc
        adc TMP
        sta TMP
        bcc @n
        inc TMP+1
@n:     dex
        bne @l
@r:     rts

;---------------------------------------------------------------------
; PLAYING
;---------------------------------------------------------------------
PLAY:   lda G_VOCAB
        sta VSTART
        lda G_VOCAB+1
        sta VSTART+1
        lda G_END
        sta VEND
        lda G_END+1
        sta VEND+1
        lda #<STATE
        ldy #>STATE
        jsr SETPTRS
RESTART: lda G_INIT         ; THE STATE AT THE START
        sta GP
        lda G_INIT+1
        sta GP+1
        lda #<STATE
        sta GP2
        lda #>STATE
        sta GP2+1
        ldx G_SSIZE+1
        ldy #0
@c:     cpx #0
        bne @c1
        cpy G_SSIZE
        beq @c2
@c1:    lda (GP),y
        sta (GP2),y
        iny
        bne @c
        inc GP+1
        inc GP2+1
        dex
        bra @c
@c2:    stz OVER
        ldx #0              ; CLEAR THE SCREEN (VT100: ESC[H ESC[2J)
@cl:    lda CLS,x
        beq @cl2
        jsr OUTC
        inx
        bra @cl
@cl2:   stz COL
        lda G_TITLE
        ldy G_TITLE+1
        jsr PRAY
        jsr PARA
        lda G_INTRO
        ldy G_INTRO+1
        sta TP
        sty TP+1
        ora TP+1
        beq @ni
        jsr PRTXT
        jsr PARA
@ni:    lda #1
        jsr DESCRIBE
; ---- EACH COMMAND -----------------------------------------------------------
PLOOP:  tsx
        stx PLAYSP
        lda #<PLOOP
        ldy #>PLOOP
        jsr ONTRAP
        jsr NEWL
        jsr CRLF
        lda #'>'
        jsr OUTC
        lda #' '
        jsr OUTC
        jsr GETLINE
        stz CP
@seg:   jsr PARSE           ; ONE COMMAND OF THE LINE
        bcs PLOOP           ; (NOTHING, OR NOT UNDERSTOOD)
        jsr DOCMDX
        lda OVER
        bne GAMEOVER
        ldx CP              ; MORE ON THE LINE?
        lda LBUF,x
        bne @seg
        bra PLOOP

GAMEOVER: jsr NEWL
        jsr CRLF
        lda OVER
        cmp #2
        beq @won
        jsr PRS
        .byte "*** YOU HAVE DIED ***",CR,0
        bra @s
@won:   jsr PRS
        .byte "*** YOU HAVE WON ***",CR,0
@s:     jsr SAYSCORE
        jsr PRS
        .byte CR,"Would you like to play again (Y/N)? ",0
        jsr YESNO
        bne @m
        jmp RESTART
@m:     jsr NOTRAP
        jmp MENU
; Y OR N -> Z=1 FOR Y
YESNO:  jsr WFLUSH
        jsr GETKEYU
        cmp #'Y'
        beq @y
        cmp #'N'
        bne YESNO
        jsr OUTC
        jsr CRLF
        stz COL
        lda #1
        rts
@y:     jsr OUTC
        jsr CRLF
        stz COL
        lda #0
        rts

CLS:    .byte $1B,"[H",$1B,"[2J",0

; ---- ONE COMMAND: THE RULES, THEN WHAT IS BUILT IN, THEN THE TURN -----------
DOCMDX: stz CONT
        lda G_RULES
        sta RP
        lda G_RULES+1
        sta RP+1
@r:     lda RP+1            ; THE FIRST RULE FOR THIS COMMAND THAT FITS
        beq @bi
        ldy #2
        lda (RP),y
        cmp VERB
        bne @next
        ldy #3
        lda (RP),y
        ldx #0
        jsr RMATCH
        bne @next
        ldy #4
        lda (RP),y
        beq @o2
        cmp PREP
        bne @next
@o2:    ldy #5
        lda (RP),y
        ldx #1
        jsr RMATCH
        bne @next
@run:   jsr RUNRULE
        bcc @next           ; ITS CONDITIONS FAILED
        lda OVER
        bne @turn
        lda CONT
        beq @turn
        bra @bi
@next:  ldy #1
        lda (RP),y
        tax
        lda (RP)
        sta RP
        stx RP+1
        bra @r
@bi:    jsr BUILTIN
@turn:  lda OVER
        bne @x
        inc STATE+S_TURNS   ; THE TURN: TIME PASSES
        bne @t
        inc STATE+S_TURNS+1
@t:     jsr WANDER
        lda G_RULES         ; EVERY RULES
        sta RP
        lda G_RULES+1
        sta RP+1
@e:     lda RP+1
        beq @x
        ldy #2
        lda (RP),y
        bne @en
        jsr RUNRULE
        lda OVER
        bne @x
@en:    ldy #1
        lda (RP),y
        tax
        lda (RP)
        sta RP
        stx RP+1
        bra @e
@x:     rts

;---------------------------------------------------------------------
; RUN THE RULE AT RP.  C=0 IF ITS CONDITIONS FAILED BEFORE ANY ACTION.
;---------------------------------------------------------------------
RUNRULE: clc
        lda RP
        adc #6
        sta OPP
        lda RP+1
        adc #0
        sta OPP+1
        stz ACTED
@op:    jsr GETOP
        cmp #0
        beq @done
        cmp #$80
        bcs @cond           ; (NOT + A CONDITION)
        cmp #16
        bcs @act
@cond:  pha                 ; A CONDITION (BIT 7 = NOT)
        and #$7F
        asl a
        tax
        lda CONDS-2,x
        sta GP2
        lda CONDS-1,x
        sta GP2+1
        jsr @jmp            ; -> C=1 TRUE
        pla
        bpl @nn
        rol a               ; (NOT: FLIP C)
        eor #1
        ror a
@nn:    bcs @op
        lda ACTED           ; FALSE
        bne @done
        clc
        rts
@act:   sec
        sbc #16
        asl a
        tax
        lda ACTS,x
        sta GP2
        lda ACTS+1,x
        sta GP2+1
        inc ACTED
        jsr @jmp
        lda OVER
        beq @op
@done:  sec
        rts
@jmp:   jmp (GP2)
GETOP:  lda (OPP)
        inc OPP
        bne @r
        inc OPP+1
@r:     rts
; A 16-BIT ARGUMENT -> TMP
GETOP2: jsr GETOP
        sta TMP
        jsr GETOP
        sta TMP+1
        rts

CONDS:  .word CN_AT,CN_HERE,CN_CARR,CN_ISAT,CN_FLAG,CN_EQ,CN_LT,CN_GT
        .word CN_CHNC,CN_LIT,CN_DARK,CN_NEAR,CN_VIS,CN_INRM,CN_DARK
ACTS:   .word AC_SAY,AC_SET,AC_CLR,AC_LET,AC_ADD,AC_SUB,AC_MOVE,AC_SWAP
        .word AC_GOTO,AC_LON,AC_LOFF,AC_SCORE,AC_LOOK,AC_DIE,AC_WIN,AC_CONT

; ---- CONDITIONS: C=1 TRUE ----------------------------------------------------
TRUEIFZ: beq YES            ; (Z=1 -> TRUE)
NO:     clc
        rts
YES:    sec
        rts
CN_AT:  jsr GETOP
        cmp STATE+S_ROOM
        bra TRUEIFZ
CN_HERE: jsr GETOP
        jsr ISHERE
        bra TRUEIFZ
CN_CARR: jsr GETOP
        jsr OLOC
        cmp #L_CARR
        bra TRUEIFZ
CN_INRM: jsr GETOP
        jsr OLOC
        cmp STATE+S_ROOM
        bra TRUEIFZ
CN_ISAT: jsr GETOP
        jsr OLOC
        sta TMP
        jsr GETOP
        cmp #L_HERE
        bne @1
        lda STATE+S_ROOM
@1:     cmp TMP
        bra TRUEIFZ
CN_FLAG: jsr GETOP
        tay
        dey
        lda (ZFLG),y
        beq NO
        bra YES
CN_LIT: jsr GETOP
        jsr OLOC
        lda (ZOST),y
        and #1
        beq NO
        bra YES
CN_DARK: jsr CANSEE
        bcs NO
        bra YES
CN_VIS: jsr GETOP
        jsr VISBIT
        and (ZVIS),y
        beq NO
        bra YES
CN_CHNC: jsr GETOP
        sta TMP
        jsr RND100
        cmp TMP
        bcc YES
        bra NO
; COUNTER = < > N:  TMP2 = THE COUNTER, TMP = N, THEN COMPARE
CNTCMP: jsr GETOP
        jsr CNTPTR
        lda (ZCNT),y
        sta TMP2
        iny
        lda (ZCNT),y
        sta TMP2+1
        jsr GETOP2
        lda TMP2+1
        cmp TMP+1
        bne @r
        lda TMP2
        cmp TMP
@r:     rts                 ; C, Z AS FOR COUNTER - N
CN_EQ:  jsr CNTCMP
        jmp TRUEIFZ
CN_LT:  jsr CNTCMP
        bcs :+
        jmp YES
:
        jmp NO
CN_GT:  jsr CNTCMP
        bne :+
        jmp NO
:
        bcc :+
        jmp YES
:
        jmp NO
; IS OBJECT N IN A ROOM NEXT TO THIS ONE?
CN_NEAR: jsr GETOP
        jsr OLOC
        cmp #L_CARR
        bne :+
        jmp NO
:
        cmp #0
        bne :+
        jmp NO
:
        sta TMP
        lda STATE+S_ROOM
        jsr ROOMP
        ldy #4
@l:     lda (GP),y
        cmp TMP
        bne :+
        jmp YES
:
        iny
        cpy #16
        bne @l
        jmp NO
; Y = THE BYTE, A = THE BIT OF ROOM A IN THE VISITED BITS
VISBIT: dec a
        pha
        lsr a
        lsr a
        lsr a
        tay
        pla
        and #7
        tax
        lda #1
@s:     dex
        bmi @r
        asl a
        bra @s
@r:     rts

; ---- ACTIONS ---------------------------------------------------------------
AC_SAY: lda OPP
        sta TP
        lda OPP+1
        sta TP+1
        jsr PRTXT           ; (TP STOPS AT THE 0)
        inc TP
        bne @1
        inc TP+1
@1:     lda TP
        sta OPP
        lda TP+1
        sta OPP+1
        jmp NEWL
AC_SET: lda #1
        bra SETF
AC_CLR: lda #0
SETF:   pha
        jsr GETOP
        tay
        dey
        pla
        sta (ZFLG),y
        rts
AC_LET: jsr CNTARG
        lda TMP
        sta (ZCNT),y
        iny
        lda TMP+1
        sta (ZCNT),y
        rts
AC_ADD: jsr CNTARG
        clc
        lda (ZCNT),y
        adc TMP
        sta (ZCNT),y
        iny
        lda (ZCNT),y
        adc TMP+1
        sta (ZCNT),y
        rts
AC_SUB: jsr CNTARG
        sec
        lda (ZCNT),y
        sbc TMP
        sta TMP2
        iny
        lda (ZCNT),y
        sbc TMP+1
        bcs @1
        lda #0              ; (NOT BELOW 0)
        sta TMP2
@1:     sta (ZCNT),y
        dey
        lda TMP2
        sta (ZCNT),y
        rts
CNTARG: jsr GETOP           ; Y = THE COUNTER, TMP = THE NUMBER
        pha
        jsr GETOP2
        pla
        jmp CNTPTR
AC_MOVE: jsr GETOP
        pha
        jsr GETOP
        cmp #L_HERE
        bne @1
        lda STATE+S_ROOM
@1:     ply
        dey
        sta (ZLOC),y
        rts
AC_SWAP: jsr GETOP
        dec a
        sta TMP
        jsr GETOP
        dec a
        sta TMP+1
        ldy TMP
        lda (ZLOC),y
        pha
        ldy TMP+1
        lda (ZLOC),y
        ldy TMP
        sta (ZLOC),y
        pla
        ldy TMP+1
        sta (ZLOC),y
        rts
AC_GOTO: jsr GETOP
        sta STATE+S_ROOM
        lda #0
        jmp DESCRIBE
AC_LON: lda #1
        bra LITSET
AC_LOFF: lda #0
LITSET: pha
        jsr GETOP
        dec a
        tay
        pla
        sta (ZOST),y
        rts
AC_SCORE: jsr GETOP2
        clc
        lda STATE+S_SCORE
        adc TMP
        sta STATE+S_SCORE
        lda STATE+S_SCORE+1
        adc TMP+1
        sta STATE+S_SCORE+1
        rts
AC_LOOK: lda #1
        jmp DESCRIBE
AC_DIE: lda #1
        sta OVER
        rts
AC_WIN: lda #2
        sta OVER
        rts
AC_CONT: lda #1
        sta CONT
        rts

;---------------------------------------------------------------------
; DESCRIBE THE ROOM.  A=1: IN FULL; A=0: THE SHORT NAME IF BEEN HERE
;---------------------------------------------------------------------
DESCRIBE: sta FULL
        jsr NEWL
        jsr CANSEE
        bcs @see
        jsr PRS
        .byte "It is too dark to see.",0
        jmp NEWL
@see:   lda STATE+S_ROOM
        jsr VISBIT
        sta TMP
        lda (ZVIS),y
        and TMP
        php
        lda (ZVIS),y        ; (BEEN HERE NOW)
        ora TMP
        sta (ZVIS),y
        lda STATE+S_ROOM
        jsr ROOMP
        plp
        beq @long           ; FIRST TIME
        lda FULL
        bne @long
        ldy #1              ; THE NAME, IF IT HAS ONE
        lda (GP),y
        beq @long
        tax
        lda (GP)
        tay
        txa
        jsr PRAYX
        bra @objs
@long:  ldy #3              ; THE DESCRIPTION (OR THE NAME)
        lda (GP),y
        bne @d
        ldy #1
        lda (GP),y
@d:     tax
        dey
        lda (GP),y
        tay
        txa
        jsr PRAYX
@objs:  jsr NEWL
        ldx #1              ; WHAT IS HERE
@o:     cpx G_NOBJ
        beq @o1
        bcs @r
@o1:    txa
        jsr OLOC
        cmp STATE+S_ROOM
        bne @on
        txa
        phx
        jsr OBJP
        plx
        ldy #6
        lda (GP),y
        and #OF_SCEN
        bne @on
        phx
        jsr OBJHERE
        plx
@on:    inx
        bne @o
@r:     rts
; (PRINT THE TEXT AT Y=LOW, A=HIGH)
PRAYX:  sta TP+1
        sty TP
        jmp PRTXT
; "THERE IS ... HERE" FOR THE OBJECT IN GP
OBJHERE: ldy #3
        lda (GP),y
        beq @n
        tax
        dey
        lda (GP),y
        tay
        txa
        jsr PRAYX
        jmp NEWL
@n:     jsr PRS
        .byte "There is ",0
        jsr PRNAME
        jsr PRS
        .byte " here.",0
        jmp NEWL
; THE NAME OF THE OBJECT IN GP
PRNAME: ldy #1
        lda (GP),y
        tax
        lda (GP)
        tay
        txa
        jmp PRAYX
PRNAMEC: lda #1             ; (WITH A CAPITAL)
        sta CAPNXT
        jsr PRNAME
        stz CAPNXT
        rts

;---------------------------------------------------------------------
; CHARACTERS THAT WANDER
;---------------------------------------------------------------------
WANDER: ldx G_NOBJ
        bne @l
        rts
@l:     stx OBJN
        txa
        jsr OBJP
        ldy #8
        lda (GP),y
        bne :+
        jmp @n
:
        sta TMP2
        lda OBJN
        jsr OLOC
        bne :+              ; NOWHERE
        jmp @n
:
        cmp #L_CARR
        bne :+
        jmp @n
:
        sta TMP2+1          ; ITS ROOM
        jsr RND100
        cmp TMP2
        bcc :+
        jmp @n
:
        lda TMP2+1          ; A WAY OUT, STARTING FROM A RANDOM ONE
        jsr ROOMP
        jsr RND
        and #$0F
        cmp #12
        bcc @d
        sbc #4
@d:     sta CNT
        ldx #12
@w:     lda CNT
        clc
        adc #4
        tay
        lda (GP),y
        bne @go
        inc CNT
        lda CNT
        cmp #12
        bcc @w1
        stz CNT
@w1:    dex
        bne @w
        bra @n
@go:    pha                 ; MOVE IT
        lda OBJN
        jsr OLOC
        pla
        sta (ZLOC),y
        sta TMP
        jsr CANSEE
        bcc @n
        lda OBJN
        jsr OBJP
        lda TMP2+1          ; LEFT THE PLAYER?
        cmp STATE+S_ROOM
        bne @arr
        jsr PRNAMEC
        jsr PRS
        .byte " leaves.",0
        jsr NEWL
        bra @n
@arr:   lda TMP             ; CAME TO THE PLAYER?
        cmp STATE+S_ROOM
        bne @n
        jsr PRNAMEC
        jsr PRS
        .byte " arrives.",0
        jsr NEWL
@n:     ldx OBJN
        dex
        beq :+
        jmp @l
:
        rts

;---------------------------------------------------------------------
; READING A COMMAND
;---------------------------------------------------------------------
; THE NEXT TYPED WORD -> WORD/WLEN.  "." IS A WORD OF ITS OWN.  C=1 AT
; THE END OF THE LINE
PNEXTW: stz WLEN
        ldx CP
@sk:    lda LBUF,x
        beq @none
        cmp #' '
        beq @s1
        cmp #','
        bne @w
@s1:    inx
        bra @sk
@w:     cmp #'.'
        bne @w2
        sta WORD
        inc WLEN
        inx
        bra @e
@w2:    lda LBUF,x
        beq @e
        cmp #' '
        beq @e
        cmp #','
        beq @e
        cmp #'.'
        beq @e
        jsr UPPER
        ldy WLEN
        cpy #31
        bcs @x
        sta WORD,y
        inc WLEN
@x:     inx
        bra @w2
@e:     stx CP
        clc
        rts
@none:  stx CP
        sec
        rts
; VFIND, BUT "." IS THEN
PFIND:  lda WLEN
        cmp #1
        bne @f
        lda WORD
        cmp #'.'
        bne @f
        lda #W_THEN
        clc
        rts
@f:     jmp VFIND

; ONE COMMAND -> VERB, N1, PREP, N2.  C=1 IF THERE WAS NOTHING TO DO
; (OR IT WASN'T UNDERSTOOD: THE REST OF THE LINE IS DROPPED)
PARSE:  stz VERB
        stz N1
        stz N2
        stz PREP
        stz NWL
@v:     jsr PNEXTW
        bcc @v1
        rts                 ; (NOTHING)
@v1:    jsr PFIND
        bcc :+
        jmp @unk
:
        cmp #W_SKIP
        beq @v
        cmp #W_THEN
        beq @v
        cmp #W_DIR
        beq @verb
        cmp #W_VERB
        beq @verb
        jsr PRS
        .byte "Please start with a verb, like GET or GO.",0
        jmp @bad
@verb:  stx VERB
        cpx #V_GO           ; GO NORTH
        bne @rest
        jsr PNEXTW
        bcc :+
        jmp @gow
:
        jsr PFIND
        bcc :+
        jmp @unk
:
        cmp #W_DIR
        beq :+
        jmp @gow
:
        stx VERB
@rest:  jsr PNEXTW
        bcs @done
        jsr PFIND
        bcc :+
        jmp @unk
:
        cmp #W_THEN
        beq @done
        cmp #W_NOUN
        beq @noun
        cmp #W_PREP
        beq @prep
        cmp #W_ALL
        beq @all
        cmp #W_DIR          ; IN AND OUT AFTER THE VERB ARE PREPOSITIONS
        bne @rest
        cpx #11
        bne @o
        ldx #1
        bra @prep
@o:     cpx #12
        bne @rest
        ldx #9
@prep:  lda PREP
        bne @rest
        stx PREP
        bra @rest
@all:   lda #$FF
        sta N1
        bra @rest
@noun:  jsr NOUNOBJ         ; -> A = THE BEST OBJECT FOR THE WORD
        ldx N1
        bne @n2
        sta N1
        ldx WLEN            ; (KEEP THE WORD FOR MESSAGES)
        stx NWL
@cw:    lda WORD-1,x
        sta NW1-1,x
        dex
        bne @cw
        bra @rest
@n2:    ldx N2
        bne @rest
        sta N2
        ldx WLEN
        stx NWL2
@cw2:   lda WORD-1,x
        sta NW2-1,x
        dex
        bne @cw2
        bra @rest
@done:  lda VERB            ; LOOK AT X = EXAMINE X
        cmp #V_LOOK
        bne @ok
        lda N1
        beq @ok
        lda #V_EXAM
        sta VERB
@ok:    clc
        rts
@gow:   jsr PRS
        .byte "Go where?",0
        bra @bad
@unk:   jsr PRS
        .byte "I don't know the word ",'"',0
        ldx #0
@uw:    lda WORD,x
        phx
        jsr WCH
        plx
        inx
        cpx WLEN
        bne @uw
        jsr PRS
        .byte '"',".",0
@bad:   jsr NEWL
        sec
        rts
; DOES A RULE'S OBJECT A FIT THE COMMAND'S (X=0 THE FIRST, 1 THE
; SECOND)?  IT DOES IF IT IS THE SAME, OR THE WORD TYPED NAMES IT TOO.
; Z=1 IF SO
RMATCH: cmp #0
        beq @r
        sta TMP2
        cmp N1,x
        beq @r
        lda N1,x
        beq @no
        cmp #$FF
        beq @no
        txa                 ; THE WORD TYPED -> WORD
        beq @1
        ldx NWL2
        stx WLEN
@c2:    lda NW2-1,x
        sta WORD-1,x
        dex
        bne @c2
        bra @s0
@1:     ldx NWL
        stx WLEN
@c1:    lda NW1-1,x
        sta WORD-1,x
        dex
        bne @c1
@s0:    lda VSTART
        sta VP
        lda VSTART+1
        sta VP+1
        lda VEND
        sta GP2
        lda VEND+1
        sta GP2+1
@s:     jsr VSCAN
        bcs @no
        cmp #W_NOUN
        bne @nx
        cpx TMP2
        beq @yes
@nx:    clc
        lda VP
        adc #W_SIZE
        sta VP
        bcc @s
        inc VP+1
        bra @s
@yes:   lda #0
@r:     rts
@no:    lda #1
        rts
; THE OBJECT THE WORD MEANS: OF THOSE IT CAN NAME, ONE CARRIED, ELSE ONE
; HERE, ELSE THE FIRST
NOUNOBJ: stz BEST
        stz BRANK
        lda VSTART
        sta VP
        lda VSTART+1
        sta VP+1
        lda VEND
        sta GP2
        lda VEND+1
        sta GP2+1
@s:     jsr VSCAN
        bcs @e
        cmp #W_NOUN
        bne @nx
        stx OBJN
        txa
        jsr OLOC
        ldx #3
        cmp #L_CARR
        beq @rk
        dex
        cmp STATE+S_ROOM
        beq @rk
        dex
@rk:    cpx BRANK
        beq @nx
        bcc @nx
        stx BRANK
        lda OBJN
        sta BEST
@nx:    clc                 ; ON FROM THE NEXT ENTRY
        lda VP
        adc #W_SIZE
        sta VP
        bcc @s
        inc VP+1
        bra @s
@e:     lda BEST
        rts

;---------------------------------------------------------------------
; WHAT IS BUILT IN
;---------------------------------------------------------------------
BUILTIN: lda VERB
        cmp #13
        bcs @1
        jmp B_DIR
@1:     cmp #V_OWN
        bcc @2
        jmp B_OWN
@2:     sec
        sbc #V_GO
        asl a
        tax
        jmp (BTAB,x)
BTAB:   .word B_OWN,B_GET,B_DROP,B_INV,B_LOOK,B_EXAM,B_SCORE,B_SAVE
        .word B_REST,B_QUIT,B_WAIT

B_DIR:  lda STATE+S_ROOM
        jsr ROOMP
        lda VERB
        clc
        adc #3
        tay
        lda (GP),y
        bne @go
        jsr PRS
        .byte "You can't go that way.",0
        jmp NEWL
@go:    sta STATE+S_ROOM
        lda #0
        jmp DESCRIBE

B_OWN:  jsr PRS
        .byte "You can't do that here.",0
        jmp NEWL

B_LOOK: lda #1
        jmp DESCRIBE

B_WAIT: jsr PRS
        .byte "Time passes.",0
        jmp NEWL

B_SCORE: jsr SAYSCORE
        jmp NEWL
SAYSCORE: jsr PRS
        .byte "You have scored ",0
        jsr SCORE
        jsr PRNUM
        jsr PRS
        .byte " out of ",0
        lda G_MAXSC
        sta TMP
        lda G_MAXSC+1
        sta TMP+1
        jsr PRNUM
        jsr PRS
        .byte " in ",0
        lda STATE+S_TURNS
        sta TMP
        lda STATE+S_TURNS+1
        sta TMP+1
        jsr PRNUM
        jsr PRS
        .byte " turns.",0
        jmp NEWL

B_QUIT: jsr PRS
        .byte "Do you really want to quit (Y/N)? ",0
        jsr YESNO
        beq @q
        rts
@q:     jsr SAYSCORE
        jsr NOTRAP
        jmp MENU

B_INV:  jsr PRS
        .byte "You are carrying:",0
        jsr NEWL
        stz CNT
        ldx #1
@l:     cpx G_NOBJ
        beq @l1
        bcs @e
@l1:    stx OBJN
        txa
        jsr OLOC
        cmp #L_CARR
        bne @n
        inc CNT
        lda OBJN
        jsr OBJP
        jsr INDENT
        jsr PRNAME
        jsr NEWL
@n:     ldx OBJN
        inx
        bne @l
@e:     lda CNT
        bne @r
        jsr INDENT
        jsr PRS
        .byte "nothing",0
        jmp NEWL
@r:     rts
INDENT: lda #' '
        jsr OUTC
        jsr OUTC
        lda #2
        sta COL
        rts

; "I SEE NO X HERE."
SEENO:  jsr PRS
        .byte "I see no ",0
        ldx #0
@w:     cpx NWL
        beq @e
        lda NW1,x
        ora #$20            ; (IN SMALL LETTERS)
        phx
        jsr WCH
        plx
        inx
        bra @w
@e:     jsr PRS
        .byte " here.",0
        jmp NEWL
WHAT:   jsr PRS             ; "GET WHAT?"
        .byte "What do you want to do that to?",0
        jmp NEWL
TOODARK: jsr PRS
        .byte "It is too dark to see.",0
        jmp NEWL

B_GET:  lda N1
        bne @1
        jmp WHAT
@1:     jsr CANSEE
        bcs @2
        jmp TOODARK
@2:     lda N1
        cmp #$FF
        beq GETALL
        jsr GET1
        jmp NEWL
GETALL: stz CNT
        ldx #1
@l:     cpx G_NOBJ
        beq @l1
        bcs @e
@l1:    stx OBJN
        txa
        jsr OLOC
        cmp STATE+S_ROOM
        bne @n
        lda OBJN
        jsr OBJP
        ldy #6
        lda (GP),y
        and #OF_FIXED
        bne @n
        inc CNT
        jsr PRNAMEC
        jsr PRS
        .byte ": ",0
        lda OBJN
        jsr GET1
        jsr NEWL
@n:     ldx OBJN
        inx
        bne @l
@e:     lda CNT
        bne @r
        jsr PRS
        .byte "There is nothing here to take.",0
        jmp NEWL
@r:     rts
; TAKE OBJECT A
GET1:   sta OBJN
        jsr OLOC
        cmp #L_CARR
        bne @1
        jsr PRS
        .byte "You already have it.",0
        rts
@1:     cmp STATE+S_ROOM
        beq @2
        jmp SEENO
@2:     lda OBJN
        jsr OBJP
        ldy #6
        lda (GP),y
        and #OF_FIXED
        beq @3
        jsr PRS
        .byte "You can't take that.",0
        rts
@3:                         ; HOW MANY ARE CARRIED?
        ldx G_NOBJ
        lda #0
        sta TMP
@c:     txa
        jsr OLOC
        cmp #L_CARR
        bne @c1
        inc TMP
@c1:    dex
        bne @c
        lda TMP
        cmp G_CARRY
        bcc @4
        jsr PRS
        .byte "You can't carry any more.",0
        rts
@4:     lda OBJN
        jsr OLOC
        lda #L_CARR
        sta (ZLOC),y
        jsr PRS
        .byte "Taken.",0
        rts

B_DROP: lda N1
        bne @1
        jmp WHAT
@1:     cmp #$FF
        beq @all
        jsr OLOC
        cmp #L_CARR
        beq @2
        jsr PRS
        .byte "You aren't carrying it.",0
        jmp NEWL
@2:     lda STATE+S_ROOM
        sta (ZLOC),y
        jsr PRS
        .byte "Dropped.",0
        jmp NEWL
@all:   stz CNT
        ldx #1
@l:     cpx G_NOBJ
        beq @l1
        bcs @e
@l1:    stx OBJN
        txa
        jsr OLOC
        cmp #L_CARR
        bne @n
        lda STATE+S_ROOM
        sta (ZLOC),y
        inc CNT
        lda OBJN
        jsr OBJP
        jsr PRNAMEC
        jsr PRS
        .byte ": Dropped.",0
        jsr NEWL
@n:     ldx OBJN
        inx
        bne @l
@e:     lda CNT
        bne @r
        jsr PRS
        .byte "You aren't carrying anything.",0
        jmp NEWL
@r:     rts

B_EXAM: lda N1
        bne @1
        jmp WHAT
@1:     cmp #$FF
        bne @2
        jmp WHAT
@2:     jsr CANSEE
        bcs @3
        jmp TOODARK
@3:     lda N1
        jsr ISHERE
        beq @4
        jmp SEENO
@4:     lda N1
        jsr OBJP
        ldy #5
        lda (GP),y
        beq @n
        tax
        dey
        lda (GP),y
        tay
        txa
        jsr PRAYX
        jmp NEWL
@n:     jsr PRS
        .byte "You see nothing special.",0
        jmp NEWL

; ---- SAVE AND RESTORE THE POSITION ------------------------------------------
B_SAVE: jsr PRS
        .byte "Save the position as: ",0
        jsr GASK
        bcs @r
        lda FDRV
        jsr SETDRV
        lda #1              ; (MAKING THE FILE USES TRKBUF)
        sta TMP
        jsr MKFILE
        lda #'A'            ; "AS", SIZE, THEN THE STATE
        sta TRKBUF
        lda #'S'
        sta TRKBUF+1
        lda G_SSIZE
        sta TRKBUF+2
        lda G_SSIZE+1
        sta TRKBUF+3
        ldx #0
        jsr STCOPY
        stz TMP2
        lda #>TRKBUF
        jsr SATRK
        jsr PRS
        .byte "Saved.",0
        jmp NEWL
@r:     rts
B_REST: jsr PRS
        .byte "Restore the position from: ",0
        jsr GASK
        bcc :+
        jmp @r
:
        lda FDRV
        jsr SETDRV
        jsr FINDFILE
        bcs @nf
        ldx #0
        lda #>TRKBUF
        jsr CATRK
        lda TRKBUF
        cmp #'A'
        bne @bad
        lda TRKBUF+1
        cmp #'S'
        bne @bad
        lda TRKBUF+2
        cmp G_SSIZE
        bne @bad
        lda TRKBUF+3
        cmp G_SSIZE+1
        bne @bad
        ldx #1
        jsr STCOPY
        jsr PRS
        .byte "Restored.",0
        jsr NEWL
        lda #1
        jmp DESCRIBE
@nf:    jsr PRS
        .byte "There is no file of that name.",0
        jmp NEWL
@bad:   jsr PRS
        .byte "That is not a saved position for this game.",0
        jmp NEWL
@r:     rts
GASK:   jsr WFLUSH          ; (THE NAME IS TYPED ON THE SAME LINE)
        stz COL
        jsr ASKNAME
        php                 ; (THE LINE TYPED IS USED UP)
        stz LBUF
        stz CP
        plp
        rts
; COPY THE STATE TO TRKBUF+4 (X=0) OR BACK (X=1)
STCOPY: lda #<STATE
        sta GP
        lda #>STATE
        sta GP+1
        lda #<(TRKBUF+4)
        sta GP2
        lda #>(TRKBUF+4)
        sta GP2+1
        lda G_SSIZE
        sta TMP
        lda G_SSIZE+1
        sta TMP+1
@l:     lda TMP
        ora TMP+1
        beq @r
        cpx #0
        bne @b
        lda (GP)
        sta (GP2)
        bra @n
@b:     lda (GP2)
        sta (GP)
@n:     inc GP
        bne @1
        inc GP+1
@1:     inc GP2
        bne @2
        inc GP2+1
@2:     lda TMP
        bne @3
        dec TMP+1
@3:     dec TMP
        bra @l
@r:     rts

;---------------------------------------------------------------------
; THE BUILT-IN WORDS: 8 LETTERS, KIND, VALUE
;---------------------------------------------------------------------
.macro VW str, kind, val
        .byte str
        .repeat 8-.strlen(str)
        .byte ' '
        .endrep
        .byte kind, val
.endmacro
BVOCAB: VW "N",W_DIR,1
        VW "NORTH",W_DIR,1
        VW "S",W_DIR,2
        VW "SOUTH",W_DIR,2
        VW "E",W_DIR,3
        VW "EAST",W_DIR,3
        VW "W",W_DIR,4
        VW "WEST",W_DIR,4
        VW "NE",W_DIR,5
        VW "NORTHEAS",W_DIR,5
        VW "NW",W_DIR,6
        VW "NORTHWES",W_DIR,6
        VW "SE",W_DIR,7
        VW "SOUTHEAS",W_DIR,7
        VW "SW",W_DIR,8
        VW "SOUTHWES",W_DIR,8
        VW "U",W_DIR,9
        VW "UP",W_DIR,9
        VW "D",W_DIR,10
        VW "DOWN",W_DIR,10
        VW "IN",W_DIR,11
        VW "ENTER",W_DIR,11
        VW "INSIDE",W_DIR,11
        VW "OUT",W_DIR,12
        VW "EXIT",W_DIR,12
        VW "LEAVE",W_DIR,12
        VW "OUTSIDE",W_DIR,12
        VW "GO",W_VERB,V_GO
        VW "WALK",W_VERB,V_GO
        VW "RUN",W_VERB,V_GO
        VW "GET",W_VERB,V_GET
        VW "TAKE",W_VERB,V_GET
        VW "CARRY",W_VERB,V_GET
        VW "PICK",W_VERB,V_GET
        VW "DROP",W_VERB,V_DROP
        VW "DISCARD",W_VERB,V_DROP
        VW "I",W_VERB,V_INV
        VW "INV",W_VERB,V_INV
        VW "INVENTOR",W_VERB,V_INV
        VW "L",W_VERB,V_LOOK
        VW "LOOK",W_VERB,V_LOOK
        VW "X",W_VERB,V_EXAM
        VW "EXAMINE",W_VERB,V_EXAM
        VW "SCORE",W_VERB,V_SCORE
        VW "SAVE",W_VERB,V_SAVE
        VW "RESTORE",W_VERB,V_REST
        VW "LOAD",W_VERB,V_REST
        VW "QUIT",W_VERB,V_QUIT
        VW "Q",W_VERB,V_QUIT
        VW "WAIT",W_VERB,V_WAIT
        VW "Z",W_VERB,V_WAIT
        VW "INTO",W_PREP,1
        VW "ON",W_PREP,2
        VW "ONTO",W_PREP,2
        VW "WITH",W_PREP,3
        VW "USING",W_PREP,3
        VW "AT",W_PREP,4
        VW "TO",W_PREP,5
        VW "FROM",W_PREP,6
        VW "OFF",W_PREP,7
        VW "UNDER",W_PREP,8
        VW "THE",W_SKIP,0
        VW "A",W_SKIP,0
        VW "AN",W_SKIP,0
        VW "SOME",W_SKIP,0
        VW "ALL",W_ALL,0
        VW "EVERYTHI",W_ALL,0
        VW "THEN",W_THEN,0
        .byte 0
