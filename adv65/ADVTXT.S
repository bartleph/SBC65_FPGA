;=====================================================================
; ADVTXT.S - PRINTING TEXT, WRAPPED AT WORDS TO THE SCREEN WIDTH
;=====================================================================
        .bss
COL:    .res 1              ; THE COLUMN THE NEXT CHARACTER GOES IN
WL:     .res 1              ; THE WORD BEING COLLECTED
WB:     .res 80
CAPNXT: .res 1              ; CAPITALISE THE NEXT LETTER
        .code

; ONE CHARACTER.  CR STARTS A NEW LINE; A SPACE ENDS A WORD.
WCH:    cmp #CR
        bne @1
        jsr WFLUSH
        jsr CRLF
        stz COL
        rts
@1:     cmp #' '
        bne @2
        jsr WFLUSH
        lda COL
        beq @r
        cmp WIDTH
        bcs @r
        lda #' '
        jsr OUTC
        inc COL
@r:     rts
@2:     ldx CAPNXT
        beq @3
        stz CAPNXT
        jsr UPPER
@3:     ldx WL
        cpx #79
        bcs @r
        sta WB,x
        inc WL
        rts
; PRINT THE WORD COLLECTED (ON A NEW LINE IF IT WON'T FIT)
WFLUSH: lda WL
        beq @r
        lda COL
        beq @p
        clc
        adc WL
        bcs @nl
        cmp WIDTH
        bcc @p
@nl:    jsr CRLF
        stz COL
@p:     ldx #0
@l:     lda WB,x
        jsr OUTC
        inx
        cpx WL
        bne @l
        lda COL
        clc
        adc WL
        sta COL
        stz WL
@r:     rts
; END THE LINE, IF ANYTHING IS ON IT
NEWL:   jsr WFLUSH
        lda COL
        beq @r
        jsr CRLF
        stz COL
@r:     rts
; A BLANK LINE AFTER WHAT WAS PRINTED
PARA:   jsr NEWL
        jmp CRLF

; PRINT THE TEXT AFTER THE JSR (0-ENDED)
PRS:    pla
        sta MP
        pla
        sta MP+1
@l:     inc MP
        bne @1
        inc MP+1
@1:     lda (MP)
        beq @e
        jsr WCH
        bra @l
@e:     lda MP+1
        pha
        lda MP
        pha
        rts

; PRINT THE GAME TEXT AT (TP).  $01 N IN IT PRINTS COUNTER N.
PRTXT:  lda TP
        ora TP+1
        beq @r
@l:     lda (TP)
        beq @r
        cmp #1
        beq @cnt
        cmp #2
        beq @jmp
        jsr WCH
@n:     inc TP
        bne @l
        inc TP+1
        bra @l
@cnt:   inc TP
        bne @c1
        inc TP+1
@c1:    lda (TP)
        jsr CNTPTR
        lda (ZCNT),y
        sta TMP
        iny
        lda (ZCNT),y
        sta TMP+1
        jsr PRNUM
        bra @n
@r:     rts
@jmp:   ldy #1              ; $02 LO HI: THE TEXT GOES ON THERE
        lda (TP),y
        tax
        iny
        lda (TP),y
        sta TP+1
        stx TP
        bra @l
; THE SAME WITH ITS FIRST LETTER IN CAPITALS
PRCAP:  lda #1
        sta CAPNXT
        jsr PRTXT
        stz CAPNXT
        rts
; TEXT AT A/Y
PRAY:   sta TP
        sty TP+1
        jmp PRTXT
