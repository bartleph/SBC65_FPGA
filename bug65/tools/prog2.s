        .setcpu "65C02"
        .org $6000
START:  lda #$77
        sta $50
        jsr SUB
        lda $50
        sta $7010
        ldx #0
        jmp (VEC)
BACK:   brk
        .byte 0
        nop
        rts
SUB:    ldy #3
@l:     dey
        bne @l
        rts
VEC:    .word BACK
