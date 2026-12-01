;************************************************************************
;* DIS.S - 65C02 DISASSEMBLER FOR THE OS-65D V3.3 ROM DOS               *
;*                                                                      *
;* THE DA COMMAND THAT USED THESE TABLES HAS GONE, TO MAKE ROOM FOR    *
;* THE RAM DISK; BUG65'S D KEY SHOWS A DISASSEMBLY INSTEAD. THE TABLES  *
;* STAY HERE FOR BUG65 (WHICH FINDS THEM THROUGH ITS ROMSYM.INC).       *
;*                                                                      *
;* KNOWS ALL 212 W65C02S OPCODES, INCLUDING RMB/SMB/BBR/BBS, WAI, STP. *
;*                                                                      *
;* TABLES ARE MADE BY GENTAB.PY FROM ITS OPCODE LIST.                  *
;************************************************************************

; INSTRUCTION LENGTH FOR EACH MODE
LENT:   .byte 1,1,2,2,2,2,3,3,3,3,2,2,2,3,2,3

; OPERAND TEMPLATES FOR EACH MODE
TPLOFF: .byte T_IMP-TPL,T_ACC-TPL,T_IMM-TPL,T_ZP-TPL
        .byte T_ZPX-TPL,T_ZPY-TPL,T_ABS-TPL,T_ABX-TPL
        .byte T_ABY-TPL,T_IND-TPL,T_IZX-TPL,T_IZY-TPL
        .byte T_ZPI-TPL,T_IAX-TPL,T_REL-TPL,T_ZPR-TPL
TPL:
T_IMP:  .byte 0
T_ACC:  .byte "A",0
T_IMM:  .byte "#$b",0
T_ZP:   .byte "$b",0
T_ZPX:  .byte "$b,X",0
T_ZPY:  .byte "$b,Y",0
T_ABS:  .byte "$w",0
T_ABX:  .byte "$w,X",0
T_ABY:  .byte "$w,Y",0
T_IND:  .byte "($w)",0
T_IZX:  .byte "($b,X)",0
T_IZY:  .byte "($b),Y",0
T_ZPI:  .byte "($b)",0
T_IAX:  .byte "($w,X)",0
T_REL:  .byte "$r",0
T_ZPR:  .byte "$b,$r",0

; ---- generated tables (gentab.py) ----
; (NAMES, THE MNEMONICS' LETTERS, MOVED INTO BUG65 TO MAKE ROOM IN
;  THE ROM FOR THE RAM DISK)

; MNET: mnemonic number for each opcode $00-$FF
MNET:
        .byte 13,37,70,70,64,37, 2,46,39,37, 2,70,64,37, 2, 3  ; $00 BRK ORA ??? ??? TSB ORA ASL RMB PHP ORA ASL ??? TSB ORA ASL BBR
        .byte 11,37,37,70,63,37, 2,46,16,37,27,70,63,37, 2, 3  ; $10 BPL ORA ORA ??? TRB ORA ASL RMB CLC ORA INC ??? TRB ORA ASL BBR
        .byte 31, 1,70,70, 8, 1,47,46,43, 1,47,70, 8, 1,47, 3  ; $20 JSR AND ??? ??? BIT AND ROL RMB PLP AND ROL ??? BIT AND ROL BBR
        .byte  9, 1, 1,70, 8, 1,47,46,52, 1,23,70, 8, 1,47, 3  ; $30 BMI AND AND ??? BIT AND ROL RMB SEC AND DEC ??? BIT AND ROL BBR
        .byte 49,26,70,70,70,26,35,46,38,26,35,70,30,26,35, 3  ; $40 RTI EOR ??? ??? ??? EOR LSR RMB PHA EOR LSR ??? JMP EOR LSR BBR
        .byte 14,26,26,70,70,26,35,46,18,26,41,70,70,26,35, 3  ; $50 BVC EOR EOR ??? ??? EOR LSR RMB CLI EOR PHY ??? ??? EOR LSR BBR
        .byte 50, 0,70,70,60, 0,48,46,42, 0,48,70,30, 0,48, 3  ; $60 RTS ADC ??? ??? STZ ADC ROR RMB PLA ADC ROR ??? JMP ADC ROR BBR
        .byte 15, 0, 0,70,60, 0,48,46,54, 0,45,70,30, 0,48, 3  ; $70 BVS ADC ADC ??? STZ ADC ROR RMB SEI ADC PLY ??? JMP ADC ROR BBR
        .byte 12,56,70,70,59,56,58,55,25, 8,66,70,59,56,58, 4  ; $80 BRA STA ??? ??? STY STA STX SMB DEY BIT TXA ??? STY STA STX BBS
        .byte  5,56,56,70,59,56,58,55,68,56,67,70,60,56,60, 4  ; $90 BCC STA STA ??? STY STA STX SMB TYA STA TXS ??? STZ STA STZ BBS
        .byte 34,32,33,70,34,32,33,55,62,32,61,70,34,32,33, 4  ; $A0 LDY LDA LDX ??? LDY LDA LDX SMB TAY LDA TAX ??? LDY LDA LDX BBS
        .byte  6,32,32,70,34,32,33,55,19,32,65,70,34,32,33, 4  ; $B0 BCS LDA LDA ??? LDY LDA LDX SMB CLV LDA TSX ??? LDY LDA LDX BBS
        .byte 22,20,70,70,22,20,23,55,29,20,24,69,22,20,23, 4  ; $C0 CPY CMP ??? ??? CPY CMP DEC SMB INY CMP DEX WAI CPY CMP DEC BBS
        .byte 10,20,20,70,70,20,23,55,17,20,40,57,70,20,23, 4  ; $D0 BNE CMP CMP ??? ??? CMP DEC SMB CLD CMP PHX STP ??? CMP DEC BBS
        .byte 21,51,70,70,21,51,27,55,28,51,36,70,21,51,27, 4  ; $E0 CPX SBC ??? ??? CPX SBC INC SMB INX SBC NOP ??? CPX SBC INC BBS
        .byte  7,51,51,70,70,51,27,55,53,51,44,70,70,51,27, 4  ; $F0 BEQ SBC SBC ??? ??? SBC INC SMB SED SBC PLX ??? ??? SBC INC BBS

; MODET: addressing mode, two opcodes per byte (even opcode in the
; high nibble). 0 IMP 1 ACC 2 IMM 3 ZP 4 ZP,X 5 ZP,Y 6 ABS 7 ABS,X
; 8 ABS,Y 9 (ABS) 10 (ZP,X) 11 (ZP),Y 12 (ZP) 13 (ABS,X) 14 REL 15 ZP,REL
MODET:
        .byte $0A,$00,$33,$33,$02,$10,$66,$6F  ; $00-$0F
        .byte $EB,$C0,$34,$43,$08,$10,$67,$7F  ; $10-$1F
        .byte $6A,$00,$33,$33,$02,$10,$66,$6F  ; $20-$2F
        .byte $EB,$C0,$44,$43,$08,$10,$77,$7F  ; $30-$3F
        .byte $0A,$00,$03,$33,$02,$10,$66,$6F  ; $40-$4F
        .byte $EB,$C0,$04,$43,$08,$00,$07,$7F  ; $50-$5F
        .byte $0A,$00,$33,$33,$02,$10,$96,$6F  ; $60-$6F
        .byte $EB,$C0,$44,$43,$08,$00,$D7,$7F  ; $70-$7F
        .byte $EA,$00,$33,$33,$02,$00,$66,$6F  ; $80-$8F
        .byte $EB,$C0,$44,$53,$08,$00,$67,$7F  ; $90-$9F
        .byte $2A,$20,$33,$33,$02,$00,$66,$6F  ; $A0-$AF
        .byte $EB,$C0,$44,$53,$08,$00,$77,$8F  ; $B0-$BF
        .byte $2A,$00,$33,$33,$02,$00,$66,$6F  ; $C0-$CF
        .byte $EB,$C0,$04,$43,$08,$00,$07,$7F  ; $D0-$DF
        .byte $2A,$00,$33,$33,$02,$00,$66,$6F  ; $E0-$EF
        .byte $EB,$C0,$04,$43,$08,$00,$07,$7F  ; $F0-$FF
