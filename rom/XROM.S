; ======================================================================
; XROM.S - THE EXTENSION ROM (10CL025 FPGA BUILD ONLY)
;
; 8K AT $8000-$9FFF OF ROM_FPGA48.BIN. THE FPGA PUTS IT AT $A000-$BFFF
; WHILE BANK LATCH BIT 3 IS SET ($C0A0), IN PLACE OF THE RAM THERE, SO
; CODE HERE MUST NOT USE $A000-$BFFF RAM. THE MAIN ROM SWITCHES IT IN,
; JUMPS HERE, AND THE CODE HERE SWITCHES IT OUT AGAIN THROUGH XRET.
; THE 10CL006 BOARD HAS NO ROOM FOR IT: THE MAIN ROM CHECKS FOR THE
; SCREEN PORT ($C0D7 = $A5) FIRST AND CARRIES ON AS BEFORE WITHOUT IT.
;
; SCREEN PORT (10CL025): $C0D0 CURSOR COLUMN, $C0D1 CURSOR ROW (AS SEEN,
; 0 = TOP), $C0D2/$C0D3 COLUMN/ROW TO READ, $C0D4 READ THE CHARACTER
; THERE (THE COLUMN THEN MOVES ON), $C0D7 = $A5.
; ======================================================================

SPCOL   = $C0D0
SPROW   = $C0D1
SPSETC  = $C0D2
SPSETR  = $C0D3
SPDATA  = $C0D4

XENTRY: jmp XSCRED              ; $A000  THE FULL-SCREEN EDITOR
        .byte "XROM", 0

; ----------------------------------------------------------------------
; XSCRED - BASIC'S FULL-SCREEN EDITING. EDKEY COMES HERE (THROUGH SCRCHK)
; WHEN UP OR DOWN IS PRESSED IN BASIC'S LINE EDITOR (THE Ok PROMPT, INPUT,
; EDIT). A = "A" (UP) OR "B" (DOWN).
;
; THE CURSOR THEN MOVES FREELY ON THE SCREEN WITH THE ARROW KEYS; TYPING
; OVERWRITES WHAT IS THERE, BACKSPACE / DELETE RUB OUT TO THE LEFT. RETURN
; TAKES THE LINE THE CURSOR IS ON (UP TO 71 CHARACTERS, TRAILING SPACES
; DROPPED) AS THE LINE TYPED, SO A LISTED LINE CAN BE CHANGED AND
; RE-ENTERED. ESC ON ITS OWN GIVES AN EMPTY LINE.
;
; STACK ON ENTRY: SCRCHK'S RETURN (INTO EDKEY), EDKEY'S SAVED Y, THEN
; THE EDITOR'S RETURN. WE LEAVE BY XRET WITH A = CR, AS IF RETURN HAD
; BEEN PRESSED ON THE LINE NOW IN THE EDITOR'S BUFFER (EE).
; ----------------------------------------------------------------------
XSCRED: tax
        pla                     ; DROP THE RETURN INTO EDKEY
        pla
        txa
@arrow: jsr XARR                ; MOVE THE TERMINAL'S CURSOR
@key:   jsr INCHR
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
        jsr OUTCH               ; A CHARACTER: ON THE SCREEN
        bra @key

@esc:   jsr ESCWT               ; AN ARROW KEY, OR ESC ON ITS OWN?
        bcc @none
        jsr INCHR               ; "[" OR "O"
        jsr INCHR               ; A B C D
        bra @arrow
@rub:   lda #'D'                ; LEFT, A SPACE, LEFT AGAIN
        jsr XARR
        lda #' '
        jsr OUTCH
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
        lda BANKREG             ; SWITCH THIS ROM OUT AND GIVE THE
        and #$F7                ;  EDITOR A RETURN KEY
        tax
        lda $3767
        jmp XRET

; XARR - SEND ESC [ A (A = THE LETTER) TO MOVE THE CURSOR
XARR:   pha
        lda #$1B
        jsr OUTCH
        lda #'['
        jsr OUTCH
        pla
        jmp OUTCH
