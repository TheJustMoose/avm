;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; АмперВольтМетр для домашнего блока питания
;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
#ifdef tiny461
	.include "tn461def.inc"
#else
	.include "tn26def.inc"

	#define	SPL	SP
	#define	ACSRA	ACSR
	#define TCNT0L	TCNT0
	#define eearl	eear
	#define	TCCR0B	TCCR0
#endif

.LISTMAC
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; Версия 32 прошивки.
#define	VERSION	1, 0x0F, 0, 0x0F, 3, 2	; 1 0 32
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Распиновка:
;
; PA0: Uout / 10	используются старшие 8 разрядов
; PA1: Iout		младшие 8 разрядов
; PA2: Imax		8 битов, значения те же, что и на Iout
; PA4: термистор	все 10 разрядов
; PA5: Urectif / 20	старшие 9 разрядов?
;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.MACRO	SHR_W
	clc
	ror	@0H
	ror	@0L
.ENDMACRO
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.MACRO	SHL_W
	clc
	rol	@0L
	rol	@0H
.ENDMACRO
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.MACRO	LOAD_Z_FOR_LPM
	ldi	ZL, LOW(2*@0)
	ldi	ZH, HIGH(2*@0)
.ENDMACRO
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.MACRO	InitAnaComp
	; отключаем нафиг аналоговый компаратор (чтобы почем зря ток не кушал)
	sbi	ACSRA, ACD
.ENDMACRO
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.MACRO	pushf
	in	sreg_copy, SREG
.ENDMACRO
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.MACRO	popf
	out	SREG, sreg_copy
.ENDMACRO
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.equ	IO_PORT		=PORTB
.equ	IO_DIR		=DDRB
.equ	I2C		=PORTB
.equ	I2C_DIR		=DDRB
.equ	I2C_IN		=PINB

.equ	SCL		=PORTB2
.equ	SDA		=PORTB0

; состояния usi
.equ	USI_DATA_END	=0
.equ	USI_WAIT_ACK	=1
.equ	USI_BIT_END	=3

.equ	POWER_PORT	=PORTA
.equ	POWER_DDR	=DDRA
.equ	POWER		=PORTA7

.equ	CHARGE_PORT	=PORTA
.equ	CHARGE_DDR	=DDRA
.equ	CHARGE		=PORTA6

.equ	BACKLIGHT_PORT	=PORTA
.equ	BACKLIGHT_DDR	=DDRA
.equ	BACKLIGHT	=PORTA3

.equ	COOLER_PORT	=PORTB
.equ	COOLER_DDR	=DDRB
.equ	COOLER		=PORTB6

.equ	LCD_ADDR	=0x70
.equ	TO_BE_CONTINUED	=0x80
; команды индикатора
.equ	CMD_POINTER	=0x00
.equ	CMD_MODE_SET	=0x40
.equ	CMD_DEV_SELECT	=0x60
.equ	CMD_BLINK	=0x70
.equ	CMD_BANK_SELECT	=0x78
; параметры команды CMD_MODE_SET
.equ	MODE_STATIC	=0x01
.equ	MODE_MUX2	=0x02
.equ	MODE_MUX3	=0x03
.equ	MODE_MUX4	=0x00

.equ	MODE_1_3_BIAS	=0x00
.equ	MODE_1_2_BIAS	=0x04

.equ	MODE_LCD_ENABLE	=0x08
.equ	MODE_LCD_DISABLE=0x00

.equ	MODE_POWER_SAVE	=0x10
; параметры команды CMD_BLINK
.equ	MODE_BLINK_OFF	=0x00
.equ	MODE_BLINK_2HZ	=0x01
.equ	MODE_BLINK_1HZ	=0x02
.equ	MODE_BLINK_05HZ	=0x03

.equ	MODE_BLINK_ALT	=0x04
; совокупность параметров для оживления (инициализации) индикатора
.equ	MODE_INIT	=MODE_MUX2 | MODE_1_2_BIAS | MODE_LCD_ENABLE

; константы для настройки АЦП
.equ	ADC_256V	=1 << REFS1	; 2.56В, без внешних пинов (без PA3)
.equ	ADC_AVCC	=0		; AVCC
.equ	ADC_ADLAR	=1 << ADLAR
.equ	ADC_CK128	=0x07
.equ	ADMUX_INIT	=ADC_256V	; | ADC_ADLAR

; кодировка :)
.equ	MINUS		=0x0B	; позиция в пределах таблицы знакогенератора
.equ	DEGREE		=0x0C
.equ	BLANK		=0x0F
.equ	DECIMAL		=0x01	; десятичная точка (маска)

; Данные хранятся в порядке сбора.
; Канал1, Канал2, Канал3..., Канал1 (точка2), Канал2 (точка2)...
; Все значения 16-ти битные.
; Вслед за ними идут: нормированно-усредненное и предыдущее значения.
.equ	AVG_POINT	=5	; число точек усреднения
.equ	CHANNEL_DATA_SIZE	=2 + 2 + 2*AVG_POINT	; объем данных по одному каналу

; константы для таймера 0
.equ	TIMER0_STOP	=0
.equ	TIMER0_CK_64	=3
.equ	TIMER0_CK_1024	=5
.equ	TIMER0_PRELOAD	=176

; управление резисторами подтяжки :)
.equ	PULLUP_DISABLE	=1 << PUD

; константы управления сном
.equ	SLEEP_ENABLE	=1 << SE
.equ	SLEEP_ADC	=SLEEP_ENABLE | 1 << SM0
.equ	SLEEP_IDLE	=SLEEP_ENABLE

.equ	CHANNEL_LIMIT	=5	; количество обрабатываемых каналов АЦП

; нумерация каналов
.equ	CHNL_U_OUT	=0
.equ	CHNL_I_OUT	=1
.equ	CHNL_I_MAX	=2
.equ	CHNL_TEMP	=3	; температура
.equ	CHNL_RECTIF	=4	; напряжение на выпрямителе

; адреса RAM с 0 по 9 отведены под буфер LCD индикатора
; 0 1 2 3 4 5 6 7 8 9
;   1 9.9     1.9 9
;.equ	LCD_START	=SRAM_START
.equ	U_POS		=1
.equ	I_POS		=6

; 0 1 2 3 4 5 6 7 8 9
;       1.9 9
.equ	I_MAX_POS	=3

; 0 1 2 3 4 5 6 7 8 9
;     6 5.5 3 6
.equ	P_POS		=2

; 0 1 2 3 4 5 6 7 8 9
; - 1 0 d     0.1 0 0
;   0 1 d   5 0.0 0 0
; 1 0 0 d   1 5 0.0 0
.equ	T_POS		=0
.equ	PD_POS		=5

; 0 1 2 3 4 5 6 7 8 9
;       5 1.2
.equ	U_RECT		=3

; 0 1 2 3 4 5 6 7 8 9
; 2     C A L I b r
; 2 S A V E d
.equ	CHNL_POS	=0
.equ	MSG_POS		=3

; число позиций на индикаторе
.equ	LCD_LIM		=10

; константы для кнопок и антидребезга
.equ	LASTBIT		=3	; последний бит регистра антидребезга
.equ	LASTBIT_MASK	=1 << LASTBIT
.equ	BTNS_PORT	=PINB	; порт для кнопок
.equ	BTN_MODE_PIN	=PINB3	; номер пина, на котором висит кнопка Mode
.equ	BTN_POWER_PIN	=PINB1	; номер пина, на котором висит кнопка Mode
.equ	BTN_MODE	=0	; номер бита, в котором лежит кнопка
.equ	BTN_POWER	=2	; номер бита, в котором лежит кнопка
.equ	BTN_MASK	=1 << BTN_MODE | 1 << BTN_POWER	; маска, позволяющая убить все биты, кроме кнопочных

; Режимы отображения данных:
.equ	VIEWMODE_U_I	=0	; отображается значения напряжения и тока
.equ	VIEWMODE_I_MAX	=1	; отображается ограничение по максимальному току
.equ	VIEWMODE_P	=2	; отображается мощность, потребляемая нагрузкой
.equ	VIEWMODE_TPD	=3	; отображается температура радиатора устройства и рассеиваемая мощность
.equ	VIEWMODE_URECT	=5	; отображается напряжение на выпрямителе
.equ	LASTMODE	=VIEWMODE_TPD	; напряжение выпрямителя не отображаем

; чувствительность к изменению предельного тока
; если ток скакнул на такое значение - значит надо сменить режим отображения
.equ	VAL_CHANGE_THRESHOLD	=10

; время автоматического возврата в предыдущий режим, для случая, когда показываем юзеру предельный ток
.equ	RETURN_TIME	=200	; считываем данные 10 раз в секунду... через 2 секунды вернемся

; предельная рабочая температура
.equ	OVERHEAT_OFF	=937	; это 90 градусов (см. таблицу в tcalc_bin.zip)
; температура, при которой железку можно включить обратно
.equ	OVERHEAT_ON	=668	; это 40 градусов (см. таблицу в tcalc_bin.zip)
; температуры включения/выключения вентилятора
.equ	COOLER_ON	=712	; 45 градусов
.equ	COOLER_OFF	=668	; 40 градусов
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Регистры
.def	btn_mode_reg	=R0	; регистр антидребезга для кнопки Mode
.def	btn_power_reg	=R1	; регистр антидребезга для кнопки Power

.def	valL		=R2
.def	valH		=R3

.def	freq_k		=R4
.def	norm_factor	=R5

.def	return_timer	=R6	; считаем, сколько времени осталось до автоматического возврата в предыдущий режим
.def	btns		=R7	; кнопка с битиками нажатых кнопок
.def	btns_prev	=R8	; а это предыдущее состояние нажатости кнопок
.def	mode		=R9	; режим отображения данных
.def	prev_mode	=R10	; предыдущий режим отображения данных (для автовозврата по таймеру)

.def	sreg_copy	=R11
; Считаем, что блоки 1, 2, 3, 4 одновременно использоваться не могут.
; блок 1, для умножения
.def	mc8u		=R16	;multiplicand
.def	mp8u		=R17	;multiplier
.def	m8uL		=R17	;result Low byte
.def	m8uH		=R18	;result High byte
.def	mcnt8u		=R19	;loop counter
; блок 1.5 для 16 битного умножения
.def	mc16uL		=r16	;multiplicand low byte
.def	mc16uH		=r17	;multiplicand high byte
.def	mp16uL		=r18	;multiplier low byte
.def	mp16uH		=r19	;multiplier high byte
.def	m16u0		=r18	;result byte 0 (LSB)
.def	m16u1		=r19	;result byte 1

.def	m16u2		=r20	;result byte 2
.def	m16u3		=r21	;result byte 3 (MSB)
.def	mcnt16u		=r22	;loop counter


; блок 2, просто для работы
.def	temp1		=R16
.def	temp2		=R17
.def	odata		=R18
.def	sym		=R19
.def	pos		=R20

; блок 3, для деления
.def	drem16uL	=R14	; остаток
.def	drem16uH	=R15

.def	dres16uL	=R16	; результат
.def	dres16uH	=R17
.def	dd16uL		=R16	; делимое
.def	dd16uH		=R17
.def	dv16uL		=R18	; делитель
.def	dv16uH		=R19
.def	dcnt16u		=R20

; блок 4, для преобразования в BCD
.equ	AtBCD0		=13		;address of tBCD0
.equ	AtBCD2		=15		;address of tBCD1

.def	tBCD0		=R13		;BCD value digits 1 and 0
.def	tBCD1		=R14		;BCD value digits 3 and 2
.def	tBCD2		=R15		;BCD value digit 4
.def	fbinL		=R16		;binary value Low byte
.def	fbinH		=R17		;binary value High byte
.def	cnt16a		=R18		;loop counter
.def	tmp16a		=R19		;temporary value

; прочие регистры
.def	adcvL		=R21	; перекрывается с умножением
.def	adcvH		=R22	; перекрывается с умножением
.def	param		=R23
.def	cnt		=R24

.def	channel_cnt	=R25	; счетчик каналов

; указатель на пустую ячейку для записи данных из АЦП
#define	dataL		XL	; R26
#define	dataH		XH	; R27
#define data		X

; указатель, используется для гуляния по буферу индикатора и буферу считанных из АЦП значений 
#define	ptrL		YL	; R28
#define	ptrH		YH	; R29
#define	ptr		Y
; вспомогательный указатель
#define	qtrL		ZL	; R30
#define	qtrH		ZH	; R31
#define	qtr		Z
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.CSEG
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Векторы прерываний.
reset:
	rjmp	main
	reti	; int0
	reti	; i/o pins
	rjmp	cmp1a	; timer 1 cmpa
	rjmp	cmp1b	; timer 1 cmpb
	rjmp	ovf1	; timer 1 ovf 1
	rjmp	timer0	; timer 0 ovf 0
	rjmp	usi_start
	rjmp	usi_ovf
	reti	; ee_ready
	reti	; ana_comp
; Здесь начинается обработчик прерывания от АЦП (он последний в списке, что удобно).
	;pushf	; сохраняем регистр флагов
	in	adcvL, ADCL	; вроде бы in не портит регистр флагов
	in	adcvH, ADCH
	;popf	; восстанавливаем регистр флагов
	reti	; adc
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; вверх
cmp1a:	; вроде бы эти инструкции не портят регистр флагов
	sbi	I2C, SCL
	ldi	temp1, 1
	nop		; иначе линия SCL не успевает подняться в 1
	sbis	I2C_IN, SCL	; если бит установлен, значит устройство успевает, и можно не дергаться
	out	TCNT1, temp1	; а если нет, то надо вернуться в начало
	reti	; (фактически это задержка на 20 шагов таймера с возвратом сюда же опять)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; вниз
cmp1b:	; регистр флагов сохранять не надо, ибо иначе set сработает вхолостую
	sbic	I2C_IN, SDA	; если бит сброшен, то это подтверждение
	rjmp	skip_ack
	set	; нам дали подтверждение (имеет смысл только для 9-го бита)
	sbrc	param, USI_WAIT_ACK	; если это 9-ый бит подтверждения
	cbi	USIDR, 7	; то после прочтения состояния линии прижимаем её к нулю
skip_ack:
	cbi	I2C, SCL	; в любом случае, надо снять сигнал
	reti
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; поворот
ovf1:
	ldi	temp1, 1 << CTC1
	; очень жуткая реализация if else
	sbrc	param, USI_WAIT_ACK	; если это 9-ый бит подтверждения
	out	TCCR1B, temp1	; останавливаем таймер 1
	sbrs	param, USI_WAIT_ACK	; если это 9-ый бит подтверждения
	sbi	USICR, USICLK	; то сдвигать данные не надо :)

	ori	param, 1 << USI_BIT_END
	reti
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
usi_start:
	sbi	PORTA, PORTA6
	ldi	temp1, 20
sc_delay:	; между SDA и SCL должна быть небольшая задержка
	subi	temp1, 1
	brne	sc_delay

	cbi	I2C, SCL
	out	USIDR, odata	; чтобы не было иголок на SDA
	sbi	I2C, SDA	; отпускаем SDA
	sbi	USISR, USISIF	; сбрасываем start flag (вообще тут ещё и остальные флаги сбросятся)
	cbi	PORTA, PORTA6
	reti
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
usi_ovf:
	sbi	USISR, USIOIF	; сбрасываем флаг переполнения
	sbi	USIDR, 7		; отпускаем SDA
	ori	param, 1 << USI_DATA_END	; данные кончились
	reti
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Обработчик прерывания таймера. Должен загрузить новое значение в таймер и всё.
timer0:
	out	TCNT0L, freq_k
	reti
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Главная процедура.
main:
	; инициализация указателя стека
	ldi 	temp1, LOW(RAMEND)
	out 	SPL, temp1
#ifdef tiny461
	ldi 	temp1, HIGH(RAMEND)
	out 	SPH, temp1
#endif
	; инициализируем всё подряд
	rcall	InitVars
	rcall	InitPorts
	InitAnaComp
	rcall	InitADC
	rcall	InitTimer0
	rcall	InitTimer1
	rcall	EnableTimers
	; разрешаем прерывания, чтобы АЦП и таймер смогли работать нормально
	sei
	rcall	InitI2CLCD

conv_loop:
	ldi	dataL, ADC_START	; ОЗУ у нас всё равно меньше 256 байт
	clr	dataH

point_loop:
	clr	channel_cnt

channel_loop:
	; переключить канал (по идее, после этого я ухожу в сон, поэтому всякие стабилизационные процессы в 125мкс меня не волнуют)
	rcall	SwitchADC		; 9
	rcall	IdleSleep		; засыпаем, в ожидании таймера
	; сюда я попадаю каждые 10мс, это уже 80.000 тактов.
	; пора бы поработать
	; запустить АЦП, подождать и прочитать (результат лежит в adcvH:adcvL)
	rcall	RunAndReadADC		; 1664 (длительность 220мкс по осциллографу, раз в 10 мс)
	rcall	FindPrefferedMode	; 20 каждому каналу свой режим отображения
	rcall	CheckChannelDelta	; 38
	rcall	ProcessReturnTimer	; 8 проверим таймер возврата

	; считаем и обработаем кнопки
	rcall	ReadBtns		; 44
	rcall	ProcessBtns		; 13+ (если сработает включение/выключение - то гораздо больше)

	cpi	channel_cnt, CHNL_TEMP	; проверять значение температуры надо только для канала температуры ;)
	brne	skip_check_temp
	rcall	CheckCooler		; проверяем, не пора ли переключить вентилятор
	rcall	CheckOverheat		; 12 (и больше, если сработало отключение) проверим, не надо ли отключиться по перегреву
skip_check_temp:
	; сохраняем (накапливаем) значение из АЦП
	rcall	PushVal			; много :)

	; инкрементируем счетчик каналов
	inc	channel_cnt
	; инкрементируем счетчик точек
	;subi	dataL, -2 - оно инкрементируется внутри PushVal

	; проверяем условие выхода из цикла по каналам
	cpi	channel_cnt, CHANNEL_LIMIT
	brne	channel_loop
;channel_loop

	; сюда я попадаю раз в 10*5 = 50мс

	; теперь у нас есть несколько нормированных значений
	; по причине того, что все сигналы измеряются относительно "массы"
	; надо вычесть из выходного напряжения - напряжение шунта
	rcall	ProcessUI
	; можно чего-нибудь вывести
	; собственно, вывод занимает почти 20000 тактов, или 2.5мс (если верить эмулятору)
	rcall	ShowSomething

	; проверяем условие выхода из цикла по точкам
	cpi	dataL, ADC_END
	brne	point_loop
;point_loop
	; и наша песенка поехала с начала!
	rjmp	conv_loop
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция для записи значения в кольцевой буфер.
; Заодно считает среднее по этому каналу и нормирует его.
; data = адрес текущего значения
PushVal:
	; сохраняем значение в кольцевом буфере
	st	data+, adcvL
	st	data+, adcvH
	; встаем опять на начало данных с тем, чтобы посчитать среднее
	ldi	qtrL, ADC_START
	add	qtrL, channel_cnt	; значения у нас...
	add	qtrL, channel_cnt	; двухбайтовые
	clr	qtrH

	; считаем среднее
	clr	dd16uL
	clr	dd16uH
	ldi	cnt, AVG_POINT
sum_vals:	; сначала сумма по элементам массива
	ld	adcvL, qtr
	ldd	adcvH, qtr + 1
	add	dd16uL, adcvL
	adc	dd16uH, adcvH
	subi	qtrL, -CHANNEL_LIMIT*2	; переходим к следующей точке
	subi	cnt, 1
	brne	sum_vals
	; а теперь делим сумму на число точек
	ldi	dv16uL, AVG_POINT
	clr	dv16uH
	rcall	div16u			; 251

	rcall	TruncVal

	; нормируем значение
	ldi	param, norms
	add	param, channel_cnt
	rcall	EERead
	mov	norm_factor, param
	rcall	NormVal
	; сохраняем нормированные значения
	ldi	qtrL, NORM_VAL
	add	qtrL, channel_cnt	; значения у нас...
	add	qtrL, channel_cnt	; двухбайтовые
	st	qtr+, m16u1
	st	qtr+, m16u2

	; выходим
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; функция обрезает значение АЦП в зависимости от канала измерения
; дело в том, что в канале тока используется младшая четверть шкалы
; в канале напряжения - вся шкала, но только 8 старших бит
; в канале температуры - все 10 бит (и ничего резать не надо)
TruncVal:
	; проверяем, не надо ли чего отрезать
	cpi	channel_cnt, CHNL_U_OUT	; регистры tempX использовать нельзя, ибо они лежат там же, где и dres16uX
	breq	trunc_2bit	; если это канал выходного напряжения, то надо резать 2 бита
	; а теперь надо ещё и канал выпрямителя проверить... ибо ему надо отрезать 1 бит
	cpi	channel_cnt, CHNL_RECTIF
	breq	trunc_1bit
	; если это какой-то другой канал, то ничего резать не надо
	ret
trunc_2bit:
	SHR_W	dres16u			; это значит раз
trunc_1bit:
	SHR_W	dres16u			; а это два

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Нормирование значения.
; Функция принимает на вход:
;  dres16uX - значение, которое надо нормировать (лежит, фактически в mc16uX - множимое для 16 бит умножения);
;  norm_factor - нормирующий коэффициент;
;  channel_cnt - номер канала, который нормируем.
NormVal:
	; собственно, процесс нормирования выглядит так:
	; adc *= k (k ~= 128, 0 <= k <= 256)
	; adc *= 2
	; adc /= 256 (ну, это просто отбрасывание младшего байта)
	mov	mp16uL, norm_factor
	clr	mp16uH
	rcall	mpy16u	; Achtung! тута портится дофига регистров, включая adcvX

	clc
	rol	m16u0
	rol	m16u1
	rol	m16u2

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция преобразования числа в строку.
; На входе число в param, указатель на строку в ptr.
itoa:
	; Обработка сотней, если число > 100.
	clr		temp2
sub100_loop:
	cpi		param, 100
	brlo	sub100_stop
	subi	param, 100
	inc		temp2
	rjmp	sub100_loop
sub100_stop:
	st		ptr+, temp2
skip100:
	; Обработка десятков, если число > 10.
	clr		temp2
sub10_loop:
	cpi		param, 10
	brlo	sub10_stop
	subi	param, 10
	inc		temp2
	rjmp	sub10_loop
sub10_stop:
	st		ptr+, temp2
skip10:
	; Обработка единиц :)
	st		ptr+, param
	; Выход.
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;  вывод стартового условия
StartI2C:
	cbi	I2C, SDA
	; все прочие операции будут выполнены в обработчике прерывания start condition
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; вывод стопового условия
StopI2C:
	cbi	I2C, SDA	; временно держим SDA, чтобы наверняка был переход 0 - 1
	sbi	USIDR, 7	; состояние выходной линии определяется битами в регистре данных и в бите порта
	sbi	I2C, SCL	; отпускаем SCL

	ldi	temp1, 40
pc_delay:	; между SDA и SCL должна быть небольшая задержка
	subi	temp1, 1
	brne	pc_delay

	sbi	I2C, SDA	; отпускаем SDA, это (по идее) должно быть воспринято сайлентом как stop condition
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Процедура просто вываливает буфер начиная с ptr в количестве cnt на шину I2C.
InternalOutBufToI2C:
	; начинаем передачу пакета из нескольких байт
	rcall	StartI2C
out_buf:	; выводим данные
	ld	odata, ptr+
	rcall	OutByteToI2C
	brtc	finish_transfer	; бит T не установлен, подтверждения нет, прекращаем передачу
	subi	cnt, 1
	brne	out_buf
finish_transfer:
	; заканчиваем передачу пакета
	rcall	StopI2C

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; вывод одного байта на I2C
OutByteToI2C:
	ldi	temp1, 8
	out	USISR, temp1	; cnt = 8
	out	USIDR, odata

	; разрешаем очистку счетчика и задаем прескалер = 1
	ldi	temp1, 1 << CS10 | 1 << CTC1
	out	TCCR1B, temp1	; запускаем таймер 1
	; таймер 1 сработает через некоторое время и сдвинет регистр + инкрементирует счетчик
	clr	param
out_loop:	; пока нам не сказали, что данные переданы
	sbrs	param, USI_DATA_END	; (а случится это, когда уйдут 8 бит и переполнится счетчик)
	rjmp	out_loop	; крутимся

	clt	; очищаем битик подтверждения
	ldi	param, 1 << USI_WAIT_ACK	; говорим, что это уже бит подтверждения, и таймер надо остановить как только (он) сработает
ack_loop:	; ждем бит подтверждения
	sbrs	param, USI_BIT_END
	rjmp	ack_loop

	cbi	USIDR, 7

	; теоретически, на данный момент бит T уже хранит в себе бит подтверждения ACK
	ldi	temp1, 1
	out	TCNT1, temp1	; чистим счетчик, ибо с момента выставления USI_FINISHED он уже ускакал на пол периода

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Вывод содержимого буфера на индикатор.
OutBufToI2C:
	ldi	ptrH, 0
	ldi	ptrL, LCD_BUF - 3	; не забываем про размер CMD_BUF :)
	; выводим адрес индикатора
	ldi	odata, LCD_ADDR
	st	ptr+, odata
	; выбираем устройство
	ldi	odata, CMD_DEV_SELECT | TO_BE_CONTINUED
	st	ptr+, odata
	; выводим команду установки указателя
	ldi	odata, CMD_POINTER | 0
	st	ptr+, odata
	; собственно, отправка данных индикатору
	ldi	ptrL, LCD_BUF - 3
	ldi	cnt, LCD_LIM + 3	; вывести надо весь буфер + 3 команды для индикатора
	rcall	InternalOutBufToI2C

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
InitI2CLCD:
	ldi	ptrH, 0
	ldi	ptrL, LCD_BUF - 6	; не забываем про размер CMD_BUF :)
	; выводим адрес устройства
	ldi	odata, LCD_ADDR
	st	ptr+, odata
	; выводим команду установки начального режима
	ldi	odata, CMD_MODE_SET | MODE_INIT | TO_BE_CONTINUED
	st	ptr+, odata
	; выбираем устройство
	ldi	odata, CMD_DEV_SELECT | TO_BE_CONTINUED
	st	ptr+, odata
	; выбираем банк
	ldi	odata, CMD_BANK_SELECT | TO_BE_CONTINUED
	st	ptr+, odata
	; выставляем режим моргания
	ldi	odata, CMD_BLINK | TO_BE_CONTINUED
	st	ptr+, odata
	; выводим команду установки указателя в 0
	ldi	odata, CMD_POINTER | 0
	st	ptr+, odata
	; очищаем индикатор
	rcall	ClrBuf
	; собственно, отправка данных индикатору
	ldi	ptrL, LCD_BUF - 6
	ldi	cnt, LCD_LIM + 6	; вывести надо весь буфер + 6 команд для индикатора
	rcall	InternalOutBufToI2C

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; преобразование BCD в код, пригодный для индикатора
BCDTo7Seg:
EERead:
#ifdef tiny461
	sbic	eecr, eepe
#else
	sbic	eecr, eewe
#endif
	rjmp	EERead
	out		eearl, param
	sbi		eecr, eere
	in		param, eedr
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; запись в EEPROM
; вход: pos - адрес, param - данные
EEWrite:
#ifndef tiny461	; пока поддержки нет :(
	sbic	EECR,EEWE	; if EEWE not clear
	rjmp	EEWrite		;     wait more

	out 	EEAR, pos	; output address low byte
	out	EEDR, param	; output data
	cli			; disable global interrupts	
	sbi 	EECR,EEMWE	; set master write enable, remove if 90S1200 is used	
	sbi	EECR,EEWE	; set EEPROM Write strobe
				; This instruction takes 4 clock cycles since
				; it halts the CPU for two clock cycles
	sei			; enable global interrupts
#endif
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Чистка всего буфера (заполнение нулем).
; ВНИМАНИЕ! Функция содержит в себе также и тело функции FillBuf!!!
ClrBuf:
	ldi	param, 0
; Установка всего буфера в заданное значение (param).
FillBuf:
	ldi	ptrL, LCD_BUF
	ldi	ptrH, 0
	clr	cnt
clr_buf:
	st	ptr+, param
	inc	cnt

	cpi	cnt, LCD_LIM
	brne	clr_buf

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Преобразование значений в буфере из обычных цифр в их изображения (код семисегментного индикатора).
ConvertBuf:
	ldi	ptrL, LCD_BUF
	ldi	ptrH, 0
	clr	cnt
cnv_buf:
	ld	param, ptr
	rcall	BCDTo7Seg
	st	ptr+, param
	inc	cnt

	cpi	cnt, LCD_LIM
	brne	cnv_buf

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Установка децимальной точки в буфере LCD.
; Позиция, в которой надо установить точку, принимается в параметре param.
SetDecimalPoint:
	ldi	ptrL, LCD_BUF
	add	ptrL, param
	ld	temp1, ptr
	ori	temp1, DECIMAL
	st	ptr, temp1

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Инициализация АЦП.
; ADC Clock = 8.192.000 / 128 = 64.000
; Число преобразований в секунду 4807 ???
; Длительность одного преобразования: 0.3мс
; Число тактов на преобразование: 128*13 = 1664.
InitADC:
	ldi	temp1, ADC_CK128 | 1 << ADEN
	out	ADCSRA, temp1	; задаём частоту и включаем АЦП
	ldi	temp1, ADMUX_INIT
	out	ADMUX, temp1
#ifdef tiny461
	ldi	temp1, 1 << REFS2
	out	ADCSRB, temp1
#endif
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
RunAndReadADC:
	; запустить АЦП
	sbi	ADCSRA, ADIF	; Alternatively, ADIF is cleared by writing a logical one to the flag.
	sbi	ADCSRA, ADIE	; разрешаем прерывание

	;ldi	temp1, SLEEP_IDLE | PULLUP_DISABLE ; это сон, просто сон..., Pull-up disable
	;out	MCUCR, temp1
	;sleep
	rcall	IdleSleep

	; я полагаю, что раз мы вышли из сна, то прерывание произошло и уже обработано
	cbi	ADCSRA, ADIE	; запрещаем его нахфиг

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
SwitchADC:
	ldi	temp2, ADC_256V	; обычно я использую шкалу АЦП на 2.56В
	cpi	channel_cnt, CHNL_TEMP	; но если надо измерить терморезистор
	brne	skip_set_avcc
	ldi	temp2, ADC_AVCC	; то надо использовать напряжение AVCC
skip_set_avcc:
	or	temp2, channel_cnt	; заодно и канал другой включим
	out	ADMUX, temp2

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;* Number of cycles	:58 + return
mpy8u:
	clr	m8uH		;clear result High byte
	ldi	mcnt8u,8	;init loop counter
	lsr	mp8u		;rotate multiplier
	
m8u_1:
	brcc	m8u_2		;carry set 
	add 	m8uH,mc8u	;   add multiplicand to result High byte
m8u_2:
	ror	m8uH		;rotate right result High byte
	ror	m8uL		;rotate right result L byte and multiplier
	dec	mcnt8u		;decrement loop counter
	brne	m8u_1		;if not done, loop more

	ret
;***************************************************************************
;* Number of cycles	:153 + return
mpy16u:
	clr	m16u3		;clear 2 highest bytes of result
	clr	m16u2
	ldi	mcnt16u,16	;init loop counter
	lsr	mp16uH
	ror	mp16uL

m16u_1:	brcc	noad8		;if bit 0 of multiplier set
	add	m16u2,mc16uL	;add multiplicand Low to byte 2 of res
	adc	m16u3,mc16uH	;add multiplicand high to byte 3 of res
noad8:	ror	m16u3		;shift right result byte 3
	ror	m16u2		;rotate right result byte 2
	ror	m16u1		;rotate result byte 1 and multiplier High
	ror	m16u0		;rotate result byte 0 and multiplier Low
	dec	mcnt16u		;decrement loop counter
	brne	m16u_1		;if not done, loop more

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;* Number of cycles	:235/251 (Min/Max)
div16u:
	clr	drem16uL	;clear remainder Low byte
	sub	drem16uH,drem16uH;clear remainder High byte and carry
	ldi	dcnt16u,17	;init loop counter
d16u_1:
	rol	dd16uL		;shift left dividend
	rol	dd16uH
	dec	dcnt16u		;decrement counter
	brne	d16u_2		;if done
	ret					;    return
d16u_2:
	rol	drem16uL	;shift dividend into remainder
	rol	drem16uH
	sub	drem16uL,dv16uL	;remainder = remainder - divisor
	sbc	drem16uH,dv16uH	;
	brcc	d16u_3		;if result negative
	add	drem16uL,dv16uL	;    restore remainder
	adc	drem16uH,dv16uH
	clc			;    clear carry to be shifted into result
	rjmp	d16u_1		;else
d16u_3:
	sec			;    set carry to be shifted into result
	rjmp	d16u_1

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;* Number of cycles	:751/768 (Min/Max)
bin2BCD16:
	ldi	cnt16a,16	;Init loop counter	
	clr	tBCD2		;clear result (3 bytes)
	clr	tBCD1		
	clr	tBCD0		
	clr	ZH		;clear ZH (not needed for AT90Sxx0x)
bBCDx_1:lsl	fbinL		;shift input value
	rol	fbinH		;through all bytes
	rol	tBCD0		;
	rol	tBCD1
	rol	tBCD2
	dec	cnt16a		;decrement loop counter
	brne	bBCDx_2		;if counter not zero
	ret			;   return

bBCDx_2:ldi	r30,AtBCD2+1	;Z points to result MSB + 1
bBCDx_3:
	ld	tmp16a,-Z	;get (Z) with pre-decrement
	subi	tmp16a,-$03	;add 0x03
	sbrc	tmp16a,3	;if bit 3 not clear
	st	Z,tmp16a	;	store back
	ld	tmp16a,Z	;get (Z)
	subi	tmp16a,-$30	;add 0x30
	sbrc	tmp16a,7	;if bit 7 not clear
	st	Z,tmp16a	;	store back
	cpi	ZL,AtBCD0	;done all three?
	brne	bBCDx_3		;loop again if not
	rjmp	bBCDx_1		
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Процедура антидребезга. Эмулирует работу MC14490.
; Вход: temp2 - регистр антидребезга, регистр T - состояние кнопки.
; Проверено, работает нормально!
;
DebounceBtn:
	clr	temp1
	bld	temp1, LASTBIT		; t1[3] = T; // pin
	eor	temp1, temp2		; t1 = pin ^ btn_reg
	andi	temp1, LASTBIT_MASK	; t1 &= 0x08
	breq	debounce_reg		; if (t1 & 0x08) { // если совпало, то дребезг

	lsr	temp2			; 	btn_reg >>= 1;
	bld	temp2, 7		; 	btn_reg[7] = T; // pin
	rjmp	debounce_exit		; }

debounce_reg:				; else { // reg = last ? 0xF8 : 0
	bst	temp2, LASTBIT		; 	T = btn_reg[3]
	ldi	temp2, 0xFF		; 	btn_reg = 0xFF
	brts	debounce_exit		; 	if (last) // if (T != 1)
	clr	temp2                   ; 		btn_reg = 0;
					; }
debounce_exit:
	andi	temp2, 0xF8		; btn_reg &= 0xF8
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Процедура обработки кнопок. Должна их прочитать, обработать антидребезгом и успокоиться.
ReadBtns:
	; кнопка Mode
	in	temp1, BTNS_PORT	; читаем весь порт B
	com	temp1			; на самом деле, кнопки висят на земле, а значит нажато == 0!!!
	bst	temp1, BTN_MODE_PIN	; T = PINB[BTN_MODE]; // бит T = порт B, бит номер BTN_MODE
	mov	temp2, btn_mode_reg
	rcall	DebounceBtn		; 10 антидребезг... вход = бит T и регистр в temp2
	mov	btn_mode_reg, temp2

	; кнопка Power
	in	temp1, BTNS_PORT	; читаем весь порт B
	com	temp1			; на самом деле, кнопки висят на земле, а значит нажато == 0!!!
	bst	temp1, BTN_POWER_PIN	; T = PINB[BTN_POWER];
	mov	temp2, btn_power_reg
	rcall	DebounceBtn		; 10 антидребезг... вход = бит T и регистр в temp2
	mov	btn_power_reg, temp2

	; смотрим, вышло чего-нибудь после антидребезга, или нет
	clr	btns			; считаем, что ничего не нажато... по ходу разберемся

	ldi	temp1, 1 << BTN_MODE
	sbrc	btn_mode_reg, LASTBIT	; а это последний битик регистра... если в нём 1 - значит кнопка уже давно нажата
	or	btns, temp1		; запоминаем, что кнопка нажата

	ldi	temp1, 1 << BTN_POWER
	sbrc	btn_power_reg, LASTBIT	; а это последний битик регистра... если в нём 1 - значит кнопка уже давно нажата
	or	btns, temp1		; запоминаем, что кнопка нажата

	; ну вот, сейчас в регистре btns лежит состояние нажатости кнопок
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Обработка кнопок.
ProcessBtns:
	cp	btns, btns_prev		; изменилось ли состояние нажатости кнопок?
	breq	not_changed		; не изменилось

	; таки изменилось... проверим, нажали, или отпустили
	mov	btns_prev, btns		; для начала запомним состояние

	sbrs	btns, BTN_MODE		; начнем с проверки кнопки Mode
	rjmp	skip_btn_mode		; нифига не нажали... наверное отпустили :)

	; нажали кнопку Mode... надо что-то делать

	; проверим, включена ли вообще железка
	in	temp1, POWER_PORT
	andi	temp1, 1 << POWER
	breq	skip_btn_mode		; выключена... не будем менять режим отображения

	rcall	NextViewMode		; выбираем следующий режим
	rjmp	not_changed		; больше ничего не делаем, ибо две нажатых кнопки - это перебор

skip_btn_mode:

	sbrs	btns, BTN_POWER		; проверим кнопку Power
	rjmp	skip_btn_power		; нифига не нажали... наверное отпустили :)

	; нажали кнопку Power, надо переключить состояние устройства
	in	temp1, POWER_PORT	; читаем битик порта, чтобы не потерять его в процессе переключения
	sbrc	temp1, POWER	; если бит = 0, то мы выключены
	rcall	PowerOff		; а значит операцию выключения можно пропустить
	sbrs	temp1, POWER	; если бит = 1, то мы включены
	rcall	PowerOn			; и операцию включения надо пропустить

skip_btn_power:
not_changed:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
PowerOn:
	sbi	BACKLIGHT_PORT, BACKLIGHT	; включаем подсветку
	rcall	OutVersion		; выводим версию устройства

	sbi	CHARGE_PORT, CHARGE	; подключаем резистор
	rcall	Wait20ms		; ждём 32мс, чтоб уж точно реле переключилось (по паспорту у него 20мс)
	rcall	Wait20ms
	sbi	POWER_PORT, POWER	; включаем железку
	rcall	WaitForCharge		; ждем зарядки конденсатора фильтра
	cbi	CHARGE_PORT, CHARGE	; отключаем резистор

	rcall	Wait2s			; ждем ещё две секунды, иначе версия читаться не будет

	; проверяем, надо ли перейти в режим калибровки
	sbrc	btns, BTN_MODE		; не нажата, значит и калибровка не нужна
	rcall	CalibrateDevice		; переходим к процедуре калибровки

skip_calibrate:
	rcall	WaitForBtnsRelease	; ждём пока отпустят кнопки (дабы избежать случайного перекидывания в другой режим)
	rcall	InitVars		; подчистим что можно...
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
PowerOff:
	cbi	BACKLIGHT_PORT, BACKLIGHT	; гасим подсветку
	cbi	POWER_PORT, POWER	; гасим железку
	;rcall	WaitForBtnsRelease	; чего-то выключение отвалилось
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Алгоритм Брезенхема для вычисления температуры по заданной паре точек.
; На вход получает некоторое значение, снятое с АЦП, и допустимый диапазон.
; Диапазон может меняться от 0 до 255. При этом температура изменяется от 0 до 4.
; Функция работает только в этих переделах. Остальные значения получаются путём
; "сдвига координат".
; Входные параметры:
; param - da - диапазон изменения АЦП при котором температура изменяется на 5 градусов.
; valL - adc - значение прочитанное из АЦП.
; da - должно быть строго больше 5 (точнее, dt)
; adc - не должно равняться нулю (только от 1 и до da)
; Выход в sym.
Bresenham:
	mov	odata, valL
	ldi	temp1, 5
	sub	param, temp1	; da -= dt

	clr	temp1		; d = 0
	clr	temp2
	clr	valL
	clr	valH
bres_loop:			; do {
	cp	temp1, valL	; 	if (d < 0)
	cpc	temp2, valH
	brmi	less_than_zero	; переход к обработке ветки then
				; 	else d -= 2*da
	sub	temp1, param	; 		d -= da
	sbc	temp2, valH
	sub	temp1, param	; 		d -= da
	sbc	temp2, valH
	rjmp	check_d
less_than_zero:			; 	then
	subi	temp1, LOW(-10)	; 		d += 2*dt	; LOW(-10)
	sbci	temp2, HIGH(-10)				; HIGH(-10)
check_d:
	cp	temp1, valL	; 	if (d >= 0)
	cpc	temp2, valH
	brmi	skip_inc_t
	inc	sym		; 		then t++
skip_inc_t:
	dec	odata		;	adc--
	tst	odata		;
	brne	bres_loop	; } while (adc > 0);
bres_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция преобразования температуры.
; Входные параметры - valH:valL.
; Выход в sym.
ConvertT:
	; Проверим, может случится так, что случился абсолютный ноль ;)
	ldi	sym, MinT		; минимальная температура для термистора
	ldi	qtrL, dADCtbl		; адрес первого табличного значения
	clr	odata

	ldi	temp1, MinADC
	ldi	temp2, 0
	cp	valL, temp1
	cpc	valH, temp2
	brlo	t_conv_exit		; действительно, температура слишком мала
	; Температура >= FirstT, можно конвертировать.
t_conv_loop:
	mov	param, qtrL
	rcall	EERead			; param = *qtr
	add	temp1, param		; tblADC += dADC
	adc	temp2, odata		; odata == 0!!!
	cp	valL, temp1		; realADC < tblADC?
	cpc	valH, temp2
	brlo	range_founded		; да, значит нужный диапазон найден
	subi	sym, -5
	inc	qtrL			; нет, значит идём к следующему диапазону
	cpi	qtrL, dADCtblEnd
	brne	t_conv_loop
	; значение не найдено, значит температура > 125 градусов.
	ldi	sym, 125
	rjmp	t_conv_exit

range_founded:
	sub	temp1, param		; вычитаем обратно то, что прибавляли при проверке диапазона
	sbc	temp2, odata
	sub	valL, temp1		; вычитаем из значения АЦП табличное значение,
	sbc	valH, temp2		; так как алгоритм Брезенхема у нас работает только в пределах диапазона
	breq	t_conv_exit		; значение точно совпало с табличным, Брезенхем не нужен
	rcall	Bresenham		; в valL уже лежит то что нужно, param - ширина диапазона
	; Брезенхем даёт результат в sym наращивая уже имеющееся значение.
t_conv_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
ProcessUI:
	ldi	ptrL, NORM_VAL + CHNL_I_OUT*2
	ld	dd16uL, ptr	; выходной ток
	clr	dd16uH
	ldi	dv16uL, 4*10	; шунт + делитель напряжения
	clr	dv16uH
	rcall	div16u		; а теперь напряжение шунта, ибо шунт = 1/4 Ома + делитель напряжения на 1:10 :)
	ldi	ptrL, NORM_VAL + CHNL_U_OUT*2
	ld	temp2, ptr	; выходное напряжение
	sub	temp2, dres16uL	; вот теперь получилось напряжение на нагрузке
	st	ptr, temp2	; положим его обратно

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Получает на вход позицию для вывода в param.
OutBCD:
	; результат лежит тут: tBCD0 (0-1), tBCD1(2-3), tBCD2(4)
	; вываливаем результат в буфер LCD
	ldi	ptrL, LCD_BUF	; адрес начала буфера
	add	ptrL, param

	mov	temp1, tBCD2	; разряд 4
	andi	temp1, 0x0F
	cpi	temp1, 0		; если самый старший разряд == 0, то его над погасить, ибо 00.123 выглядит некрасиво
	brne	skip_hide_zero
	ldi	temp1, BLANK
skip_hide_zero:
	st	ptr+, temp1

	mov	temp1, tBCD1	; разряд 3
	swap	temp1
	andi	temp1, 0x0F
	st	ptr+, temp1
	mov	temp1, tBCD1	; разряд 2
	andi	temp1, 0x0F
	st	ptr+, temp1

	mov	temp1, tBCD0	; разряд 1
	swap	temp1
	andi	temp1, 0x0F
	st	ptr+, temp1
	mov	temp1, tBCD0	; разряд 0
	andi	temp1, 0x0F
	st	ptr+, temp1

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция генерации задержки в 20мс.
; Использует таймер, который вызывается с частотой в 100Гц.
Wait20ms:
	; перезагружаем счетчик таймера
	out	TCNT0L, freq_k
	rcall	IdleSleep
	out	TCNT0L, freq_k
	rcall	IdleSleep

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Генерация задержки в 2 секунды.
Wait2s:
	ldi	temp2, 100		; 2000ms / 20ms = 100

wait_2s_loop:
	rcall	Wait20ms
	subi	temp2, 1
	brne	wait_2s_loop

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция ожидания заряда конденсатора фильтра.
WaitForCharge:
	ldi	channel_cnt, CHNL_RECTIF
	rcall	SwitchADC
	rcall	RunAndReadADC

wait_charge_loop:
	; p = v
	mov	valL, adcvL
	mov	valH, adcvH
	; read v
	rcall	Wait20ms
	rcall	Wait20ms
	rcall	RunAndReadADC	; можно измерить напряжение на фильтре
	; t = v
	mov	qtrL, adcvL
	mov	qtrH, adcvH
	; t -= p
	sub	qtrL, valL
	sbc	qtrH, valH
	; } while (t > 5);
	sbiw	qtrH:qtrL, 5
	brpl	wait_charge_loop

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Переключение на нужный (param) режим отображения. Временно. Возврат случится через некоторое время :)
SetViewMode:
	cp	mode, param			; если мы уже в заданном режиме отображения
	breq	reset_return_timer	; просто обновим счетчик времени

	cp	mode, prev_mode		; если одно автопереключение уже было, второго подряд не надо
	brne	already_in_auto_view

	mov	prev_mode, mode		; запоминаем предыдущий режим
	mov	mode, param
	; в любом случае, таймер надо проинициализировать
reset_return_timer:
	; раз ручку всё ещё крутят, то надо держать экранчик подольше
	ldi	temp1, RETURN_TIME
	mov	return_timer, temp1	; вернемся через некоторое время :)

already_in_auto_view:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Переключаемся на следующий режим отображения.
NextViewMode:
	inc	mode			; выбираем следующий режим
	ldi	temp1, LASTMODE + 1 	; проверяем, не вышли ли за пределы
	cp	mode, temp1
	brlo	skip_mode_clear
	clr	mode
skip_mode_clear:
	mov	prev_mode, mode		; это чтобы нас не сбивал с толку автопереход на отображение предельного тока
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Обработка таймера возврата.
ProcessReturnTimer:
	tst	return_timer		; проверяем на ноль
	breq	skip_return_timer
	dec	return_timer
	brne	skip_return_timer	; пока не надо возвращаться
	mov	mode, prev_mode		; возвращаемся

skip_return_timer:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
OutUI:
	ldi	ptrL, NORM_VAL + CHNL_U_OUT*2
	ld	param, ptr
	ldi	ptrL, LCD_BUF + U_POS	; адрес начала буфера
	rcall	itoa

	ldi	ptrL, NORM_VAL + CHNL_I_OUT*2
	ld	param, ptr
	ldi	ptrL, LCD_BUF + I_POS	; адрес начала буфера
	rcall	itoa

	; преобразуем цифирки в коды для семисегментного индикатора
	rcall	ConvertBuf
	; проставляем децимальные точки
	ldi	param, U_POS + 1
	rcall	SetDecimalPoint
	ldi	param, I_POS
	rcall	SetDecimalPoint

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
OutIMax:
	ldi	ptrL, NORM_VAL + CHNL_I_MAX*2
	ld	param, ptr
	ldi	ptrL, LCD_BUF + I_MAX_POS	; адрес начала буфера
	rcall	itoa

	; преобразуем цифирки в коды для семисегментного индикатора
	rcall	ConvertBuf
	; проставляем децимальные точки
	ldi	param, I_MAX_POS
	rcall	SetDecimalPoint

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
OutP:
	ldi	ptrL, NORM_VAL + CHNL_U_OUT*2
	ld	mc8u, ptr
	ldi	ptrL, NORM_VAL + CHNL_I_OUT*2
	ld	mp8u, ptr
	rcall	mpy8u		; результирующая мощность лежит в регистрах m8uL:m8uH
	; преобразовать в BCD
	mov	fbinL, m8uL	; R16 = R17
	mov	fbinH, m8uH	; R17 = R18
	rcall	bin2BCD16	; это почти 1000 тактов процессора, то есть, 1/8мкс * 1000 = 125мкс
	ldi	param, P_POS
	rcall	OutBCD		; распаковываем получившийся BCD и вываливаем на индикатор

	; преобразуем цифирки в коды для семисегментного индикатора
	rcall	ConvertBuf
	; проставляем децимальные точки
	ldi	param, P_POS + 1
	rcall	SetDecimalPoint

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
OutTPD:
	rcall	OutT
	rcall	OutPDiss
	rcall	ConvertBuf
	; проверяем, не вернула ли функция OutPDiss ошибку
	cpi	pos, 255
	breq	out_err
	; всё хорошо, можно вывести десятичную точку
	mov	param, pos
	rcall	SetDecimalPoint
	rjmp	out_tpd_exit
out_err:
	rcall	OutError
out_tpd_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
OutT:
	ldi	ptrL, NORM_VAL + CHNL_TEMP*2
	ld	valL, ptr+
	ld	valH, ptr+

	; пытаемся получить из значения АЦП - температуру
	rcall	ConvertT
	clt		; T = 0
	tst	sym
	brpl	skip_temp_neg
	; инвертируем отрицательную температуру
	neg	sym
	set		; T = 1
skip_temp_neg:
	; сейчас в sym - модуль температуры, а в T - знак
	; вываливаем цифры температуры в буфер
	ldi	ptrL, LCD_BUF + T_POS	; адрес начала буфера
	mov	param, sym
	rcall	itoa
	ldi	temp1, DEGREE
	st	ptr, temp1

	brtc	skip_out_minus
	ldi	temp1, MINUS	; и выводим знак "минус"
	ldi	ptrL, LCD_BUF + T_POS	; на место первого незначащего нуля
	st	ptr, temp1
skip_out_minus:

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
OutPDiss:
	ldi	ptrL, NORM_VAL + CHNL_RECTIF*2	; читаем напряжение на выпрямителе
	ld	valL, ptr+
	ld	valH, ptr

	ldi	ptrL, NORM_VAL + CHNL_U_OUT*2	; читаем напряжение на выходе
	ld	temp1, ptr+
	ld	temp2, ptr

	sub	valL, temp1	; получаем падение напряжения на регулирующем транзисторе
	sbc	valH, temp2	; причем, падение может превышать 25.6В (но не может превышать 51.2В)
	brpl	skip_err	; если на проходном транзисторе отрицательное напряжение - это ошибка

	ldi	pos, 255	; говорим, что ошибка
	rjmp	out_pdiss_exit

skip_err:
	ldi	ptrL, NORM_VAL + CHNL_I_OUT*2	; читаем ток
	ld	dd16uL, ptr+	; ток через проходной транзистор
	ld	dd16uH, ptr	; не превышает 2.56А

	clt			; T = 0
	tst	valH		; если в старшем байте что-то есть, то падение > 25.6В
	breq	skip_div10	; тогда надо поделить на 10, чтобы хоть что-то показать

	clc          		; делим на 2 напряжение
	ror	valH
	ror	valL

	set			; флаг T говорит о том, что сделали деление на 10

	ldi	dv16uL, 5	; делим на 5 ток
	clr	dv16uH
	rcall	div16u		; результат в dres16uL, который совпадает с dd16uL

skip_div10:
	mov	mp8u, valL	; напряжение
	;mov	mc8u, dres16uL	; если даже деления не было, тут будет лежать изначальный ток
	rcall	mpy8u		; результирующая мощность лежит в регистрах m8uL:m8uH

	; преобразовать в BCD
	mov	fbinL, m8uL	; R16 = R17
	mov	fbinH, m8uH	; R17 = R18
	rcall	bin2BCD16	; это почти 1000 тактов процессора, то есть, 1/8мкс * 1000 = 125мкс
	ldi	param, PD_POS
	rcall	OutBCD		; распаковываем получившийся BCD и вываливаем на индикатор

	; проставляем децимальные точки
	ldi	pos, PD_POS + 1
	brtc	skip_mov_point	; если флаг не установлен, значит ничего не делили
	inc	pos		; иначе запятую надо передвинуть
skip_mov_point:

out_pdiss_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Проверено, отображение работает!
OutURect:
	ldi	ptrL, NORM_VAL + CHNL_RECTIF*2
	ld	fBinL, ptr+
	ld	fBinH, ptr+
	rcall	bin2BCD16	; это почти 1000 тактов процессора, то есть, 1/8мкс * 1000 = 125мкс
	ldi	param, U_RECT
	rcall	OutBCD		; распаковываем получившийся BCD и вываливаем на индикатор

	; преобразуем цифирки в коды для семисегментного индикатора
	rcall	ConvertBuf
	; проставляем децимальные точки
	ldi	param, U_RECT + 2
	rcall	SetDecimalPoint

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Отображение на индикаторе какой-нибудь фигни в соответствии с текущим режимом отображения.
ShowSomething:
	; очистка буфера
	rcall	ClrBuf

	; проверим, включена ли вообще железка
	sbis	POWER_PORT, POWER
	rjmp	end_of_show	; выключена... не будем ничего выводить на экран

	ldi	param, BLANK
	rcall	FillBuf

	mov	qtrL, mode
	clr	qtrH
	subi	qtrL, LOW(-beg_switch)
	sbci	qtrH, HIGH(-beg_switch)
	icall	; теперь в стеке адрес следующей инструкции, а мы перешли на нужный jmp
	rjmp	end_of_show

beg_switch:
	rjmp	OutUI
	rjmp	OutIMax
	rjmp	OutP
	rjmp	OutTPD
	rjmp	OutURect

end_of_show:
	; вываливаем буфер на индикатор
	rcall	OutBufToI2C

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
InitTimer0:
	; инициализируем таймер 0
	ldi	param, freq
	rcall	EERead
	mov	freq_k, param	; типа закешировали прочитанное значение

	out	TCNT0L, freq_k		; вернем всё взад
#ifdef tiny461
	ldi	temp1, 0
	out	TCCR0A, temp1
#endif
	ldi	temp1, TIMER0_CK_1024
	out	TCCR0B, temp1

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
InitTimer1:
	; говорим, что первое сравнение сработает на 20-ти
	ldi	temp1, 20
	out	OCR1A, temp1
	; а второе сработает на 60-ти
	ldi	temp1, 60
	out	OCR1B, temp1
	; верхний предел счетчика таймера 1 = 81
	ldi	temp1, 80
	out	OCR1C, temp1
	; прескалер пока не инициализируем, дабы таймер не запустился
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
EnableTimers:
	ldi	temp1, (1 << TOIE0) | (1 << TOIE1) | (1 << OCIE1A) | (1 << OCIE1B)
	out	TIMSK, temp1

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
InitVars:
	ldi	temp1, VIEWMODE_U_I
	mov	mode, temp1
	mov	prev_mode, mode
	clr	btns
	clr	btns_prev
	clr	return_timer
	clr	ptrL
	clr	ptrH
	clr	qtrL
	clr	qtrH
	clr	channel_cnt
	ldi	dataL, ADC_START	; ОЗУ у нас всё равно меньше 256 байт
	clr	dataH
	clr	btn_mode_reg	; надо сбросить антидребезговые регистры, ибо во время зарядки банки они не обновляются
	clr	btn_power_reg

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
InitPorts:
	; инициализируем порты
	ldi	temp1, (1 << SDA) | (1 << SCL)
	out	I2C, temp1
	out	I2C_DIR, temp1
	; two-wire mode
	sbi	USIDR, 7	; иначе при включении USI SDA пойдет в ноль, и это будет старт, который не нужен
	ldi	temp1, (1 << USIWM1) | (1 << USISIE) | (1 << USIOIE)
	out	USICR, temp1

	; разрешаем этим пинам работать на вывод
	sbi	POWER_DDR, POWER
	sbi	CHARGE_DDR, CHARGE
	sbi	COOLER_DDR, COOLER
	sbi	BACKLIGHT_DDR, BACKLIGHT

	cbi	POWER_PORT, POWER	; убедимся в том, что железка выключена
	cbi	CHARGE_PORT, CHARGE	; отключаем релюху ограничения зарядного тока
	cbi	COOLER_PORT, COOLER	; выключаем кулер
	cbi	BACKLIGHT_PORT, BACKLIGHT	; гасим подсветку

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Проверка канала на изменение значения.
; Номер канала, который надо обработать в channel_cnt.
; Режим, в который нужно переключиться "если чё" в param.
CheckChannelDelta:
	; добываем адрес предыдущего значения
	ldi	qtrL, LAST_VAL
	add	qtrL, channel_cnt	; значения у нас...
	add	qtrL, channel_cnt	; двухбайтовые
	clr	qtrH
	; вычисляем, на сколько оно изменилось
	ld	valL, qtr
	ldd	valH, qtr + 1
	; val -= adc;
	sub	valL, adcvL
	sbc	valH, adcvH
	brpl	rise
	; if (val < 0)
	;    val = -val;
	ldi	temp1, 0xFF
	com	valL
	com	valH
	sub	valL, temp1
	sbc	valH, temp1
rise:
	; проверяем, достаточно ли оно изменилось
	ldi	temp1, LOW(VAL_CHANGE_THRESHOLD)
	ldi	temp2, HIGH(VAL_CHANGE_THRESHOLD)
	cp	valL, temp1
	cpc	valH, temp2
	brlo	skip_mode_change
	; переключаемся на нужный режим
	rcall	SetViewMode	; 6

skip_mode_change:
	; если режим отображения не совпадает с тем, в котором отображается изменившееся значение
	cp	mode, param
	brne	check_channel_exit	; то ничего сохранять не надо (иначе дельта в VAL_CHANGE_THRESHOLD не накопится)

	st	qtr+, adcvL	; сохраняем предыдущее значение
	st	qtr+, adcvH
check_channel_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
CheckOverheat:
	ldi	temp1, LOW(OVERHEAT_OFF)
	ldi	temp2, HIGH(OVERHEAT_OFF)
	cp	adcvL, temp1
	cpc	adcvH, temp2
	brlo	check_exit
	; отрабатываем перегрев
	rcall	PowerOff	; выключаем железку
	rcall	OutOverHeat	; выводим предупредительную надпись
	rcall	Wait2s		; ждем пока юзер её прочитает
	; подмигнем юзверю :)
	cbi	BACKLIGHT_PORT, BACKLIGHT	; гасим подсветку
	rcall	Wait2s
	sbi	BACKLIGHT_PORT, BACKLIGHT	; включаем подсветку
	rcall	Wait2s
	cbi	BACKLIGHT_PORT, BACKLIGHT	; гасим подсветку
	rcall	Wait2s

	; "и ждешь пока остынет" (с) Жванецкий...
	ldi	channel_cnt, CHNL_TEMP
	rcall	SwitchADC
	rcall	RunAndReadADC
clr_and_wait_for_cold:
	; сохраняем значение
	ldi	ptrL, NORM_VAL + CHNL_TEMP*2
	st	ptr+, adcvL
	st	ptr+, adcvH
	; очистка буфера
	ldi	param, BLANK
	rcall	FillBuf
	; покажем температуру
	rcall	OutT	; функция берет температуру из ADC_TEMP
	rcall	ConvertBuf
	rcall	OutBufToI2C
	; чистим счетчик "точек"
	clr	cnt
wait_for_cold:
	rcall	Wait2s
	rcall	RunAndReadADC

	ldi	temp1, LOW(OVERHEAT_ON)
	ldi	temp2, HIGH(OVERHEAT_ON)
	cp	adcvL, temp1
	cpc	adcvH, temp2
	brsh	clr_and_wait_for_cold	; не остыли пока

	inc	cnt		; остываем...
	cpi	cnt, 5		; считаем время
	brlo	wait_for_cold	; если хотя бы 5 измерений мы холодные, пора включаться

check_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Стыбрено из термостата.
CheckCooler:
	sbic	COOLER_PORT, COOLER	; Вентилятор выключен?
	rjmp	check_t_off		; Пропускаем проверку на необходимость отключения.
	; Вентилятор выключен. Проверим, надо ли его включить.
	ldi	temp1, LOW(COOLER_ON)
	ldi	temp2, HIGH(COOLER_ON)
	cp	adcvL, temp1
	cpc	adcvH, temp2
	brlo	check_t_exit		; Температура низкая, ничего включать не надо.

	sbi	COOLER_PORT, COOLER	; Таки надо остыть!
	rjmp	check_t_exit

check_t_off:
	; Вентилятор включен. Проверим, не пора ли его выключить.
	ldi	temp1, LOW(COOLER_OFF)
	ldi	temp2, HIGH(COOLER_OFF)
	cp	adcvL, temp1
	cpc	adcvH, temp2
	brsh	check_t_exit		; Нет, не пора. Надо ещё поохлаждать немножко.

	cbi	COOLER_PORT, COOLER	; Отключаем вентилятор.

check_t_exit:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция подбирает предпочтительный режим отображения для заданного канала.
; Вход: channel_cnt. Выход: param.
FindPrefferedMode:
	mov	temp1, channel_cnt
	mov	param, mode	; если ничего не найдется, останется текущий режим

	cpi	temp1, CHNL_U_OUT
	brne	skip_u
	ldi	param, VIEWMODE_U_I
skip_u:
	cpi	temp1, CHNL_I_OUT
	brne	skip_i
	ldi	param, VIEWMODE_U_I
skip_i:
	cpi	temp1, CHNL_I_MAX
	brne	skip_i_max
	ldi	param, VIEWMODE_I_MAX
skip_i_max:
	cpi	temp1, CHNL_TEMP
	brne	skip_temp
	mov	param, mode	; не реагируем на смену температуры
skip_temp:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Копирование ASCIIZ строк из флеша в ОЗУ.
; Вход: qtr, cnt, выход: ptr.
;
strcpy:
	mov	param, qtrL
	rcall	EERead
	st	ptr+, param
	inc	qtrL
	dec	cnt
	tst	cnt
	brne	strcpy

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Вывод на экран версии прошивки.
OutVersion:
	ldi	param, BLANK
	rcall	FillBuf

	ldi	qtrL, version_str
	ldi	ptrL, LCD_BUF + 2
	ldi	cnt, version_len
	rcall	strcpy
	rcall	ConvertBuf
	rcall	OutBufToI2C

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Вывод на экран строчки "OVErHEAt".
OutOverHeat:
	rcall	ClrBuf

	ldi	qtrL, overheat
	ldi	ptrL, LCD_BUF
	ldi	cnt, overheat_len
	rcall	strcpy
	rcall	OutBufToI2C

	sbi	BACKLIGHT_PORT, BACKLIGHT	; включаем подсветку

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Вывод на экран строчки "Error".
OutError:
	ldi	qtrL, err_msg
	ldi	ptrL, LCD_BUF + PD_POS
	ldi	cnt, err_msg_len
	rcall	strcpy
	rcall	OutBufToI2C

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
IdleSleep:
	; разрешаем сон
	ldi	temp1, SLEEP_IDLE | PULLUP_DISABLE ; это сон, просто сон..., Pull-up disable
	out	MCUCR, temp1
	; засыпаем в ожидании таймера
	sleep	; (вообще то тут ещё и АЦП стартанет, ну и фиг с ним, прерывание то запрещено)

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция загружает "идеальное" значения АЦП для заданного канала.
LoadNorma:
	; канал выпрямителя имеет делитель 1:20 и может измерять до 51.2В (512 единиц)
	; калибровка производится по входному напряжению в 40В
	ldi	qtrL, LOW(400)
	ldi	qtrH, HIGH(400)
	cpi	channel_cnt, CHNL_RECTIF
	breq	norma_founded
	; канал температуры использует все 10 бит, то есть, измеряет до 1024 единиц
	; калибровка производится по входному напряжению в 4В
	ldi	qtrL, LOW(819)	; (4В / 5В) * 1024 = 819
	ldi	qtrH, HIGH(819)
	cpi	channel_cnt, CHNL_TEMP
	breq	norma_founded
	; остальные каналы измеряют до 25.6В или 2.56А, то есть, до 256 единиц
	; калибровка производится по входному напряжению в 20В (2.0А...)
	ldi	qtrL, LOW(200)
	ldi	qtrH, HIGH(200)
norma_founded:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция пытается подогнать значение нормирующего коэффициента.
AdjustNormFactor:
	cp	qtrL, m16u1
	cpc	qtrH, m16u2
	breq	not_required	; попал!
	brlo	dec_k
	; значение меньше, надо подрастить коэффициент
	ldi	temp1, 0xC0
	cp	norm_factor, temp1	; проверяем, а то так можно и до нуля дорасти :)
	brsh	not_required
	inc	norm_factor
	ret
dec_k:	; значение больше, надо урезать коэффициент
	ldi	temp1, 0x40
	cp	norm_factor, temp1	; проверяем, а то можно и до нуля доползти
	brlo	not_required
	dec	norm_factor
	ret

not_required:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функции самокалибровки.
; Вычисление нормирующего коэффициента:
; U = adc*k;
; k = U / adc;
; вход:
;  channel_cnt - номер калибруемого канала
;  dres16uL:dres16uH - значение "прочитанное" из АЦП, совпадает с множимым в mc16uL:mc16uH
;
CalcK:
	; сохраняем входное значение на будущее
	mov	valL, dres16uL
	mov	valH, dres16uH
	; загружаем начальное значение нормирующего коэффициента
	ldi	temp1, 0x80
	mov	norm_factor, temp1

	clr	cnt	; здесь запомним направление движения коэффициента

adjust_loop:
	mov	param, norm_factor	; предыдущее значение

	; делаем пробное нормирование
	mov	dres16uL, valL
	mov	dres16uH, valH
	rcall	NormVal		; нормированное значение лежит в m16u1:m16u2
	rcall	LoadNorma	; ожидаемое значение лежит в qtrL:qtrH
	rcall	AdjustNormFactor; пробуем подогнать
	cp	norm_factor, param	; смотрим, как изменился коэффициент
	breq	k_founded	; не изменился, значит всё хорошо :)
	brlo	check_dec

check_inc:
	; коэффициент подрос, проверим, что было на прошлом шаге
	cpi	cnt, -1
	breq	k_founded	; сейчас ползем вверх, а было вниз, значит выход
	ldi	cnt, 1		; запомним рост коэффициента
	rjmp	adjust_loop
	
check_dec:
	; коэффициент уменьшился, проверим, что было на прошлом шаге
	cpi	cnt, 1
	breq	k_founded	; сейчас ползем вниз, а было вверх, значит выход
	ldi	cnt, -1		; запомним падение коэффициента
	; пока не нашли счастья, значит продолжаем поиск
	rjmp	adjust_loop

k_founded:
	mov	param, norm_factor
	ldi	pos, norms
	add	pos, channel_cnt
	rcall	EEWrite

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция собирает значения по заданному каналу и считает среднее.
; В результате получается 10 бит без обрезки.
SamplingChannel:
	clr	valL	; обнуляем значение перед накоплением
	clr	valH
	clr	cnt

point_loop2:
	rcall	IdleSleep

	rcall	RunAndReadADC	; читаем АЦП
	add	valL, adcvL	; накапливаем значение
	adc	valH, adcvH

	; обрабатываем счетчик точек
	inc	cnt
	cpi	cnt, AVG_POINT
	brne	point_loop2
;point_loop2
	; считаем среднее
	mov	dd16uL, valL
	mov	dd16uH, valH
	ldi	dv16uL, AVG_POINT
	clr	dv16uH
	rcall	div16u			; 251

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
DemoVal:
	ldi	param, BLANK
	rcall	FillBuf

	rcall	NormVal		; нормируем значение (считаем, что norm_factor так и лежит в регистре с момента CalcK)

	; преобразовать в BCD
	mov	fbinL, m16u1
	mov	fbinH, m16u2
	rcall	bin2BCD16	; это почти 1000 тактов процессора, то есть, 1/8мкс * 1000 = 125мкс
	ldi	param, P_POS
	rcall	OutBCD		; распаковываем получившийся BCD и вываливаем на индикатор
	; преобразуем цифирки в коды для семисегментного индикатора
	rcall	ConvertBuf
	; вываливаем буфер на индикатор
	rcall	OutBufToI2C	; ещё несколько миллисекунд

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Получает на вход номер канала в channel_cnt.
; Считает среднее, считает нормирующий коэффициент и сохраняет его.
;
NormChannel:
	rcall	SwitchADC	; переключаемся на нужный канал
	rcall	SamplingChannel
	rcall	TruncVal
	rcall	CalcK

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция общается с юзером, и калибрует один канал.
; Номер канала приходит в регистре param.
CalibrateChannel:
	rcall	WaitForBtnsRelease		; ждём пока отпустят кнопки

	mov	channel_cnt, param		; сохраняем номер канала
	rcall	ClrBuf				; чистим экранчик
	; выводим номер канала, чтобы пользователю не скучно было
	ldi	ptrL, LCD_BUF + CHNL_POS	; адрес начала буфера
	mov	param, channel_cnt
	subi	param, -chnl_name		; загружаем в param адрес с символом-именем канала
	rcall	EERead				; загружаем символ
	st	ptr, param			; выводим имя канала

	ldi	qtrL, quest			; выводим вопрос, надо ли калибровать канал
	ldi	ptrL, LCD_BUF + MSG_POS
	ldi	cnt, quest_len
	rcall	strcpy
	rcall	OutBufToI2C			; выводим полученную строку на экран

	rcall	WaitForButtonPress		; ждем нажатия кнопки
check_norm_need:
	sbrc	btns, BTN_MODE			; если нажали не кнопку Mode
	rjmp	skip_channel_norm		; то пропускаем калибровку канала
	; переходим к процедуре калибровки (если нажали кнопку Power)
norm_loop:
	rcall	WaitForBtnsRelease		; ждём, пока кнопку отпустят
	rcall	NormChannel			; нормируем канал

	rcall	ClrBuf
	ldi	qtrL, ack			; выводим подтверждение
	ldi	ptrL, LCD_BUF + MSG_POS
	ldi	cnt, ack_len
	rcall	strcpy
	rcall	OutBufToI2C			; выводим полученную строку на экран
	rcall	Wait2s				; ждем 2с, иначе подтверждение не будет читаться

demo_loop:					; демо-цикл для оценки качества нормирования
	rcall	SamplingChannel			; собираем данные
	rcall	TruncVal			; режем биты до нужного количества
	rcall	DemoVal				; показываем значение
	rcall	ReadBtns			; сканируем кнопки и сохраняем
	tst	btns				; проверяем нажатие кнопки
	breq	demo_loop			; если нажали - выходим
	rjmp	check_norm_need			; и проверяем, что там нажали

skip_channel_norm:
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Собственно, функция калибровки.
CalibrateDevice:
	; калибровка канала напряжения
	ldi	param, CHNL_U_OUT
	rcall	CalibrateChannel
	; калибровка канала тока
	ldi	param, CHNL_I_OUT
	rcall	CalibrateChannel
	; калибровка канала предельного тока
	ldi	param, CHNL_I_MAX
	rcall	CalibrateChannel
	; калибровка канала выпрямителя
	ldi	param, CHNL_RECTIF
	rcall	CalibrateChannel
	; калибровка канала температуры
	ldi	param, CHNL_TEMP
	rcall	CalibrateChannel

	rcall	WaitForBtnsRelease		; ждём пока отпустят кнопки
	rcall	InitVars

	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Функция ожидает нажатия кнопки.
WaitForButtonPress:
	rcall	Wait20ms
	rcall	ReadBtns
	tst	btns
	breq	WaitForButtonPress
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
WaitForBtnsRelease:
	rcall	Wait20ms
	rcall	ReadBtns
	tst	btns
	brne	WaitForBtnsRelease
	ret
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.DSEG
CMD_BUF:	.byte	6	; буфер для команд, которые надо вывести до вывода данных на индикатор
LCD_BUF:	.byte	10	; буфер для данных, выводимых на индикатор
; массивы значений прочитанных из АЦП

; массив из AVG_POINT точек предыдущих значений
ADC_START:	.byte	AVG_POINT*CHANNEL_LIMIT*2
ADC_END:
LAST_VAL:	.byte	CHANNEL_LIMIT*2
NORM_VAL:	.byte	CHANNEL_LIMIT*2

STACK:		.byte	42	; стек
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
.ESEG
; знакогенератор :)
;		0     1     2     3     4     5     6     7     8     9     E     "-"	градус
digits:	.db	0xEE, 0x44, 0xDA, 0xD6, 0x74, 0xB6, 0xBE, 0xE4, 0xFE, 0xF6, 0xBA, 0x10, 0xF0, 0, 0, 0, 1
; делитель (точнее, дополнение до 255) таймера...
; можно попробовать подкрутить, дабы частота сканирования была равна 100Гц
freq:	.db	TIMER0_PRELOAD
; значения для нормирования прочитанного из каналов АЦП
; 0x80 == 1.00
norms:	.db	0x80, 0x80, 0x80, 0x80, 0x80

; Таблица для перевода значений напряжения на термисторе в температуру.
; Термистор (RT) подключается через сопротивление R1 = 10000 Ом подключенное к GND.
; Сам термистор подключен к Vcc. АЦП получает входное напряжение с точки соединения RT и R1.
; На самом деле, здесь хранятся приращения значения читаемого с АЦП
; при изменении температуры на 5 градусов.
.equ	MinT	=-55	; минимально допустимое значение температуры (может быть ниже, но отображаться будет только это)
.equ	MaxT	=125	; максимально допустимое значение температуры
.equ	MinADC	=10	; значение, которое выдает АЦП, и которое соответствует минимальной температуре

dADCtbl:
.db	 5,  6,  8, 11, 14, 18, 23, 28, 33, 39, 45, 49, 53, 56, 57, 57
.db	55, 52, 49, 44, 40, 36, 31, 28, 24, 20, 18, 15, 13, 12,  9,  9
.db	 7,  6,  5
dADCtblEnd:

; версия железки
version_str:	.db	VERSION
version_str_end:
.equ	version_len	=version_str_end - version_str

; строка с буковками для перегрева (это коды для индикатора, не надо вызывать ConverBuf)
;			O V E r H E A t
overheat:	.db	0xEE, 0x6E, 0xBA, 0x18, 0x7C, 0xBA, 0xFC, 0x3A
overheat_end:
.equ	overheat_len	=overheat_end - overheat

; строка с вопросом 'CALIbr'
quest:		.db	0xAA, 0xFC, 0x2A, 0x44, 0x3E, 0x18
quest_end:
.equ	quest_len	=quest_end - quest

; подтверждение 'S A V E d'
ack:		.db	0xB6, 0xFC, 0x6E, 0xBA, 0x5E
ack_end:
.equ	ack_len		=ack_end - ack

; Имя канала для вывода на экран
;			U     I     L     t     r
chnl_name:	.db	0x6E, 0x44, 0x2A, 0x3A, 0x18

; сообщение об ошибке   E r r o r
err_msg:	.db	0xBA, 0x18, 0x18, 0x1E, 0x18
err_msg_end:
.equ	err_msg_len	=err_msg_end - err_msg
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
