;***********************************************************************
;
;  Kim-1 MicroChess (c) 1976-2005 Peter Jennings, www.benlo.com
;
;***********************************************************************
; All rights reserved.
;
; Redistribution and use in source and binary forms, with or without
; modification, are permitted provided that the following conditions
; are met:
; 1. Redistributions of source code must retain the above copyright
;    notice, this list of conditions and the following disclaimer.
; 2. Redistributions in binary form must reproduce the above copyright
;    notice, this list of conditions and the following disclaimer in the
;    documentation and/or other materials provided with the distribution.
; 3. The name of the author may not be used to endorse or promote products
;    derived from this software without specific prior written permission.
;
; THIS SOFTWARE IS PROVIDED BY THE AUTHOR ''AS IS'' AND ANY EXPRESS OR
; IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES
; OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED.
; IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT, INDIRECT,
; INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT
; NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
; DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
; THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
; (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF
; THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
;
; Modified by Daryl Rictor to work over a serial terminal connection,
; August 2002.
; Updated with corrections to earlier OCR errors by Bill Forster,
; August 2005.
;
; SBC65 FPGA version, December 2026: runs from the DOS at $3B00 and
; returns to it on Q (zero page $50-$FF and the stack are put back),
; console through the ACIA at $C080, ANSI colour board.
; Build:  ca65 --cpu 65C02 CHESS.S && ld65 -C chess.cfg -o CHESS.BIN CHESS.o
;***********************************************************************

ACIAS   = $C080             ; ACIA STATUS: BIT 0 = KEY WAITING, BIT 1 = TX FREE
ACIAD   = $C081

; ---- page zero variables (as on the KIM) ----------------------------
BOARD   = $50
BK      = $60
PIECE   = $B0
SQUARE  = $B1
SP2     = $B2
SP1     = $B3
INCHEK  = $B4
STATE   = $B5
MOVEN   = $B6
REV     = $B7
OMOVE   = $DC
WCAP0   = $DD
COUNT   = $DE
BCAP2   = $DE
WCAP2   = $DF
BCAP1   = $E0
WCAP1   = $E1
BCAP0   = $E2
MOB     = $E3
MAXC    = $E4
CC      = $E5
PCAP    = $E6
BMOB    = $E3
BMAXC   = $E4
BMCC    = $E5
BMAXP   = $E6
XMAXC   = $E8
WMOB    = $EB
WMAXC   = $EC
WCC     = $ED
WMAXP   = $EE
PMOB    = $EF
PMAXC   = $F0
PCC     = $F1
PCP     = $F2
OLDKY   = $F3
BESTP   = $FB
BESTV   = $FA
BESTM   = $F9
DIS1    = $FB
DIS2    = $FA
DIS3    = $F9
TEMP    = $FC
SPTR    = $FD               ; (2) STRING POINTER FOR PRS

MARGIN  = 8                 ; SPACES AT THE LEFT OF EVERY LINE
ZPBASE  = $50               ; ALL OF $50-$FF IS SAVED AND PUT BACK
ZPSIZE  = $B0

        .setcpu "65C02"
        .code

START:  tsx                 ; THE DOS'S STACK - WE RETURN TO IT ON Q
        stx ENTSP
        cld
        ldx #0              ; ($B0 BYTES - TOO MANY FOR A DEX/BPL LOOP)
@z:     lda ZPBASE,x
        sta ZPSAVE,x
        inx
        cpx #ZPSIZE
        bne @z
        lda #$00            ; REVERSE TOGGLE
        sta REV
        ldx #$1F            ; START WITH THE BOARD SET UP
@w:     lda SETW,x
        sta BOARD,x
        dex
        bpl @w
        ldx #$1B
        stx OMOVE
        lda #$CC
        sta DIS1
        sta DIS2
        sta DIS3

CHESS:  cld                 ; INITIALIZE
        ldx ENTSP           ; TWO STACKS (MAIN ONE BELOW THE DOS'S)
        txs
        ldx #$80            ; (THE KIM USED $C8; HERE THE DOS'S STACK
        stx SP2             ;  IS ABOVE OURS, SO MORE ROOM IS LEFT)
;
;       DISPLAY THE BOARD AND GET A KEY
;
OUT:    jsr POUT            ; DISPLAY AND
        jsr KIN             ; GET INPUT
;
        cmp #$43            ; [C]
        bne NOSET           ; SET UP
        ldx #$1F            ; BOARD
WHSET:  lda SETW,x          ; FROM
        sta BOARD,x         ; SETW
        dex
        bpl WHSET
        ldx #$1B            ; *ADDED
        stx OMOVE           ; INITS TO $FF
        lda #$CC            ; DISPLAY CCC
        bne CLDSP
;
NOSET:  cmp #$45            ; [E]
        bne NOREV           ; REVERSE
        jsr REVERSE         ; BOARD IS
        sec
        lda #$01
        sbc REV
        sta REV             ; TOGGLE REV FLAG
        lda #$EE            ; IS
        bne CLDSP
;
NOREV:  cmp #$40            ; [P]
        bne NOGO            ; PLAY CHESS
        jsr GO
CLDSP:  sta DIS1            ; DISPLAY
        sta DIS2            ; ACROSS
        sta DIS3            ; DISPLAY
        bne CHESS
;
NOGO:   cmp #$0D            ; [ENTER]
        bne NOMV            ; MOVE MAN
        jsr MOVE            ; AS ENTERED
        jmp DISP
NOMV:   cmp #$41            ; [Q] (Q AND $4F)
        beq DONE            ; QUIT
        jmp INPUT           ; PROCESS MOVE

DONE:   jsr PRS             ; COLOURS OFF, CURSOR BELOW
        .byte $1B,"[0m",$0D,$0A,0
        ldx #0              ; THE DOS'S ZERO PAGE BACK
@z:     lda ZPSAVE,x
        sta ZPBASE,x
        inx
        cpx #ZPSIZE
        bne @z
        ldx ENTSP
        txs
        rts                 ; BACK TO THE DOS
;
;       THE ROUTINE JANUS DIRECTS THE
;       ANALYSIS BY DETERMINING WHAT
;       SHOULD OCCUR AFTER EACH MOVE
;       GENERATED BY GNM
;
JANUS:  ldx STATE
        bmi NOCOUNT
;
;       THIS ROUTINE COUNTS OCCURRENCES
;       IT DEPENDS UPON STATE TO INDEX
;       THE CORRECT COUNTERS
;
COUNTS: lda PIECE
        beq OVER            ; IF STATE=8
        cpx #$08            ; DO NOT COUNT
        bne OVER            ; BLK MAX CAP
        cmp BMAXP           ; MOVES FOR
        beq XRT             ; WHITE
;
OVER:   inc MOB,x           ; MOBILITY
        cmp #$01            ;  + QUEEN
        bne NOQ             ; FOR TWO
        inc MOB,x
;
NOQ:    bvc NOCAP
        ldy #$0F            ; CALCULATE
        lda SQUARE          ; POINTS
ELOOP:  cmp BK,y            ; CAPTURED
        beq FOUN            ; BY THIS
        dey                 ; MOVE
        bpl ELOOP
FOUN:   lda POINTS,y
        cmp MAXC,x
        bcc LESS            ; SAVE IF
        sty PCAP,x          ; BEST THIS
        sta MAXC,x          ; STATE
;
LESS:   clc
        php                 ; ADD TO
        adc CC,x            ; CAPTURE
        sta CC,x            ; COUNTS
        plp
;
NOCAP:  cpx #$04
        beq ON4
        bmi TREE            ; (=00 ONLY)
XRT:    rts
;
;      GENERATE FURTHER MOVES FOR COUNT
;      AND ANALYSIS
;
ON4:    lda XMAXC           ; SAVE ACTUAL
        sta WCAP0           ; CAPTURE
        lda #$00            ; STATE=0
        sta STATE
        jsr MOVE            ; GENERATE
        jsr REVERSE         ; IMMEDIATE
        jsr GNMZ            ; REPLY MOVES
        jsr REVERSE
;
        lda #$08            ; STATE=8
        sta STATE           ; GENERATE
        jsr UMOVE           ; MOVES
;
        jmp STRATGY         ; FINAL EVALUATION
NOCOUNT:
        cpx #$F9
        bne TREE
;
;      DETERMINE IF THE KING CAN BE
;      TAKEN, USED BY CHKCHK
;
        lda BK              ; IS KING
        cmp SQUARE          ; IN CHECK?
        bne RETJ            ; SET INCHEK=0
        lda #$00            ; IF IT IS
        sta INCHEK
RETJ:   rts
;
;      IF A PIECE HAS BEEN CAPTURED BY
;      A TRIAL MOVE, GENERATE REPLIES &
;      EVALUATE THE EXCHANGE GAIN/LOSS
;
TREE:   bvc RETJ            ; NO CAP
        ldy #$07            ; (PIECES)
        lda SQUARE
LOOPX:  cmp BK,y
        beq FOUNX
        dey
        beq RETJ            ; (KING)
        bpl LOOPX           ; SAVE
FOUNX:  lda POINTS,y        ; BEST CAP
        cmp BCAP0,x         ; AT THIS
        bcc NOMAX           ; LEVEL
        sta BCAP0,x
NOMAX:  dec STATE
        lda #$FB            ; IF STATE=FB
        cmp STATE           ; TIME TO TURN
        beq UPTREE          ; AROUND
        jsr GENRM           ; GENERATE FURTHER
UPTREE: inc STATE           ; CAPTURES
        rts
;
;      THE PLAYER'S MOVE IS INPUT
;
INPUT:  cmp #$08            ; NOT A LEGAL
        bcs ERROR           ; SQUARE #
        jsr DISMV
DISP:   ldx #$1F
SEARCH: lda BOARD,x
        cmp DIS2
        beq HERE            ; DISPLAY
        dex                 ; PIECE AT
        bpl SEARCH          ; FROM
HERE:   stx DIS1            ; SQUARE
        stx PIECE
ERROR:  jmp CHESS
;
;      GENERATE ALL MOVES FOR ONE
;      SIDE, CALL JANUS AFTER EACH
;      ONE FOR NEXT STEP
;
GNMZ:   ldx #$10            ; CLEAR
GNMX:   lda #$00            ; COUNTERS
CLEAR:  sta COUNT,x
        dex
        bpl CLEAR
;
GNM:    lda #$10            ; SET UP
        sta PIECE           ; PIECE
NEWP:   dec PIECE           ; NEW PIECE
        bpl NEX             ; ALL DONE?
        rts
;
NEX:    jsr RESET           ; READY
        ldy PIECE           ; GET PIECE
        ldx #$08
        stx MOVEN           ; COMMON START
        cpy #$08            ; WHAT IS IT?
        bpl PAWN            ; PAWN
        cpy #$06
        bpl KNIGHT          ; KNIGHT
        cpy #$04
        bpl BISHOP          ; BISHOP
        cpy #$01
        beq QUEEN           ; QUEEN
        bpl ROOK            ; ROOK
;
KING:   jsr SNGMV           ; MUST BE KING!
        bne KING            ; MOVES
        beq NEWP            ; 8 TO 1
QUEEN:  jsr LINE
        bne QUEEN           ; MOVES
        beq NEWP            ; 8 TO 1
;
ROOK:   ldx #$04
        stx MOVEN           ; MOVES
AGNR:   jsr LINE            ; 4 TO 1
        bne AGNR
        beq NEWP
;
BISHOP: jsr LINE
        lda MOVEN           ; MOVES
        cmp #$04            ; 8 TO 5
        bne BISHOP
        beq NEWP
;
KNIGHT: ldx #$10
        stx MOVEN           ; MOVES
AGNN:   jsr SNGMV           ; 16 TO 9
        lda MOVEN
        cmp #$08
        bne AGNN
        beq NEWP
;
PAWN:   ldx #$06
        stx MOVEN
P1:     jsr CMOVE           ; RIGHT CAP?
        bvc P2
        bmi P2
        jsr JANUS           ; YES
P2:     jsr RESET
        dec MOVEN           ; LEFT CAP?
        lda MOVEN
        cmp #$05
        beq P1
P3:     jsr CMOVE           ; AHEAD
        bvs NEWP            ; ILLEGAL
        bmi NEWP
        jsr JANUS
        lda SQUARE          ; GETS TO
        and #$F0            ; 3RD RANK?
        cmp #$20
        beq P3              ; DO DOUBLE
        jmp NEWP
;
;      CALCULATE SINGLE STEP MOVES
;      FOR K,N
;
SNGMV:  jsr CMOVE           ; CALC MOVE
        bmi ILL1            ; -IF LEGAL
        jsr JANUS           ; -EVALUATE
ILL1:   jsr RESET
        dec MOVEN
        rts
;
;     CALCULATE ALL MOVES DOWN A
;     STRAIGHT LINE FOR Q,B,R
;
LINE:   jsr CMOVE           ; CALC MOVE
        bcc OVL             ; NO CHK
        bvc LINE            ; NOCAP
OVL:    bmi ILL             ; RETURN
        php
        jsr JANUS           ; EVALUATE POSN
        plp
        bvc LINE            ; NOT A CAP
ILL:    jsr RESET           ; LINE STOPPED
        dec MOVEN           ; NEXT DIR
        rts
;
;      EXCHANGE SIDES FOR REPLY
;      ANALYSIS
;
REVERSE:
        ldx #$0F
ETC:    sec
        ldy BK,x            ; SUBTRACT
        lda #$77            ; POSITION
        sbc BOARD,x         ; FROM 77
        sta BK,x
        sty BOARD,x         ; AND
        sec
        lda #$77            ; EXCHANGE
        sbc BOARD,x         ; PIECES
        sta BOARD,x
        dex
        bpl ETC
        rts
;
;        CMOVE CALCULATES THE TO SQUARE
;        USING SQUARE AND THE MOVE
;        TABLE. FLAGS SET AS FOLLOWS:
;        N - ILLEGAL MOVE
;        V - CAPTURE (LEGAL UNLESS IN CH)
;        C - ILLEGAL BECAUSE OF CHECK
;       [MY THANKS TO JIM BUTTERFIELD
;        WHO WROTE THIS MORE EFFICIENT
;        VERSION OF CMOVE]
;
CMOVE:  lda SQUARE          ; GET SQUARE
        ldx MOVEN           ; MOVE POINTER
        clc
        adc MOVEX,x         ; MOVE LIST
        sta SQUARE          ; NEW POS'N
        and #$88
        bne ILLEGAL         ; OFF BOARD
        lda SQUARE
;
        ldx #$20
LOOP:   dex                 ; IS TO
        bmi NO              ; SQUARE
        cmp BOARD,x         ; OCCUPIED?
        bne LOOP
;
        cpx #$10            ; BY SELF?
        bmi ILLEGAL
;
        lda #$7F            ; MUST BE CAP!
        adc #$01            ; SET V FLAG
        bvs SPX             ; (JMP)
;
NO:     clv                 ; NO CAPTURE
;
SPX:    lda STATE           ; SHOULD WE
        bmi RETL            ; DO THE
        cmp #$08            ; CHECK CHECK?
        bpl RETL
;
;        CHKCHK REVERSES SIDES
;        AND LOOKS FOR A KING
;        CAPTURE TO INDICATE
;        ILLEGAL MOVE BECAUSE OF
;        CHECK. SINCE THIS IS
;        TIME CONSUMING, IT IS NOT
;        ALWAYS DONE
;
CHKCHK: pha                 ; STATE
        php
        lda #$F9
        sta STATE           ; GENERATE
        sta INCHEK          ; ALL REPLY
        jsr MOVE            ; MOVES TO
        jsr REVERSE         ; SEE IF KING
        jsr GNM             ; IS IN
        jsr RUM             ; CHECK
        plp
        pla
        sta STATE
        lda INCHEK
        bmi RETL            ; NO - SAFE
        sec                 ; YES - IN CHK
        lda #$FF
        rts
;
RETL:   clc                 ; LEGAL
        lda #$00            ; RETURN
        rts
;
ILLEGAL:
        lda #$FF
        clc                 ; ILLEGAL
        clv                 ; RETURN
        rts
;
;       REPLACE PIECE ON CORRECT SQUARE
;
RESET:  ldx PIECE           ; GET LOGAT
        lda BOARD,x         ; FOR PIECE
        sta SQUARE          ; FROM BOARD
        rts
;
GENRM:  jsr MOVE            ; MAKE MOVE
GENR2:  jsr REVERSE         ; REVERSE BOARD
        jsr GNM             ; GENERATE MOVES
RUM:    jsr REVERSE         ; REVERSE BACK
;
;       ROUTINE TO UNMAKE A MOVE MADE BY
;       MOVE
;
UMOVE:  tsx                 ; UNMAKE MOVE
        stx SP1
        ldx SP2             ; EXCHANGE
        txs                 ; STACKS
        pla                 ; MOVEN
        sta MOVEN
        pla                 ; CAPTURED
        sta PIECE           ; PIECE
        tax
        pla                 ; FROM SQUARE
        sta BOARD,x
        pla                 ; PIECE
        tax
        pla                 ; TO SQUARE
        sta SQUARE
        sta BOARD,x
        jmp STRV
;
;       THIS ROUTINE MOVES PIECE
;       TO SQUARE, PARAMETERS
;       ARE SAVED IN A STACK TO UNMAKE
;       THE MOVE LATER
;
MOVE:   tsx
        stx SP1             ; SWITCH
        ldx SP2             ; STACKS
        txs
        lda SQUARE
        pha                 ; TO SQUARE
        tay
        ldx #$1F
CHECK:  cmp BOARD,x         ; CHECK FOR
        beq TAKE            ; CAPTURE
        dex
        bpl CHECK
TAKE:   lda #$CC
        sta BOARD,x
        txa                 ; CAPTURED
        pha                 ; PIECE
        ldx PIECE
        lda BOARD,x
        sty BOARD,x         ; FROM
        pha                 ; SQUARE
        txa
        pha                 ; PIECE
        lda MOVEN
        pha                 ; MOVEN
STRV:   tsx
        stx SP2             ; SWITCH
        ldx SP1             ; STACKS
        txs                 ; BACK
        rts
;
;       CONTINUATION OF SUB STRATGY
;       -CHECKS FOR CHECK OR CHECKMATE
;       AND ASSIGNS VALUE TO MOVE
;
CKMATE: ldx BMAXC           ; CAN BLK CAP   (LDX - FORSTER'S CORRECTION)
        cpx POINTS          ; MY KING?
        bne NOCHEK
        lda #$00            ; GULP!
        beq RETV            ; DUMB MOVE!
;
NOCHEK: ldx BMOB            ; IS BLACK
        bne RETV            ; UNABLE TO
        ldx WMAXP           ; MOVE AND
        bne RETV            ; KING IN CH?
        lda #$FF            ; YES! MATE
;
RETV:   ldx #$04            ; RESTORE
        stx STATE           ; STATE=4
;
;       THE VALUE OF THE MOVE (IN ACCU)
;       IS COMPARED TO THE BEST MOVE AND
;       REPLACES IT IF IT IS BETTER
;
PUSH:   cmp BESTV           ; IS THIS BEST
        bcc RETP            ; MOVE SO FAR?
        beq RETP
        sta BESTV           ; YES!
        lda PIECE           ; SAVE IT
        sta BESTP
        lda SQUARE
        sta BESTM           ; FLASH DISPLAY
RETP:   lda #'.'            ; PRINT . WHILE THINKING
        jmp OUTC
;
;       MAIN PROGRAM TO PLAY CHESS
;       PLAY FROM OPENING OR THINK
;
GO:     ldx OMOVE           ; OPENING?
        bmi NOOPEN          ; -NO
        lda DIS3            ; -YES WAS
        cmp OPNING,x        ; OPPONENT'S
        bne OEND            ; MOVE OK?
        dex
        lda OPNING,x        ; GET NEXT
        sta DIS1            ; CANNED
        dex                 ; OPENING MOVE
        lda OPNING,x
        sta DIS3            ; DISPLAY IT
        dex
        stx OMOVE           ; MOVE IT
        bne MV2             ; (JMP)
;
OEND:   lda #$FF            ; STOP CANNED MOVES
        sta OMOVE           ; FLAG OPENING
NOOPEN: ldx #$0C            ; FINISHED
        stx STATE           ; STATE=C
        stx BESTV           ; CLEAR BESTV
        ldx #$14            ; GENERATE P
        jsr GNMX            ; MOVES
;
        ldx #$04            ; STATE=4
        stx STATE           ; GENERATE AND
        jsr GNMZ            ; TEST AVAILABLE
;
;       MOVES
;
        ldx BESTV           ; GET BEST MOVE
        cpx #$0F            ; IF NONE
        bcc MATE            ; OH OH!
;
MV2:    ldx BESTP           ; MOVE
        lda BOARD,x         ; THE
        sta BESTV           ; BEST
        stx PIECE           ; MOVE
        lda BESTM
        sta SQUARE          ; AND DISPLAY
        jsr MOVE            ; IT
        jmp CHESS
;
MATE:   lda #$FF            ; RESIGN
        rts                 ; OR STALEMATE
;
;       SUBROUTINE TO ENTER THE
;       PLAYER'S MOVE
;
DISMV:  ldx #$04            ; ROTATE
DROL:   asl DIS3            ; KEY
        rol DIS2            ; INTO
        dex                 ; DISPLAY
        bne DROL
        ora DIS3
        sta DIS3
        sta SQUARE
        rts
;
;       THE FOLLOWING SUBROUTINE ASSIGNS
;       A VALUE TO THE MOVE UNDER
;       CONSIDERATION AND RETURNS IT IN
;       THE ACCUMULATOR
;
STRATGY:
        clc
        lda #$80
        adc WMOB            ; PARAMETERS
        adc WMAXC           ; WITH WEIGHT
        adc WCC             ; OF 0.25
        adc WCAP1
        adc WCAP2
        sec
        sbc PMAXC
        sbc PCC
        sbc BCAP0
        sbc BCAP1
        sbc BCAP2
        sbc PMOB
        sbc BMOB
        bcs POS             ; UNDERFLOW
        lda #$00            ; PREVENTION
POS:    lsr a
        clc                 ; **************
        adc #$40
        adc WMAXC           ; PARAMETERS
        adc WCC             ; WITH WEIGHT
        sec                 ; OF 0.5
        sbc BMAXC
        lsr a               ; **************
        clc
        adc #$90
        adc WCAP0           ; PARAMETERS
        adc WCAP0           ; WITH WEIGHT
        adc WCAP0           ; OF 1.0
        adc WCAP0
        adc WCAP1
        sec                 ; [UNDER OR OVER-
        sbc BMAXC           ; FLOW MAY OCCUR
        sbc BMAXC           ; FROM THIS
        sbc BMCC            ; SECTION]
        sbc BMCC
        sbc BCAP1
        ldx SQUARE          ; ***************
        cpx #$33
        beq POSN            ; POSITION
        cpx #$34            ; BONUS FOR
        beq POSN            ; MOVE TO
        cpx #$22            ; CENTRE
        beq POSN            ; OR
        cpx #$25            ; OUT OF
        beq POSN            ; BACK RANK
        ldx PIECE
        beq NOPOSN
        ldy BOARD,x
        cpy #$10
        bpl NOPOSN
POSN:   clc
        adc #$02
NOPOSN: jmp CKMATE          ; CONTINUE

;-----------------------------------------------------------------
; THE BOARD ON THE TERMINAL (AFTER DARYL RICTOR'S), IN COLOUR:
; LIGHT SQUARES CYAN, DARK SQUARES BLUE, W PIECES BRIGHT WHITE,
; B PIECES BRIGHT RED. A TERMINAL WITHOUT COLOUR STILL SHOWS "**"
; ON THE DARK SQUARES.
;
POUT:   jsr PRS             ; CLEAR THE SCREEN, HOME
        .byte $1B,"[0m",$1B,"[2J",$1B,"[H",0
        jsr POUT9           ; A BLANK LINE AT THE TOP, THEN THE MARGIN
        jsr PRS
        .byte $1B,"[1;93m","MicroChess (c) 1976-2005 Peter Jennings, www.benlo.com"
        .byte $1B,"[0m",0
        jsr POUT9
        jsr POUT9
        jsr POUT10          ; COLUMN LABELS
        ldy #$00            ; INIT BOARD LOCATION
        jsr POUT5           ; BOARD HORIZONTAL EDGE
POUT1:  lda #'|'            ; LEFT EDGE
        jsr OUTC
        ldx #$1F
POUT2:  tya                 ; SCAN THE PIECES FOR THIS SQUARE
        cmp BOARD,x
        beq POUT4           ; FOUND ONE
        dex
        bpl POUT2
        jsr SQCOL           ; EMPTY: SQUARE COLOUR, A=0 LIGHT
        bne @dark
        lda #' '
        bra @two
@dark:  jsr PRS             ; DARK: "**" IN THE SQUARE'S OWN COLOUR
        .byte $1B,"[34m",0
        lda #'*'
@two:   jsr OUTC
        jsr OUTC
POUT3:  jsr PRS             ; COLOURS OFF
        .byte $1B,"[0m",0
        iny
        tya
        and #$08            ; END OF THE ROW?
        beq POUT1
        lda #'|'            ; RIGHT EDGE
        jsr OUTC
        jsr POUT12          ; ROW NUMBER
        jsr POUT9           ; CRLF
        jsr POUT5           ; EDGE
        clc
        tya
        adc #$08            ; NEXT ROW
        tay
        cpy #$80            ; LAST ROW?
        beq POUT8
        bne POUT1

POUT4:  jsr SQCOL           ; A PIECE: SQUARE COLOUR
        lda REV             ; ITS SIDE'S LETTER
        beq POUT41
        lda CPL+16,x
        bne POUT42
POUT41: lda CPL,x
POUT42: pha
        cmp #'W'
        beq @w
        jsr PRS
        .byte $1B,"[1;91m",0
        bra @p
@w:     jsr PRS
        .byte $1B,"[1;97m",0
@p:     pla
        jsr OUTC
        lda CPH,x
        jsr OUTC
        bra POUT3

; SQUARE Y'S BACKGROUND; A = 0 (Z) LIGHT, 1 DARK. KEEPS X AND Y.
SQCOL:  tya
        and #$01            ; COLUMN ODD/EVEN
        sta TEMP
        tya
        lsr a
        lsr a
        lsr a
        lsr a
        and #$01            ; ROW ODD/EVEN
        clc
        adc TEMP
        and #$01            ; EVEN = LIGHT, SO EACH PLAYER HAS A LIGHT
        beq @light          ; SQUARE ON HIS RIGHT (THE KIM LISTING HAD IT
        jsr PRS             ; THE OTHER WAY ROUND)
        .byte $1B,"[44m",0
        lda #1
        rts
@light: jsr PRS
        .byte $1B,"[46m",0
        lda #0
        rts

POUT5:  phx                 ; "-----...-----"
        ldx #$19
        lda #'-'
POUT6:  jsr OUTC
        dex
        bne POUT6
        plx
        jmp POUT9

POUT8:  jsr POUT10          ; COLUMN LABELS, THE KIM DISPLAY, HELP
        jsr POUT9
        jsr PRS
        .byte " Display:  ",$1B,"[1;92m",0
        lda DIS1
        jsr HEXOUT
        lda #' '
        jsr OUTC
        lda DIS2
        jsr HEXOUT
        lda #' '
        jsr OUTC
        lda DIS3
        jsr HEXOUT
        jsr PRS
        .byte $1B,"[0m","   (piece  from  to)",0
        jsr POUT9
        jsr POUT9
        jsr PRS
        .byte " C new game   P computer moves   E swap sides   Q quit",0
        jsr POUT9
        jsr PRS
        .byte " Your move: from row,col to row,col (e.g. 6343), then Enter",0
        jsr POUT9
POUT9:  lda #$0D            ; NEW LINE, THEN THE LEFT MARGIN
        jsr OUTC
        lda #$0A
        jsr OUTC
        phx
        ldx #MARGIN
        lda #' '
@m:     jsr OUTC
        dex
        bne @m
        plx
        rts

POUT10: ldx #$00            ; THE COLUMN LABELS 00 01 02 ... 07
POUT11: lda #$20
        jsr OUTC
        txa
        jsr HEXOUT
        inx
        cpx #$08
        bne POUT11
        beq POUT9

POUT12: tya
        and #$70
        jmp HEXOUT

KIN:    lda #'?'
        jsr OUTC
        jsr INC1            ; GET A KEYSTROKE
        and #$4F            ; MASK 0-7, AND ALPHA'S
        rts

; ---- CONSOLE --------------------------------------------------------
INC1:   lda ACIAS           ; WAIT FOR A KEY
        lsr a
        bcc INC1
        lda ACIAD
        and #$7F
        rts

OUTC:   pha
@w:     lda ACIAS
        and #$02
        beq @w
        pla
        sta ACIAD
        rts

HEXOUT: pha                 ; A AS TWO HEX DIGITS
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @dig
        pla
@dig:   phy
        and #$0F
        tay
        lda HEXDIG,y
        ply
        jmp OUTC

; PRINT THE 0-ENDED STRING AFTER THE JSR; KEEPS X AND Y
PRS:    pla
        sta SPTR
        pla
        sta SPTR+1
        phy
        ldy #0
@n:     inc SPTR
        bne :+
        inc SPTR+1
:       lda (SPTR),y
        beq @e
        jsr OUTC
        bra @n
@e:     ply
        lda SPTR+1
        pha
        lda SPTR
        pha
        rts

HEXDIG: .byte "0123456789ABCDEF"
CPL:    .byte "WWWWWWWWWWWWWWWWBBBBBBBBBBBBBBBBWWWWWWWWWWWWWWWW"
CPH:    .byte "KQRRBBNNPPPPPPPPKQRRBBNNPPPPPPPP"
        .byte $00

; ---- BLOCK DATA -----------------------------------------------------
SETW:   .byte $03, $04, $00, $07, $02, $05, $01, $06
        .byte $10, $17, $11, $16, $12, $15, $14, $13
        .byte $73, $74, $70, $77, $72, $75, $71, $76
        .byte $60, $67, $61, $66, $62, $65, $64, $63

MOVEX:  .byte $00, $F0, $FF, $01, $10, $11, $0F, $EF, $F1
        .byte $DF, $E1, $EE, $F2, $12, $0E, $1F, $21

POINTS: .byte $0B, $0A, $06, $06, $04, $04, $04, $04
        .byte $02, $02, $02, $02, $02, $02, $02, $02

OPNING: .byte $99, $25, $0B, $25, $01, $00, $33, $25
        .byte $07, $36, $34, $0D, $34, $34, $0E, $52
        .byte $25, $0D, $45, $35, $04, $55, $22, $06
        .byte $43, $33, $0F, $CC

        .bss
ENTSP:  .res 1
ZPSAVE: .res ZPSIZE
