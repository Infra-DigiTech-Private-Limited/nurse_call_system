; WITH INFINITE BEEPS AND DEFINED NUMBER OF BEEPS[BUZTY:02 CONTINUEOUS BEEP & 01 DEFINED NUMBER OF BEEPS EQUATION (BEEPNO:4,5,6 etc)
; 26 BEDS (29-11-25)
; WITH BEEP MUTE ON PIN ON 27


BUZTY:	EQU	01		;01 DEFINED NUMBERS   02 CONTINEOUS

DS1307W:	EQU	0D0H
DS1307R:	EQU	0D1H

MAXNO:	EQU	18 ; NO OF ROOMS +1
BEEPNO:	EQU	06
BEPDLY:	EQU	02AH
SCL:	EQU	0A7H
SDA:	EQU	0A6H

STS:	EQU	030H	
TMESLT:	EQU	030H+30

TCNTL:	EQU	070H
TCNTH:	EQU	071H
MEM1:	EQU	072H
MEM2:	EQU	073H
MEM3:	EQU	074H
MEM4:	EQU	075H
MEM5:	EQU	076H
MEM6:	EQU	077H

DROW:	EQU	078H
DOT:	EQU	079H
SECS:	EQU	07AH
MINS:	EQU	07BH
HRS:	EQU	07CH

BYTECNT:	EQU	07CH
BITCNT:	EQU	07DH


;BITS
BFLG:	EQU	04
BLKFLG:	EQU	05
STFLG:	EQU	06
TBFLG:	EQU	07
BRDFLG:	EQU	08
ROWFLG:	EQU	09
MOVFLG:	EQU	010

BIT1:	EQU	011
BIT2:	EQU	012
BIT3:	EQU	013
BIT4:	EQU	014
BIT5:	EQU	015
BIT6:	EQU	016
BIT7:	EQU	017
BIT8:	EQU	018
BIT9:	EQU	019
BIT10:	EQU	020

BIT11:	EQU	021
BIT12:	EQU	022
BIT13:	EQU	023
BIT14:	EQU	024
BIT15:	EQU	025
BIT16:	EQU	026
BIT17:	EQU	027
BIT18:	EQU	028
BIT19:	EQU	029
BIT20:	EQU	030
BIT21:	EQU	031
BIT22:	EQU	032
BIT23:	EQU	033
BIT24:	EQU	034
BIT25:	EQU	035
BIT26:	EQU	036


BIT0:	EQU	037
HMFLG:	EQU	038
DFLG:	EQU	039
SQW:	EQU	040
TMFLG:	EQU	041


LASTREAD:	EQU	042
_2W_BUSY:	EQU	043
BUS_FLT:	EQU	044
ACKS:		EQU	045
BEPOFF:		EQU	046
RSTFLG:		EQU	047

       	ORG	00
	LJMP	50H
 	ORG     0BH
	LJMP	ISR
	ORG	050H
	LJMP	100H
	ORG	100H
	CLR	063H
	CLR	TMFLG
	MOV	02DH,#150
	CLR	TBFLG
	CLR	EA
	CLR	BIT1
	CLR	BIT2
	CLR	DFLG
	SETB	SQW
	CLR	BRDFLG		
	MOV	TMOD,#022H
	MOV	TCON,#11010010B
	MOV	SCON,#01010010B
	MOV	TH1,#230   ;48  ;230  ;4  ;9   ;43		;FOR 600BPS 204
	MOV	TH0,#05H
	MOV	TL0,#05H
	CLR	ROWFLG
	CLR	RSTFLG
	SETB	PT0 
	SETB	ET0
	SETB	TR0
	SETB	TR1
	SETB	P0.3
	CLR	BLKFLG
	CLR	BIT1
	CLR	BIT2
	CLR	BIT3
	CLR	BIT4
	CLR	BIT5
	CLR	BIT6
	CLR	BIT7
	CLR	BIT8
	CLR	P1.3
	CLR	P2.5
	CLR	P1.5
	CLR	BEPOFF
	MOV	DOT,#01
	MOV	R0,#TMESLT
	MOV	R1,#STS
	MOV	B,#026
FIIR0:	MOV	@R0,#00
	MOV	@R1,#00
	INC	R0
	INC	R1
	DJNZ	B,FIIR0

XX:	CLR	EA
	SETB	P0.3

	LCALL	CLEAR
	LCALL	OSC_CONTROL	
	LCALL	SQW_CONTROL_1HZ
	LCALL	ADELAY
	LCALL	ADELAY
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2

	CLR	BIT1
	CLR	BIT2
	CLR	BIT3
	CLR	BIT4
	CLR	BIT5
	CLR	BIT6
	CLR	BIT7
	CLR	BIT8
	CLR	BIT9
	CLR	BIT10
	CLR	BIT11
	CLR	BIT12
	CLR	BIT13
	CLR	BIT14
	CLR	BIT15
	CLR	BIT16
	CLR	BIT17
	CLR	BIT18
	CLR	BIT19
	CLR	BIT20
	CLR	BIT21
	CLR	BIT22
	CLR	BIT23
	CLR	BIT24
	CLR	BIT25
	CLR	BIT26


	CLR	EA
	LCALL	READ_CLOCK
	SETB	EA

;	LCALL	DISTME

	MOV	TCNTL,#0FFH
	MOV	TCNTH,#015H

HHY:	JB	P1.0,NPMD
;	LJMP	PMDE

NPMD:	SETB	EA
	JB	P2.6,NMBEP
	LCALL	LCDY
	LCALL	LCDY
	JB	P2.6,NMBEP
	SETB	BEPOFF
NMBEP:	LCALL	DECTC
	LCALL	CHKBIT
	LCALL	CMEM
	LJMP	NPMD

PMDE:	SETB	DFLG
	CLR	BFLG
	CLR	HMFLG
	LCALL	CLEAR
	SETB	EA
	MOV	HRS,#00
	MOV	MINS,#00
CP12:	LCALL	DISTME
KK:	JNB	P1.0,$
	LCALL	DELAY
	JNB	P1.0,KK
	PUSH	030H
	MOV	030H,#0255
		
CP11:	MOV	B,#030
CP10:	LCALL	LCDY
	JNB	P1.0,CHMH
	JNB	P1.1,INCTME
	DJNZ	B,CP10
	CPL	BFLG
	LCALL	DISTME
	DJNZ	030H,CP11
	POP	030H
	CLR	DFLG
	MOV	A,HRS
	MOV	B,#010
	DIV	AB
	SWAP	A
	ORL	A,B
	MOV	HRS,A


	MOV	A,MINS
	MOV	B,#010
	DIV	AB
	SWAP	A
	ORL	A,B
	MOV	MINS,A
	LCALL	STORE_RTC
	LJMP	NPMD

CHMH:	JNB	P1.0,$
	LCALL	DELAY
	JNB	P1.0,CHMH
	CPL	HMFLG
	CLR	BFLG
	MOV	030H,#0255
	LJMP	CP12

INCTME:	JNB	HMFLG,INCM
	INC	HRS
	MOV	A,HRS
	CJNE	A,#024,N24
	MOV	HRS,#0
N24:	CLR	BFLG
	LCALL	DISTME
;	LCALL	ADELAY
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2

	MOV	030H,#0255
	LJMP	CP11
INCM:	INC	MINS
	MOV	A,MINS
	CJNE	A,#060,N60
	MOV	MINS,#00
N60:	CLR	BFLG
	LCALL	DISTME
;	LCALL	ADELAY

	LCAll	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2

	MOV	030H,#0255
	LJMP	CP11




DECTC:	MOV	A,TCNTL
	CLR	C
	SUBB	A,#01
	MOV	TCNTL,A
	MOV	A,TCNTH
	SUBB	A,#00
	MOV	TCNTH,A
	MOV	A,TCNTL
	CJNE	A,#00,NT0
	MOV	A,TCNTH
	CJNE	A,#00,NT0
	
	CLR	EA
	LCALL	READ_CLOCK
;	SETB	EA
	JB	TMFLG,JKK
	LCALL	MOVDOT

JKK:	SETB	EA
	MOV	TCNTL,#0FFH
	MOV	TCNTH,#015H
NT0:	RET


MOVDOT:	MOV	A,DOT
	CJNE	A,#01,ND01
	MOV	R2,#'.'
	MOV	R1,#' '
	MOV	R3,#' '
	MOV	R4,#' '
	LCALL	LDR2
	MOV	DOT,#02
	RET


ND01:	CJNE	A,#02,ND02
	MOV	R2,#'*'
	MOV	R1,#' '
	MOV	R3,#' '
	MOV	R4,#' '
	LCALL	LDR2
	MOV	DOT,#03
	RET

ND02:	CJNE	A,#03,ND03
	MOV	R2,#'+'
	MOV	R1,#' '
	MOV	R3,#' '
	MOV	R4,#' '
	LCALL	LDR2
	MOV	DOT,#04
	RET

ND03:	MOV	R2,#' '
	MOV	R1,#' '
	MOV	R3,#' '
	MOV	R4,#' '
	LCALL	LDR2
	MOV	DOT,#01
	RET











CLEAR:	MOV	MEM1,#00
	MOV	MEM2,#00
	MOV	MEM3,#00
	MOV	MEM4,#00
	MOV	MEM5,#00
	MOV	MEM6,#00
	LCALL	LD50
	RET

DISTME:
	MOV	A,MINS
	JNB	DFLG,ND10
	MOV	B,#010
	DIV	AB
	SWAP	A
	ORL	A,B

ND10:	PUSH	A
	ANL	A,#0F0H
	SWAP	A
	ADD	A,#030H
	MOV	R1,A
	POP	A
	ANL	A,#0FH
	ADD	A,#030H
	MOV	R2,A

	MOV	A,(HRS)

	JB	DFLG,NCC
	PUSH	R1
	LCALL	DOAMPM
	POP	R1
	LJMP	ND101
NCC:	MOV	B,#010
	DIV	AB
	SWAP	A
	ORL	A,B

ND101:	PUSH	A

	ANL	A,#0F0H
	SWAP	A
	ADD	A,#030H
	MOV	R3,A
	POP	A
	ANL	A,#0FH
	ADD	A,#030H
	MOV	R4,A
	JNB	DFLG,LDR2
	JB	HMFLG,CMIN
	JNB	BFLG,LDR2
	MOV	R2,#' '
	MOV	R1,#' '
	LJMP	LDR2
CMIN:	JNB	BFLG,LDR2
	MOV	R3,#' '
	MOV	R4,#' '
	LJMP	LDR2

LDR2:	MOV	A,R2
	CLR	EA
	PUSH	R1
	LCALL	RDCODE
	POP	R1
	MOV	R0,#080H
	MOV	@R0,DPL
	INC	R0
	MOV	@R0,DPH

	MOV	A,R1
	LCALL	RDCODE
	MOV	R0,#082H
	MOV	@R0,DPL
	INC	R0
	MOV	@R0,DPH

	MOV	A,R4
	LCALL	RDCODE
	MOV	R0,#084H
	MOV	@R0,DPL
	INC	R0
	MOV	@R0,DPH

	MOV	A,R3
	LCALL	RDCODE
	MOV	R0,#086H
	MOV	@R0,DPL
	INC	R0
	MOV	@R0,DPH
	SETB	EA
	RET








DOAMPM: CJNE	A,#00,SCRFW
	MOV	A,#012H
SCRHE:	RET
SCRFW:	MOV	B,A
	CLR	C
	SUBB	A,#013H
	JNC	SCRHE1
	MOV	A,B
	RET
SCRHE1:	MOV	A,B
	LCALL	CONVRT
	CLR	C
	SUBB	A,#012
	LCALL	BBCD
	RET





BBCD:	MOV	 B,#10
	DIV	 AB
	SWAP	 A
	ADD	 A,B
	RET



CONVRT:	PUSH	A
	ANL	A,#0FH
	MOV	R1,A
	POP	A
	SWAP	A
	ANL	A,#0FH
	MOV	B,#010
	MUL	AB
	ADD	A,R1
	RET


RDCODE:	MOV	DPTR,#CHRSET
	MOV	R1,#00
	MOV	R5,#037+26+32
	MOV	B,A
NCP:	MOV	A,#0
	MOVC	A,@A+DPTR
	CJNE	A,B,NABS
	LJMP	CGOT
NABS:	INC	DPTR
	INC	R1
	DJNZ	R5,NCP
	RET
CGOT:	MOV	A,R1
	MOV	B,#07
	MUL	AB
	MOV	DPTR,#CDATA
	ADD	A,DPL
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	RET	
	
ISR:	CLR	EA
	PUSH	PSW
	DJNZ	02DH,ENDPTR
	LJMP	DODIS

ENDPTR:	LJMP	ENDPT

DODIS:	MOV	02DH,#010 ;65	;65
MOVP:	PUSH	A
 	PUSH	R0
	PUSH	B
	PUSH	DPH
	PUSH	DPL
	PUSH	R1
	SETB	P0.4
DSON:	MOV	A,#030
	DJNZ	A,$

	DJNZ	BEPDLY,AAA7
	MOV	BEPDLY,#0200
	LJMP	BBB7
AAA7:	LJMP	NRCHK

BBB7:
	MOV	A,MEM1
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP1
	MOV	MEM1,#00

	MOV	A,MEM2
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP1

	MOV	MEM2,#00
	MOV	A,MEM3
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP1
	MOV	MEM3,#00

	MOV	A,MEM4
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP1

	MOV	MEM4,#00
	MOV	A,MEM5
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP1

	MOV	MEM5,#00
	MOV	A,MEM6
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP1
	MOV	MEM6,#0

BEP1:	MOV	A,MEM1
	CJNE	A,#00,BEP

	MOV	A,MEM2
	CJNE	A,#00,BEP
	MOV	A,MEM3
	CJNE	A,#00,BEP
	MOV	A,MEM4
	CJNE	A,#00,BEP
	MOV	A,MEM5
	CJNE	A,#00,BEP
	MOV	A,MEM6
	CJNE	A,#00,BEP


	CLR	P2.5
	LJMP	NRCHK
	
BEP:	JNB	BEPOFF,CPLBEP
	CLR	P2.5
	LJMP	NRCHK	
CPLBEP:	MOV	A,#BUZTY
	CJNE	A,#02,NRCHK
	CPL	P2.5
NRCHK:	MOV	A,DROW
NS371:	LCALL	DISROW
	LCALL	ENBTIP
	INC	DROW
	MOV	A,DROW
	CJNE	A,#07,N88
	MOV	DROW,#0
N88:;	LJMP	HNN


	MOV	B,#08
	MOV	A,#00
RD1:	LCALL	READ1
	JB	BIT0,N99
	MOV	R0,#TMESLT	
	PUSH	A
	ADD	A,R0
	MOV	R0,A
	MOV	A,@R0
	INC	A
	MOV	@R0,A
	LJMP	N991	

N99:	MOV	R0,#TMESLT
	PUSH	A
	ADD	A,R0
	MOV	R0,A
	MOV	A,@R0
	CJNE	A,#00,N992
	LJMP	N991

N992:	POP	A
	PUSH	A
	LCALL	SETBIT
	
N991:	POP	A
	INC	A
	DJNZ	B,RD1

	MOV	B,#08
RD2:	LCALL	READ2
	JB	BIT0,N299
	MOV	R0,#TMESLT	
	PUSH	A
	ADD	A,R0
	MOV	R0,A
	MOV	A,@R0
	INC	A
	MOV	@R0,A
	LJMP	N2991	

N299:	MOV	R0,#TMESLT
	PUSH	A
	ADD	A,R0
	MOV	R0,A
	MOV	A,@R0
	CJNE	A,#00,N2992
	LJMP	N2991

N2992:	POP	A
	PUSH	A
	LCALL	SETBIT
N2991:	POP	A
	INC	A
	DJNZ	B,RD2

;	LJMP	DDFE
;7,12,13,14,15,16,17,23,24,25

	MOV	C,P1.7
	MOV	BIT0,C
	LCALL	SCBIT

	MOV	C,P3.2
	MOV	BIT0,C
	LCALL	SCBIT
	
	MOV	C,P3.3
	MOV	BIT0,C
	LCALL	SCBIT
	
	MOV	C,P3.4
	MOV	BIT0,C
	LCALL	SCBIT
	
	MOV	C,P3.5
	MOV	BIT0,C
	LCALL	SCBIT

	MOV	C,P3.6
	MOV	BIT0,C
	LCALL	SCBIT

	MOV	C,P3.7
	MOV	BIT0,C
	LCALL	SCBIT
	
	MOV	C,P2.2
	MOV	BIT0,C
	LCALL	SCBIT
	
	MOV	C,P2.3
	MOV	BIT0,C
	LCALL	SCBIT
	
	MOV	C,P2.4
	MOV	BIT0,C
	LCALL	SCBIT



HNN:	POP	R1
	POP	DPL
	POP	DPH
	POP	B
	POP	R0
	POP	A
ENDPT:	POP	PSW
	SETB	EA
	RETI



SNDASC:	PUSH	034H
	MOV	B,A
	ANL	A,#0F0H
	SWAP	A
	MOV	034H,A
	CLR	C
	SUBB	A,#0AH
	JC	NUM
	MOV	A,034H
	ADD	A,#055
	LJMP	COMS
NUM:	MOV	A,034H
	ADD	A,#030H
COMS:	LCALL	SNDTA

	MOV	A,B
	ANL	A,#0FH
	MOV	034H,A
	CLR	C
	SUBB	A,#0AH
	JC	NUM1
	MOV	A,034H
	ADD	A,#055
	LJMP	COMS1
NUM1:	MOV	A,034H
	ADD	A,#030H
COMS1:	LCALL	SNDTA
	MOV	A,#' '
	LCALL	SNDTA
	POP	034H
	RET








CMEM:	MOV	A,MEM1
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP2
	MOV	MEM1,#00

	MOV	A,MEM2
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP2

	MOV	MEM2,#00
	MOV	A,MEM3
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP2
	MOV	MEM3,#00

	MOV	A,MEM4
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP2
	MOV	MEM4,#00
	MOV	A,MEM5
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP2

	MOV	MEM5,#00
	MOV	A,MEM6
	CLR	C
	SUBB	A,#MAXNO
	JC	BEP2
	MOV	MEM6,#0
BEP2:	RET

















SCBIT:	JB	BIT0,N399
	MOV	R0,#TMESLT	
	PUSH	A
	ADD	A,R0
	MOV	R0,A
	MOV	A,@R0
	INC	A
	MOV	@R0,A
	LJMP	N3991	

N399:	MOV	R0,#TMESLT
	PUSH	A
	ADD	A,R0
	MOV	R0,A
	MOV	A,@R0
	CJNE	A,#00,N3992
	LJMP	N3991

N3992:	POP	A
	PUSH	A
	LCALL	SETBIT
	
N3991:	POP	A
	INC	A
	RET





SETBIT:	CLR	C
	PUSH	A
	CLR	C
	SUBB	A,#MAXNO
	JC	CMPA
	POP	A
	RET

CMPA:	POP	A
	CJNE	A,#0,NAV0
	SETB	BIT1
	RET
NAV0:	CJNE	A,#01,NAV1
	SETB	BIT2
	RET

NAV1:	CJNE	A,#02,NAV2
	SETB	BIT3
	RET

NAV2:	CJNE	A,#03,NAV3
	SETB	BIT4
	RET

NAV3:	CJNE	A,#04,NAV4
	SETB	BIT5
	RET

NAV4:	CJNE	A,#05,NAV5
	SETB	BIT6
	RET

NAV5:	CJNE	A,#06,NAV6
	SETB	BIT7
	RET

NAV6:	CJNE	A,#07,NAV7
	SETB	BIT8


NAV7:	CJNE	A,#08,NAV8
	SETB	BIT9
	RET
NAV8:	CJNE	A,#09,NAV9
	SETB	BIT10
	RET

NAV9:	CJNE	A,#010,NAV10
	SETB	BIT11
	RET

NAV10:	CJNE	A,#011,NAV11
	SETB	BIT12
	RET

NAV11:	CJNE	A,#012,NAV12
	SETB	BIT13
	RET

NAV12:	CJNE	A,#013,NAV13
	SETB	BIT14
	RET

NAV13:	CJNE	A,#014,NAV14
	SETB	BIT15
	RET

NAV14:	CJNE	A,#015,NAV15
	SETB	BIT16
	RET
NAV15:	CJNE	A,#016,NAV16
	SETB	BIT17
	RET
NAV16:	CJNE	A,#017,NAV17
	SETB	BIT18
	RET

NAV17:	CJNE	A,#018,NAV18
	SETB	BIT19
	RET

NAV18:	CJNE	A,#019,NAV19
	SETB	BIT20
	RET

NAV19:	CJNE	A,#020,NAV20
	SETB	BIT21
	RET

NAV20:	CJNE	A,#021,NAV21
	SETB	BIT22
	RET

NAV21:	CJNE	A,#022,NAV22
	SETB	BIT23
	RET

NAV22:	CJNE	A,#023,NAV23
	SETB	BIT24
	RET
NAV23:	CJNE	A,#024,NAV24
	SETB	BIT25
	RET

NAV24:	CJNE	A,#025,NAV25
	SETB	BIT26
	RET

NAV25:	CJNE	A,#026,NAV26
	;SETB	BIT27
NAV26:	RET






















































	










READ1:	CLR	P1.3
	CLR	P1.5
	MOV	C,A.0
	MOV	P1.0,C

	MOV	C,A.1
	MOV	P1.1,C
	MOV	C,A.2
	MOV	P1.2,C
	NOP
	NOP
	NOP
	NOP

	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP



	MOV	C,P1.6
	MOV	BIT0,C
	RET



READ2:	CLR	P1.5
	CLR	P1.3
	MOV	C,A.0
	MOV	P1.0,C
	MOV	C,A.1
	MOV	P1.1,C
	MOV	C,A.2
	MOV	P1.2,C
	NOP
	NOP
	NOP
	NOP
	MOV	C,P1.4
	MOV	BIT0,C
	RET


ENBTIP:	MOV	A,DROW
	LCALL	OUT138
	RET

DISROW:	LCALL	SHT4
	MOV	02EH,#0
	MOV	02FH,#04
PUSHB:	LCALL	RDBYTE
	LCALL	RDBY
	LCALL	SHT
	INC	02EH	
	DJNZ	02FH,PUSHB
	LCALL	SHT4

	MOV	02FH,#04
PUSHB1:	LCALL	RDBYTE
	LCALL	RDBY
	LCALL	SHT
	INC	02EH	
	DJNZ	02FH,PUSHB1
	LCALL	SHT4
	
	MOV	02FH,#04
PUSHB2:	LCALL	RDBYTE
	LCALL	RDBY
	LCALL	SHT
	INC	02EH	
	DJNZ	02FH,PUSHB2

	LCALL	SHT4


	MOV	02FH,#04
PUSHB13:
	LCALL	RDBYTE
	LCALL	RDBY
	LCALL	SHT
	INC	02EH	
	DJNZ	02FH,PUSHB13
	LCALL	SHT4
	MOV	02FH,#04
PUSHB12:	
	LCALL	RDBYTE
	LCALL	RDBY
	LCALL	SHT
	INC	02EH
	DJNZ	02FH,PUSHB12
	LCALL	SHT4

	MOV	02FH,#04
PUSHB22:
	LCALL	RDBYTE
	LCALL	RDBY
	LCALL	SHT
	INC	02EH
	DJNZ	02FH,PUSHB22

UUU:	CLR	P0.3
	NOP
	NOP
	NOP
	NOP	
	SETB	P0.3
	RET


RCVDTA:	JNB	RI,$
	CLR	RI
	MOV	A,SBUF
	RET

SNDTA:	JNB	TI,$
	CLR	TI
	MOV	SBUF,A
	RET
	
DELAY:	PUSH	PSW
        MOV     R3,#082
	DJNZ	R3,$
	POP	PSW
	RET	
	
DELAY1:	PUSH	PSW
        MOV     R3,#0120
	DJNZ	R3,$
	POP	PSW
	RET	
	
DELAYD:	MOV	R3,#26 ;34
DELAYD1:
	DJNZ	R3,DELAYD1
	RET	

DELAY2:	PUSH	PSW
	MOV	R4,#065H
DELAY3: LCALL	DELAY
;	LCALL	DISP
	DJNZ	R4,DELAY3
	POP	PSW
	RET	


ADCD:	PUSH	A
	MOV	A,#02
PADCDY:	LCALL	LCDY
	DJNZ	A,PADCDY
	POP	A
	RET

LCDY:	PUSH	A
	MOV	A,#0FFH
LCDY1:	NOP
	DJNZ	A,LCDY1
	POP	A
	RET	

LCDY2:	PUSH	A
	MOV	A,#0100		;*******************
PADY:	LCALL	LCDY
	DJNZ	A,PADY
	POP	A
	RET

ADELAY:	PUSH	B
	MOV	B,#040		;CHANGE HERE IF DELAY IS MORE
AD2:	LCALL	LCDY2
	DJNZ	B,AD2
	POP	B
	RET

OUT138:	MOV	C,A.0
	MOV	P0.0,C
	MOV	C,A.1
	MOV	P0.1,C
	MOV	C,A.2
	MOV	P0.2,C
	CLR	P0.4
	RET


ALTA:	MOV	DPTR,#RCODE
	MOVC	A,@A+DPTR
	RET






RDBYTE:	MOV	A,02EH
	ADD	A,A
	ADD	A,#080H
	MOV	R0,A
	MOV	A,@R0	
	MOV	DPL,A
	INC	R0
	MOV	A,@R0
	MOV	DPH,A
	RET

RDBY:	MOV	A,DROW
	ADD	A,DPL
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,#0
	MOV	DPH,A
	MOV	A,#00
	MOVC	A,@A+DPTR
	RET
	
SHT:	PUSH	A
	MOV	R1,#05
	CLR	P0.6
LRR:	MOV	C,A.3
	MOV	P0.5,C
	SETB	P0.6
	CLR	P0.6
	RR	A
	DJNZ	R1,LRR
	POP	A
	RET

SHT4:	PUSH	A
	MOV	R1,#04
	CLR	P0.6
LRRW:	MOV	C,A.3
	CLR	C
	MOV	P0.5,C
	SETB	P0.6
	CLR	P0.6
	RR	A
	DJNZ	R1,LRRW
	POP	A
	RET

LD50:	CLR	EA

;	LCALL	CHK26

RDC:	MOV	B,#06
	MOV	R1,#MEM1
MOVB:	PUSH	R1
	PUSH	B
	MOV	A,@R1
	LCALL	RDCD
	POP	B
	MOV	A,B
	DEC	A
	PUSH	B
	MOV	B,#08
	MUL	AB
	ADD	A,#080H
	MOV	R0,A
	PUSH	R1
	MOV	A,R4
	LCALL	MOVR0
	MOV	A,R3
	LCALL	MOVR0
	MOV	A,R2
	LCALL	MOVR0
	POP	R1
	MOV	A,R1
	LCALL	MOVR0
	POP	B
	POP	R1
	INC	R1
	DJNZ	B,MOVB
	RET



CHK26:	CLR	EA

	MOV	R0,#080H
	MOV	R2,#026
FR0I:	MOV	@R0,#00
	DJNZ	R2,FR0I

	MOV	R0,#STS
	MOV	R1,#080H
	MOV	R2,#026
NR0U:	MOV	A,@R0
	CJNE	A,#00,NR00Q
NRF:	INC	R0
	DJNZ	R2,NR0U
	MOV	R0,#080H
	MOV	R1,#STS
	MOV	R2,#026
FR0I2:	MOV	A,@R0
	MOV	@R1,A
	DJNZ	R2,FR0I2
	SETB	EA
	RET
NR00Q:	MOV	B,A
	CLR	C
	SUBB	A,#027
	JC	R0OK
	LJMP	NRF	
R0OK:	MOV	@R1,B
	INC	R1
	LJMP	NRF

CHK261:	PUSH	R1
	PUSH	R0
NR0F:	MOV	A,@R0
	CJNE	A,#00,NR00F
	INC	R0
	DJNZ	R1,NR0F
	POP	R0
	POP	R1
	MOV	A,#00
	RET


NR00F:	POP	R0
	POP	R1
	RET
































MOVR0:	PUSH	R0
	CLR	EA
	LCALL	RDCODE
	POP	R0
	MOV	@R0,DPL
	INC	R0
	MOV	@R0,DPH
	INC	R0
;	SETB	EA
	RET
	
RDCD:	CJNE	A,#0,NAZ
	MOV	R1,#' '
	MOV	R2,#' '
	MOV	R3,#' '
	MOV	R4,#' '
	RET

NAZ:	DEC	A
	MOV	B,#04
	MUL	AB
	MOV	DPTR,#RNO
	ADD	A,DPL
	MOV	DPL,A
	MOV	A,B
	ADDC	A,DPH
	MOV	DPH,A

	MOV	A,#00
	MOVC	A,@A+DPTR
	MOV	R1,A

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	MOV	R2,A

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	MOV	R3,A

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	MOV	R4,A
	RET
	
CHKBIT:	JNB	BIT1,CB2
	MOV	R0,#TMESLT+0
	MOV	A,@R0
NSLT0:	CLR	C
	SUBB	A,#020
	JC	CB2
	MOV	A,@R0
	CLR	C
	SUBB	A,#060
	JC	SETA
	MOV	A,#01
	LCALL	CLRSTS
CLRBT0:	CLR	BIT1
	MOV	R0,#TMESLT+0
	MOV	@R0,#00
	LJMP	CB2
SETA:	MOV	A,#01
	LCALL	SETSTS
	LJMP	CLRBT0


CB2:	JNB	BIT2,CB3
	MOV	R0,#TMESLT+1
	MOV	A,@R0
	CLR	C
	SUBB	A,#020
	JC	CB3
	MOV	A,@R0
	CLR	C
	SUBB	A,#060
	JC	SETA1
	MOV	A,#02
	LCALL	CLRSTS
CLRBT1:	CLR	BIT2
	MOV	R0,#TMESLT+1
	MOV	@R0,#00
	LJMP	CB3
SETA1:	MOV	A,#02
	LCALL	SETSTS
	LJMP	CLRBT1

CB3:	JNB	BIT3,CB4
	MOV	R0,#TMESLT+2
	MOV	A,@R0
	CLR	C
	SUBB	A,#020
	JC	CB4
	MOV	A,@R0
	CLR	C
	SUBB	A,#060
	JC	SETA3
	MOV	A,#03
	LCALL	CLRSTS
CLRBT2:	CLR	BIT3
	MOV	R0,#TMESLT+2
	MOV	@R0,#00
	LJMP	CB4
SETA3:	MOV	A,#03
	LCALL	SETSTS
	LJMP	CLRBT2


CB4:	JNB	BIT4,CB5
	MOV	R0,#TMESLT+3
	MOV	A,@R0
	CLR	C
	SUBB	A,#020
	JC	CB5
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA4
	MOV	A,#04
	LCALL	CLRSTS
CLRBT3:	CLR	BIT4
	MOV	R0,#TMESLT+3
	MOV	@R0,#00
	LJMP	CB5
SETA4:	MOV	A,#04
	LCALL	SETSTS
	LJMP	CLRBT3




CB5:	JNB	BIT5,CB6
	MOV	R0,#TMESLT+4
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB6
	MOV	A,@R0
	CLR	C


	SUBB	A,#060
	JC	SETA5
	MOV	A,#05
	LCALL	CLRSTS
CLRBT4:	CLR	BIT5
	MOV	R0,#TMESLT+4
	MOV	@R0,#00
	LJMP	CB6
SETA5:	MOV	A,#05
	LCALL	SETSTS
	LJMP	CLRBT4


CB6:	JNB	BIT6,CB7
	MOV	R0,#TMESLT+5
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB7
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA6
	MOV	A,#06
	LCALL	CLRSTS
CLRBT5:	CLR	BIT6
	MOV	R0,#TMESLT+5
	MOV	@R0,#00
	LJMP	CB7
SETA6:	MOV	A,#06
	LCALL	SETSTS
	LJMP	CLRBT5

CB7:	JNB	BIT7,CB8
	MOV	R0,#TMESLT+6
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB8
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA7
	MOV	A,#07
	LCALL	CLRSTS
CLRBT6:	CLR	BIT7
	MOV	R0,#TMESLT+6
	MOV	@R0,#00
	LJMP	CB8
SETA7:	MOV	A,#07
	LCALL	SETSTS
	LJMP	CLRBT6

CB8:	JNB	BIT8,CB9
	MOV	R0,#TMESLT+7
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB9
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA8
	MOV	A,#08
	LCALL	CLRSTS
CLRBT7:	CLR	BIT8
	MOV	R0,#TMESLT+7
	MOV	@R0,#00
	LJMP	CB9
SETA8:	MOV	A,#08
	LCALL	SETSTS
	LJMP	CLRBT7


CB9:	JNB	BIT9,CB10
	MOV	R0,#TMESLT+8
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB10
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA9
	MOV	A,#09
	LCALL	CLRSTS
CLRBT8:	CLR	BIT9
	MOV	R0,#TMESLT+8
	MOV	@R0,#00
	LJMP	CB10
SETA9:	MOV	A,#09
	LCALL	SETSTS
	LJMP	CLRBT8


CB10:	JNB	BIT10,CB11
	MOV	R0,#TMESLT+9
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB11
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA10
	MOV	A,#010
	LCALL	CLRSTS
CLRBT9:	CLR	BIT10
	MOV	R0,#TMESLT+9
	MOV	@R0,#00
	LJMP	CB11
SETA10:	MOV	A,#010
	LCALL	SETSTS
	LJMP	CLRBT9


CB11:	JNB	BIT11,CB12
	MOV	R0,#TMESLT+10
	MOV	A,@R0
	CLR	C
	SUBB	A,#020
	JC	CB12
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA11
	MOV	A,#011
	LCALL	CLRSTS
CLRBT10:CLR	BIT11
	MOV	R0,#TMESLT+10
	MOV	@R0,#00
	LJMP	CB12
SETA11:	MOV	A,#011
	LCALL	SETSTS
	LJMP	CLRBT10

CB12:	JNB	BIT12,CB13
	MOV	R0,#TMESLT+11
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB13
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA12
	MOV	A,#012
	LCALL	CLRSTS
CLRBT11:CLR	BIT12
	MOV	R0,#TMESLT+11
	MOV	@R0,#00
	LJMP	CB13
SETA12:	MOV	A,#012
	LCALL	SETSTS
	LJMP	CLRBT11



CB13:	JNB	BIT13,CB14
	MOV	R0,#TMESLT+12
	MOV	A,@R0
	CLR	C
	SUBB	A,#020
	JC	CB14
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA13
	MOV	A,#013
	LCALL	CLRSTS
CLRBT12:CLR	BIT13
	MOV	R0,#TMESLT+12
	MOV	@R0,#00
	LJMP	CB14
SETA13:	MOV	A,#013
	LCALL	SETSTS
	LJMP	CLRBT12



CB14:	JNB	BIT14,CB15
	MOV	R0,#TMESLT+13
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB15
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA14
	MOV	A,#014
	LCALL	CLRSTS
CLRBT13:CLR	BIT14
	MOV	R0,#TMESLT+13
	MOV	@R0,#00
	LJMP	CB15
SETA14:	MOV	A,#014
	LCALL	SETSTS
	LJMP	CLRBT13



CB15:	JNB	BIT15,CB16
	MOV	R0,#TMESLT+14
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB16
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA15
	MOV	A,#015
	LCALL	CLRSTS
CLRBT14:CLR	BIT15
	MOV	R0,#TMESLT+14
	MOV	@R0,#00
	LJMP	CB16
SETA15:	MOV	A,#015
	LCALL	SETSTS
	LJMP	CLRBT14

CB16:	JNB	BIT16,CB17
	MOV	R0,#TMESLT+15
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB17
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA16
	MOV	A,#016
	LCALL	CLRSTS
CLRBT15:CLR	BIT16
	MOV	R0,#TMESLT+15
	MOV	@R0,#00
	LJMP	CB17
SETA16:	MOV	A,#016
	LCALL	SETSTS
	LJMP	CLRBT15

CB17:	JNB	BIT17,CB18
	MOV	R0,#TMESLT+16
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB18
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA17
	MOV	A,#017
	LCALL	CLRSTS
CLRBT16:CLR	BIT17
	MOV	R0,#TMESLT+16
	MOV	@R0,#00
	LJMP	CB18
SETA17:	MOV	A,#017
	LCALL	SETSTS
	LJMP	CLRBT16

CB18:	JNB	BIT18,CB19
	MOV	R0,#TMESLT+17
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB19
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA18
	MOV	A,#018
	LCALL	CLRSTS
CLRBT17:CLR	BIT18
	MOV	R0,#TMESLT+17
	MOV	@R0,#00
	LJMP	CB19
SETA18:	MOV	A,#018
	LCALL	SETSTS
	LJMP	CLRBT17

CB19:	JNB	BIT19,CB20
	MOV	R0,#TMESLT+18
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB20
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA19
	MOV	A,#019
	LCALL	CLRSTS
CLRBT18:CLR	BIT19
	MOV	R0,#TMESLT+18
	MOV	@R0,#00
	LJMP	CB20
SETA19:	MOV	A,#019
	LCALL	SETSTS
	LJMP	CLRBT18

CB20:	JNB	BIT20,CB21
	MOV	R0,#TMESLT+19
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB21
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA20
	MOV	A,#020
	LCALL	CLRSTS
CLRBT19:CLR	BIT20
	MOV	R0,#TMESLT+19
	MOV	@R0,#00
	LJMP	CB21
SETA20:	MOV	A,#020
	LCALL	SETSTS
	LJMP	CLRBT19



CB21:	JNB	BIT21,CB22
	MOV	R0,#TMESLT+20
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB22
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA21
	MOV	A,#021
	LCALL	CLRSTS
CLRBT20:CLR	BIT21
	MOV	R0,#TMESLT+20
	MOV	@R0,#00
	LJMP	CB22
SETA21:	MOV	A,#021
	LCALL	SETSTS
	LJMP	CLRBT20





CB22:	JNB	BIT22,CB23
	MOV	R0,#TMESLT+21
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB23
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA22
	MOV	A,#022
	LCALL	CLRSTS
CLRBT21:CLR	BIT22
	MOV	R0,#TMESLT+21
	MOV	@R0,#00
	LJMP	CB23
SETA22:	MOV	A,#022
	LCALL	SETSTS
	LJMP	CLRBT21




CB23:	JNB	BIT23,CB24
	MOV	R0,#TMESLT+22
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB24
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA23
	MOV	A,#023
	LCALL	CLRSTS
CLRBT22:CLR	BIT23
	MOV	R0,#TMESLT+22
	MOV	@R0,#00
	LJMP	CB24
SETA23:	MOV	A,#023
	LCALL	SETSTS
	LJMP	CLRBT22

CB24:	JNB	BIT24,CB25
	MOV	R0,#TMESLT+23
	MOV	A,@R0
	CLR	C
	SUBB	A,#020
	JC	CB25
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA24
	MOV	A,#024
	LCALL	CLRSTS
CLRBT23:CLR	BIT24
	MOV	R0,#TMESLT+23
	MOV	@R0,#00
	LJMP	CB25
SETA24:	MOV	A,#024
	LCALL	SETSTS
	LJMP	CLRBT23

CB25:	JNB	BIT25,CB26
	MOV	R0,#TMESLT+24
	MOV	A,@R0
	CLR	C

	SUBB	A,#020
	JC	CB26
	MOV	A,@R0
	CLR	C
	SUBB	A,#060
	JC	SETA25
	MOV	A,#025
	LCALL	CLRSTS
CLRBT24:CLR	BIT25
	MOV	R0,#TMESLT+24
	MOV	@R0,#00
	LJMP	CB26
SETA25:	MOV	A,#025
	LCALL	SETSTS
	
	LJMP	CLRBT24

CB26:	JNB	BIT26,CB27
	MOV	R0,#TMESLT+25
	MOV	A,@R0
	CLR	C


	SUBB	A,#020
	JC	CB27
	MOV	A,@R0
	CLR	C

	SUBB	A,#060
	JC	SETA26
	MOV	A,#026
	LCALL	CLRSTS
CLRBT25:CLR	BIT26
	MOV	R0,#TMESLT+25
	MOV	@R0,#00
	LJMP	CB27
SETA26:	MOV	A,#026
	LCALL	SETSTS
	LJMP	CLRBT25
CB27:	RET


SETSTS: CLR	EA
	MOV	B,A
	CLR	C
	SUBB	A,#MAXNO
	JC	L278
	SETB	EA
	RET

L278:	MOV	A,B
	MOV	R0,#STS
	MOV	R1,#MAXNO
SETS1E:	MOV	A,@R0
	CJNE	A,B,NR00E
	SETB	EA
	RET	
NR00E:	INC	R0
	DJNZ	R1,SETS1E

	;MOV	B,A
	MOV	R0,#STS
	MOV	R1,#026
SETS1:	MOV	A,@R0
	CJNE	A,#00,NR00
	MOV	@R0,B
	LJMP	LDSTS
NR00:	INC	R0
	DJNZ	R1,SETS1

LDSTS:	LCALL	CHK26
	MOV	R0,#STS
	MOV	R1,#MEM1
	MOV	B,#06
LR01:	MOV	A,@R0
	MOV	R2,A
	CLR	C
	SUBB	A,#027
	JC	LE27
	MOV	R2,#00
LE27:	mov	A,R2
	MOV	@R1,A
	INC	R0
	INC	R1
	DJNZ	B,LR01

	MOV	A,MEM6
	CJNE	A,#00,N610
	CLR	TMFLG
	SETB	SQW
	LJMP	UUUT

N610:	SETB	TMFLG
	CLR	SQW
UUUT:	LCALL	SQW_CONTROL_1HZ


	LCALL	LD50
	SETB	EA
	CLR	BEPOFF
	JB	RSTFLG,HHB

	MOV	A,#BUZTY
	CJNE	A,#01,HHB
	MOV	A,#BEEPNO
BPD:	SETB	P2.5
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2

	CLR	P2.5
	LCALL	LCDY2

	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2
	LCALL	LCDY2




	DJNZ	A,BPD
HHB:	CLR	RSTFLG
	SETB	EA
	RET
	


CLRSTS:	CLR	EA
	MOV	B,A
	MOV	R0,#STS
	MOV	R2,#026
NR0:	MOV	A,@R0
	CJNE	A,B,NEAB
	LJMP	MUP
NEAB:	INC	R0
	DJNZ	R2,NR0
	SETB	EA
	RET
MUP:	DEC	R2
	MOV	A,R2
	CJNE	A,#00,NR20
LD22:	MOV	R0,#STS+25
	MOV	@R0,#00
	SETB	RSTFLG
	LJMP	LDSTS
	RET



NR20:	MOV	R1,R0
	INC	R0
FR1R0:	MOV	A,@R0
	MOV	@R1,A
	INC	R0	
	INC	R1
	DJNZ	R2,FR1R0
	LJMP	LD22

;DS1307 ROUTINES

OSC_CONTROL:	
	LCALL	SEND_START
	MOV	A,#DS1307W
	LCALL	SEND_BYTE
	MOV	A,#00
	LCALL	SEND_BYTE
	SETB	LASTREAD
	LCALL	SEND_STOP
	LCALL	SEND_START
	MOV	A,#DS1307R
	LCALL	SEND_BYTE
	LCALL	READ_BYTE
	CLR	A.7

	PUSH	A
	LCALL	SEND_STOP
	LCALL	SEND_START
	MOV	A,#DS1307W
	LCALL	SEND_BYTE
	MOV	A,#00
	LCALL	SEND_BYTE
	POP	A
	LCALL	SEND_BYTE
	LCALL	SEND_STOP
	RET



SQW_CONTROL_1HZ:
	LCALL	SEND_START
	MOV	A,#DS1307W
	LCALL	SEND_BYTE
	MOV	A,#07
	LCALL	SEND_BYTE
	MOV	A,#090H
	JB	SQW,SQW_SET
	MOV	A,#080H
SQW_SET:	
	LCALL	SEND_BYTE
	LCALL	SEND_STOP
	RET








READ_BYTE:
	MOV	BITCNT,#08
	MOV	A,#0
	SETB	SDA
READ_BITS:
	SETB	SCL
	MOV	C,SDA
	RLC	A
	CLR	SCL
	DJNZ	BITCNT,READ_BITS
	JB	LASTREAD,ACKN
	CLR	SDA
ACKN:
	SETB	SCL
	CLR	SCL
	RET

SEND_START:
	SETB	_2W_BUSY
	CLR	ACKS
	CLR	BUS_FLT
	JNB	SCL,FAULT
	JNB	SDA,FAULT
	SETB	SDA
	SETB	SCL
	CLR	SDA
	ACALL	DEELAY
	CLR	SCL
	RET
FAULT:
	SETB	BUS_FLT
	RET

SEND_STOP:
	CLR	SDA
	SETB	SCL
	SETB	SDA
	CLR	_2W_BUSY
	RET

DEELAY:
	NOP
	RET





SEND_BYTE:
	MOV	BITCNT,#08
SB_LOOP:
	JNB	A.7,NOTONE
	SETB	SDA
	LJMP	ONE
NOTONE:	CLR	SDA
ONE:	SETB	SCL
	RL	A
	CLR	SCL
	DJNZ	BITCNT,SB_LOOP
	SETB	SDA
	SETB	SCL
	CLR	ACKS
	JNB	SDA,SB_EX
	SETB	ACKS
SB_EX:	LCALL	DEELAY
	CLR	SCL
	LCALL	DEELAY
	RET

READ_CLOCK:
	MOV	R1,#SECS
	MOV	BYTECNT,#00
	CLR	LASTREAD
	LCALL	SEND_START
	MOV	A,#DS1307W
	LCALL	SEND_BYTE
	MOV	A,#00
	LCALL	SEND_BYTE
	LCALL	SEND_STOP
	LCALL	SEND_START
	MOV	A,#DS1307R
	LCALL	SEND_BYTE

READ_LOOP:
	MOV	A,BYTECNT
	CJNE	A,#02,NOT_LAST
	SETB	LASTREAD

NOT_LAST:	
	LCALL	READ_BYTE
	MOV	@R1,A
	MOV	A,BYTECNT
	CJNE	A,#00,NOT_FIRST
	MOV	A,@R1
	CLR	A.7
	MOV	@R1,A
NOT_FIRST:
	INC	R1
	INC	BYTECNT
	MOV	A,BYTECNT
	CJNE	A,#03,READ_LOOP
	LCALL	SEND_STOP
	RET

STORE_RTC:
	LCALL	SEND_START
	MOV	A,#DS1307W
	LCALL	SEND_BYTE
	MOV	A,#01
	LCALL	SEND_BYTE
	MOV	A,MINS
	LCALL	SEND_BYTE
	MOV	A,HRS
	CLR	A.6
YUH1:	LCALL	SEND_BYTE

;	MOV	A,DAY
;	LCALL	SEND_BYTE
;	MOV	A,DATE1
;	LCALL	SEND_BYTE
;	MOV	A,MONTH
;	LCALL	SEND_BYTE
;	MOV	A,YEAR
;	LCALL	SEND_BYTE
	LCALL	SEND_STOP
	RET
	


RCODE:	DB	06
	DB	05
	DB	04
	DB	03
	DB	02
	DB	01
	DB	00

CHRSET:	DB	'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz.*+'
        DB       28H;(
        DB       29H;)
        DB       5BH;[
        DB       5DH;]
        DB       2EH;.
        DB       2CH;,
        DB       3AH;:
        DB       3BH;;
        DB       21H;!
        DB       3FH;?
        DB       2DH;-
        DB       25H;%
        DB       40H;@
        DB       7BH;{
        DB       7DH;}
        DB       2BH;+
        DB       3DH;=
        DB       2FH;/
        DB       3EH;>
        DB       3CH;<
        DB       2AH;*
        DB       27H;'
        DB       23H;#
        DB       24H;$
        DB       26H;&
        DB       5EH;^
        DB       5FH;_
        DB       7EH;~
        DB       7CH;|
        DB       5CH;\
        DB       60H;`
	DB	 022H;"

;---------------------------------

CDATA:

;0
       DB       8FH
       DB       77H
       DB       67H
       DB       57H
       DB       37H
       DB       77H
       DB       8FH
;1
       DB       DFH
       DB       9FH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       8FH
;2
       DB       8FH
       DB       77H
       DB       F7H
       DB       CFH
       DB       BFH
       DB       7FH
       DB       7H
;3
       DB       7H
       DB       EFH
       DB       DFH
       DB       EFH
       DB       F7H
       DB       77H
       DB       8FH
;4
       DB       EFH
       DB       CFH
       DB       AFH
       DB       6FH
       DB       7H
       DB       EFH
       DB       EFH
;5
       DB       7H
       DB       7FH
       DB       FH
       DB       F7H
       DB       F7H
       DB       77H
       DB       8FH
;6
       DB       C7H
       DB       BFH
       DB       7FH
       DB       FH
       DB       77H
       DB       77H
       DB       8FH
;7
       DB       7H
       DB       F7H
       DB       EFH
       DB       DFH
       DB       BFH
       DB       BFH
       DB       BFH
;8
       DB       8FH
       DB       77H
       DB       77H
       DB       8FH
       DB       77H
       DB       77H
       DB       8FH
;9
       DB       8FH
       DB       77H
       DB       77H
       DB       87H
       DB       F7H
       DB       EFH
       DB       1FH





;A
       DB       DFH
       DB       AFH
       DB       77H
       DB       77H
       DB       7H
       DB       77H
       DB       77H
;B
       DB       FH
       DB       77H
       DB       77H
       DB       FH
       DB       77H
       DB       77H
       DB       FH
;C
       DB       8FH
       DB       77H
       DB       7FH
       DB       7FH
       DB       7FH
       DB       77H
       DB       8FH
;D
       DB       FH
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       FH
;E
       DB       7H
       DB       7FH
       DB       7FH
       DB       FH
       DB       7FH
       DB       7FH
       DB       7H
;F
       DB       7H
       DB       7FH
       DB       7FH
       DB       FH
       DB       7FH
       DB       7FH
       DB       7FH
;G
       DB       87H
       DB       7FH
       DB       7FH
       DB       47H
       DB       77H
       DB       77H
       DB       87H
;H
       DB       77H
       DB       77H
       DB       77H
       DB       7H
       DB       77H
       DB       77H
       DB       77H
;I
       DB       8FH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       8FH
;J
       DB       F7H
       DB       F7H
       DB       F7H
       DB       F7H
       DB       F7H
       DB       77H
       DB       8FH
;K
       DB       77H
       DB       6FH
       DB       5FH
       DB       3FH
       DB       5FH
       DB       6FH
       DB       77H
;L
       DB       7FH
       DB       7FH
       DB       7FH
       DB       7FH
       DB       7FH
       DB       7FH
       DB       7H
;M
       DB       77H
       DB       27H
       DB       57H
       DB       57H
       DB       77H
       DB       77H
       DB       77H
;N
       DB       77H
       DB       77H
       DB       37H
       DB       57H
       DB       67H
       DB       77H
       DB       77H
;O
       DB       8FH
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       8FH
;P
       DB       FH
       DB       77H
       DB       77H
       DB       FH
       DB       7FH
       DB       7FH
       DB       7FH
;Q
       DB       8FH
       DB       77H
       DB       77H
       DB       77H
       DB       57H
       DB       6FH
       DB       97H
;R
       DB       FH
       DB       77H
       DB       77H
       DB       FH
       DB       5FH
       DB       6FH
       DB       77H
;S
       DB       8FH
       DB       77H
       DB       7FH
       DB       8FH
       DB       F7H
       DB       77H
       DB       8FH
;T
       DB       7H
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
;U
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       8FH
;V
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       77H
       DB       AFH
       DB       DFH
;W
       DB       77H
       DB       77H
       DB       77H
       DB       57H
       DB       57H
       DB       27H
       DB       77H
;X
       DB       77H
       DB       77H
       DB       AFH
       DB       DFH
       DB       AFH
       DB       77H
       DB       77H
;Y
       DB       77H
       DB       77H
       DB       AFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
;Z
       DB       7H
       DB       F7H
       DB       EFH
       DB       DFH
       DB       BFH
       DB       7FH
       DB       7H


;' 'SPACE CHAR
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH



;a
       DB       FFH
       DB       FFH
       DB       8FH
       DB       F7H
       DB       87H
       DB       77H
       DB       87H
;b
       DB       7FH
       DB       7FH
       DB       4FH
       DB       37H
       DB       77H
       DB       77H
       DB       8FH
;c
       DB       FFH
       DB       FFH
       DB       8FH
       DB       77H
       DB       7FH
       DB       77H
       DB       8FH
;d
       DB       F7H
       DB       F7H
       DB       97H
       DB       67H
       DB       77H
       DB       77H
       DB       87H
;e
       DB       FFH
       DB       FFH
       DB       8FH
       DB       77H
       DB       7H
       DB       7FH
       DB       8FH
;f
       DB       DFH
       DB       AFH
       DB       BFH
       DB       1FH
       DB       BFH
       DB       BFH
       DB       BFH
;g
       DB       FFH
       DB       FFH
       DB       87H
       DB       77H
       DB       87H
       DB       F7H
       DB       8FH
;h
       DB       7FH
       DB       7FH
       DB       4FH
       DB       37H
       DB       77H
       DB       77H
       DB       77H
;i
       DB       DFH
       DB       FFH
       DB       9FH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       8FH
;j
       DB       F7H
       DB       F7H
       DB       F7H
       DB       F7H
       DB       F7H
       DB       B7H
       DB       CFH
;k
       DB       BFH
       DB       BFH
       DB       B7H
       DB       AFH
       DB       9FH
       DB       AFH
       DB       B7H
;l
       DB       CFH
       DB       EFH
       DB       EFH
       DB       EFH
       DB       EFH
       DB       EFH
       DB       C7H
;m
       DB       FFH
       DB       FFH
       DB       2FH
       DB       57H
       DB       57H
       DB       57H
       DB       57H
;n
       DB       FFH
       DB       FFH
       DB       4FH
       DB       37H
       DB       77H
       DB       77H
       DB       77H
;o
       DB       FFH
       DB       FFH
       DB       8FH
       DB       77H
       DB       77H
       DB       77H
       DB       8FH
;p
       DB       FFH
       DB       FFH
       DB       FH
       DB       77H
       DB       FH
       DB       7FH
       DB       7FH
;q
       DB       FFH
       DB       FFH
       DB       87H
       DB       77H
       DB       87H
       DB       F7H
       DB       F7H
;r
       DB       FFH
       DB       FFH
       DB       A7H
       DB       9FH
       DB       BFH
       DB       BFH
       DB       BFH
;s
       DB       FFH
       DB       FFH
       DB       87H
       DB       7FH
       DB       8FH
       DB       F7H 
       DB       FH
;t
       DB       FFH
       DB       DFH
       DB       8FH
       DB       DFH
       DB       DFH
       DB       D7H
       DB       EFH
;u
       DB       FFH
       DB       FFH
       DB       77H
       DB       77H
       DB       77H
       DB       67H
       DB       97H
;v
       DB       FFH
       DB       FFH
       DB       77H
       DB       77H
       DB       77H
       DB       AFH
       DB       DFH
;w
       DB       FFH
       DB       FFH
       DB       77H
       DB       77H
       DB       57H
       DB       57H
       DB       AFH
;x
       DB       FFH
       DB       FFH
       DB       37H
       DB       CFH
       DB       DFH
       DB       9FH
       DB       67H
;y
       DB       77H
       DB       77H
       DB       AFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
;z
       DB       FFH
       DB       FFH
       DB       7H
       DB       EFH
       DB       DFH
       DB       BFH
       DB       7H


;.

       DB       FFH
       DB       FFH
       DB       FFH
       DB       DFH
       DB       FFH
       DB       FFH
       DB       FFH


;*    


       DB       FFH
       DB       FFH
       DB       088H
       DB       0A8H
       DB       088H
       DB       FFH
       DB       FFH

;+
       DB       FFH
       DB       00H
       DB       70H
       DB       70H
       DB       70H
       DB       00H
       DB       FFH

;(
       DB       F7H
       DB       EFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       EFH
       DB       F7H
;)
       DB       DFH
       DB       EFH
       DB       F7H
       DB       F7H
       DB       F7H
       DB       EFH
       DB       DFH
;[
       DB       7H
       DB       3FH
       DB       3FH
       DB       3FH
       DB       3FH
       DB       3FH
       DB       7H
;]
       DB       7H
       DB       E7H
       DB       E7H
       DB       E7H
       DB       E7H
       DB       E7H
       DB       7H
;.
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       CFH
       DB       CFH
;,
       DB       FFH
       DB       FFH
       DB       EFH
       DB       FFH
       DB       EFH
       DB       FFH
       DB       FFH
;:
       DB       FFH
       DB       FFH
       DB       EFH
       DB       FFH
       DB       EFH
       DB       FFH
       DB       FFH
;;
       DB       FFH
       DB       FFH
       DB       EFH
       DB       FFH
       DB       EFH
       DB       EFH
       DB       DFH
;!
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       FFH
       DB       DFH


;?
       DB       8FH
       DB       77H
       DB       F7H
       DB       EFH
       DB       DFH
       DB       FFH
       DB       DFH
;-
       DB       FFH
       DB       FFH
       DB       FFH
       DB       7H
       DB       FFH
       DB       FFH
       DB       FFH
;%
       DB       3FH
       DB       37H
       DB       EFH
       DB       DFH
       DB       BFH
       DB       67H
       DB       E7H
;@
       DB       8FH
       DB       77H
       DB       67H
       DB       57H
       DB       4FH
       DB       7FH
       DB       87H
;{
       DB       CFH
       DB       BFH
       DB       BFH
       DB       7FH
       DB       BFH
       DB       BFH
       DB       CFH
;}
       DB       9FH
       DB       EFH
       DB       EFH
       DB       F7H
       DB       EFH
       DB       EFH
       DB       9FH
;+
       DB       FFH
       DB       DFH
       DB       DFH
       DB       7H
       DB       DFH
       DB       DFH
       DB       FFH
;=
       DB       FFH
       DB       FFH
       DB       7H
       DB       FFH
       DB       7H
       DB       FFH
       DB       FFH
;/
       DB       FFH
       DB       F7H
       DB       EFH
       DB       DFH
       DB       BFH
       DB       7FH
       DB       FFH
;>
       DB       EFH
       DB       DFH
       DB       BFH
       DB       7FH
       DB       BFH
       DB       DFH
       DB       EFH
;<
       DB       BFH
       DB       DFH
       DB       EFH
       DB       F7H
       DB       EFH
       DB       DFH
       DB       BFH
;*
       DB       FFH
       DB       DFH
       DB       57H
       DB       8FH
       DB       57H
       DB       DFH
       DB       FFH
;'
       DB       DFH
       DB       DFH
       DB       BFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
;#
       DB       AFH
       DB       AFH
       DB       7H
       DB       AFH
       DB       7H
       DB       AFH
       DB       AFH
;$
       DB       DFH
       DB       87H
       DB       5FH
       DB       8FH
       DB       D7H
       DB       FH
       DB       DFH
;&
       DB       9FH
       DB       6FH
       DB       5FH
       DB       BFH
       DB       57H
       DB       6FH
       DB       97H
;^
       DB       FFH
       DB       FFH
       DB       DFH
       DB       AFH
       DB       77H
       DB       FFH
       DB       FFH
;_
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       07H
;~
       DB       97H
       DB       4FH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
;|
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
       DB       DFH
;\
       DB       FFH
       DB       7FH
       DB       BFH
       DB       DFH
       DB       EFH
       DB       F7H
       DB       FFH
;`
       DB       AFH
       DB       AFH
       DB       AFH
       DB       FFH
       DB       FFH
       DB       FFH
       DB       FFH
;
	DB	0CFH
	DB	0CFH
	DB	0CFH
	DB	09FH
	DB	0FFH
	DB	0FFH
	DB	0FFH

RNO:	DB	' 201' ;01 
	DB	' 202'  
	DB	' 203'      
	DB	' 204'      
	DB	' 205'      
	DB	' 206'     
	DB	' 207'
	DB	' 208'
	DB	'209A'
	DB	'209B'
	DB	'210A'
	DB	'210B'
	DB	' 211'
	DB	'212A' 
	DB	'212B'
	DB	' 213'
	DB	' 214' 
	DB	'    ' ;OK
	DB	'    ' ;OK
	DB	'    ' ;OK
	DB      '    '
        DB      '    '
        DB      '    '
        DB      '    '
        DB      '    '
        DB      '    ';26











	END



;.....................WRITE START.........
;WRITES 1 BYTE WHICH IS IN R5 AND WHOSE ADDRESS IS IN R7-R6
WREEP:
	MOV	037H,#050					;P3.6-SCL, P3.5-SDA

WINIT:	CLR	EA

	PUSH	R4
	PUSH	A
	LCALL	STRT_CONW		;INITIATE WRITE SEQUENCE
	MOV	A,#10100000B		;DEVICE ADDRESS PATERN
	LCALL	DEV_ADR			;1010 0  0  0/1  0
	LCALL	HWRD_ADR		;     A2 A1  A0  W
	LCALL	LWRD_ADR
	LCALL	WR_DATA
	LCALL	STOP_CONW		;TERMINATE WRITE SEQUENCE
	POP	A
	POP	R4
	LCALL	DELAY
	LCALL	DELAY
	SETB	EA
	RET


DEV_ADR:
	MOV	R4,#08
WRDA:	RLC	A
	MOV	P3.5,C
	NOP
	NOP
	LCALL	SIG_DELAY
	LCALL	CLOCK
 	DJNZ	R4,WRDA
	LCALL	ACK			;SENSE ACK
	RET

HWRD_ADR:
	MOV	R4,#08
	MOV	A,R7
	ANL	A,#00011111B
WRFWA:	RLC	A
	MOV	P3.5,C
	NOP
	NOP
	LCALL	SIG_DELAY
	LCALL	CLOCK
	DJNZ	R4,WRFWA
	LCALL	ACK			;SENSE ACK
	RET
	
LWRD_ADR:	
	MOV	R4,#08
	MOV	A,R6
WRSWA:	RLC	A
	MOV	P3.5,C
	NOP
	NOP
	LCALL	SIG_DELAY
	LCALL	CLOCK
	DJNZ	R4,WRSWA
	LCALL	ACK			;SENSE ACK
	RET
WR_DATA:
	MOV	R4,#08
	MOV	A,R5			;DATA IN R5
WRDTA:	RLC	A
	MOV	P3.5,C
	NOP
	NOP
	LCALL	SIG_DELAY
	LCALL	CLOCK
	DJNZ	R4,WRDTA
	LCALL	ACK			;SENSE ACK
	RET
	
;...................WRITE END.............

CLOCK:	SETB	P3.6
	NOP
	NOP
	CLR	P3.6
	NOP
	NOP
	RET
	
ACK:	CLR	EA
	SETB	P3.5
;	NOP
;	NOP
	SETB	P3.6
	JB	P3.5,$
	CLR 	P3.6
;	SETB	EA
	RET



	
STRT_CON:
	SETB	P3.5	 		;START CONDITION
	SETB	P3.6			;SDA HIGH TO LOW
	NOP
	NOP
	LCALL	SIG_DELAY		;WITH SCL HIGH
	CLR	P3.5
	NOP
	NOP
	NOP
	LCALL	SIG_DELAY
	CLR	P3.6
	RET
	
STOP_CON:	
	CLR	P3.5			;STOP CONDITION
	SETB	P3.6			;SDA LOW TO HIGH
	NOP
	NOP
	NOP
	LCALL	SIG_DELAY		;WITH SCL HIGH
	SETB	P3.5
	NOP
	NOP
	LCALL	SIG_DELAY
	CLR	P3.6
	RET





	
STRT_CONW:
	SETB	P3.5	 		;START CONDITION
	SETB	P3.6			;SDA HIGH TO LOW
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	NOP
	LCALL	SIG_DELAY		;WITH SCL HIGH
	CLR	P3.5
	NOP
	NOP
	NOP
	NOP
	NOP

	NOP
	NOP
	NOP
	NOP
	NOP
	NOP






	LCALL	SIG_DELAY
	CLR	P3.6
	RET
	
	
STOP_CONW:	
	CLR	P3.5			;STOP CONDITION
	SETB	P3.6			;SDA LOW TO HIGH
	NOP
	NOP
	NOP

	NOP
	NOP
	NOP
	NOP
	NOP
	NOP


	LCALL	SIG_DELAY		;WITH SCL HIGH
	SETB	P3.5
	NOP
	NOP

	NOP
	NOP
	NOP
	NOP
	NOP
	NOP


	LCALL	SIG_DELAY
	CLR	P3.6
	RET

RDEEP:					;P3.6-SCL, P3.5-SDA
	MOV	037H,#05
RINIT:	CLR	EA

	PUSH	R4
	PUSH	A
	LCALL	STRT_CON		;INITIATE DUMMY WRITE CYCLE
	MOV	A,#10100000B		;DEVICE ADDRESS PATERN
	LCALL	DEV_ADR			;1010 0  0  0/1  0
	LCALL	HWRD_ADR		;     A2 A1  A0  W
	LCALL	LWRD_ADR
	LCALL	STRT_CON		;INITIATE READ CYCLE
	MOV	A,#10100001B		;DEVICE ADDRESS PATERN
	LCALL	DEV_ADR			;1010 0  0  0/1  1
	LCALL	RD_DATA			;     A2 A1  A0  R
	LCALL	STOP_CON		;TERMINATE READ CYCLE	
	POP	A
	POP	R4
;	JB	DFLG,DSET
;	SETB	EA
DSET:	RET
	
	
RD_DATA:
	MOV	R4,#08
	MOV	A,#00H

RDDTA:	;LCALL	CLOCK
	SETB	P3.6
	NOP
	NOP
	MOV	C,P3.5
	RLC	A
	CLR	P3.6
	DJNZ	R4,RDDTA
	MOV	R5,A
	LCALL	CLOCK
 	RET

SIG_DELAY:
	PUSH	B
	MOV	B,037H ;25
	DJNZ	B,$
	POP	B
	RET





