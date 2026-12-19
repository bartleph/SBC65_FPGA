;=====================================================================
; NET65 - FIRST STEPS ON THE NETWORK FOR THE SBC65 (10CL025 BUILD):
;         THE DAUGHTER BOARD'S ETHERNET PORT AT $C0F0 (RTL/ETH_MII.VHD).
;
; BUILD:  ca65 --cpu 65C02 NET.S -o NET.o ; ld65 -C net.cfg NET.o -o NET.BIN
; RUN:    HL (NET65.HEX), GO 3B00.   SAVE: MS 3B00 46FF NET65
;
; IT ANSWERS ARP ("WHO HAS THIS IP ADDRESS?") AND PING FROM ANY OTHER
; MACHINE ON THE NETWORK, AND CAN PING ONE ITSELF.  (WITHOUT NET65 THE
; HARDWARE ANSWERS THEM; WHILE IT RUNS, IT DOES, TO SAY WHO PINGED.)
; THE IP ADDRESS IS THE HARDWARE'S, SHARED WITH ITS TELNET SERVER:
;   P  PING AN ADDRESS (4 TIMES)     I  CHANGE THIS MACHINE'S ADDRESS
;   L  LINK STATE (FROM THE PHY)     Q  BACK TO THE DOS
; WHILE IT WAITS FOR A KEY IT KEEPS ANSWERING, AND SAYS WHO PINGED IT.
;
; MEMORY: $3B00 PROGRAM, $4800 RECEIVED FRAME, $4E00 FRAME TO SEND.
;=====================================================================
        .setcpu "65C02"

ACIAS   = $C080
ACIAD   = $C081

ESTAT   = $C0F0             ; R: B0 FRAME WAITING, B1 SENDING, B2 PHY SET UP,
                            ;    B3 FRAMES LOST.  W: B0 DONE, B1 SEND
EPTRL   = $C0F1
EPTRH   = $C0F2             ; B7 = 1: THE SEND BUFFER
EDATA   = $C0F3
ERXL    = $C0F4             ; LENGTH OF THE RECEIVED FRAME
ERXH    = $C0F5
ETXL    = $C0F6             ; LENGTH TO SEND
ETXH    = $C0F7
EMDIO   = $C0F8             ; B0 MDC, B1 OUT, B2 DRIVE; R: B4 IN
EMAC    = $C0F9             ; 6 BYTES (PAGE 0); PAGE 1: THE IP ADDRESS
EID     = $C0FF             ; R: $45.  W: B1 FRAMES TO US, B2 WE ANSWER
                            ; ARP AND PING, B7 PAGE 1
ECTL    = EID
CTL_ON  = $06               ; WHILE NET65 RUNS (TELNET STAYS IN HARDWARE)

RXB     = $4800
TXB     = $4E00
MAXF    = 1514

ZPBASE  = $30
ZPSIZE  = $10
CR      = $0D
LF      = $0A
ESC     = $1B
BS      = $08

        .zeropage
MP:     .res 2              ; MESSAGES
P:      .res 2              ; COPY / CHECKSUM POINTER
N:      .res 2              ; COUNT
CK:     .res 4              ; CHECKSUM: LOW, HIGH, CARRIES (16 BITS)
T:      .res 2

        .bss
ZPSAVE: .res ZPSIZE
SAVESP: .res 1
MYIP:   .res 4
MYMAC:  .res 6
PIP:    .res 4              ; THE ADDRESS WE ARE PINGING
PMAC:   .res 6
PMACOK: .res 1              ; ITS MAC ADDRESS IS KNOWN
GOTREP: .res 1              ; A REPLY TO OUR PING CAME
SEQ:    .res 1
RXLEN:  .res 2
TXLEN:  .res 2
IPLEN:  .res 2
TRIES:  .res 1
WCNT:   .res 3
PHYAD:  .res 1
MDV:    .res 2
LBUF:   .res 32
LPOS:   .res 1
NUM:    .res 2
OCT:    .res 1
        .code

;---------------------------------------------------------------------
START:  tsx
        stx SAVESP
        cld
        ldx #ZPSIZE-1
@z:     lda ZPBASE,x
        sta ZPSAVE,x
        dex
        bpl @z
        lda EID
        cmp #$45
        beq @hw
        lda #<M_NOHW
        ldy #>M_NOHW
        jsr PRS
        jmp QUIT
@hw:    lda #<M_TITLE
        ldy #>M_TITLE
        jsr PRS
        lda #CTL_ON|$80         ; THE ADDRESS THE HARDWARE HAS
        sta ECTL
        ldx #3
@d:     lda EMAC,x
        sta MYIP,x
        dex
        bpl @d
        lda #CTL_ON             ; FRAMES TO US; WE ANSWER ARP AND PING
        sta ECTL
        jsr SETMAC
        jsr ASKIP
        jsr SHOWME
        jsr LINK
MENU:   lda #<M_MENU
        ldy #>M_MENU
        jsr PRS
@k:     jsr POLL                ; ANSWER THE NETWORK UNTIL A KEY COMES
        jsr KEYHIT
        bcc @k
        and #$DF                ; UPPER CASE
        cmp #'P'
        beq @p
        cmp #'I'
        beq @i
        cmp #'L'
        beq @l
        cmp #'Q'
        beq QUIT
        bra @k
@p:     jsr PING
        bra MENU
@i:     jsr ASKIP
        jsr SHOWME
        bra MENU
@l:     jsr LINK
        bra MENU

QUIT:   stz ECTL                ; THE HARDWARE ANSWERS AGAIN
        jsr CRLF
        ldx #ZPSIZE-1
@z:     lda ZPSAVE,x
        sta ZPBASE,x
        dex
        bpl @z
        ldx SAVESP
        txs
        rts

; THE IP ADDRESS TO THE HARDWARE, AND THE MAC ADDRESS: 02:65:02:00:00
; AND THE LAST BYTE OF THE IP ADDRESS, SO TWO SBCS ON ONE NETWORK DIFFER
SETMAC: lda #CTL_ON|$80
        sta ECTL
        ldx #3
@i:     lda MYIP,x
        sta EMAC,x
        dex
        bpl @i
        lda #CTL_ON
        sta ECTL
        lda MYIP+3
        sta EMAC+5
        ldx #5
@m:     lda EMAC,x
        sta MYMAC,x
        dex
        bpl @m
        rts

; ASK FOR THIS MACHINE'S ADDRESS (RETURN KEEPS IT)
ASKIP:  lda #<M_ASKIP
        ldy #>M_ASKIP
        jsr PRS
        lda #<MYIP
        ldy #>MYIP
        jsr PRIP
        lda #<M_ASK2
        ldy #>M_ASK2
        jsr PRS
        jsr GETLN
        bcs @x                  ; ESC
        lda LBUF
        beq @x                  ; RETURN: KEEP IT
        lda #<MYIP
        ldy #>MYIP
        jsr PARSEIP
        bcc @ok
        lda #<M_BADIP
        ldy #>M_BADIP
        jsr PRS
        bra ASKIP
@ok:    jsr SETMAC
@x:     rts

SHOWME: lda #<M_ME
        ldy #>M_ME
        jsr PRS
        lda #<MYIP
        ldy #>MYIP
        jsr PRIP
        lda #<M_MAC
        ldy #>M_MAC
        jsr PRS
        ldx #0
@m:     lda MYMAC,x
        jsr PRHEX
        cpx #5
        beq @e
        lda #':'
        jsr OUTC
        inx
        bra @m
@e:     jmp CRLF

;---------------------------------------------------------------------
; P: PING AN ADDRESS FOUR TIMES
PING:   lda #<M_ASKP
        ldy #>M_ASKP
        jsr PRS
        jsr GETLN
        bcs @x
        lda LBUF
        beq @x
        lda #<PIP
        ldy #>PIP
        jsr PARSEIP
        bcc @ok
        lda #<M_BADIP
        ldy #>M_BADIP
        jsr PRS
@x:     rts
@ok:    stz PMACOK
        stz SEQ
        ; FIND ITS MAC ADDRESS: ASK UP TO 3 TIMES
        lda #3
        sta TRIES
@arp:   jsr SENDARQ
        lda #0
        jsr WAITIT
        lda PMACOK
        bne @have
        dec TRIES
        bne @arp
        lda #<M_NOARP
        ldy #>M_NOARP
        jmp PRS
@have:  lda #4
        sta TRIES
@one:   inc SEQ
        stz GOTREP
        jsr SENDECHO
        lda #1
        jsr WAITIT
        lda GOTREP
        bne @rep
        lda #<M_NOREP
        ldy #>M_NOREP
        jsr PRS
        bra @next
@rep:   lda #<M_REPLY
        ldy #>M_REPLY
        jsr PRS
        lda #<PIP
        ldy #>PIP
        jsr PRIP
        lda #<M_SEQ
        ldy #>M_SEQ
        jsr PRS
        lda SEQ
        jsr PRDEC
        jsr CRLF
@next:  dec TRIES
        bne @one
        rts

; WCNT ABOUT A SECOND (LESS AT 2 MHZ) FOR THE ARP ANSWER (A=0: PMACOK)
; OR THE PING REPLY (A=1: GOTREP), ANSWERING THE NETWORK MEANWHILE.
; ESC STOPS.
WAITIT: sta WCNT+2
        stz WCNT
        lda #$80
        sta WCNT+1
@w:     jsr POLL
        lda WCNT+2
        bne @e
        lda PMACOK
        bne @y
        bra @n
@e:     lda GOTREP
        bne @y
@n:     inc WCNT
        bne @w
        jsr KEYHIT
        bcc @nk
        cmp #ESC
        beq @y
@nk:    inc WCNT+1
        bne @w
@y:     rts

; ARP REQUEST: WHO HAS PIP?
SENDARQ: ldx #5
@a:     lda #$FF
        sta TXB,x               ; TO EVERYONE
        lda MYMAC,x
        sta TXB+6,x
        sta TXB+22,x            ; SENDER: US
        stz TXB+32,x            ; TARGET MAC: NOT KNOWN
        dex
        bpl @a
        ldx #9
@h:     lda ARPHDR,x
        sta TXB+12,x
        dex
        bpl @h
        lda #1
        sta TXB+21              ; REQUEST
        ldx #3
@i:     lda MYIP,x
        sta TXB+28,x
        lda PIP,x
        sta TXB+38,x
        dex
        bpl @i
        lda #42
        ldx #0
        jmp SEND

ARPHDR: .byte $08,$06, $00,$01, $08,$00, 6,4, 0,1

; ECHO REQUEST TO PIP, SEQUENCE SEQ, 32 BYTES OF DATA
SENDECHO:
        ldx #5
@a:     lda PMAC,x
        sta TXB,x
        lda MYMAC,x
        sta TXB+6,x
        dex
        bpl @a
        ldx #19
@h:     lda IPHDR,x
        sta TXB+12,x
        dex
        bpl @h
        ldx #3
@i:     lda MYIP,x
        sta TXB+26,x
        lda PIP,x
        sta TXB+30,x
        dex
        bpl @i
        lda #8                  ; ECHO REQUEST
        sta TXB+34
        stz TXB+35
        stz TXB+36
        stz TXB+37
        lda #$65                ; IDENTIFIER $6502
        sta TXB+38
        lda #$02
        sta TXB+39
        stz TXB+40
        lda SEQ
        sta TXB+41
        ldx #31
@d:     txa
        clc
        adc #'A'
        sta TXB+42,x
        dex
        bpl @d
        ; IP HEADER CHECKSUM (20 BYTES AT 14)
        lda #<(TXB+14)
        ldy #>(TXB+14)
        ldx #20
        jsr CKSUM8
        sta TXB+24
        sty TXB+25
        ; ICMP CHECKSUM (40 BYTES AT 34)
        lda #<(TXB+34)
        ldy #>(TXB+34)
        ldx #40
        jsr CKSUM8
        sta TXB+36
        sty TXB+37
        lda #74
        ldx #0
        jmp SEND

; ETHERNET TYPE, THEN THE IP HEADER: LENGTH 60, ID, TTL 64, ICMP
IPHDR:  .byte $08,$00, $45,$00,$00,60, $65,$02,$00,$00, 64,1, 0,0
        .byte 0,0,0,0, 0,0

;---------------------------------------------------------------------
; LOOK AT ONE RECEIVED FRAME, IF THERE IS ONE, AND ANSWER IT
POLL:   jsr RECV
        bcs @f
        rts
@f:     lda RXB+12
        cmp #$08
        bne @x
        lda RXB+13
        beq IPV4
        cmp #$06
        bne @x
        jmp ARP
@x:     rts

; IPV4: ONLY ICMP TO US, WITH A PLAIN 20-BYTE HEADER
IPV4:   lda RXB+14
        cmp #$45
        bne @x
        ldx #3
@me:    lda RXB+30,x
        cmp MYIP,x
        bne @x
        dex
        bpl @me
        lda RXB+23
        cmp #1
        bne @x
        lda RXB+34
        beq ECHOREP
        cmp #8
        beq ECHOREQ
@x:     rts

; A REPLY: OURS IF THE IDENTIFIER IS $6502, FROM PIP, THIS SEQUENCE
ECHOREP: lda RXB+38
        cmp #$65
        bne @x
        lda RXB+39
        cmp #$02
        bne @x
        lda RXB+41
        cmp SEQ
        bne @x
        ldx #3
@f:     lda RXB+26,x
        cmp PIP,x
        bne @x
        dex
        bpl @f
        lda #1
        sta GOTREP
@x:     rts

; SOMEONE PINGS US: SEND THE SAME DATA BACK
ECHOREQ: lda RXB+16             ; IP LENGTH (BIG-ENDIAN)
        sta IPLEN+1
        lda RXB+17
        sta IPLEN
        lda IPLEN+1             ; AT LEAST 28 (IP AND ICMP HEADERS)
        bne @l
        lda IPLEN
        cmp #28
        bcs @l
@no:    rts
@l:     lda IPLEN
        clc                     ; + 14 = FRAME LENGTH
        adc #14
        sta TXLEN
        lda IPLEN+1
        adc #0
        sta TXLEN+1
        ; NOT LONGER THAN WHAT CAME (OR THAN A FRAME)
        lda RXLEN
        cmp TXLEN
        lda RXLEN+1
        sbc TXLEN+1
        bcc @no                 ; RXLEN < TXLEN: BROKEN
        ; COPY THE FRAME TO TXB
        lda #<RXB
        sta P
        lda #>RXB
        sta P+1
        lda #<TXB
        sta T
        lda #>TXB
        sta T+1
        lda TXLEN
        sta N
        lda TXLEN+1
        sta N+1
        jsr COPY
        ldx #5
@m:     lda RXB+6,x             ; BACK TO WHERE IT CAME FROM
        sta TXB,x
        lda MYMAC,x
        sta TXB+6,x
        dex
        bpl @m
        ldx #3
@i:     lda RXB+26,x
        sta TXB+30,x
        lda MYIP,x
        sta TXB+26,x
        dex
        bpl @i
        stz TXB+34              ; ECHO REPLY
        stz TXB+36
        stz TXB+37
        ; ICMP CHECKSUM OVER IPLEN - 20 BYTES AT TXB+34
        sec
        lda IPLEN
        sbc #20
        sta N
        lda IPLEN+1
        sbc #0
        sta N+1
        lda #<(TXB+34)
        sta P
        lda #>(TXB+34)
        sta P+1
        jsr CKSUM
        sta TXB+36
        sty TXB+37
        lda TXLEN
        ldx TXLEN+1
        jsr SEND
        lda #<M_PINGED
        ldy #>M_PINGED
        jsr PRS
        lda #<(RXB+26)
        ldy #>(RXB+26)
        jsr PRIP
        jmp CRLF
@x:     rts

; ARP: ANSWER "WHO HAS MYIP?"; TAKE THE ANSWER TO OUR OWN QUESTION
ARP:    ldx #6                  ; HARDWARE, PROTOCOL, SIZES, OP HIGH
@h:     lda RXB+14,x
        cmp ARPHDR+2,x
        bne @x
        dex
        bpl @h
        lda RXB+21
        cmp #1
        beq @req
        cmp #2
        bne @x
        ldx #3                  ; AN ANSWER: FROM PIP?
@a:     lda RXB+28,x
        cmp PIP,x
        bne @x
        dex
        bpl @a
        ldx #5
@b:     lda RXB+22,x
        sta PMAC,x
        dex
        bpl @b
        lda #1
        sta PMACOK
@x:     rts
@req:   ldx #3                  ; A QUESTION: FOR US?
@q:     lda RXB+38,x
        cmp MYIP,x
        bne @x
        dex
        bpl @q
        ldx #5
@r:     lda RXB+22,x            ; TO THE ASKER
        sta TXB,x
        sta TXB+32,x
        lda MYMAC,x
        sta TXB+6,x
        sta TXB+22,x
        dex
        bpl @r
        ldx #9
@hd:    lda ARPHDR,x
        sta TXB+12,x
        dex
        bpl @hd
        lda #2                  ; ANSWER
        sta TXB+21
        ldx #3
@i:     lda MYIP,x
        sta TXB+28,x
        lda RXB+28,x
        sta TXB+38,x
        dex
        bpl @i
        lda #42
        ldx #0
        jmp SEND

;---------------------------------------------------------------------
; THE ETHERNET PORT

; A FRAME WAITING? C=1: COPIED TO RXB, LENGTH IN RXLEN (AND RELEASED)
RECV:   lda ESTAT
        lsr a
        bcs @y
        rts
@y:     lda ERXL
        sta RXLEN
        sta N
        lda ERXH
        sta RXLEN+1
        sta N+1
        ; NOT MORE THAN A FRAME
        lda N
        cmp #<(MAXF+1)
        lda N+1
        sbc #>(MAXF+1)
        bcc @len
        lda #<MAXF
        sta N
        sta RXLEN
        lda #>MAXF
        sta N+1
        sta RXLEN+1
@len:   stz EPTRL
        stz EPTRH
        lda #<RXB
        sta P
        lda #>RXB
        sta P+1
        ldy #0
        ldx N+1                 ; WHOLE PAGES
        beq @part
@pg:    lda EDATA
        sta (P),y
        iny
        bne @pg
        inc P+1
        dex
        bne @pg
@part:  ldx N                   ; THE REST
        beq @done
@b:     lda EDATA
        sta (P),y
        iny
        dex
        bne @b
@done:  lda #1                  ; FINISHED WITH IT
        sta ESTAT
        sec
        rts

; SEND TXB: A/X = LENGTH (THE PORT PADS TO 60)
SEND:   sta N
        stx N+1
@w:     lda ESTAT               ; THE LAST ONE STILL GOING?
        and #2
        bne @w
        lda N
        sta ETXL
        lda N+1
        sta ETXH
        stz EPTRL
        lda #$80
        sta EPTRH
        lda #<TXB
        sta P
        lda #>TXB
        sta P+1
        ldy #0
        ldx N+1
        beq @part
@pg:    lda (P),y
        sta EDATA
        iny
        bne @pg
        inc P+1
        dex
        bne @pg
@part:  ldx N
        beq @go
@b:     lda (P),y
        sta EDATA
        iny
        dex
        bne @b
@go:    lda #2
        sta ESTAT
        rts

; COPY N BYTES FROM (P) TO (T)
COPY:   ldy #0
        ldx N+1
        beq @part
@pg:    lda (P),y
        sta (T),y
        iny
        bne @pg
        inc P+1
        inc T+1
        dex
        bne @pg
@part:  ldx N
        beq @x
@b:     lda (P),y
        sta (T),y
        iny
        dex
        bne @b
@x:     rts

; INTERNET CHECKSUM.  CKSUM8: A/Y = ADDRESS, X = LENGTH.
; CKSUM: (P) FOR N BYTES.  RETURNS A = HIGH BYTE, Y = LOW BYTE OF THE
; ONE'S COMPLEMENT (READY TO STORE: A FIRST)
CKSUM8: sta P
        sty P+1
        stx N
        stz N+1
CKSUM:  stz CK
        stz CK+1
        stz CK+2
        stz CK+3
        ldy #0
@lp:    lda N
        ora N+1
        beq @end
        lda (P),y               ; HIGH BYTE OF THE WORD
        clc
        adc CK+1
        sta CK+1
        bcc @h
        jsr @cy
@h:     jsr @dec
        beq @end
        iny
        bne @l1
        inc P+1
@l1:    lda (P),y               ; LOW BYTE
        clc
        adc CK
        sta CK
        bcc @l2
        inc CK+1
        bne @l2
        jsr @cy
@l2:    jsr @dec
        iny
        bne @lp
        inc P+1
        bra @lp
@end:   ; FOLD THE CARRIES BACK IN
@f:     lda CK+2
        ora CK+3
        beq @c
        lda CK+2
        ldx CK+3
        stz CK+2
        stz CK+3
        clc
        adc CK
        sta CK
        txa
        adc CK+1
        sta CK+1
        bcc @f
        jsr @cy
        bra @f
@c:     lda CK+1
        eor #$FF
        pha
        lda CK
        eor #$FF
        tay
        pla
        rts
@cy:    inc CK+2
        bne @cy1
        inc CK+3
@cy1:   rts
; N = N - 1, Z=1 IF NOW 0
@dec:   lda N
        bne @d1
        dec N+1
@d1:    dec N
        lda N
        ora N+1
        rts

;---------------------------------------------------------------------
; L: THE PHY'S LINK STATE, OVER MDIO
LINK:   lda ESTAT
        and #4
        bne @set
        lda #<M_SETUP
        ldy #>M_SETUP
        jmp PRS
@set:   stz PHYAD               ; FIND THE PHY: REGISTER 2 = $001C
@find:  lda #2
        jsr MDREAD
        lda MDV+1
        bne @nx
        lda MDV
        cmp #$1C
        beq @got
@nx:    inc PHYAD
        lda PHYAD
        cmp #32
        bne @find
        lda #<M_NOPHY
        ldy #>M_NOPHY
        jmp PRS
@got:   lda #<M_PHY
        ldy #>M_PHY
        jsr PRS
        lda PHYAD
        jsr PRDEC
        lda #$11                ; REALTEK: SPEED, DUPLEX, LINK NOW
        jsr MDREAD
        lda MDV+1
        and #$04                ; LINK
        bne @up
        lda #<M_DOWN
        ldy #>M_DOWN
        jmp PRS
@up:    lda #<M_UP
        ldy #>M_UP
        jsr PRS
        lda MDV+1
        and #$C0
        beq @10
        cmp #$40
        beq @100
        lda #<M_1000
        ldy #>M_1000
        bra @sp
@10:    lda #<M_10
        ldy #>M_10
        bra @sp
@100:   lda #<M_100
        ldy #>M_100
@sp:    jsr PRS
        lda MDV+1
        and #$20
        bne @full
        lda #<M_HALF
        ldy #>M_HALF
        jmp PRS
@full:  lda #<M_FULL
        ldy #>M_FULL
        jmp PRS

; READ PHY REGISTER A INTO MDV (PHY ADDRESS IN PHY)
MDREAD: pha
        ldx #32                 ; PREAMBLE
@pre:   sec
        jsr MDOUT
        dex
        bne @pre
        clc                     ; 01 START, 10 READ
        jsr MDOUT
        sec
        jsr MDOUT
        sec
        jsr MDOUT
        clc
        jsr MDOUT
        lda PHYAD
        asl a
        asl a
        asl a
        ldx #5
@ph:    asl a
        pha
        jsr MDOUT
        pla
        dex
        bne @ph
        pla                     ; REGISTER
        asl a
        asl a
        asl a
        ldx #5
@rg:    asl a
        pha
        jsr MDOUT
        pla
        dex
        bne @rg
        jsr MDIN                ; TURNAROUND (THE PHY DRIVES 0)
        ldx #16
@d:     jsr MDIN
        rol MDV
        rol MDV+1
        dex
        bne @d
        jsr MDIN                ; (IDLE)
        rts

; ONE BIT OUT (C): DATA WITH MDC LOW, THEN MDC HIGH, THEN LOW
MDOUT:  lda #4                  ; DRIVE
        bcc @z
        lda #6                  ; DRIVE, 1
@z:     sta EMDIO
        ora #1
        sta EMDIO
        and #$FE
        sta EMDIO
        rts

; ONE BIT IN (C): MDC HIGH, LOW, THEN READ
MDIN:   lda #1
        sta EMDIO
        stz EMDIO
        lda EMDIO
        and #$10
        cmp #$10                ; C = THE BIT
        rts

;---------------------------------------------------------------------
; CONSOLE

OUTC:   pha
@w:     lda ACIAS
        and #2
        beq @w
        pla
        sta ACIAD
        rts

CRLF:   lda #CR
        jsr OUTC
        lda #LF
        jmp OUTC

; KEY WAITING?  C=1 AND A = KEY, C=0 NONE
KEYHIT: lda ACIAS
        lsr a
        bcc @n
        lda ACIAD
        and #$7F
        sec
@n:     rts

; PRINT THE 0-ENDED STRING AT A/Y
PRS:    sta MP
        sty MP+1
        ldy #0
@l:     lda (MP),y
        beq @x
        cmp #LF                 ; LF IN A MESSAGE MEANS CR LF
        bne @c
        jsr CRLF
        bra @n
@c:     jsr OUTC
@n:     iny
        bne @l
        inc MP+1
        bra @l
@x:     rts

PRHEX:  pha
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
        jmp OUTC

; A AS A DECIMAL NUMBER, NO LEADING ZEROS
PRDEC:  ldx #0                  ; HUNDREDS
@h:     cmp #100
        bcc @t0
        sbc #100
        inx
        bra @h
@t0:    pha
        txa
        beq @t
        ora #'0'
        jsr OUTC
@t:     pla
        ldy #0                  ; TENS
@t1:    cmp #10
        bcc @u
        sbc #10
        iny
        bra @t1
@u:     pha
        tya
        bne @tp
        cpx #0
        beq @u1
@tp:    ora #'0'
        jsr OUTC
@u1:    pla
        ora #'0'
        jmp OUTC

; THE IP ADDRESS AT A/Y, AS A.B.C.D
PRIP:   sta T
        sty T+1
        ldy #0
@l:     phy
        lda (T),y
        jsr PRDEC
        ply
        iny
        cpy #4
        beq @x
        lda #'.'
        jsr OUTC
        bra @l
@x:     rts

; A LINE INTO LBUF (0-ENDED).  C=1 IF ESC
GETLN:  stz LPOS
@k:     jsr POLL                ; KEEP ANSWERING WHILE TYPING
        jsr KEYHIT
        bcc @k
        cmp #CR
        beq @cr
        cmp #ESC
        beq @esc
        cmp #BS
        beq @bs
        cmp #$7F
        beq @bs
        cmp #' '
        bcc @k
        ldx LPOS
        cpx #20
        bcs @k
        sta LBUF,x
        inc LPOS
        jsr OUTC
        bra @k
@bs:    ldx LPOS
        beq @k
        dec LPOS
        lda #BS
        jsr OUTC
        lda #' '
        jsr OUTC
        lda #BS
        jsr OUTC
        bra @k
@cr:    ldx LPOS
        stz LBUF,x
        jsr CRLF
        clc
        rts
@esc:   ldx LPOS
        stz LBUF,x
        jsr CRLF
        sec
        rts

; LBUF AS A.B.C.D INTO THE 4 BYTES AT A/Y.  C=1 IF IT IS NOT ONE
PARSEIP: sta T
        sty T+1
        ldx #0                  ; INDEX IN LBUF
        ldy #0                  ; OCTET
@oct:   stz NUM
        stz NUM+1
        stz OCT                 ; DIGITS SEEN
@dig:   lda LBUF,x
        cmp #'0'
        bcc @end
        cmp #'9'+1
        bcs @end
        and #$0F
        pha
        lda NUM                 ; NUM = NUM * 10 + DIGIT
        asl a
        sta NUM+1               ; (X2)
        asl a
        asl a                   ; (X8)
        clc
        adc NUM+1
        sta NUM
        pla
        clc
        adc NUM
        sta NUM
        inx
        inc OCT
        lda OCT
        cmp #4
        bcs @bad                ; 4 DIGITS
        bra @dig
@end:   lda OCT
        beq @bad
        lda NUM                 ; > 255 WRAPS: CATCH 256-999
        sta (T),y
        jsr @chk
        bcs @bad
        iny
        lda LBUF,x
        inx
        cpy #4
        beq @last
        cmp #'.'
        beq @oct
@bad:   sec
        rts
@last:  cmp #0
        bne @bad
        clc
        rts
; THE DIGITS JUST READ: LBUF[X-OCT .. X-1] AS A NUMBER > 255?
@chk:   lda OCT
        cmp #3
        bcc @ok
        phx                     ; 3 DIGITS: COMPARE WITH "255"
        txa
        sec
        sbc #3
        tax
        lda LBUF,x
        cmp #'2'
        bcc @okp
        bne @badp
        lda LBUF+1,x
        cmp #'5'
        bcc @okp
        bne @badp
        lda LBUF+2,x
        cmp #'6'
        bcs @badp
@okp:   plx
@ok:    clc
        rts
@badp:  plx
        sec
        rts

;---------------------------------------------------------------------
M_TITLE: .byte LF,"NET65 - ETHERNET ON THE SBC65",LF,0
M_NOHW: .byte LF,"NO ETHERNET PORT HERE (IT IS ON THE 10CL025 BOARD)",LF,0
M_ASKIP: .byte "THIS MACHINE'S IP ADDRESS (RETURN = ",0
M_ASK2: .byte "): ",0
M_BADIP: .byte "PLEASE TYPE IT AS FOUR NUMBERS, E.G. 192.168.0.65",LF,0
M_ME:   .byte "IP ADDRESS ",0
M_MAC:  .byte ", MAC ADDRESS ",0
M_MENU: .byte LF,"P PING   I IP ADDRESS   L LINK   Q QUIT",LF,0
M_ASKP: .byte "PING WHICH ADDRESS? ",0
M_NOARP: .byte "NO ANSWER (NOTHING HAS THAT ADDRESS?)",LF,0
M_NOREP: .byte "NO REPLY",LF,0
M_REPLY: .byte "REPLY FROM ",0
M_SEQ:  .byte ", NUMBER ",0
M_PINGED: .byte "PINGED BY ",0
M_SETUP: .byte "THE PHY IS STILL BEING SET UP",LF,0
M_NOPHY: .byte "NO PHY ANSWERS ON MDIO",LF,0
M_PHY:  .byte "PHY ",0
M_DOWN: .byte ": NO LINK (IS THE CABLE IN?)",LF,0
M_UP:   .byte ": LINK UP, ",0
M_10:   .byte "10",0
M_100:  .byte "100",0
M_1000: .byte "1000",0
M_HALF: .byte " MBIT/S HALF DUPLEX",LF,0
M_FULL: .byte " MBIT/S FULL DUPLEX",LF,0
