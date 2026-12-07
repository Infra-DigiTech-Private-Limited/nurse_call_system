#include "wireless.h"

LoraP2p* LoraP2p::instance_ = nullptr;

LoraP2p::LoraP2p() {}

bool LoraP2p::init() {
  instance_ = this;

  pinMode(SIGNAL_LED, OUTPUT);
  signalOff_();

  // Different seed per node (NODE_ID mixed in) so units powered on together do not share backoffs.
  uint32_t seed = micros() ^ ((uint32_t)NODE_ID << 16);
  for (uint8_t i = 0; i < 8; i++) seed = (seed << 3) ^ (seed >> 29) ^ (uint32_t)analogRead(A3);
  randomSeed(seed);
  seq24_ = (uint32_t)random(0x1000000L);   // random start: a reboot does not reuse old packetIds

  LoRa.setPins(CS_PIN, RESET_PIN, IRQ_PIN);
  if (!LoRa.begin(FREQ_LORA)) {
    Serial.println(F("# LORA INIT FAILED"));
    return false;
  }

  rxHead_ = rxTail_ = 0;
  LoRa.onReceive(LoraP2p::onReceivePacket_);
  LoRa.receive();
  return true;
}

void LoraP2p::loop() {
  while (rxTail_ != rxHead_) {
    const RxSlot& r = rx_[rxTail_];
    inboundPacket_.clear();
    memcpy(inboundPacket_.raw, r.buf, r.len);
    const uint16_t n = r.len;
    rxRssi_ = r.rssi;
    rxTail_ = (uint8_t)((rxTail_ + 1) % RX_RING);   // free the slot only after copying
    handleFrame_(n);
  }
  serviceAck_();
}

void LoraP2p::clearAckWait_() {
  awaitingAck_ = false;
  awaitingAckPacketId_ = 0;
  awaitingAckFrom_ = 0;
  awaitingAckStartMs_ = 0;
  attempts_ = 0;
  retryPending_ = false;
  retryAtMs_ = 0;
}

// Listen-before-talk is only a courtesy check (random backoff + ACK/retry do the real work).
bool LoraP2p::txOutbound_() {
  for (uint8_t i = 0; i < NN_LBT_MAX_DEFER; i++) {
    if (LoRa.rssi() < NN_BUSY_RSSI_DBM) break;
    delay(random(10, 40));
  }
  bool ok = (LoRa.beginPacket() != 0);
  if (ok) {
    LoRa.write(outboundPacket_.raw, outboundPacket_.usedLen());
    ok = (LoRa.endPacket() != 0);
  }
  LoRa.receive();
  return ok;
}

bool LoraP2p::transmitDirect(uint8_t dst, uint8_t type, const uint8_t* data, uint8_t length) {
  if (length > NN_MAX_DATA) length = NN_MAX_DATA;

  if (awaitingAck_) {   // an earlier packet was never confirmed: report it, do not drop silently
    const uint32_t pid = awaitingAckPacketId_;
    const uint8_t  to  = awaitingAckFrom_;
    clearAckWait_();
    signalOff_();
    if (onAckFail_) onAckFail_(pid, to);
  }

  outboundPacket_.clear();
  outboundPacket_.f.src  = (uint8_t)NODE_ID;
  outboundPacket_.f.dst  = dst;
  outboundPacket_.f.type = type;
  outboundPacket_.f.packetId = make_packet_id((uint8_t)NODE_ID, (seq24_++ & 0x00FFFFFFUL));
  lastTxPacketId_ = outboundPacket_.f.packetId;
  outboundPacket_.f.dataN = length;
  if (length && data) memcpy(outboundPacket_.f.data, data, length);
  // hopN wire byte (raw[11+dataN]) is already 0 from clear()
  pkt_finalize(outboundPacket_);

  const bool needAck = (dst != DST_BROADCAST && type != PKT_ACK);
  if (needAck) delay(random(0, INITIAL_BACKOFF_MS + 1));   // random backoff vs simultaneous presses

  const bool ok = txOutbound_();

  if (needAck) {   // arm even if the first send failed: the retry logic recovers
    awaitingAck_ = true;
    awaitingAckPacketId_ = outboundPacket_.f.packetId;
    awaitingAckFrom_ = dst;
    awaitingAckStartMs_ = millis();
    attempts_ = 1;
    retryPending_ = false;
    signalOn_();
  }
  return ok;
}

void LoraP2p::serviceAck_() {
  if (!awaitingAck_) return;
  const uint32_t now = millis();

  if (retryPending_) {
    if ((int32_t)(now - retryAtMs_) >= 0) {
      retryPending_ = false;
      txOutbound_();                       // same packet, same packetId -> receivers deduplicate
      attempts_++;
      awaitingAckStartMs_ = millis();
    }
    return;
  }

  if ((uint32_t)(now - awaitingAckStartMs_) < (uint32_t)ACK_TIMEOUT_MS) return;

  if (attempts_ < TX_MAX_ATTEMPTS) {
    uint32_t win = (uint32_t)RETRY_BACKOFF_BASE_MS << (attempts_ - 1);   // binary exponential
    if (win > (uint32_t)RETRY_BACKOFF_MAX_MS) win = RETRY_BACKOFF_MAX_MS;
    retryAtMs_ = now + (uint32_t)random(0, (long)win + 1);
    retryPending_ = true;
    return;
  }

  const uint32_t pid = awaitingAckPacketId_;
  const uint8_t  to  = awaitingAckFrom_;
  clearAckWait_();
  signalOff_();
  if (onAckFail_) onAckFail_(pid, to);     // all attempts used up
}

// ---- interrupt context: copy only, no parsing, no Serial, no transmit ----
void LoraP2p::onReceivePacket_(int packetSize) {
  LoraP2p* s = instance_;
  if (!s) return;
  const uint8_t next = (uint8_t)((s->rxHead_ + 1) % RX_RING);
  if (packetSize <= 0 || packetSize > NN_MAX_FRAME || next == s->rxTail_) {
    s->rxDropped_++;
    return;
  }
  RxSlot& r = s->rx_[s->rxHead_];
  uint8_t n = 0;
  while (LoRa.available() && n < packetSize) r.buf[n++] = (uint8_t)LoRa.read();
  r.len = n;
  r.rssi = (int16_t)LoRa.packetRssi();
  s->rxHead_ = next;
}

void LoraP2p::handleFrame_(uint16_t n) {
  uint8_t hopN = 0;
  bool legacy = false;
  if (!nn_parse_frame(inboundPacket_, n, hopN, legacy)) { badFrames_++; return; }

  const uint8_t dst = inboundPacket_.f.dst;
  const bool isBroadcast = (dst == DST_BROADCAST);
  const bool isForMe = (dst == (uint8_t)NODE_ID);
  if (!isForMe && !isBroadcast) return;     // units/gateway never forward; boosters do

  if (inboundPacket_.f.type == PKT_ACK) {
    if (isForMe && awaitingAck_ &&
        inboundPacket_.f.packetId == awaitingAckPacketId_ &&
        inboundPacket_.f.src == awaitingAckFrom_) {
      const uint32_t ackedId = awaitingAckPacketId_;
      const uint8_t  from    = awaitingAckFrom_;
      clearAckWait_();
      signalOff_();
      if (onAck_) onAck_(ackedId, from);
    }
    return;
  }

  if (isForMe) {
    if (accept_ && !accept_(inboundPacket_)) { rejected_++; return; }   // no ACK -> sender retries
    sendAck_(inboundPacket_, hopN, legacy);
  }
  if (onPacket_) onPacket_(inboundPacket_);
}

// ACK keeps the original packetId, goes to the original src. data[0] = "next-hop hint": the last
// booster in the hop list of the packet we received (0 = heard directly). Boosters use it to pick
// who forwards the ACK. Old units ignore ACK data.
void LoraP2p::sendAck_(const Packet& rx, uint8_t hopN, bool legacy) {
  Packet ack;
  ack.clear();
  ack.f.src = (uint8_t)NODE_ID;
  ack.f.dst = rx.f.src;
  ack.f.type = PKT_ACK;
  ack.f.packetId = rx.f.packetId;
  ack.f.dataN = 1;
  ack.f.data[0] = legacy ? 0 : nn_lastHop(rx, hopN);
  pkt_finalize(ack);

  delay(ACK_TURNAROUND_MS + random(0, ACK_JITTER_MS + 1));   // let the forwarder return to RX
  if (LoRa.beginPacket()) {
    LoRa.write(ack.raw, ack.usedLen());
    LoRa.endPacket();
  }
  LoRa.receive();
}
