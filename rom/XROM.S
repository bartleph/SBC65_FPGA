; ======================================================================
; XROM.S - THE EXTENSION ROM (10CL025 FPGA BUILD ONLY)
;
; 4K AT $8000-$8FFF OF ROM_FPGA48.BIN. THE FPGA PUTS IT AT $D000-$DFFF,
; IN PLACE OF THE DOSX ROM, WHILE BANK LATCH BIT 3 IS SET ($C0A0). IT IS
; NOT OVER ANY RAM, SO BASIC'S VARIABLES ARE ALWAYS THERE, BUT DOSX CODE
; CAN'T BE CALLED FROM HERE.
;
; IN:  THE MAIN ROM'S XGO (A = WHAT FOR) SETS BIT 3 AND JUMPS TO XENTRY:
;      "!" / $91 BASIC'S GRAPHICS STATEMENTS, "A"-"D" THE ARROW KEYS,
;      "@" THE NETWORK SETTINGS AT START-UP, "N" THE NETWORK DRIVE.
; OUT: ::XOFFP IN THE MAIN ROM CLEARS BIT 3 (A = 8), THEN PLA / RTS.
; BASIC ROUTINES THAT CAN STOP WITH AN ERROR ARE CALLED THROUGH XBAS, WITH
; THIS ROM SWITCHED OUT FOR THE CALL, SO AN ERROR NEVER LEAVES IT IN.
;
; THE 10CL006 BOARD HAS NO ROOM FOR IT: XGO CHECKS FOR THE SCREEN PORT
; ($C0D7 = $A5) FIRST AND RETURNS WITHOUT IT, SO EVERYTHING IS AS BEFORE.
;
;   SCREEN PORT  $C0D0 CURSOR COLUMN, $C0D1 CURSOR ROW (0 = TOP), $C0D2 /
;                $C0D3 COLUMN / ROW TO READ, $C0D4 THE CHARACTER THERE
;                (THE COLUMN MOVES ON), $C0D7 = $A5
;   GRAPHICS     $C0E0-$C0EF, SEE RTL/GFX_PLOT.VHD
; ======================================================================

.scope XR                       ; (NAMES HERE DON'T CLASH WITH THE MAIN ROM'S)

SPCOL   = $C0D0
SPROW   = $C0D1
SPSETC  = $C0D2
SPSETR  = $C0D3
SPDATA  = $C0D4

GMODE   = $C0E0         ; BIT 0 GRAPHICS ON, BIT 1 TEXT OFF
GXL     = $C0E1
GXH     = $C0E2
GYR     = $C0E3
GCOLR   = $C0E4
GCMD    = $C0E5         ; 1 PLOT, 2 CLEAR, 3 READ; BIT 7 BUSY
GPAL    = $C0E8         ; 4 COLOURS, ANSI 0-15

; ---- BASIC (OS-65D 9-DIGIT, IN RAM) ----
CHRGET  = $00C0         ; NEXT CHARACTER (SKIPS SPACES)
CHRGOT  = $00C6         ; THIS ONE; Z=1 AT ":" OR THE END
TXTPTR  = $C7
LINNUM  = $19           ; GETADR'S RESULT (LOW, HIGH)
FRMNUM  = $0CB9         ; EVALUATE A NUMBER
GETADR  = $1672         ; IT AS 0-65535 -> LINNUM
GETBYT  = $1618         ; EVALUATE 0-255 -> X
CHKCOM  = $0E13         ; A "," OR ?SN ERROR
BERROR  = $044E         ; BASIC ERROR X (2 = ?SN)

; ---- WORK SPACE: DOS RAM NOT USED WHILE BASIC RUNS A STATEMENT ----
KWBUF   = $2E50         ; 8: THE WORD AFTER "!", IN CAPITALS
BOXS    = KWBUF         ; 8: !BOX'S CORNERS (KWBUF IS FREE BY THEN)
CXV     = $2E58         ; 2: CIRCLE CENTRE
CYV     = $2E5A         ; 2
CD      = $2E5C         ; 2: CIRCLE DECISION
GINK    = $2E5E         ; THE COLOUR SET BY !INK
CCOL    = $2E5F         ; THE COLOUR OF THIS STATEMENT
X0      = $2E60         ; 2 EACH, SIGNED. X0 Y0 X1 Y1 IN THIS ORDER
Y0      = $2E62
X1      = $2E64
Y1      = $2E66
DX      = $2E68
DY      = $2E6A
SX      = $2E6C         ; 1: +1 / -1 ($FF)
SY      = $2E6D
ERRV    = $2E6E         ; 2
E2      = $2E70         ; 2
PX      = $2E72         ; 2: THE POINT TO PLOT
PY      = $2E74         ; 2
LX      = $2E76         ; 2: THE LAST POINT (!DRAW STARTS THERE)
LY      = $2E78         ; 2

; ----------------------------------------------------------------------
; XENTRY ($D000) - A = WHAT FOR
; ----------------------------------------------------------------------
XENTRY: cmp #'!'
        bne @1
        jmp XTOK
@1:     cmp #$91
        bne @2
        jmp XBANG
@2:     cmp #'@'
        bne @3
        jmp XBOOT               ; START-UP: THE NETWORK SETTINGS
@3:     cmp #'N'
        bne @5
        jmp XNET                ; A BLOCK FOR THE NETWORK DRIVE
@5:     cmp #'P'
        bne @4
        jmp XPRCH               ; A CHARACTER FOR THE PRINTER (DEVICE #4)
@4:     cmp #'C'
        bcs XBACK               ; LEFT / RIGHT: NOTHING TO DO HERE
        jmp XSCRED              ; UP / DOWN
; XBACK - BACK TO WHOEVER CALLED XGO, WITH A KEPT
XBACK:  pha
        lda #$08
        jmp ::XOFFP

; XBAS - CALL THE BASIC ROUTINE AT (Y:A)+1 WITH THIS ROM SWITCHED OUT;
; IT RETURNS THROUGH ::XON (WHICH SWITCHES IT IN) TO OUR CALLER. X AND Y
; COME BACK FROM THE ROUTINE (GETBYT: X), A DOES NOT.
XBAS:   tax
        lda #>(::XON-1)
        pha
        lda #<(::XON-1)
        pha
        phy
        phx
        pha                     ; (FOR ::XOFFP'S PLA)
        lda #$08
        jmp ::XOFFP

.macro  BAS addr
        lda #<(addr-1)
        ldy #>(addr-1)
        jsr XBAS
.endmacro

; ----------------------------------------------------------------------
; XSCRED - BASIC'S FULL-SCREEN EDITING. EDKEY COMES HERE THROUGH XGO WHEN
; UP OR DOWN IS PRESSED IN BASIC'S LINE EDITOR (THE Ok PROMPT, INPUT,
; EDIT). A = "A" (UP) OR "B" (DOWN).
;
; THE CURSOR THEN MOVES FREELY ON THE SCREEN WITH THE ARROW KEYS; TYPING
; OVERWRITES WHAT IS THERE, BACKSPACE / DELETE RUB OUT TO THE LEFT. RETURN
; TAKES THE LINE THE CURSOR IS ON (UP TO 71 CHARACTERS, TRAILING SPACES
; DROPPED) AS THE LINE TYPED, SO A LISTED LINE CAN BE CHANGED AND
; RE-ENTERED. ESC ON ITS OWN GIVES AN EMPTY LINE.
;
; STACK ON ENTRY: XGO'S RETURN (INTO EDKEY), EDKEY'S SAVED Y, THEN THE
; EDITOR'S RETURN. WE GO BACK TO THE EDITOR WITH A = CR, AS IF RETURN HAD
; BEEN PRESSED ON THE LINE NOW IN ITS BUFFER (EE).
; ----------------------------------------------------------------------
XSCRED: tax
        pla                     ; DROP THE RETURN INTO EDKEY
        pla
        txa
@arrow: jsr XARR                ; MOVE THE TERMINAL'S CURSOR
@key:   jsr ::INCHR
        cmp #$1B
        beq @esc
        cmp #$0D
        beq @ret
        cmp #$08
        beq @rub
        cmp #$7F
        beq @rub
        cmp #$20
        bcc @key                ; OTHER CONTROL KEYS: NOTHING
        jsr ::OUTCH               ; A CHARACTER: ON THE SCREEN
        bra @key

@esc:   jsr ::ESCWT               ; AN ARROW KEY, OR ESC ON ITS OWN?
        bcc @none
        jsr ::INCHR               ; "[" OR "O"
        jsr ::INCHR               ; A B C D
        bra @arrow
@rub:   lda #'D'                ; LEFT, A SPACE, LEFT AGAIN
        jsr XARR
        lda #' '
        jsr ::OUTCH
        lda #'D'
        bra @arrow

@none:  ldy #0                  ; ESC: AN EMPTY LINE
        beq @end

@ret:   lda SPROW               ; THE LINE THE CURSOR IS ON
        sta SPSETR
        lda #0
        sta SPSETC
        ldy #0
        ldx #0                  ; X = LENGTH UP TO THE LAST NON-SPACE
@rd:    lda SPDATA
        and #$7F
        cmp #$20
        bcs @ch
        lda #' '
@ch:    sta ($EE),y
        iny
        cmp #' '
        beq @sp
        tya
        tax
@sp:    cpy $3755               ; THE EDITOR'S LONGEST LINE
        bcc @rd
        txa
        tay
@end:   lda $3767               ; END THE LINE (CR)
        sta ($EE),y
        ply                     ; EDKEY'S SAVED Y
        lda $3767               ; THE EDITOR GETS A RETURN KEY
        pha
        lda #$08
        jmp ::XOFFP

; XARR - SEND ESC [ A (A = THE LETTER) TO MOVE THE CURSOR
XARR:   pha
        lda #$1B
        jsr ::OUTCH
        lda #'['
        jsr ::OUTCH
        pla
        jmp ::OUTCH

; ----------------------------------------------------------------------
; XTOK - BASIC'S TOKENISER MET "!" (BANGT). X = ITS PLACE IN THE LINE
; ($00,X), Y = WHERE THE TOKENS GO (BOTH KEPT). IT BECOMES THE EDIT TOKEN
; ($91). AT THE START OF A LINE THE REST STAYS AS TYPED (A DOS COMMAND:
; !DIR, !LO NAME), UNLESS A GRAPHICS WORD FOLLOWS; ANYWHERE ELSE THE REST
; IS TOKENISED AS USUAL, SO  FOR I=1 TO 9:!PLOT I,I:NEXT  WORKS. THE "!"
; OF DISK! (AFTER ITS TOKEN, $94) STAYS A CHARACTER.
; WE GO STRAIGHT ON TO THE TOKENISER'S "STORE IT" AT $05C3 WITH A = $91.
; ----------------------------------------------------------------------
XTOK:   phx
        phy
        lda $0016,y             ; THE LAST TOKEN STORED: DISK ($94)?
        cmp #$94
        beq @disk               ; DISK! KEEPS ITS "!"
        cpx $3753
        bne @tok                ; NOT THE START OF THE LINE
        txa                     ; COPY THE WORD AFTER "!" TO KWBUF
        tay
        jsr KWCOPY0
        jsr KWFIND
        bcs @tok                ; A GRAPHICS WORD: TOKENISE THE REST
        lda #$49                ; A DOS COMMAND: THE REST AS TYPED
        sta $10
@tok:   ply
        plx
        pla                     ; DROP XGO'S RETURN (INTO BANGT)
        pla
        lda #>($05C3-1)
        pha
        lda #<($05C3-1)
        pha
        lda #$91
        pha
        lda #$08
        jmp ::XOFFP               ; A = $91 (NOT ZERO): $05C3 STORES IT
@disk:  ply
        plx
        pla                     ; DROP XGO'S RETURN
        pla
        lda #>($05C5-1)         ; THE TOKENISER TAKES "!" AS A CHARACTER
        pha
        lda #<($05C5-1)
        pha
        lda #'!'
        pha
        lda #$08
        jmp ::XOFFP

; KWCOPY0 - KWBUF = THE WORD FROM $01,Y ON (THE TOKENISER'S BUFFER), SPACES
; SKIPPED, IN CAPITALS. X KEPT.
KWCOPY0:
        phx
        ldx #0
@sp:    iny
        lda $0000,y
        cmp #' '
        beq @sp
@c:     jsr KWCAP
        sta KWBUF,x
        inx
        cpx #7
        bcs @x
        iny
        lda $0000,y
        bne @c
@x:     stz KWBUF,x
        plx
        rts

KWCAP:  cmp #'a'
        bcc @x
        cmp #'z'+1
        bcs @x
        and #$DF
@x:     rts

; KWFIND - IS KWBUF A GRAPHICS WORD? C=1: YES, X = ITS NUMBER, Y = ITS
; LENGTH. C=0: NO.
KWFIND: ldx #0                  ; X = THE WORD'S NUMBER
        stz E2                  ; E2 = PLACE IN KWTAB
@w:     ldy E2
        lda KWTAB,y
        beq @no
        stz E2+1                ; E2+1 = PLACE IN KWBUF
@ch:    ldy E2
        lda KWTAB,y
        and #$7F
        ldy E2+1
        cmp KWBUF,y
        bne @next
        inc E2+1
        ldy E2
        inc E2
        lda KWTAB,y
        asl a                   ; THE LAST LETTER HAS BIT 7 SET
        bcc @ch
        ldy E2+1                ; FOUND: Y = LENGTH
        sec
        rts
@next:  ldy E2                  ; SKIP TO THE NEXT WORD
@n2:    lda KWTAB,y
        iny
        asl a
        bcc @n2
        sty E2
        inx
        bra @w
@no:    clc
        rts

; THE GRAPHICS WORDS: NONE HAS A BASIC KEYWORD IN IT, SO THEY STAY AS
; TYPED WHEN THE REST OF THE LINE IS TOKENISED.
KWTAB:  .byte "PLO", 'T'|$80    ; 0
        .byte "LIN", 'E'|$80    ; 1
        .byte "DRA", 'W'|$80    ; 2
        .byte "CIRCL", 'E'|$80  ; 3
        .byte "BO", 'X'|$80     ; 4
        .byte "REC", 'T'|$80    ; 5
        .byte "CL", 'G'|$80     ; 6
        .byte "IN", 'K'|$80     ; 7
        .byte "PA", 'L'|$80     ; 8
        .byte "G", 'R'|$80      ; 9
        .byte 0
KWJMP:  .word GPLOT-1, GLINE-1, GDRAW-1, GCIRC-1, GBOX-1
        .word GRECT-1, GCLG-1, GINKS-1, GPALS-1, GGR-1

; ----------------------------------------------------------------------
; XBANG - BASIC RUNS THE EDIT TOKEN ($91, "!"). TXTPTR POINTS AT WHAT
; FOLLOWS. A GRAPHICS WORD: DO IT, THEN BACK TO BASIC'S NEXT STATEMENT.
; ANYTHING ELSE: BACK TO BANGG (A DOS COMMAND OR EDIT, AS BEFORE).
; STACK: XGO'S RETURN (INTO BANGG), BANGG'S SAVED CHARACTER, BASIC'S RETURN.
; ----------------------------------------------------------------------
XBANG:  ldy #0                  ; COPY THE WORD TO KWBUF
        ldx #0
@c:     lda (TXTPTR),y
        beq @e
        jsr KWCAP
        sta KWBUF,x
        iny
        inx
        cpx #7
        bcc @c
@e:     stz KWBUF,x
        jsr KWFIND
        bcs @ours
        jmp XBACK               ; NOT OURS
@ours:  tya                     ; TXTPTR PAST THE WORD
        clc
        adc TXTPTR
        sta TXTPTR
        bcc @1
        inc TXTPTR+1
@1:     txa
        asl a
        tax
        lda GINK                ; THE STATEMENT'S COLOUR, UNLESS IT SAYS
        and #3
        sta CCOL
        jsr @go
        pla                     ; DROP XGO'S RETURN
        pla
        pla                     ; AND BANGG'S CHARACTER
        pha                     ; (FOR XOFFP'S PLA)
        lda #$08
        jmp ::XOFFP             ; TO BASIC'S NEXT STATEMENT
@go:    lda KWJMP+1,x           ; TO THE STATEMENT, WHICH RETURNS ABOVE
        pha
        lda KWJMP,x
        pha
        rts

; ---- ARGUMENTS ----
; GETW - A NUMBER 0-65535, KEPT TO 0-2047 -> A (LOW), Y (HIGH)
GETW:   BAS FRMNUM
        BAS GETADR
        lda LINNUM+1
        cmp #8
        bcc @ok
        lda #$FF
        ldy #7
        rts
@ok:    tay
        lda LINNUM
        rts

; COMMA - "," OR ?SN ERROR
COMMA:  BAS CHKCOM
        rts

; GETB - A NUMBER 0-255 -> A
GETB:   BAS GETBYT
        txa
        rts

; OPTCOL - ",colour" AT THE END: THE STATEMENT'S COLOUR
OPTCOL: jsr CHRGOT
        cmp #','
        bne @x
        jsr CHRGET
        jsr GETB
        and #3
        sta CCOL
@x:     rts

; GET2 - "x,y" -> X0,Y0
GET2:   jsr GETW
        sta X0
        sty X0+1
        jsr COMMA
        jsr GETW
        sta Y0
        sty Y0+1
        rts
; GET4 - "x0,y0,x1,y1" -> X0,Y0,X1,Y1
GET4:   jsr GET2
        jsr COMMA
        jsr GETW
        sta X1
        sty X1+1
        jsr COMMA
        jsr GETW
        sta Y1
        sty Y1+1
        rts

; ---- THE STATEMENTS ----
; !GR [m]  0 GRAPHICS OFF, 1 (OR NOTHING) GRAPHICS UNDER THE TEXT, 2
;          GRAPHICS ONLY. ALSO !INK 3.
GGR:    jsr CHRGOT
        bne @n
        lda #1
        bne @s
@n:     jsr GETB
        cmp #2
        bcc @s
        lda #3
@s:     sta GMODE
        lda #3                  ; DRAW IN COLOUR 3 (!INK CHANGES IT)
        sta GINK
        rts

; !CLG [c]  CLEAR THE GRAPHICS TO COLOUR c (0)
GCLG:   lda #0
        sta CCOL
        jsr CHRGOT
        beq @c
        jsr GETB
        and #3
        sta CCOL
@c:     lda CCOL
        sta GCOLR
        lda #2
        sta GCMD
@w:     bit GCMD                ; (0.33 MS)
        bmi @w
        rts

; !INK c  THE COLOUR 0-3 FOR WHAT FOLLOWS
GINKS:  jsr GETB
        and #3
        sta GINK
        rts

; !PAL n,c  SHOW COLOUR n (0-3) AS ANSI COLOUR c (0-15)
GPALS:  jsr GETB
        and #3
        pha
        jsr COMMA
        jsr GETB
        and #15
        plx
        sta GPAL,x
        rts

; !PLOT x,y[,c]
GPLOT:  jsr GET2
        jsr OPTCOL
        ldx #3
@c:     lda X0,x                ; THE POINT, AND THE LAST POINT
        sta PX,x
        sta LX,x
        dex
        bpl @c
        jmp PSET

; !LINE x0,y0,x1,y1[,c]
GLINE:  jsr GET4
        jsr OPTCOL
        jmp LINE

; !DRAW x,y[,c]  A LINE FROM THE LAST POINT
GDRAW:  jsr GET2                ; INTO X0,Y0 FIRST...
        jsr OPTCOL
        ldx #3
@m:     lda X0,x                ; ...THEN X1,Y1 = THEM, X0,Y0 = THE LAST POINT
        sta X1,x
        lda LX,x
        sta X0,x
        dex
        bpl @m
        jmp LINE

; !BOX x0,y0,x1,y1[,c]  AN OUTLINE
GBOX:   jsr GET4
        jsr OPTCOL
        ldx #7                  ; KEEP THE CORNERS
@k:     lda X0,x
        sta BOXS,x
        dex
        bpl @k
        lda BOXS+2              ; TOP:    X0,Y0 - X1,Y0
        sta Y1
        lda BOXS+3
        sta Y1+1
        jsr LINE
        jsr BOXR                ; RIGHT:  X1,Y0 - X1,Y1
        lda BOXS+4
        sta X0
        lda BOXS+5
        sta X0+1
        jsr LINE
        jsr BOXR                ; BOTTOM: X0,Y1 - X1,Y1
        lda BOXS+6
        sta Y0
        lda BOXS+7
        sta Y0+1
        jsr LINE
        jsr BOXR                ; LEFT:   X0,Y0 - X0,Y1
        lda BOXS+0
        sta X1
        lda BOXS+1
        sta X1+1
        jmp LINE
BOXR:   ldx #7                  ; X0..Y1 FROM THE CORNERS AGAIN
@r:     lda BOXS,x
        sta X0,x
        dex
        bpl @r
        rts

; !RECT x0,y0,x1,y1[,c]  FILLED
GRECT:  jsr GET4
        jsr OPTCOL
        jsr ORDY                ; Y0 <= Y1
@row:   lda Y0                  ; ONE LINE: X0..X1 AT Y0
        sta PY
        lda Y0+1
        sta PY+1
        jsr HLINE
        lda Y0                  ; Y0 = Y1: DONE
        cmp Y1
        bne @n
        lda Y0+1
        cmp Y1+1
        beq @x
@n:     inc Y0
        bne @row
        inc Y0+1
        bra @row
@x:     rts

; ORDY - SWAP Y0 AND Y1 IF Y0 > Y1 (BOTH 0-2047)
ORDY:   lda Y1
        cmp Y0
        lda Y1+1
        sbc Y0+1
        bcs @x
        ldx #1
@s:     lda Y0,x
        ldy Y1,x
        sta Y1,x
        tya
        sta Y0,x
        dex
        bpl @s
@x:     rts

; HLINE - PLOT X0..X1 (EITHER WAY ROUND) AT PY
HLINE:  lda X0
        sta PX
        lda X0+1
        sta PX+1
        ldx #1                  ; DIRECTION
        lda X1
        cmp X0
        lda X1+1
        sbc X0+1
        bcs @l
        ldx #$FF
@l:     stx SX
@p:     jsr PSET
        lda PX
        cmp X1
        bne @n
        lda PX+1
        cmp X1+1
        beq @x
@n:     lda SX
        bmi @d
        inc PX
        bne @p
        inc PX+1
        bra @p
@d:     lda PX
        bne @d1
        dec PX+1
@d1:    dec PX
        bra @p
@x:     rts

; !CIRCLE x,y,r[,c]  (MIDPOINT METHOD: X1 = X, Y1 = Y, CD = DECISION)
GCIRC:  jsr GET2
        jsr COMMA
        jsr GETW
        sta X1                  ; X = R
        sty X1+1
        jsr OPTCOL
        ldx #3
@c:     lda X0,x                ; THE CENTRE (AND THE LAST POINT)
        sta CXV,x
        sta LX,x
        dex
        bpl @c
        stz Y1                  ; Y = 0
        stz Y1+1
        sec                     ; D = 1 - R
        lda #1
        sbc X1
        sta CD
        lda #0
        sbc X1+1
        sta CD+1
@loop:  lda X1                  ; WHILE Y <= X
        cmp Y1
        lda X1+1
        sbc Y1+1
        bcs @go
        rts
@go:    jsr CIR8
        inc Y1                  ; Y = Y + 1
        bne @y
        inc Y1+1
@y:     lda CD+1
        bpl @pos
        lda Y1                  ; D < 0: D = D + 2Y + 1
        asl a
        tax
        lda Y1+1
        rol a
        tay
        jmp @add
@pos:   lda X1                  ; D >= 0: X = X - 1, D = D + 2(Y - X) + 1
        bne @x1
        dec X1+1
@x1:    dec X1
        sec
        lda Y1
        sbc X1
        tax
        lda Y1+1
        sbc X1+1
        tay
        txa
        asl a
        tax
        tya
        rol a
        tay
@add:   inx                     ; + 1
        bne @a
        iny
@a:     txa
        clc
        adc CD
        sta CD
        tya
        adc CD+1
        sta CD+1
        jmp @loop

; CIR8 - THE EIGHT POINTS (CX +- X, CY +- Y) AND (CX +- Y, CY +- X)
CIR8:   ldx #0
@p:     phx
        lda C8TAB,x
        jsr CPT
        plx
        inx
        cpx #8
        bcc @p
        rts
C8TAB:  .byte 0, 2, 4, 6, 1, 3, 5, 7

; CPT - A: BIT 0 SWAP X AND Y, BIT 1 SUBTRACT THE FIRST, BIT 2 THE SECOND.
; PX = CX +- (X OR Y), PY = CY +- (Y OR X), THEN PLOT IT.
CPT:    sta SX                  ; (SX IS FREE WHILE A CIRCLE IS DRAWN)
        ldx #0                  ; X1+X: THE FIRST, X1+Y: THE SECOND
        ldy #2                  ;  (Y1 IS 2 BYTES AFTER X1)
        lsr a
        bcc @n
        ldx #2
        ldy #0
@n:     lda SX
        and #2
        bne @xm
        clc
        lda CXV
        adc X1,x
        sta PX
        lda CXV+1
        adc X1+1,x
        sta PX+1
        bra @b
@xm:    sec
        lda CXV
        sbc X1,x
        sta PX
        lda CXV+1
        sbc X1+1,x
        sta PX+1
@b:     lda SX
        and #4
        bne @ym
        clc
        lda CYV
        adc X1,y
        sta PY
        lda CYV+1
        adc X1+1,y
        sta PY+1
        jmp PSET
@ym:    sec
        lda CYV
        sbc X1,y
        sta PY
        lda CYV+1
        sbc X1+1,y
        sta PY+1
        jmp PSET

; ---- DRAWING ----
; PSET - PLOT (PX,PY) IN CCOL IF IT IS ON THE SCREEN (PX, PY SIGNED)
PSET:   lda PY+1
        bne @r                  ; Y < 0 OR > 255
        lda PY
        cmp #200
        bcs @r
        lda PX+1
        beq @ok
        cmp #1
        bne @r                  ; X < 0 OR > 511
        lda PX
        cmp #<320
        bcs @r
@ok:    lda PX
        sta GXL
        lda PX+1
        sta GXH
        lda PY
        sta GYR
        lda CCOL
        sta GCOLR
        lda #1
        sta GCMD
@r:     rts

; LINE - (X0,Y0) TO (X1,Y1), BRESENHAM; LX,LY = X1,Y1 AFTERWARDS
LINE:   ldx #3
@l:     lda X1,x
        sta LX,x
        dex
        bpl @l
        sec                     ; DX = |X1 - X0|, SX
        lda X1
        sbc X0
        sta DX
        lda X1+1
        sbc X0+1
        sta DX+1
        ldx #1
        bcs @sx                 ; (NO BORROW: X1 >= X0)
        ldx #$FF
        sec
        lda #0
        sbc DX
        sta DX
        lda #0
        sbc DX+1
        sta DX+1
@sx:    stx SX
        sec                     ; DY = -|Y1 - Y0|, SY
        lda Y1
        sbc Y0
        sta DY
        lda Y1+1
        sbc Y0+1
        sta DY+1
        ldx #$FF
        bcc @sy                 ; Y1 < Y0: DY IS ALREADY NEGATIVE
        ldx #1
        sec
        lda #0
        sbc DY
        sta DY
        lda #0
        sbc DY+1
        sta DY+1
@sy:    stx SY
        clc                     ; ERR = DX + DY
        lda DX
        adc DY
        sta ERRV
        lda DX+1
        adc DY+1
        sta ERRV+1
@loop:  ldx #3                  ; PLOT (X0,Y0)
@cp:    lda X0,x
        sta PX,x
        dex
        bpl @cp
        jsr PSET
        lda X0                  ; AT THE END?
        cmp X1
        bne @go
        lda X0+1
        cmp X1+1
        bne @go
        lda Y0
        cmp Y1
        bne @go
        lda Y0+1
        cmp Y1+1
        bne @go
        rts
@go:    lda ERRV                ; E2 = 2 * ERR
        asl a
        sta E2
        lda ERRV+1
        rol a
        sta E2+1
        sec                     ; E2 >= DY ?
        lda E2
        sbc DY
        lda E2+1
        sbc DY+1
        bmi @noy
        clc                     ; ERR += DY, X0 += SX
        lda ERRV
        adc DY
        sta ERRV
        lda ERRV+1
        adc DY+1
        sta ERRV+1
        lda SX
        bmi @xd
        inc X0
        bne @noy
        inc X0+1
        bra @noy
@xd:    lda X0
        bne @xd1
        dec X0+1
@xd1:   dec X0
@noy:   sec                     ; E2 <= DX ?  (DX - E2 >= 0)
        lda DX
        sbc E2
        lda DX+1
        sbc E2+1
        bpl @doy
        jmp @loop
@doy:   clc                     ; ERR += DX, Y0 += SY
        lda ERRV
        adc DX
        sta ERRV
        lda ERRV+1
        adc DX+1
        sta ERRV+1
        lda SY
        bmi @yd
        inc Y0
        bne @lp
        inc Y0+1
@lp:    jmp @loop
@yd:    lda Y0
        bne @yd1
        dec Y0+1
@yd1:   dec Y0
        jmp @loop


; ======================================================================
; THE NETWORK (THE 10CL025'S ETHERNET PORT, RTL/ETH_MII.VHD)
;
; XBOOT ("@", FROM MENU.S MNHOOK THE FIRST TIME THE MENU IS SHOWN AFTER A
; RESET, WITH THE MENU FILE ALREADY AT $7000) TAKES THESE COMMENT LINES
; FROM IT (THE MENU DOES NOT SHOW LINES THAT START WITH ";"):
;   ;IP 192.168.1.50       THIS MACHINE'S ADDRESS (THE HARDWARE'S; ITS
;                          TELNET SERVER USES IT TOO)
;   ;SERVER 192.168.0.59   THE NETWORK DRIVE'S SERVER (NETDRIVE.PY)
;   ;DRIVE P               THAT DRIVE IS THE NETWORK DRIVE
;
; XNET ("N", FROM NETQ IN THE RAM DISK'S CODE) DOES ONE BLOCK OF THE
; NETWORK DRIVE. THE DRIVE IS ONE DISK IMAGE ON THE SERVER, IN THE SD
; CARD'S FORMAT (3200 BLOCKS OF 512: TRACK*80 + (SECTOR-1)*5 + PART).
; IT ASKS BY UDP, PORT 6502 BOTH WAYS:
;   REQUEST  "N" "D" OP SEQ BLOCK(HI LO) [512 BYTES TO WRITE]  OP 1 READ, 2 WRITE
;   ANSWER   "N" "D" OP+$80 SEQ BLOCK(HI LO) STATUS [512 BYTES READ]  STATUS 0 = OK
; THE SERVER'S MAC ADDRESS COMES FROM ARP. EACH REQUEST IS TRIED 6 TIMES,
; THEN IT IS A DISK ERROR.  WHILE IT WORKS, FRAMES GO TO THE CPU ($C0FF
; BIT 1); AFTERWARDS $C0FF IS 0 (THE HARDWARE ANSWERS ARP AND PING).
; ======================================================================
ESTAT   = $C0F0         ; B0 A FRAME WAITING, B1 SENDING; W: B0 DONE, B1 SEND
EPTRL   = $C0F1
EPTRH   = $C0F2         ; B7: THE SEND BUFFER
EDATA   = $C0F3
ETXL    = $C0F6
ETXH    = $C0F7
EREG    = $C0F9         ; PAGE 0: THE MAC ADDRESS; PAGE 1: THE IP ADDRESS
ECTL    = $C0FF         ; B1 FRAMES TO US, B7 PAGE 1
NSIP    = $3550         ; 4: THE SERVER'S IP ADDRESS (0: NONE)
NSMAC   = $3554         ; 6: ITS MAC ADDRESS
NSOK    = $355A         ; $A5: NSMAC IS KNOWN
NSEQ    = $355B
NMODE   = $355C         ; SDRDX'S / SDWRX'S A
NRW     = $355D         ; 0 READ, 1 WRITE
NBLK    = $355E         ; 2: THE BLOCK (HIGH, LOW)
PCNT    = $353B         ; 2: BYTES WAITING TO BE PRINTED (IN THE SEND BUFFER)
PFAIL   = $353D         ; B7: THE SERVER DIDN'T ANSWER: PRINTING IS OFF
PSIG    = $353E         ; $5A: PCNT AND PFAIL ARE SET UP
;   ($3500-$353A ARE THE DOS'S TRACK MAP AND NAME BUFFER, $3540-$354F ML/MR'S)
NTYP    = $2E5A         ; "D" A BLOCK, "P" PRINTING   (DURING A REQUEST ONLY:
NOPC    = $2E5B         ; 1 READ, 2 WRITE, 3 PRINT     THE GRAPHICS' SCRATCH,
NPL     = $2E5C         ; 2: THE UDP DATA'S LENGTH     NOT GINK AT $2E5E)
NB      = $2E60         ; 20: AN IP HEADER / NUMBERS (GRAPHICS SCRATCH)
NTRY    = $2E50         ; (KWBUF: SCRATCH TOO)
NTO     = $2E51         ; 2: TIME-OUT COUNT
NLEN    = $2E53         ; 2: THE FRAME'S LENGTH
NCS     = $2E55         ; 3: CHECKSUM
NPTR    = $F7           ; 2: XBOOT'S PLACE IN THE MENU TEXT (SD SCRATCH)
NEND    = $2E58         ; 2: THE END OF THE MENU TEXT

.macro  JNE lab                 ; (LONG BRANCHES)
        beq :+
        jmp lab
:
.endmacro
.macro  JCS lab
        bcc :+
        jmp lab
:
.endmacro

; ---------------------------------------------------------------------- XBOOT
XBOOT:  stz PSIG                ; PRINTING STARTS AFRESH
        bit ::NETF              ; A NETWORK DRIVE FROM BEFORE THE RESET
        bpl @c                  ; IS ONE ONLY IF THE MENU STILL SAYS SO
        stz ::RAMDRV
@c:     stz ::NETF
        stz NSOK
        lda $7000               ; A WP65 DOCUMENT?  ($3A7D, THEN ITS END)
        cmp #$7D
        JNE @x
        lda $7001
        cmp #$3A
        JNE @x
        sec                     ; THE TEXT ENDS AT $7000 + (END - $3A79)
        lda $7002
        sbc #$79
        sta NEND
        lda $7003
        sbc #$3A
        cmp #8
        bcc @in
        lda #7
@in:    clc
        adc #$70
        sta NEND+1
        lda #$05
        sta NPTR
        lda #$70
        sta NPTR+1
@line:  jsr NATEND
        JCS @x
        lda (NPTR)
        cmp #';'
        bne @next
        jsr NNEXTC
        jsr NWORD               ; THE WORD AFTER ";" INTO KWBUF
        ldx #0
@kw:    ldy #0
@kc:    lda XKWS,x
        beq @kend
        cmp KWBUF,y
        bne @kno
        inx
        iny
        bra @kc
@kend:  lda KWBUF,y             ; THE WHOLE WORD?
        bne @kno2
        lda XKWS+1,x            ; WHICH ONE
        jsr NSKIPS
        cmp #1
        beq @ip
        cmp #2
        beq @srv
        jsr NLETTER             ; DRIVE
        bcs @next
        sta ::RAMDRV
        lda #$80
        sta ::NETF
        bra @next
@kno:   lda XKWS,x              ; ON TO THIS KEYWORD'S 0
        beq @kno2
        inx
        bra @kno
@kno2:  inx                     ; (PAST THE 0 AND THE NUMBER)
        inx
        lda XKWS,x
        bne @kw
        bra @next
@ip:    jsr NIPNUM
        bcs @next
        lda #$80                ; THE HARDWARE'S ADDRESS (PAGE 1)
        sta ECTL
        ldx #3
@ipw:   lda NB,x
        sta EREG,x
        dex
        bpl @ipw
        stz ECTL
        lda NB+3                ; AND THE MAC'S LAST BYTE, AS NET65 DOES
        sta EREG+5
        bra @next
@srv:   jsr NIPNUM
        bcs @next
        ldx #3
@sw:    lda NB,x
        sta NSIP,x
        dex
        bpl @sw
@next:  jsr NATEND              ; ON TO THE NEXT LINE
        bcs @x
        lda (NPTR)
        pha
        jsr NNEXTC
        pla
        cmp #$0D
        bne @next
        jmp @line
@x:     pha                     ; BACK TO THE MENU (MNHOOK)
        lda #$08
        jmp ::XOFFP

; C=1 AT THE END OF THE MENU TEXT (OR A 0)
NATEND: lda NPTR+1
        cmp NEND+1
        bne @c
        lda NPTR
        cmp NEND
@c:     bcs @r
        lda (NPTR)
        cmp #1                  ; (A 0: C=0 -> SET IT)
        bcs @n
        sec
        rts
@n:     clc
@r:     rts
NNEXTC: inc NPTR
        bne @r
        inc NPTR+1
@r:     rts
; SPACES ARE SKIPPED (KEEPS A)
NSKIPS: pha
@l:     jsr NATEND
        bcs @r
        lda (NPTR)
        cmp #' '
        bne @r
        jsr NNEXTC
        bra @l
@r:     pla
        rts
; A WORD (UP TO 7 LETTERS) INTO KWBUF IN CAPITALS, 0 AFTER IT
NWORD:  jsr NSKIPS
        ldx #0
@l:     jsr NATEND
        bcs @e
        lda (NPTR)
        cmp #'A'
        bcc @e
        and #$DF
        cmp #'A'
        bcc @e
        cmp #'Z'+1
        bcs @e
        sta KWBUF,x
        jsr NNEXTC
        inx
        cpx #7
        bcc @l
@e:     stz KWBUF,x
        rts
; A DRIVE LETTER A-P -> A = 1-16, C=0
NLETTER: jsr NATEND
        bcs @r
        lda (NPTR)
        and #$DF
        sec
        sbc #'A'
        cmp #16
        bcs @r
        inc a
        clc
@r:     rts
; AN IP ADDRESS, FOUR NUMBERS 0-255 WITH "." BETWEEN, INTO NB. C=1 IF NOT
NIPNUM: ldx #0
@o:     stz NB+4                ; THE NUMBER (2 BYTES) AND ITS DIGITS
        stz NB+5
        stz NB+6
@d:     jsr NATEND
        bcs @e
        lda (NPTR)
        sec
        sbc #'0'
        cmp #10
        bcs @e
        pha
        lda NB+4                ; NB+4/5 = NB+4/5 * 10 + DIGIT
        ldy NB+5
        asl NB+4
        rol NB+5
        asl NB+4
        rol NB+5
        clc
        adc NB+4
        sta NB+4
        tya
        adc NB+5
        sta NB+5
        asl NB+4
        rol NB+5
        pla
        clc
        adc NB+4
        sta NB+4
        bcc @nc
        inc NB+5
@nc:    inc NB+6
        jsr NNEXTC
        bra @d
@e:     lda NB+6                ; SOME DIGITS, AND NOT OVER 255?
        beq @bad
        lda NB+5
        bne @bad
        lda NB+4
        sta NB,x
        inx
        cpx #4
        beq @ok
        jsr NATEND
        bcs @bad
        lda (NPTR)
        cmp #'.'
        bne @bad
        jsr NNEXTC
        bra @o
@ok:    clc
        rts
@bad:   sec
        rts

; THE MENU FILE'S KEYWORDS: THE WORD, 0, WHICH; A 0 ENDS THEM
XKWS:   .byte "IP",0,1
        .byte "SERVER",0,2
        .byte "DRIVE",0,3
        .byte 0

; ---------------------------------------------------------------------- XNET
; FROM RAMTRK (JSR NETQ) IN RAMRD OR RAMWR: SPT = THE MODE, ARG+2 / ARG+3
; = THE SECTOR AND PART, CURTRK THE TRACK.  RETURNS TO RAMRD'S / RAMWR'S
; CALLER WITH C=1 IF IT FAILED (AS THE SD CARD'S SDRDX / SDWRX).
XNET:   jsr PFLUSH              ; (PRINTING WAITING IN THE SEND BUFFER: FIRST)
        pla                     ; (NETQ'S RETURN: NOT NEEDED)
        pla
        stz NRW
        pla                     ; RAMRD'S OR RAMWR'S?
        tax
        pla
        cpx #<(::RAMRD+4)
        bne @w
        cmp #>(::RAMRD+4)
        beq @r
@w:     inc NRW
@r:     lda ::SPT
        sta NMODE
        lda ::CURTRK            ; THE BLOCK: TRACK*80 + (SECTOR-1)*5 + PART
        lsr a
        lsr a
        lsr a
        lsr a
        sta NB
        asl a
        asl a
        adc NB
        asl a
        sta NB
        lda ::CURTRK
        and #$0F
        adc NB                  ; THE TRACK IN BINARY
        cmp #40
        bcs NFAIL
        sta NB
        asl a
        asl a
        adc NB                  ; TRACK * 5
        stz NBLK
        asl a                   ; * 16
        rol NBLK
        asl a
        rol NBLK
        asl a
        rol NBLK
        asl a
        rol NBLK
        sta NBLK+1
        lda ::ARG+2             ; (SECTOR-1) * 5 + PART
        dec a
        sta NB
        asl a
        asl a
        adc NB
        adc ::ARG+3
        clc
        adc NBLK+1
        sta NBLK+1
        bcc @nc
        inc NBLK
@nc:    lda NSIP                ; IS THERE A SERVER?
        ora NSIP+1
        ora NSIP+2
        ora NSIP+3
        beq NFAIL
        lda #$02                ; FRAMES TO US NOW
        sta ECTL
        jsr NARP
        bcs NFAILE
        jsr NBUILD
        lda #6
        sta NTRY
@try:   jsr NSEND
        jsr NWAIT
        bcc NDONE
        dec NTRY
        bne @try
        stz NSOK                ; (THE SERVER MAY HAVE A NEW MAC ADDRESS)
NFAILE: stz ECTL
NFAIL:  sec
        bra NRET
NDONE:  stz ECTL
        stz PFAIL               ; (THE SERVER ANSWERS: PRINTING IS ON AGAIN)
        clc
NRET:   pha                     ; TO RAMRD'S / RAMWR'S CALLER, C KEPT
        lda #$08
        jmp ::XOFFP

; THE SERVER'S MAC ADDRESS (ARP), IF NOT KNOWN.  C=1 IF NO ANSWER
NARP:   lda NSOK
        cmp #$A5
        bne @ask
        clc
        rts
@ask:   lda #4
        sta NTRY
@t:     jsr NTXSTART
        ldx #6                  ; TO EVERYONE, FROM US
@b:     lda #$FF
        sta EDATA
        dex
        bne @b
        jsr NMYMAC
        ldx #0                  ; 0806, HW 1, IP, 6, 4, REQUEST
@h:     lda NARPH,x
        sta EDATA
        inx
        cpx #10
        bne @h
        jsr NMYMAC
        jsr NMYIP
        ldx #6
@z:     stz EDATA
        dex
        bne @z
        ldx #0
@s:     lda NSIP,x
        sta EDATA
        inx
        cpx #4
        bne @s
        lda #42
        sta NLEN
        stz NLEN+1
        jsr NSEND
        jsr NTOSET
@w:     jsr NFRAME
        bcs @to
        lda #12                 ; AN ARP ANSWER FROM THE SERVER?
        jsr NAT
        lda EDATA
        cmp #$08
        bne @rel
        lda EDATA
        cmp #$06
        bne @rel
        lda #21
        jsr NAT
        lda EDATA
        cmp #2
        bne @rel
        lda #28
        jsr NAT
        ldx #0
@ci:    lda EDATA
        cmp NSIP,x
        bne @rel
        inx
        cpx #4
        bne @ci
        lda #22
        jsr NAT
        ldx #0
@cm:    lda EDATA
        sta NSMAC,x
        inx
        cpx #6
        bne @cm
        lda #1
        sta ESTAT
        lda #$A5
        sta NSOK
        clc
        rts
@rel:   lda #1                  ; NOT IT: FINISHED WITH THAT FRAME
        sta ESTAT
        bra @w
@to:    dec NTRY
        JNE @t
        sec
        rts
NARPH:  .byte $08,$06,$00,$01,$08,$00,6,4,0,1

; THE REQUEST FRAME, IN THE SEND BUFFER (MADE ONCE, SENT UP TO 6 TIMES)
NBUILD: inc NSEQ
        lda #'D'                ; "N" "D" OP SEQ BLOCK (+512 TO WRITE)
        sta NTYP
        lda NRW
        inc a                   ; 1 READ, 2 WRITE
        sta NOPC
        lda #6
        sta NPL
        stz NPL+1
        lda NRW
        beq @rd
        lda #<(6+512)
        sta NPL
        lda #>(6+512)
        sta NPL+1
@rd:    jsr NHDR
        jsr NPAY                ; "N" "D" OP SEQ BLOCK
        lda NRW
        bne @data
        rts
@data:  lda #<(48+512)
        sta NLEN
        lda #>(48+512)
        sta NLEN+1
        ldx #0                  ; 512 BYTES, AS SDWR WRITES THEM
        lda NMODE
        beq @z2                 ; 0: ZEROS
        cmp #3
        beq @info
        jsr @pg                 ; 1 OR 2: PAGES FROM (MEMLO),Y
        lda NMODE
        cmp #2
        beq @pg
@z1:    stz EDATA               ; (THE OTHER 256 ARE ZEROS)
        dex
        bne @z1
        rts
@z2:    jsr @z1
        bra @z1
@pg:    lda (::MEMLO),y
        sta EDATA
        iny
        bne @pn
        inc ::MEMLO+1
@pn:    dex
        bne @pg
        rts
@info:  lda #::INFOMAG          ; THE INFO BLOCK: $A5, TRACK, SECTOR, PAGES
        sta EDATA
        lda ::CURTRK
        sta EDATA
        lda ::DSECT
        sta EDATA
        lda ::DPAGE
        sta EDATA
        ldx #252
        jsr @z1
        bra @z1
; ---------------------------------------------------------------------- PRINTING
; XPRCH ("P": THE DOS'S PRINTER, OUTPUT DEVICE #4, FROM MAIN ROM PRGO): THE
; CHARACTER IN CHRSAV GOES INTO THE SEND BUFFER AFTER THE HEADERS (BYTE 48
; ON).  A LINE FEED, A FORM FEED OR 1024 BYTES SEND THEM TO THE SERVER:
;   "N" "P" 3 SEQ 0 0 TEXT      ANSWER  "N" "P" $83 SEQ 0 0 STATUS
; NETDRIVE.PY PASSES THE TEXT TO THE PRINTER.  WITH NO SERVER, OR IF IT
; DOESN'T ANSWER, THE TEXT IS DROPPED, AND PRINTING STAYS OFF (PFAIL)
; UNTIL THE NETWORK DRIVE WORKS AGAIN OR A RESET, SO A PROGRAM THAT PRINTS
; ISN'T HELD UP HALF A SECOND A LINE.
XPRCH:  lda PSIG
        cmp #$5A
        beq @s
        stz PCNT
        stz PCNT+1
        stz PFAIL
        lda #$5A
        sta PSIG
@s:     bit PFAIL
        bmi @x
        lda NSIP                ; NO SERVER: NOWHERE TO PRINT
        ora NSIP+1
        ora NSIP+2
        ora NSIP+3
        beq @x
@w:     lda ESTAT               ; (NOT WHILE A FRAME GOES OUT)
        and #2
        bne @w
        clc                     ; THE POINTER: 48 + PCNT, IN THE SEND BUFFER
        lda PCNT
        adc #48
        sta EPTRL
        lda PCNT+1
        adc #0
        ora #$80
        sta EPTRH
        lda ::CHRSAV
        sta EDATA
        inc PCNT
        bne @n
        inc PCNT+1
@n:     cmp #$0A
        beq @f
        cmp #$0C
        beq @f
        lda PCNT+1
        cmp #>1024
        bcc @x
@f:     jsr PFLUSH
@x:     jmp XBACK

; SEND WHAT IS WAITING TO BE PRINTED (IF ANYTHING)
PFLUSH: lda PSIG
        cmp #$5A
        bne @r
        lda PCNT
        ora PCNT+1
        bne @go
@r:     rts
@go:    lda #$02                ; FRAMES TO US NOW
        sta ECTL
        jsr NARP
        bcs @fail
        inc NSEQ
        lda #'P'
        sta NTYP
        lda #3
        sta NOPC
        lda #1                  ; (AS A WRITE: NOTHING COMES BACK)
        sta NRW
        stz NBLK
        stz NBLK+1
        clc
        lda PCNT
        adc #6
        sta NPL
        lda PCNT+1
        adc #0
        sta NPL+1
        jsr NHDR
        jsr NPAY
        lda #6
        sta NTRY
@t:     jsr NSEND
        jsr NWAIT
        bcc @ok
        dec NTRY
        bne @t
        stz NSOK
@fail:  lda #$80
        sta PFAIL
@ok:    stz PCNT
        stz PCNT+1
        stz ECTL
        rts

; THE HEADERS OF A FRAME TO THE SERVER, WITH NPL BYTES OF UDP DATA AFTER
; THEM (FROM BYTE 42 OF THE SEND BUFFER, WHERE THE POINTER IS LEFT).
; NLEN = 42 + NPL.  THE DATA ITSELF IS NOT TOUCHED (IT MAY BE THERE ALREADY)
NHDR:   jsr NTXSTART
        ldx #0
@m:     lda NSMAC,x             ; TO THE SERVER, FROM US, IPV4
        sta EDATA
        inx
        cpx #6
        bne @m
        jsr NMYMAC
        lda #$08
        sta EDATA
        stz EDATA
        ldx #19                 ; THE IP HEADER, AT NB
@hz:    lda NIPH,x
        sta NB,x
        dex
        bpl @hz
        clc                     ; ITS LENGTH: 28 + NPL
        lda NPL
        adc #28
        sta NB+3
        lda NPL+1
        adc #0
        sta NB+2
        lda NSEQ
        sta NB+5
        lda #$82                ; OUR IP (PAGE 1)
        sta ECTL
        ldx #3
@mi:    lda EREG,x
        sta NB+12,x
        lda NSIP,x
        sta NB+16,x
        dex
        bpl @mi
        lda #$02
        sta ECTL
        stz NCS                 ; ITS CHECKSUM
        stz NCS+1
        stz NCS+2
        ldx #0
@cs:    clc
        lda NB+1,x
        adc NCS
        sta NCS
        lda NB,x
        adc NCS+1
        sta NCS+1
        bcc @cn
        inc NCS+2
@cn:    inx
        inx
        cpx #20
        bne @cs
        lda NCS                 ; FOLD THE CARRIES IN (TWICE IS ENOUGH)
        clc
        adc NCS+2
        sta NCS
        bcc @f1
        inc NCS+1
        bne @f1
        inc NCS
@f1:    lda NCS+1
        eor #$FF
        sta NB+10
        lda NCS
        eor #$FF
        sta NB+11
        ldx #0
@hw:    lda NB,x
        sta EDATA
        inx
        cpx #20
        bne @hw
        lda #$19                ; UDP 6502 -> 6502, 8 + NPL, NO CHECKSUM
        sta EDATA
        lda #$66
        sta EDATA
        lda #$19
        sta EDATA
        lda #$66
        sta EDATA
        clc
        lda NPL
        adc #8
        tax
        lda NPL+1
        adc #0
        sta EDATA
        stx EDATA
        stz EDATA
        stz EDATA
        clc                     ; THE FRAME'S LENGTH
        lda NPL
        adc #42
        sta NLEN
        lda NPL+1
        adc #0
        sta NLEN+1
        rts
; "N" NTYP NOPC NSEQ NBLK(2): THE FIRST 6 BYTES OF THE UDP DATA
NPAY:   lda #'N'
        sta EDATA
        lda NTYP
        sta EDATA
        lda NOPC
        sta EDATA
        lda NSEQ
        sta EDATA
        lda NBLK
        sta EDATA
        lda NBLK+1
        sta EDATA
        rts

NIPH:   .byte $45,$00,$00,34,$00,$00,$00,$00,$40,$11,0,0, 0,0,0,0, 0,0,0,0

; WAIT FOR THE ANSWER (ABOUT HALF A SECOND).  C=0: IT CAME, AND IS DONE
NWAIT:  jsr NTOSET
@w:     jsr NFRAME
        JCS @r
        lda #12                 ; IPV4, UDP, FROM THE SERVER, TO 6502?
        jsr NAT
        lda EDATA
        cmp #$08
        JNE @rel
        lda EDATA
        JNE @rel
        lda #23
        jsr NAT
        lda EDATA
        cmp #$11
        JNE @rel
        lda #26
        jsr NAT
        ldx #0
@ci:    lda EDATA
        cmp NSIP,x
        JNE @rel
        inx
        cpx #4
        bne @ci
        lda #36
        jsr NAT
        lda EDATA
        cmp #$19
        JNE @rel
        lda EDATA
        cmp #$66
        JNE @rel
        lda #42                 ; "N" NTYP NOPC+$80 SEQ BLOCK
        jsr NAT
        lda EDATA
        cmp #'N'
        bne @rel
        lda EDATA
        cmp NTYP
        bne @rel
        lda NOPC                ; (1 READ, 2 WRITE, 3 PRINT) + $80
        ora #$80
        cmp EDATA
        bne @rel
        lda EDATA
        cmp NSEQ
        bne @rel
        lda EDATA
        cmp NBLK
        bne @rel
        lda EDATA
        cmp NBLK+1
        bne @rel
        lda EDATA               ; STATUS
        bne @bad
        lda NRW
        bne @ok                 ; (A WRITE: DONE)
        lda NMODE
        bne @rp
        ldx #0                  ; 0: THE FIRST 4 BYTES TO ARG
@a:     lda EDATA
        sta ::ARG,x
        inx
        cpx #4
        bne @a
        bra @ok
@rp:    ldx #0                  ; 1 OR 2 PAGES TO (MEMLO),Y
@p1:    lda EDATA
        jsr ::PUTM
        dex
        bne @p1
        lda NMODE
        cmp #2
        bne @ok
@p2:    lda EDATA
        jsr ::PUTM
        dex
        bne @p2
@ok:    lda #1
        sta ESTAT
        clc
@r:     rts
@bad:   lda #1                  ; THE SERVER SAID NO: NO MORE TRIES
        sta ESTAT
        stz NTRY
        inc NTRY
        sec
        rts
@rel:   lda #1
        sta ESTAT
        jmp @w

; A FRAME WAITING?  C=0 YES; C=1 THE TIME IS UP
NFRAME: lda ESTAT
        lsr a
        bcc @no
        clc
        rts
@no:    dec NTO
        bne NFRAME
        dec NTO+1
        bne NFRAME
        sec
        rts
NTOSET: stz NTO
        lda #$60                ; ($60 * 256 TURNS: ABOUT 0.4 S AT 2 MHZ)
        sta NTO+1
        rts
; THE POINTER TO BYTE A OF THE RECEIVED FRAME
NAT:    sta EPTRL
        stz EPTRH
        rts
; THE POINTER TO THE START OF THE SEND BUFFER (WHEN IT IS FREE)
NTXSTART:
@b:     lda ESTAT
        and #2
        bne @b
        stz EPTRL
        lda #$80
        sta EPTRH
        rts
; SEND NLEN BYTES OF THE SEND BUFFER
NSEND:  lda ESTAT
        and #2
        bne NSEND
        lda NLEN
        sta ETXL
        lda NLEN+1
        sta ETXH
        lda #2
        sta ESTAT
        rts
; OUR MAC ADDRESS (PAGE 0) AND IP ADDRESS (PAGE 1) INTO THE SEND BUFFER
NMYMAC: ldx #0
@l:     lda EREG,x
        sta EDATA
        inx
        cpx #6
        bne @l
        rts
NMYIP:  lda #$82
        sta ECTL
        ldx #0
@l:     lda EREG,x
        sta EDATA
        inx
        cpx #4
        bne @l
        lda #$02
        sta ECTL
        rts

.endscope
