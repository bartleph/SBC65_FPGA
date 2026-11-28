; ----------------------------------------------------------------------
; MENU - THE START-UP MENU (IN ROM, SO IT IS STILL THERE WHEN A PROGRAM
; THAT USES ALL THE RAM RETURNS).  SHOWN AT POWER-UP AND AFTER F10, AND
; BY THE DOS COMMAND  MN.  EACH CHOICE SELECTS A DRIVE AND RUNS A DOS
; COMMAND; WHEN THE PROGRAM ENDS (RTS), THE MENU COMES BACK.
;
; TO CHANGE THE CHOICES, EDIT MNTAB: KEY, DRIVE, DESCRIPTION, COMMAND.
; ----------------------------------------------------------------------
MNDIAL  = $2E1E             ; CMDBUF
MNKEY   = MNDIAL+$27        ; (ITS LAST BYTE: THE KEY PRESSED)

; MNCHK - "MN" GOES TO THE MENU, ANY OTHER COMMAND TO DOSX AS BEFORE
MNCHK:  ldy #0
        lda (INBUF),y
        jsr UCASE
        cmp #'M'
        bne @d
        iny
        lda (INBUF),y
        jsr UCASE
        cmp #'N'
        beq MENU
@d:     jmp $D000

MENU:   ldx #$28            ; (THE DOS PROMPT'S STACK)
        txs
        lda #<MNERR
        ldy #>MNERR
        jsr SETERR
        jsr PRINT
        .byte $1B,"[2J",$1B,"[H",$0D,$0A
        .byte "  SBC65 FPGA  -  OS-65D V3.3",$0D,$0A,$0D,$0A,0
        ldx #0              ; THE CHOICES
@l:     lda MNTAB,x
        beq @k
        jsr PRINT
        .byte "    ",0
        lda MNTAB,x
        jsr OUTCH
        jsr PRINT
        .byte "   ",0
        inx
        inx
        jsr MNSTR           ; DESCRIPTION
        jsr PRINT
        .byte $0D,$0A,0
        jsr MNSKIP          ; (COMMAND)
        bra @l
@k:     jsr PRINT
        .byte "    D   DOS prompt",$0D,$0A,$0D,$0A
        .byte "  Choose: ",0
        jsr GETKEY
        jsr UCASE
        cmp #'D'
        beq @dos
        cmp #$1B
        beq @dos
        sta MNKEY
        ldx #0
@f:     lda MNTAB,x         ; FIND THE KEY
        bne @t
        jmp MENU
@t:     cmp MNKEY
        beq @go
        inx
        inx
        jsr MNSKIP
        jsr MNSKIP
        bra @f
@go:    jsr PRINT
        .byte $0D,$0A,0
        phx                 ; "SE D"
        lda MNTAB+1,x
        sta MNDIAL+3
        ldx #2
@s:     lda MNSE,x
        sta MNDIAL,x
        dex
        bpl @s
        ldy #4
        jsr MNDO
        plx
        inx
        inx
        jsr MNSKIP          ; THE COMMAND
        jsr MNRUN
        jmp MENU
@dos:   jmp PROMPT

; PRINT THE TEXT AT MNTAB,X; X AFTER ITS 0
MNSTR:  lda MNTAB,x
        inx
        cmp #0
        beq @r
        jsr OUTCH
        bra MNSTR
@r:     rts
MNSKIP: lda MNTAB,x
        inx
        cmp #0
        bne MNSKIP
        rts
; RUN THE DOS COMMAND AT MNTAB,X
MNRUN:  ldy #0
@c:     lda MNTAB,x
        beq @e
        sta MNDIAL,y
        inx
        iny
        bra @c
@e:
MNDO:   lda #$0D            ; (Y = LENGTH)
        sta MNDIAL,y
        lda #<MNDIAL
        sta INBUF
        lda #>MNDIAL
        sta INBUFH
        lda #$28
        sta CMDLEN
        jmp DOCMD

; A DOS ERROR (THE DOS HAS PRINTED IT)
MNERR:  jsr PRINT
        .byte "  - press a key",0
        jsr GETKEY
        jmp MENU

; KEY, DRIVE, DESCRIPTION, 0, COMMAND, 0 ... THEN 0
MNTAB:
        .byte "1C", "CALC65 spreadsheet",0, "MR CALC65.APP",0
        .byte "2C", "DB65 database",0,      "MR DB65.APP",0
        .byte "3C", "WP65 word processor",0, "MR WP65.APP",0
        .byte "4C", "Space Invaders",0,     "MR INVADERS.MC",0
        .byte "5A", "BASIC",0,              "BA",0
        .byte "6A", "Assembler",0,          "AS",0
        .byte 0
MNSE:   .byte "SE "
