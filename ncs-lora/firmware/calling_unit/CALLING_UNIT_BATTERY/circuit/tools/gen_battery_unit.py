#!/usr/bin/env python3
"""Circuit diagram for the battery calling unit (CALLING_UNIT_BATTERY).

Usage:  pip install cairosvg pypdf
        python3 gen_battery_unit.py <output_dir>
Writes <output_dir>/CALLING_UNIT_BATTERY_Circuit_Diagram.pdf.

Soft power switch (from the hand-drawn one-button circuit), extended to every button:
  battery + -> SI2301 P-MOSFET source, drain -> Arduino VIN, 100k gate pull-up to battery +.
  Each button: gate --1N4007|>-- node --|<1N4007-- button input pin (INPUT_PULLUP); node --switch-- GND.
  Any press pulls the gate low (power on) and the pin reads LOW. D3 HIGH -> 100k -> BC547 holds the gate low.
Pins from the firmware (nurse.h, wireless.h): NURSE D7, EMER D8, RESET D6, EXTRA2 A2, EXTRA3 A4,
  sticker LED A0, signal LED A5, RA-02: NSS D10, RST D9, DIO0 D2, SPI D11/D12/D13.
"""
import io, os, sys

NET = {"pwr": "#e53935", "p33": "#fb8c00", "gnd": "#111111", "gate": "#6a1b9a", "btn": "#ef6c00",
       "spi": "#1e5bff", "sig": "#455a64", "led": "#d50000", "hold": "#00897b", "bat": "#c62828"}
CLS = {"mcu": ("#0d47a1", "#e3f2fd"), "lora": ("#1e5bff", "#e8eeff"), "pwr": ("#c62828", "#ffebee")}
FONT = "DejaVu Sans, Arial, sans-serif"


def esc(s): return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class D:
    def __init__(self, w, h):
        self.W, self.H, self.o = w, h, [f'<rect width="{w}" height="{h}" fill="#fff"/>']

    def a(self, s): self.o.append(s)

    def t(self, x, y, s, size=12, anchor="start", weight="normal", c="#263238", italic=False):
        it = ' font-style="italic"' if italic else ""
        self.a(f'<text x="{x}" y="{y}" font-size="{size}" text-anchor="{anchor}" font-weight="{weight}" fill="{c}"{it}>{esc(s)}</text>')

    def done(self):
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.W}" height="{self.H}" viewBox="0 0 {self.W} {self.H}" '
                f'font-family="{FONT}">\n' + "\n".join(self.o) + "\n</svg>\n")

    def frame(self, title, sub):
        self.a(f'<rect x="0" y="0" width="{self.W}" height="80" fill="#0d47a1"/>')
        self.t(self.W/2, 37, title, 24, "middle", "bold", "#fff")
        self.t(self.W/2, 63, sub, 13, "middle", c="#bbdefb")

    def wire(self, pts, net="sig", w=3.2):
        p = " ".join(f"{x},{y}" for x, y in pts)
        self.a(f'<polyline points="{p}" fill="none" stroke="{NET[net]}" stroke-width="{w}" stroke-linejoin="round" stroke-linecap="round"/>')

    def dot(self, x, y, net="sig"): self.a(f'<circle cx="{x}" cy="{y}" r="5" fill="{NET[net]}"/>')

    def nc(self, x, y):
        self.a(f'<path d="M{x-5},{y-5} L{x+5},{y+5} M{x-5},{y+5} L{x+5},{y-5}" stroke="#90a4ae" stroke-width="2.4"/>')

    def gnd(self, x, y):
        c = NET["gnd"]
        self.a(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y+10}" stroke="{c}" stroke-width="3.2"/>')
        for k, hw in enumerate((12, 8, 4)):
            self.a(f'<line x1="{x-hw}" y1="{y+10+k*6}" x2="{x+hw}" y2="{y+10+k*6}" stroke="{c}" stroke-width="3.2"/>')

    def vcc(self, x, y, label="+5V", net="pwr"):
        c = NET[net]
        self.a(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y-11}" stroke="{c}" stroke-width="3.2"/>'
               f'<line x1="{x-11}" y1="{y-11}" x2="{x+11}" y2="{y-11}" stroke="{c}" stroke-width="3.2"/>')
        self.t(x, y-17, label, 12, "middle", "bold", c)

    def tag(self, x, y, s, net, d="right"):
        c = NET[net]; w = 7.4*len(s) + 18
        if d == "right":
            pts = f"{x},{y} {x+9},{y-12} {x+w},{y-12} {x+w},{y+12} {x+9},{y+12}"; tx, ta = x+12, "start"
        else:
            pts = f"{x},{y} {x-9},{y-12} {x-w},{y-12} {x-w},{y+12} {x-9},{y+12}"; tx, ta = x-12, "end"
        self.a(f'<polygon points="{pts}" fill="{c}"/>')
        self.t(tx, y+5, s, 11.5, ta, "bold", "#fff")

    def module(self, x, y, w, ref, title, left, right, cls, pitch=40, sub=None, rows=None):
        """left/right: list of (num, name) or None. Pins every `pitch` from y+pitch. Returns {name: (x, y)}."""
        c, f = CLS[cls]
        n = rows or max(len(left), len(right)); h = (n+1)*pitch
        self.a(f'<rect x="{x}" y="{y-26}" width="{w}" height="{h+26}" rx="10" fill="{f}" stroke="{c}" stroke-width="3.5"/>')
        self.a(f'<path d="M{x+1.75},{y+6} V{y-16} Q{x+1.75},{y-24.25} {x+10},{y-24.25} H{x+w-10} '
               f'Q{x+w-1.75},{y-24.25} {x+w-1.75},{y-16} V{y+6} Z" fill="{c}"/>')
        self.t(x+w/2, y-5, title, 14, "middle", "bold", "#fff")
        self.t(x+w, y+h+18, ref, 12, "end", "bold", c)
        if sub: self.t(x, y+h+18, sub, 11.5, c="#455a64", italic=True)
        pins = {}
        for side, lst in (("L", left), ("R", right)):
            for i, p in enumerate(lst):
                if p is None: continue
                num, name = p; py = y + (i+1)*pitch
                if side == "L":
                    self.a(f'<line x1="{x-30}" y1="{py}" x2="{x}" y2="{py}" stroke="#263238" stroke-width="3"/>')
                    if num: self.t(x-15, py-6, num, 10, "middle", "bold", c)
                    self.t(x+9, py+5, name, 12.5, "start", "bold"); pins[name] = (x-30, py)
                else:
                    self.a(f'<line x1="{x+w}" y1="{py}" x2="{x+w+30}" y2="{py}" stroke="#263238" stroke-width="3"/>')
                    if num: self.t(x+w+15, py-6, num, 10, "middle", "bold", c)
                    self.t(x+w-9, py+5, name, 12.5, "end", "bold"); pins[name] = (x+w+30, py)
        return pins

    def res_h(self, x, y, label, net="sig"):      # x..x+60
        c = NET[net]
        self.a(f'<line x1="{x}" y1="{y}" x2="{x+60}" y2="{y}" stroke="{c}" stroke-width="3.2"/>')
        self.a(f'<rect x="{x+12}" y="{y-8}" width="36" height="16" rx="2" fill="#fff" stroke="{c}" stroke-width="3"/>')
        self.t(x+30, y-13, label, 11.5, "middle", "bold")

    def res_v(self, x, y, label, net="sig"):      # y..y+60
        c = NET[net]
        self.a(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y+60}" stroke="{c}" stroke-width="3.2"/>')
        self.a(f'<rect x="{x-8}" y="{y+12}" width="16" height="36" rx="2" fill="#fff" stroke="{c}" stroke-width="3"/>')
        self.t(x+14, y+35, label, 11.5, "start", "bold")

    def cap_v(self, x, y, label, net="sig"):      # plates around y+14; y..y+28
        c = NET[net]
        self.a(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y+10}" stroke="{c}" stroke-width="3"/>'
               f'<line x1="{x-11}" y1="{y+10}" x2="{x+11}" y2="{y+10}" stroke="{c}" stroke-width="3.4"/>'
               f'<line x1="{x-11}" y1="{y+18}" x2="{x+11}" y2="{y+18}" stroke="{c}" stroke-width="3.4"/>'
               f'<line x1="{x}" y1="{y+18}" x2="{x}" y2="{y+28}" stroke="{c}" stroke-width="3"/>')
        self.t(x+15, y+19, label, 11, "start", "bold")

    def led_v(self, x, y, label):                  # anode top at y, cathode bottom at y+30
        c = NET["led"]
        self.a(f'<polygon points="{x-10},{y+6} {x+10},{y+6} {x},{y+24}" fill="{c}"/>'
               f'<line x1="{x-10}" y1="{y+24}" x2="{x+10}" y2="{y+24}" stroke="{c}" stroke-width="3.2"/>'
               f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y+6}" stroke="{c}" stroke-width="3"/>'
               f'<line x1="{x}" y1="{y+24}" x2="{x}" y2="{y+30}" stroke="{c}" stroke-width="3"/>'
               f'<path d="M{x+13},{y+10} l8,-7 M{x+13},{y+18} l8,-7" stroke="{c}" stroke-width="2"/>')
        self.t(x+26, y+20, label, 11.5, "start", "bold", c)

    def switch_v(self, x, y, label):               # contacts at y and y+40
        c = "#263238"
        self.a(f'<circle cx="{x}" cy="{y+6}" r="4" fill="#fff" stroke="{c}" stroke-width="2.4"/>'
               f'<circle cx="{x}" cy="{y+34}" r="4" fill="#fff" stroke="{c}" stroke-width="2.4"/>'
               f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y+2}" stroke="{c}" stroke-width="3"/>'
               f'<line x1="{x}" y1="{y+38}" x2="{x}" y2="{y+40}" stroke="{c}" stroke-width="3"/>'
               f'<line x1="{x+2}" y1="{y+10}" x2="{x+18}" y2="{y+32}" stroke="{c}" stroke-width="3"/>')
        self.t(x+24, y+24, label, 11.5, "start", "bold")

    def crystal_v(self, x, y, label):              # y..y+40
        c = NET["xtl"]
        self.a(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y+10}" stroke="{c}" stroke-width="3"/>'
               f'<line x1="{x-10}" y1="{y+10}" x2="{x+10}" y2="{y+10}" stroke="{c}" stroke-width="3"/>'
               f'<rect x="{x-8}" y="{y+14}" width="16" height="12" fill="#fff" stroke="{c}" stroke-width="2.6"/>'
               f'<line x1="{x-10}" y1="{y+30}" x2="{x+10}" y2="{y+30}" stroke="{c}" stroke-width="3"/>'
               f'<line x1="{x}" y1="{y+30}" x2="{x}" y2="{y+40}" stroke="{c}" stroke-width="3"/>')
        self.t(x-16, y+24, label, 11.5, "end", "bold")

    def notes(self, x, y, w, lines, title="NOTES"):
        h = 40 + len(lines)*20
        self.a(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="#fafafa" stroke="#37474f" stroke-width="2.5"/>')
        self.t(x+16, y+24, title, 13, weight="bold", c="#37474f")
        for k, s in enumerate(lines): self.t(x+16, y+48 + k*20, s, 12.5)

    def legend(self, x, y, items):
        for n, k in items:
            self.a(f'<line x1="{x}" y1="{y}" x2="{x+26}" y2="{y}" stroke="{NET[k]}" stroke-width="5"/>')
            self.t(x+32, y+5, n, 12, "start", "bold"); x += 32 + 7.2*len(n) + 24


# ---------------- extra symbols ----------------
def diode_h(d, x, y, ref, val, cathode="right", net="sig"):
    """Horizontal diode x..x+60. cathode='right' -> conducts left->right."""
    c = NET[net]; k = "#263238"
    d.wire([(x, y), (x+60, y)], net)
    if cathode == "right":
        d.a(f'<polygon points="{x+20},{y-10} {x+20},{y+10} {x+38},{y}" fill="#fff" stroke="{k}" stroke-width="2.6"/>'
            f'<line x1="{x+38}" y1="{y-10}" x2="{x+38}" y2="{y+10}" stroke="{k}" stroke-width="3.2"/>')
    else:
        d.a(f'<polygon points="{x+40},{y-10} {x+40},{y+10} {x+22},{y}" fill="#fff" stroke="{k}" stroke-width="2.6"/>'
            f'<line x1="{x+22}" y1="{y-10}" x2="{x+22}" y2="{y+10}" stroke="{k}" stroke-width="3.2"/>')
    d.t(x+30, y-15, f"{ref} {val}", 11, "middle", "bold")


def bjt_r(d, cx, cy, ref, val):
    """NPN, base on the RIGHT; collector lead ends (cx-8, cy-22), emitter (cx-8, cy+22)."""
    k = "#263238"
    d.a(f'<circle cx="{cx}" cy="{cy}" r="17" fill="#fff" stroke="{k}" stroke-width="2.6"/>'
        f'<line x1="{cx+6}" y1="{cy-11}" x2="{cx+6}" y2="{cy+11}" stroke="{k}" stroke-width="3.6"/>'
        f'<line x1="{cx+6}" y1="{cy}" x2="{cx+22}" y2="{cy}" stroke="{k}" stroke-width="2.6"/>'
        f'<polyline points="{cx+6},{cy-5} {cx-8},{cy-14} {cx-8},{cy-22}" fill="none" stroke="{k}" stroke-width="2.6"/>'
        f'<polyline points="{cx+6},{cy+5} {cx-8},{cy+14} {cx-8},{cy+22}" fill="none" stroke="{k}" stroke-width="2.6"/>'
        f'<polygon points="{cx-8},{cy+14} {cx+1},{cy+13} {cx-3},{cy+7}" fill="{k}"/>')
    d.t(cx-26, cy-1, ref, 12, "end", "bold"); d.t(cx-26, cy+13, val, 11, "end", c="#455a64")


def pmos(d, x, y):
    """P-MOSFET, source at (x, y), drain at (x+90, y), gate at (x+45, y+46)."""
    k = "#263238"
    d.wire([(x, y), (x+18, y), (x+18, y+14)], "pwr"); d.wire([(x+90, y), (x+72, y), (x+72, y+14)], "pwr")
    for xx in (x+16, x+38, x+60):
        d.a(f'<line x1="{xx}" y1="{y+14}" x2="{xx+14}" y2="{y+14}" stroke="{k}" stroke-width="3.4"/>')
    d.a(f'<line x1="{x+45}" y1="{y+14}" x2="{x+45}" y2="{y}" stroke="{k}" stroke-width="2.4"/>'
        f'<polygon points="{x+45},{y+1} {x+40},{y+10} {x+50},{y+10}" fill="{k}"/>'
        f'<line x1="{x+45}" y1="{y}" x2="{x+18}" y2="{y}" stroke="{k}" stroke-width="2.4"/>'
        f'<line x1="{x+14}" y1="{y+24}" x2="{x+76}" y2="{y+24}" stroke="{k}" stroke-width="3.4"/>')
    d.wire([(x+45, y+24), (x+45, y+46)], "gate")
    d.t(x+4, y-10, "S", 11, "middle", "bold", "#c62828"); d.t(x+86, y-10, "D", 11, "middle", "bold", "#c62828")
    d.t(x+55, y+42, "G", 11, "start", "bold", NET["gate"])
    d.t(x+45, y-30, "Q1  SI2301", 13, "middle", "bold")
    d.t(x+45, y-16, "P-MOSFET · SOT-23", 10.5, "middle", c="#455a64")


def battery(d, x, y1, y2):
    c = NET["bat"]; m = (y1+y2)/2
    d.wire([(x, y1), (x, m-12)], "bat"); d.wire([(x, m+12), (x, y2)], "gnd")
    d.a(f'<line x1="{x-18}" y1="{m-12}" x2="{x+18}" y2="{m-12}" stroke="{c}" stroke-width="3.4"/>'
        f'<line x1="{x-10}" y1="{m-4}" x2="{x+10}" y2="{m-4}" stroke="{c}" stroke-width="5"/>'
        f'<line x1="{x-18}" y1="{m+4}" x2="{x+18}" y2="{m+4}" stroke="{c}" stroke-width="3.4"/>'
        f'<line x1="{x-10}" y1="{m+12}" x2="{x+10}" y2="{m+12}" stroke="{c}" stroke-width="5"/>')
    d.t(x-26, m-6, "+", 16, "end", "bold", c)
    d.t(x+28, m-4, "BT1  battery", 13, "start", "bold")
    d.t(x+28, m+12, "3.2–4.5 V (firmware %)", 11, "start", c="#455a64")


# ======================================================================
BUTTONS = [("D7", "NURSE CALL", "NURSE 0x12"), ("D8", "EMERGENCY", "EMER 0x14"),
           ("A2", "CODE BLUE", "EXTRA2 0x16"), ("A4", "PANTRY", "EXTRA3 0x17"), ("D6", "RESET", "RESET 0x13")]


DIP = {"VCC · AVCC": "7·20", "D3 · POWER HOLD": "5", "D7 · NURSE CALL": "13", "D8 · EMERGENCY": "14", "A2 · CODE BLUE": "25",
       "A4 · PANTRY": "27", "D6 · RESET": "12", "GND": "8·22", "D10 · NSS": "16", "D13 · SCK": "19", "D11 · MOSI": "17",
       "D12 · MISO": "18", "D9 · RST": "15", "D2 · DIO0": "4", "3V3": "", "GND ": "", "A0 · STICKER LED": "23",
       "A5 · SIGNAL LED": "28"}
RA02 = {"NSS": "15", "SCK": "12", "MOSI": "14", "MISO": "13", "RST": "4", "DIO0": "5", "3.3V": "3", "GND": "2"}


def wiring():
    d = D(1900, 1330)
    d.frame("LoRa NURSE CALL — BATTERY CALLING UNIT: CIRCUIT DIAGRAM",
            "CALLING_UNIT_BATTERY  ·  soft power switch (SI2301 + BC547 hold)  ·  Nurse call · Emergency · Code blue · Pantry · Reset")
    RAIL = 170; MX = 1230                       # battery + rail, MCU left edge
    # ---------------- battery + rail ----------------
    battery(d, 110, RAIL, 300); d.gnd(110, 300)
    d.wire([(110, RAIL), (520, RAIL)], "bat"); d.t(160, RAIL-10, "BAT +", 12, weight="bold", c=NET["bat"])
    # ---------------- Q1 soft switch ----------------
    pmos(d, 520, RAIL)
    GX = 565                                    # gate net x
    # R1 100k gate pull-up: rail -> gate net
    d.dot(440, RAIL, "bat"); d.res_v(440, RAIL, "R1 100k", "bat")
    d.wire([(440, RAIL+60), (440, 260), (GX, 260)], "gate"); d.dot(GX, 260, "gate")
    # drain -> VIN
    VINY = 200
    d.wire([(610, RAIL), (MX-60, RAIL), (MX-60, VINY), (MX-30, VINY)], "pwr")
    d.t(900, RAIL-10, "switched + → VCC (only while ON)", 12, "middle", "bold", NET["pwr"])

    # ---------------- MCU ----------------
    ROWS0 = 330; PITCH = 110
    rowsY = [ROWS0 + PITCH*(k+1) for k in range(len(BUTTONS))]       # button rows
    HOLDY = ROWS0
    left = [(VINY, "VCC · AVCC"), (HOLDY, "D3 · POWER HOLD")] + [(y, f"{p} · {n}") for (p, n, _), y in zip(BUTTONS, rowsY)] \
           + [(rowsY[-1] + 90, "GND")]
    right = [(200, "D10 · NSS"), (250, "D13 · SCK"), (300, "D11 · MOSI"), (350, "D12 · MISO"), (400, "D9 · RST"),
             (450, "D2 · DIO0"), (700, "A0 · STICKER LED"), (840, "A5 · SIGNAL LED")]
    MW = 270; top = 140; bot = rowsY[-1] + 130
    c, f = CLS["mcu"]
    d.a(f'<rect x="{MX}" y="{top-26}" width="{MW}" height="{bot-top+26}" rx="10" fill="{f}" stroke="{c}" stroke-width="3.5"/>')
    d.a(f'<path d="M{MX+1.75},{top+6} V{top-16} Q{MX+1.75},{top-24.25} {MX+10},{top-24.25} H{MX+MW-10} '
        f'Q{MX+MW-1.75},{top-24.25} {MX+MW-1.75},{top-16} V{top+6} Z" fill="{c}"/>')
    d.t(MX+MW/2, top-5, "ATmega328P (DIP-28)", 14, "middle", "bold", "#fff")
    d.t(MX+MW, bot+18, "U1", 12, "end", "bold", c)
    d.t(MX, bot+18, "blue numbers = DIP-28 chip pins", 11.5, c="#455a64", italic=True)
    P = {}
    for y, n in left:
        d.a(f'<line x1="{MX-30}" y1="{y}" x2="{MX}" y2="{y}" stroke="#263238" stroke-width="3"/>')
        d.t(MX-15, y-6, DIP[n], 10, "middle", "bold", c)
        d.t(MX+9, y+5, n, 12.5, "start", "bold"); P[n] = (MX-30, y)
    for y, n in right:
        d.a(f'<line x1="{MX+MW}" y1="{y}" x2="{MX+MW+30}" y2="{y}" stroke="#263238" stroke-width="3"/>')
        d.t(MX+MW+15, y-6, DIP[n], 10, "middle", "bold", c)
        d.t(MX+MW-9, y+5, n, 12.5, "end", "bold"); P[n] = (MX+MW+30, y)
    x, y = P["GND"]; d.wire([(x, y), (x-30, y)], "gnd"); d.gnd(x-30, y)

    # ---------------- Q2 hold transistor ----------------
    bjt_r(d, 660, HOLDY, "Q2", "BC547")
    d.wire([(652, HOLDY-22), (652, HOLDY-40), (GX, HOLDY-40)], "gate"); d.dot(GX, HOLDY-40, "gate")
    d.gnd(652, HOLDY+22)
    d.wire([(682, HOLDY), (760, HOLDY)], "hold"); d.res_h(760, HOLDY, "R2 100k", "hold")
    d.wire([(820, HOLDY), P["D3 · POWER HOLD"]], "hold")
    d.t(1000, HOLDY-10, "HIGH = keep power on · LOW = switch off", 11.5, "middle", "bold", NET["hold"])

    # ---------------- gate bus + buttons ----------------
    d.wire([(GX, RAIL+46), (GX, rowsY[-1])], "gate")
    d.t(GX-10, 400, "GATE", 12, "end", "bold", NET["gate"])
    NX = 760                                    # button node x
    for k, ((pin, name, code), y) in enumerate(zip(BUTTONS, rowsY)):
        d.dot(GX, y, "gate") if k < len(BUTTONS)-1 else None
        d.wire([(GX, y), (620, y)], "gate")
        diode_h(d, 620, y, f"D{2*k+1}", "1N4007", "right", "gate")       # gate -> node
        d.wire([(680, y), (NX, y)], "btn"); d.dot(NX, y, "btn")
        d.switch_v(NX, y, "")
        d.t(NX+26, y+20, f"SW{k+1}", 12, "start", "bold")
        d.t(NX+26, y+36, name, 12.5, "start", "bold", NET["btn"])
        d.wire([(NX, y+40), (NX, y+44)], "gnd"); d.gnd(NX, y+44)
        d.wire([(NX, y), (880, y)], "btn")
        diode_h(d, 880, y, f"D{2*k+2}", "1N4007", "left", "btn")         # pin -> node
        d.wire([(940, y), P[f"{pin} · {name}"]], "btn")
        d.t(1080, y-8, code, 11, "middle", "bold", "#455a64")

    # ---------------- RA-02 ----------------
    RX = 1600
    c, f = CLS["lora"]
    d.a(f'<rect x="{RX}" y="{174}" width="200" height="{410}" rx="10" fill="{f}" stroke="{c}" stroke-width="3.5"/>')
    d.a(f'<rect x="{RX}" y="174" width="200" height="30" rx="10" fill="{c}"/><rect x="{RX}" y="190" width="200" height="14" fill="{c}"/>')
    d.t(RX+100, 195, "RA-02 LoRa (SX1278)", 13.5, "middle", "bold", "#fff")
    for y, n, mcu in ((250, "SCK", "D13 · SCK"), (300, "MOSI", "D11 · MOSI"), (350, "MISO", "D12 · MISO"),
                      (400, "RST", "D9 · RST"), (450, "DIO0", "D2 · DIO0"), (500, "3.3V", "3V3"), (550, "GND", "GND ")):
        d.a(f'<line x1="{RX-30}" y1="{y}" x2="{RX}" y2="{y}" stroke="#263238" stroke-width="3"/>')
        d.t(RX+9, y+5, n, 12.5, "start", "bold"); d.t(RX-15, y-6, RA02[n], 10, "middle", "bold", CLS["lora"][0])
        if n == "3.3V":
            d.wire([(RX-30, y), (RX-60, y)], "pwr"); d.vcc(RX-60, y, "switched +")
        elif n == "GND":
            d.wire([(RX-30, y), (RX-60, y)], "gnd"); d.gnd(RX-60, y)
        else:
            d.wire([P[mcu], (RX-30, y)], "spi")
    # NSS is on the top row of the MCU (y=200): enter the module from the left at y=220
    d.a(f'<line x1="{RX-30}" y1="220" x2="{RX}" y2="220" stroke="#263238" stroke-width="3"/>')
    d.t(RX+9, 225, "NSS", 12.5, "start", "bold"); d.t(RX-15, 214, RA02["NSS"], 10, "middle", "bold", CLS["lora"][0])
    x, y = P["D10 · NSS"]; d.wire([(x, y), (RX-50, y), (RX-50, 220), (RX-30, 220)], "spi")
    d.t(RX+100, 600, "blue numbers = Ra-02 module pins", 10.5, "middle", c="#455a64", italic=True)
    d.t(RX+100, 616, "ANT pin 1 · GND 2/9/16 · fit antenna first", 10.5, "middle", c="#455a64", italic=True)
    # ---------------- LEDs ----------------
    for name, lab in (("A0 · STICKER LED", "LED1 sticker (call sent)"), ("A5 · SIGNAL LED", "LED2 signal (radio TX)")):
        x, y = P[name]
        d.res_h(x, y, "330 Ω", "led"); d.wire([(x+60, y), (x+100, y), (x+100, y+8)], "led")
        d.led_v(x+100, y+8, lab); d.wire([(x+100, y+38), (x+100, y+42)], "gnd"); d.gnd(x+100, y+42)

    d.notes(60, 1000, 1080, [
        "OFF: no button pressed → R1 holds the gate at BAT+ → Q1 off → the board takes no current.",
        "PRESS: the button pulls its node to GND → gate diode (D1/D3/D5/D7/D9) pulls the gate low → Q1 on → board powers up.",
        "The same press reads LOW on the button's pin through its pin diode (D2/D4/D6/D8/D10, pin INPUT_PULLUP).",
        "The diodes keep the buttons apart: each pin sees only its own button, but every button can turn the power on.",
        "HOLD: firmware sets D3 HIGH at start-up → R2 → Q2 on → gate stays low after the button is released.",
        "OFF again: after the ACK (or the last retry) firmware sets D3 LOW → Q2 off → R1 pulls the gate up → Q1 off.",
        "1N4148 can replace 1N4007 (lower drop). Code blue uses EXTRA2 and pantry EXTRA3: set their names in the Pi Settings.",
        "Bare chip: VCC 7 + AVCC 20 to switched +, GND 8 + 22, 10k RESET (pin 1) to VCC, 100 nF at VCC, 8 MHz crystal on 9/10.",
        "Ra-02 is 3.3 V only (max 3.6 V): keep the switched + at 3.3 V (e.g. LiFePO4 cell, or a 3.3 V LDO after Q1;",
        "with an LDO the battery % needs a divider on a spare ADC pin, because readVCC() then always reads 3.3 V).",
    ], title="HOW IT WORKS")
    d.legend(60, d.H-30, [("Battery +", "bat"), ("Switched + (VCC)", "pwr"), ("GND", "gnd"),
                          ("Gate", "gate"), ("Buttons", "btn"), ("Power hold D3", "hold"), ("LoRa SPI", "spi"), ("LED", "led")])
    return d.done()


def write_pdf(path, svgs):
    import cairosvg
    from pypdf import PdfWriter, PdfReader
    w = PdfWriter()
    for svg in svgs:
        for pg in PdfReader(io.BytesIO(cairosvg.svg2pdf(bytestring=svg.encode("utf-8")))).pages:
            w.add_page(pg)
    with open(path, "wb") as f:
        w.write(f)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    write_pdf(os.path.join(out, "CALLING_UNIT_BATTERY_Circuit_Diagram.pdf"), [wiring()])
    print("ok")
