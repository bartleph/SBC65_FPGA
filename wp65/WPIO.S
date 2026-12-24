;=====================================================================
; WPIO.S - CONSOLE AND DOS CALLS FOR WP65 (FROM DB65)
;=====================================================================

; ---- CONSOLE --------------------------------------------------------
; THE ACIA HOLDS ONE BYTE, SO WHILE WE PRINT, KEYS THAT COME IN (AN
; ARROW IS 3 BYTES) ARE KEPT IN KBUF, OR A HELD-DOWN ARROW COULD LOSE
; ITS ESC [ AND LEAVE A STRAY LETTER
OUTC:   bit PRDEV           ; PRINTING TO THE NETWORK PRINTER?
        bmi OUTP
        pha
        phx
@w:     lda ACIAS
        lsr a               ; A KEY IN?  KEEP IT
        bcc @n
        jsr KSAVE
        bra @w
@n:     and #1              ; (TDRE)
        beq @w
        plx
        pla
        sta ACIAD
        rts
; OUTP: A TO THE DOS'S PRINTER, DEVICE #4 (THE 10CL025 BOARD SENDS IT TO
; THE NETWORK PRINTER THROUGH THE PI: SEE NETDRIVE/README.MD)
OUTP:   phx
        ldx OUTMASK
        pha
        lda #$08
        sta OUTMASK
        pla
        pha
        jsr OUTCH
        stx OUTMASK
        pla
        plx
        rts
; KP: A KEY IN?  KEEP IT (IN LONG LOOPS THAT DON'T PRINT; A IS LOST)
.macro  KP
        lda ACIAS
        lsr a
        bcc :+
        jsr KSAVEP
:
.endmacro
KSAVEP: php                 ; (SAFE IN DECIMAL MODE TOO)
        cld
        phx
        jsr KSAVE
        plx
        plp
        rts
KSAVE:  lda DROPN           ; DROPPING THE REST OF AN ARROW?
        beq @k
        dec DROPN
        lda ACIAD
        rts
@k:     lda KBT             ; ROOM = 15 - (KBT-KBH)
        sec
        sbc KBH
        and #15
        eor #15
        tax
        lda ACIAD
        and #$7F
        cmp #$1B            ; AN ARROW (ESC [ X) GOES IN WHOLE OR NOT AT ALL
        bne @one
        cpx #3
        bcs @put
        lda #2
        sta DROPN
        rts
@one:   cpx #1
        bcc @r
@put:   ldx KBT
        sta KBUF,x
        inx
        txa
        and #15
        sta KBT
@r:     rts
        .bss
KBUF:   .res 16
KBH:    .res 1
KBT:    .res 1
DROPN:  .res 1
        .code

RAWKEY: jsr KEYHIT
        bcc RAWKEY
        rts

; KEY WAITING?  C=1 AND A = KEY (CONSUMED), C=0 NONE.  KEEPS X AND Y
KEYHIT: lda PBK
        bne @y
        phx
        lda ACIAS           ; (ANOTHER COMING IN: KEEP IT TOO)
        lsr a
        bcc @k
        jsr KSAVE
@k:     ldx KBH             ; ONE KEPT?
        cpx KBT
        beq @p
        lda KBUF,x
        pha
        inx
        txa
        and #15
        sta KBH
        pla
        plx
        sec
        rts
@p:     plx
        lda ACIAS
        lsr a
        bcc @n
        lda ACIAD
        and #$7F
        sec
        rts
@y:     stz PBK
        sec
        rts
@n:     clc
        rts

; A KEY: ARROWS (ESC [ A-D OR ^E ^X ^S ^D) -> K_UP..K_LF, DEL -> BS
GETKEY: jsr RAWKEY
        cmp #$1B
        bne @ctl
        ldx #0              ; ESC: IS A [ FOLLOWING QUICKLY?
        ldy #24
@t:     jsr KEYHIT
        bcs @g
        dex
        bne @t
        dey
        bne @t
        lda #$1B
        rts
@g:     cmp #'['
        beq @br
        sta PBK
        lda #$1B
        rts
@br:    jsr RAWKEY
        cmp #'A'
        bcc GETKEY
        cmp #'D'+1
        bcs GETKEY
        sec
        sbc #'A'
        tax
        lda ARRMAP,x
        rts
@ctl:   cmp #$05
        bne @1
        lda #K_UP
        rts
@1:     cmp #$18
        bne @2
        lda #K_DN
        rts
@2:     cmp #$13
        bne @3
        lda #K_LF
        rts
@3:     cmp #$04
        bne @4
        lda #K_RT
        rts
@4:     cmp #$7F
        bne @r
        lda #$08
@r:     rts
ARRMAP: .byte K_UP,K_DN,K_RT,K_LF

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
        jsr OUTC
        bra @l
@e:     lda MP+1
        pha
        lda MP
        pha
        rts

; PRINT 0-ENDED TEXT AT (MP)
PRMP:   ldy #0
@l:     lda (MP),y
        beq @r
        jsr OUTC
        iny
        bne @l
@r:     rts

CRLF:   lda #$0D
        jsr OUTC
        lda #$0A
        jsr OUTC
        inc LCOUNT
        rts
SPACE:  lda #' '
        jmp OUTC
SPACES: tax                 ; A SPACES
        beq @r
@l:     jsr SPACE
        dex
        bne @l
@r:     rts

ESCB:   lda #$1B
        jsr OUTC
        lda #'['
        jmp OUTC
CLS:    jsr ESCB
        lda #'2'
        jsr OUTC
        lda #'J'
        jsr OUTC
        jsr ESCB
        lda #'H'
        jmp OUTC
CLEOL:  jsr ESCB
        lda #'K'
        jmp OUTC
REVON:  lda COLDEF          ; THE STATUS ROW, QUESTIONS, MESSAGES:
        beq @m              ;  WHITE ON BLUE, OR REVERSE
        jsr PRS
        .byte $1B,"[0;1;37;44m",0
        rts
@m:     jsr ESCB
        lda #'7'
        jsr OUTC
        lda #'m'
        jmp OUTC
REVOFF: jsr ESCB
        lda #'0'
        jsr OUTC
        lda #'m'
        jmp OUTC
; CURSOR TO LINE X, COLUMN Y (1-BASED)
GOTO:   phy
        phx
        jsr ESCB
        pla
        jsr PRDEC
        lda #';'
        jsr OUTC
        pla
        jsr PRDEC
        lda #'H'
        jmp OUTC

UPPER:  cmp #'a'
        bcc @r
        cmp #'z'+1
        bcs @r
        and #$DF
@r:     rts

; DOS CALLS.  THE COMMAND LINE IS BUILT IN CMDBUF; A DOS ERROR
; GOES TO DSKERR, WHICH ABANDONS THE COMMAND.
;=====================================================================
CMDSTART:
        stz CPOS
CMDSTR: ldy #0              ; APPEND 0-ENDED TEXT AT (MP)
@l:     lda (MP),y
        beq @r
        jsr CMDCH
        iny
        bra @l
@r:     rts
CMDCH:  ldx CPOS
        sta CMDBUF,x
        inc CPOS
        rts
CMDHEX: pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @n
        pla
        and #$0F
@n:     cmp #10
        bcc @d
        adc #6
@d:     adc #'0'
        jmp CMDCH
CMDNAME: ldx #0             ; THE FILE NAME IN FNAME, THEN CR
@l:     lda FNAME,x
        beq @e
        phx
        jsr CMDCH
        plx
        inx
        bra @l
@e:     lda #$0D
        jmp CMDCH
CMDEND: lda #$0D
        jmp CMDCH

DOSSET: lda #<CMDBUF
        sta INBUF
        lda #>CMDBUF
        sta INBUF+1
        stz CMDPOS
        lda #$28
        sta CMDLEN
        rts
DOSCALL: jsr DOSSET
        jsr DOCMD
        clc
        rts

; FIND THE FILE NAMED IN FNAME BY READING THE DIRECTORY (TRACK 12,
; SECTORS 1 AND 2) INTO DIRB.  C=0 FOUND: FTRK0 = START TRACK (BCD),
; FTRKN = NUMBER OF TRACKS.  C=1 NOT THERE.
FINDFILE:
        lda #0              ; "CA dd00=12,1" AND "CA dd+1 00=12,2"
        jsr DIRSEC
        lda #1
        jsr DIRSEC
        lda #<DIRB
        sta GP
        lda #>DIRB
        sta GP+1
@e:     ldy #0              ; COMPARE 14 CHARACTERS (NAME SPACE-PADDED)
        ldx #0
@c:     lda FNAME,x
        beq @pad
        inx
        bra @cmp
@pad:   lda #' '
@cmp:   cmp (GP),y
        bne @next
        iny
        cpy #14
        bne @c
        lda (GP),y          ; FOUND
        sta FTRK0
        iny
        lda (GP),y
        sed
        sec
        sbc FTRK0
        cld
        jsr BCDBIN
        inc a
        sta FTRKN
        clc
        rts
@next:  clc
        lda GP
        adc #16
        sta GP
        bcc @e
        inc GP+1
        lda GP+1
        cmp #>(DIRB+512)
        bne @e
        sec
        rts
DIRSEC: pha                 ; READ DIRECTORY SECTOR A+1 TO DIRB+A*256
        lda #<DIRCA
        sta MP
        lda #>DIRCA
        sta MP+1
        jsr CMDSTART
        pla
        pha
        clc
        adc #>DIRB
        jsr CMDHEX
        lda #0
        jsr CMDHEX
        lda #<DIRTS
        sta MP
        lda #>DIRTS
        sta MP+1
        jsr CMDSTR
        pla
        clc
        adc #'1'
        jsr CMDCH
        jsr CMDEND
        jmp DOSCALL
DIRCA:  .byte "CA ",0
DIRTS:  .byte "=12,",0

; SELECT DRIVE A (1-16 = A-P) WITH THE DOS "SE" COMMAND, IF IT ISN'T ALREADY
SETDRV: cmp DRIVE
        beq @r
        pha
        lda #<SECMD
        sta MP
        lda #>SECMD
        sta MP+1
        jsr CMDSTART
        pla
        ora #$40
        jsr CMDCH
        jsr CMDEND
        jmp DOSCALL
@r:     rts
SECMD:  .byte "SE ",0

BCDBIN: pha                 ; BCD A -> BINARY
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        pla
        and #$0F
@l:     cpx #0
        beq @r
        clc
        adc #10
        dex
        bra @l
@r:     rts
