;=====================================================================
; ASMA.S - THE ASSEMBLER: TWO PASSES OVER THE SOURCE
;
; A LINE:   [LABEL[:]]  [OPCODE|DIRECTIVE|MACRO  [OPERAND]]  [;COMMENT]
;           NAME = EXPR        * = EXPR (OR .ORG EXPR)
; A LABEL STARTS IN THE FIRST COLUMN.  @NAMES ARE LOCAL: THEY ONLY
; COUNT BETWEEN TWO ORDINARY LABELS.  ANYTHING AFTER THE OPERAND (AND A
; SPACE) IS A COMMENT.
;
; DIRECTIVES:  .BYTE .WORD .DBYTE .RES .ORG .END .INCLUDE
;              .MACRO .ENDM  .IF .IFDEF .IFNDEF .ELSE .ENDIF
;              (.PAGE .TITLE .LIST .NOLIST ARE ALLOWED AND DO NOTHING)
;
; THE SOURCE IS READ FROM A STACK: THE TEXT IN MEMORY, AN .INCLUDE FILE
; OR A MACRO.  THE LIVE ONE IS IN SRCT...; THE OTHERS ARE IN SSTK.
;=====================================================================
SDEPMAX = 6
FRSZ    = 40                ; BYTES A FRAME
NARGB   = 224               ; MACRO ARGUMENTS (ALL THE CALLS OPEN)

        .bss
PASS:   .res 1
OMODE:  .res 1              ; 0 MEMORY, 1 DISK FILE, 2 LISTING
PC:     .res 2
LPC:    .res 2              ; PC AT THE START OF THE LINE
SYMOK:  .res 1              ; THE LAST ASSEMBLY WORKED (AND NOTHING CHANGED)
ENDED:  .res 1
; THE LIVE SOURCE (KEEP IN THIS ORDER: THE FRAME COPIES IT)
SRCT:   .res 1              ; 0 THE TEXT, 1 A FILE, 2 A MACRO
SLN:    .res 2              ; LINE NUMBER IN IT
SPTR:   .res 2              ; NEXT LINE (TEXT, MACRO)
MARGP:  .res 2              ; MACRO: ITS ARGUMENTS
MNARG:  .res 1              ;        HOW MANY
MUID:   .res 2              ;        ITS NUMBER (\@)
MSYM:   .res 2              ;        ITS SYMBOL
LIVEN   = 12                ; (BYTES FROM SRCT)
SNAMEF: .res 15             ; A FILE: ITS NAME AND DRIVE
SDEP:   .res 1
SSTK:   .res FRSZ*SDEPMAX
ARGB:   .res NARGB
MACCNT: .res 2
; CONDITIONS
ACTIVE: .res 1
CDEP:   .res 1
CSTK:   .res 16             ; BIT 0 = THIS BRANCH TAKEN, 1 = PARENT ACTIVE, 2 = TAKEN ONCE
; MACRO DEFINITIONS
MDEF:   .res 1              ; 0 NO, 1 RECORDING, 2 SKIPPING TO .ENDM
MDNAME: .res 16
MDNLEN: .res 1
; THE LINE
LNAME:  .res 16
LNLEN:  .res 1
HASLAB: .res 1
OPW:    .res 10
OPLEN:  .res 1
ALN:    .res 1
OMASK:  .res 2
SMODE:  .res 1
OPVAL:  .res 2
OPVL2:  .res 2
OPFWD:  .res 1
BITNO:  .res 1
; RESULTS
CODELO: .res 2
CODEHI: .res 2
CODEANY: .res 1
RUNADR: .res 2
RUNSET: .res 1
NBYTES: .res 2
ERRBUF: .res 140
ERRNM:  .res 80
KGMODE: .res 1              ; 1 = ^KG IS WORKING OUT AN ADDRESS
ESAVE:  .res 17             ; THE EDITOR'S FILE NAME DURING ASSEMBLY
        .code

        .zeropage
ARGTOP: .res 2              ; THE NEXT FREE BYTE IN ARGB
MDP:    .res 2              ; A MACRO'S TEXT GOES HERE (ABOVE THE SOURCE)
OPP:    .res 2              ; THE MNEMONIC'S ENTRY
        .code
M_IMP   = 0
M_IMM   = 1
M_ZP    = 2
M_ZPX   = 3
M_ZPY   = 4
M_ABS   = 5
M_ABX   = 6
M_ABY   = 7
M_IND   = 8
M_IZX   = 9
M_IZY   = 10
M_ZPI   = 11
M_IAX   = 12
M_REL   = 13
M_ZPR   = 14

;=====================================================================
; ^KA: ASSEMBLE
;=====================================================================
K_KA:   jsr COMMIT
        jsr ASKKEY
        .byte "ASSEMBLE:  M = INTO MEMORY,  D = TO A DISK FILE,  L = LISTING  (ESC = NO)",0
        ldx #0
        cmp #'M'
        beq @go
        inx
        cmp #'D'
        beq @go
        inx
        cmp #'L'
        beq @go
        jmp MAIN
@go:    stx OMODE
        ldx #16             ; KEEP THE EDITOR'S FILE NAME
@k:     lda FNAME,x
        sta ESAVE,x
        dex
        bpl @k
        lda OMODE
        cmp #1
        bne @n
        jsr ASKOUT          ; THE CODE FILE'S NAME
        bcc @n
        jmp ASMEND
@n:     lda #<ASMDERR       ; DISK ERRORS COME TO US
        sta ERRRET
        lda #>ASMDERR
        sta ERRRET+1
        tsx
        stx ERRSP
        stz SYMOK
        jsr SYMINIT
        jsr OPINIT
        lda #<M_PASS1
        ldy #>M_PASS1
        jsr NOTE
        lda #1
        sta PASS
        jsr APASS
        lda MDEF            ; ANYTHING LEFT OPEN?
        beq @m
        lda #<M_NOENDM
        ldy #>M_NOENDM
        jmp ASMERR
@m:     lda CDEP
        beq @c
        lda #<M_NOENDIF
        ldy #>M_NOENDIF
        jmp ASMERR
@c:     lda OMODE           ; (NOT OVER A LISTING)
        cmp #2
        beq @os
        lda #<M_PASS2
        ldy #>M_PASS2
        jsr NOTE
@os:    jsr OUTSTART        ; GET READY TO WRITE THE CODE
        lda #2
        sta PASS
        jsr APASS
        jsr OUTEND
        lda #1
        sta SYMOK
        jmp ASMDONE
M_PASS1: .byte "PASS 1",0
M_PASS2: .byte "PASS 2",0
M_NOENDM: .byte ".MACRO WITHOUT .ENDM",0
M_NOENDIF: .byte ".IF WITHOUT .ENDIF",0
; A NOTE ON THE MESSAGE ROW, NOW
NOTE:   pha
        phy
        ldx NLINES
        ldy #1
        jsr GOTO
        ply
        pla
        sta MP
        sty MP+1
        jsr PRMP
        jmp CLEOL

; THE EDITOR GETS ITS FILE NAME (AND DRIVE) BACK
ASMEND: ldx #16
@k:     lda ESAVE,x
        sta FNAME,x
        dex
        bpl @k
        jsr DOSCLR
        jsr LDLINE
        jsr FULLSCR
        jmp MAIN

;---------------------------------------------------------------------
; ONE PASS
;---------------------------------------------------------------------
APASS:  lda #<TBEG
        sta SPTR
        lda #>TBEG
        sta SPTR+1
        stz SRCT
        stz SLN
        stz SLN+1
        stz SDEP
        stz PC
        stz PC+1
        stz SCOPE
        stz SCOPE+1
        stz MACCNT
        stz MACCNT+1
        stz ENDED
        stz MDEF
        stz CDEP
        lda #1
        sta ACTIVE
        lda #<ARGB
        sta ARGTOP
        lda #>ARGB
        sta ARGTOP+1
        lda PASS
        cmp #2
        beq @l
        stz CODEANY
        stz RUNSET
        stz NBYTES
        stz NBYTES+1
@l:     jsr GETLINE
        bcs @r
        jsr ALINE
        lda ENDED
        beq @l
@r:     rts

;---------------------------------------------------------------------
; THE NEXT LINE INTO ALB/ALN.  C=1 AT THE END OF THE WHOLE SOURCE
;---------------------------------------------------------------------
GETLINE:
        lda SRCT
        beq @text
        cmp #1
        beq @file
        jmp @mac
@text:  lda SPTR
        sta LP
        lda SPTR+1
        sta LP+1
        jsr ATEND
        bcc @t1
        rts                 ; (C=1: THE END)
@t1:    lda #<ALB
        sta GP2
        lda #>ALB
        sta GP2+1
        lda #LMAX
        jsr EXPLINE
        jsr NXTLINE
        lda LP
        sta SPTR
        lda LP+1
        sta SPTR+1
        lda XLEN
        bra @got
@file:  jsr FLINE
        bcc @f1
        jsr POPSRC          ; THE END OF THE FILE: BACK TO WHAT INCLUDED IT
        bra GETLINE
@f1:    ldx #0
@fc:    cpx TBN
        beq @fe
        lda TBUF,x
        sta ALB,x
        inx
        bra @fc
@fe:    txa
@got:   sta ALN
        tax
        stz ALB,x
        inc SLN
        bne @g2
        inc SLN+1
@g2:    clc
        rts
@mac:   lda SPTR
        sta SP2
        lda SPTR+1
        sta SP2+1
        lda (SP2)           ; THE END OF THE MACRO?
        bne @m1
        lda MARGP           ; ITS ARGUMENTS GO
        sta ARGTOP
        lda MARGP+1
        sta ARGTOP+1
        jsr POPSRC
        jmp GETLINE
@m1:    ldx #0              ; A LINE OF IT, WITH \1..\9, \0 AND \@ FILLED IN
@mc:    lda (SP2)
        jsr SPINC
        cmp #CR
        beq @me
        cmp #'\'
        bne @mp
        lda (SP2)
        cmp #'@'
        beq @uid
        sec
        sbc #'0'
        cmp #10
        bcs @back
        jsr SPINC
        cmp #0
        beq @cnt
        jsr ARGN            ; ARGUMENT A -> (GP)
@ma:    lda (GP)
        beq @mc
        jsr @put
        inc GP
        bne @ma
        inc GP+1
        bra @ma
@back:  lda #'\'
@mp:    jsr @put
        bra @mc
@cnt:   lda MNARG           ; \0: HOW MANY ARGUMENTS
        ora #'0'
        jsr @put
        bra @mc
@uid:   jsr SPINC           ; \@: THE CALL'S NUMBER
        lda MUID
        sta TMP
        lda MUID+1
        sta TMP+1
        phx
        jsr NUMSTR
        plx
        ldy #0
@ud:    lda NUMB,y
        beq @mc
        jsr @put
        iny
        bra @ud
@me:    lda SP2
        sta SPTR
        lda SP2+1
        sta SPTR+1
        txa
        jmp @got
@put:   cpx #LMAX
        bcs @px
        sta ALB,x
        inx
@px:    rts
SPINC:  inc SP2
        bne @r
        inc SP2+1
@r:     rts
; MACRO ARGUMENT A (1-9) -> GP (AN EMPTY ONE IF THERE ISN'T ONE)
ARGN:   tay
        lda MARGP
        sta GP
        lda MARGP+1
        sta GP+1
        cpy #0
        beq @none
        cpy MNARG
        beq @f
        bcs @none
@f:     dey
        beq @r
@s:     lda (GP)
        inc GP
        bne @1
        inc GP+1
@1:     cmp #0
        bne @s
        bra @f
@none:  lda #<EMPTY
        sta GP
        lda #>EMPTY
        sta GP+1
@r:     rts
EMPTY:  .byte 0

; ---- THE SOURCE STACK ---------------------------------------------------
; THE LIVE SOURCE -> A NEW FRAME
PUSHSRC:
        lda SDEP
        cmp #SDEPMAX
        bcc @ok
        lda #<M_DEEP
        ldy #>M_DEEP
        jmp ASMERR
@ok:    jsr FRAMEP          ; TP = THE FRAME
        ldy #0
@c:     lda SRCT,y
        sta (TP),y
        iny
        cpy #LIVEN+15
        bne @c
        lda SRCT            ; A FILE: ITS READING STATE TOO
        cmp #1
        bne @n
        lda TP
        clc
        adc #LIVEN+15
        sta TP
        bcc @f
        inc TP+1
@f:     jsr FSAVE
@n:     inc SDEP
        rts
M_DEEP: .byte "TOO MANY .INCLUDES OR MACROS INSIDE EACH OTHER",0
POPSRC: dec SDEP
        jsr FRAMEP
        ldy #0
@c:     lda (TP),y
        sta SRCT,y
        iny
        cpy #LIVEN+15
        bne @c
        lda SRCT
        cmp #1
        bne @r
        lda TP
        clc
        adc #LIVEN+15
        sta TP
        bcc @f
        inc TP+1
@f:     jmp FLOAD
@r:     rts
FRAMEP: lda SDEP            ; TP = SSTK + SDEP*40
        asl a
        asl a
        asl a
        sta TP              ; *8
        asl a
        asl a               ; *32
        clc
        adc TP
        adc #<SSTK
        sta TP
        lda #>SSTK
        adc #0
        sta TP+1
        rts

;=====================================================================
; ONE LINE
;=====================================================================
ALINE:  lda PC
        sta LPC
        lda PC+1
        sta LPC+1
        jsr LSTART          ; (THE LISTING)
        stz PI
        stz HASLAB
        stz OPLEN
        lda MDEF            ; RECORDING A MACRO?
        beq @nm
        jmp MACLINE
@nm:    lda ALB
        bne :+
        jmp @done
:
        cmp #';'
        bne :+
        jmp @done
:
        cmp #'*'            ; * = EXPR
        bne @lab
@org:   lda ACTIVE
        bne :+
        jmp @done
:
        jsr PNEXT
        jsr SKIPSP
        cmp #'='
        beq :+
        jmp @bad
:
        jsr PNEXT
        jsr SKIPSP
        jsr NEEDEXPR
        jmp SETPC
@lab:   cmp #' '
        beq @op
        jsr GETNAME         ; A LABEL
        bcc :+
        jmp @bad
:
        jsr COPYLAB
        jsr PEEK
        cmp #':'
        bne @op
        jsr PNEXT
@op:    jsr SKIPSP
        bne :+
        jmp @lonly
:
        cmp #';'
        bne :+
        jmp @lonly
:
        cmp #'*'
        bne @eq
        lda HASLAB          ; (NOT AFTER A LABEL)
        beq :+
        jmp @bad
:
        jmp @org
@eq:
        cmp #'='            ; LABEL = EXPR
        bne @word
        jmp ASSIGN
@word:  lda PI              ; (WHERE IT STARTS)
        sta PIW
        jsr GETWORD         ; THE OPCODE OR DIRECTIVE -> OPW
        lda OPLEN
        bne @w2
        jmp @bad
@w2:    lda HASLAB          ; "NAME = EXPR" NOT IN THE FIRST COLUMN
        bne @cond
        jsr SKIPSP
        cmp #'='
        beq @asg
        lda OPW             ; NOT AN OPCODE, DIRECTIVE OR MACRO?  THEN IT
        cmp #'.'            ; IS A LABEL THAT DOESN'T START IN THE FIRST
        beq @cond           ; COLUMN (AS ALLOWS THAT)
        jsr FINDOP
        bcc @cond
        jsr ISMACW
        bcc @cond
        jsr SKIPSP          ; (ONLY IF AN OPCODE, =, A COMMENT OR NOTHING
        beq @il             ; COMES AFTER IT: OTHERWISE THE WORD IS WRONG)
        cmp #';'
        beq @il
        cmp #':'
        beq @il
        jsr UPPER
        jsr NAMEST
        bcs @il
        jmp NOTOP
@il:    lda PIW
        sta PI
        jsr GETNAME
        jsr COPYLAB
        jsr PEEK
        cmp #':'
        bne @il2
        jsr PNEXT
@il2:   jmp @op
@asg:
        ldx OPLEN           ; (THE WORD IS THE NAME)
@cw:    lda OPW-1,x
        sta LNAME-1,x
        dex
        bne @cw
        lda OPLEN
        sta LNLEN
        lda #1
        sta HASLAB
        jmp ASSIGN
@cond:  jsr CONDDIR         ; .IF ETC. (EVEN WHEN SKIPPING)
        bcc @done
        lda ACTIVE
        beq @done
        jsr ISMACDEF        ; NAME .MACRO
        bcc @done
        jsr DEFLAB          ; THE LABEL IS HERE
        jsr SKIPSP
        jmp DOWORD
@lonly: lda ACTIVE
        beq @done
        jsr DEFLAB
@done:  jmp LEND
@bad:   lda #<M_SYNTAX
        ldy #>M_SYNTAX
        jmp ASMERR
M_SYNTAX: .byte "THIS LINE CAN'T BE READ",0

; IS OPW A MACRO'S NAME?  C=0 YES (TP = IT)
ISMACW: ldx OPLEN
        stx SNLEN
@c:     lda OPW-1,x
        sta SNAME-1,x
        dex
        bne @c
        jsr LOOKUP
        bcs @r
        ldy #S_FLAG
        lda (TP),y
        and #F_MAC
        bne @y
        sec
@r:     rts
@y:     clc
        rts
        .bss
PIW:    .res 1
        .code
; THE LABEL JUST READ -> LNAME
COPYLAB:
        ldx SNLEN
        stx LNLEN
@c:     lda SNAME-1,x
        sta LNAME-1,x
        dex
        bne @c
        lda #1
        sta HASLAB
        rts
; LNAME -> SNAME
LABNAME:
        ldx LNLEN
        stx SNLEN
@c:     lda LNAME-1,x
        sta SNAME-1,x
        dex
        bne @c
        rts
; DEFINE THE LABEL (IF THERE IS ONE) AS THE PC
DEFLAB: lda HASLAB
        beq @r
        jsr LABNAME
        lda SNAME           ; AN ORDINARY LABEL STARTS A NEW SCOPE FOR @NAMES
        cmp #'@'
        beq @d
        inc SCOPE
        bne @d
        inc SCOPE+1
@d:     lda PC
        sta EVAL
        lda PC+1
        sta EVAL+1
        jsr DEFSYM
        jsr LSETADR
@r:     rts
; NAME = EXPR
ASSIGN: lda ACTIVE
        beq @r
        jsr PNEXT           ; PAST THE =
        jsr SKIPSP
        jsr NEEDEXPR
        jsr LABNAME
        jsr DEFSYM
        jsr LSETVAL
@r:     jmp LEND
; AN EXPRESSION THAT MUST BE KNOWN NOW (PASS 1 TOO)
NEEDEXPR:
        jsr EXPR
        lda EUND
        beq @r
        lda #<M_NOTYET
        ldy #>M_NOTYET
        jmp ASMERR
@r:     rts
M_NOTYET: .byte "NAMES IN THIS MUST BE DEFINED ABOVE IT",0
SETPC:  lda EVAL
        sta PC
        lda EVAL+1
        sta PC+1
        lda PC
        sta LPC
        lda PC+1
        sta LPC+1
        jsr LSETADR
        jmp LEND

; A WORD AT PI (LETTERS, DIGITS, . AND _) -> OPW (UPPER CASE)
GETWORD:
        stz OPLEN
@l:     jsr PEEK
        jsr UPPER
        jsr NAMECH
        bcc @e
        ldx OPLEN
        cpx #9
        bcs @sk
        sta OPW,x
        inc OPLEN
@sk:    jsr PNEXT
        bra @l
@e:     ldx OPLEN
        stz OPW,x
        rts
; IS OPW THIS 0-ENDED WORD (AT MP)?  Z=1 YES
ISWORD: ldy #0
@l:     lda (MP),y
        cmp OPW,y
        bne @r
        cmp #0
        beq @r
        iny
        bra @l
@r:     rts

;---------------------------------------------------------------------
; .IF .IFDEF .IFNDEF .ELSE .ENDIF.  C=0 IF IT WAS ONE OF THEM (DONE)
;---------------------------------------------------------------------
CONDDIR:
        lda OPW
        cmp #'.'
        beq @d
@no:    sec
        rts
@d:     lda OPW+1
        cmp #'I'
        beq @if
        cmp #'E'
        bne @no
        lda OPW+2           ; .ELSE / .ENDIF
        cmp #'L'
        beq @else
        cmp #'N'
        bne @no
        lda OPW+3
        cmp #'D'
        bne @no
        lda OPW+4
        cmp #'I'
        bne @no
        lda CDEP            ; .ENDIF
        beq @lone
        dec CDEP
        ldx CDEP
        lda CSTK,x
        and #2
        lsr a
        sta ACTIVE
        clc
        rts
@else:  lda CDEP
        beq @lone
        ldx CDEP
        lda CSTK-1,x
        and #4              ; TAKEN ONCE ALREADY: NOT THIS ONE
        bne @off
        lda CSTK-1,x
        and #2              ; THE PARENT WAS ACTIVE: THIS ONE IS
        beq @off
        lda #1
        sta ACTIVE
        clc
        rts
@off:   stz ACTIVE
        clc
        rts
@lone:  lda #<M_LONE
        ldy #>M_LONE
        jmp ASMERR
@if:    lda OPW+2
        cmp #'F'
        bne @no
        lda CDEP
        cmp #16
        bcc @ok
        lda #<M_IFDEEP
        ldy #>M_IFDEEP
        jmp ASMERR
@ok:    stz TMP             ; THE CONDITION (0 IF THE PARENT ISN'T ACTIVE)
        lda ACTIVE
        beq @push
        jsr SKIPSP
        lda OPW+3
        beq @expr           ; .IF
        cmp #'D'
        beq @def            ; .IFDEF
        cmp #'N'
        beq :+             ; .IFNDEF
        jmp @no
:
        jsr ISDEF
        eor #1
        bra @set
@def:   jsr ISDEF
        bra @set
@expr:  jsr NEEDEXPR
        lda EVAL
        ora EVAL+1
        beq @set
        lda #1
@set:   sta TMP
@push:  lda ACTIVE          ; BIT 1 = PARENT ACTIVE
        asl a
        ora TMP             ; BIT 0 = TAKEN
        ldx TMP
        beq @s
        ora #4
@s:     ldx CDEP
        sta CSTK,x
        inc CDEP
        lda TMP
        sta ACTIVE
        clc
        rts
M_LONE: .byte ".ELSE OR .ENDIF WITHOUT .IF",0
M_IFDEEP: .byte "TOO MANY .IFS INSIDE EACH OTHER",0
; A = 1 IF THE NAME AT PI IS DEFINED (SO FAR)
ISDEF:  jsr GETNAME
        bcs @bad
        jsr LOOKUP
        bcs @n
        lda PASS            ; PASS 2: ONLY IF DEFINED BEFORE THIS LINE,
        cmp #2              ; AS IN PASS 1
        bne @y
        ldy #S_FLAG
        lda (TP),y
        and #F_DEF2
        beq @n
@y:     lda #1
        rts
@n:     lda #0
        rts
@bad:   jmp BADEX

;---------------------------------------------------------------------
; MACROS
;---------------------------------------------------------------------
; NAME .MACRO: START RECORDING (PASS 1) OR SKIPPING (PASS 2).  C=0 IF IT
; WAS ONE
ISMACDEF:
        lda #<D_MACRO
        sta MP
        lda #>D_MACRO
        sta MP+1
        jsr ISWORD
        beq @y
        sec
        rts
@y:     lda HASLAB
        bne @ok
        lda #<M_MNAME
        ldy #>M_MNAME
        jmp ASMERR
@ok:    lda #2              ; PASS 2: SKIP IT
        ldx PASS
        cpx #2
        beq @s
        jsr LABNAME         ; PASS 1: A NEW NAME?
        jsr LOOKUP
        bcs @new
        lda #<M_TWICE
        ldy #>M_TWICE
        jmp ASMERR
@new:   ldx LNLEN           ; KEEP THE NAME; THE TEXT GOES ABOVE THE SOURCE
        stx MDNLEN
@c:     lda LNAME-1,x
        sta MDNAME-1,x
        dex
        bne @c
        lda TXTEND
        sta MDP
        lda TXTEND+1
        sta MDP+1
        lda #1
@s:     sta MDEF
        clc
        rts
D_MACRO: .byte ".MACRO",0
D_ENDM:  .byte ".ENDM",0
M_MNAME: .byte "A MACRO NEEDS A NAME (IN THE FIRST COLUMN)",0

; A LINE WHILE RECORDING (OR SKIPPING) A MACRO: .ENDM ENDS IT
MACLINE:
        lda ALB             ; THE WORD AFTER ANY LABEL
        cmp #' '
        beq @w
        jsr GETNAME
@w:     jsr SKIPSP
        jsr GETWORD
        lda #<D_ENDM
        sta MP
        lda #>D_ENDM
        sta MP+1
        jsr ISWORD
        beq @end
        lda MDEF            ; SKIPPING
        cmp #2
        beq @r
        ldx #0              ; RECORD THE LINE AS IT IS, WITH A CR
@c:     lda ALB,x
        beq @cr
        jsr @put
        inx
        bra @c
@cr:    lda #CR
        jsr @put
@r:     jmp LEND
@put:   phx
        pha
        lda MDP+1           ; ROOM BELOW THE TABLE?
        cmp TABBOT+1
        bcc @ok
        lda MDP
        cmp TABBOT
        bcc @ok
        lda #<M_NOROOM
        ldy #>M_NOROOM
        jmp ASMERR
@ok:    pla
        sta (MDP)
        inc MDP
        bne @p
        inc MDP+1
@p:     plx
        rts
@end:   lda MDEF
        stz MDEF
        cmp #2
        beq @r
        lda #0              ; END THE TEXT WITH A 0
        jsr @put
        sec                 ; ITS LENGTH, THEN A COPY BELOW THE TABLE
        lda MDP
        sbc TXTEND
        sta MVN
        lda MDP+1
        sbc TXTEND+1
        sta MVN+1
        bne @big
        lda MVN
        jsr TALLOC
        lda TXTEND
        sta MV1
        lda TXTEND+1
        sta MV1+1
        lda TP
        sta MV2
        lda TP+1
        sta MV2+1
        jsr MOVE
        lda TP              ; THE NAME, POINTING AT IT
        pha
        lda TP+1
        pha
        ldx MDNLEN
        stx SNLEN
@n:     lda MDNAME-1,x
        sta SNAME-1,x
        dex
        bne @n
        jsr NEWSYM
        ldy #S_VAL+1
        pla
        sta (TP),y
        dey
        pla
        sta (TP),y
        ldy #S_FLAG
        lda #F_MAC|F_DEF
        sta (TP),y
        jmp LEND
@big:   lda #<M_MBIG
        ldy #>M_MBIG
        jmp ASMERR
M_MBIG: .byte "A MACRO CAN BE 255 CHARACTERS AT MOST",0

; CALL THE MACRO AT TP: THE ARGUMENTS (SPLIT AT COMMAS) GO ONTO ARGB
MACCALL:
        lda TP
        pha
        lda TP+1
        pha
        lda ARGTOP          ; THEY START HERE
        sta TMP2
        lda ARGTOP+1
        sta TMP2+1
        ldy #0              ; COUNT
        jsr SKIPSP
        beq @done
        cmp #';'
        beq @done
@arg:   iny
        stz TMP3            ; INSIDE QUOTES / BRACKETS
@ch:    jsr PEEK
        beq @end
        ldx TMP3
        bne @in
        cmp #','
        beq @next
        cmp #';'
        beq @end
@in:    cmp #'"'
        beq @q
        cmp #$27
        bne @put
@q:     pha
        lda TMP3
        eor #1
        sta TMP3
        pla
@put:   jsr ARGPUT
        jsr PNEXT
        bra @ch
@next:  jsr PNEXT
        jsr ARGEND
        jsr SKIPSP
        bra @arg
@end:   jsr ARGEND
@done:  sty TMP3+1
        jsr PUSHSRC
        lda #2
        sta SRCT
        stz SLN
        stz SLN+1
        lda TMP2
        sta MARGP
        lda TMP2+1
        sta MARGP+1
        lda TMP3+1
        sta MNARG
        inc MACCNT
        bne @u
        inc MACCNT+1
@u:     lda MACCNT
        sta MUID
        lda MACCNT+1
        sta MUID+1
        pla
        sta TP+1
        sta MSYM+1
        pla
        sta TP
        sta MSYM
        ldy #S_VAL
        lda (TP),y
        sta SPTR
        iny
        lda (TP),y
        sta SPTR+1
        rts
; END AN ARGUMENT: TRIM SPACES, A 0
ARGEND: phy
@t:     lda ARGTOP+1        ; (NOT BEFORE ITS START)
        cmp TMP2+1
        bne @1
        lda ARGTOP
        cmp TMP2
        beq @z
@1:     lda ARGTOP
        bne @2
        dec ARGTOP+1
@2:     dec ARGTOP
        lda (ARGTOP)
        cmp #' '
        bne @un
        bra @t
@un:    inc ARGTOP
        bne @z
        inc ARGTOP+1
@z:     ply
        lda #0
ARGPUT: pha
        lda ARGTOP+1
        cmp #>(ARGB+NARGB-1)
        bcc @ok
        lda ARGTOP
        cmp #<(ARGB+NARGB-1)
        bcc @ok
        lda #<M_ARGS
        ldy #>M_ARGS
        jmp ASMERR
@ok:    pla
        sta (ARGTOP)
        inc ARGTOP
        bne @r
        inc ARGTOP+1
@r:     rts
M_ARGS: .byte "TOO MANY MACRO ARGUMENTS",0

;---------------------------------------------------------------------
; THE OPCODE, DIRECTIVE OR MACRO IN OPW (PI AT ITS OPERAND)
;---------------------------------------------------------------------
DOWORD: lda OPW
        cmp #'.'
        bne @op
        jmp DIRECT
@op:    jsr FINDOP
        bcs @mac
        jmp INSTR
@mac:   ldx OPLEN           ; A MACRO?
        stx SNLEN
@c:     lda OPW-1,x
        sta SNAME-1,x
        dex
        bne @c
        jsr LOOKUP
        bcs @unk
        ldy #S_FLAG
        lda (TP),y
        and #F_MAC
        beq @unk
        jsr LEND            ; (LIST THE CALL FIRST)
        jmp MACCALL
@unk:   jmp NOTOP
NOTOP:  ldx #0              ; "NOT AN OPCODE: XXX"
@n:     lda OPW,x
        sta ERRNM,x
        beq @m
        inx
        bra @n
@m:     lda #<M_NOOP
        ldy #>M_NOOP
        jmp ASMERRN
M_NOOP: .byte "NOT AN OPCODE, DIRECTIVE OR MACRO: ",0

; ---- DIRECTIVES -----------------------------------------------------------
DIRECT: ldx #0
@f:     lda DIRT,x
        ora DIRT+1,x
        beq @unk
        lda DIRT,x
        sta MP
        lda DIRT+1,x
        sta MP+1
        jsr ISWORD          ; (USES Y ONLY)
        beq @go
        inx
        inx
        inx
        inx
        bra @f
@go:    jmp (DIRT+2,x)
@unk:   jmp NOTOP
DIRT:   .word D_BYTE,  DBYTE
        .word D_BYT,   DBYTE
        .word D_ASCII, DBYTE
        .word D_WORD,  DWORD
        .word D_DBYTE, DDBYTE
        .word D_RES,   DRES
        .word D_DS,    DRES
        .word D_ORG,   DORG
        .word D_END,   DEND
        .word D_INCL,  DINCL
        .word D_ENDM,  DENDM
        .word D_PAGE,  DNONE
        .word D_TITLE, DNONE
        .word D_LIST,  DNONE
        .word D_NOLIST, DNONE
        .word 0
D_BYTE: .byte ".BYTE",0
D_BYT:  .byte ".BYT",0
D_ASCII: .byte ".ASCII",0
D_WORD: .byte ".WORD",0
D_DBYTE: .byte ".DBYTE",0
D_RES:  .byte ".RES",0
D_DS:   .byte ".DS",0
D_ORG:  .byte ".ORG",0
D_END:  .byte ".END",0
D_INCL: .byte ".INCLUDE",0
D_PAGE: .byte ".PAGE",0
D_TITLE: .byte ".TITLE",0
D_LIST: .byte ".LIST",0
D_NOLIST: .byte ".NOLIST",0

DNONE:  jmp LEND
DENDM:  lda #<M_LONEM
        ldy #>M_LONEM
        jmp ASMERR
M_LONEM: .byte ".ENDM WITHOUT .MACRO",0
DORG:   jsr NEEDEXPR
        jmp SETPC
DEND:   lda #1
        sta ENDED
        jsr SKIPSP          ; .END START: WHERE IT RUNS FROM
        beq @r
        cmp #';'
        beq @r
        jsr EXPR
        lda EVAL
        sta RUNADR
        lda EVAL+1
        sta RUNADR+1
        lda #1
        sta RUNSET
@r:     jmp LEND
DRES:   jsr NEEDEXPR        ; .RES N: SKIP N BYTES (0 IN A DISK FILE)
        lda EVAL
        sta TMP3
        lda EVAL+1
        sta TMP3+1
@l:     lda TMP3
        ora TMP3+1
        beq @r
        lda OMODE           ; (INTO MEMORY: LEFT AS THEY ARE)
        bne @w
        jsr PCINC
        bra @n
@w:     lda #0
        jsr EMIT
@n:     lda TMP3
        bne @d
        dec TMP3+1
@d:     dec TMP3
        bra @l
@r:     jmp LEND
PCINC:  inc PC
        bne @r
        inc PC+1
@r:     rts
; .BYTE 1,2,"TEXT",'TEXT','A,'A',<LABEL
DBYTE:  jsr SKIPSP
        cmp #'"'
        beq @str
        cmp #$27            ; 'TEXT' IS A STRING TOO, BUT NOT 'A OR 'A'
        bne @ex
        lda ALB+2,x
        cmp #$27
        beq @ex
        cmp #','
        beq @ex
        cmp #';'
        beq @ex
        cmp #' '+1          ; (SPACE OR THE END)
        bcc @ex
        lda #$27
@str:   sta QCH
        jsr PNEXT           ; A STRING
@s:     jsr PEEK
        beq @next
        jsr PNEXT
        cmp QCH
        beq @next
        jsr EMIT
        bra @s
@ex:    jsr EXPR
        lda EVAL+1          ; (PASS 2: MUST FIT IN A BYTE)
        beq @ok
        cmp #$FF
        beq @ok
        jsr P2BIG
@ok:    lda EVAL
        jsr EMIT
@next:  jsr SKIPSP
        cmp #','
        bne @r
        jsr PNEXT
        bra DBYTE
@r:     jmp LEND
P2BIG:  lda PASS
        cmp #2
        bne @r
        lda #<M_BYTE
        ldy #>M_BYTE
        jmp ASMERR
@r:     rts
M_BYTE: .byte "THE VALUE IS TOO BIG FOR A BYTE",0
DWORD:  jsr SKIPSP
        jsr EXPR
        lda EVAL
        jsr EMIT
        lda EVAL+1
        jsr EMIT
        jsr SKIPSP
        cmp #','
        bne @r
        jsr PNEXT
        bra DWORD
@r:     jmp LEND
DDBYTE: jsr SKIPSP          ; HIGH BYTE FIRST
        jsr EXPR
        lda EVAL+1
        jsr EMIT
        lda EVAL
        jsr EMIT
        jsr SKIPSP
        cmp #','
        bne @r
        jsr PNEXT
        bra DDBYTE
@r:     jmp LEND
; .INCLUDE NAME (OR "B:NAME")
DINCL:  jsr SKIPSP
        cmp #'"'
        bne @n
        jsr PNEXT
@n:     jsr LEND            ; (LIST THE LINE NOW)
        jsr PUSHSRC         ; KEEP WHAT WE ARE READING NOW
        lda PI              ; THE NAME -> FNAME/FDRV
        clc
        adc #<ALB
        sta GP
        lda #>ALB
        adc #0
        sta GP+1
        jsr NAMEAT
        bcs @bad
        jsr OPENRD
        bcs @err
        lda #1
        sta SRCT
        stz SLN
        stz SLN+1
        ldx #14             ; ITS NAME, FOR MESSAGES
@c:     lda FNAME,x
        sta SNAMEF,x
        dex
        bpl @c
        lda FDRV
        sta SNAMEF+14
        rts
@bad:   jsr POPSRC
        lda #<M_INAME
        ldy #>M_INAME
        jmp ASMERR
@err:   pha                 ; (THE ERROR IS ON THE .INCLUDE LINE)
        phy
        jsr POPSRC
        ply
        pla
        jmp ASMERR
M_INAME: .byte ".INCLUDE NEEDS A FILE NAME",0

;---------------------------------------------------------------------
; AN INSTRUCTION.  OPP = ITS ENTRY IN OPTAB, OMASK ITS MODES
;---------------------------------------------------------------------
; OPW -> OPP/OMASK/BITNO.  C=1 IF NOT A MNEMONIC.  OPTAB IS IN ORDER OF
; NAME; OPIDX (BELOW) GIVES WHERE EACH ENTRY IS AND WHERE EACH LETTER STARTS
FINDOP: stz BITNO
        lda OPLEN
        cmp #3
        beq @s
        cmp #4              ; RMB0..BBS7
        bne @no
        lda OPW+3
        sec
        sbc #'0'
        cmp #8
        bcs @no
        sta BITNO
@s:     lda OPW
        sec
        sbc #'A'
        cmp #26
        bcs @no
        tax
        ldy OPF,x           ; THE FIRST ONE STARTING WITH THAT LETTER
        bmi @no
@e:     lda OPL,y
        sta OPP
        lda OPH,y
        sta OPP+1
        lda (OPP)
        cmp OPW             ; PAST THAT LETTER?
        bne @no
        phy
        ldy #1
        lda (OPP),y
        cmp OPW+1
        bne @nx
        iny
        lda (OPP),y
        cmp OPW+2
        bne @nx
        ply
        ldy #3              ; THE SAME LETTERS: THE MASK
        lda (OPP),y
        sta OMASK
        iny
        lda (OPP),y
        sta OMASK+1
        lda OPLEN           ; A BIT NUMBER ONLY FOR THE BIT ONES
        cmp #4
        beq @four
        lda OMASK+1
        bmi @no
        clc
        rts
@four:  lda OMASK+1
        bpl @no
        clc
        rts
@nx:    ply
        iny
        bra @e
@no:    sec
        rts
; MAKE OPIDX: EACH ENTRY'S ADDRESS (OPL/OPH) AND EACH LETTER'S FIRST (OPF)
OPINIT: ldx #25
        lda #$FF
@f:     sta OPF,x
        dex
        bpl @f
        lda #<OPTAB
        sta OPP
        lda #>OPTAB
        sta OPP+1
        ldy #0              ; ENTRY NUMBER
@e:     lda (OPP)
        beq @r
        lda OPP
        sta OPL,y
        lda OPP+1
        sta OPH,y
        lda (OPP)           ; THE FIRST OF ITS LETTER?
        sec
        sbc #'A'
        tax
        lda OPF,x
        bpl @nf
        tya
        sta OPF,x
@nf:    phy
        ldy #3              ; NEXT: 5 + THE NUMBER OF MODES
        lda (OPP),y
        jsr BITS
        sta TMP
        iny
        lda (OPP),y
        and #$7F
        jsr BITS
        clc
        adc TMP
        adc #5
        ply
        clc
        adc OPP
        sta OPP
        bcc @n
        inc OPP+1
@n:     iny
        bra @e
@r:     rts
        .bss
OPF:    .res 26
OPL:    .res 80
OPH:    .res 80
        .code
; THE NUMBER OF 1 BITS IN A
BITS:   ldx #0
@l:     lsr a
        bcc @n
        inx
@n:     cmp #0
        bne @l
        txa
        rts
; C=0 IF THE MNEMONIC HAS MODE A (THEN A = ITS OPCODE)
HASMODE:
        sta TMP
        tax                 ; ITS BIT
        lda #1
        sta TMP2
        stz TMP2+1
@s:     cpx #0
        beq @t
        asl TMP2
        rol TMP2+1
        dex
        bra @s
@t:     lda OMASK
        and TMP2
        bne @y
        lda OMASK+1
        and TMP2+1
        bne @y
        sec
        rts
@y:     ldx TMP             ; HOW MANY MODES BELOW IT -> WHICH OPCODE
        lda #1
        sta TMP2
        stz TMP2+1
        ldy #5
@b:     cpx #0
        beq @g
        lda OMASK
        and TMP2
        bne @i
        lda OMASK+1
        and TMP2+1
        beq @ni
@i:     iny
@ni:    asl TMP2
        rol TMP2+1
        dex
        bra @b
@g:     lda (OPP),y
        bit OMASK+1         ; RMB/SMB/BBR/BBS: + 16 * THE BIT
        bpl @r
        jsr BITOP
@r:     clc
        rts

INSTR:  jsr OPERAND         ; -> SMODE, OPVAL (OPFWD), OPVL2
        lda SMODE
        cmp #M_ZP           ; "ADDRESS" OPERANDS: ZERO PAGE OR NOT
        beq @adr
        cmp #M_ZPX
        beq @adr
        cmp #M_ZPY
        beq @adr
        cmp #M_IND
        bne :+
        jmp @ind
:
        cmp #M_IZX
        bne :+
        jmp @izx
:
        cmp #M_ZPR
        bne :+
        jmp @zpr
:
        lda SMODE           ; THE OTHERS AS THEY ARE
        jsr HASMODE
        bcc :+
        jmp @bad
:
        jsr EMIT
        lda SMODE
        cmp #M_IMM
        beq @b1
        cmp #M_IZY
        beq @b1
        jmp LEND
@b1:    jsr BYTEOK
        lda OPVAL
        jsr EMIT
        jmp LEND
@adr:   lda #M_REL          ; A BRANCH?
        jsr HASMODE
        bcs @zp
        ldx SMODE
        cpx #M_ZP
        beq :+
        jmp @bad
:
        jsr EMIT
        lda #2
        jsr RELOFF
        jsr EMIT
        jmp LEND
@zp:    lda OPFWD           ; ZERO PAGE IF IT IS KNOWN TO FIT
        bne @abs
        lda OPVAL+1
        bne @abs
        lda SMODE
        jsr HASMODE
        bcs @abs
        jsr EMIT
        lda OPVAL
        jsr EMIT
        jmp LEND
@abs:   lda SMODE           ; ZP -> ABS (+3)
        clc
        adc #3
        jsr HASMODE
        bcs @zp2
        jsr EMIT
        lda OPVAL
        jsr EMIT
        lda OPVAL+1
        jsr EMIT
        jmp LEND
@zp2:   lda SMODE           ; NO ABSOLUTE FORM: ZERO PAGE AFTER ALL
        jsr HASMODE
        bcc :+
        jmp @bad
:
        jsr EMIT
        jsr BYTEOK
        lda OPVAL
        jsr EMIT
        jmp LEND
@ind:   lda #M_IND          ; (ADDR): JMP (ABS), ELSE (ZP)
        jsr HASMODE
        bcs @zpi
        jsr EMIT
        lda OPVAL
        jsr EMIT
        lda OPVAL+1
        jsr EMIT
        jmp LEND
@zpi:   lda #M_ZPI
        jsr HASMODE
        bcs @bad
        jsr EMIT
        jsr BYTEOK
        lda OPVAL
        jsr EMIT
        jmp LEND
@izx:   lda #M_IAX          ; (ADDR,X): JMP (ABS,X), ELSE (ZP,X)
        jsr HASMODE
        bcs @izx2
        jsr EMIT
        lda OPVAL
        jsr EMIT
        lda OPVAL+1
        jsr EMIT
        jmp LEND
@izx2:  lda #M_IZX
        jsr HASMODE
        bcs @bad
        jsr EMIT
        jsr BYTEOK
        lda OPVAL
        jsr EMIT
        jmp LEND
@zpr:   lda #M_ZPR          ; BBR/BBS ZP,TARGET
        jsr HASMODE
        bcs @bad
        jsr EMIT
        jsr BYTEOK
        lda OPVAL
        jsr EMIT
        lda OPVL2
        sta OPVAL
        lda OPVL2+1
        sta OPVAL+1
        lda #3
        jsr RELOFF
        jsr EMIT
        jmp LEND
@bad:   lda #<M_MODE
        ldy #>M_MODE
        jmp ASMERR
M_MODE: .byte "THAT OPCODE CAN'T HAVE THAT KIND OF OPERAND",0
; EMIT FOR THE BIT OPS: OPCODE + 16*BIT
BITOP:  pha
        lda BITNO
        asl a
        asl a
        asl a
        asl a
        sta TMP
        pla
        clc
        adc TMP
        rts
; THE OPERAND MUST FIT IN A BYTE (PASS 2)
BYTEOK: lda OPVAL+1
        beq @r
        jsr P2BIG
@r:     rts
; BRANCH OFFSET TO OPVAL FROM PC+A (+ WHAT IS ALREADY OUT) -> A
RELOFF: clc                 ; THE ADDRESS AFTER THE INSTRUCTION
        adc LPC
        sta TMP
        lda LPC+1
        adc #0
        sta TMP+1
        sec
        lda OPVAL
        sbc TMP
        sta TMP
        lda OPVAL+1
        sbc TMP+1
        sta TMP+1
        lda PASS            ; (ONLY CHECKED IN PASS 2)
        cmp #2
        bne @ok
        lda TMP+1           ; -128..127?
        beq @pos
        cmp #$FF
        bne @far
        lda TMP
        bmi @ok
        bra @far
@pos:   lda TMP
        bpl @ok
@far:   lda #<M_FAR
        ldy #>M_FAR
        jmp ASMERR
@ok:    lda TMP
        rts
M_FAR:  .byte "THE BRANCH IS TOO FAR (-128 TO +127 BYTES)",0

; THE OPERAND -> SMODE (AS WRITTEN: IMP IMM ZP ZPX ZPY IND IZX IZY ZPR),
; OPVAL, OPFWD (NOT KNOWN TO FIT IN A BYTE YET), OPVL2 (BBR/BBS)
OPERAND:
        stz OPVAL
        stz OPVAL+1
        stz OPFWD
        jsr SKIPSP
        bne :+
        jmp @imp
:
        cmp #';'
        bne :+
        jmp @imp
:
        jsr UPPER           ; "A" ALONE
        cmp #'A'
        bne @1
        ldx PI
        lda ALB+1,x
        bne :+
        jmp @imp
:
        cmp #' '
        bne :+
        jmp @imp
:
        cmp #';'
        bne :+
        jmp @imp
:
@1:     jsr PEEK
        cmp #'#'
        bne @2
        jsr PNEXT
        jsr OPEXPR
        lda #M_IMM
        jmp @set
@2:     cmp #'('
        bne @3
        jsr PNEXT
        jsr OPEXPR
        jsr PEEK
        cmp #','
        beq @ix
        cmp #')'
        beq :+
        jmp @bad
:
        jsr PNEXT
        jsr PEEK
        cmp #','
        bne @ind
        jsr PNEXT
        jsr REGY
        lda #M_IZY
        bra @set
@ind:   lda #M_IND
        bra @set
@ix:    jsr PNEXT
        jsr REGX
        jsr PEEK
        cmp #')'
        bne @bad
        jsr PNEXT
        lda #M_IZX
        bra @set
@3:     jsr OPEXPR          ; ADDR, ADDR,X  ADDR,Y  ZP,TARGET
        jsr PEEK
        cmp #','
        bne @zp
        jsr PNEXT
        jsr PEEK
        jsr UPPER
        cmp #'X'
        bne @y
        jsr ISREG
        bcs @two
        lda #M_ZPX
        bra @set
@y:     cmp #'Y'
        bne @two
        jsr ISREG
        bcs @two
        lda #M_ZPY
        bra @set
@two:   lda OPVAL           ; BBR/BBS: A SECOND EXPRESSION
        pha
        lda OPVAL+1
        pha
        lda OPFWD
        pha
        jsr EXPR
        lda EVAL
        sta OPVL2
        lda EVAL+1
        sta OPVL2+1
        pla
        sta OPFWD
        pla
        sta OPVAL+1
        pla
        sta OPVAL
        lda #M_ZPR
        bra @set
@zp:    lda #M_ZP
        bra @set
@imp:   lda #M_IMP
@set:   sta SMODE
        rts
@bad:   lda #<M_OPND
        ldy #>M_OPND
        jmp ASMERR
M_OPND: .byte "THE OPERAND CAN'T BE READ",0
OPEXPR: jsr EXPR
        lda EVAL
        sta OPVAL
        lda EVAL+1
        sta OPVAL+1
        lda EUND
        ora EFWD
        sta OPFWD
        rts
; X OR Y AT PI (NOTHING OF A NAME AFTER IT): C=0 YES
ISREG:  ldx PI
        lda ALB+1,x
        jsr UPPER
        jsr NAMECH
        bcs @no
        jsr PNEXT
        clc
        rts
@no:    sec
        rts
REGX:   jsr PEEK
        jsr UPPER
        cmp #'X'
        bne REGBAD
        jsr ISREG
        bcs REGBAD
        rts
REGY:   jsr PEEK
        jsr UPPER
        cmp #'Y'
        bne REGBAD
        jsr ISREG
        bcs REGBAD
        rts
REGBAD: lda #<M_OPND
        ldy #>M_OPND
        jmp ASMERR

;=====================================================================
; ERRORS: THE MESSAGE (A/Y), WHERE IT WAS, THEN BACK TO THE EDITOR WITH
; THE CURSOR ON THE LINE (OR ON THE .INCLUDE OR MACRO CALL IT CAME FROM)
;=====================================================================
ASMERR: stz ERRNM
ASMERRN:
        sta MP
        sty MP+1
        ldx #0              ; THE MESSAGE
        ldy #0
@m:     lda (MP),y
        beq @n
        sta ERRBUF,x
        inx
        iny
        bra @m
@n:     ldy #0              ; AND A NAME AFTER IT
@nm:    lda ERRNM,y
        beq @w
        sta ERRBUF,x
        inx
        iny
        bra @nm
@w:     lda SDEP            ; NOT IN THE TEXT ITSELF: SAY WHERE
        bne :+
        jmp @e
:
        lda SRCT
        cmp #1
        bne @mac
        ldy #0              ; " (IN B:NAME, LINE N)"
@i1:    lda M_IN,y
        beq @i2
        sta ERRBUF,x
        inx
        iny
        bra @i1
@i2:    lda SNAMEF+14
        ora #$40
        sta ERRBUF,x
        inx
        lda #':'
        sta ERRBUF,x
        inx
        ldy #0
@i3:    lda SNAMEF,y
        beq @ln
        sta ERRBUF,x
        inx
        iny
        cpy #14
        bne @i3
        bra @ln
@mac:   ldy #0              ; " (IN MACRO NAME, LINE N)"
@k1:    lda M_INM,y
        beq @k2
        sta ERRBUF,x
        inx
        iny
        bra @k1
@k2:    lda MSYM
        sta TP
        lda MSYM+1
        sta TP+1
        ldy #S_LEN
        lda (TP),y
        sta TMP
        ldy #S_NAME
@k3:    lda (TP),y
        sta ERRBUF,x
        inx
        iny
        dec TMP
        bne @k3
@ln:    ldy #0
@l1:    lda M_LINE,y
        beq @l2
        sta ERRBUF,x
        inx
        iny
        bra @l1
@l2:    lda SLN
        sta TMP
        lda SLN+1
        sta TMP+1
        phx
        jsr NUMSTR
        plx
        ldy #0
@l3:    lda NUMB,y
        beq @l4
        sta ERRBUF,x
        inx
        iny
        bra @l3
@l4:    lda #')'
        sta ERRBUF,x
        inx
@e:     stz ERRBUF,x
        lda KGMODE          ; (^KG: JUST THE MESSAGE)
        beq @as
        stz KGMODE
        ldx MAINSP
        txs
        jmp KGERR
@as:    ldx ERRSP           ; (OUT OF WHEREVER WE WERE)
        txs
        stz SYMOK
        jsr OUTABORT
        lda SDEP            ; THE LINE IN THE TEXT
        beq @top
        stz SDEP            ; (THE FIRST FRAME HAS THE TEXT'S LINE)
        jsr FRAMEP
        ldy #1
        lda (TP),y
        sta SLN
        iny
        lda (TP),y
        sta SLN+1
@top:   ldx #16             ; THE EDITOR'S NAME BACK
@k:     lda ESAVE,x
        sta FNAME,x
        dex
        bpl @k
        jsr DOSCLR
        lda SLN             ; (SLN IS 1-BASED)
        sec
        sbc #1
        sta TMP
        lda SLN+1
        sbc #0
        sta TMP+1
        bcs @g
        stz TMP
        stz TMP+1
@g:     jsr GOLINE
        lda #<ERRBUF
        ldy #>ERRBUF
        jsr SETMSG
        jsr FULLSCR
        jmp MAIN
M_IN:   .byte " (IN ",0
M_INM:  .byte " (IN MACRO ",0
M_LINE: .byte ", LINE ",0
; A DISK ERROR WHILE ASSEMBLING (READING AN .INCLUDE, WRITING THE CODE)
ASMDERR:
        lda #<M_DISK
        ldy #>M_DISK
        jmp ASMERR
