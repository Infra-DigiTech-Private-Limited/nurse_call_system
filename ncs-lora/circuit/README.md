# Circuit diagrams — LoRa nurse call system

**[NCS_LoRa_Circuit_Diagram.pdf](NCS_LoRa_Circuit_Diagram.pdf)** — one page per board. Every microcontroller pin is given as its **ATmega328P DIP-28 pin number**.

| Page | Board | Firmware |
|---|---|---|
| 1 | Battery calling unit — soft power switch, 5 buttons, Ra-02 | `firmware/calling_unit/CALLING_UNIT_BATTERY` |
| 2 | Booster (repeater) — Ra-02, RX/TX LEDs, 5 V → 3.3 V | `firmware/booster/BOOSTER` |
| 3 | Gateway — Ra-02, USB serial to the Raspberry Pi | `firmware/gateway/GATEWAY` |

All three boards run the ATmega328P at **3.3 V with an 8 MHz crystal** (the Ra-02 is a 3.3 V part, maximum 3.6 V).

## Ra-02 LoRa ↔ ATmega328P (all boards)

| Ra-02 pin | Signal | ATmega328P pin | Port | Arduino |
|---|---|---|---|---|
| 15 | NSS | 16 | PB2 | D10 |
| 12 | SCK | 19 | PB5 | D13 |
| 14 | MOSI | 17 | PB3 | D11 |
| 13 | MISO | 18 | PB4 | D12 |
| 4 | RESET | 15 | PB1 | D9 |
| 5 | DIO0 | 4 | PD2 | D2 |
| 3 | 3.3 V | — | — | supply |
| 2, 9, 16 | GND | 8, 22 | — | GND |
| 1 | ANT | — | — | 433 MHz antenna |

## ATmega328P support parts (all boards)

| ATmega328P pin | Connect to |
|---|---|
| 7 VCC, 20 AVCC | 3.3 V supply, 100 nF to GND |
| 8, 22 GND | GND |
| 1 RESET (PC6) | 10 kΩ to VCC (+ 100 nF from DTR on booster / gateway for upload) |
| 9, 10 XTAL (PB6, PB7) | 8 MHz crystal, 22 pF from each pin to GND |
| 21 AREF | 100 nF to GND |

## Page 1 — battery calling unit

| Function | ATmega328P pin | Port | Arduino | Connection |
|---|---|---|---|---|
| Nurse call | 13 | PD7 | D7 | SW1 via D2; SW1 also → gate via D1 |
| Emergency | 14 | PB0 | D8 | SW2 via D4; gate via D3 |
| Code blue | 25 | PC2 | A2 | SW3 via D6; gate via D5 (sends EXTRA2) |
| Pantry | 27 | PC4 | A4 | SW4 via D8; gate via D7 (sends EXTRA3) |
| Call reset | 12 | PD6 | D6 | SW5 via D10; gate via D9 |
| Power hold | 5 | PD3 | D3 | 100k → BC547 base (holds the SI2301 gate low) |
| Sticker LED | 23 | PC0 | A0 | 330 Ω → LED → GND |
| Signal LED | 28 | PC5 | A5 | 330 Ω → LED → GND |

Soft power switch: battery + → SI2301 (P-MOSFET) source, drain → VCC, 100k gate pull-up. Any button pulls the gate low through its 1N4007 and powers the board; firmware then sets pin 5 HIGH to stay on and LOW to switch off. The firmware does not drive pin 5 yet.

## Page 2 — booster

| Function | ATmega328P pin | Port | Arduino | Connection |
|---|---|---|---|---|
| RX LED | 23 | PC0 | A0 | 330 Ω → LED → GND |
| TX LED | 24 | PC1 | A1 | 330 Ω → LED → GND |
| Debug serial in / out | 2 / 3 | PD0 / PD1 | D0 / D1 | J1 UART header (upload, 9600 log) |

Power: 5 V adapter → AMS1117-3.3 → 3.3 V.

## Page 3 — gateway

| Function | ATmega328P pin | Port | Arduino | Connection |
|---|---|---|---|---|
| Event LED (door indicator) | 24 | PC1 | A1 | 330 Ω → LED → GND, on 5 s after a call |
| Signal LED | 28 | PC5 | A5 | 330 Ω → LED → GND |
| Serial to Pi | 2 / 3 | PD0 / PD1 | D0 / D1 | USB-UART (CH340 / CP2102, 3.3 V) → Pi USB, 9600 |

Power: 5 V from the Pi's USB → AMS1117-3.3 → 3.3 V.

## Editing

```
pip install cairosvg pypdf
python3 ncs-lora/circuit/tools/gen_ncs_circuits.py ncs-lora/circuit
```
