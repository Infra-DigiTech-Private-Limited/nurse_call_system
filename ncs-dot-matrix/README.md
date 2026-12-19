# Dot Matrix Nurse Call System (NCS) – Buzzer Mute firmware

**Infra DigiTech Private Limited**

This folder holds the 8051 firmware for the **Dot Matrix NCS display board, "Buzzer Mute" version**, and the board's circuit diagram.

The board reads up to 26 wired bed calling units and shows the called rooms on a 24-character 5×7 LED dot-matrix display (3 rows × 8 characters). A buzzer beeps while any call is active, and a mute switch silences it until the next new call.

```
Bed calling unit (NSLV, AT89C2051)
        │  one wired line per bed (short pulse = call, long pulse = reset)
        ▼
26 × EL817 optocoupler inputs
        │  16 via 2 × 74LS151, 10 direct
        ▼
AT89S52 (24 MHz) ──► 18 × 74HC595 (columns) ──► 24 × 5×7 dot-matrix characters
        │        └─► 74HC138 + 7 × TIP32 (rows R1–R7)
        ├─► buzzer (pin 26)
        └─◄ mute switch (pin 27)
```

---

## Contents

1. [Folder layout](#1-folder-layout)
2. [Hardware](#2-hardware)
3. [8051 pin map](#3-8051-pin-map)
4. [How the firmware works](#4-how-the-firmware-works)
5. [Bed calling unit (NSLV)](#5-bed-calling-unit-nslv)
6. [Settings to change per site](#6-settings-to-change-per-site)
7. [Firmware versions in this folder](#7-firmware-versions-in-this-folder)
8. [Building and programming](#8-building-and-programming)
9. [Notes and things to check](#9-notes-and-things-to-check)

---

## 1. Folder layout

| Path | Contents |
|---|---|
| [`circuit/Dot_Matrix_NCS_Full_Circuit.pdf`](circuit/Dot_Matrix_NCS_Full_Circuit.pdf) | Full circuit, one A1 sheet (Rev B), with a PNG of the same page |
| [`circuit/Dot_Matrix_NCS_Full_Circuit_Large_Print.pdf`](circuit/Dot_Matrix_NCS_Full_Circuit_Large_Print.pdf) | Same circuit, 9 × A3 pages, one section per page |
| `firmware/buzzer-mute/<site>/` | Display board firmware (`.ASM` source, `.HEX` where one exists), one folder per customer site |
| `firmware/buzzer-mute/st-johns-hospital/NSLV.ASM` | Bed calling unit firmware (AT89C2051) |

Only `.ASM` and `.HEX` files are kept here. The assembler and linker (`X8051.EXE`, `LINK51.EXE`) and the `.OBJ` files are not in git.

Circuit drawn by Muthukrishnan.

## 2. Hardware

| Part | Qty | Function |
|---|---|---|
| AT89S52, 40-pin DIP, 24 MHz crystal | 1 | Controller. Reset: 100 µF to +5 V on pin 9 |
| EL817 optocoupler | 26 | One per calling unit: 4.7 kΩ series resistor on pin 2, 4.7 kΩ pull-up on pin 4 |
| 74LS151 (8-to-1 multiplexer) | 2 | Units 1–8 (IC1) and 9–16 (IC2). Select lines A, B, C are shared |
| 74HC595 | 18 | Column drivers: 9 on the left block, 9 on the right block, 3 per 4-character row block. 103 (10 nF) capacitor at each |
| 74HCT14 | 1 | Buffers the 595 clock (two inverters) and latch (one inverter) |
| 74HC138 | 1 | Selects one of 7 dot rows |
| TIP32 PNP | 7 | Row drivers: 1 kΩ base resistor; collector to dot row R1–R7 of all 24 characters |
| 22 Ω resistor | 120 | Column resistors, 5 per character |
| 5×7 dot-matrix character | 24 | 3 rows × 8 (4 left + 4 right) |
| Buzzer, mute switch | 1 + 1 | Pin 26 and pin 27 |
| 2200 µF | 1 | +5 V supply filter |

## 3. 8051 pin map

| Pin | Port | Connected to |
|---|---|---|
| 1, 2, 3 | P1.0, P1.1, P1.2 | 74LS151 select A, B, C (both ICs) |
| 4 | P1.3 | 74LS151 IC1 strobe G (units 1–8) |
| 7 | P1.6 | 74LS151 IC1 output Y |
| 6 | P1.5 | 74LS151 IC2 strobe G (units 9–16) |
| 5 | P1.4 | 74LS151 IC2 output Y |
| 8 | P1.7 | Unit 17 |
| 12–17 | P3.2–P3.7 | Units 18–23 |
| 23 | P2.2 | Unit 24 |
| 24, 25 | P2.3, P2.4 | Units 25, 26 |
| 26 | P2.5 | Buzzer |
| 27 | P2.6 | Mute switch (low = mute) |
| 34 | P0.5 | 595 data (first 595, pin 14) |
| 33 | P0.6 | 595 clock, through 74HCT14 pins 3→4→5→6 |
| 36 | P0.3 | 595 latch, through 74HCT14 pins 1→2 |
| 39, 38, 37 | P0.0, P0.1, P0.2 | 74HC138 A0, A1, A2 |
| 35 | P0.4 | 74HC138 E1 and E2 (low = display on) |
| 18, 19 | XTAL2, XTAL1 | 24 MHz crystal, 2 × 22 pF |

Every input is active low: idle = 1, call = 0.

## 4. How the firmware works

**Timing.** Timer 0 runs in mode 2 and interrupts every 251 machine cycles (about 125 µs at 24 MHz). Every 10th interrupt the ISR draws one dot row and scans all 26 inputs.

**Display.** The ISR shifts the column data for one dot row into the 18 × 74HC595 (P0.5 data, P0.6 clock), latches it (P0.3), then turns on that row's TIP32 through the 74HC138 (P0.0–P0.2, enable P0.4). It steps through rows R1–R7 and repeats. Characters come from the `CHRSET` font table.

**Inputs.** For each unit the firmware counts scans while the line is low. When the line goes high again it checks the count:

| Count | Result |
|---|---|
| below 32 | ignored (noise) |
| 32 to 95 | **call**: room added to the call list |
| 96 or more | **reset**: room removed from the call list |

Units 1–16 are read through the 74LS151s (`READ1` and `READ2`). Units 17–26 are read directly (`P1.7`, `P3.2`–`P3.7`, `P2.2`–`P2.4`).

**Call list.** Up to 6 active calls are kept (`MEM1`–`MEM6`). Each is shown as its 4-character room name from the `RNO` table, so 6 calls fill the 24 characters. A new call goes to the next free place. A reset removes it and moves the rest up.

**Buzzer and mute.** While any call is active the buzzer pin (P2.5) is toggled to beep. If the mute switch pulls P2.6 low, the beeping stops (`BEPOFF`). The next new call turns the beeping back on.

**Last place.** While fewer than 6 calls are active, the last 4-character place shows a moving dot. The code also reads a DS1307 clock at start-up and periodically (see [section 9](#9-notes-and-things-to-check)).

## 5. Bed calling unit (NSLV)

`st-johns-hospital/NSLV.ASM` is the bed-side unit: AT89C2051, 8 MHz, with a common reset switch.

| Pin | Function |
|---|---|
| P1.0 | Call button (active low) |
| P1.1 | Cancel / reset button (active low) |
| P1.2 | Output line to the display board (high = pulse) |
| P1.3, P1.4 | Call-active output and blinking LED |

A call button press sends a short pulse on P1.2. The cancel button sends a long pulse and clears the LEDs.

## 6. Settings to change per site

Edit these at the top of the `.ASM` file, then rebuild:

| Setting | Meaning |
|---|---|
| `MAXNO` | Number of rooms + 1. Inputs above this number are ignored |
| `RNO` table (near the end of the file) | 26 entries of 4 characters each: the name shown for each unit, in input order (unit 1 first). Pad short names with spaces, for example `' 103'` |
| `BEEPNO` | Number of beeps (used by `ATG87N` when `BUZTY` = 01) |
| `BUZTY` (`ATG87N` only) | `01` = fixed number of beeps, `02` = continuous beeping |

## 7. Firmware versions in this folder

All display versions below except `hoskote/rf/P1S.ASM` use the pin map in [section 3](#3-8051-pin-map). They differ in the room names, the number of rooms and the beep options.

| Folder | File | Date | MAXNO | Rooms shown | Notes |
|---|---|---|---|---|---|
| `others/` | `ATG87.ASM` | 2025-11-27 | 11 | 103 … 110 (10) | **General version.** Continuous beeping, mute on pin 27 |
| `others/continuous-and-defined-beeps/` | `ATG87N.ASM` | 2025-11-29 | 12 | 201 … 211 (11) | **Newest.** Fixed number of beeps or continuous (`BUZTY`, `BEEPNO` = 6) |
| `others/` | `ATG87v.ASM` | 2023-02-28 | 9 | 8 | Voice version (27SF010 voice IC) |
| `sarji-6-beeps/panel-1/` | `ATG87N.ASM` | 2025-11-29 | 12 | 103 … 110 (10) | 6 beeps |
| `sarji-6-beeps/panel-2/` | `ATG87N.ASM` | 2025-12-01 | 18 | 201 … 214 (17) | 6 beeps |
| `apollo-clinic-sanjay/` | `ATG87.ASM` | 2024-10-04 | 25 | 01 … 17, 01T … 07T (24) | |
| `e-protech-system/` | `mnew.ASM` | 2026-01-07 | 20 | SPAF, GYM, POOL … (19) | Mute on **pin 28 (P2.7)**, not pin 27 |
| `felicia-enterprises/` | `ATG87.ASM` | 2023-02-17 | 9 | 201 … 208 (8) | |
| `felicia-enterprises/` | `ATG871.ASM` | 2025-02-14 | 22 | F1 … F6, 201 … 305 (21) | |
| `felicia-enterprises/` | `ATG87v.ASM` | 2023-02-28 | 9 | 8 | Voice version |
| `hoskote/wired/` | `P1H.ASM` | 2025-04-12 | 16 | B01 … B15 (15) | |
| `hoskote/rf/` | `P1S.ASM` | 2025-04-28 | – | – | **RF receiver display.** Different board and pin map |
| `marigold/` | `ATG87.ASM` | 2023-01-20 | 12 | 201 … 211 (11) | |
| `nirantara-computers/` | `ATG87.ASM` | 2023-01-06 | 17 | 11A … 16E (16) | |
| `people-tree-hospital/` | `ATG87.ASM` | 2023-02-20 | 15 | 110 … 123 (14) | |
| `sagar-hospital-jayanagar/` | `GenWard.ASM` | 2024-01-30 | 21 | 101 … 111B (20) | General ward |
| `sagar-hospital-ks-layout/` | `ATG87.ASM`, `Male.ASM`, `Female.ASM` | 2022-09-03 | 16 | 01 … 15 (15) | Three identical files |
| `st-johns-hospital/panels/` | 15 panel files | 2022–2025 | 9–26 | see each file | One file per ward panel. `3RP1.ASM` has no mute input |
| `st-johns-hospital/` | `NSLV.ASM` | 2021-01-05 | – | – | Bed calling unit (section 5) |

## 8. Building and programming

1. Edit the `.ASM` file for the site (section 6).
2. Assemble it with `X8051.EXE` and link it with `LINK51.EXE` to make the `.HEX` file. These tools are kept with the workshop copies, not in git.
3. Program the `.HEX` into the AT89S52 with the ISP programmer.

## 9. Notes and things to check

- **Some `.HEX` files are older than their `.ASM`.** For example `others/ATG87.HEX` is from 2023 but `others/ATG87.ASM` was edited in 2025. Rebuild from the `.ASM` before programming a board.
- **`sagar-hospital-jayanagar/ATG87.HEX`** has no matching `ATG87.ASM` in that folder.
- **DS1307 clock code.** The firmware reads a DS1307 real-time clock at start-up and periodically, on P2.6 (SDA) and P2.7 (SCL). P2.6 is also the mute input, and no DS1307 has been found on the board.
- **Time-set mode** on pins 1 and 2 (P1.0, P1.1) is in the code but switched off.
- **Port 0** (pins 33–39) is open-drain. Check that pull-ups are fitted for the 595 data, clock, latch and the 74HC138 lines.
- **Unit 24** is on pin 23 (P2.2). The code comment lists the direct pins as "7, 12, 13, 14, 15, 16, 17, 23, 24, 25"; the first one should read 8.
