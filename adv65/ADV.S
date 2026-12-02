;=====================================================================
; ADV65 - AN ADVENTURE GAME CREATOR FOR THE SBC65 (FPGA, 48K)
;         UNDER THE OS-65D V3.3 ROM DOS.
;
; THE ADVENTURE IS WRITTEN AS A WP65 DOCUMENT (A SCRIPT OF ROOMS,
; OBJECTS, WORDS AND RULES).  ADV65 COMPILES IT INTO A GAME IN MEMORY,
; WHICH CAN BE PLAYED AT ONCE AND SAVED TO DISK AS A GAME FILE.
;
; BUILD:  ca65 --cpu 65C02 ADV.S -o ADV.o ; ld65 -C adv.cfg ADV.o -o ADV.BIN
; RUN:    HL (ADV65.HEX), GO 3B00.  SAVE: MS 3B00 6FFF ADV65
;
; MEMORY: $3B00 PROGRAM, $7000 TRACK BUFFER (AND DIRECTORY),
;         $7800 VARIABLES, $7B00 THE SCRIPT'S NAMES WHILE COMPILING /
;         THE GAME'S STATE WHILE PLAYING, $8400-$BFFF THE GAME.  ZERO PAGE $30-$AF.
;=====================================================================
        .setcpu "65C02"

ACIAS   = $C080
ACIAD   = $C081
DOCMD   = $E801
SETERR  = $E7FA
INBUF   = $E1
CMDPOS  = $2CE5
CMDLEN  = $2CED
CMDBUF  = $2E1E
DRIVE   = $265C             ; THE DOS'S CURRENT DRIVE (1-16 = A-P)

TRKBUF  = $7000             ; ONE TRACK (2K)
DIRB    = TRKBUF            ; THE DIRECTORY IS READ THERE TOO
SYMS    = $7B00             ; COMPILING: THE NAMES
SYMEND  = $8400
STATE   = $7B00             ; PLAYING: THE GAME'S STATE
GAME    = $8400             ; THE COMPILED GAME
GAMEND  = $C000

ZPBASE  = $30
ZPSIZE  = $80
CR      = $0D

; THE GAME'S HEADER
G_MAGIC = GAME+0            ; "ADV1"
G_NROOM = GAME+4
G_NOBJ  = GAME+5
G_NFLAG = GAME+6
G_NCNT  = GAME+7
G_START = GAME+8
G_CARRY = GAME+9
G_TREAS = GAME+10           ; THE ROOM TREASURES SCORE IN (0 = NONE)
G_MAXSC = GAME+11           ; (2)
G_TITLE = GAME+13           ; (2) TEXT
G_INTRO = GAME+15           ; (2) TEXT
G_ROOMS = GAME+17           ; (2) ROOM TABLE, 18 BYTES A ROOM
G_OBJS  = GAME+19           ; (2) OBJECT TABLE, 12 BYTES AN OBJECT
G_VOCAB = GAME+21           ; (2) WORDS, 7 BYTES EACH
G_NVOC  = GAME+23           ; (2)
G_RULES = GAME+25           ; (2) THE FIRST RULE (0 = NONE)
G_INIT  = GAME+27           ; (2) THE STATE AT THE START
G_SSIZE = GAME+29           ; (2)
G_END   = GAME+31           ; (2) THE END OF THE GAME DATA
G_HDR   = 33

; A ROOM:  +0 NAME  +2 DESC  +4 EXITS (12: N S E W NE NW SE SW U D IN OUT)
;          +16 FLAGS (BIT 0 DARK)
R_SIZE  = 18
; AN OBJECT: +0 NAME  +2 DESC  +4 EXAMINE  +6 FLAGS  +7 TREASURE POINTS
;          +8 MOVES (CHANCE %)
O_SIZE  = 12
OF_FIXED = 1
OF_SCEN  = 2
OF_LIGHT = 4
; A WORD: 5 LETTERS, TYPE, VALUE
W_VERB  = 1
W_NOUN  = 2                 ; VALUE = THE OBJECT
W_DIR   = 3                 ; VALUE = THE DIRECTION VERB, 1-12
W_PREP  = 4
W_SKIP  = 5                 ; THE, A, AN
W_ALL   = 6
W_THEN  = 7
; LOCATIONS
L_NONE  = 0
L_HERE  = $FE               ; (IN RULES: WHERE THE PLAYER IS)
L_CARR  = $FF
; THE STATE:  +0 ROOM  +1 TURNS(2)  +3 SCORE(2)  +5 OBJECT LOCATIONS,
;   OBJECT STATES (BIT 0 LIT), ROOMS VISITED (BITS), FLAGS, COUNTERS(2)
S_ROOM  = 0
S_TURNS = 1
S_SCORE = 3
S_OBJ   = 5

; BUILT-IN VERBS (1-12 ARE THE DIRECTIONS); THE SCRIPT'S OWN START AT 32
V_GO    = 13
V_GET   = 14
V_DROP  = 15
V_INV   = 16
V_LOOK  = 17
V_EXAM  = 18
V_SCORE = 19
V_SAVE  = 20
V_REST  = 21
V_QUIT  = 22
V_WAIT  = 23
V_OWN   = 32

        .zeropage
MP:     .res 2
GP:     .res 2
GP2:    .res 2
TP:     .res 2              ; TEXT BEING PRINTED
RP:     .res 2              ; RULE BEING RUN / CODE BEING WRITTEN
VP:     .res 2              ; WORDS
HP:     .res 2              ; COMPILING: THE NEXT FREE BYTE OF THE GAME
ZLOC:   .res 2              ; THE STATE'S PARTS
ZOST:   .res 2
ZVIS:   .res 2
ZFLG:   .res 2
ZCNT:   .res 2

        .import __BSS_RUN__:abs, __BSS_SIZE__:abs
        .assert __BSS_SIZE__ <= $300, error, "THE VARIABLES MUST FIT IN $7800-$7AFF"
        .code
        jmp START
WIDTH:  .byte 64            ; $3B03: SCREEN WIDTH FOR THE GAME'S TEXT

        .bss
ZPSAVE: .res ZPSIZE
SAVESP: .res 1
MAINSP: .res 1
PBK:    .res 1
CPOS:   .res 1
FNAME:  .res 16
FDRV:   .res 1              ; ITS DRIVE (1-16), RIGHT AFTER FNAME
ODRV:   .res 1              ; THE DRIVE WHEN ADV65 STARTED
FTRK0:  .res 1
FTRKN:  .res 1
GAMEOK: .res 1              ; A GAME IS IN MEMORY
TMP:    .res 2
TMP2:   .res 2
LBUF:   .res 82
LLEN:   .res 1
ERRSP:  .res 1              ; WHERE A DISK ERROR GOES BACK TO
ERRTO:  .res 2
SEED:   .res 2
CTRK:   .res 1
        .code

        .include "ADVIO.S"
        .include "ADVTXT.S"

;=====================================================================
; START, THE MENU AND QUIT
;=====================================================================
START:  ldx #0              ; CLEAR THE VARIABLES ($7800-$7AFF): A LOADED
@b:     stz __BSS_RUN__,x   ; PROGRAM FINDS WHATEVER WAS LEFT THERE (THE
        stz __BSS_RUN__+$100,x ; GAME ITSELF, AT GAME, IS KEPT)
        stz __BSS_RUN__+$200,x
        inx
        bne @b
        tsx
        stx SAVESP
        cld
        ldx #ZPSIZE-1
@z:     lda ZPBASE,x
        sta ZPSAVE,x
        dex
        bpl @z
        lda #<DSKERR
        ldy #>DSKERR
        jsr SETERR
        stz PBK
        lda DRIVE
        sta ODRV
        sta FDRV
        stz GAMEOK
        lda #$A5
        sta SEED
        sta SEED+1
        lda G_MAGIC         ; A GAME LEFT IN MEMORY FROM BEFORE?
        cmp #'A'
        bne MENU
        lda G_MAGIC+3
        cmp #'1'
        bne MENU
        lda G_MAGIC+1
        cmp #'D'
        bne MENU
        inc GAMEOK
MENU:   ldx SAVESP
        txs
        jsr NEWL
        jsr PRS
        .byte CR,"ADV65 - ADVENTURE CREATOR",CR
        .byte "C  COMPILE A SCRIPT (A WP65 DOCUMENT)",CR
        .byte "P  PLAY",CR
        .byte "L  LOAD A GAME",CR
        .byte "S  SAVE THE GAME",CR
        .byte "Q  QUIT TO THE DOS",CR,0
        lda GAMEOK
        beq @ng
        jsr PRS
        .byte "THE GAME IN MEMORY: ",0
        lda G_TITLE
        sta TP
        lda G_TITLE+1
        sta TP+1
        ora TP
        beq @nt
        jsr PRTXT
@nt:    jsr NEWL
        bra @k
@ng:    jsr PRS
        .byte "THERE IS NO GAME IN MEMORY",CR,0
@k:     jsr PRS
        .byte "> ",0
        jsr GETKEYU
        pha
        jsr OUTC
        jsr CRLF
        pla
        cmp #'C'
        bne @1
        jmp COMPILE
@1:     cmp #'P'
        bne @2
        jsr NEEDGAME
        jmp PLAY
@2:     cmp #'L'
        bne @3
        jmp LOADGAME
@3:     cmp #'S'
        bne @4
        jsr NEEDGAME
        jmp SAVEGAME
@4:     cmp #'Q'
        beq :+
        jmp MENU
:
QUIT:   lda ODRV            ; THE DOS GETS ITS OWN DRIVE BACK
        jsr SETDRV
        ldx #ZPSIZE-1
@z:     lda ZPSAVE,x
        sta ZPBASE,x
        dex
        bpl @z
        ldx SAVESP
        txs
        rts

NEEDGAME: lda GAMEOK
        bne @r
        jsr PRS
        .byte "THERE IS NO GAME - COMPILE A SCRIPT OR LOAD A GAME FIRST",CR,0
        jmp MENU
@r:     rts

; A DOS ERROR: BACK TO WHOEVER SET ERRTO (THE MENU IF NOBODY)
DSKERR: jsr NEWL
        jsr PRS
        .byte "DISK ERROR (IS THE NAME RIGHT? IS THE DISK FULL?)",CR,0
DSKBACK: ldx ERRSP
        beq @m
        txs
        jmp (ERRTO)
@m:     jmp MENU
; WHERE A DISK ERROR SHOULD GO: THE CALLER OF THE CALLER OF ONTRAP
; (A = LOW, Y = HIGH OF THE PLACE)
ONTRAP: sta ERRTO
        sty ERRTO+1
        tsx
        inx
        inx
        stx ERRSP
        rts
NOTRAP: stz ERRSP
        rts

;=====================================================================
; GAME FILES.  A GAME IS SAVED AS ONE 2K SECTOR (SECTOR 1) PER TRACK OF
; THE MEMORY FROM $8400 TO ITS END.
;=====================================================================
SAVEGAME:
        jsr PRS
        .byte "SAVE THE GAME AS: ",0
        jsr ASKNAME
        bcc @1
        jmp MENU
@1:     jsr NOTRAP
        lda FDRV
        jsr SETDRV
        lda G_END+1         ; TRACKS = (END - $8000 - 1) / 2048 + 1
        sec
        sbc #>GAME
        tax
        lda G_END
        bne @2
        dex
@2:     txa
        lsr a
        lsr a
        lsr a
        inc a
        sta TMP
        jsr MKFILE          ; "MS 0000 xxFF NAME"
        stz TMP2            ; TRACK INDEX
@w:     lda TMP2
        asl a
        asl a
        asl a
        clc
        adc #>GAME
        cmp #$BC            ; THE LAST 1K: VIA TRKBUF (NOT THE I/O AFTER IT)
        bne @w2
        jsr LASTUP
        lda #>TRKBUF
@w2:    jsr SATRK           ; SA TT,1=PAGE00/8
        inc TMP2
        lda TMP2
        cmp TMP
        bne @w
        jsr PRS
        .byte "SAVED",CR,0
        jmp MENU

LOADGAME:
        jsr PRS
        .byte "GAME TO LOAD: ",0
        jsr ASKNAME
        bcc @1
        jmp MENU
@1:     jsr NOTRAP
        stz GAMEOK
        lda FDRV
        jsr SETDRV
        jsr FINDFILE
        bcc @f
        jsr PRS
        .byte "THERE IS NO FILE OF THAT NAME",CR,0
        jmp MENU
@f:     lda FTRKN
        cmp #9
        bcs @bad
        stz TMP2
@l:     lda TMP2            ; CA PAGE00=TT,1
        asl a
        asl a
        asl a
        clc
        adc #>GAME
        ldx TMP2
        cmp #$BC            ; THE LAST 1K: VIA TRKBUF
        bne @l2
        lda #>TRKBUF
        jsr CATRK
        jsr LASTDN
        bra @l3
@l2:    jsr CATRK
@l3:    inc TMP2
        lda TMP2
        cmp FTRKN
        bne @l
        lda G_MAGIC
        cmp #'A'
        bne @bad
        lda G_MAGIC+1
        cmp #'D'
        bne @bad
        lda G_MAGIC+3
        cmp #'1'
        bne @bad
        inc GAMEOK
        jsr PRS
        .byte "LOADED",CR,0
        jmp MENU
@bad:   stz G_MAGIC
        jsr PRS
        .byte "THAT IS NOT AN ADV65 GAME",CR,0
        jmp MENU

; $BC00-$BFFF TO TRKBUF (LASTUP) OR BACK (LASTDN)
LASTUP: lda #$BC
        sta GP+1
        lda #>TRKBUF
        bra LAST1
LASTDN: lda #>TRKBUF
        sta GP+1
        lda #$BC
LAST1:  sta GP2+1
        stz GP
        stz GP2
        ldx #4
        ldy #0
@l:     lda (GP),y
        sta (GP2),y
        iny
        bne @l
        inc GP+1
        inc GP2+1
        dex
        bne @l
        rts

; ASK FOR A FILE NAME (B:NAME).  C=1 IF NONE
ASKNAME: jsr GETLINE
        jmp SETNAME

        .include "ADVC.S"
        .include "ADVP.S"
