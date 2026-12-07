// Host simulation of the multi-NCS booster. Build from the firmware root:
//   g++ -std=gnu++17 -Itests/sim_stub -Ibooster/BOOSTER tests/test_multi_ncs.cpp -o /tmp/sim && /tmp/sim
#define BOOSTER_LOG 0
#define setup bsetup
#define loop bloop
#include "../booster/BOOSTER/BOOSTER.ino"
#undef setup
#undef loop
#include <stdio.h>
unsigned long g_now=0; SerialC Serial; LoRaC LoRa;
static void inject(const Packet& p){ uint16_t n=12+p.f.dataN+2*p.raw[11+p.f.dataN]; LoRa.rx.assign(p.raw,p.raw+n); LoRa.rp=0; bloop(); LoRa.rx.clear(); LoRa.rp=0; }
static Packet mk(uint16_t net,uint8_t src,uint8_t dst,uint8_t type,uint32_t pid,uint8_t d0){ Packet p; p.clear(); p.f.netId=net; p.f.src=src; p.f.dst=dst; p.f.type=type; p.f.packetId=pid; p.f.dataN=1; p.f.data[0]=d0; p.raw[12]=0; pkt_finalize(p); return p; }
static void run(unsigned long ms){ for(unsigned long t=0;t<ms;t++){ g_now++; bloop(); } }
#define CHK(c) do{ if(!(c)){printf("FAIL line %d: %s\n",__LINE__,#c); return 1;} }while(0)
int main(){ bsetup();
  uint32_t pid=make_packet_id(0x11,7);           // SAME room + seq in both systems
  inject(mk(0xBEEF,0x11,0x01,PKT_DATA,pid,0x12));
  inject(mk(0xBEF0,0x11,0x01,PKT_DATA,pid,0x14));
  inject(mk(0xBEF1,0x11,0x01,PKT_DATA,pid,0x12)); // station 3
  inject(mk(0x1234,0x11,0x01,PKT_DATA,pid,0x12)); // foreign NCS: ignored
  run(600);
  CHK(LoRa.sent.size()==3);
  { int s3=0; for(auto&f:LoRa.sent) if((f[0]|(f[1]<<8))==0xBEF1) s3++; CHK(s3==1); }
  for(size_t i=0;i<LoRa.sent.size();i++) if((LoRa.sent[i][0]|(LoRa.sent[i][1]<<8))==0xBEF1){ LoRa.sent.erase(LoRa.sent.begin()+i); break; }
  uint16_t nets[2]; for(int i=0;i<2;i++){ CHK(LoRa.sent[i].size()==15); nets[i]=LoRa.sent[i][0]|(LoRa.sent[i][1]<<8);
    Packet q; q.clear(); memcpy(q.raw,LoRa.sent[i].data(),15); uint8_t h; bool lg; CHK(nn_parse_frame(q,15,h,lg,true)&&h==1&&q.raw[13]==BOOSTER_ID); }
  CHK((nets[0]==0xBEEF&&nets[1]==0xBEF0)||(nets[0]==0xBEF0&&nets[1]==0xBEEF));
  // ACK of NCS1 must not cancel a pending NCS2 frame
  LoRa.sent.clear(); uint32_t p2=make_packet_id(0x12,9);
  inject(mk(0xBEEF,0x12,0x01,PKT_DATA,p2,0x12)); inject(mk(0xBEF0,0x12,0x01,PKT_DATA,p2,0x12));
  inject(mk(0xBEEF,0x01,0x12,PKT_ACK,p2,0));      // gateway 1 ACKs (heard directly)
  run(600);
  int n1=0,n2=0; for(auto&f:LoRa.sent){ uint16_t nt=f[0]|(f[1]<<8); uint8_t ty=f[5]; if(nt==0xBEF0&&ty==PKT_DATA) n2++; if(nt==0xBEEF&&ty==PKT_DATA) n1++; }
  CHK(n2==1); CHK(n1==0);
  printf("3-station booster sim passed (%zu frames sent in step 2)\n",LoRa.sent.size()); return 0; }
