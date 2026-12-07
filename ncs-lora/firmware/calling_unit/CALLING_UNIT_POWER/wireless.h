#ifndef WIRELESS_H
#define WIRELESS_H

#include <Arduino.h>
#include <LoRa.h>
#include "packet.h"
#include "nursenet.h"

// ===============================
// NODE ID DEFAULT (define NODE_ID in the main sketch BEFORE including this file)
// ===============================
#ifndef NODE_ID
  #define NODE_ID 0x01
#endif
#ifndef DST_BROADCAST
  #define DST_BROADCAST 0xFF
#endif

// ---- ACK / retry / backoff ----
#ifndef ACK_TIMEOUT_MS
  #define ACK_TIMEOUT_MS 1500          // wait per attempt (worst 2-hop round trip ~1.1 s)
#endif
#ifndef TX_MAX_ATTEMPTS
  #define TX_MAX_ATTEMPTS 4            // 1 first send + 3 retries (same packetId)
#endif
#ifndef INITIAL_BACKOFF_MS
  #define INITIAL_BACKOFF_MS 250       // random wait 0..N before the first send
#endif
#ifndef RETRY_BACKOFF_BASE_MS
  #define RETRY_BACKOFF_BASE_MS 250    // retry n waits random 0..(base << (n-1)), capped
#endif
#ifndef RETRY_BACKOFF_MAX_MS
  #define RETRY_BACKOFF_MAX_MS 2000
#endif
#define ACK_TURNAROUND_MS 5
#define ACK_JITTER_MS     8
#define RX_RING           4

static_assert(NN_DEDUPE_MS < ACK_TIMEOUT_MS, "booster dedupe window must be shorter than the unit retry interval");

// ---- Pins / radio (unchanged) ----
#ifndef SIGNAL_LED
  #define SIGNAL_LED A5   // ATmega328P pin 28 (PC5) - signal LED
#endif
#ifndef CS_PIN
  #define CS_PIN 10       // ATmega328P pin 16 (PB2) - Ra-02 NSS (Ra-02 pin 15)
#endif
#ifndef RESET_PIN
  #define RESET_PIN 9     // ATmega328P pin 15 (PB1) - Ra-02 RESET (Ra-02 pin 4)
#endif
#ifndef IRQ_PIN
  #define IRQ_PIN 2       // ATmega328P pin 4 (PD2) - Ra-02 DIO0 (Ra-02 pin 5)
#endif
#ifndef FREQ_LORA
  #define FREQ_LORA 443E6
#endif

class LoraP2p {
public:
  typedef void (*OnPacketFn)(const Packet& pkt);            // unchanged
  typedef void (*OnAckFn)(uint32_t packetId, uint8_t from);  // unchanged
  typedef void (*OnAckFailFn)(uint32_t packetId, uint8_t to);// unchanged, now after all retries
  // NEW (optional): called before ACKing a packet for this node. Return false = "cannot take it
  // now" -> NO ACK is sent, so the sender retries. Used by the gateway when its queue is full.
  typedef bool (*AcceptFn)(const Packet& pkt);

  LoraP2p();
  bool init();
  void loop();   // must be called often: delivers frames, runs ACK timeout / retries

  bool transmitDirect(uint8_t dst, uint8_t type, const uint8_t* data, uint8_t length);

  void setOnPacket(OnPacketFn fn)   { onPacket_ = fn; }
  void setOnAck(OnAckFn fn)         { onAck_ = fn; }
  void setOnAckFail(OnAckFailFn fn) { onAckFail_ = fn; }
  void setAccept(AcceptFn fn)       { accept_ = fn; }

  uint32_t lastTxPacketId() const { return lastTxPacketId_; }
  bool isAckPending() const { return awaitingAck_; }
  int  rxRssi() const { return rxRssi_; }          // RSSI (dBm) of the frame being delivered
  uint16_t badFrames() const { return badFrames_; }
  uint16_t rxDropped() const { return rxDropped_; }
  uint16_t rejected() const { return rejected_; }

private:
  struct RxSlot { uint8_t len; int16_t rssi; uint8_t buf[NN_MAX_FRAME]; };

  Packet inboundPacket_;
  Packet outboundPacket_;

  RxSlot rx_[RX_RING];
  volatile uint8_t rxHead_ = 0;   // written by LoRa interrupt
  volatile uint8_t rxTail_ = 0;   // written by loop()
  volatile uint16_t rxDropped_ = 0;
  int rxRssi_ = 0;

  bool     awaitingAck_ = false;
  uint32_t awaitingAckPacketId_ = 0;
  uint8_t  awaitingAckFrom_ = 0;
  uint32_t awaitingAckStartMs_ = 0;
  uint8_t  attempts_ = 0;
  bool     retryPending_ = false;
  uint32_t retryAtMs_ = 0;

  uint32_t lastTxPacketId_ = 0;
  uint32_t seq24_ = 0;
  uint16_t badFrames_ = 0;
  uint16_t rejected_ = 0;

  OnPacketFn  onPacket_ = nullptr;
  OnAckFn     onAck_ = nullptr;
  OnAckFailFn onAckFail_ = nullptr;
  AcceptFn    accept_ = nullptr;

  static void onReceivePacket_(int packetSize);   // interrupt: only copies bytes
  void handleFrame_(uint16_t n);
  void sendAck_(const Packet& rx, uint8_t hopN, bool legacy);
  bool txOutbound_();
  void serviceAck_();
  void clearAckWait_();

  inline void signalOn_()  { digitalWrite(SIGNAL_LED, HIGH); }
  inline void signalOff_() { digitalWrite(SIGNAL_LED, LOW);  }

  static LoraP2p* instance_;
};

#endif
