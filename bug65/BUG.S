;=====================================================================
; BUG65 - A FULL-SCREEN 65C02 DEBUGGER FOR THE SBC65 (FPGA, 48K)
;         UNDER THE OS-65D V3.3 ROM DOS.
;
; LIVES AT $A000-$AFFF, SO YOUR PROGRAM HAS $3B00-$9FFF, AND THE
; ASSEMBLER'S SYMBOL TABLE (AT THE TOP OF RAM, $BFFA DOWN) IS LEFT
; WHERE IT IS: BUG65 SHOWS YOUR LABELS FROM IT.
;
; KEYS:  S STEP   O STEP OVER A JSR   G GO   T RUN TO THE RTS
;        B BREAKPOINT ON/OFF   C CLEAR BREAKPOINTS   R REGISTER
;        M MEMORY   D DISASSEMBLE FROM   Q QUIT
;
; BREAKPOINTS AND STEPPING PUT A BRK ($00) IN YOUR CODE; THE ROM'S
; IRQ/BRK HANDLER (IRQH) COMES HERE WHEN $AFFD HOLDS $DB.  SO CODE IN
; ROM CAN'T BE STEPPED INTO: A JSR INTO THE ROM IS STEPPED OVER.
;
; IT USES THE DISASSEMBLER'S TABLES IN THE ROM (ROMSYM.INC IS MADE
; FROM THE ROM'S LISTING), SO REBUILD IT IF THE ROM CHANGES.
;
; BUILD: SEE README.MD.  SAVE ON THE SBC: MS A000 AFFF BUG65; RUN: MR BUG65
;=====================================================================
        .setcpu "65C02"
        .include "ROMSYM.INC"       ; LENT TPLOFF TPL MNET MODET (NAMES IS BELOW)

ACIAS   = $C080
ACIAD   = $C081
SYMPTR  = $2F83             ; THE ASSEMBLER'S SYMBOL TABLE: LOWEST ENTRY
SYMTOP  = $BFFA             ;   ... UP TO HERE, 6 BYTES EACH
BUGMAG  = $AFFD             ; $DB: BRK COMES HERE THROUGH BUGVEC
BUGVEC  = $AFFE
CR      = $0D
ESC     = $1B
NBP     = 8                 ; BREAKPOINTS
NTMP    = 3                 ; TEMPORARY ONES, FOR STEPPING
VLINES  = 13                ; LINES OF DISASSEMBLY
W       = 64                ; SCREEN WIDTH USED

; ZERO PAGE: SWAPPED WITH YOUR PROGRAM'S WHILE BUG65 RUNS
ZBASE   = $50
ZSIZE   = 8
P0      = $50
P1      = $52
P2      = $54
P3      = $56

        .code
        jmp START

        .bss
DSP:    .res 1              ; BUG65'S STACK POINTER WHEN STARTED
RA:     .res 1              ; YOUR REGISTERS
RX:     .res 1
RY:     .res 1
RP:     .res 1
RS:     .res 1
RPC:    .res 2
OLDR:   .res 7              ; THEM BEFORE THE LAST STEP OR GO (CHANGED
                            ; ONES ARE SHOWN IN RED)
ZSAVE:  .res ZSIZE          ; YOUR ZERO PAGE BYTES
BPLO:   .res NBP+NTMP       ; BREAKPOINTS (THE TEMPORARY ONES LAST)
BPHI:   .res NBP+NTMP
BPON:   .res NBP+NTMP
BPSV:   .res NBP+NTMP       ; THE BYTE UNDER THE BRK
BPIN:   .res NBP+NTMP       ; A BRK IS IN MEMORY NOW
GOAFT:  .res 1              ; AFTER THIS STEP, GO ON RUNNING
VIEW:   .res 2              ; DISASSEMBLY STARTS HERE
VEND:   .res 2              ; ... AND ENDS BEFORE HERE
MEMW:   .res 2              ; MEMORY WINDOW
MSG:    .res 2              ; A MESSAGE FOR THE BOTTOM LINE (0 = NONE)
OPC:    .res 1              ; THE INSTRUCTION BEING LOOKED AT
MODE:   .res 1
LEN:    .res 1
TGT:    .res 2              ; ITS TARGET
TMP:    .res 2
VAL:    .res 2
LINE:   .res 32
LLEN:   .res 1
LP:     .res 1
SNAME:  .res 4              ; A NAME, PACKED 3 LETTERS TO A WORD
COL:    .res 1
NCNT:   .res 1
KEEPV:  .res 1
BYTEF:  .res 1
        .code

;=====================================================================
; START AND QUIT
;=====================================================================
START:  cld
        tsx
        stx DSP
        ldx #ZSIZE-1        ; KEEP THE ZERO PAGE BYTES WE USE
@z:     lda ZBASE,x
        sta ZSAVE,x
        dex
        bpl @z
        ldx #NBP+NTMP-1
@b:     stz BPON,x
        stz BPIN,x
        dex
        bpl @b
        stz GOAFT
        lda #<BRKIN         ; BRK COMES TO US
        sta BUGVEC
        lda #>BRKIN
        sta BUGVEC+1
        lda #$DB
        sta BUGMAG
        stz RA
        stz RX
        stz RY
        lda #$30
        sta RP
        ldx DSP             ; YOUR PROGRAM'S STACK: AN RTS FROM IT
        lda #>(EXITT-1)     ;  COMES BACK TO EXITT
        sta $0100,x
        dex
        lda #<(EXITT-1)
        sta $0100,x
        dex
        stx RS
        txs                 ; (BUG65 RUNS BELOW THAT)
        lda #<$3B00
        sta RPC
        sta MEMW
        lda #>$3B00
        sta RPC+1
        sta MEMW+1
        jsr SNAP
        lda #<MHELLO
        ldy #>MHELLO
        jmp SHOWM

QUIT:   jsr GOTOB
        jsr CLS
        stz BUGMAG          ; BRK GOES BACK TO DOING NOTHING
        ldx #ZSIZE-1
@z:     lda ZSAVE,x
        sta ZBASE,x
        dex
        bpl @z
        ldx DSP
        txs
        rts

; YOUR PROGRAM RAN ITS LAST RTS: IT COMES HERE
EXITT:  brk
        .byte $EA

;=====================================================================
; COMING BACK FROM YOUR PROGRAM: A BRK.  THE ROM PUSHED A, AND THE BRK
; PUSHED P AND THE ADDRESS AFTER IT (+2)
;=====================================================================
BRKIN:  sta RA              ; (THE ROM PUT A BACK BEFORE COMING HERE)
        stx RX
        sty RY
        pla
        sta RP
        pla
        sec
        sbc #2
        sta RPC
        pla
        sbc #0
        sta RPC+1
        tsx
        stx RS
        cld
        ldx #ZSIZE-1        ; SWAP THE ZERO PAGE BYTES
@z:     lda ZBASE,x
        ldy ZSAVE,x
        sta ZSAVE,x
        tya
        sta ZBASE,x
        dex
        bpl @z
        jsr FINDBP          ; ONE OF OURS?  (C=1 IF SO)
        php
        jsr REMOVE          ; ALL THE BRKS OUT
        plp
        bcs @ours
        lda RPC             ; RAN BACK OUT OF YOUR PROGRAM?
        cmp #<EXITT
        bne @brk
        lda RPC+1
        cmp #>EXITT
        bne @brk
        ldx DSP             ; A FRESH STACK, WITH THE WAY BACK HERE
        lda #>(EXITT-1)
        sta $0100,x
        dex
        lda #<(EXITT-1)
        sta $0100,x
        dex
        stx RS
        txs                 ; (AND BUG65 RUNS BELOW IT AGAIN)
        lda #<MEXIT
        ldy #>MEXIT
        bra @show
@brk:   lda #<MBRK          ; A BRK OF YOUR OWN
        ldy #>MBRK
        bra @show
@ours:  stz BPON+NBP         ; THE STEP'S TEMPORARY ONES ARE DONE
        stz BPON+NBP+1
        lda GOAFT           ; STEPPED OFF A BREAKPOINT: NOW GO
        beq @stop
        stz GOAFT
        jmp RUNGO
@stop:  stz BPON+NBP+2      ; (AND T'S, AT THE RTS)
        lda #0
        tay
@show:  jmp SHOWM

; IS THERE AN ACTIVE BREAKPOINT (OR TEMPORARY ONE) AT RPC?  C=1 IF SO
FINDBP: ldx #NBP+NTMP-1
@l:     lda BPON,x
        beq @n
        lda BPLO,x
        cmp RPC
        bne @n
        lda BPHI,x
        cmp RPC+1
        bne @n
        sec
        rts
@n:     dex
        bpl @l
        clc
        rts

; PUT A BRK AT EVERY ACTIVE BREAKPOINT (NOT TWICE AT ONE PLACE)
INSERT: ldx #NBP+NTMP-1      ; (NOT WHERE IT STARTS FROM: IT WOULD
@l:     stz BPIN,x          ;  STOP AT ONCE)
        lda BPON,x
        beq @n
        lda BPLO,x
        sta P0
        lda BPHI,x
        sta P0+1
        cmp RPC+1
        bne @i
        lda P0
        cmp RPC
        beq @n
@i:
        lda (P0)
        beq @n              ; (A BRK THERE ALREADY)
        sta BPSV,x
        lda #0
        sta (P0)
        inc BPIN,x
@n:     dex
        bpl @l
        rts
; TAKE THEM ALL OUT AGAIN (IN THE OTHER ORDER)
REMOVE: ldx #0
@l:     lda BPIN,x
        beq @n
        stz BPIN,x
        lda BPLO,x
        sta P0
        lda BPHI,x
        sta P0+1
        lda BPSV,x
        sta (P0)
@n:     inx
        cpx #NBP+NTMP
        bne @l
        rts

; RUN YOUR PROGRAM FROM RPC WITH ITS REGISTERS
RESUME: jsr SNAP            ; (TO SEE WHICH REGISTERS CHANGE)
        jsr INSERT
        jsr GOTOB           ; (THE CURSOR OUT OF THE WAY)
        ldx #ZSIZE-1        ; ITS ZERO PAGE BACK
@z:     lda ZBASE,x
        ldy ZSAVE,x
        sta ZSAVE,x
        tya
        sta ZBASE,x
        dex
        bpl @z
        ldx RS
        txs
        lda RPC+1
        pha
        lda RPC
        pha
        lda RP
        pha
        lda RA
        ldx RX
        ldy RY
        rti

;=====================================================================
; THE SCREEN AND THE KEYS
;=====================================================================
SHOWM:  sta MSG             ; A/Y = THE MESSAGE (0 = NONE)
        sty MSG+1
MAIN:   jsr DRAW
@k:     jsr KEY
        stz MSG+1
        ldx #0
@f:     lda KEYS,x
        beq @k
        cmp TMP
        beq @go
        inx
        inx
        inx
        bra @f
@go:    lda KEYS+2,x
        pha
        lda KEYS+1,x
        pha
        rts
KEYS:   .byte 'S'
        .word K_STEP-1
        .byte ' '
        .word K_STEP-1
        .byte 'O'
        .word K_OVER-1
        .byte 'G'
        .word K_GO-1
        .byte 'T'
        .word K_RTS-1
        .byte 'B'
        .word K_BRK-1
        .byte 'C'
        .word K_CLR-1
        .byte 'R'
        .word K_REG-1
        .byte 'P'
        .word K_PC-1
        .byte 'M'
        .word K_MEM-1
        .byte 'D'
        .word K_DIS-1
        .byte 'Q'
        .word QUIT-1
        .byte 0

; A KEY, IN CAPITALS -> TMP (AND A)
KEY:    lda ACIAS
        lsr a
        bcc KEY
        lda ACIAD
        and #$7F
        cmp #'a'
        bcc @r
        cmp #'z'+1
        bcs @r
        and #$DF
@r:     sta TMP
        rts

;---------------------------------------------------------------------
; STEPPING
;---------------------------------------------------------------------
K_STEP: lda #0              ; INTO A JSR (IF IT IS IN RAM)
        bra STEP
K_OVER: lda #1              ; OVER A JSR
STEP:   pha
        lda RPC
        sta P0
        lda RPC+1
        sta P0+1
        jsr DECODE
        pla
        tax
        lda OPC
        ldy #0              ; Y = HOW MANY PLACES IT CAN GO NEXT
        cmp #$00            ; A BRK OF YOUR OWN: STEP PAST IT (2 BYTES)
        bne @0
        clc
        lda RPC
        adc #2
        sta RPC
        bcc @00
        inc RPC+1
@00:    jmp MAIN
@0:
        cmp #$CB
        bne :+
        jmp @no
:
        cmp #$DB
        bne :+
        jmp @no
:
        cmp #$20
        bne @1
        cpx #1              ; JSR, STEPPING OVER IT?
        beq @next
        jsr TGTW            ; INTO IT, IF IT IS IN RAM
        jsr INRAM
        bcc @next
        jsr ADDTGT
        jmp @set
@1:     cmp #$4C            ; JMP ABS
        bne @2
        jsr TGTW
        bra @one
@2:     cmp #$6C            ; JMP (ABS)
        bne @3
        jsr TGTW
        jsr TGTIND
        bra @one
@3:     cmp #$7C            ; JMP (ABS,X)
        bne @4
        jsr TGTW
        clc
        lda TGT
        adc RX
        sta TGT
        bcc @3a
        inc TGT+1
@3a:    jsr TGTIND
        bra @one
@4:     cmp #$60            ; RTS: THE ADDRESS ON THE STACK + 1
        bne @5
        ldx RS
        lda $0101,x
        clc
        adc #1
        sta TGT
        lda $0102,x
        adc #0
        sta TGT+1
        bra @one
@5:     cmp #$40            ; RTI: THE ADDRESS ON THE STACK
        bne @6
        ldx RS
        lda $0102,x
        sta TGT
        lda $0103,x
        sta TGT+1
        bra @one
@6:     lda MODE            ; A BRANCH: BOTH WAYS
        cmp #14
        bcc @next
        jsr TGTREL
        jsr INRAM
        bcc @next
        jsr ADDTGT
@next:  clc                 ; THE NEXT INSTRUCTION
        lda RPC
        adc LEN
        sta TGT
        lda RPC+1
        adc #0
        sta TGT+1
@one:   lda TGT             ; BACK TO BUG65 (THE LAST RTS): JUST RUN
        cmp #<EXITT
        bne @o1
        lda TGT+1
        cmp #>EXITT
        beq @set
@o1:    jsr INRAM
        bcc @rom
        jsr ADDTGT
@set:   jmp RESUME
@no:    jsr ADDOFF
        lda #<MNOSTEP
        ldy #>MNOSTEP
        jmp SHOWM
@rom:   jsr ADDOFF
        lda #<MROM
        ldy #>MROM
        jmp SHOWM
; ADD TGT AS A TEMPORARY BREAKPOINT (Y = HOW MANY SO FAR)
ADDTGT: lda TGT
        sta BPLO+NBP,y
        lda TGT+1
        sta BPHI+NBP,y
        lda #1
        sta BPON+NBP,y
        iny
        rts
ADDOFF: ldx #NTMP-1         ; (UNDO THEM)
@l:     stz BPON+NBP,x
        dex
        bpl @l
        rts
; TGT = THE WORD AFTER THE OPCODE
TGTW:   ldy #1
        lda (P0),y
        sta TGT
        iny
        lda (P0),y
        sta TGT+1
        ldy #0              ; (STILL NONE ADDED)
        rts
; TGT = THE WORD AT TGT
TGTIND: lda TGT
        sta P1
        lda TGT+1
        sta P1+1
        lda (P1)
        sta TGT
        ldy #1
        lda (P1),y
        sta TGT+1
        ldy #0
        rts
; TGT = A BRANCH'S TARGET: RPC + LEN + THE LAST BYTE
TGTREL: phy
        ldy LEN
        dey
        lda (P0),y
        ply
        ldx #0
        cmp #$80
        bcc @p
        dex
@p:     clc
        adc RPC
        sta TGT
        txa
        adc RPC+1
        sta TGT+1
        clc
        lda TGT
        adc LEN
        sta TGT
        bcc @r
        inc TGT+1
@r:     rts
; CAN A BRK GO AT TGT?  C=1 IF IT IS RAM (NOT BUG65 OR THE I/O OR ROM)
INRAM:  lda TGT+1
        cmp #$A0
        bcc @y
        cmp #$B0
        bcc @n              ; (BUG65 ITSELF)
        cmp #$C0
        bcs @n
@y:     sec
        rts
@n:     clc
        rts

; GO: RUN TO A BREAKPOINT.  FROM A BREAKPOINT, STEP OFF IT FIRST.
K_GO:   jsr FINDBP
        bcc RUNGO
        lda #1
        sta GOAFT
        lda #1
        jmp STEP
RUNGO:  jmp RESUME
; RUN TO THE RTS: A TEMPORARY BREAKPOINT WHERE IT RETURNS TO
K_RTS:  ldx RS
        lda $0101,x
        clc
        adc #1
        sta TGT
        lda $0102,x
        adc #0
        sta TGT+1
        lda TGT             ; (THE LAST RTS, BACK TO BUG65: JUST GO)
        cmp #<EXITT
        bne @r1
        lda TGT+1
        cmp #>EXITT
        beq K_GO
@r1:    jsr INRAM
        bcs @ok
        lda #<MROM
        ldy #>MROM
        jmp SHOWM
@ok:    ldy #2              ; (THE LAST SLOT: A STEP USES THE OTHER TWO)
        jsr ADDTGT
        bra K_GO

;---------------------------------------------------------------------
; BREAKPOINTS, REGISTERS, MEMORY, VIEW
;---------------------------------------------------------------------
K_BRK:  lda #<PBRK
        ldy #>PBRK
        jsr ASK
        jsr GETVAL          ; (BLANK = PC)
        bcs @bad
        bne @a
        lda RPC
        sta VAL
        lda RPC+1
        sta VAL+1
@a:     ldx #NBP-1          ; ON ALREADY?  THEN OFF
@l:     lda BPON,x
        beq @n
        lda BPLO,x
        cmp VAL
        bne @n
        lda BPHI,x
        cmp VAL+1
        bne @n
        stz BPON,x
        jmp MAIN
@n:     dex
        bpl @l
        ldx #NBP-1          ; A FREE ONE
@f:     lda BPON,x
        beq @put
        dex
        bpl @f
        lda #<MFULL
        ldy #>MFULL
        jmp SHOWM
@put:   lda VAL
        sta BPLO,x
        lda VAL+1
        sta BPHI,x
        lda #1
        sta BPON,x
        jmp MAIN
@bad:   jmp BADVAL
K_CLR:  ldx #NBP-1
@l:     stz BPON,x
        dex
        bpl @l
        jmp MAIN

; P: A NEW PC (AN ADDRESS OR A LABEL)
K_PC:   lda #<PPC
        ldy #>PPC
        jsr ASK
        jsr GETVAL
        bcs @bad
        beq @bad
        lda VAL
        sta RPC
        lda VAL+1
        sta RPC+1
        jmp MAIN
@bad:   jmp BADVAL

; R: A, X, Y, S, P OR PC, THEN A VALUE
K_REG:  lda #<PREG
        ldy #>PREG
        jsr ASK
        jsr SKIPSP
        lda LINE,x
        sta TMP
        lda LINE+1,x
        sta TMP+1
        inx
        lda TMP
        cmp #'P'
        bne @1
        lda TMP+1
        cmp #'C'
        bne @1
        inx                 ; PC
        stx LP
        jsr GETVAL
        bcs @bad
        beq @bad
        lda VAL
        sta RPC
        lda VAL+1
        sta RPC+1
        jmp MAIN
@1:     stx LP
        ldx #4
@r:     lda REGN,x
        cmp TMP
        beq @2
        dex
        bpl @r
@bad:   jmp BADVAL
@2:     stx TMP+1           ; (WHICH ONE)
        jsr GETVAL
        bcs @bad
        beq @bad
        ldx TMP+1
        lda VAL
        sta RA,x
        jmp MAIN
REGN:   .byte "AXYPS"       ; (THE ORDER OF RA RX RY RP RS)

; M ADDR [BYTES...]: THE MEMORY WINDOW, AND CHANGE BYTES THERE
K_MEM:  lda #<PMEM
        ldy #>PMEM
        jsr ASK
        jsr GETVAL
        bcs @bad
        beq @r
        lda VAL
        sta MEMW
        sta P0
        lda VAL+1
        sta MEMW+1
        sta P0+1
@b:     jsr GETVAL          ; THE BYTES
        bcs @bad
        beq @r
        lda VAL
        sta (P0)
        inc P0
        bne @b
        inc P0+1
        bra @b
@r:     jmp MAIN
@bad:   jmp BADVAL
; D ADDR: DISASSEMBLE FROM THERE (BLANK = PC)
K_DIS:  lda #<PDIS
        ldy #>PDIS
        jsr ASK
        jsr GETVAL
        bcs BADVAL
        bne @a
        lda RPC
        sta VAL
        lda RPC+1
        sta VAL+1
@a:     lda VAL
        sta VIEW
        lda VAL+1
        sta VIEW+1
        lda #1              ; (KEEP THIS VIEW)
        sta KEEPV
        jmp MAIN
BADVAL: lda #<MBAD
        ldy #>MBAD
        jmp SHOWM

;---------------------------------------------------------------------
; TYPING A LINE, AND NUMBERS OR NAMES IN IT
;---------------------------------------------------------------------
; PROMPT A/Y ON THE BOTTOM LINE, THEN READ A LINE (UPPER CASE)
ASK:    pha
        phy
        jsr GOTOB
        ply
        pla
        jsr PRSAY
        stz LLEN
@k:     jsr KEY
        cmp #CR
        beq @e
        cmp #$08
        beq @bs
        cmp #$7F
        beq @bs
        cmp #ESC
        beq @esc
        cmp #' '
        bcc @k
        ldx LLEN
        cpx #30
        bcs @k
        sta LINE,x
        inc LLEN
        jsr OUTC
        bra @k
@bs:    lda LLEN
        beq @k
        dec LLEN
        lda #$08
        jsr OUTC
        lda #' '
        jsr OUTC
        lda #$08
        jsr OUTC
        bra @k
@esc:   pla                 ; ESC: NEVER MIND
        pla
        jmp MAIN
@e:     ldx LLEN
        stz LINE,x
        stz LP
        rts
SKIPSP: ldx LP
@l:     lda LINE,x
        cmp #' '
        bne @r
        inx
        bra @l
@r:     stx LP
        rts
; THE NEXT NUMBER (HEX, $ ALLOWED) OR LABEL -> VAL.
; Z=1 (A=0) IF THE LINE HAS ENDED; C=1 IF IT ISN'T ONE
GETVAL: jsr SKIPSP
        lda LINE,x
        bne @1
        lda #0              ; THE END: Z=1, C=0
        clc
        rts
@1:     cmp #'$'
        beq @d
        phx                 ; ALL HEX DIGITS UP TO A SPACE?  THEN HEX
@h:     lda LINE,x
        beq @hx
        cmp #' '
        beq @hx
        jsr ISHEX
        bcs @nh
        inx
        bra @h
@nh:    plx                 ; NO: A LABEL
        jsr PACK
        stx LP
        jsr SYMFIND
        bcs @bad
        lda #1
        clc
        rts
@d:     inx
        phx
@hx:    plx
        stz VAL
        stz VAL+1
        ldy #0
@hl:    lda LINE,x
        jsr ISHEX
        bcs @he
        asl VAL
        rol VAL+1
        asl VAL
        rol VAL+1
        asl VAL
        rol VAL+1
        asl VAL
        rol VAL+1
        ora VAL
        sta VAL
        inx
        iny
        bra @hl
@he:    stx LP
        cpy #0
        beq @bad
        lda LINE,x          ; MUST END AT A SPACE OR THE END
        beq @ok
        cmp #' '
        bne @bad
@ok:    lda #1              ; Z=0, C=0
        clc
        rts
@bad:   sec
        rts
; IS A A HEX DIGIT?  C=0: A = ITS VALUE
ISHEX:  cmp #'0'
        bcc @n
        cmp #'9'+1
        bcc @d
        cmp #'A'
        bcc @n
        cmp #'F'+1
        bcs @n
        sbc #'A'-11         ; (C=0: A-10... MINUS 1 MORE)
        clc
        rts
@d:     sbc #'0'-1          ; (C=0)
        clc
        rts
@n:     sec
        rts

;---------------------------------------------------------------------
; THE ASSEMBLER'S SYMBOLS: 6 BYTES EACH, FROM $BFFA DOWN TO (SYMPTR).
; THE NAME IS TWO WORDS OF 3 LETTERS (C1*1600 + C2*40 + C3; 0 SPACE,
; 1-26 A-Z, 27-36 0-9), THEN THE VALUE.
;---------------------------------------------------------------------
; P1 = THE FIRST (TOP) SYMBOL.  C=1 IF THERE IS NO TABLE
SYMFIRST: lda SYMPTR+1
        cmp #$30
        bcc @no
        cmp #>SYMTOP+1
        bcs @no
        lda #<SYMTOP
        sta P1
        lda #>SYMTOP
        sta P1+1
        clc
        rts
@no:    sec
        rts
; ON TO THE NEXT ONE DOWN.  C=1 IF THERE ARE NO MORE
SYMNEXT: sec
        lda P1
        sbc #6
        sta P1
        bcs @1
        dec P1+1
@1:     lda P1+1            ; BELOW (SYMPTR)?
        cmp SYMPTR+1
        bcc @no
        bne @y
        lda P1
        cmp SYMPTR
        bcc @no
@y:     clc
        rts
@no:    sec
        rts
; FIND THE SYMBOL WITH THE VALUE IN VAL -> P1.  C=0 IF FOUND
SYMVAL: jsr SYMFIRST
        bcs @r
@l:     ldy #4
        lda (P1),y
        cmp VAL
        bne @n
        iny
        lda (P1),y
        cmp VAL+1
        beq @f
@n:     jsr SYMNEXT
        bcc @l
@r:     sec
        rts
@f:     clc
        rts
; FIND THE NAME IN SNAME -> VAL.  C=0 IF FOUND
SYMFIND: jsr SYMFIRST
        bcs @r
@l:     ldy #3
@c:     lda (P1),y
        cmp SNAME,y
        bne @n
        dey
        bpl @c
        ldy #4
        lda (P1),y
        sta VAL
        iny
        lda (P1),y
        sta VAL+1
        clc
        rts
@n:     jsr SYMNEXT
        bcc @l
@r:     sec
        rts
; PACK THE NAME AT LINE,X (UP TO 6 LETTERS/DIGITS) INTO SNAME
PACK:   ldy #0
@w:     lda #0              ; EACH WORD: ((C1*40)+C2)*40+C3
        sta SNAME,y
        sta SNAME+1,y
        lda #3
        sta NCNT
@c:     lda SNAME,y         ; *40 = *32 + *8
        sta TMP
        lda SNAME+1,y
        sta TMP+1
        asl TMP
        rol TMP+1
        asl TMP
        rol TMP+1
        asl TMP
        rol TMP+1           ; *8
        lda TMP
        sta VAL
        lda TMP+1
        sta VAL+1
        asl TMP
        rol TMP+1
        asl TMP
        rol TMP+1           ; *32
        clc
        lda TMP
        adc VAL
        sta SNAME,y
        lda TMP+1
        adc VAL+1
        sta SNAME+1,y
        lda LINE,x          ; THE LETTER'S CODE
        jsr CODE40
        bcs @sp             ; (THE NAME HAS ENDED: 0)
        inx
        clc
        adc SNAME,y
        sta SNAME,y
        bcc @sp
        lda SNAME+1,y
        inc a
        sta SNAME+1,y
@sp:    dec NCNT
        bne @c
        iny
        iny
        cpy #4
        bne @w
@sk:    lda LINE,x          ; (SKIP ANY MORE OF IT)
        jsr CODE40
        bcs @r
        inx
        bra @sk
@r:     rts
; A LETTER OR DIGIT -> ITS CODE (1-36).  C=1 (A=0) IF IT IS NEITHER
CODE40: cmp #'A'
        bcc @d
        cmp #'Z'+1
        bcs @no
        sbc #'A'-2          ; (C=0) A -> 1
        clc
        rts
@d:     cmp #'0'
        bcc @no
        cmp #'9'+1
        bcs @no
        sbc #'0'-28         ; (C=0) 0 -> 27
        clc
        rts
@no:    lda #0
        sec
        rts
; PRINT THE NAME OF THE SYMBOL AT P1 (NO SPACES) -> NCNT = ITS LENGTH
PRSYM:  stz NCNT
        ldy #0
        jsr @w
        ldy #2
@w:     lda (P1),y          ; ONE WORD: DIVIDE BY 1600, THEN 40
        sta TMP
        iny
        lda (P1),y
        sta TMP+1
        lda #<1600
        ldx #>1600
        jsr @dig
        lda #40
        ldx #0
        jsr @dig
        lda TMP
        bra @ch
@dig:   sta VAL
        stx VAL+1
        ldx #0
@d:     lda TMP
        sec
        sbc VAL
        pha
        lda TMP+1
        sbc VAL+1
        bcc @dn
        sta TMP+1
        pla
        sta TMP
        inx
        bra @d
@dn:    pla
        txa
@ch:    beq @r              ; (SPACE: NOTHING)
        cmp #27
        bcc @a
        adc #'0'-28         ; (C=1)
        bra @o
@a:     adc #'A'-1
@o:     inc NCNT
        jmp OUTC
@r:     rts

;=====================================================================
; DECODING AN INSTRUCTION AT P0 (WITH THE ROM'S TABLES)
;=====================================================================
DECODE: lda (P0)
        sta OPC
        lsr a
        tax
        lda MODET,x
        bcs @odd
        lsr a
        lsr a
        lsr a
        lsr a
@odd:   and #$0F
        sta MODE
        tax
        lda LENT,x
        sta LEN
        rts

;=====================================================================
; DRAWING THE SCREEN (64 COLUMNS, 24 LINES)
;=====================================================================
DRAW:   jsr CLS             ; (A NEW VIEW ONLY IF PC IS OFF THIS ONE)
        lda KEEPV           ; (AFTER D: KEEP ITS VIEW)
        stz KEEPV
        bne @v
        lda RPC+1           ; PC BEFORE THE VIEW, OR AFTER IT?
        cmp VIEW+1
        bcc @nv
        bne @c2
        lda RPC
        cmp VIEW
        bcc @nv
@c2:    lda RPC+1
        cmp VEND+1
        bcc @v
        bne @nv
        lda RPC
        cmp VEND
        bcc @v
@nv:    lda RPC
        sta VIEW
        lda RPC+1
        sta VIEW+1
@v:
        ; ---- LINE 1: REGISTERS
        lda #1
        jsr GOTOL
        jsr PRS
        .byte ESC,"[1;36mBUG65",ESC,"[0m  PC=",0
        ldx #6              ; (EACH IN RED IF IT HAS CHANGED)
        jsr REGHEX
        ldx #5
        jsr REGHEX
        jsr PRS
        .byte "  A=",0
        ldx #0
        jsr REGHEX
        jsr PRS
        .byte " X=",0
        ldx #1
        jsr REGHEX
        jsr PRS
        .byte " Y=",0
        ldx #2
        jsr REGHEX
        jsr PRS
        .byte " SP=",0
        ldx #4
        jsr REGHEX
        jsr PRS
        .byte "  ",0
        lda RP              ; THE FLAGS THAT HAVE CHANGED
        eor OLDR+3
        sta VAL
        ldx #7              ; NV-BDIZC: CAPITALS FOR THE FLAGS SET
        lda RP
        sta TMP+1
@f:     stz VAL+1
        asl VAL
        bcc @fc
        dec VAL+1           ; (CHANGED: IN RED)
        lda #'1'
        jsr COLR
@fc:    lda FLAGN,x
        asl TMP+1
        bcs @fs
        ora #$20            ; (SMALL LETTER: CLEAR)
        cmp #'-'|$20
        bne @fs
        lda #'-'
@fs:    jsr OUTC
        bit VAL+1
        bpl @fn
        jsr NORM
@fn:    dex
        bpl @f
        ; ---- LINES 3-15: DISASSEMBLY
        lda VIEW
        sta P0
        lda VIEW+1
        sta P0+1
        lda #3
        sta COL             ; (THE LINE NUMBER)
@dl:    lda COL
        jsr GOTOL
        jsr DISLINE
        inc COL
        lda COL
        cmp #3+VLINES
        bne @dl
        lda P0
        sta VEND
        lda P0+1
        sta VEND+1
        ; ---- LINE 17: THE STACK
        lda #17
        jsr GOTOL
        jsr PRS
        .byte "STACK  ",0
        ldx RS
        ldy #8
@s:     inx
        beq @se             ; (NOTHING ABOVE $01FF)
        lda $0100,x
        jsr PRHEX
        lda #' '
        jsr OUTC
        dey
        bne @s
        ; ---- LINES 18-21: MEMORY
@se:    lda MEMW
        sta P0
        lda MEMW+1
        sta P0+1
        lda #18
        sta COL
@ml:    lda COL
        jsr GOTOL
        lda P0+1
        jsr PRHEX
        lda P0
        jsr PRHEX
        jsr PRS
        .byte ": ",0
        ldy #0
@mb:    lda (P0),y
        jsr PRHEX
        lda #' '
        jsr OUTC
        iny
        cpy #8
        bne @mb
        jsr OUTC
        ldy #0
@ma:    lda (P0),y          ; AS LETTERS TOO
        and #$7F
        cmp #' '
        bcc @dot
        cmp #$7F
        bcc @ok
@dot:   lda #'.'
@ok:    jsr OUTC
        iny
        cpy #8
        bne @ma
        clc
        lda P0
        adc #8
        sta P0
        bcc @mn
        inc P0+1
@mn:    inc COL
        lda COL
        cmp #22
        bne @ml
        ; ---- LINE 23: THE KEYS, LINE 24: THE MESSAGE
        lda #23
        jsr GOTOL
        jsr PRS
        .byte ESC,"[36mS STEP O OVER G GO T RTS B BRK C CLR P PC R REG M MEM D DIS Q"
        .byte ESC,"[0m",0
        jsr GOTOB
        lda MSG
        ldy MSG+1
        beq @r
        pha                 ; THE MESSAGE IN YELLOW
        lda #'3'
        jsr COLR
        pla
        jsr PRSAY
        jmp NORM
@r:     rts
FLAGN:  .byte "CZIDB-VN"        ; (BIT 0 FIRST)

; ONE LINE OF DISASSEMBLY AT P0, THEN P0 PAST IT
;  ">*6000 A9 00     LOOP   LDA #$00"
; (THE LINE AT PC IN YELLOW, A BREAKPOINT'S IN RED)
DISLINE: lda P0
        cmp RPC
        bne @n
        lda P0+1
        cmp RPC+1
        bne @n
        lda #'3'
        jsr COLR
@n:     jsr DISL0
        jmp NORM
DISL0:  lda P0              ; ">" AT PC
        cmp RPC
        bne @n
        lda P0+1
        cmp RPC+1
        bne @n
        lda #'>'
        bra @m
@n:     lda #' '
@m:     jsr OUTC
        ldx #NBP-1          ; "*" AT A BREAKPOINT
@b:     lda BPON,x
        beq @bn
        lda BPLO,x
        cmp P0
        bne @bn
        lda BPHI,x
        cmp P0+1
        beq @bs
@bn:    dex
        bpl @b
        lda #' '
        bra @bp
@bs:    lda #'1'            ; (RED)
        jsr COLR
        lda #'*'
@bp:    jsr OUTC
        lda P0+1
        jsr PRHEX
        lda P0
        jsr PRHEX
        lda #' '
        jsr OUTC
        jsr DECODE
        ldy #0              ; THE BYTES
@h:     lda (P0),y
        jsr PRHEX
        lda #' '
        jsr OUTC
        iny
        cpy LEN
        bne @h
@hp:    cpy #3
        beq @lab
        jsr PRS
        .byte "   ",0
        iny
        bra @hp
@lab:   lda P0              ; A LABEL HERE?
        sta VAL
        lda P0+1
        sta VAL+1
        stz NCNT
        jsr SYMVAL
        bcs @nl
        jsr PRSYM
@nl:    lda #7              ; (PAD THE LABEL TO 7)
        sec
        sbc NCNT
        tax
@lp:    lda #' '
        jsr OUTC
        dex
        bne @lp
        ldx OPC             ; THE MNEMONIC
        lda MNET,x
        sta TMP
        asl a
        adc TMP
        tax
        ldy #3
@nm:    lda NAMES,x
        jsr OUTC
        inx
        dey
        bne @nm
        lda OPC             ; (RMB/SMB/BBR/BBS: THE BIT)
        and #$07
        cmp #$07
        bne @sp
        lda OPC
        lsr a
        lsr a
        lsr a
        lsr a
        and #$07
        ora #'0'
        bra @sp2
@sp:    lda #' '
@sp2:   jsr OUTC
        lda #' '
        jsr OUTC
        ldx MODE            ; THE OPERAND
        lda TPLOFF,x
        tax
@tp:    lda TPL,x
        bne :+
        jmp @step
:
        cmp #'$'            ; $b $w $r: A LABEL IF THERE IS ONE
        bne @ch
        lda TPL+1,x
        cmp #'b'
        beq @byte
        cmp #'w'
        beq @word
        cmp #'r'
        beq @rel
        lda #'$'
@ch:    jsr OUTC
@nx:    inx
        bra @tp
@byte:  ldy #1
        lda (P0),y
        sta VAL
        stz VAL+1
        lda #1
        sta BYTEF
        bra @val
@word:  stz BYTEF
        ldy #1
        lda (P0),y
        sta VAL
        iny
        lda (P0),y
        sta VAL+1
        bra @val
@rel:   stz BYTEF
        phx
        lda RPC             ; (TGTREL WORKS FROM RPC: BORROW IT)
        pha
        lda RPC+1
        pha
        lda P0
        sta RPC
        lda P0+1
        sta RPC+1
        jsr TGTREL
        pla
        sta RPC+1
        pla
        sta RPC
        plx
        lda TGT
        sta VAL
        lda TGT+1
        sta VAL+1
@val:   inx                 ; (PAST THE LETTER)
        phx
        jsr SYMVAL
        bcs @hexv
        jsr PRSYM
        bra @vd
@hexv:  lda #'$'
        jsr OUTC
        lda BYTEF           ; (A BYTE: 2 DIGITS)
        bne @w2
        lda VAL+1
        jsr PRHEX
@w2:    lda VAL
        jsr PRHEX
@vd:    plx
        bra @nx
@step:  clc
        lda P0
        adc LEN
        sta P0
        bcc @r
        inc P0+1
@r:     rts

;=====================================================================
; OUTPUT
;=====================================================================
OUTC:   pha
@w:     lda ACIAS
        and #2
        beq @w
        pla
        sta ACIAD
        rts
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
; THE TEXT AFTER THE JSR
PRS:    pla
        sta P3
        pla
        sta P3+1
@l:     inc P3
        bne @1
        inc P3+1
@1:     lda (P3)
        beq @e
        jsr OUTC
        bra @l
@e:     lda P3+1
        pha
        lda P3
        pha
        rts
; THE TEXT AT A/Y
PRSAY:  sta P3
        sty P3+1
@l:     lda (P3)
        beq @r
        jsr OUTC
        inc P3
        bne @l
        inc P3+1
        bra @l
@r:     rts
CLS:    jsr PRS
        .byte ESC,"[H",ESC,"[2J",0
        rts
; COLOURS (ANSI CODES, FOR THE VGA SCREEN AND TERA TERM)
; COLR: BRIGHT TEXT IN COLOUR A ('0'-'7')   NORM: NORMAL AGAIN
; (X AND Y ARE KEPT)
COLR:   pha
        jsr PRS
        .byte ESC,"[1;3",0
        pla
        jsr OUTC
        lda #'m'
        jmp OUTC
NORM:   jsr PRS
        .byte ESC,"[0m",0
        rts
; REGISTER X (0-6: A X Y P S PCL PCH) AS HEX, IN RED IF IT HAS CHANGED
REGHEX: lda RA,x
        cmp OLDR,x
        beq PRHEX
        pha
        lda #'1'
        jsr COLR
        pla
        jsr PRHEX
        jmp NORM
; KEEP THE REGISTERS AS THEY ARE NOW (OLDR)
SNAP:   ldx #6
@l:     lda RA,x
        sta OLDR,x
        dex
        bpl @l
        rts
; THE CURSOR TO THE START OF LINE A (1-24)
GOTOL:  pha
        lda #ESC
        jsr OUTC
        lda #'['
        jsr OUTC
        pla
        ldx #'0'-1
@t:     inx
        sec
        sbc #10
        bcs @t
        adc #10+'0'
        pha
        txa
        cmp #'0'
        beq @u
        jsr OUTC
@u:     pla
        jsr OUTC
        jsr PRS
        .byte ";1H",0
        rts
GOTOB:  lda #24              ; THE BOTTOM LINE, CLEARED
        jsr GOTOL
        jsr PRS
        .byte ESC,"[K",0
        rts

; THE MNEMONICS, 3 LETTERS EACH, IN THE ORDER OF THE ROM'S MNET TABLE
NAMES:
        .byte "ADCANDASLBBRBBSBCCBCSBEQ"   ; 0 1 2 3 4 5 6 7
        .byte "BITBMIBNEBPLBRABRKBVCBVS"   ; 8 9 10 11 12 13 14 15
        .byte "CLCCLDCLICLVCMPCPXCPYDEC"   ; 16 17 18 19 20 21 22 23
        .byte "DEXDEYEORINCINXINYJMPJSR"   ; 24 25 26 27 28 29 30 31
        .byte "LDALDXLDYLSRNOPORAPHAPHP"   ; 32 33 34 35 36 37 38 39
        .byte "PHXPHYPLAPLPPLXPLYRMBROL"   ; 40 41 42 43 44 45 46 47
        .byte "RORRTIRTSSBCSECSEDSEISMB"   ; 48 49 50 51 52 53 54 55
        .byte "STASTPSTXSTYSTZTAXTAYTRB"   ; 56 57 58 59 60 61 62 63
        .byte "TSBTSXTXATXSTYAWAI???"   ; 64 65 66 67 68 69 70


MHELLO: .byte "SET THE PC WITH P (E.G. 6000 OR START), THEN S OR G",0
MEXIT:  .byte "YOUR PROGRAM HAS RETURNED (ITS LAST RTS)",0
MBRK:   .byte "STOPPED AT A BRK IN YOUR PROGRAM (S STEPS PAST IT)",0
MNOSTEP: .byte "CAN'T STEP A WAI OR STP",0
MROM:   .byte "IT GOES INTO THE ROM: USE O (OVER) OR B AND G",0
MFULL:  .byte "ALL 8 BREAKPOINTS ARE IN USE",0
MBAD:   .byte "THAT ISN'T AN ADDRESS OR A LABEL",0
PBRK:   .byte "BREAKPOINT ON/OFF AT (BLANK = PC): ",0
PREG:   .byte "REGISTER (A X Y S P PC) AND VALUE: ",0
PMEM:   .byte "MEMORY AT [AND NEW BYTES]: ",0
PDIS:   .byte "DISASSEMBLE FROM (BLANK = PC): ",0
PPC:    .byte "NEW PC (ADDRESS OR LABEL): ",0

        .segment "TAIL"
        .byte 0             ; $AFFD: BUGMAG (0 UNTIL BUG65 STARTS)
        .word 0             ; $AFFE: BUGVEC
