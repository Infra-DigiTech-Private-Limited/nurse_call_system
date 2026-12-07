#pragma once
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#define F(x) ((const __FlashStringHelper*)(x))
class __FlashStringHelper;
#define HEX 16
#define HIGH 1
#define LOW 0
#define OUTPUT 1
#define INPUT 0
#define INPUT_PULLUP 2
#define A0 14
#define A1 15
#define A2 16
#define A3 17
#define A5 19
#define RISING 3
extern unsigned long g_now; inline unsigned long millis(){return g_now;} inline unsigned long micros(){return 0;}
inline void delay(unsigned long){} inline void delayMicroseconds(unsigned){}
inline void pinMode(int,int){} inline void digitalWrite(int,int){} inline int digitalRead(int){return 0;}
inline int analogRead(int){return 0;}
inline long random(long a,long b){return a+(b>a?rand()%(b-a):0);} inline long random(long b){return b?rand()%b:0;}
inline void randomSeed(unsigned long s){srand(s);}
inline void noInterrupts(){} inline void interrupts(){}
struct SerialC{ void begin(long){} template<class T> void print(T){} template<class T> void print(T,int){}
 template<class T> void println(T){} template<class T> void println(T,int){} void println(){}
 int available(){return 0;} int read(){return -1;} int availableForWrite(){return 64;} size_t write(uint8_t){return 1;} size_t write(const uint8_t*,size_t n){return n;} void flush(){} };
extern SerialC Serial;
