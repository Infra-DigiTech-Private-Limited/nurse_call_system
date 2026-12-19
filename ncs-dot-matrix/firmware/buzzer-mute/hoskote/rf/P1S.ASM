; FOR BLINKING ONLY G SEGMENT IS USED
; 40 PIN IC FOR DISPLAY BOARD
; RF RECEIVER DISPLAY
; New 256 code
; t intraduced
; PROGRAMMABLE NO OF BEEP
; WITH ALL ALPHABETS
; PROGRAMMABLE BEEP ON/OFF TIME
; TOILET/MAIN RESET PROBLEM SOLVED
; - Blinking, More than 3 Q pending


NOBEP:	EQU	04
BEPON:	EQU	512;255 
BEPOF:	EQU	512;255
BEPGP:	EQU	020 ;BEEP  GAP


LOWLMT:	EQU	01; 
HGHLMT:	EQU	 8
BRD_NO:	EQU	00
SCL		EQU	0B6H ;p1.2		; serial clock
SDA		EQU	0B5H ;p1.3		; serial data
LMT:	EQU	015

CSEL:	EQU	0B6H
CLK:	EQU	090H
DT_I:	EQU	091H
DT_O:	EQU	092H

ONT:	EQU	0200
OFT:	EQU	0100
LOWT:	EQU	0200
HIT:	EQU	020
WFLG:	EQU	015H
BBFLG:	EQU	016H
BEPFLG:	EQU	017H
ONFFLG:	EQU	018H
BLKFLG:	EQU	019H
BFLG:	EQU	020H
DISFLG:	EQU	021H
ANFLG:	EQU	022H
VOFLG:	EQU	023H
VO1FLG:	EQU	024H
EMRBLK:	EQU	027H
EMRFLG:	EQU	028H
BCFLG:	EQU	029H
TOLFLG:	EQU	02AH
BEPON1:	EQU	02BH
TOLBIT:	EQU	02CH


       	ORG	00
	LJMP	50H
 	ORG     0BH
	LJMP	ISR
	ORG	050H
	LJMP	100H
	ORG	100H
	CLR	063H
	MOV	02EH,#0E0H
START:	NOP
	MOV	02DH,#25
;	MOV	030H,#0
	CLR	CSEL
	CLR	EA		
	CLR	TOLBIT
	CLR	VO1FLG
	MOV	TMOD,#022H
	MOV	TCON,#11010010B
	MOV	SCON,#01010010B
	MOV	TH1,#247 ;FOR 2400 @ 24 MHZ   247 @ 8MHz
	MOV	TH0,#05H
	MOV	TL0,#05H
	SETB	PT0
	SETB	ET0
	SETB	TR0
	SETB	TR1
	CLR	BEPON1
	CLR	TOLFLG
;	SETB	EA
	CLR	WFLG
	CLR	BEPFLG
	SETB	BFLG
	SETB	BLKFLG
	CLR	BCFLG
	SETB	06
	SETB	08
	CLR	011
	CLR	EA
	CLR	P3.4

;	LCALL	S301
	MOV	03FH,#00


	CLR	EMRFLG
	CLR	EMRBLK
	MOV	06AH,#0FFH
	MOV	56H,#01
	CLR	P1.5		
	CLR	VOFLG
	CLR	ANFLG

	MOV	02FH,#05
	MOV	03CH,#0200
	CLR	P1.5		
	MOV	R0,#080H
	LCALL	RD_DATA
	SETB	EA
	MOV 	29H,#80H   ;??
	MOV 	2AH,#0
	MOV	02BH,#00
	MOV	02CH,#FFH

	MOV	070H,#0FFH
	MOV	071H,#0FFH
	MOV	072H,#0FFH
	MOV	073H,#0FFH
	MOV	074H,#0FFH


	MOV	075H,#0FFH
	MOV	076H,#0FFH
	MOV	077H,#0FFH
	MOV	078H,#0FFH
	MOV	079H,#0FFH

;	MOV	055H,#0FFH
;	MOV	056H,#0FFH
;	MOV	057H,#0FFH
;	MOV	058H,#0FFH
;	MOV	059H,#0FFH


;	MOV	060H,#0FFH
;	MOV	061H,#0FFH
;	MOV	062H,#0FFH
;	MOV	063H,#0FFH
;	MOV	064H,#0FFH
;	MOV	065H,#0FFH
;	MOV	066H,#0FFH
;	MOV	067H,#0FFH
	MOV	068H,#00
	MOV	04DH,#010
	MOV	04CH,#0FFH
	LCALL	CHKBLK
	LCALL	PROC1
	MOV	028H,#00
	SETB	EA
BEGIND:	
	CLR	07
	
BEGIN:	LCALL	RCVDT
	CJNE	A,#'(',BEGIN
	LCALL	RCVDT
	MOV	030H,A
	LCALL	RCVDT
	MOV	031H,A
	LCALL	RCVDT
	MOV	032H,A
	LCALL	RCVDT
	MOV	033H,A
	LCALL	RCVDT
	MOV	034H,A
	LCALL	RCVDT
	MOV	035H,A

	LCALL	RCVDT
	MOV	036H,A
	LCALL	RCVDT
	MOV	037H,A
	LCALL	RCVDT
	MOV	038H,A
	LCALL	RCVDT

	MOV	039H,A
	LCALL	RCVDT
	MOV	03AH,A
	LCALL	RCVDT
	MOV	03BH,A
	LCALL	RCVDT
	CLR	EA

	MOV	R0,#030H
	MOV	B,#012
TXX30:	MOV	A,@R0
	LCALL	SNDTA
	INC	R0
	DJNZ	B,TXX30
	MOV	A,#0DH
	LCALL	SNDTA
	MOV	A,#0AH
	LCALL	SNDTA











	LCALL	GETNO
	LCALL	PROCES
	MOV	R0,#086H
;	MOV	@R0,028H
	CLR	EA
	LCALL	CHKBLK
	SETB	EA
	LJMP	BEGIN

PROCES:	CLR	EA
	LCALL	GETRNO
;	JB	DISFLG,NDDS
;	MOV	R1,#083H
;	MOV	A,R2
;	MOV	@R1,A
;	INC	R1
;	MOV	A,R3
;	MOV	@R1,A
;	INC	R1
;	MOV	A,R4
;	MOV	@R1,A
	
NDDS:	SETB	EA
	RET

PROC1:	CLR	EA
	MOV	R1,#00H
	MOV	R0,#060H
	MOV	06FH,#00
	MOV	B,#05
PRO44:	PUSH	R0
	PUSH	R1
	PUSH	B
	MOV	A,@R0
	MOV	R3,A
	MOV	040H,R1
	LCALL	DNO
	POP	B
	POP	R1
	POP	R0	
	INC	R0
	INC	06FH
	INC	R1
	DJNZ	B,PRO44
	SETB	EA
	RET


NR01:	INC	R0
	INC	R1
	DJNZ	B,PRO44
	MOV	02CH,#0FFH
	SETB	EA	
	RET

SEMR:	MOV	02CH,R1
	SETB	EA
	RET

SAV70:	MOV	A,R3
	CJNE	A,070H,NI70
	RET
NI70:	CJNE	A,071H,NI71
	RET
NI71:	CJNE	A,072H,NI72
	RET
NI72:	CJNE	A,073H,NI73
	RET
NI73:	CJNE	A,074H,NI74
	RET


NI74:	MOV	A,070H
	CJNE	A,#0FFH,N70F
	MOV	070H,R3
	JNB	TOLFLG,NT1
	MOV	A,070H
	SETB	A.7
	MOV	070H,A
NT1:	RET
N70F:	MOV	A,071H
	CJNE	A,#0FFH,N71F
	MOV	071H,R3
	JNB	TOLFLG,NT2
	MOV	A,071H
	SETB	A.7
	MOV	071H,A
NT2:	RET
N71F:
	MOV	A,072H
	CJNE	A,#0FFH,N72F
	MOV	072H,R3
	JNB	TOLFLG,NT3
	MOV	A,072H
	SETB	A.7
	MOV	072H,A
NT3:	RET
N72F:
	MOV	A,073H
	CJNE	A,#0FFH,N73F
	MOV	073H,R3
	JNB	TOLFLG,NT4
	MOV	A,073H
	SETB	A.7
	MOV	073H,A
NT4:	RET
N73F:
	MOV	A,074H
	CJNE	A,#0FFH,N74F
	MOV	074H,R3

	JNB	TOLFLG,NT5
	MOV	A,074H
	SETB	A.7
	MOV	074H,A
NT5:	
N74F:	RET

SAVE:	MOV	R2,#08
	MOV	R0,#060H
	MOV	B,R3
	MOV	A,R3
NABC:	MOV	A,@R0
	CJNE	A,B,NEQAB
	RET
NEQAB:	INC	R0
	DJNZ	R2,NABC
	
	
	MOV	R0,#060H
	MOV	06FH,#00
	MOV	A,@R0
	CJNE	A,#0FFH,NFF1
BANST:	MOV	@R0,R3
	PUSH	R3
	JNB	TOLBIT,STB
	PUSH	A
	LCALL	LD6C
	MOV	A,@R0
	SETB	A.6
	MOV	@R0,A
	POP	A
	CLR	TOLBIT
;	MOV	@R0,R3
STB:	POP	R3

	LCALL	SAV70
	LCALL	SETBEP
	CLR	EA
	LCALL	WR_DATA
	SETB	EA
	RET

NFF1:	INC	R0
	INC	06FH
	MOV	A,@R0
	CJNE	A,#0FFH,NFF2
	LJMP	BANST
NFF2:	INC	R0
	INC	06FH
	MOV	A,@R0
	CJNE	A,#0FFH,NFF3
	LJMP	BANST
NFF3:	INC	R0
	INC	06FH
	MOV	A,@R0
	CJNE	A,#0FFH,NFF4
	LJMP	BANST
NFF4:	INC	R0
	INC	06FH
	MOV	A,@R0
	CJNE	A,#0FFH,NFF5
	LJMP	BANST
NFF5:	RET

	INC	R0
	MOV	A,@R0
	CJNE	A,#0FFH,NFF6
	MOV	@R0,R3
	RET
NFF6:	INC	R0
	MOV	A,@R0
	CJNE	A,#0FFH,NFF7
	MOV	@R0,R3
	RET
NFF7:	INC	R0
	MOV	A,@R0
	CJNE	A,#0FFH,NFF8
	MOV	@R0,R3
NFF8:	RET

SETBEP:	MOV	03FH,#01
	MOV	03DH,#00
	MOV	03EH,#<BEPON
	MOV	07FH,#>BEPON
	SETB	BEPFLG
	LCALL	WR_DATA
	RET

SVEMR:	MOV	A,060H
	MOV	B,R3
	CJNE	A,B,NLN1
	MOV	055H,R3
ESR:	SETB	EMRFLG
	LCALL	VOICE3
	RET

NLN1:	MOV	A,061H
	CJNE	A,B,NLN2
	MOV	056H,R3
	LJMP	ESR

NLN2:	MOV	A,062H
	CJNE	A,B,NLN3
	MOV	057H,R3
	LJMP	ESR

NLN3:	MOV	A,063H
	CJNE	A,B,NLN4
	MOV	058H,R3
	LCALL	ESR

NLN4:	MOV	A,064H
	CJNE	A,B,NLN5
	MOV	059H,R3
	LJMP	ESR
NLN5:	RET

SVBC:	MOV	A,060H
	MOV	B,R3
	CJNE	A,B,NLNB1
	MOV	055H,R3
ESRB:	SETB	EMRFLG
	LCALL	VOICE4
	RET

NLNB1:	MOV	A,061H
	CJNE	A,B,NLNB2
	MOV	056H,R3
	LJMP	ESRB

NLNB2:	MOV	A,062H
	CJNE	A,B,NLNB3
	MOV	057H,R3
	LJMP	ESRB

NLNB3:	MOV	A,063H
	CJNE	A,B,NLNB4
	MOV	058H,R3
	LCALL	ESRB

NLNB4:	MOV	A,064H
	CJNE	A,B,NLNB5
	MOV	059H,R3
	LJMP	ESRB
NLNB5:	RET




SVRST:	MOV	R2,#05
	MOV	R4,#00
	MOV	R0,#060H
	MOV	B,R3
	MOV	A,R3
NABC1:	MOV	A,@R0
	CJNE	A,B,NEQAB1
	LJMP	STRFF
NEQAB1:	INC	R0
	INC	R4
	DJNZ	R2,NABC1
	RET

STRFF:	MOV	A,R4
	CJNE	A,#00,NR40
	MOV	060H,061H
	MOV	061H,062H
	MOV	062H,063H
	MOV	063H,064H
	MOV	064H,#0FFH
	
	MOV	066H,#00
	MOV	066H,067H
	MOV	067H,06CH
	MOV	06CH,06DH
	MOV	06DH,06EH
	MOV	06EH,#00
	
	MOV	055H,056H
	MOV	056H,057H
	MOV	057H,058H
	MOV	058H,059H
	MOV	059H,#0FFH

	CLR	EA
	LCALL	WR_DATA
	SETB	EA
	RET
NR40:	CJNE	A,#01,NR41
	MOV	061H,062H
	MOV	062H,063H
	MOV	063H,064H
	MOV	064H,#0FFH

	MOV	066H,#00	
	MOV	067H,#00
	MOV	067H,06CH
	MOV	06CH,06DH
	MOV	06DH,06EH
	MOV	06EH,#00



	MOV	056H,057H
	MOV	057H,058H
	MOV	058H,059H
	MOV	059H,#0FFH
	CLR	EA
	LCALL	WR_DATA
	SETB	EA
	RET
NR41:	CJNE	A,#02,NR42
	MOV	062H,063H
	MOV	063H,064H
	MOV	064H,#0FFH
	MOV	066H,#00
	MOV	067H,#00
	MOV	06CH,#00
	MOV	06CH,06DH
	MOV	06DH,06EH
	MOV	06EH,#00



	MOV	057H,058H
	MOV	058H,059H
	MOV	059H,#0FFH


	CLR	EA
	LCALL	WR_DATA
	SETB	EA
	RET
NR42:	CJNE	A,#03,NR43
	MOV	063H,064H
	MOV	064H,#0FFH

	MOV	066H,#00
	MOV	067H,#00
	MOV	06CH,#00
	MOV	06DH,#00
	MOV	06DH,06EH
	MOV	06EH,#00


	MOV	058H,059H
	MOV	059H,#0FFH
	CLR	EA
	LCALL	WR_DATA
	SETB	EA
	RET
NR43:	CJNE	A,#04,NR44
	MOV	064H,#0FFH
	MOV	059H,#0FFH
	MOV	06EH,#0
	MOV	066H,#00
	MOV	067H,#00	
	MOV	06CH,#00	
	MOV	06DH,#00
	CLR	EA
	LCALL	WR_DATA
	SETB	EA
	RET
NR44:	RET




GETNO:	MOV	R0,#030H
	LCALL	FNDCDE1
	SWAP	A
	PUSH	A
	INC	R0
	LCALL	FNDCDE1
	POP	R3
	ORL	A,R3
	MOV	045H,A

	MOV	R0,#032H
	LCALL	FNDCDE1
	SWAP	A
	PUSH	A
	INC	R0
	LCALL	FNDCDE1
	POP	R3
	ORL	A,R3
	MOV	046H,A


	MOV	R0,#034H
	LCALL	FNDCDE1
	SWAP	A
	PUSH	A
	INC	R0
	LCALL	FNDCDE1
	POP	R3
	ORL	A,R3
	MOV	047H,A




	MOV	R0,#036H
	LCALL	FNDCDE1
	SWAP	A
	PUSH	A
	INC	R0
	LCALL	FNDCDE1
	POP	R3
	ORL	A,R3
	MOV	048H,A

	MOV	R0,#038H
	LCALL	FNDCDE1
	SWAP	A
	PUSH	A
	INC	R0
	LCALL	FNDCDE1
	POP	R3
	ORL	A,R3
	MOV	049H,A

	MOV	R0,#03AH
	LCALL	FNDCDE1
	SWAP	A
	PUSH	A
	INC	R0
	LCALL	FNDCDE1
	POP	R3
	ORL	A,R3
	MOV	04AH,A
	RET

GETRNO:	SETB	DISFLG
	MOV	R3,#00
	MOV	R4,#0255
	MOV	B,#00
NRNO:	PUSH	B
	MOV	A,#024
	MUL	AB
	MOV	DPTR,#SCODE
	ADD	A,DPL	
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,045H,NOTE
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,046H,NOTE
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,047H,NOTE

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,048H,NOTE

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,049H,NOTE

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,04AH,NOTE
	POP	B
	LJMP	GOTIT
NOTE:	INC	R3
	POP	B
	INC	B
	DJNZ	R4,NRNO
	LJMP	CRSTL

GOTIT:	CLR	EA
	INC	R3
	PUSH	R3
	MOV	A,R3
	LCALL	SNDASC
	POP	R3




;	CLR	TOLFLG
SVT:	MOV	A,#LOWLMT
	CLR	C
	SUBB	A,R3
	JZ	OKC
	JNC	NOPRO	
OKC:	MOV	A,#HGHLMT
	CLR	C
	SUBB	A,R3
	JC	NOPRO
	
	LCALL	SAVE
	LCALL	CHKBLK
	LCALL	PROC1
	CLR	TOLFLG
NOPRO:	CLR	TOLBIT
	SETB	EA
	RET	

CRSTL:	MOV	R3,#00
	MOV	R4,#0255
	MOV	B,#00
NRNO1:	PUSH	B
	MOV	A,#024
	MUL	AB
	ADD	A,#018
	PUSH	A
	MOV	A,B
	ADDC	A,#00
	MOV	B,A
	POP	A
	MOV	DPTR,#SCODE
	ADD	A,DPL	
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,045H,NOTE1
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,046H,NOTE1
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,047H,NOTE1

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,048H,NOTE1

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,049H,NOTE1

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,04AH,NOTE1
	POP	B
	LJMP	GOTIT1
NOTE1:	INC	R3
	POP	B
	INC	B
	DJNZ	R4,NRNO1
	LJMP	CHKEC

GOTIT1:	CLR	EA
	INC	R3
	MOV	A,#LOWLMT
	CLR	C
	SUBB	A,R3
	JZ	OKC1
	JNC	NOPRO1	
OKC1:	MOV	A,#HGHLMT
	CLR	C
	SUBB	A,R3
	JC	NOPRO1	

	LCALL	SVRST
	LCALL	PROC1
	LCALL	WR_DATA
NOPRO1:	SETB	EA
	RET


CHKEC:	MOV	R3,#00
	MOV	R4,#0255
	MOV	B,#00
NRNO1E:	PUSH	B
	MOV	A,#024
	MUL	AB
	ADD	A,#06
	PUSH	A
	MOV	A,B
	ADDC	A,#00
	MOV	B,A
	POP	A
	MOV	DPTR,#SCODE
	ADD	A,DPL	
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,045H,NOTE1E
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,046H,NOTE1E
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,047H,NOTE1E

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,048H,NOTE1E

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,049H,NOTE1E

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,04AH,NOTE1E
	POP	B
	LJMP	GOTITE
NOTE1E:	INC	R3
	POP	B
	INC	B
	DJNZ	R4,NRNO1E
	LJMP	CBCODE

GOTITE:	CLR	EA
	INC	R3
	MOV	A,#LOWLMT
	CLR	C
	SUBB	A,R3
	JZ	OKC2
	JNC	NOPRO2	
OKC2:	MOV	A,#HGHLMT
	CLR	C
	SUBB	A,R3
	JC	NOPRO2	

	LCALL	SVEMR
	LCALL	WR_DATA
NOPRO2:	SETB	EA
	RET




	
SNDASC:	PUSH	A
	SWAP	A
	ANL	A,#0FH
	LCALL	ASCCON	
	LCALL	SNDTA	
	POP	A
	ANL	A,#0FH
	LCALL	ASCCON
	LCALL	SNDTA
	RET

ASCCON:	MOV	R7,A
	CLR	C
	SUBB	A,#09
	JZ	DECI
	JC	DECI
	MOV	A,R7
	ADD	A,#055
	RET
DECI:	MOV	A,R7
	ADD	A,#030H
	RET



CBCODE:	MOV	R3,#00
	MOV	R4,#0255
	MOV	B,#00
NRNO1B:	PUSH	B
	MOV	A,#024
	MUL	AB
	ADD	A,#012
	PUSH	A
	MOV	A,B
	ADDC	A,#00
	MOV	B,A
	POP	A
	MOV	DPTR,#SCODE
	ADD	A,DPL	
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,045H,NOTE1B
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,046H,NOTE1B
	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,047H,NOTE1B

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,048H,NOTE1B

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,049H,NOTE1B

	INC	DPTR
	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,04AH,NOTE1B
	POP	B
	LJMP	GOTITB
NOTE1B:	INC	R3
	POP	B
	INC	B
	DJNZ	R4,NRNO1B
	LJMP	NCODE

GOTITB:	CLR	EA
	INC	R3
	SETB	TOLFLG
	SETB	TOLBIT

	PUSH	R3
	MOV	A,#'+'
	LCALL	SNDTA
	POP	R3

	LJMP	SVT




NCODE:	CLR	DISFLG
	RET
DNO:	MOV	DPTR,#RNO
	MOV	A,R3
	CJNE	A,#0FFH,CR3
	LJMP	R3FF
CR3:	PUSH	R0
	LCALL	LD6C
	MOV	A,@R0
	POP	R0
	JNB	A.6,DDNO
	MOV	DPTR,#RNOT
DDNO:
;	MOV	DPTR,#RNO
R3FF:	MOV	B,#05
	MOV	A,R3
;	MOV	A,#012
	CJNE	A,#0FFH,NRBK
	MOV	A,#0
NRBK:	MUL	AB
	ADD	A,DPL
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	LCALL	FNDCDE
	MOV	R2,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	R3,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	R4,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	R5,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	R6,A
	MOV	A,040H
	MOV	B,#05
	MUL	AB
	ADD	A,#080H
	MOV	R0,A
	MOV	@R0,R2
	INC	R0
	MOV	@R0,R3
	INC	R0
	MOV	@R0,R4

	INC	R0
	MOV	@R0,R5
	INC	R0
	MOV	@R0,R6
	RET	

	SETB	DISFLG
	RET
	
RSETNO:	MOV	R0,#086H
	MOV	@R0,R3
	RET

LD6C:	PUSH	A
	MOV	A,06FH
	CJNE	A,#00,N6F0
	POP	A
	MOV	R0,#066H
	RET


N6F0:	CJNE	A,#01,N6F1
	POP	A
	MOV	R0,#067H
	RET



N6F1:	CJNE	A,#02,N6F2
	POP	A
	MOV	R0,#06CH
	RET


N6F2:	CJNE	A,#03,N6F3
	POP	A
	MOV	R0,#06DH
	RET



N6F3:	CJNE	A,#04,N6F4
	POP	A
	MOV	R0,#06EH
	RET
N6F4:	POP	A
	RET







FNDCDE:	MOV	A,#00
	MOVC	A,@A+DPTR
	PUSH	DPL
	PUSH	DPH
	MOV	B,A
	LCALL	FNDHEX
	POP	DPH
	POP	DPL
	RET


FNDCDE1:
	MOV	A,@R0
	MOV	B,A
	LCALL	FNDHEX
	RET


			


	
DELAY:	PUSH	PSW
        MOV     R3,#0FFH
DELAY1:	DJNZ	R3,DELAY1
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
	MOV	A,#0122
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
	MOV	A,#010		;*******************
PADY:	LCALL	LCDY
	DJNZ	A,PADY
	POP	A
	RET

ADELAY:	PUSH	B
	MOV	B,#010H		;CHANGE HERE IF DELAY IS MORE
AD2:	LCALL	LCDY2
	DJNZ	B,AD2
	POP	B
	RET

FNDHEX:	PUSH	R6
	MOV	DPTR,#ASCTBL
	MOV	R6,#028
	MOV	R7,#00
FNDNXT:	MOV	A,#00
	MOVC	A,@A+DPTR
	CJNE	A,B,NOT_EQL
	MOV	A,R7
	POP	R6
	RET
NOT_EQL:
	INC	R7
	INC	DPTR
	DJNZ	R6,FNDNXT
	MOV	A,#0FFH
	POP	R6
	RET

RCVDTA: CLR	EA
	JNB	RI,RCV1
        CLR	RI
	MOV	A,SBUF
	LCALL	SNDTA
	SETB	EA
	RET
RCV1:	MOV	A,#0
	SETB	EA
	RET
LCDYX:	PUSH	A
	MOV	A,#0FFH
	DJNZ	A,$
	POP	A
	RET

RCVDT:	LCALL	VOICE
	JB	P3.7,NRRST
	LCALL	LCDYX
	JB	P3.7,NRRST
	LCALL	RESET
WROFF:	JNB	P3.7,$
	LCALL	LCDYX
	LCALL	LCDYX
	LCALL	LCDYX
	LCALL	LCDYX
	LCALL	ADCD
	JNB	P3.7,WROFF
	LCALL	ADCD
NRRST:	JNB	RI,RCVDT
RCVF:	CLR	RI
	MOV	A,SBUF
	RET


RESET:	MOV	060H,061H
	MOV	061H,062H
	MOV	062H,063H
	MOV	063H,064H
	MOV	0064H,#0FFH
	
	MOV	055H,056H
	MOV	056H,057H
	MOV	057H,058H
	MOV	058H,059H
	MOV	059H,#0FFH
	LCALL	CHKBLK
	CLR	EA
	LCALL	WR_DATA
	LCALL	RD_DATA
	LCALL	PROC1
	SETB	EA
	RET





	
SNDTA:	JNB	TI,$
	CLR	TI
	MOV	SBUF,A
	RET

RVDTA:	SETB	011
	CLR	RI
	MOV	A,SBUF
	RET
	
WR_DATA: 
	CLR	EA
	SETB	DT_O

	MOV	R0,#060H  ;??
	MOV	R1,#03
	MOV	A,#00
WR_AGN:	PUSH	A
	MOV	R6,@R0
	INC	R0
	MOV	R7,@R0
	LCALL	WR_EEP
	POP	A
	INC	A
	INC	R0
	DJNZ	R1,WR_AGN




	MOV	R0,#055H  ;??
	MOV	R1,#03
	MOV	A,#05
WR5AGN:	PUSH	A
	MOV	R6,@R0
	INC	R0
	MOV	R7,@R0
	LCALL	WR_EEP
	POP	A
	INC	A
	INC	R0
	DJNZ	R1,WR5AGN



	MOV	A,#00
	MOV	C,EMRFLG
	MOV	A.0,C
	MOV	C,BCFLG
	MOV	A.1,C
	MOV	R6,A
	MOV	R7,#00
	MOV	A,#12
	LCALL	WR_EEP


	MOV	R6,066H
	MOV	R7,067H
	MOV	A,#013
	LCALL	WR_EEP


	MOV	R6,06CH
	MOV	R7,06DH
	MOV	A,#014
	LCALL	WR_EEP

	MOV	R6,06EH
	MOV	R7,#00
	MOV	A,#015
	LCALL	WR_EEP



	SETB	EA
	RET

RD_DATA: 
	CLR	EA
	SETB	DT_O

	MOV	R0,#060H  ;??
	MOV	R1,#03
	MOV	A,#0
RD_AGN:	PUSH	A
	LCALL	RD_EEP_ONE_WORD
	POP	A
	MOV	@R0,R6
	INC	R0
	MOV	@R0,R7
	INC	R0
	INC	A
	DJNZ	R1,RD_AGN



	MOV	R0,#055H  ;??
	MOV	R1,#03
	MOV	A,#05
RD5AGN:	PUSH	A
	LCALL	RD_EEP_ONE_WORD
	POP	A
	MOV	@R0,R6
	INC	R0
	MOV	@R0,R7
	INC	R0
	INC	A
	DJNZ	R1,RD5AGN


	MOV	A,#012
	LCALL	RD_EEP_ONE_WORD
	MOV	A,R6
	MOV	C,A.0
	MOV	EMRFLG,C
	MOV	C,A.1
	MOV	BCFLG,C

	MOV	A,#013
	LCALL	RD_EEP_ONE_WORD
	MOV	066H,R6
	MOV	067H,R7
	

	MOV	A,#014
	LCALL	RD_EEP_ONE_WORD
	MOV	06CH,R6
	MOV	06DH,R7

	MOV	A,#015
	LCALL	RD_EEP_ONE_WORD	
	MOV	06EH,R6
	MOV	R7,#00

	SETB	EA
	RET

SETD1:		LCALL	SETD		
		MOV	P0,A
		MOV	A,02EH
		MOV	C,A.4
;		CPL	C
		MOV	P0.1,C
		SETB	P2.4
		NOP
		NOP
		CLR	P2.4
		RET

SETDE:		RET
		PUSH	R0
		MOV	A,02BH
		ADD	A,#06BH
		MOV	R0,A
		MOV	A,@R0
		CPL	A
		MOV	02EH,A
		POP	R0
		RET
				
SETD:		LCALL	GETCDE
		RET
		
SETD2:		LCALL	SETD
		MOV	P0,A
		MOV	A,02EH
		MOV	C,A.3
;		CPL	C
		MOV	P0.1,C
		SETB	P2.5
		NOP
		NOP
		CLR	P2.5
		RET

SETD3:		LCALL	SETD
		MOV	P0,A
		MOV	A,02EH
		MOV	C,A.2
;		CPL	C
		MOV	P0.1,C
		SETB	P2.6
		NOP
		NOP
		CLR	P2.6
		RET

SETD4:		LCALL	SETD
		MOV	P0,A
		MOV	A,02EH
		MOV	C,A.1
;		CPL	C
		MOV	A,B
		MOV	P0.1,C
		SETB	P2.7
		NOP
		NOP
		CLR	P2.7
		RET

SETD5:		LCALL	SETD
		MOV	P0,A
		MOV	A,02EH
		MOV	C,A.0
;		CPL	C
		MOV	A,B
		MOV	P0.1,C
		SETB	P2.0
		NOP
		NOP
		CLR	P2.0
		RET



	
GETCDE:	;PUSH	DPL
	;PUSH	DPH
	MOV	DPTR,#TABLE
	MOVC	A,@A+DPTR
	
;	ADD	A,DPL
;	MOV	DPL,A
;	MOV	A,DPH
;	ADDC	A,#00
;	MOV	DPH,A
;	MOV	A,#00
;	MOVC	A,@A+DPTR
;	POP	DPH
;	POP	DPL
	RET

SETBIT:	CLR	013H
	MOV	A,02AH
	CJNE	A,#0,C2
	MOV	A,055H
	CJNE	A,#0FFH,NNFL1
	LJMP	CD1
NNFL1:	CJNE	A,060H,CD1
	JNB	EMRFLG,CD1
	JNB	EMRBLK,CD1
	LJMP	C21
CD1:	CLR	P3.3
C21:	SETB	013H
	INC	02AH
	RET
	
C2:	CJNE	A,#01,C3
	MOV	A,056H
	CJNE	A,#0FFH,NNFL2
	LJMP	CD2
NNFL2:	CJNE	A,061H,CD2
	JNB	EMRFLG,CD2
	JNB	EMRBLK,CD2
	LJMP	C22
CD2:	CLR	P3.2
C22:	SETB	013H
;	MOV	P1,#0FFH
;	SETB	P1.4
	INC	02AH
	RET
	
C3:	CJNE	A,#02,C4
	MOV	A,057H
	CJNE	A,#0FFH,NNFL3
	LJMP	CD3
NNFL3:	CJNE	A,062H,CD3
	JNB	EMRFLG,CD3
	JNB	EMRBLK,CD3
	LJMP	C33
CD3:	CLR	P2.3
C33:	SETB	013H
	INC	02AH
	RET
	
C4:	CJNE	A,#03,C5	
	MOV	A,058H
	CJNE	A,#0FFH,NNFL4
	LJMP	CD4
NNFL4:	CJNE	A,063H,CD4
	JNB	EMRFLG,CD4
	JNB	EMRBLK,CD4
	LJMP	C24

CD4:	CLR	P2.1
C24:	SETB	013H
;	MOV	P1,#0FFH
;	SETB	P1.4
	INC	02AH
	RET


C5:
C6:	CJNE	A,#04,C7
	MOV	A,069H
	CJNE	A,#0FFH,NNFL5
	LJMP	CD5
NNFL5:	CJNE	A,064H,CD5
	JNB	EMRFLG,CD5
	JNB	EMRBLK,CD5
	LJMP	C25


CD5:	CLR	P2.2
C25:	SETB	013H
;	MOV	P1,#0FFH
;	SETB	P1.4
	
	MOV	029H,#80H  ;??
	MOV	02BH,#00
	MOV	02AH,#00
C7:	RET
	

CLRBIT:
	SETB	P2.1
	SETB	P2.2
	SETB	P2.3
	SETB	P3.3
	SETB	P3.2
	RET

DLY:;	PUSH	A
	NOP
	NOP
	NOP
;	MOV	A,#07
;NDEL:	NOP
;	DJNZ	A,NDEL
;	POP	A
	RET




WR_EEP:	PUSH	A
	LCALL	WRITE_ENABLE_EEP
	POP	A
	LCALL	WR_EEP_ONE_WORD
	LCALL	WRITE_DISABLE_EEP
	RET


WAIT_4CYCLE
		NOP
		NOP
		NOP
		NOP
		NOP
		NOP
		RET


WR_EEP_START_BIT
		CLR	CSEL	
		CLR	DT_I	
		CLR	CLK	
		LCALL	WAIT_4CYCLE
		SETB	CSEL	
		LCALL	WAIT_4CYCLE
		SETB	DT_I	


;CLOCK_EEP	clock the EEP   data is clocked in or out
;		of EEP on the low to high transition of clock


CLOCK_EEP
		LCALL	WAIT_4CYCLE
		SETB	CLK			;set clock HIGH
		LCALL	WAIT_4CYCLE
		CLR	CLK			;set clock LOW
		RET


;WR_EEP_ACKNOWLEDGE	EEP acknowledge for write


WR_EEP_ACKNOWLEDGE
		NOP
		CLR	DT_I			;set data input to EEP LOW
		NOP
		CLR	CSEL			;deselect EEP
		NOP
		SETB	CSEL			;select EEP
		LCALL	WAIT_4CYCLE
		JNB	DT_O,$			;wait for ACK from the 9346
		NOP
		CLR	CSEL			;deselect EEP & return
		RET
		page


;WR_EEP_ONE_BYTE	write ONE byte of info. to EEP
;ENTRY		Acc. has byte to be transmitted

WR_EEP_ONE_BYTE
		SETB	CSEL			;select EEP
		MOV	R2,#8			;no of bits per byte
RPT_WR_EEP
		RLC	A			;move 7th bit to CARRY
		MOV	DT_I,C			;& CARRY as data input 
		LCALL	CLOCK_EEP
		DJNZ	R2,RPT_WR_EEP		;repeat for 8 bits & return
		RET


;WRITE_ENABLE_EEP	enable EEP to write data to it


WRITE_ENABLE_EEP
		LCALL	WR_EEP_START_BIT     ;write START bit to EEP
		MOV	A,#00110000B	     ;write enable EEP code = 30H
		LCALL	WR_EEP_ONE_BYTE	     ;write enable info.to EEP & return
		RET


;WRITE_DISABLE_EEP	disable the EEP from further writes


WRITE_DISABLE_EEP
		LCALL	WR_EEP_START_BIT	;write START bit to EEP
		MOV	A,#00H			;write disable EEP code = 00H
		LCALL	WR_EEP_ONE_BYTE		
		CLR	CSEL			;deselect EEP & return
		RET


;WR_EEP_ONE_WORD	transmit ONE word to EEP
;ENTRY		A = EEP address & R6 = LSB data R7 = MSB data


WR_EEP_ONE_WORD
		LCALL	WR_EEP_START_BIT     ;wake up EEP to accept data
		ANL	A,#3FH		     ;retain only address
		ORL	A,#40H		     ;EEP write op-code=(40H+EEP addr.)
		LCALL	WR_EEP_ONE_BYTE	     ;write address to EEP

		MOV	A,R7
		LCALL	WR_EEP_ONE_BYTE		;transmit MSB info. to EEP
		MOV	A,R6	
		LCALL	WR_EEP_ONE_BYTE		;transmit LSB info. to EEP
		LCALL	WR_EEP_ACKNOWLEDGE	;wait for EEP to acknowledge
		RET

;RD_EEP_ONE_WORD	receive one word from EEP
;ENTRY		Acc. has EEP address


RD_EEP_ONE_WORD
		ANL	A,#00111111B	      ;retain only EEP addr.
		ORL	A,#10000000B	      ;EEP read op-code=(80H+EEP addr.)
		LCALL	WR_EEP_START_BIT      ;start communication to EEP
		LCALL	WR_EEP_ONE_BYTE	      ;transmit the EEP address

		MOV	R2,#16 			;16 bits to be read
RPT_RD_EEP
		LCALL	CLOCK_EEP		;clock EEP
		MOV	C,DT_O			;get data from EEP on CARRY

		MOV	A,R6
		RLC	A			;get info. on REG.6 (LSB)
		MOV	R6,A
		MOV	A,R7
		RLC	A			;get info. on REG.7 (MSB)
		MOV	R7,A

		DJNZ	R2,RPT_RD_EEP		;repeat till 16 bits recd.
		CLR	CSEL			;deselect EEP
		RET
	
CLRMEM:		MOV	R4,#055
		MOV	A,#01
CLRAGN:		MOV	R7,#0FFH
		MOV	R6,#0FFH
		PUSH	A
		LCALL	WR_EEP
		POP	A
		INC	A
		DJNZ	R4,CLRAGN
		MOV	A,#0
		MOV	R6,A
		MOV	R7,A
		LCALL	WR_EEP
		RET









LD90:	MOV	R0,#0BCH
	SWAP	A
	MOV	B,A
	MOV	A,#0BDH
	ANL	A,#0F0H
	SWAP	A
	ORL	A,B
;	MOV	07DH,A

	MOV	R0,#0BFH
	SWAP	A
	MOV	B,A
	MOV	A,#0C0H
	ANL	A,#0F0H
	SWAP	A
	ORL	A,B
;	MOV	07CH,A




	MOV	R0,#0C2H
	SWAP	A
	MOV	B,A
	MOV	A,#0C3H
	ANL	A,#0F0H
	SWAP	A
	ORL	A,B
;	MOV	079H,A






	MOV	R0,#0C5H
	SWAP	A
	MOV	B,A
	MOV	A,#0C6H
	ANL	A,#0F0H
	SWAP	A
	ORL	A,B
;	MOV	07AH,A


	MOV	R0,#0C8H
	SWAP	A
	MOV	B,A
	MOV	A,#0BDH
	ANL	A,#0C9H
	SWAP	A
	ORL	A,B
;	MOV	07BH,A
	RET

CHKBLK:	;MOV	R0,#70H
	;MOV	B,#05
NLF7:	;MOV	A,@R0
	;JB	A.7,CK60
	;INC	R0
	;DJNZ	B,NLF7
	;CLR	TOLFLG


CK60:	MOV	R0,#60H
	MOV	B,#05
NLF:	MOV	A,@R0
;	SETB	A.7
	CJNE	A,#0FFH,NAF
	INC	R0
	DJNZ	B,NLF

;	CLR	EA
;	LCALL	WR_DATA
;	SETB	EA
	SETB	BLKFLG
	CLR	P1.5
	CLR	BEPFLG
	CLR	EMRFLG
	CLR	EMRBLK
	CLR	TOLFLG
	CLR	TOLBIT
	CLR	BCFLG
	CLR	VOFLG
	CLR	VO1FLG
	MOV	066H,#00
	MOV	067H,#00
	MOV	06CH,#00
	MOV	06DH,#00
	MOV	06EH,#00




	
	RET
NAF:	CLR	BLKFLG

	MOV	R0,#55H
	MOV	B,#05
NLF2:	MOV	A,@R0
	SETB	A.7
	CJNE	A,#0FFH,NAF2
	INC	R0
	DJNZ	B,NLF2

;	CLR	EA
;	LCALL	WR_DATA
;	SETB	EA
	CLR	EMRFLG
	CLR	EMRBLK

;	MOV	04CH,#0FFH
;	MOV	04DH,#03
;	MOV	04BH,#0FFH
	CLR	BCFLG
;	CLR	VOFLG
;	CLR	VO1FLG	
	RET
NAF2:	CLR	BLKFLG
	RET

NOBL:	RET

BLINK:	JB	BLKFLG,BLED
	MOV	03CH,#0200
N3B0:	RET

BLED:	DJNZ	03CH,N3B0
	MOV	03CH,#0200
	JB	BFLG,DISBL
	SETB	BFLG
	MOV	R0,#084H
	MOV	@R0,#28
	RET
DISBL:
	CLR	BFLG
	MOV	R0,#084H
	MOV	@R0,#027
	RET




	
;---------------------------------

ISR:	CLR	EA
	DJNZ	02DH,ISRE
	
	PUSH	A
      	PUSH	PSW
	PUSH	R0
	PUSH	B
	PUSH	DPH
	PUSH	DPL
	LJMP	ISREE
ISRE:	LJMP	ENDPT	
ISREE:	MOV	02DH,#03 ;CHANGE HERE FOR SCANNING

	LCALL	CHKETM


	LCALL	CHKVO
	LCALL	BLINK
	LCALL	CHKBEP
	LCALL	CKBEP1
	LCALL	CHKBLK
;	MOV	P1,#0FFH
;	SETB	P1.4
	LCALL	CLRBIT
	MOV	P0,#0FFH
	MOV	A,#07	
	DJNZ	A,$

	LCALL	SETDE

	MOV	R0,029H
	MOV	A,@R0
	LCALL	SETD1

	INC	R0

	MOV	A,@R0
	LCALL	SETD2
	INC	R0
	MOV	A,@R0
;	ANL	A,#0FH
	LCALL	SETD3
	INC	R0
	MOV	A,@R0
	LCALL	SETD4
	INC	R0
	MOV	A,@R0
	LCALL	SETD5
;	POP	A
;	INC	R0
;	MOV	A,@R0
;	ANL	A,#0FH
;	LCALL	SETD5
;     	SWAP	A
;	ORL	A,B
;	MOV	P0,A

;	SETB	P1.6
;	SETB	P1.7
;	SETB	P1.5
;	SETB	P3.3

	INC	R0
	MOV	029H,R0

BLK:	PUSH	A
	LCALL	SETBIT
	POP	A


BLK1:	
ENDPTP: POP	DPL
	POP	DPH
	POP	B
	POP	R0
	POP	PSW
	POP	A
ENDPT:	SETB	EA
	RETI
;-------------------------------------------------------------
CHKETM:	JB	EMRFLG,BDIS
	CLR	EMRBLK
NTO:	RET
BDIS:	DJNZ	06AH,NTO
	MOV	06AH,#0FFH
	CPL	EMRBLK
	RET


CHKVO:	JB	VOFLG,DEC7B
	RET
DEC7B:	MOV	A,07BH
	CJNE	A,#00,N7B0
	LJMP	DEC7C
N7B0:	DJNZ	07BH,DEC7C
	CLR	P3.4
DEC7C:	MOV	A,07CH
	CLR	C
	SUBB	A,#01
	MOV	07CH,A
	MOV	A,07DH
	SUBB	A,#00
	MOV	07DH,A
	CJNE	A,#00,N7D0
	MOV	A,07CH
	CJNE	A,#0,N7C0
	CLR	VOFLG
	CLR	VO1FLG
N7C0:	RET


N7D0:	CLR	C
	SUBB	A,#04
	JC	N7C0
	MOV	07DH,#03
	RET


CHK3F:	JNB	BCFLG,NBC1
	SETB	P1.5
	RET
NBC1:

	MOV	A,03FH
	CJNE	A,#00,N3F0
	RET
N3F0:	CJNE	A,#01,N3F1
	LCALL	LP3F01
	RET
N3F1:	CJNE	A,#02,N3F02
	LCALL	LP3F02
	RET
N3F02:	CJNE	A,#03,N3F3
	LCALL	LP3F03
	RET

N3F3:	RET


LP3F01:	MOV	A,060H
;	SETB	A.7
	CJNE	A,#0FFH,N8FF
	MOV	03FH,#00
	MOV	03DH,#00
	CLR	P1.5
	RET
N8FF:	SETB	P1.5
	DJNZ	03EH,M3E0
	MOV	03EH,#<BEPON
	DJNZ	07FH,M3E0
	MOV	03EH,#<BEPOF
	MOV	07FH,#>BEPOF

	MOV	03FH,#02
	CLR	P1.5

	RET
M3E0:	RET


LP3F02:	CLR	P1.5
	DJNZ	03EH,M13E0
	MOV	03EH,#<BEPOF
	DJNZ	07FH,M13E0
	MOV	07FH,#>BEPOF
	INC	03DH
	MOV	A,03DH
	CJNE	A,#NOBEP,SET3F1
	MOV	027H,#BEPGP ;040	
	MOV	03EH,#<BEPON
	MOV	07FH,#>BEPON

	MOV	03FH,#03
	MOV	03DH,#00
	RET
SET3F1:	

	MOV	03EH,#<BEPON
	MOV	07FH,#>BEPON



	MOV	03FH,#01
	RET

M13E0:	RET

LP3F03:	CLR	P1.5
	DJNZ	03EH,M3E03
	MOV	03EH,#<BEPON
	DJNZ	07FH,M3E03 
	MOV	07FH,#>BEPON

	DJNZ	027H,M3E03
	MOV	03EH,#<BEPON
	MOV	07FH,#>BEPON
	MOV	03FH,#01
	MOV	03DH,#00
	RET
M3E03:	RET

CHKBEP:	JB	BEPFLG,YBEP
;	MOV	03FH,#00
;	MOV	03EH,#020
;	MOV	03DH,#0
;	CLR	BEPFLG
;	RET	
YBEP:	LCALL	CHK3F
	RET



CKBEP1:;	MOV	A,04CH
;	CLR	C
;	SUBB	A,#01
;	MOV	04CH,A
;	MOV	A,04DH
;	SUBB	A,#00
;	MOV	04DH,A
;	MOV	A,04CH
;	CJNE	A,#0,N4C0
;	MOV	A,04DH
;	CJNE	A,#0,N4C0
;	MOV	03EH,#0FFH
;	MOV	03FH,#07
;	MOV	04CH,#0FFH
;	MOV	04DH,#010

	JB	BLKFLG,N4C0
;	SETB	BEPFLG
;	SETB	P1.5

	JNB	BCFLG,CEMF
	LCALL	VOICE4
	LJMP	EVO

CEMF:	JNB	EMRFLG,NEMR
	LCALL	VOICE3
	LJMP	EVO
NEMR:	LCALL	VOICE2
EVO:;	MOV	04CH,#0FFH
	;MOV	04DH,#010
N4C0:	RET

;------------------------------------------------------------------
LLDLY:	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD

	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD

	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	LCALL	ADCD
	RET

S30:	MOV	A,075H
S301:	MOV	C,A.0
	MOV	P1.0,C
	MOV	C,A.1
	MOV	P1.1,C
	MOV	C,A.2
	MOV	P1.2,C
	MOV	C,A.3
	MOV	P1.3,C
	MOV	C,A.4
	MOV	P1.4,C
	RET

CHK70:	MOV	A,070H
	CJNE	A,#0FFH,N70F6
;	CLR	P3.4
	RET
N70F6:	
NE65:	PUSH	A
	MOV	070H,071H
	MOV	071H,072H
	MOV	072H,073H
	MOV	073H,074H
	MOV	074H,#0FFH
	POP	A
	LCALL	GETRNN
	RET


GETRNN: MOV	DPTR,#RNO
	PUSH	A
	CLR	A.7
	MOV	B,#05
	MUL	AB
	ADD	A,DPL
	MOV	DPL,A
	MOV	A,DPH
	ADDC	A,B
	MOV	DPH,A
	LCALL	FNDCDE
	MOV	076H,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	077H,A	
	INC	DPTR
	LCALL	FNDCDE
	MOV	078H,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	079H,A
	INC	DPTR
	LCALL	FNDCDE
	MOV	07AH,A
	POP	A
	MOV	075H,#016
	JNB	A.7,NOTT
	MOV	075H,#018
NOTT:	SETB	ANFLG
	RET	


VOICE3:	MOV	A,#17
	LCALL	S301
	SETB	P3.4
	MOV	07BH,#0FFH
	MOV	07CH,#0FFH
	MOV	07DH,#03
	SETB	VOFLG
	SETB	VO1FLG
	RET


VOICE4:	MOV	A,#18
	LCALL	S301
	SETB	P3.4
	MOV	07BH,#0FFH
	MOV	07CH,#0FFH
	MOV	07DH,#03
	SETB	VOFLG
	SETB	VO1FLG
	RET



VOICE2:	JNB	ANFLG,CBEV
	RET
CBEV:	MOV	A,#19
	LCALL	S301
	SETB	P3.4
	MOV	07BH,#0FFH
	MOV	07CH,#0FFH
	MOV	07DH,#03
	SETB	VOFLG
	SETB	VO1FLG
	RET





VOICE:	JB	VOFLG,NAAC
	JB	ANFLG,ANNO
	LCALL	CHK70
NAAC:	RET
ANNO:	MOV	A,075H
	CJNE	A,#0FFH,N7FF5
	CLR	ANFLG
	CLR	VOFLG
	CLR	P3.4
	RET
N7FF5:	LCALL	S30
	SETB	P3.4
	MOV	07BH,#0FFH
	MOV	07CH,#0FFH
	MOV	07DH,#03
	MOV	075H,076H
	MOV	076H,077H
	MOV	077H,078H
	MOV	078H,079H
	MOV	079H,07AH
	MOV	07AH,#0FFH
	SETB	VOFLG
	RET


	



;-----------------------------------------


SCODE:





;11000011
        DB       AAH
        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;11000111
        DB       AAH
        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;11001011
        DB       AAH
        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;11001111
        DB       AAH
        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;11010011
        DB       AAH
        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;11010111
        DB       AAH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;11011011
        DB       AAH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;11011111
        DB       AAH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;11100011
        DB       AAH
        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;11100111
        DB       AAH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;11101011
        DB       AAH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;11101111
        DB       AAH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;11110011
        DB       AAH
        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;11110111
        DB       AAH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;11111011
        DB       AAH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;11111111
        DB       AAH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;10000011
        DB       A5H
        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;10000111
        DB       A5H
        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;10001011
        DB       A5H
        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;10001111
        DB       A5H
        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;10010011
        DB       A5H
        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;10010111
        DB       A5H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;10011011
        DB       A5H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;10011111
        DB       A5H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;10100011
        DB       A5H
        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;10100111
        DB       A5H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;10101011
        DB       A5H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;10101111
        DB       A5H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;10110011
        DB       A5H
        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;10110111
        DB       A5H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;10111011
        DB       A5H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;10111111
        DB       A5H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;01000011
        DB       5AH
        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;01000111
        DB       5AH
        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;01001011
        DB       5AH
        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;01001111
        DB       5AH
        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;01010011
        DB       5AH
        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;01010111
        DB       5AH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;01011011
        DB       5AH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;01011111
        DB       5AH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;01100011
        DB       5AH
        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;01100111
        DB       5AH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;01101011
        DB       5AH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;01101111
        DB       5AH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;01110011
        DB       5AH
        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;01110111
        DB       5AH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;01111011
        DB       5AH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;01111111
        DB       5AH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;00000011
        DB       55H
        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;00000111
        DB       55H
        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;00001011
        DB       55H
        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;00001111
        DB       55H
        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;00010011
        DB       55H
        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;00010111
        DB       55H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;00011011
        DB       55H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;00011111
        DB       55H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;00100011
        DB       55H
        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;00100111
        DB       55H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;00101011
        DB       55H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;00101111
        DB       55H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;00110011
        DB       55H
        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH

;00110111
        DB       55H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH

;00111011
        DB       55H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH

;00111111
        DB       55H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH

;11000010
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;11000110
        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;11001010
        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;11001110
        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;11010010
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;11010110
        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;11011010
        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;11011110
        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;11100010
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;11100110
        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;11101010
        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;11101110
        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;11110010
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;11110110
        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;11111010
        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;11111110
        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;10000010
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;10000110
        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;10001010
        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;10001110
        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;10010010
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;10010110
        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;10011010
        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;10011110
        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;10100010
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;10100110
        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;10101010
        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;10101110
        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;10110010
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;10110110
        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;10111010
        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;10111110
        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;01000010
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;01000110
        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;01001010
        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;01001110
        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;01010010
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;01010110
        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;01011010
        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;01011110
        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;01100010
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;01100110
        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;01101010
        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;01101110
        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;01110010
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;01110110
        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;01111010
        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;01111110
        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;00000010
        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;00000110
        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;00001010
        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;00001110
        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;00010010
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;00010110
        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;00011010
        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;00011110
        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;00100010
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;00100110
        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;00101010
        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;00101110
        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;00110010
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH

;00110110
        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH

;00111010
        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH

;00111110
        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH

;11000001
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;11000101
        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;11001001
        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;11001101
        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;11010001
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;11010101
        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;11011001
        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;11011101
        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;11100001
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;11100101
        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;11101001
        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;11101101
        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;11110001
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;11110101
        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;11111001
        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;11111101
        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;10000001
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;10000101
        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;10001001
        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;10001101
        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;10010001
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;10010101
        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;10011001
        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;10011101
        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;10100001
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;10100101
        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;10101001
        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;10101101
        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;10110001
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;10110101
        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;10111001
        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;10111101
        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;01000001
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;01000101
        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;01001001
        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;01001101
        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;01010001
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;01010101
        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;01011001
        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;01011101
        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;01100001
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;01100101
        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;01101001
        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;01101101
        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;01110001
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;01110101
        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;01111001
        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;01111101
        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;00000001
        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;00000101
        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;00001001
        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;00001101
        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;00010001
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;00010101
        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;00011001
        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;00011101
        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;00100001
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;00100101
        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;00101001
        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;00101101
        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;00110001
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH

;00110101
        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH

;00111001
        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH

;00111101
        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH

;11000000
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;11000100
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;11001000
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;11001100
        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;11010000
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;11010100
        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;11011000
        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;11011100
        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;11100000
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;11100100
        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;11101000
        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;11101100
        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;11110000
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;11110100
        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;11111000
        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;11111100
        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       AAH
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;10000000
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;10000100
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;10001000
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;10001100
        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;10010000
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;10010100
        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;10011000
        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;10011100
        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;10100000
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;10100100
        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;10101000
        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;10101100
        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;10110000
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;10110100
        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;10111000
        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;10111100
        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       A5H
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;01000000
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;01000100
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;01001000
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;01001100
        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;01010000
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;01010100
        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;01011000
        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;01011100
        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;01100000
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;01100100
        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;01101000
        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;01101100
        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;01110000
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;01110100
        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;01111000
        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;01111100
        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       5AH
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;00000000
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;00000100
        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;00001000
        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;00001100
        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;00010000
        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;00010100
        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;00011000
        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;00011100
        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       5AH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;00100000
        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;00100100
        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;00101000
        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;00101100
        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       A5H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH

;00110000
        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       55H
        DB       55H
        DB       55H
        DB       5AH

;00110100
        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       5AH
        DB       55H
        DB       55H
        DB       5AH

;00111000
        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       A5H
        DB       55H
        DB       55H
        DB       5AH

;00111100
        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       A5H
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       5AH
        DB       55H

        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       A5H

        DB       55H
        DB       AAH
        DB       AAH
        DB       55H
        DB       55H
        DB       5AH



;------------------------------------------------------

;------------------------------------------------------

ASCTBL:	DB	'0'	;0
	DB	'1'
	DB	'2'
	DB	'3'
	DB	'4'
	DB	'5'
	DB	'6'
	DB	'7'
	DB	'8'
	DB	'9'
	DB	'A'
	DB	'B'
	DB	'C'
	DB	'D'
	DB	'E'
	DB	'F'
	DB	'G'
	DB	'H'
	DB	'J'
	DB	'L'
	DB	'N'
	DB	'O'
	DB	'P'
	DB	'R'
	DB	'T'
	DB	'U'
	DB	'Y'
	DB	' '


;EFABGC.D
TABLE:	DB	00AH
	DB	0EBH
	DB	046H
	DB	0C2H
	DB	0A3H
	DB	092H
	DB	012H 
	DB	0CBH 
	DB	002H
	DB	082H
	DB	003H  ;A
	DB	032H  ;B
	DB	01EH  ;C
	DB	062H  ;D
	DB	016H  ;E
	DB	017H  ;F
	DB	01AH  ;G
	DB	023H  ;H
	DB	0EAH  ;J
	DB	03EH  ;L
	DB	073H  ;N
	DB	072H  ;O
	DB	007H  ;P
	DB	077H  ;R
	DB	036H  ;T
	DB	02AH  ;U
	DB	0A2H  ;Y
	DB	0FFH  ;' '
	DB	0F7H  ;

RNO:	 DB	   '     '
         DB        '  01A';1
         DB        '  01B';2
         DB        '  02A';3
         DB        '  02B';4  
         DB        '  03A';5
         DB        '  03B';6
         DB        '  04A';7
         DB        '  04B';8 
         



RNOT:	 DB       '     '
	 DB       '   1T'
         DB       '   2T'
         DB       '   3T'
         DB       '   4T'
         DB       '   5T'
         DB       '   6T'
         DB       '   7T'
         DB       '   8T'
         DB       '   9T'
         DB       '  10T'
         DB       '  11T'
         DB       '  12T'
         DB       '  13T'
         DB       '  14T'
         DB       '  15T'
         DB       '  16T'
         DB       '  17T'
         DB       '  18T'
         DB       '  19T'
         DB       '  20T'
         DB       '  21T'
         DB       '  22T'
         DB       '  23T'
         DB       '  24T'
         DB       '  25T'
         DB       '  26T'
         DB       '  27T'
         DB       '  28T'
         DB       '  29T'
         DB       '  30T'
         DB       '  31T'
         DB       '  32T'
         DB       '  33T'
         DB       '  34T'
         DB       '  35T'
         DB       '  36T'
         DB       '  37T'
         DB       '  38T'
         DB       '  04T'
         DB       '  40T'
         DB       '  41T'
         DB       '  42T'
         DB       '  03T'
         DB       '  04T'
         DB       '  05T'
         DB       '  46T'
         DB       '  47T'
         DB       '  48T'
         DB       '  49T'
         DB       '  50T'
         DB       '  51T'
         DB       '  52T'
         DB       '  53T'
         DB       '  54T'
         DB       '  55T'
         DB       '  56T'
         DB       '  57T'
         DB       '  58T'
         DB       '  59T'
         DB       '  60T'
         DB       '  61T'
         DB       '  62T'
         DB       '  63T'
         DB       '  64T'
         DB       '  65T'
         DB       '  66T'
         DB       '  67T'
         DB       '  68T'
         DB       '  69T'
         DB       '  70T'
         DB       '  71T'
         DB       '  72T'
         DB       '  73T'
         DB       '  74T'
         DB       '  75T'
         DB       '  76T'
         DB       '  77T'
         DB       '  78T'
         DB       '  79T'
         DB       '  80T'
         DB       '  81T'
         DB       '  82T'
         DB       '  83T'
         DB       '  84T'
         DB       '  85T'
         DB       '  86T'
         DB       '  87T'
         DB       '  88T'
         DB       '  89T'
         DB       '  90T'
         DB       '  91T'
         DB       '  92T'
         DB       '  93T'
         DB       '  94T'
         DB       '  95T'
         DB       '  96T'
         DB       '  97T'
         DB       '  98T'
         DB       '  99T'
         DB       ' 100T'
         DB       ' 101T'
         DB       ' 102T'
         DB       ' 103T'
         DB       ' 104T'
         DB       ' 105T'
         DB       ' 106T'
         DB       ' 107T'
         DB       ' 108T'
         DB       ' 109T'
         DB       ' 110T'
         DB       ' 111T'
         DB       ' 112T'
         DB       ' 113T'
         DB       ' 114T'
         DB       ' 115T'
         DB       ' 116T'
         DB       ' 117T'
         DB       ' 118T'
         DB       ' 119T'
         DB       ' 120T'
         DB       ' 121T'
         DB       ' 122T'
         DB       ' 123T'
         DB       ' 124T'
         DB       ' 125T'
         DB       ' 126T'
         DB       ' 127T'
         DB       ' 128T'
         DB       ' 129T'
         DB       ' 130T'
         DB       ' 131T'
         DB       ' 132T'
         DB       ' 133T'
         DB       ' 134T'
         DB       ' 135T'
         DB       ' 136T'
         DB       ' 137T'
         DB       ' 138T'
         DB       ' 139T'
         DB       ' 140T'
         DB       ' 141T'
         DB       ' 142T'
         DB       ' 143T'
         DB       ' 144T'
         DB       ' 145T'
         DB       ' 146T'
         DB       ' 147T'
         DB       ' 148T'
         DB       ' 149T'
         DB       ' 150T'
         DB       ' 151T'
         DB       ' 152T'
         DB       ' 153T'
         DB       ' 154T'
         DB       ' 155T'
         DB       ' 156T'
         DB       ' 157T'
         DB       ' 158T'
         DB       ' 159T'
         DB       ' 160T'
         DB       ' 161T'
         DB       ' 162T'
         DB       ' 163T'
         DB       ' 164T'
         DB       ' 165T'
         DB       ' 166T'
         DB       ' 167T'
         DB       ' 168T'
         DB       ' 169T'
         DB       ' 170T'
         DB       ' 171T'
         DB       ' 172T'
         DB       ' 173T'
         DB       ' 174T'
         DB       ' 175T'
         DB       ' 176T'
         DB       ' 177T'
         DB       ' 178T'
         DB       ' 179T'
         DB       ' 180T'
         DB       ' 181T'
         DB       ' 182T'
         DB       ' 183T'
         DB       ' 184T'
         DB       ' 185T'
         DB       ' 186T'
         DB       ' 187T'
         DB       ' 188T'
         DB       ' 189T'
         DB       ' 190T'
         DB       ' 191T'
         DB       ' 192T'
         DB       ' 193T'
         DB       ' 194T'
         DB       ' 195T'
         DB       ' 196T'
         DB       ' 197T'
         DB       ' 198T'
         DB       ' 199T'
         DB       ' 200T'
         DB       ' 201T'
         DB       ' 202T'
         DB       ' 203T'
         DB       ' 204T'
         DB       ' 205T'
         DB       ' 206T'
         DB       ' 207T'
         DB       ' 208T'
         DB       ' 209T'
         DB       ' 210T'
         DB       ' 211T'
         DB       ' 212T'
         DB       ' 213T'
         DB       ' 214T'
         DB       ' 215T'
         DB       ' 216T'
         DB       ' 217T'
         DB       ' 218T'
         DB       ' 219T'
         DB       ' 220T'
         DB       ' 221T'
         DB       ' 222T'
         DB       ' 223T'
         DB       ' 224T'
         DB       ' 225T'
         DB       ' 226T'
         DB       ' 227T'
         DB       ' 228T'
         DB       ' 229T'
         DB       ' 230T'
         DB       ' 231T'
         DB       ' 232T'
         DB       ' 233T'
         DB       ' 234T'
         DB       ' 235T'
         DB       ' 236T'
         DB       ' 237T'
         DB       ' 238T'
         DB       ' 239T'
         DB       ' 240T'
         DB       ' 241T'
         DB       ' 242T'
         DB       ' 243T'
         DB       ' 244T'
         DB       ' 245T'
         DB       ' 246T'
         DB       ' 247T'
         DB       ' 248T'
         DB       ' 249T'
         DB       ' 250T'
         DB       ' 251T'
         DB       ' 252T'
         DB       ' 253T'
         DB       ' 254T'
         DB       ' 255T'






































	END



