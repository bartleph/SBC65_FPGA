;=====================================================================
; ASM65 - A FULL-SCREEN EDITOR AND 65C02 MACRO ASSEMBLER FOR THE
;         SBC65 (FPGA, 48K) UNDER THE OS-65D V3.3 ROM DOS.
;
; BUILD:  ./build.sh  (ca65/ld65; ASM.BIN AT $3B00 AND ASM65.HEX)
; RUN:    HL (ASM65.HEX), GO 3B00.  SAVE: MS 3B00 86DF ASM65, THEN MR ASM65
;
; MEMORY: $0200-$0AFF  ITS VARIABLES
;         $0B00-$12FF  ONE TRACK OF A FILE (AND THE DIRECTORY)
;         $1300-$21FF  FREE FOR YOUR CODE (ASSEMBLED INTO MEMORY)
;         $3B00-$86DF  THIS PROGRAM
;         $86E0-$86FF  THE SOURCE'S HEADER (KEPT WHILE ASM65 IS AWAY)
;         $8700-       THE SOURCE TEXT, GROWING UP
;              -$BFFF  THE SYMBOLS AND MACROS, GROWING DOWN (THE SPACE
;                      BETWEEN THEM IS FREE FOR YOUR CODE TOO)
;         ZERO PAGE $30-$AF (SAVED AT THE START, PUT BACK AT THE END)
;
; THE SOURCE IS KEPT AS LINES ENDING IN CR, AS THE OSI ASSEMBLER KEEPS
; IT BUT WITHOUT LINE NUMBERS: A BYTE $80-$FF REPEATS THE CHARACTER
; BEFORE IT 256-N MORE TIMES (SO RUNS OF SPACES TAKE 2 BYTES).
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
ASSYMP  = $2F83             ; THE OSI ASSEMBLER'S SYMBOL POINTER (BUG65)

TRKBUF  = $0B00             ; ONE TRACK (2K, ON A PAGE)
DIRB    = TRKBUF            ; THE DIRECTORY IS READ THERE TOO
TBEG    = $8700             ; THE SOURCE TEXT
TTOP    = $C000             ; THE TABLES GROW DOWN FROM HERE
MAXLN   = 32
LMAX    = 120               ; LONGEST LINE

ZPBASE  = $30
ZPSIZE  = $80
CR      = $0D
SW      = 80

K_UP    = $80
K_DN    = $81
K_RT    = $82
K_LF    = $83

        .zeropage
MP:     .res 2
GP:     .res 2
GP2:    .res 2
CURP:   .res 2              ; START OF THE CURSOR'S LINE IN THE TEXT
TOPP:   .res 2              ; START OF THE FIRST LINE ON THE SCREEN
LP:     .res 2              ; A LINE POINTER
SP2:    .res 2              ; SOURCE POINTER (ASSEMBLER)
TP:     .res 2              ; TABLE POINTER (SYMBOLS)
TP2:    .res 2
OP:     .res 2              ; OUTPUT POINTER
MV1:    .res 2              ; MOVES
MV2:    .res 2
MVN:    .res 2

        .segment "KEEP"     ; (NOT CLEARED: THE SOURCE STAYS IN MEMORY)
KMAGIC: .res 4              ; "ASM6"
TXTEND: .res 2              ; END OF THE TEXT (EXCLUSIVE)
KNAME:  .res 16             ; ITS FILE NAME
KDRV:   .res 1
KMODF:  .res 1
KSUM:   .res 2              ; A SUM OF THE TEXT WHEN ASM65 LAST LEFT

        .code
        jmp START
NLDEF:  .byte 24            ; $3B03: SCREEN LINES (24-32)
COLDEF: .byte 1             ; $3B04: 1 = SOURCE IN COLOUR (^K O)

        .bss
ZPSAVE: .res ZPSIZE
SAVESP: .res 1
MAINSP: .res 1
PBK:    .res 1
LCOUNT: .res 1
NLINES: .res 1
ROWS:   .res 1              ; TEXT ROWS (NLINES-2)
CPOS:   .res 1
FNAME:  .res 16
FDRV:   .res 1              ; ITS DRIVE (1-16), RIGHT AFTER FNAME
ODRV:   .res 1              ; THE DRIVE WHEN ASM65 STARTED
FTRK0:  .res 1
FTRKN:  .res 1
MSGP:   .res 2              ; A MESSAGE TO SHOW (0 = NONE)
TMP:    .res 2
TMP2:   .res 2
TMP3:   .res 2
LBUF:   .res LMAX+2         ; THE CURSOR'S LINE, AS TYPED
LLEN:   .res 1
NZ:     .res 1
        .code

        .include "ASMIO.S"
        .include "ASMED.S"
        .include "ASMFILE.S"
        .include "ASMX.S"
        .include "ASMA.S"
        .include "ASMOUT.S"
        .include "ASMOP.S"

;=====================================================================
; START AND QUIT
;=====================================================================
START:  lda #<__BSS_RUN__     ; CLEAR THE VARIABLES (WHATEVER RAN BEFORE
        sta GP              ; LEFT ITS DATA THERE)
        lda #>__BSS_RUN__
        sta GP+1
        ldx #>(__BSS_SIZE__+255)
        ldy #0
        tya
@b:     sta (GP),y
        iny
        bne @b
        inc GP+1
        dex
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
        lda NLDEF
        jsr SETLINES
        lda DRIVE
        sta ODRV
        sta FDRV
        lda #1
        sta INSM
        lda #$FF
        sta BLKB+1
        jsr KEPT            ; THE SOURCE FROM LAST TIME STILL THERE?
        bcc @k
        jsr NEWTEXT
        lda #<M_HELLO
        ldy #>M_HELLO
        bra @m
@k:     ldx #16             ; YES: ITS NAME TOO
@n:     lda KNAME,x
        sta FNAME,x
        dex
        bpl @n
        lda #<M_KEPT
        ldy #>M_KEPT
@m:     jsr SETMSG
        jsr GOTOP
        tsx
        stx MAINSP
        jsr FULLSCR
        jmp MAIN
M_HELLO: .byte "ASM65 - ^J HELP, ^KL LOAD, ^KA ASSEMBLE",0
M_KEPT:  .byte "ASM65 - THE SOURCE FROM LAST TIME IS STILL HERE",0

SETLINES:
        cmp #24
        bcs @1
        lda #24
@1:     cmp #MAXLN+1
        bcc @2
        lda #MAXLN
@2:     sta NLINES
        dec a
        dec a
        sta ROWS
        rts

; IS THE TEXT FROM LAST TIME STILL THERE?  C=0 YES
KEPT:   ldx #3
@m:     lda KMAGIC,x
        cmp MAGIC,x
        bne @no
        dex
        bpl @m
        lda TXTEND+1        ; TBEG < TXTEND <= TTOP
        cmp #>TBEG
        bcc @no
        cmp #>TTOP
        bcc @in
        bne @no
        lda TXTEND
        bne @no
@in:    lda TXTEND          ; THE LAST BYTE IS A CR
        sta GP
        lda TXTEND+1
        sta GP+1
        lda GP
        bne @d
        dec GP+1
@d:     dec GP
        lda (GP)
        cmp #CR
        bne @no
        lda TXTEND+1        ; AND THERE IS SOMETHING
        cmp #>TBEG
        bne @s
        lda TXTEND
        cmp #<TBEG+1
        bcc @no
@s:     jsr TXTSUM          ; AND NOTHING HAS WRITTEN OVER IT
        cmp KSUM
        bne @no
        cpx KSUM+1
        bne @no
        clc
        rts
@no:    sec
        rts
MAGIC:  .byte "ASM6"

QUIT:   jsr COMMIT
        lda KMODF
        beq @q
        jsr ASKKEY
        .byte "THE SOURCE HAS CHANGED.  SAVE IT FIRST?  (Y/N/ESC)",0
        cmp #'Y'
        bne @n
        jsr SAVESRC
        bra @q
@n:     cmp #'N'
        beq @q
        jmp MAIN
@q:     jsr EXPORT          ; SYMBOLS FOR BUG65 (IF THERE IS ROOM)
        lda ODRV            ; THE DOS GETS ITS OWN DRIVE BACK
        jsr SETDRV
        jsr CLS
        ldx #ZPSIZE-1
@z:     lda ZPSAVE,x
        sta ZPBASE,x
        dex
        bpl @z
        ldx SAVESP
        txs
        rts

; ERRORS: MESSAGE (A/Y), BACK TO EDITING
ERRMSG: jsr SETMSG
        jsr DOSCLR
        ldx MAINSP
        txs
        jsr FULLSCR
        jmp MAIN
DSKERR: jsr DOSCLR          ; THE DOS ERROR VECTOR
        lda ERRRET+1        ; SOMEONE WANTS DISK ERRORS BACK?
        beq @m
        ldx ERRSP
        txs
        jmp (ERRRET)
@m:     lda #<M_DISK
        ldy #>M_DISK
        bra ERRMSG
M_DISK: .byte "DISK ERROR (IS THE NAME RIGHT? IS THE DISK FULL?)",0
SETMSG: sta MSGP
        sty MSGP+1
        rts
        .bss
ERRRET: .res 2              ; WHERE A DISK ERROR GOES (0 = THE EDITOR)
ERRSP:  .res 1
        .code
DOSCLR: stz ERRRET+1
        rts

        .import __BSS_RUN__:abs, __BSS_SIZE__:abs
        .assert __BSS_SIZE__ <= $0900, error, "THE VARIABLES MUST FIT IN $0200-$0AFF"
