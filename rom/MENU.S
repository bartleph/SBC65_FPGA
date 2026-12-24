; ----------------------------------------------------------------------
; MENU - THE START-UP MENU (IN ROM, SO IT IS STILL THERE WHEN A PROGRAM
; THAT USES ALL THE RAM RETURNS).  SHOWN AT POWER-UP AND AFTER F10, AND
; BY THE DOS COMMAND  MN.  EACH CHOICE SELECTS A DRIVE AND RUNS A DOS
; COMMAND; WHEN THE PROGRAM ENDS (RTS), THE MENU COMES BACK.
;
; THE CHOICES COME FROM THE FILE  MENU  ON DRIVE A, A WP65 DOCUMENT
; (ITS FIRST TRACK IS READ INTO $7000-$77FF EACH TIME THE MENU IS
; SHOWN).  WITHOUT IT, THE SHORT TABLE MNTAB BELOW IS USED.  EACH LINE:
;   1C CALC65 spreadsheet | MR CALC65.APP
;       KEY, DRIVE, WHAT THE MENU SHOWS, "|", THE DOS COMMAND
;   ANY OTHER LINE (NO "|")   SHOWN AS IT IS: A TITLE, A BLANK LINE
;   ; A COMMENT              NOT SHOWN
; D (OR ESC) IS ALWAYS "DOS PROMPT".
; ----------------------------------------------------------------------
MNDIAL  = $2E1E             ; CMDBUF
MNKEY   = MNDIAL+$27        ; (ITS LAST BYTE: THE KEY PRESSED)
MNBUF   = $7000             ; THE MENU FILE'S FIRST TRACK (DOSX'S CO/TY AREA)
MNP     = $AE               ; POINTER INTO THE MENU TEXT (ZERO PAGE)
MNB     = $AC               ; THE START OF THE MENU TEXT
;   $AC-$AF BELONG TO THE DOS (PU CALLS CODE AT $00AC), SO THE MENU
;   KEEPS THEIR CONTENTS AT MNZS WHILE IT USES THEM, AND PUTS THEM
;   BACK BEFORE EVERY DOS CALL.
MNZS    = MNBUF-4           ; ($6FFC-$6FFF)
MNCB    = MNBUF-$80         ; THE CHOSEN DRIVE AND COMMAND ($6F80-)
FINDNM  = L_F0D2            ; DOS: THE FILE NAMED AT (INBUF) -> (ENTPL)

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
.if FPGA48
@d:     jmp TICHK           ; ("TI", THE CLOCK, IS CHECKED THERE)
.else
@d:     jmp $D000
.endif

MENU:   ldx #$28            ; (THE DOS PROMPT'S STACK)
        txs
        lda #<MNROM         ; NO FILE (OR AN ERROR): THE TABLE IN ROM
        ldy #>MNROM
        jsr SETERR
        ldx #MNSEA-MNSTRS   ; "SE A"
        jsr MNCMD
        ldx #MNMLM-MNSTRS   ; FIND "MENU" (ERR #C IF IT ISN'T THERE)
        jsr MNSET
        jsr FINDNM
        ldx #MNCAS-MNSTRS   ; "CA 7000=TT,1"
        jsr MNSET
        ldy #14
        lda (ENTPL),y       ; START TRACK (BCD): TWO DIGITS
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        ora #'0'
        sta MNDIAL+8
        pla
        and #$0F
        ora #'0'
        sta MNDIAL+9
        jsr DOCMD
        lda MNBUF           ; A WP65 DOCUMENT?  (START $3A7D)
        cmp #$7D
        bne MNROM
        lda MNBUF+1
        cmp #$3A
        bne MNROM
.if FPGA48
        jsr MNHOOK          ; (AT START-UP: THE NETWORK SETTINGS TOO)
.else
        jsr MNSAVE
.endif
        sec                 ; ITS END: MNBUF + (END - $3A79), IN THIS TRACK
        lda MNBUF+2
        sbc #$79
        sta MNP
        lda MNBUF+3
        sbc #$3A
        cmp #8
        bcc @in
        lda #7
@in:    clc
        adc #>MNBUF
        sta MNP+1
        lda #0
        sta (MNP)
        lda #<(MNBUF+5)
        ldy #>(MNBUF+5)
        bra MNSHOW
MNROM:  ldx #$28
        txs
        jsr MNSAVE
        lda #<MNTAB
        ldy #>MNTAB
MNSHOW: sta MNB
        sty MNB+1
        lda #<MNERR
        ldy #>MNERR
        jsr SETERR
        jsr PRINT
        .byte $1B,"[2J",$1B,"[H",$0D,$0A,0
        jsr MNTOP
@l:     lda (MNP)           ; EACH LINE
        beq @k
        cmp #';'
        beq @n
        jsr MNBAR
        bcc @t
        jsr PRINT           ; A CHOICE:  "    1   CALC65 spreadsheet"
        .byte "    ",0
        lda (MNP)
        jsr OUTCH
        jsr PRINT
        .byte "  ",0
        ldy #2
@d:     lda (MNP),y         ; (UP TO THE "|")
        cmp #'|'
        beq @e
        jsr OUTCH
        iny
        bra @d
@t:     ldy #0              ; ANY OTHER LINE, AS IT IS
@tl:    lda (MNP),y
        beq @e
        cmp #$0D
        beq @e
        jsr OUTCH
        iny
        bne @tl
@e:     jsr PRINT
        .byte $0D,$0A,0
@n:     jsr MNNEXT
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
        jsr MNTOP
@f:     lda (MNP)           ; FIND ITS LINE
        bne @f1
        jsr MNREST
        jmp MENU
@f1:    jsr MNBAR
        bcc @fn
        lda (MNP)
        jsr UCASE
        cmp MNKEY
        beq @go
@fn:    jsr MNNEXT
        bra @f
@dos:   jsr MNREST
        jmp PROMPT
@go:    sty MNKEY           ; (WHERE THE "|" IS)
        ldy #1              ; KEEP THE DRIVE AND THE COMMAND AT MNCB
        lda (MNP),y
        jsr UCASE
        sta MNCB
        ldy MNKEY           ; THE COMMAND, AFTER THE "|" AND SPACES
@s:     iny
        lda (MNP),y
        cmp #' '
        beq @s
        ldx #1
@c:     lda (MNP),y
        beq @ce
        cmp #$0D
        beq @ce
        sta MNCB,x
        inx
        iny
        cpx #$27
        bcc @c
@ce:    lda #$0D
        sta MNCB,x
        jsr MNREST          ; (THE DOS'S ZERO PAGE BACK FIRST)
        jsr PRINT
        .byte $0D,$0A,0
        ldx #MNSEA-MNSTRS   ; "SE D"
        jsr MNSET
        lda MNCB
        sta MNDIAL+3
        jsr DOCMD
        ldx #0              ; THE COMMAND
@q:     lda MNCB+1,x
        sta MNDIAL,x
        inx
        cmp #$0D
        bne @q
        jsr MNRUN
        jsr DOCMD
        jmp MENU

; KEEP / PUT BACK THE DOS'S $AC-$AF
MNSAVE: ldx #3
@l:     lda MNB,x
        sta MNZS,x
        dex
        bpl @l
        rts
MNREST: ldx #3
@l:     lda MNZS,x
        sta MNB,x
        dex
        bpl @l
        rts

MNTOP:  lda MNB             ; BACK TO THE FIRST LINE
        sta MNP
        lda MNB+1
        sta MNP+1
        rts
; A "|" ON THIS LINE?  C=1: Y = WHERE
MNBAR:  ldy #0
@l:     lda (MNP),y
        beq @no
        cmp #$0D
        beq @no
        cmp #'|'
        beq @y
        iny
        bne @l
@no:    clc
        rts
@y:     sec
        rts
; ON TO THE NEXT LINE (OR STAY AT THE 0 AT THE END)
MNNEXT: lda (MNP)
        beq @r
        inc MNP
        bne @1
        inc MNP+1
@1:     cmp #$0D
        bne MNNEXT
@r:     rts
; COMMAND X OF MNSTRS INTO CMDBUF (WITH ITS CR); MNCMD ALSO RUNS IT
MNCMD:  jsr MNSET
        jmp DOCMD
MNSET:  ldy #0
@c:     lda MNSTRS,x
        sta MNDIAL,y
        inx
        iny
        cmp #$0D
        bne @c
MNRUN:  lda #<MNDIAL
        sta INBUF
        lda #>MNDIAL
        sta INBUFH
        lda #0
        sta CMDPOS
        lda #$28
        sta CMDLEN
        rts
.if FPGA48
MNGO:   jsr MNRUN           ; RUN THE COMMAND ALREADY IN CMDBUF (FOR AS)
        jmp DOCMD
.endif
MNSTRS:
MNSEA:  .byte "SE A",$0D
MNMLM:  .byte "ML MENU",$0D
MNCAS:  .byte "CA 7000=00,1",$0D

; A DOS ERROR (THE DOS HAS PRINTED IT)
MNERR:  jsr PRINT
        .byte "  - press a key",0
        jsr GETKEY
        jmp MENU

; THE CHOICES WHEN THERE IS NO MENU FILE.  A 0 ENDS THEM.
.if FPGA48
MNTAB:  .byte "  (no MENU file)",$0D,$0D   ; (SHORT: ROOM FOR NETQ, SETRD, MNHOOK, PRGO)
.else
MNTAB:  .byte "  SBC65 FPGA  -  65C02D V4.2",$0D
        .byte "  (no MENU file on drive A)",$0D,$0D
.endif
        .byte "1A BASIC|BA",$0D
        .byte "2A Assembler|AS",$0D
        .byte 0

.if FPGA48
; ----------------------------------------------------------------------
; THE NETWORK DRIVE (10CL025, XROM.S): THE RAM DISK'S DRIVE, WITH NETF
; BIT 7 SET.  RAMRD AND RAMWR CALL RAMTRK FIRST; FOR THE NETWORK DRIVE
; NETQ GOES TO THE EXTENSION ROM, WHICH DOES THE WHOLE BLOCK AND
; RETURNS TO RAMRD'S / RAMWR'S CALLER.  NETF IS CLEARED WHEN MO MAKES A
; RAM DISK, AND AT START-UP (XBOOT); AFTER POWER-UP RAMDRV = 0 KEEPS
; THIS FROM RUNNING ON THE 10CL006, WHICH HAS NO EXTENSION ROM.
NETQ:   bit NETF
        bmi @n
        lda CURTRK
        rts
@n:     jmp XNETGO
SETRD:  sta RAMDRV
        stz NETF
        rts
; MNHOOK - THE MENU FILE IS AT MNBUF.  THE FIRST TIME AFTER A RESET
; (MNBOOT SET NETF BIT 6), THE EXTENSION ROM TAKES THE ;IP, ;SERVER AND
; ;DRIVE LINES FROM IT (XROM.S XBOOT).  NOTHING ON THE 10CL006.
MNHOOK: lda #$40
        trb NETF
        beq @s
        lda #'@'
        jsr XGO
@s:     jmp MNSAVE
; PRGO - OUTPUT DEVICE #4, THE PRINTER: THE CHARACTER (IN CHRSAV) TO THE
; EXTENSION ROM, WHICH SENDS IT TO THE NETWORK PRINTER (XROM.S XPRCH).
; NOTHING ON THE 10CL006, AS BEFORE.
PRGO:   lda #'P'
        jmp XGO
.endif
