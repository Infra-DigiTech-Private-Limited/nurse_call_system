#include "Arduino.h"
#include "nursenet.h"
#include <stdio.h>
#define CHK(c) do{ if(!(c)){printf("FAIL line %d: %s\n",__LINE__,#c); return 1;} }while(0)
int main(){
  // frame exactly as the ORIGINAL wireless.ino builds it
  Packet a; a.clear(); a.f.src=0x22; a.f.dst=0x01; a.f.type=PKT_DATA;
  a.f.packetId=make_packet_id(0x22,5); a.f.dataN=2; a.f.data[0]=0x14; a.f.data[1]=87;
  pkt_finalize(a); uint16_t n=a.usedLen(); CHK(n==14);
  Packet r; r.clear(); memcpy(r.raw,a.raw,n);
  uint8_t h; bool lg; CHK(nn_parse_frame(r,n,h,lg) && h==0 && !lg);
  // booster 1 appends, booster 2 appends
  Packet f1=r; uint16_t n1=nn_append_hop(f1,0x02,70); CHK(n1==16);
  Packet g; g.clear(); memcpy(g.raw,f1.raw,n1);
  CHK(nn_parse_frame(g,n1,h,lg) && h==1 && !lg && nn_lastHop(g,h)==0x02 && nn_hasHop(g,2,h) && !nn_hasHop(g,3,h));
  CHK(pkt_verify(g));                       // OLD verify path still accepts forwarded frames
  uint16_t n2=nn_append_hop(g,0x03,80); CHK(n2==18);
  Packet k; k.clear(); memcpy(k.raw,g.raw,n2);
  CHK(nn_parse_frame(k,n2,h,lg) && h==2 && nn_lastHop(k,h)==3);
  // corruption / bad lengths
  k.raw[12]^=0x40; CHK(!nn_parse_frame(k,n2,h,lg)); k.raw[12]^=0x40;
  CHK(!nn_parse_frame(k,n2-1,h,lg)); CHK(!nn_parse_frame(k,5,h,lg));
  Packet big=a; big.f.dataN=200; CHK(!nn_parse_frame(big,300,h,lg));
  // legacy booster frame: hopN byte=1, no entries, len 12+dataN, checksum recomputed by old code
  Packet L=a; L.raw[11+2]=1; pkt_finalize(L); Packet lr; lr.clear(); memcpy(lr.raw,L.raw,14);
  CHK(nn_parse_frame(lr,14,h,lg) && h==1 && lg);
  // ACK with hint
  Packet ack; ack.clear(); ack.f.src=1; ack.f.dst=0x22; ack.f.type=PKT_ACK; ack.f.packetId=a.f.packetId;
  ack.f.dataN=1; ack.f.data[0]=nn_lastHop(g,1); pkt_finalize(ack); CHK(ack.usedLen()==13);
  printf("all wire tests passed\n"); return 0; }
