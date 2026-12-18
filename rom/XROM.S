; ======================================================================
; XROM.S - THE EXTENSION ROM (10CL025 FPGA BUILD ONLY)
;
; 4K AT $8000-$8FFF OF ROM_FPGA48.BIN. THE FPGA PUTS IT AT $D000-$DFFF,
; IN PLACE OF THE DOSX ROM, WHILE BANK LATCH BIT 3 IS SET ($C0A0). IT IS
; NOT OVER ANY RAM, SO BASIC'S VARIABLES ARE ALWAYS THERE, BUT DOSX CODE
; CAN'T BE CALLED FROM HERE.
;
; IN:  THE MAIN ROM'S XGO (A = WHAT FOR) SETS BIT 3 AND JUMPS TO XENTRY.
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
@2:     cmp #'C'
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

.endscope
