# Wired nurse call hub — 28 channels (8051)

The hub reads 28 wired bed lines through EL817 optocouplers, decodes the call type from pulse length, and sends ASCII frames to the Raspberry Pi over RS-232.

## Files

| Path | Contents |
|---|---|
| [circuit/NCS_Wired_Hub_Connection_Diagram.pdf](circuit/NCS_Wired_Hub_Connection_Diagram.pdf) | One-page connection diagram (Rev F). The PNG is the same page as an image. |
| [firmware/MVV1.ASM](firmware/MVV1.ASM) | Firmware for panel 01 |
| [firmware/MVV12.ASM](firmware/MVV12.ASM) | Firmware for panel 02. Same as MVV1 except `PNO EQU 02`. |

## Main parts

| Part | Function |
|---|---|
| AT89S52, 40-pin DIP, 24 MHz crystal | Controller |
| 28 × EL817 | Bed inputs: 4.7 kΩ series resistor on opto pin 2, 4.7 kΩ pull-up on each MCU input |
| ILX232N | RS-232 to the Pi: 4 × 22 µF charge-pump capacitors, 1000 µF / 25 V across the 4-pin connector (5V, GND, TX, RX) |
| 8-pin communication IC (socket) | Second serial output on terminal "07 06" |
| 2 × BC547 | RX LED (pin 16) and TX LED (pin 17): 1 kΩ base resistor, 560 Ω LED resistor |
| C8 2200 µF / 25 V | +5 V supply filter. Power LED: +5 V → 1 kΩ → LED → GND |

## Bed → MCU pins

| Beds | MCU port | MCU pins |
|---|---|---|
| 1–8 | P1.0–P1.7 | 1–8 |
| 9–12 | P3.2–P3.5 | 12–15 |
| 13–20 | P2.0–P2.7 | 21–28 |
| 21–28 | P0.7–P0.0 | 32–39 |

## Serial output

2400 baud, 8N1 (24 MHz crystal).

- Call: `*PPTBB#` — PP = panel (01 / 02), T = type (`R` nurse, `T` toilet, `E` emergency, `H` housekeeping, `P` pantry, `M` maintenance), BB = bed 01–28. Example: `*01R07#`.
- Reset: `-PPBB#`. Example: `-0107#`.
