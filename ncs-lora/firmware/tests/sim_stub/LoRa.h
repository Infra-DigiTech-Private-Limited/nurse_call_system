#pragma once
#include "Arduino.h"
#include <vector>
struct LoRaC{ std::vector<uint8_t> rx; size_t rp=0; std::vector<std::vector<uint8_t>> sent; std::vector<uint8_t> cur;
 void setPins(int,int,int){} int begin(long){return 1;} void receive(int=0){} void idle(){}
 int beginPacket(int=0){cur.clear();return 1;} int endPacket(bool=false){sent.push_back(cur);return 1;}
 size_t write(const uint8_t*b,size_t n){cur.insert(cur.end(),b,b+n);return n;} size_t write(uint8_t b){cur.push_back(b);return 1;}
 int parsePacket(int=0){ if(rp==0&&!rx.empty()) {rp=1; return (int)rx.size();} return 0;}
 int available(){return rp && rp-1<rx.size();} int read(){return rx[(rp++)-1];} int packetRssi(){return -70;} int rssi(){return -120;} };
extern LoRaC LoRa;
