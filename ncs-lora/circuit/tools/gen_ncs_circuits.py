#!/usr/bin/env python3
"""Circuit diagrams for the LoRa nurse call system (ncs-lora).

Usage:  pip install cairosvg pypdf
        python3 circuit/tools/gen_ncs_circuits.py circuit
Writes circuit/NCS_LoRa_Circuit_Diagram.pdf:
  page 1  battery calling unit  (firmware/calling_unit/CALLING_UNIT_BATTERY)
  page 2  booster               (firmware/booster/BOOSTER)
  page 3  gateway               (firmware/gateway/GATEWAY)
Every microcontroller pin is labelled with its ATmega328P DIP-28 pin number.
Pins come from the firmware: Ra-02 NSS D10 (pin 16), RST D9 (15), DIO0 D2 (4), SPI pins 17/18/19;
calling unit buttons D7/D8/D6/A2/A4, LEDs A0/A5; booster LEDs A0/A1; gateway LEDs A1/A5, serial to the Pi.
"""
import io, os, sys

NET = {"pwr": "#e53935", "p33": "#fb8c00", "gnd": "#111111", "gate": "#6a1b9a", "btn": "#ef6c00",
       "spi": "#1e5bff", "sig": "#455a64", "led": "#d50000", "hold": "#00897b", "bat": "#c62828",
       "p33": "#fb8c00", "ser": "#6a1b9a", "xtl": "#546e7a"}
CLS = {"mcu": ("#0d47a1", "#e3f2fd"), "lora": ("#1e5bff", "#e8eeff"), "pwr": ("#c62828", "#ffebee"),
       "uart": ("#6a1b9a", "#f3e5f5"), "reg": ("#455a64", "#eceff1")}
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
# ATmega328P (DIP-28) block: every pin is labelled with its chip pin number
# ======================================================================
def mcu(d, X, top, bot, W, left, right, title="ATmega328P (DIP-28)", sub="pin numbers = ATmega328P DIP-28"):
    """left/right: list of (y, chip_pin, port, label). Returns {label: (x_stub_end, y)}."""
    c, f = CLS["mcu"]
    d.a(f'<rect x="{X}" y="{top-26}" width="{W}" height="{bot-top+26}" rx="10" fill="{f}" stroke="{c}" stroke-width="3.5"/>')
    d.a(f'<path d="M{X+1.75},{top+6} V{top-16} Q{X+1.75},{top-24.25} {X+10},{top-24.25} H{X+W-10} '
        f'Q{X+W-1.75},{top-24.25} {X+W-1.75},{top-16} V{top+6} Z" fill="{c}"/>')
    d.t(X+W/2, top-5, title, 14, "middle", "bold", "#fff")
    d.t(X+W, bot+18, "U1", 12, "end", "bold", c); d.t(X, bot+18, sub, 11.5, c="#455a64", italic=True)
    P = {}
    for side, lst in (("L", left), ("R", right)):
        for y, pin, port, lab in lst:
            txt = f"{port} · {lab}" if port else lab
            if side == "L":
                d.a(f'<line x1="{X-30}" y1="{y}" x2="{X}" y2="{y}" stroke="#263238" stroke-width="3"/>')
                d.t(X-15, y-6, pin, 11, "middle", "bold", c); d.t(X+9, y+5, txt, 12.5, "start", "bold"); P[lab] = (X-30, y)
            else:
                d.a(f'<line x1="{X+W}" y1="{y}" x2="{X+W+30}" y2="{y}" stroke="#263238" stroke-width="3"/>')
                d.t(X+W+15, y-6, pin, 11, "middle", "bold", c); d.t(X+W-9, y+5, txt, 12.5, "end", "bold"); P[lab] = (X+W+30, y)
    return P


def support_right(d, P, vcc_label="VCC"):
    """RESET 10k pull-up, 8 MHz crystal + 2x22 pF, AREF 100 nF: on the right-hand stubs RESET / XTAL1 / XTAL2 / AREF."""
    x, y = P["RESET"]
    d.wire([(x, y), (x+50, y)], "sig"); d.dot(x+50, y, "sig")
    d.res_v(x+50, y-60, "R 10k", "pwr"); d.vcc(x+50, y-60, vcc_label)
    x1, y1 = P["XTAL1"]; x2, y2 = P["XTAL2"]; c = NET["xtl"]; xc = x1 + 60; xl = x1 + 130
    d.wire([(x1, y1), (xl, y1)], "xtl"); d.wire([(x2, y2), (xl, y2)], "xtl")
    d.dot(xc, y1, "xtl"); d.dot(xc, y2, "xtl")
    d.a(f'<line x1="{xc}" y1="{y1}" x2="{xc}" y2="{y1+12}" stroke="{c}" stroke-width="3"/>'
        f'<line x1="{xc-10}" y1="{y1+12}" x2="{xc+10}" y2="{y1+12}" stroke="{c}" stroke-width="3"/>'
        f'<rect x="{xc-8}" y="{y1+17}" width="16" height="14" fill="#fff" stroke="{c}" stroke-width="2.6"/>'
        f'<line x1="{xc-10}" y1="{y1+36}" x2="{xc+10}" y2="{y1+36}" stroke="{c}" stroke-width="3"/>'
        f'<line x1="{xc}" y1="{y1+36}" x2="{xc}" y2="{y2}" stroke="{c}" stroke-width="3"/>')
    d.t(xc-14, y1+30, "8 MHz", 11, "end", "bold")
    for yy in (y1, y2):
        d.a(f'<line x1="{xl}" y1="{yy-11}" x2="{xl}" y2="{yy+11}" stroke="{c}" stroke-width="3.4"/>'
            f'<line x1="{xl+8}" y1="{yy-11}" x2="{xl+8}" y2="{yy+11}" stroke="{c}" stroke-width="3.4"/>')
        d.wire([(xl+8, yy), (xl+24, yy)], "xtl"); d.gnd(xl+24, yy)
        d.t(xl+4, yy-16, "22pF", 10.5, "middle", "bold")
    x, y = P["AREF"]; d.wire([(x, y), (x+60, y)], "sig"); d.cap_v(x+60, y, "100nF", "sig"); d.gnd(x+60, y+28)


def ra02(d, P, RX, top, keys, power):
    """Ra-02 module; keys maps Ra-02 signal -> MCU label. power: (net, label) for its 3.3 V pin."""
    c, f = CLS["lora"]
    rows = [("NSS", "15"), ("SCK", "12"), ("MOSI", "14"), ("MISO", "13"), ("RST", "4"), ("DIO0", "5"),
            ("3.3V", "3"), ("GND", "2")]
    h = 50*len(rows) + 30
    d.a(f'<rect x="{RX}" y="{top-26}" width="210" height="{h}" rx="10" fill="{f}" stroke="{c}" stroke-width="3.5"/>')
    d.a(f'<rect x="{RX}" y="{top-26}" width="210" height="30" rx="10" fill="{c}"/><rect x="{RX}" y="{top-10}" width="210" height="14" fill="{c}"/>')
    d.t(RX+105, top-5, "Ra-02 LoRa (SX1278)", 13.5, "middle", "bold", "#fff")
    for i, (n, pin) in enumerate(rows):
        y = top + 30 + 50*i
        d.a(f'<line x1="{RX-30}" y1="{y}" x2="{RX}" y2="{y}" stroke="#263238" stroke-width="3"/>')
        d.t(RX+9, y+5, n, 12.5, "start", "bold"); d.t(RX-15, y-6, pin, 11, "middle", "bold", c)
        if n == "3.3V":
            d.wire([(RX-30, y), (RX-60, y)], power[0]); d.vcc(RX-60, y, power[1], power[0])
        elif n == "GND":
            d.wire([(RX-30, y), (RX-60, y)], "gnd"); d.gnd(RX-60, y)
        else:
            x0, y0 = P[keys[n]]
            if y0 == y: d.wire([(x0, y0), (RX-30, y)], "spi")
            else: d.wire([(x0, y0), (RX-55, y0), (RX-55, y), (RX-30, y)], "spi")
    d.t(RX+105, top+h-6, "Ra-02 pins: ANT 1 · GND 2/9/16 · DIO1–5 n.c.", 10.5, "middle", c="#455a64", italic=True)
    d.t(RX+105, top+h+10, "433 MHz antenna on before power · 3.3 V only", 10.5, "middle", c="#455a64", italic=True)


def leds(d, P, items):
    for key, lab in items:
        x, y = P[key]
        d.res_h(x, y, "330 Ω", "led"); d.wire([(x+60, y), (x+100, y), (x+100, y+8)], "led")
        d.led_v(x+100, y+8, lab); d.wire([(x+100, y+38), (x+100, y+42)], "gnd"); d.gnd(x+100, y+42)


SPI_KEYS = {"NSS": "NSS", "SCK": "SCK", "MOSI": "MOSI", "MISO": "MISO", "RST": "LoRa RST", "DIO0": "DIO0"}
SPI_RIGHT = [(200, "16", "PB2", "NSS"), (250, "19", "PB5", "SCK"), (300, "17", "PB3", "MOSI"), (350, "18", "PB4", "MISO"),
             (400, "15", "PB1", "LoRa RST"), (450, "4", "PD2", "DIO0")]


# ======================================================================
# Page 1: battery calling unit
# ======================================================================
BUTTONS = [("13", "PD7", "NURSE CALL", "NURSE 0x12"), ("14", "PB0", "EMERGENCY", "EMER 0x14"),
           ("25", "PC2", "CODE BLUE", "EXTRA2 0x16"), ("27", "PC4", "PANTRY", "EXTRA3 0x17"), ("12", "PD6", "CALL RESET", "RESET 0x13")]


def battery_unit():
    d = D(1950, 1460)
    d.frame("BATTERY CALLING UNIT — ATmega328P + Ra-02 + soft power switch",
            "firmware/calling_unit/CALLING_UNIT_BATTERY  ·  Nurse call · Emergency · Code blue · Pantry · Reset  ·  all MCU pins = ATmega328P DIP-28")
    RAIL = 170; MX = 1230
    battery(d, 110, RAIL, 300); d.gnd(110, 300)
    d.wire([(110, RAIL), (520, RAIL)], "bat"); d.t(160, RAIL-10, "BAT +", 12, weight="bold", c=NET["bat"])
    pmos(d, 520, RAIL)
    GX = 565
    d.dot(440, RAIL, "bat"); d.res_v(440, RAIL, "R1 100k", "bat")
    d.wire([(440, RAIL+60), (440, 260), (GX, 260)], "gate"); d.dot(GX, 260, "gate")
    VINY = 200
    d.wire([(610, RAIL), (MX-60, RAIL), (MX-60, VINY), (MX-30, VINY)], "pwr")
    d.t(900, RAIL-10, "switched +  (VCC only while ON)", 12, "middle", "bold", NET["pwr"])
    PITCH = 110; HOLDY = 330
    rowsY = [HOLDY + PITCH*(k+1) for k in range(len(BUTTONS))]
    left = [(VINY, "7·20", "", "VCC · AVCC"), (HOLDY, "5", "PD3", "POWER HOLD")] + \
           [(y, pin, port, name) for (pin, port, name, _), y in zip(BUTTONS, rowsY)] + [(rowsY[-1]+90, "8·22", "", "GND")]
    right = SPI_RIGHT + [(640, "23", "PC0", "STICKER LED"), (720, "28", "PC5", "SIGNAL LED"), (820, "1", "PC6", "RESET"),
                         (900, "9", "PB6", "XTAL1"), (950, "10", "PB7", "XTAL2"), (1010, "21", "", "AREF")]
    P = mcu(d, MX, 140, 1050, 270, left, right)
    x, y = P["GND"]; d.wire([(x, y), (x-30, y)], "gnd"); d.gnd(x-30, y)
    # hold
    bjt_r(d, 660, HOLDY, "Q2", "BC547")
    d.wire([(652, HOLDY-22), (652, HOLDY-40), (GX, HOLDY-40)], "gate"); d.dot(GX, HOLDY-40, "gate")
    d.gnd(652, HOLDY+22)
    d.wire([(682, HOLDY), (760, HOLDY)], "hold"); d.res_h(760, HOLDY, "R2 100k", "hold")
    d.wire([(820, HOLDY), P["POWER HOLD"]], "hold")
    d.t(1000, HOLDY-10, "HIGH = keep power on · LOW = switch off", 11.5, "middle", "bold", NET["hold"])
    # buttons
    d.wire([(GX, RAIL+46), (GX, rowsY[-1])], "gate"); d.t(GX-10, 400, "GATE", 12, "end", "bold", NET["gate"])
    NX = 760
    for k, ((pin, port, name, code), y) in enumerate(zip(BUTTONS, rowsY)):
        if k < len(BUTTONS)-1: d.dot(GX, y, "gate")
        d.wire([(GX, y), (620, y)], "gate"); diode_h(d, 620, y, f"D{2*k+1}", "1N4007", "right", "gate")
        d.wire([(680, y), (NX, y)], "btn"); d.dot(NX, y, "btn")
        d.switch_v(NX, y, ""); d.t(NX+26, y+20, f"SW{k+1}", 12, "start", "bold"); d.t(NX+26, y+36, name, 12.5, "start", "bold", NET["btn"])
        d.wire([(NX, y+40), (NX, y+44)], "gnd"); d.gnd(NX, y+44)
        d.wire([(NX, y), (880, y)], "btn"); diode_h(d, 880, y, f"D{2*k+2}", "1N4007", "left", "btn")
        d.wire([(940, y), P[name]], "btn"); d.t(1080, y-8, code, 11, "middle", "bold", "#455a64")
    ra02(d, P, 1650, 170, SPI_KEYS, ("pwr", "switched +"))
    leds(d, P, [("STICKER LED", "LED1 sticker"), ("SIGNAL LED", "LED2 signal")])
    support_right(d, P, "switched +")
    d.notes(60, 1100, 1120, [
        "OFF: R1 holds the gate at BAT+ → Q1 off → no current. PRESS: the button's gate diode pulls the gate low → Q1 on → board starts.",
        "The pin diode lets the pressed button read LOW on its own pin (INPUT_PULLUP). Firmware sets pin 5 (PD3) HIGH → Q2 holds Q1 on.",
        "After the ACK / last retry, pin 5 LOW → Q1 off. Diodes: 1N4007 as drawn, 1N4148 also fine.",
        "Not connected: 2 PD0, 3 PD1 (debug serial), 6 PD4, 11 PD5, 24 PC1, 26 PC3. Code blue = EXTRA2, pantry = EXTRA3 (rename on the Pi).",
        "Ra-02 is 3.3 V only (max 3.6 V): the switched + must be ≤ 3.6 V (LiFePO4 cell, or 3.3 V LDO after Q1 + battery divider for %).",
        "8 MHz crystal (or internal 8 MHz) because the chip runs at 3.3 V; build for an 8 MHz / 3.3 V ATmega328P.",
    ], title="HOW IT WORKS")
    d.legend(60, d.H-30, [("Battery +", "bat"), ("Switched +", "pwr"), ("GND", "gnd"), ("Gate", "gate"), ("Buttons", "btn"),
                          ("Power hold", "hold"), ("LoRa SPI", "spi"), ("LED", "led"), ("Crystal", "xtl")])
    return d.done()


# ======================================================================
# Pages 2 + 3: booster and gateway (mains powered, same core)
# ======================================================================
def regulator(d, x, y, vin_label):
    """AMS1117-3.3: IN at (x, y), OUT at (x+170, y). Returns OUT point."""
    c, f = CLS["reg"]
    d.tag(x-20, y, vin_label, "pwr", "left"); d.wire([(x-20, y), (x+40, y)], "pwr")
    d.dot(x, y, "pwr"); d.cap_v(x, y, "10µF", "pwr"); d.gnd(x, y+28)
    d.a(f'<rect x="{x+40}" y="{y-30}" width="90" height="70" rx="6" fill="{f}" stroke="{c}" stroke-width="3"/>')
    d.t(x+85, y-8, "AMS1117", 12, "middle", "bold"); d.t(x+85, y+8, "-3.3", 12, "middle", "bold")
    d.t(x+48, y+4, "IN", 9, "start", "bold", c); d.t(x+122, y+4, "OUT", 9, "end", "bold", c)
    d.t(x+85, y+34, "GND", 9, "middle", "bold", c); d.wire([(x+85, y+40), (x+85, y+50)], "gnd"); d.gnd(x+85, y+50)
    d.t(x+85, y-38, "U2", 12, "middle", "bold", c)
    d.wire([(x+130, y), (x+190, y)], "p33"); d.dot(x+170, y, "p33"); d.cap_v(x+170, y, "10µF", "p33"); d.gnd(x+170, y+28)
    return (x+190, y)


def fixed_unit(kind):
    gw = kind == "gateway"
    d = D(1950, 1250)
    if gw:
        d.frame("GATEWAY — ATmega328P + Ra-02 → USB serial → Raspberry Pi",
                "firmware/gateway/GATEWAY  ·  NODE_ID 0x01 · NET_ID per station · 9600 baud line per call: NURSE,18,65,87  ·  all MCU pins = ATmega328P DIP-28")
    else:
        d.frame("BOOSTER (REPEATER) — ATmega328P + Ra-02",
                "firmware/booster/BOOSTER  ·  BOOSTER_ID 0x02–0x0F unique per booster · repeats all stations  ·  all MCU pins = ATmega328P DIP-28")
    MX = 1000
    left = [(200, "7·20", "", "VCC · AVCC"), (300, "8·22", "", "GND"), (520, "2", "PD0", "RXD"), (580, "3", "PD1", "TXD")]
    led_rows = [(560, "24", "PC1", "EVENT LED"), (630, "28", "PC5", "SIGNAL LED")] if gw else \
               [(560, "23", "PC0", "RX LED"), (630, "24", "PC1", "TX LED")]
    right = SPI_RIGHT + led_rows + [(740, "1", "PC6", "RESET"), (840, "9", "PB6", "XTAL1"), (890, "10", "PB7", "XTAL2"),
                                    (960, "21", "", "AREF")]
    P = mcu(d, MX, 140, 1000, 270, left, right)
    # power: 5 V -> AMS1117 -> 3.3 V rail -> VCC
    out = regulator(d, 470, 200, "5 V from the Pi USB (USB-UART VCC)" if gw else "5 V DC adapter")
    d.wire([out, P["VCC · AVCC"]], "p33"); d.t(860, 190, "+3.3 V", 12, "middle", "bold", NET["p33"])
    x, y = P["GND"]; d.wire([(x, y), (x-40, y)], "gnd"); d.gnd(x-40, y)
    d.dot(900, 200, "p33"); d.wire([(900, 200), (900, 240)], "p33"); d.cap_v(900, 240, "100nF", "p33"); d.gnd(900, 268)
    # UART module / header
    c, f = CLS["uart"]
    UX, UY = 330, 440
    title = "USB-UART (CH340 / CP2102)" if gw else "J1 UART header (debug / upload)"
    rows = [("TXD", 520), ("RXD", 580), ("DTR", 640), ("VCC", 700), ("GND", 760)]
    d.a(f'<rect x="{UX}" y="{UY}" width="270" height="360" rx="10" fill="{f}" stroke="{c}" stroke-width="3.5"/>')
    d.a(f'<rect x="{UX}" y="{UY}" width="270" height="30" rx="10" fill="{c}"/><rect x="{UX}" y="{UY+16}" width="270" height="14" fill="{c}"/>')
    d.t(UX+135, UY+21, title, 13, "middle", "bold", "#fff")
    d.t(UX+135, UY+380, "3.3 V logic · 9600 baud", 11, "middle", c="#455a64", italic=True)
    for n, y in rows:
        d.a(f'<line x1="{UX+270}" y1="{y}" x2="{UX+300}" y2="{y}" stroke="#263238" stroke-width="3"/>')
        d.t(UX+261, y+5, n, 12.5, "end", "bold")
    d.wire([(UX+300, 520), P["RXD"]], "ser"); d.wire([(UX+300, 580), P["TXD"]], "ser")
    d.t(760, 512, "TXD → pin 2", 11, "middle", "bold", NET["ser"]); d.t(760, 572, "pin 3 → RXD", 11, "middle", "bold", NET["ser"])
    d.wire([(UX+300, 640), (UX+340, 640)], "ser"); d.tag(UX+340, 640, "DTR", "ser")
    if gw:
        d.wire([(UX+300, 700), (UX+330, 700)], "pwr"); d.tag(UX+330, 700, "+5 V → U2 IN", "pwr")
        d.t(UX+20, UY+60, "USB cable to the Raspberry Pi", 12, "start", "bold", c)
        d.t(UX+20, UY+80, "(the Pi reads /dev/ttyUSB0)", 11, "start", c="#455a64")
    else:
        d.wire([(UX+300, 700), (UX+330, 700)], "p33"); d.t(UX+336, 704, "+3.3 V (only when not on the adapter)", 10.5, "start", "bold", NET["p33"])
        d.t(UX+20, UY+60, "FTDI / CH340 3.3 V adapter", 12, "start", "bold", c)
        d.t(UX+20, UY+80, "for upload and the B<id> log lines", 11, "start", c="#455a64")
    d.wire([(UX+300, 760), (UX+330, 760)], "gnd"); d.gnd(UX+330, 760)
    # Ra-02, LEDs, chip support
    ra02(d, P, 1640, 170, SPI_KEYS, ("p33", "+3.3 V"))
    leds(d, P, [(r[3], r[3].replace(" LED", "").title() + " LED") for r in led_rows])
    support_right(d, P, "+3.3 V")
    x, y = P["RESET"]
    d.wire([(x+50, y), (x+50, y+30), (x+90, y+30)], "ser")
    c2 = NET["ser"]
    d.a(f'<line x1="{x+90}" y1="{y+19}" x2="{x+90}" y2="{y+41}" stroke="{c2}" stroke-width="3.4"/>'
        f'<line x1="{x+98}" y1="{y+19}" x2="{x+98}" y2="{y+41}" stroke="{c2}" stroke-width="3.4"/>')
    d.wire([(x+98, y+30), (x+120, y+30)], "ser"); d.tag(x+120, y+30, "DTR", "ser")
    d.t(x+94, y+14, "100nF", 10.5, "middle", "bold")
    if gw:
        lines = [
            "Each call arrives over LoRa → the gateway ACKs it and prints one line on pin 3 (TXD) → USB-UART → Pi (ncs-bridge).",
            "Pin 24 (PC1, A1) EVENT LED: on for 5 s after any call. Pin 28 (PC5, A5) SIGNAL LED: on while the radio transmits.",
            "Powered from the Pi's USB (5 V) → AMS1117-3.3 → ATmega328P + Ra-02 at 3.3 V (Ra-02 is 3.3 V only).",
            "DTR → 100 nF → pin 1 RESET resets the chip for upload. Set NET_ID per nurse station (0xBEEF / 0xBEF0 / 0xBEF1).",
            "Not connected: 5 PD3, 6 PD4, 11 PD5, 12 PD6, 13 PD7, 14 PB0, 23 PC0, 25 PC2, 27 PC4; 26 PC3 open (random seed).",
        ]
        leg = [("+5 V", "pwr"), ("+3.3 V", "p33"), ("GND", "gnd"), ("USB serial / DTR", "ser"), ("LoRa SPI", "spi"), ("LED", "led"), ("Crystal", "xtl")]
    else:
        lines = [
            "Listens all the time; repeats every call / ACK of every station in its own time slot (BOOSTER_ID). Up to 3 hops.",
            "Pin 23 (PC0, A0) RX LED blinks on each received frame, pin 24 (PC1, A1) TX LED on each repeat (120 ms).",
            "5 V adapter → AMS1117-3.3 → ATmega328P + Ra-02 at 3.3 V. J1 is only for upload and the debug log (9600).",
            "Set BOOSTER_ID 0x02..0x0F, unique in the hospital; boosters that hear each other: different (ID-2) % 4.",
            "Not connected: 5 PD3, 6 PD4, 11 PD5, 12 PD6, 13 PD7, 14 PB0, 25 PC2, 27 PC4, 28 PC5; 26 PC3 open (random seed).",
        ]
        leg = [("+5 V", "pwr"), ("+3.3 V", "p33"), ("GND", "gnd"), ("UART / DTR", "ser"), ("LoRa SPI", "spi"), ("LED", "led"), ("Crystal", "xtl")]
    d.notes(60, 960, 900, lines, title="HOW IT WORKS")
    d.legend(60, d.H-30, leg)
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
    write_pdf(os.path.join(out, "NCS_LoRa_Circuit_Diagram.pdf"),
              [battery_unit(), fixed_unit("booster"), fixed_unit("gateway")])
    print("ok")
