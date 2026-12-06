;=====================================================================
; ASMX.S - SYMBOLS AND EXPRESSIONS
;
; THE SYMBOL TABLE GROWS DOWN FROM TTOP (TABBOT IS ITS LOWEST BYTE),
; WITH THE MACROS' TEXT.  64 HASH CHAINS.  AN ENTRY:
;   +0/1 NEXT IN THE CHAIN  +2/3 VALUE  +4 FLAGS  +5/6 SCOPE (FOR @ NAMES)
;   +7 LENGTH  +8 THE NAME
;
; EXPRESSIONS ARE WORKED OUT FROM LEFT TO RIGHT (USE [ ] TO GROUP):
;   TERMS:  $1F  %101  31  'A  *  NAME  @LOCAL  [EXPR]  -TERM  <TERM  >TERM
;   SIGNS:  + - * / & (AND)  ! OR | (OR)  ^ (EXCLUSIVE OR)
;=====================================================================
S_NEXT  = 0
S_VAL   = 2
S_FLAG  = 4
S_SCOPE = 5
S_LEN   = 7
S_NAME  = 8
F_DEF   = $01               ; DEFINED
F_DEF2  = $02               ; DEFINED AGAIN IN PASS 2 (SO NOT A FORWARD ONE)
F_MAC   = $04               ; A MACRO (VALUE = ITS TEXT)
F_LOC   = $80               ; AN @ NAME

        .bss
TABBOT: .res 2
HASH:   .res 128
SCOPE:  .res 2
SNAME:  .res 16
SNLEN:  .res 1
NSYMS:  .res 2
EVAL:   .res 2              ; AN EXPRESSION'S VALUE
EUND:   .res 1              ; ...NOT KNOWN YET (PASS 1)
EFWD:   .res 1              ; ...USES A NAME DEFINED FURTHER ON
ETMP:   .res 2
EOP:    .res 1
PI:     .res 1              ; WHERE WE ARE IN ALB
ALB:    .res LMAX+2         ; THE LINE BEING ASSEMBLED (0-ENDED)
        .code

SYMINIT:
        lda #<TTOP
        sta TABBOT
        lda #>TTOP
        sta TABBOT+1
        ldx #127
@h:     stz HASH,x
        dex
        bpl @h
        stz NSYMS
        stz NSYMS+1
        rts

; ---- READING THE LINE --------------------------------------------------
; A = THE CHARACTER AT PI (0 AT THE END)
PEEK:   ldx PI
        lda ALB,x
        rts
PNEXT:  inc PI
        rts
SKIPSP: ldx PI
@l:     lda ALB,x
        cmp #' '
        bne @r
        inx
        bra @l
@r:     stx PI
        cmp #0
        rts
; C=1 IF A CAN START A NAME (A-Z _ . @)
NAMEST: cmp #'@'
        beq @y
        cmp #'_'
        beq @y
        cmp #'.'
        beq @y
        cmp #'A'
        bcc @n
        cmp #'Z'+1
        bcs @n
@y:     sec
        rts
@n:     clc
        rts
; C=1 IF A CAN BE IN A NAME (ALSO 0-9)
NAMECH: cmp #'0'
        bcc NAMEST
        cmp #'9'+1
        bcs NAMEST
        sec
        rts

; A NAME AT PI -> SNAME/SNLEN (UPPER CASE).  C=1 IF THERE ISN'T ONE
GETNAME:
        stz SNLEN
        jsr PEEK
        jsr UPPER
        jsr NAMEST
        bcc @no
@l:     jsr PEEK
        jsr UPPER
        jsr NAMECH
        bcc @e
        ldy SNLEN
        cpy #15
        bcs @sk             ; (15 CHARACTERS COUNT)
        sta SNAME,y
        inc SNLEN
@sk:    jsr PNEXT
        bra @l
@e:     clc
        rts
@no:    sec
        rts

; ---- THE TABLE -----------------------------------------------------------
; HASH CHAIN OF SNAME -> GP (ITS HEAD'S ADDRESS)
HASHOF: lda SNLEN
        ldx #0
@l:     cpx SNLEN
        beq @e
        clc
        adc SNAME,x
        inx
        bra @l
@e:     and #63
        asl a
        clc
        adc #<HASH
        sta GP
        lda #>HASH
        adc #0
        sta GP+1
        rts
; FIND SNAME (WITH THE SCOPE, FOR @ NAMES) -> TP.  C=1 IF NOT THERE
LOOKUP: jsr HASHOF
        ldy #0
        lda (GP),y
        sta TP
        iny
        lda (GP),y
        sta TP+1
@n:     lda TP+1
        beq @no
        ldy #S_LEN
        lda (TP),y
        cmp SNLEN
        bne @nx
        ldx #0
        ldy #S_NAME
@c:     cpx SNLEN
        beq @same
        lda (TP),y
        cmp SNAME,x
        bne @nx
        inx
        iny
        bra @c
@same:  lda SNAME           ; AN @ NAME: THE SCOPE MUST MATCH
        cmp #'@'
        bne @yes
        ldy #S_SCOPE
        lda (TP),y
        cmp SCOPE
        bne @nx
        iny
        lda (TP),y
        cmp SCOPE+1
        bne @nx
@yes:   clc
        rts
@nx:    ldy #S_NEXT
        lda (TP),y
        tax
        iny
        lda (TP),y
        sta TP+1
        stx TP
        bra @n
@no:    sec
        rts
; ROOM FOR A BYTES BELOW THE TABLE?  TABBOT GOES DOWN BY A, -> TP.
; IF NOT, AN ERROR
TALLOC: sta ETMP
        sec
        lda TABBOT
        sbc ETMP
        sta TP
        lda TABBOT+1
        sbc #0
        sta TP+1
        lda TP+1            ; KEEP 256 BYTES ABOVE THE TEXT
        sec
        sbc #1
        cmp TXTEND+1
        bcc @full
        bne @ok
        lda TP
        cmp TXTEND
        bcc @full
@ok:    lda TP
        sta TABBOT
        lda TP+1
        sta TABBOT+1
        rts
@full:  lda #<M_NOROOM
        ldy #>M_NOROOM
        jmp ASMERR
M_NOROOM: .byte "OUT OF MEMORY FOR THE SYMBOLS AND MACROS",0
; A NEW ENTRY FOR SNAME (VALUE 0, NO FLAGS) -> TP
NEWSYM: lda SNLEN
        clc
        adc #S_NAME
        jsr TALLOC
        jsr HASHOF          ; LINK IT AT THE HEAD OF ITS CHAIN
        ldy #0
        lda (GP),y
        sta (TP),y
        lda TP
        sta (GP),y
        iny
        lda (GP),y
        sta (TP),y
        lda TP+1
        sta (GP),y
        lda #0
        ldy #S_VAL
        sta (TP),y
        iny
        sta (TP),y
        iny                 ; FLAGS
        lda SNAME
        cmp #'@'
        beq @l
        lda #0
        bra @f
@l:     lda #F_LOC
@f:     sta (TP),y
        iny
        lda SCOPE
        sta (TP),y
        iny
        lda SCOPE+1
        sta (TP),y
        iny
        lda SNLEN
        sta (TP),y
        ldx #0
@c:     iny
        lda SNAME,x
        sta (TP),y
        inx
        cpx SNLEN
        bne @c
        inc NSYMS
        bne @r
        inc NSYMS+1
@r:     rts

; DEFINE SNAME = EVAL (EUND MUST BE 0)
DEFSYM: jsr LOOKUP
        bcc @have
        jsr NEWSYM
        bra @set
@have:  ldy #S_FLAG
        lda (TP),y
        and #F_MAC
        bne @mac
        lda PASS
        cmp #2
        beq @p2
        lda (TP),y          ; PASS 1: ALREADY DEFINED?
        and #F_DEF
        beq @set
        lda #<M_TWICE
        ldy #>M_TWICE
        jmp ASMERR
@p2:    ldy #S_VAL          ; PASS 2: THE SAME VALUE AS IN PASS 1?
        lda (TP),y
        cmp EVAL
        bne @phase
        iny
        lda (TP),y
        cmp EVAL+1
        bne @phase
        ldy #S_FLAG
        lda (TP),y
        ora #F_DEF2
        sta (TP),y
        rts
@set:   ldy #S_VAL
        lda EVAL
        sta (TP),y
        iny
        lda EVAL+1
        sta (TP),y
        iny
        lda (TP),y
        ora #F_DEF
        sta (TP),y
        rts
@mac:   lda #<M_ISMAC
        ldy #>M_ISMAC
        jmp ASMERR
@phase: lda #<M_PHASE
        ldy #>M_PHASE
        jmp ASMERR
M_TWICE: .byte "THAT NAME IS ALREADY DEFINED",0
M_ISMAC: .byte "THAT IS A MACRO'S NAME",0
M_PHASE: .byte "THE VALUE CHANGED IN PASS 2: DEFINE IT BEFORE IT IS USED",0

;---------------------------------------------------------------------
; AN EXPRESSION AT PI -> EVAL, EUND, EFWD.  ERRORS GO TO ASMERR
;---------------------------------------------------------------------
EXPR:   stz EUND
        stz EFWD
        jsr TERM
@op:    jsr PEEK
        ldx #10
@f:     cmp OPS,x
        beq @got
        dex
        bpl @f
        rts                 ; NOT AN OPERATOR: THE END
@got:   sta EOP
        jsr PNEXT
        lda EOP             ; <> <= >=
        cmp #'<'
        beq @cmp2
        cmp #'>'
        bne @push
@cmp2:  jsr PEEK
        ldx #'N'
        cmp #'>'
        beq @c2
        cmp #'='
        bne @push
        ldx #'L'
        lda EOP
        cmp #'<'
        beq @c2
        ldx #'G'
@c2:    stx EOP
        jsr PNEXT
@push:
        lda EVAL+1          ; KEEP THE LEFT SIDE
        pha
        lda EVAL
        pha
        lda EOP
        pha
        jsr TERM
        pla
        sta EOP
        pla
        sta ETMP
        pla
        sta ETMP+1          ; ETMP = LEFT, EVAL = RIGHT
        lda EOP
        cmp #'+'
        bne @1
        clc
        lda ETMP
        adc EVAL
        sta EVAL
        lda ETMP+1
        adc EVAL+1
        sta EVAL+1
        bra @op
@1:     cmp #'-'
        bne @2
        sec
        lda ETMP
        sbc EVAL
        sta EVAL
        lda ETMP+1
        sbc EVAL+1
        sta EVAL+1
        jmp @op
@2:     cmp #'&'
        bne @3
        lda ETMP
        and EVAL
        sta EVAL
        lda ETMP+1
        and EVAL+1
        sta EVAL+1
        jmp @op
@3:     cmp #'^'
        bne @4
        lda ETMP
        eor EVAL
        sta EVAL
        lda ETMP+1
        eor EVAL+1
        sta EVAL+1
        jmp @op
@4:     cmp #'*'
        bne @5
        jsr MUL16
        jmp @op
@5:     cmp #'/'
        bne @6
        jsr DIV16
        jmp @op
@6:     cmp #'!'
        beq @or
        cmp #'|'
        beq @or
        jsr COMPARE         ; = <> < > <= >=
        jmp @op
@or:    lda ETMP            ; ! OR |
        ora EVAL
        sta EVAL
        lda ETMP+1
        ora EVAL+1
        sta EVAL+1
        jmp @op
OPS:    .byte "+-&^*/!|=<>"
; COMPARE ETMP WITH EVAL (UNSIGNED) BY EOP -> EVAL = 1 OR 0
COMPARE:
        ldx #0              ; X = 1 IF EQUAL
        ldy #0              ; Y = 1 IF LEFT >= RIGHT
        lda ETMP+1
        cmp EVAL+1
        bne @c
        lda ETMP
        cmp EVAL
        bne @c
        inx
@c:     bcc @lt
        iny
@lt:    lda EOP
        cmp #'='
        beq @eq
        cmp #'N'
        beq @ne
        cmp #'<'
        beq @lss
        cmp #'G'
        beq @ge
        cmp #'L'
        beq @le
        cpy #0              ; > : >= AND NOT EQUAL
        beq @f
@ne:    txa
        eor #1
        bra @s
@eq:    txa
        bra @s
@ge:    tya
        bra @s
@lss:   tya
        eor #1
        bra @s
@le:    txa
        bne @s
        tya
        eor #1
        bra @s
@f:     lda #0
@s:     sta EVAL
        stz EVAL+1
        rts

; EVAL = ETMP * EVAL
MUL16:  lda EVAL
        sta MV1
        lda EVAL+1
        sta MV1+1
        stz EVAL
        stz EVAL+1
        ldx #16
@l:     asl EVAL
        rol EVAL+1
        asl ETMP
        rol ETMP+1
        bcc @n
        clc
        lda EVAL
        adc MV1
        sta EVAL
        lda EVAL+1
        adc MV1+1
        sta EVAL+1
@n:     dex
        bne @l
        rts
; EVAL = ETMP / EVAL (/0 GIVES 0 IN PASS 1, AN ERROR IN PASS 2)
DIV16:  lda EVAL
        ora EVAL+1
        bne @ok
        lda PASS
        cmp #2
        bne @r
        lda #<M_DIV0
        ldy #>M_DIV0
        jmp ASMERR
@r:     rts
@ok:    lda EVAL
        sta MV1
        lda EVAL+1
        sta MV1+1
        stz MV2             ; REMAINDER
        stz MV2+1
        ldx #16
@l:     asl ETMP
        rol ETMP+1
        rol MV2
        rol MV2+1
        sec
        lda MV2
        sbc MV1
        tay
        lda MV2+1
        sbc MV1+1
        bcc @n
        sta MV2+1
        sty MV2
        inc ETMP
@n:     dex
        bne @l
        lda ETMP
        sta EVAL
        lda ETMP+1
        sta EVAL+1
        rts
M_DIV0: .byte "DIVIDING BY 0",0

; ONE TERM -> EVAL
TERM:   jsr PEEK
        cmp #'-'
        bne @1
        jsr PNEXT
        jsr TERM
        sec
        lda #0
        sbc EVAL
        sta EVAL
        lda #0
        sbc EVAL+1
        sta EVAL+1
        rts
@1:     cmp #'<'
        bne @2
        jsr PNEXT
        jsr TERM
        stz EVAL+1
        rts
@2:     cmp #'>'
        bne @3
        jsr PNEXT
        jsr TERM
        lda EVAL+1
        sta EVAL
        stz EVAL+1
        rts
@3:     cmp #'['
        bne @4
        jsr PNEXT
        lda EUND            ; (EXPR CLEARS THEM: KEEP THEM)
        pha
        lda EFWD
        pha
        jsr EXPR
        pla
        ora EFWD
        sta EFWD
        pla
        ora EUND
        sta EUND
        jsr PEEK
        cmp #']'
        bne BADEX
        jmp PNEXT
@4:     cmp #'$'
        bne @5
        jsr PNEXT
        jmp HEXNUM
@5:     cmp #'%'
        bne @6
        jsr PNEXT
        jmp BINNUM
@6:     cmp #$27            ; 'A  'A'  "A"
        beq @q
        cmp #'"'
        bne @7
@q:     sta QCH
        jsr PNEXT
        jsr PEEK
        beq BADEX
        sta EVAL
        stz EVAL+1
        jsr PNEXT
        jsr PEEK            ; (THE CLOSING QUOTE IF THERE IS ONE)
        cmp QCH
        bne @r
        jsr PNEXT
@r:     rts
@7:     cmp #'*'
        bne @8
        jsr PNEXT
        lda PC
        sta EVAL
        lda PC+1
        sta EVAL+1
        rts
@8:     cmp #'0'
        bcc @9
        cmp #'9'+1
        bcs @9
        jmp DECNUM
@9:     jsr GETNAME
        bcs BADEX
        jmp SYMVAL
BADEX:  lda #<M_BADEX
        ldy #>M_BADEX
        jmp ASMERR
M_BADEX: .byte "THIS EXPRESSION CAN'T BE READ",0

HEXNUM: stz EVAL
        stz EVAL+1
        ldy #0              ; DIGITS
@l:     jsr PEEK
        jsr UPPER
        sec
        sbc #'0'
        cmp #10
        bcc @d
        sbc #'A'-'0'-10
        cmp #10
        bcc @e
        cmp #16
        bcs @e
@d:     ldx #4
@s:     asl EVAL
        rol EVAL+1
        dex
        bne @s
        ora EVAL
        sta EVAL
        iny
        jsr PNEXT
        bra @l
@e:     cpy #0
        beq BADEX
        rts
BINNUM: stz EVAL
        stz EVAL+1
        ldy #0
@l:     jsr PEEK
        sec
        sbc #'0'
        cmp #2
        bcs @e
        lsr a
        rol EVAL
        rol EVAL+1
        iny
        jsr PNEXT
        bra @l
@e:     cpy #0
        bne :+
        jmp BADEX
:
        rts
DECNUM: stz EVAL
        stz EVAL+1
@l:     jsr PEEK
        sec
        sbc #'0'
        cmp #10
        bcs @e
        pha                 ; EVAL = EVAL*10 + DIGIT
        lda EVAL
        sta ETMP
        lda EVAL+1
        sta ETMP+1
        asl EVAL
        rol EVAL+1
        asl EVAL
        rol EVAL+1
        clc
        lda EVAL
        adc ETMP
        sta EVAL
        lda EVAL+1
        adc ETMP+1
        sta EVAL+1
        asl EVAL
        rol EVAL+1
        pla
        clc
        adc EVAL
        sta EVAL
        bcc @n
        inc EVAL+1
@n:     jsr PNEXT
        bra @l
@e:     rts

; THE VALUE OF SNAME -> EVAL.  PASS 1: NOT THERE YET = 0, EUND.
; PASS 2: NOT THERE = AN ERROR; NOT DEFINED AGAIN YET = EFWD
SYMVAL: jsr LOOKUP
        bcs @none
        ldy #S_FLAG
        lda (TP),y
        and #F_MAC
        bne @mac
        lda PASS            ; PASS 2: NOT DEFINED AGAIN YET = FURTHER ON
        cmp #2
        bne @v
        lda (TP),y
        and #F_DEF2
        bne @v
        lda #1
        sta EFWD
@v:     ldy #S_VAL
        lda (TP),y
        sta EVAL
        iny
        lda (TP),y
        sta EVAL+1
        rts
@none:  lda PASS
        cmp #2
        beq @undef
        lda #1
        sta EUND
        sta EFWD
        stz EVAL
        stz EVAL+1
        rts
@undef: jsr NAMEMSG
        lda #<M_UNDEF
        ldy #>M_UNDEF
        jmp ASMERRN
@mac:   lda #<M_ISMAC
        ldy #>M_ISMAC
        jmp ASMERR
M_UNDEF: .byte "NOT DEFINED: ",0
; SNAME -> ERRNM (FOR A MESSAGE)
NAMEMSG:
        ldx #0
@l:     cpx SNLEN
        beq @e
        lda SNAME,x
        sta ERRNM,x
        inx
        bra @l
@e:     stz ERRNM,x
        rts
