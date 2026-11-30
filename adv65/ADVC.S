;=====================================================================
; ADVC.S - THE COMPILER.  PASS 1 COLLECTS THE NAMES (ROOMS, OBJECTS,
; FLAGS, COUNTERS) AND THE WORDS; PASS 2 BUILDS THE GAME.
;=====================================================================
W_LEN   = 8                 ; LETTERS THAT COUNT IN A WORD
W_SIZE  = W_LEN+2
T_ROOM  = 1                 ; KINDS OF NAME
T_OBJ   = 2
T_FLAG  = 3
T_CNT   = 4
C_NONE  = 0                 ; WHAT THE LINES ARE ABOUT
C_ROOM  = 1
C_OBJ   = 2
C_RULE  = 3

        .bss
PASS:   .res 1
LNO:    .res 2              ; LINE NUMBER IN THE FILE
LINE:   .res 252
LLN:    .res 1
LP:     .res 1              ; WHERE WE ARE IN THE LINE
WORD:   .res 32
WLEN:   .res 1
CTX:    .res 1
CURR:   .res 1              ; THE ROOM / OBJECT BEING DESCRIBED
CURO:   .res 1
NROOM:  .res 1
NOBJ:   .res 1
NFLAG:  .res 1
NCNT:   .res 1
NVERB:  .res 1              ; THE NEXT VERB OF THE SCRIPT'S OWN
SYMP:   .res 2              ; THE NEXT FREE BYTE OF THE NAMES
VOCP:   .res 2              ; THE WORDS (GROWING DOWN FROM $C000)
LASTR:  .res 2              ; THE LAST RULE (FOR LINKING)
ROPEN:  .res 1              ; A RULE IS BEING WRITTEN
LASTF:  .res 2              ; THE LAST TEXT THAT CAN BE CONTINUED,
LASTT:  .res 2              ;   AND WHERE ITS END IS
SNUM:   .res 1              ; A NAME FOUND: ITS NUMBER
NEG:    .res 1
; THE FILE BEING READ
DEN:    .res 2
RDOFF:  .res 2
RDIDX:  .res 1
; THE MAIN FILE WHILE AN INCLUDED ONE IS READ
INCL:   .res 1
SVNAME: .res 17
SVT0:   .res 1
SVTN:   .res 1
SVDEN:  .res 2
SVOFF:  .res 2
SVLNO:  .res 2
        .code

;=====================================================================
COMPILE: jsr PRS
        .byte "SCRIPT TO COMPILE: ",0
        jsr ASKNAME
        bcc @1
        jmp MENU
@1:     stz GAMEOK
        stz G_MAGIC
        lda #<CDSKERR       ; A DISK ERROR WHILE COMPILING
        ldy #>CDSKERR
        jsr ONTRAP
        jsr OPENSCR
        stz INCL
        stz NROOM
        stz NOBJ
        stz NFLAG
        stz NCNT
        lda #V_OWN
        sta NVERB
        lda #<SYMS
        sta SYMP
        lda #>SYMS
        sta SYMP+1
        lda #<GAMEND
        sta VOCP
        sta VSTART
        sta VEND
        lda #>GAMEND
        sta VOCP+1
        sta VSTART+1
        sta VEND+1
        lda #1
        sta PASS
        jsr PRS
        .byte "PASS 1",CR,0
        jsr DOFILE
        jsr LAYOUT
        inc PASS
        jsr PRS
        .byte "PASS 2",CR,0
        jsr REWIND
        jsr DOFILE
        jsr CLOSEBLK
        jsr FINISH
        jsr NOTRAP
        lda #1
        sta GAMEOK
        jsr PRS
        .byte "COMPILED: ",0
        lda NROOM
        jsr PRDEC
        jsr PRS
        .byte " ROOMS, ",0
        lda NOBJ
        jsr PRDEC
        jsr PRS
        .byte " OBJECTS, ",0
        sec
        lda G_END
        sbc #<GAME
        sta TMP
        lda G_END+1
        sbc #>GAME
        sta TMP+1
        jsr PRNUM
        jsr PRS
        .byte " BYTES (",0
        sec
        lda #<GAMEND
        sbc G_END
        sta TMP
        lda #>GAMEND
        sbc G_END+1
        sta TMP+1
        jsr PRNUM
        jsr PRS
        .byte " FREE)",CR,0
        jmp MENU

CDSKERR: lda INCL           ; (THE MESSAGE IS PRINTED ALREADY)
        beq @1
        jsr UNINCL
@1:     jsr PRS
        .byte "WHILE READING LINE ",0
        jmp ERRAT

; ---- ERRORS -------------------------------------------------------------
; THE MESSAGE AFTER THE JSR; ERRW: THE SAME, WITH THE WORD JUST READ FIRST
ERRW:   jsr NEWL
        lda #'"'
        jsr WCH
        ldx #0
@w:     cpx WLEN
        beq @we
        lda WORD,x
        phx
        jsr WCH
        plx
        inx
        bra @w
@we:    jsr PRS
        .byte $22,": ",0
        bra ERR2
ERROR:  jsr NEWL
ERR2:   pla                 ; THE MESSAGE
        sta TP
        pla
        sta TP+1
        inc TP
        bne @1
        inc TP+1
@1:     jsr PRTXT
        jsr NEWL
        jsr PRS
        .byte "IN LINE ",0
ERRAT:  lda LNO
        sta TMP
        lda LNO+1
        sta TMP+1
        jsr PRNUM
        jsr PRS
        .byte " OF ",0
        ldx #0
@n:     lda FNAME,x
        beq @n2
        phx
        jsr WCH
        plx
        inx
        bra @n
@n2:    jsr NEWL
        ldx #0              ; THE LINE ITSELF
@l:     cpx LLN
        beq @l2
        lda LINE,x
        phx
        jsr OUTC
        plx
        inx
        cpx #200
        bne @l
@l2:    jsr CRLF
        stz COL
        jsr NOTRAP
        stz G_MAGIC
        stz GAMEOK
        lda INCL
        beq @m
        jsr UNINCL
@m:     jmp MENU

;=====================================================================
; READING THE SCRIPT
;=====================================================================
; OPEN THE DOCUMENT FNAME ON FDRV
OPENSCR: lda FDRV
        jsr SETDRV
        jsr FINDFILE
        bcc @f
        jsr PRS
        .byte "THERE IS NO FILE OF THAT NAME: ",0
        jmp ERRNAME
@f:     ldx #0
        lda #>TRKBUF
        jsr CATRK
        stz RDIDX
        lda TRKBUF          ; A WP65 DOCUMENT STARTS AT $XX7D
        cmp #$7D
        bne BADDOC
        sec                 ; THE END - $XX79
        lda TRKBUF+2
        sbc #$79
        sta DEN
        lda TRKBUF+3
        sbc TRKBUF+1
        sta DEN+1
        bcc BADDOC
REWIND: lda #5
        sta RDOFF
        stz RDOFF+1
        stz LNO
        stz LNO+1
        rts
BADDOC: jsr PRS
        .byte "THAT IS NOT A WP65 DOCUMENT: ",0
ERRNAME: ldx #0
@n:     lda FNAME,x
        beq @n2
        phx
        jsr WCH
        plx
        inx
        bra @n
@n2:    jsr NEWL
        stz LLN
        lda INCL
        bne @i
        jsr NOTRAP
        jmp MENU
@i:     jsr UNINCL
        jsr PRS
        .byte "(INCLUDED) ",0
        jmp ERRAT

; THE NEXT BYTE OF THE TEXT -> A.  C=1 AT THE END
FGETB:  lda RDOFF
        cmp DEN
        bne @1
        lda RDOFF+1
        cmp DEN+1
        bne @1
        sec
        rts
@1:     lda RDOFF+1         ; WHICH TRACK?
        lsr a
        lsr a
        lsr a
        cmp RDIDX
        beq @in
        sta RDIDX
        tax
        lda #>TRKBUF
        jsr CATRK
@in:    lda RDOFF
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

; THE NEXT LINE -> LINE/LLN.  C=1 AT THE END OF THE FILE
RDLINE: stz LLN
        jsr FGETB
        bcc @c
        rts
@l:     jsr FGETB
        bcs @e
@c:     cmp #CR
        beq @e
        cmp #$0A
        beq @l
        cmp #0
        beq @l
        cmp #$09            ; TAB = SPACE
        bne @t
        lda #' '
@t:     ldx LLN
        cpx #250
        bcs @long
        sta LINE,x
        inc LLN
        bra @l
@e:     ldx LLN
        stz LINE,x
        inc LNO
        bne @r
        inc LNO+1
@r:     clc
        rts
@long:  inc LNO
        jsr ERROR
        .byte "THE LINE IS TOO LONG (250 CHARACTERS AT MOST)",0

; ALL THE LINES OF THE FILE
DOFILE: stz CTX
        stz LASTF+1
@l:     jsr RDLINE
        bcs @r
        jsr DOLINE
        bra @l
@r:     rts

;=====================================================================
; WORDS OF A LINE
;=====================================================================
; THE NEXT WORD -> WORD/WLEN (UPPER CASE).  C=1 IF THE LINE HAS ENDED.
; COMMAS COUNT AS SPACES.
NEXTW:  stz WLEN
        ldx LP
@sk:    lda LINE,x
        beq @none
        cmp #' '
        beq @s1
        cmp #','
        bne @w
@s1:    inx
        bra @sk
@w:     lda LINE,x
        beq @e
        cmp #' '
        beq @e
        cmp #','
        beq @e
        jsr UPPER
        ldy WLEN
        cpy #31
        bcs @x
        sta WORD,y
        inc WLEN
@x:     inx
        bra @w
@e:     stx LP
        clc
        rts
@none:  stx LP
        sec
        rts
; THE REST OF THE LINE (FROM THE NEXT NON-SPACE) MUST BE EMPTY
ENDLINE: jsr NEXTW
        bcs @r
        jsr ERRW
        .byte "THERE IS SOMETHING EXTRA AT THE END OF THE LINE",0
@r:     rts
; SKIP SPACES; C=1 IF NOTHING IS LEFT
SKIPSP: ldx LP
@l:     lda LINE,x
        beq @n
        cmp #' '
        bne @y
        inx
        bra @l
@y:     stx LP
        clc
        rts
@n:     stx LP
        sec
        rts
; IS WORD THE 0-ENDED TEXT AT A/Y?  Z=1 IF SO
ISWORD: sta GP2
        sty GP2+1
        ldy #0
@l:     lda (GP2),y
        beq @e
        cpy WLEN
        beq @no
        cmp WORD,y
        bne @no
        iny
        bra @l
@e:     cpy WLEN
        rts
@no:    lda #1
        rts
; A NUMBER (0-65535) -> TMP.  ERROR IF THERE ISN'T ONE
GETNUM: jsr NEXTW
        bcs @no
        stz TMP
        stz TMP+1
        ldy #0
@l:     lda WORD,y
        sec
        sbc #'0'
        cmp #10
        bcs @no
        pha
        lda TMP             ; TMP*10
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
@n:     iny
        cpy WLEN
        bne @l
        rts
@no:    jsr ERROR
        .byte "A NUMBER IS NEEDED",0
; A NUMBER 0-255 -> A
GETBYTE: jsr GETNUM
        lda TMP+1
        bne @big
        lda TMP
        rts
@big:   jsr ERROR
        .byte "THE NUMBER MUST BE 0-255",0

;=====================================================================
; NAMES:  LENGTH, LETTERS, KIND, NUMBER
;=====================================================================
; FIND WORD.  C=0 FOUND: A = KIND, SNUM = NUMBER.  C=1 NOT THERE
SYMFIND: lda #<SYMS
        sta GP
        lda #>SYMS
        sta GP+1
@e:     lda GP
        cmp SYMP
        bne @1
        lda GP+1
        cmp SYMP+1
        bne @1
        sec
        rts
@1:     lda (GP)            ; SAME LENGTH?
        cmp WLEN
        bne @next
        tay
@c:     lda (GP),y
        cmp WORD-1,y
        bne @next
        dey
        bne @c
        lda (GP)
        tay
        iny
        iny
        lda (GP),y
        sta SNUM
        dey
        lda (GP),y
        clc
        rts
@next:  lda (GP)
        clc
        adc #3
        adc GP
        sta GP
        bcc @e
        inc GP+1
        bra @e
; ADD WORD AS A NAME OF KIND A, NUMBER X
SYMADD: pha
        phx
        lda WLEN
        cmp #16
        bcc @len
        jsr ERRW
        .byte "THE NAME IS TOO LONG (15 LETTERS AT MOST)",0
@len:   lda WORD            ; IT MUST START WITH A LETTER
        cmp #'A'
        bcc @badn
        cmp #'Z'+1
        bcs @badn
        jsr SYMFIND
        bcs @new
        jsr ERRW
        .byte "THAT NAME IS USED ALREADY",0
@badn:  jsr ERRW
        .byte "A NAME MUST START WITH A LETTER",0
@new:   lda SYMP+1          ; ROOM FOR IT?
        cmp #>(SYMEND-32)
        bcc @ok
        jsr ERROR
        .byte "TOO MANY NAMES",0
@ok:    lda SYMP
        sta GP
        lda SYMP+1
        sta GP+1
        lda WLEN
        sta (GP)
        tay
@c:     lda WORD-1,y
        sta (GP),y
        dey
        bne @c
        ldy WLEN
        iny
        pla                 ; NUMBER
        tax
        pla                 ; KIND
        sta (GP),y
        iny
        txa
        sta (GP),y
        iny
        tya
        clc
        adc SYMP
        sta SYMP
        bcc @r
        inc SYMP+1
@r:     rts
; THE NEXT WORD MUST BE A NAME OF KIND A -> A = ITS NUMBER
GETSYM: pha
        jsr NEXTW
        bcs @miss
        jsr SYMFIND
        bcs @unk
        sta TMP2
        pla
        cmp TMP2
        bne @wrong
        lda SNUM
        rts
@miss:  pla
        tax
        jsr KINDMSG
        jsr ERROR
        .byte "IS MISSING",0
@unk:   pla
        jsr ERRW
        .byte "THERE IS NO ROOM, OBJECT, FLAG OR COUNTER OF THAT NAME",0
@wrong: jsr ERRW
        .byte "THAT IS THE WRONG KIND OF NAME HERE",0
; (THE KIND WANTED, FOR THE MESSAGES)
KINDMSG: jsr NEWL
        lda KINDL-1,x
        ldy KINDH-1,x
        jsr PRAY
        lda #' '
        jmp WCH
KINDT:
K1:     .byte "A ROOM",0
K2:     .byte "AN OBJECT",0
K3:     .byte "A FLAG",0
K4:     .byte "A COUNTER",0
KINDL:  .byte <K1,<K2,<K3,<K4
KINDH:  .byte >K1,>K2,>K3,>K4
; A PLACE: A ROOM, HERE, CARRIED OR NOWHERE -> A
GETLOC: jsr NEXTW
        bcs @miss
        lda #<S_HERE
        ldy #>S_HERE
        jsr ISWORD
        bne @1
        lda #L_HERE
        rts
@1:     lda #<S_CARR
        ldy #>S_CARR
        jsr ISWORD
        bne @2
        lda #L_CARR
        rts
@2:     lda #<S_NOWH
        ldy #>S_NOWH
        jsr ISWORD
        bne @3
        lda #L_NONE
        rts
@3:     jsr SYMFIND
        bcs @bad
        cmp #T_ROOM
        bne @bad
        lda SNUM
        rts
@miss:  jsr ERROR
        .byte "A ROOM (OR HERE, CARRIED OR NOWHERE) IS MISSING",0
@bad:   jsr ERRW
        .byte "THAT IS NOT A ROOM (OR HERE, CARRIED OR NOWHERE)",0
S_HERE: .byte "HERE",0
S_CARR: .byte "CARRIED",0
S_NOWH: .byte "NOWHERE",0

;=====================================================================
; WORDS OF THE GAME (VOCABULARY): 8 LETTERS, KIND, VALUE
;=====================================================================
; LOOK WORD UP: THE SCRIPT'S WORDS, THEN THE BUILT-IN ONES.  C=0 FOUND:
; A = KIND, X = VALUE, VP = THE ENTRY (THE FIRST ONE OF THAT WORD)
VFIND:  lda VSTART         ; THE GAME'S OWN, VSTART TO VEND
        sta VP
        lda VSTART+1
        sta VP+1
        lda VEND
        sta GP2
        lda VEND+1
        sta GP2+1
        jsr VSCAN
        bcc @r
        lda #<BVOCAB
        sta VP
        lda #>BVOCAB
        sta VP+1
        stz GP2+1           ; (ENDS AT A 0)
        jsr VSCAN
@r:     rts
; SEARCH FROM VP TO GP2 (OR A 0 BYTE IF GP2 = 0) FOR WORD
VSCAN:  lda GP2+1
        beq @z
        lda VP
        cmp GP2
        bne @c
        lda VP+1
        cmp GP2+1
        beq @no
        bra @c
@z:     lda (VP)
        beq @no
@c:     jsr VCMP
        beq @yes
        clc
        lda VP
        adc #W_SIZE
        sta VP
        bcc VSCAN
        inc VP+1
        bra VSCAN
@no:    sec
        rts
@yes:   ldy #W_LEN+1
        lda (VP),y
        tax
        dey
        lda (VP),y
        clc
        rts
; DOES THE ENTRY AT VP MATCH WORD (ITS FIRST 8 LETTERS)?  Z=1 IF SO
VCMP:   ldy #0
@l:     cpy WLEN
        bcs @end
        lda WORD,y
        cmp (VP),y
        bne @r
        iny
        cpy #W_LEN
        bne @l
        lda #0              ; (8 LETTERS MATCHED)
@r:     rts
@end:   lda (VP),y          ; THE WORD ENDED: SO MUST THE ENTRY
        cmp #' '
        rts
; ADD WORD (KIND A, VALUE X) TO THE SCRIPT'S WORDS
VADD:   pha
        phx
        sec
        lda VOCP
        sbc #W_SIZE
        sta VOCP
        sta VP
        lda VOCP+1
        sbc #0
        sta VOCP+1
        sta VP+1
        sta VSTART+1
        lda VOCP
        sta VSTART
        ldy #0
@l:     lda #' '
        cpy WLEN
        bcs @s
        lda WORD,y
@s:     sta (VP),y
        iny
        cpy #W_LEN
        bne @l
        pla
        ldy #W_LEN+1
        sta (VP),y
        pla
        dey
        sta (VP),y
        rts

;=====================================================================
; ONE LINE
;=====================================================================
DOLINE: stz LP
        jsr NEXTW
        bcs @r
        lda WORD
        cmp #';'
        beq @r
        ldx #0              ; FIND THE KEYWORD
@k:     lda KWT,x
        beq @unk
        sta GP
        lda KWT+1,x
        sta GP+1
        lda GP              ; (ISWORD KEEPS X)
        ldy GP+1
        jsr ISWORD
        beq @go
        inx
        inx
        inx
        inx
        bra @k
@go:    lda KWT+2,x
        sta GP
        lda KWT+3,x
        sta GP+1
        jmp (GP)
@r:     rts
@unk:   jsr ERRW
        .byte "THIS IS NOT A WORD A LINE CAN START WITH",0

KWT:    .word KW_GAME,  DO_GAME
        .word KW_INTRO, DO_INTRO
        .word KW_START, DO_START
        .word KW_CARRY, DO_CARRY
        .word KW_TREAS, DO_TREAS
        .word KW_MAXSC, DO_MAXSC
        .word KW_ROOM,  DO_ROOM
        .word KW_NAME,  DO_NAME
        .word KW_DESC,  DO_DESC
        .word KW_EXITS, DO_EXITS
        .word KW_DARK,  DO_DARK
        .word KW_OBJ,   DO_OBJ
        .word KW_WORDS, DO_WORDS
        .word KW_AT,    DO_AT
        .word KW_CARRD, DO_CARRD
        .word KW_FIXED, DO_FIXED
        .word KW_SCEN,  DO_SCEN
        .word KW_LIGHT, DO_LIGHT
        .word KW_LIT,   DO_LIT
        .word KW_TREA1, DO_TREA1
        .word KW_MOVES, DO_MOVES
        .word KW_EXAM,  DO_EXAM
        .word KW_FLAG,  DO_FLAG
        .word KW_CNT,   DO_CNT
        .word KW_VERB,  DO_VERB
        .word KW_ON,    DO_ON
        .word KW_EVERY, DO_EVERY
        .word KW_IF,    DO_IF
        .word KW_INCL,  DO_INCL
        .word KW_SAY,   A_SAY
        .word KW_SET,   A_SET
        .word KW_CLEAR, A_CLEAR
        .word KW_LET,   A_LET
        .word KW_ADD,   A_ADD
        .word KW_SUB,   A_SUB
        .word KW_MOVE,  A_MOVE
        .word KW_SWAP,  A_SWAP
        .word KW_GOTO,  A_GOTO
        .word KW_LON,   A_LON
        .word KW_LOFF,  A_LOFF
        .word KW_SCORE, A_SCORE
        .word KW_LOOK,  A_LOOK
        .word KW_DIE,   A_DIE
        .word KW_WIN,   A_WIN
        .word KW_CONT,  A_CONT
        .byte 0
KW_GAME:  .byte "GAME",0
KW_INTRO: .byte "INTRO",0
KW_START: .byte "START",0
KW_CARRY: .byte "CARRY",0
KW_TREAS: .byte "TREASURES",0
KW_MAXSC: .byte "MAXSCORE",0
KW_ROOM:  .byte "ROOM",0
KW_NAME:  .byte "NAME",0
KW_DESC:  .byte "DESC",0
KW_EXITS: .byte "EXITS",0
KW_DARK:  .byte "DARK",0
KW_OBJ:   .byte "OBJECT",0
KW_WORDS: .byte "WORDS",0
KW_AT:    .byte "AT",0
KW_CARRD: .byte "CARRIED",0
KW_FIXED: .byte "FIXED",0
KW_SCEN:  .byte "SCENERY",0
KW_LIGHT: .byte "LIGHT",0
KW_LIT:   .byte "LIT",0
KW_TREA1: .byte "TREASURE",0
KW_MOVES: .byte "MOVES",0
KW_EXAM:  .byte "EXAMINE",0
KW_FLAG:  .byte "FLAG",0
KW_CNT:   .byte "COUNTER",0
KW_VERB:  .byte "VERB",0
KW_ON:    .byte "ON",0
KW_EVERY: .byte "EVERY",0
KW_IF:    .byte "IF",0
KW_INCL:  .byte "INCLUDE",0
KW_SAY:   .byte "SAY",0
KW_SET:   .byte "SET",0
KW_CLEAR: .byte "CLEAR",0
KW_LET:   .byte "LET",0
KW_ADD:   .byte "ADD",0
KW_SUB:   .byte "SUB",0
KW_MOVE:  .byte "MOVE",0
KW_SWAP:  .byte "SWAP",0
KW_GOTO:  .byte "GOTO",0
KW_LON:   .byte "LIGHTON",0
KW_LOFF:  .byte "LIGHTOFF",0
KW_SCORE: .byte "SCORE",0
KW_LOOK:  .byte "LOOK",0
KW_DIE:   .byte "DIE",0
KW_WIN:   .byte "WIN",0
KW_CONT:  .byte "CONTINUE",0

; ---- HELPERS FOR THE LINE HANDLERS ---------------------------------------
; RETURN (TO THE NEXT LINE) IN PASS 1
P2ONLY: lda PASS
        cmp #2
        beq @r
        pla
        pla
@r:     rts
; A NEW HEADING (ROOM, OBJECT, ON...): THE RULE BEFORE IT IS FINISHED
CLOSEBLK: lda ROPEN
        beq @r
        stz ROPEN
        lda #0
        jsr EMIT
@r:     rts
; PUT A AT HP
EMIT:   sta (HP)
        inc HP
        bne @1
        inc HP+1
@1:     pha
        lda HP              ; IS THERE ROOM? (THE WORDS ARE ABOVE)
        cmp VOCP
        lda HP+1
        sbc VOCP+1
        bcs @full
        pla
        rts
@full:  jsr ERROR
        .byte "THE GAME IS TOO BIG FOR MEMORY",0
; THE LINE MUST BE ABOUT A ROOM / OBJECT / RULE (OR ERROR)
NEEDROOM: lda CTX
        cmp #C_ROOM
        bne :+
        jmp RECR
:
        jsr ERRW
        .byte "THIS LINE MUST COME AFTER A ROOM LINE",0
NEEDOBJ: lda CTX
        cmp #C_OBJ
        bne :+
        jmp RECO
:
        jsr ERRW
        .byte "THIS LINE MUST COME AFTER AN OBJECT LINE",0
NEEDRO: lda CTX             ; A ROOM OR AN OBJECT: GP = ITS RECORD
        cmp #C_ROOM
        beq RECR
        cmp #C_OBJ
        beq RECO
        jsr ERRW
        .byte "THIS LINE MUST COME AFTER A ROOM OR OBJECT LINE",0
NEEDRULE: lda CTX
        cmp #C_RULE
        beq @r
        jsr ERRW
        .byte "THIS LINE MUST COME AFTER AN ON OR EVERY LINE",0
@r:     rts
RECR:   lda CURR            ; GP = THE ROOM'S RECORD
        jmp ROOMP
RECO:   lda CURO            ; GP = THE OBJECT'S RECORD
        jmp OBJP

; ---- TEXTS ----------------------------------------------------------------
; THE REST OF THE LINE AS A TEXT AT HP -> TMP2 = WHERE IT STARTS.
; {NAME} BECOMES A COUNTER'S VALUE.  ENDS WITH 0 (AND TWO MORE 0S IF
; C=1, SO IT CAN BE CONTINUED LATER: LASTT = ITS END)
TEXTC:  lda #1
        bra TXT0
TEXT:   lda #0
TXT0:   pha
        lda HP
        sta TMP2
        lda HP+1
        sta TMP2+1
        jsr SKIPSP
        bcc @l
        jsr ERROR
        .byte "THE TEXT IS MISSING",0
@l:     ldx LP
        lda LINE,x
        bne :+
        jmp @e
:
        inc LP
        cmp #'{'
        beq @cnt
        cmp #1
        bcc @l
        cmp #3
        bcc @l              ; (NO $01/$02 IN THE TEXT ITSELF)
        jsr EMIT
        bra @l
@cnt:   lda TMP2            ; {COUNTER}
        pha
        lda TMP2+1
        pha
        ldx LP
        stz WLEN
@c:     lda LINE,x
        beq @cbad
        inx
        cmp #'}'
        beq @c2
        jsr UPPER
        ldy WLEN
        cpy #31
        bcs @c
        sta WORD,y
        inc WLEN
        bra @c
@c2:    stx LP
        jsr SYMFIND
        bcs @cbad
        cmp #T_CNT
        bne @cbad
        pla
        sta TMP2+1
        pla
        sta TMP2
        lda #1
        jsr EMIT
        lda SNUM
        jsr EMIT
        bra @l
@cbad:  jsr ERRW
        .byte "{...} MUST HOLD THE NAME OF A COUNTER",0
@e:     lda HP              ; (THE END, IF IT CAN BE CONTINUED)
        sta LASTT
        lda HP+1
        sta LASTT+1
        lda #0
        jsr EMIT
        pla
        beq @r
        lda #0
        jsr EMIT
        lda #0
        jsr EMIT
@r:     rts

; A TEXT INTO THE FIELD AT (GP),Y.  IF THE FIELD HAS ONE FROM THE LINE
; BEFORE, THIS LINE CONTINUES IT AS A NEW PARAGRAPH.
FIELDTXT: tya
        clc
        adc GP
        sta GP2
        lda GP+1
        adc #0
        sta GP2+1
        ldy #1
        lda (GP2)
        ora (GP2),y
        beq @new
        lda GP2             ; THE SAME FIELD AS THE LINE BEFORE?
        cmp LASTF
        bne @twice
        lda GP2+1
        cmp LASTF+1
        bne @twice
        lda LASTT           ; LINK THE OLD END TO A NEW PARAGRAPH
        sta GP
        lda LASTT+1
        sta GP+1
        lda #2
        sta (GP)
        lda HP
        ldy #1
        sta (GP),y
        lda HP+1
        iny
        sta (GP),y
        lda #CR
        jsr EMIT
        jmp TEXTC
@new:   lda GP2
        sta LASTF
        lda GP2+1
        sta LASTF+1
        jsr TEXTC
        lda TMP2
        sta (GP2)
        lda TMP2+1
        ldy #1
        sta (GP2),y
        rts
@twice: jsr ERRW
        .byte "THIS WAS GIVEN BEFORE (PUT ITS LINES ONE AFTER ANOTHER)",0

;=====================================================================
; THE LINES
;=====================================================================
DO_GAME: jsr P2ONLY
        jsr CLOSEBLK
        stz CTX
        lda #<G_TITLE
        sta GP
        lda #>G_TITLE
        sta GP+1
        ldy #0
        jmp FIELDTXT
DO_INTRO: jsr P2ONLY
        jsr CLOSEBLK
        stz CTX
        lda #<G_INTRO
        sta GP
        lda #>G_INTRO
        sta GP+1
        ldy #0
        jsr FIELDTXT
        lda #<G_INTRO       ; (ALL THE INTRO LINES TOGETHER)
        sta LASTF
        lda #>G_INTRO
        sta LASTF+1
        rts
DO_START: jsr P2ONLY
        jsr CLOSEBLK
        stz CTX
        lda #T_ROOM
        jsr GETSYM
        sta G_START
        jmp ENDLINE
DO_CARRY: jsr P2ONLY
        jsr CLOSEBLK
        stz CTX
        jsr GETBYTE
        sta G_CARRY
        jmp ENDLINE
DO_TREAS: jsr P2ONLY
        jsr CLOSEBLK
        stz CTX
        lda #T_ROOM
        jsr GETSYM
        sta G_TREAS
        jmp ENDLINE
DO_MAXSC: jsr P2ONLY
        jsr CLOSEBLK
        stz CTX
        jsr GETNUM
        lda TMP
        sta G_MAXSC
        lda TMP+1
        sta G_MAXSC+1
        jmp ENDLINE

DO_ROOM: jsr CLOSEBLK
        lda #C_ROOM
        sta CTX
        lda PASS
        cmp #2
        beq @2
        jsr NEXTW           ; PASS 1: A NEW NAME
        bcs @miss
        lda NROOM
        cmp #250
        bcs @many
        inc NROOM
        ldx NROOM
        lda #T_ROOM
        jsr SYMADD
        jmp ENDLINE
@2:     lda #T_ROOM
        jsr GETSYM
        sta CURR
        rts
@miss:  jsr ERROR
        .byte "THE ROOM'S NAME IS MISSING",0
@many:  jsr ERROR
        .byte "TOO MANY ROOMS (250 AT MOST)",0
DO_OBJ: jsr CLOSEBLK
        lda #C_OBJ
        sta CTX
        lda PASS
        cmp #2
        beq @2
        jsr NEXTW
        bcs @miss
        lda NOBJ
        cmp #250
        bcs @many
        inc NOBJ
        ldx NOBJ
        stx CURO
        lda #T_OBJ
        jsr SYMADD
        jmp ENDLINE
@2:     lda #T_OBJ
        jsr GETSYM
        sta CURO
        rts
@miss:  jsr ERROR
        .byte "THE OBJECT'S NAME IS MISSING",0
@many:  jsr ERROR
        .byte "TOO MANY OBJECTS (250 AT MOST)",0
DO_FLAG: jsr CLOSEBLK
        stz CTX
        lda PASS
        cmp #2
        beq @r
@l:     jsr NEXTW
        bcs @r
        lda NFLAG
        cmp #250
        bcs @many
        inc NFLAG
        ldx NFLAG
        lda #T_FLAG
        jsr SYMADD
        bra @l
@r:     rts
@many:  jsr ERROR
        .byte "TOO MANY FLAGS (250 AT MOST)",0
DO_CNT: jsr CLOSEBLK
        stz CTX
        lda PASS
        cmp #2
        beq @2
        jsr NEXTW
        bcs @miss
        lda NCNT
        cmp #250
        bcs @many
        inc NCNT
        ldx NCNT
        lda #T_CNT
        jmp SYMADD
@2:     lda #T_CNT          ; PASS 2: THE VALUE AT THE START
        jsr GETSYM
        jsr CNTPTR
        lda #0
        sta (ZCNT),y
        iny
        sta (ZCNT),y
        jsr SKIPSP
        bcs @r
        phy
        jsr GETNUM
        ply
        lda TMP+1
        sta (ZCNT),y
        dey
        lda TMP
        sta (ZCNT),y
        jmp ENDLINE
@r:     rts
@miss:  jsr ERROR
        .byte "THE COUNTER'S NAME IS MISSING",0
@many:  jsr ERROR
        .byte "TOO MANY COUNTERS (250 AT MOST)",0
; VERB WORD [MORE WORDS THAT MEAN THE SAME]
DO_VERB: jsr CLOSEBLK
        stz CTX
        lda PASS
        cmp #2
        beq @r
        jsr NEXTW
        bcs @miss
        jsr VFIND           ; A VERB ALREADY?  THEN THESE ARE MORE WORDS
        bcs @new
        cmp #W_VERB
        beq @old
        cmp #W_DIR
        beq @old
        jsr ERRW
        .byte "THAT WORD IS USED ALREADY, NOT AS A VERB",0
@new:   ldx NVERB
        beq @many
        inc NVERB
        lda #W_VERB
        sta TMP
        stx TMP+1
        jsr VADD
        bra @l
@old:   sta TMP             ; KIND AND VALUE FOR THE OTHER WORDS
        stx TMP+1
@l:     jsr NEXTW
        bcs @r
        jsr VFIND
        bcc @used
        lda TMP
        ldx TMP+1
        jsr VADD
        bra @l
@r:     rts
@miss:  jsr ERROR
        .byte "THE VERB IS MISSING",0
@many:  jsr ERROR
        .byte "TOO MANY VERBS",0
@used:  jsr ERRW
        .byte "THAT WORD IS USED ALREADY",0
DO_INCL: jsr CLOSEBLK
        stz CTX
        lda INCL
        beq @1
        jsr ERROR
        .byte "AN INCLUDED FILE CAN'T INCLUDE ANOTHER",0
@1:     ldx #0              ; THE NAME INTO LBUF FOR SETNAME
        jsr SKIPSP
        ldx LP
        ldy #0
@c:     lda LINE,x
        sta LBUF,y
        beq @2
        inx
        iny
        cpy #30
        bne @c
        lda #0
        sta LBUF,y
@2:     ldx #16             ; KEEP THE MAIN FILE'S PLACE
@k:     lda FNAME,x
        sta SVNAME,x
        dex
        bpl @k
        lda FTRK0
        sta SVT0
        lda FTRKN
        sta SVTN
        lda DEN
        sta SVDEN
        lda DEN+1
        sta SVDEN+1
        lda RDOFF
        sta SVOFF
        lda RDOFF+1
        sta SVOFF+1
        lda LNO
        sta SVLNO
        lda LNO+1
        sta SVLNO+1
        jsr SETNAME
        bcc @3
        jsr ERROR
        .byte "THE FILE'S NAME IS MISSING",0
@3:     inc INCL
        lda #$FF
        sta RDIDX
        jsr OPENSCR
        lda CTX
        pha
        jsr DOFILE
        pla
        jsr CLOSEBLK
        jsr UNINCL
        stz CTX
        rts
; BACK TO THE MAIN FILE
UNINCL: stz INCL
        ldx #16
@k:     lda SVNAME,x
        sta FNAME,x
        dex
        bpl @k
        lda SVT0
        sta FTRK0
        lda SVTN
        sta FTRKN
        lda SVDEN
        sta DEN
        lda SVDEN+1
        sta DEN+1
        lda SVOFF
        sta RDOFF
        lda SVOFF+1
        sta RDOFF+1
        lda SVLNO
        sta LNO
        lda SVLNO+1
        sta LNO+1
        lda #$FF
        sta RDIDX
        lda FDRV
        jmp SETDRV

; ---- ROOM LINES -------------------------------------------------------------
DO_NAME: jsr P2ONLY
        jsr NEEDRO
        ldy #0
        lda (GP),y
        iny
        ora (GP),y
        beq @1
        jsr ERROR
        .byte "THE NAME WAS GIVEN BEFORE",0
@1:     jsr TEXT
        jsr NEEDRO          ; (GP AGAIN: TEXT MAY HAVE USED IT)
        lda TMP2
        sta (GP)
        ldy #1
        lda TMP2+1
        sta (GP),y
        rts
DO_DESC: jsr P2ONLY
        jsr NEEDRO
        ldy #2
        jmp FIELDTXT
DO_EXAM: jsr P2ONLY
        jsr NEEDOBJ
        ldy #4
        jmp FIELDTXT
DO_DARK: jsr P2ONLY
        jsr NEEDROOM
        ldy #16
        lda (GP),y
        ora #1
        sta (GP),y
        jmp ENDLINE
; EXITS DIR ROOM  DIR ROOM ...
DO_EXITS: jsr P2ONLY
        jsr NEEDROOM
@l:     jsr NEXTW
        bcs @r
        jsr VFIND
        bcs @nd
        cmp #W_DIR
        bne @nd
        txa                 ; DIRECTION 1-12 -> +3..+14 IN THE RECORD
        clc
        adc #3
        pha
        lda #T_ROOM
        jsr GETSYM
        pha
        jsr RECR            ; (GP AGAIN)
        pla
        ply
        sta (GP),y
        bra @l
@r:     rts
@nd:    jsr ERRW
        .byte "THAT IS NOT A DIRECTION (N S E W NE NW SE SW U D IN OUT)",0

; ---- OBJECT LINES -----------------------------------------------------------
DO_WORDS: lda PASS          ; PASS 1 ADDS THE WORDS
        cmp #2
        bne @1
        jmp NEEDOBJ
@1:     lda CTX
        cmp #C_OBJ
        bne @r
@l:     jsr NEXTW
        bcs @r
        jsr VFIND           ; (A WORD MAY NAME SEVERAL OBJECTS, BUT
        bcs @new            ;  NOT BE A VERB OR SUCH TOO)
        cmp #W_NOUN
        beq @new
        jsr ERRW
        .byte "THAT WORD IS USED ALREADY, NOT FOR AN OBJECT",0
@new:   lda #W_NOUN
        ldx CURO
        jsr VADD
        bra @l
@r:     rts
DO_AT:  jsr P2ONLY
        jsr NEEDOBJ
        jsr GETLOC
        cmp #L_HERE
        beq ATBAD
SETLOC: ldy CURO
        dey
        sta (ZLOC),y
        jmp ENDLINE
ATBAD:  jsr ERROR
        .byte "AT NEEDS A ROOM, CARRIED OR NOWHERE",0
DO_CARRD: jsr P2ONLY
        jsr NEEDOBJ
        lda #L_CARR
        bra SETLOC
DO_FIXED: lda #OF_FIXED
OFLAG:  ldx PASS
        cpx #2
        bne @r
        pha
        jsr NEEDOBJ
        ldy #6
        pla
        ora (GP),y
        sta (GP),y
        jmp ENDLINE
@r:     rts
DO_SCEN: lda #OF_FIXED|OF_SCEN
        bra OFLAG
DO_LIGHT: lda #OF_LIGHT
        bra OFLAG
DO_LIT: jsr P2ONLY
        jsr NEEDOBJ
        ldy CURO
        dey
        lda #1
        sta (ZOST),y
        jmp ENDLINE
DO_TREA1: jsr P2ONLY
        jsr NEEDOBJ
        jsr GETBYTE
        ldy #7
        sta (GP),y
        jmp ENDLINE
DO_MOVES: jsr P2ONLY
        jsr NEEDOBJ
        jsr GETBYTE
        cmp #101
        bcc @1
        jsr ERROR
        .byte "MOVES IS A CHANCE: 0-100 (PER CENT)",0
@1:     ldy #8
        sta (GP),y
        jmp ENDLINE

;=====================================================================
; RULES
;=====================================================================
; ON VERB [OBJECT] [PREPOSITION] [OBJECT]
DO_ON:  jsr CLOSEBLK
        lda #C_RULE
        sta CTX
        jsr P2ONLY
        jsr NEXTW
        bcs @nov
        jsr VFIND
        bcs @nov2
        cmp #W_VERB
        beq @v
        cmp #W_DIR
        bne @nov2
@v:     txa
        jsr NEWRULE
@l:     jsr NEXTW           ; THE REST: OBJECTS AND A PREPOSITION
        bcs @r
        jsr SYMFIND         ; AN OBJECT BY ITS NAME?
        bcs @w
        cmp #T_OBJ
        bne @bad
        lda SNUM
        bra @obj
@w:     jsr VFIND           ; OR BY A WORD FOR IT
        bcs @bad
        cmp #W_SKIP
        beq @l
        cmp #W_NOUN
        beq @noun
        cmp #W_PREP
        beq @prep
        cmp #W_DIR          ; IN AND OUT
        bne @bad
        cpx #11
        bne @o
        ldx #1
        bra @prep
@o:     cpx #12
        bne @bad
        ldx #9
@prep:  ldy #4
        txa
        sta (RP),y
        bra @l
@noun:  txa
@obj:   ldy #3              ; THE FIRST OBJECT, OR THE SECOND?
        tax
        lda (RP),y
        beq @put
        ldy #5
@put:   txa
        sta (RP),y
        bra @l
@r:     rts
@nov:   jsr ERROR
        .byte "ON NEEDS A VERB",0
@nov2:  jsr ERRW
        .byte "THAT IS NOT A VERB (VERB ADDS ONE)",0
@bad:   jsr ERRW
        .byte "AFTER ON VERB, ONLY OBJECTS AND WORDS LIKE IN OR WITH",0
DO_EVERY: jsr CLOSEBLK
        lda #C_RULE
        sta CTX
        jsr P2ONLY
        lda #0
        jsr NEWRULE
        jmp ENDLINE
; START A RULE FOR VERB A AT HP:  NEXT(2) VERB OBJ1 PREP OBJ2
NEWRULE: pha
        lda LASTR+1         ; LINK THE ONE BEFORE TO THIS ONE
        bne @1
        lda HP
        sta G_RULES
        lda HP+1
        sta G_RULES+1
        bra @2
@1:     lda LASTR
        sta GP
        lda LASTR+1
        sta GP+1
        lda HP
        sta (GP)
        ldy #1
        lda HP+1
        sta (GP),y
@2:     lda HP
        sta LASTR
        sta RP
        lda HP+1
        sta LASTR+1
        sta RP+1
        lda #0
        jsr EMIT
        lda #0
        jsr EMIT
        pla
        jsr EMIT
        lda #0
        jsr EMIT
        lda #0
        jsr EMIT
        lda #0
        jsr EMIT
        lda #1
        sta ROPEN
        rts

; IF [NOT] CONDITION
DO_IF:  jsr P2ONLY
        jsr NEEDRULE
        stz NEG
        jsr NEXTW
        bcc :+
        jmp @miss
:
        lda #<S_NOT
        ldy #>S_NOT
        jsr ISWORD
        bne @1
        lda #$80
        sta NEG
        jsr NEXTW
        bcc :+
        jmp @miss
:
@1:     ldx #0              ; A CONDITION WORD?
@k:     lda CNDT,x
        beq @name
        sta GP
        lda CNDT+1,x
        sta GP+1
        lda GP              ; (ISWORD KEEPS X)
        ldy GP+1
        jsr ISWORD
        beq @go
        inx
        inx
        inx
        inx
        bra @k
@go:    lda CNDT+2,x
        sta GP
        lda CNDT+3,x
        sta GP+1
        jmp (GP)
@name:  jsr SYMFIND         ; A FLAG, COUNTER OR OBJECT
        bcs @unk
        cmp #T_FLAG
        beq @flag
        cmp #T_CNT
        beq @cnt
        cmp #T_OBJ
        bne :+
        jmp @obj
:
@unk:   jsr ERRW
        .byte "AFTER IF: A FLAG, A COUNTER, AN OBJECT OR AT, HERE, CARRIED...",0
@miss:  jsr ERROR
        .byte "THE CONDITION IS MISSING",0
@flag:  lda #5
        jsr OPN
        lda SNUM
        jsr EMIT
        jmp ENDLINE
@cnt:   lda SNUM            ; COUNTER = < > NUMBER
        pha
        jsr NEXTW
        bcs @op
        lda WLEN
        cmp #1
        bne @op
        lda WORD
        ldx #6
        cmp #'='
        beq @c1
        inx
        cmp #'<'
        beq @c1
        inx
        cmp #'>'
        bne @op
@c1:    txa
        jsr OPN
        pla
        jsr EMIT
        jsr GETNUM
        lda TMP
        jsr EMIT
        lda TMP+1
        jsr EMIT
        jmp ENDLINE
@op:    jsr ERROR
        .byte "A COUNTER NEEDS = < OR > AND A NUMBER (WITH SPACES)",0
@obj:   lda SNUM            ; OBJECT AT PLACE
        pha
        jsr NEXTW
        bcs @at
        lda #<KW_AT
        ldy #>KW_AT
        jsr ISWORD
        bne @at
        lda #4
        jsr OPN
        pla
        jsr EMIT
        jsr GETLOC
        jsr EMIT
        jmp ENDLINE
@at:    jsr ERROR
        .byte "AN OBJECT IN A CONDITION NEEDS AT AND A PLACE",0
S_NOT:  .byte "NOT",0
; EMIT CONDITION OPCODE A (WITH NOT)
OPN:    ora NEG
        jmp EMIT
CNDT:   .word KW_AT,   C_AT
        .word S_HERE,  C_HERE
        .word KW_CARRD,C_CARR
        .word S_INRM,  C_INRM
        .word S_NEAR,  C_NEAR
        .word S_CHNC,  C_CHNC
        .word KW_LIT,  C_LIT
        .word KW_DARK, C_DARK
        .word S_VIS,   C_VIS
        .byte 0
S_INRM: .byte "INROOM",0
S_NEAR: .byte "NEAR",0
S_CHNC: .byte "CHANCE",0
S_VIS:  .byte "VISITED",0
C_AT:   lda #1
CROOM:  jsr OPN
        lda #T_ROOM
CSYM:   jsr GETSYM
        jsr EMIT
        jmp ENDLINE
C_VIS:  lda #13
        bra CROOM
C_HERE: lda #2
COBJ:   jsr OPN
        lda #T_OBJ
        bra CSYM
C_CARR: lda #3
        bra COBJ
C_LIT:  lda #10
        bra COBJ
C_NEAR: lda #12
        bra COBJ
C_INRM: lda #14
        bra COBJ
C_CHNC: lda #9
        jsr OPN
        jsr GETBYTE
        jsr EMIT
        jmp ENDLINE
C_DARK: lda #11
        jsr OPN
        jmp ENDLINE

; ---- ACTIONS --------------------------------------------------------------
ACT:    ldx PASS            ; (THE START OF EACH ACTION LINE)
        cpx #2
        beq @2
        pla                 ; PASS 1: NOTHING TO DO
        pla
        rts
@2:     pha
        jsr NEEDRULE
        pla
        jmp EMIT
A_SAY:  lda #16
        jsr ACT
        jmp TEXT
A_SET:  lda #17
AFLAG:  jsr ACT
        lda #T_FLAG
ASYM:   jsr GETSYM
        jsr EMIT
        jmp ENDLINE
A_CLEAR: lda #18
        bra AFLAG
A_LET:  lda #19
ACNT:   jsr ACT
        lda #T_CNT
        jsr GETSYM
        jsr EMIT
        jsr GETNUM
        lda TMP
        jsr EMIT
        lda TMP+1
        jsr EMIT
        jmp ENDLINE
A_ADD:  lda #20
        bra ACNT
A_SUB:  lda #21
        bra ACNT
A_MOVE: lda #22
        jsr ACT
        lda #T_OBJ
        jsr GETSYM
        jsr EMIT
        jsr GETLOC
        jsr EMIT
        jmp ENDLINE
A_SWAP: lda #23
        jsr ACT
        lda #T_OBJ
        jsr GETSYM
        jsr EMIT
        lda #T_OBJ
        bra ASYM
A_GOTO: lda #24
        jsr ACT
        lda #T_ROOM
        bra ASYM
A_LON:  lda #25
AOBJ:   jsr ACT
        lda #T_OBJ
        bra ASYM
A_LOFF: lda #26
        bra AOBJ
A_SCORE: lda #27
        jsr ACT
        jsr GETNUM
        lda TMP
        jsr EMIT
        lda TMP+1
        jsr EMIT
        jmp ENDLINE
A_LOOK: lda #28
A0:     jsr ACT
        jmp ENDLINE
A_DIE:  lda #29
        bra A0
A_WIN:  lda #30
        bra A0
A_CONT: lda #31
        bra A0

;=====================================================================
; AFTER PASS 1: WHERE EVERYTHING GOES
;=====================================================================
LAYOUT: ldx #0              ; THE HEADER AND TABLES START EMPTY
        lda #<GAME
        sta GP
        lda #>GAME
        sta GP+1
@z:     lda #0              ; (CLEAR UP TO THE WORDS)
        sta (GP)
        inc GP
        bne @z1
        inc GP+1
@z1:    lda GP
        cmp VOCP
        lda GP+1
        sbc VOCP+1
        bcc @z
        lda NROOM
        bne @1
        jsr ERROR
        .byte "THERE ARE NO ROOMS",0
@1:     sta G_NROOM
        lda NOBJ
        sta G_NOBJ
        lda NFLAG
        sta G_NFLAG
        lda NCNT
        sta G_NCNT
        lda #1
        sta G_START
        lda #7
        sta G_CARRY
        lda #<(GAME+G_HDR)  ; THE ROOMS
        sta G_ROOMS
        lda #>(GAME+G_HDR)
        sta G_ROOMS+1
        lda NROOM           ; THE OBJECTS AFTER THEM
        jsr ROOMP           ; (GP = WHERE ROOM N+1 WOULD BE)
        lda GP
        clc
        adc #R_SIZE
        sta G_OBJS
        lda GP+1
        adc #0
        sta G_OBJS+1
        lda NOBJ            ; THE STATE AT THE START AFTER THEM
        inc a
        jsr OBJP
        lda GP
        sta G_INIT
        lda GP+1
        sta G_INIT+1
        lda G_INIT
        ldy G_INIT+1
        jsr SETPTRS
        clc                 ; AND THE TEXTS AND RULES AFTER THAT
        lda G_INIT
        adc G_SSIZE
        sta HP
        lda G_INIT+1
        adc G_SSIZE+1
        sta HP+1
        lda HP
        cmp VOCP
        lda HP+1
        sbc VOCP+1
        bcc @2
        jsr ERROR
        .byte "THE GAME IS TOO BIG FOR MEMORY",0
@2:     stz LASTR
        stz LASTR+1
        stz ROPEN
        stz CTX
        rts
; (OBJP FOR OBJECT 0 WOULD BE G_OBJS-12, SO OBJP(N+1) = THE END)

; AFTER PASS 2: CHECK, ADD UP THE TREASURES, MOVE THE WORDS DOWN
FINISH: lda #'A'
        sta G_MAGIC
        lda #'D'
        sta G_MAGIC+1
        lda #'V'
        sta G_MAGIC+2
        lda #'1'
        sta G_MAGIC+3
        lda G_INIT
        sta GP
        lda G_INIT+1
        sta GP+1
        lda G_START
        sta (GP)
        lda G_MAXSC         ; NO MAXSCORE: THE TREASURES ADD UP TO IT
        ora G_MAXSC+1
        bne @mv
        ldx NOBJ
        beq @mv
@t:     txa
        phx
        jsr OBJP
        plx
        ldy #7
        lda (GP),y
        clc
        adc G_MAXSC
        sta G_MAXSC
        bcc @t2
        inc G_MAXSC+1
@t2:    dex
        bne @t
@mv:    lda HP              ; THE WORDS GO AT THE END
        sta G_VOCAB
        sta GP
        lda HP+1
        sta G_VOCAB+1
        sta GP+1
        sec                 ; HOW MANY BYTES
        lda #<GAMEND
        sbc VOCP
        sta TMP
        lda #>GAMEND
        sbc VOCP+1
        sta TMP+1
        lda VOCP
        sta GP2
        lda VOCP+1
        sta GP2+1
        ldx #0              ; COUNT THEM TOO
        stz G_NVOC
        stz G_NVOC+1
@c:     lda TMP
        ora TMP+1
        beq @end
        lda (GP2)
        sta (GP)
        inc GP
        bne @c1
        inc GP+1
@c1:    inc GP2
        bne @c2
        inc GP2+1
@c2:    lda TMP
        bne @c3
        dec TMP+1
@c3:    dec TMP
        bra @c
@end:   lda GP
        sta G_END
        lda GP+1
        sta G_END+1
        sec                 ; WORDS = BYTES / 10
        lda G_END
        sbc G_VOCAB
        sta TMP
        lda G_END+1
        sbc G_VOCAB+1
        sta TMP+1
        jsr DIV10
        lda TMP
        sta G_NVOC
        lda TMP+1
        sta G_NVOC+1
        rts
