        .setcpu "65C02"
        .org $6000
START:  ldx #0
LOOP:   lda MSG,x
        beq DONE
        jsr PUT
        inx
        bra LOOP
DONE:   lda #$42
        rts
        .res $6010-*
PUT:    sta $7000,x
        jsr $F00F
        rts
        .res $6020-*
MSG:    .byte "HI",0
