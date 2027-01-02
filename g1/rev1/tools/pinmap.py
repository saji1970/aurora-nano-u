#!/usr/bin/env python3
"""Package and pin map of the Aurora G1 rev 1 chip. The one place to change it.

    python3 tools/pinmap.py          write docs/pins.csv, docs/img/pinmap.png and layout/padring.tcl, then check
    python3 tools/pinmap.py --check  only check, also that docs/pins.csv is up to date

Package: 256 balls, 16 x 16, 0.8 mm pitch, 13 x 13 mm (KiCad footprint
TFBGA-256_13x13mm_Layout16x16_P0.8mm). Seen from above: A1 is top left, columns
run right, rows run down. Coordinates in the CSV are from the package centre,
x right and y down, in mm, as in KiCad.
"""
import csv, io, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CSV, PNG = os.path.join(ROOT, "docs/pins.csv"), os.path.join(ROOT, "docs/img/pinmap.png")
RINGTCL = os.path.join(ROOT, "layout/padring.tcl")
ROWS, N, PITCH = "ABCDEFGHJKLMNPRT", 16, 0.8

RTL, PART, TODO = "in the design", "partly", "to build"

# name, direction (I, O, IO, OD = open drain), bank, connects to, port in aurora_g1r1_soc.sv, state, note
S = {}
def pin(name, d, bank, to, rtl="", state=TODO, note=""):
    assert name not in S, name
    S[name] = (d, bank, to, rtl, state, note)

# memory: one bus, both chips on it, one select each
for i in range(8): pin(f"MEM_DQ{i}", "IO", "VDDIO_MEM", f"RAM 1 and 2 DQ{i}", f"ram_dq_o[{i}] ram_dq_oe ram_dq_i[{i}]", RTL)
pin("MEM_RWDS", "IO", "VDDIO_MEM", "RAM 1 and 2 RWDS", "ram_rwds_o ram_rwds_oe ram_rwds_i", RTL)
pin("MEM_CK", "O", "VDDIO_MEM", "RAM 1 and 2 CK", "ram_ck", RTL)
pin("MEM_CK_N", "O", "VDDIO_MEM", "RAM 1 and 2 CK#", "ram_ck_n", RTL, "optional on the RAM side")
pin("MEM_CS0_N", "O", "VDDIO_MEM", "RAM 1 CS#", "ram_cs_n[0]", RTL)
pin("MEM_CS1_N", "O", "VDDIO_MEM", "RAM 2 CS#", "ram_cs_n[1]", RTL)
pin("MEM_RST_N", "O", "VDDIO_MEM", "RAM 1 and 2 RESET#", "ram_rst_n", RTL)
# built-in storage
pin("EMMC_CLK", "O", "VDDIO_EMMC", "eMMC CLK", "emmc_clk", RTL)
pin("EMMC_CMD", "IO", "VDDIO_EMMC", "eMMC CMD", "emmc_cmd_i emmc_cmd_o emmc_cmd_oe", RTL, "pull-up on the board")
for i in range(8): pin(f"EMMC_D{i}", "IO", "VDDIO_EMMC", f"eMMC DAT{i}", f"emmc_dat_i[{i}] emmc_dat_o[{i}] emmc_dat_oe", RTL, "pull-up on the board")
pin("EMMC_RST_N", "O", "VDDIO_EMMC", "eMMC RST_n", "emmc_rst_n", RTL)
# modem
U = "serial line logic in rtl/g1r1_uart_line.sv"
pin("MODEM_TX", "O", "VDDIO_MODEM", "modem MAIN_RXD", "modem_tx_valid modem_tx_data modem_tx_ready modem_divisor", RTL, U)
pin("MODEM_RX", "I", "VDDIO_MODEM", "modem MAIN_TXD", "modem_rx_valid modem_rx_data", RTL, U)
pin("MODEM_RTS_N", "O", "VDDIO_MODEM", "modem MAIN_RTS", "modem_rts_n", RTL, "driven by the UART itself")
pin("MODEM_CTS_N", "I", "VDDIO_MODEM", "modem MAIN_CTS", "modem_cts_n", RTL, "obeyed by the UART itself")
pin("MODEM_DTR_N", "O", "VDDIO_MODEM", "modem MAIN_DTR", "gpio_out[13]", RTL)
pin("MODEM_RI_N", "I", "VDDIO_MODEM", "modem MAIN_RI", "gpio_in[12]", RTL, "can give an interrupt")
pin("MODEM_STATUS", "I", "VDDIO_MODEM", "modem STATUS", "gpio_in[11]", RTL)
pin("MODEM_PWRKEY", "O", "VDDIO_MODEM", "transistor that pulls modem PWRKEY low", "gpio_out[14]", RTL, "high = key pressed; low at reset")
pin("MODEM_RESET", "O", "VDDIO_MODEM", "transistor that pulls modem RESET_N low", "gpio_out[15]", RTL, "high = reset; low at reset")
H = "3.3 V only; 90 ohm pair, 15 k pull-down each, common-mode choke as in the modem's guide"
pin("USB_DP", "IO", "VDD_USB", "modem USB_DP", "usb_dp_i usb_dp_o usb_dp_oe", RTL, H)
pin("USB_DM", "IO", "VDD_USB", "modem USB_DM", "usb_dm_i usb_dm_o usb_dm_oe", RTL, H)
# front: camera, projector, microphones
C = "passes two flip-flops in rtl/g1r1_chip.sv"
pin("CAM_PCLK", "I", "VDDIO_FRONT", "camera PCLK", "cam_pclk", RTL, C + "; at most a quarter of the chip clock, 12 MHz")
pin("CAM_VSYNC", "I", "VDDIO_FRONT", "camera VSYNC", "cam_vsync", RTL, C)
pin("CAM_HREF", "I", "VDDIO_FRONT", "camera HREF", "cam_href", RTL, C)
for i in range(8): pin(f"CAM_D{i}", "I", "VDDIO_FRONT", f"camera D{i} (the upper 8 of a 10-bit sensor)", f"cam_data[{i}]", RTL, C)
pin("CAM_XCLK", "O", "VDDIO_FRONT", "camera XCLK", "cam_xclk", RTL, "24 MHz, half the chip clock")
pin("CAM_RST_N", "O", "VDDIO_FRONT", "camera RESETB", "gpio_out[18]", RTL)
pin("CAM_PWR_EN", "O", "VDDIO_FRONT", "switch for the camera supply", "gpio_out[17]", RTL,
    "wire the privacy light to the switched supply, so software cannot run the camera with the light off; low at reset")
pin("CAM_SCL", "OD", "VDDIO_FRONT", "camera SIOC", "gpio_out[21] gpio_in[21]", RTL, "I2C in software (Linux i2c-gpio); pull-up on the board")
pin("CAM_SDA", "OD", "VDDIO_FRONT", "camera SIOD", "gpio_out[22] gpio_in[22]", RTL, "I2C in software (Linux i2c-gpio); pull-up on the board")
pin("DISP_SCK", "O", "VDDIO_FRONT", "projector QSPI clock", "disp_sck", RTL, "with a parallel display the pixel clock, 24 MHz")
pin("DISP_CS_N", "O", "VDDIO_FRONT", "projector QSPI select", "disp_cs_n", RTL, "with a parallel display DE")
for i in range(4): pin(f"DISP_D{i}", "IO", "VDDIO_FRONT", f"projector QSPI data {i}", f"disp_d_o[{i}] disp_d_oe[{i}] disp_d_i[{i}]", RTL, f"with a parallel display RGB565 bit {i}")
pin("DISP_D4", "O", "VDDIO_FRONT", "direction of DISP_D1 for a level shifter: high = chip to display", "disp_d_o[4] disp_d_oe[4]", RTL,
    "the boot ROM switches it on, so do not ground it; pull-down on the board; with a parallel display RGB565 bit 4")
for i in range(5, 18): pin(f"DISP_D{i}", "O", "VDDIO_FRONT", "parallel display only: " + (f"RGB565 bit {i}" if i < 16 else "HSYNC" if i == 16 else "VSYNC"),
    f"disp_d_o[{i}] disp_d_oe[{i}]", RTL, "switched off unless software uses a parallel display, so it may be left open or grounded")
pin("DISP_RST_N", "O", "VDDIO_FRONT", "projector reset", "gpio_out[19]", RTL)
pin("DISP_TE", "I", "VDDIO_FRONT", "projector frame sync, if it has one", "gpio_in[20]", RTL)
pin("MIC_CLK", "O", "VDDIO_FRONT", "both microphones, clock", "pdm_clk", RTL)
pin("MIC_DAT", "I", "VDDIO_FRONT", "both microphones, data", "pdm_dat", PART, "the design reads one microphone; the second shares the line on the other clock edge")
# everything else
pin("CLK48", "I", "VDDIO_SYS", "48 MHz oscillator, 500 ppm or better", "clk usb_clk", RTL, "one clock for chip and USB, so no PLL")
pin("RST_N", "I", "VDDIO_SYS", "reset from the power chip", "rst_n", RTL)
pin("POWER_OFF", "O", "VDDIO_SYS", "power chip, switch everything off", "poweroff", RTL)
for i in range(2): pin(f"BOOT{i}", "I", "VDDIO_SYS", "test point, pull-down", f"gpio_in[{i}]", RTL, "00 = start from built-in storage, 01 = SD card")
for i, b in enumerate(("POWER", "VOL_UP", "VOL_DOWN", "HOME", "BACK", "ENTER")):
    pin(f"KEY_{b}_N", "I", "VDDIO_SYS", "button to ground, pull-up", f"gpio_in[{i+2}]", RTL, "interrupt and 5.5 ms debounce in the chip")
pin("SD_SCK", "O", "VDDIO_SYS", "SD card pads for the first installation, CLK", "sd_sck", RTL)
pin("SD_MOSI", "O", "VDDIO_SYS", "SD CMD", "sd_mosi", RTL)
pin("SD_MISO", "I", "VDDIO_SYS", "SD DAT0", "sd_miso", RTL)
pin("SD_CS_N", "O", "VDDIO_SYS", "SD DAT3", "sd_cs_n", RTL)
pin("CON_TX", "O", "VDDIO_SYS", "test point, console", "uart_tx_valid uart_tx_data uart_tx_ready uart_divisor", RTL, U)
pin("CON_RX", "I", "VDDIO_SYS", "test point, console", "uart_rx_valid uart_rx_data", RTL, U)
for n, d in (("TCK", "I"), ("TMS", "I"), ("TDI", "I"), ("TDO", "O"), ("TRST_N", "I")):
    pin("JTAG_" + n, d, "VDDIO_SYS", "test point", f"jtag_{n.lower()}" + (" jtag_tdo_oe" if n == "TDO" else ""), RTL,
        {"TDO": "", "TMS": "needs a pull-up on the board", "TDI": "needs a pull-up on the board"}.get(n, "needs a pull-down on the board"))
pin("SPK_BCLK", "O", "VDDIO_SYS", "speaker amplifier BCLK", "i2s_bclk", RTL)
pin("SPK_LRCLK", "O", "VDDIO_SYS", "speaker amplifier LRCLK", "i2s_lrclk", RTL)
pin("SPK_DAT", "O", "VDDIO_SYS", "speaker amplifier DIN", "i2s_sdo", RTL)
pin("SPK_EN", "O", "VDDIO_SYS", "speaker amplifier SD_MODE", "gpio_out[16]", RTL)
pin("I2C_SCL", "OD", "VDDIO_SYS", "touchpad, gyro, power chip", "gpio_out[23] gpio_in[23]", RTL, "I2C in software (Linux i2c-gpio); pull-up on the board")
pin("I2C_SDA", "OD", "VDDIO_SYS", "touchpad, gyro, power chip", "gpio_out[24] gpio_in[24]", RTL, "I2C in software (Linux i2c-gpio); pull-up on the board")
SC = "fingerprint or iris scanner, "
pin("SPI_SCK", "O", "VDDIO_SYS", SC + "SPI clock", "spi_sck", RTL, "at most 24 MHz")
pin("SPI_MOSI", "O", "VDDIO_SYS", SC + "SPI data to it", "spi_mosi", RTL)
pin("SPI_MISO", "I", "VDDIO_SYS", SC + "SPI data from it", "spi_miso", RTL, "needs a pull-up on the board")
pin("SPI_CS_N", "O", "VDDIO_SYS", SC + "select", "spi_cs_n", RTL)
for n, b, t in (("TOUCH_INT", 8, "touchpad ready"), ("GYRO_INT", 9, "gyro INT1"), ("POWER_INT", 10, "power chip interrupt")):
    pin(n, "I", "VDDIO_SYS", t, f"gpio_in[{b}]", RTL, "can give an interrupt")
for i in range(25, 31):
    card = i in (26, 27)      # two links on the compute card say which chip it carries
    pin(f"GPIO{i}", "IO", "VDDIO_SYS", f"compute card ID link {i - 26}" if card else {28: SC + "interrupt", 29: SC + "reset"}.get(i, "spare"), f"gpio_out[{i}] gpio_in[{i}]", RTL,
        "input after reset; can give an interrupt" + ("; use as an input only" if card else ""))

# ports of the chip design that do not reach a ball, and why
INSIDE = {
    "mem_": "FPGA and fast simulation only (HYPERRAM=0)", "ram_phase": "FPGA and simulation only; delay cells on the chip",
    "scan_mode": "from the test block inside the chip", "reboot": "resets the chip inside", "gpio_oe": "direction of the GPIO pads", "sys_code": "simulation only",
}

# Ball order per side, two rows deep, outermost ball first. Each side faces the parts it serves on the
# glasses board: west the front flex, east the memory, storage and modem, south the arm flex and modem.
WEST = ("DISP_SCK DISP_CS_N DISP_D0 DISP_D1 DISP_D2 DISP_D3 DISP_RST_N DISP_TE MIC_CLK MIC_DAT CAM_PWR_EN CAM_RST_N "
        "CAM_SCL CAM_SDA CAM_XCLK - CAM_PCLK - CAM_VSYNC CAM_HREF CAM_D7 CAM_D6 CAM_D5 CAM_D4 CAM_D3 CAM_D2 CAM_D1 CAM_D0 SPI_SCK SPI_MISO SPI_CS_N SPI_MOSI").split()
EAST = ("MEM_RST_N MEM_CS0_N MEM_DQ0 MEM_DQ1 MEM_DQ2 MEM_DQ3 MEM_CK MEM_CK_N MEM_RWDS MEM_CS1_N MEM_DQ4 MEM_DQ5 MEM_DQ6 MEM_DQ7 "
        "EMMC_D0 EMMC_D1 EMMC_D2 EMMC_D3 EMMC_CLK - EMMC_CMD EMMC_RST_N EMMC_D4 EMMC_D5 EMMC_D6 EMMC_D7 "
        "MODEM_TX MODEM_RX MODEM_RTS_N MODEM_CTS_N MODEM_DTR_N MODEM_RI_N").split()
NORTH = ("KEY_POWER_N KEY_VOL_UP_N KEY_VOL_DOWN_N KEY_HOME_N KEY_BACK_N KEY_ENTER_N BOOT0 BOOT1 CON_TX CON_RX SD_SCK SD_MOSI "
         "SD_MISO SD_CS_N JTAG_TCK JTAG_TMS JTAG_TDI JTAG_TDO JTAG_TRST_N POWER_OFF RST_N - CLK48 -").split()
SOUTH = ("I2C_SCL I2C_SDA TOUCH_INT SPK_EN SPK_BCLK SPK_LRCLK SPK_DAT GYRO_INT POWER_INT GPIO25 GPIO26 GPIO27 GPIO28 GPIO29 GPIO30 - "
         "MODEM_STATUS MODEM_PWRKEY MODEM_RESET - USB_DP USB_DM - -").split()           # "-" is ground

# signals on balls of the third and fourth row, which else are ground
INNER = {"D5": "DISP_D4", "D4": "DISP_D5", "E3": "DISP_D6", "E4": "DISP_D7", "F4": "DISP_D8", "G4": "DISP_D9", "H4": "DISP_D10", "J3": "DISP_D11", "J4": "DISP_D12", "K4": "DISP_D13", "L4": "DISP_D14", "M4": "DISP_D15", "N4": "DISP_D16", "P4": "DISP_D17"}

SUPPLY = {
    "VDD": "core supply, 1.2 V on a 130 nm chip", "VSS": "ground",
    "VDDIO_MEM": "pads of the RAM bus", "VDDIO_EMMC": "pads of the eMMC", "VDDIO_MODEM": "pads of the modem's signals",
    "VDDIO_FRONT": "pads of camera, projector and microphones", "VDDIO_SYS": "pads of everything else", "VDD_USB": "USB pads, always 3.3 V",
}
FAST = re.compile(r"MEM_|EMMC_(CLK|CMD|D)|CAM_(PCLK|XCLK|D)|DISP_(SCK|D)|USB_|CLK48|SPK_BCLK|SPI_SCK")

def balls():
    """{(row, column) from 0: name}"""
    b = {}
    def put(cells, names):
        assert len(cells) == len(names), (len(cells), len(names))
        for c, n in zip(cells, names):
            assert c not in b; b[c] = "VSS" if n == "-" else n
    put([(r, c) for r in range(N) for c in (0, 1)], WEST)
    put([(r, c) for r in range(N) for c in (15, 14)], EAST)
    put([(r, c) for c in range(2, 14) for r in (0, 1)], NORTH)
    put([(r, c) for c in range(2, 14) for r in (15, 14)], SOUTH)
    for r in range(2, 14):
        for c in range(2, 14):
            ring3 = r in (2, 13) or c in (2, 13)
            if ring3 and (r + c) % 2:
                if c == 13 and r != 13: n = "VDDIO_MEM" if r < 7 else "VDDIO_EMMC"
                elif c == 2: n = "VDDIO_FRONT"
                elif r == 13: n = "VDD_USB" if c == 12 else "VDDIO_MODEM" if c >= 9 else "VDDIO_SYS"
                else: n = "VDDIO_SYS"
            else:
                n = "VDD" if 5 <= r <= 10 and 5 <= c <= 10 and (r + c) % 2 == 0 else "VSS"
            b[r, c] = INNER.get(f"{ROWS[r]}{c+1}", n)
    return b

def table(b):
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    w.writerow("ball x_mm y_mm name direction supply connects_to state rtl_port note".split())
    for (r, c), n in sorted(b.items()):
        xy = [f"{(c - 7.5) * PITCH:.1f}", f"{(r - 7.5) * PITCH:.1f}"]
        if n in SUPPLY: w.writerow([f"{ROWS[r]}{c+1}", *xy, n, "power", n, SUPPLY[n], "", "", ""])
        else:
            d, bank, to, rtl, state, note = S[n]
            w.writerow([f"{ROWS[r]}{c+1}", *xy, n, d, bank, to, state, rtl, note])
    return out.getvalue()

# The pads around the chip: parts of the ring with their own pad supply, per side, west and east from
# bottom to top, north and south from left to right. The order follows the balls, so the wires in the
# package do not cross, except that the modem's pads all sit at the south side.
RING = {"FRONT": "VDDIO_FRONT", "MEM": "VDDIO_MEM", "EMMC": "VDDIO_EMMC", "SYSN": "VDDIO_SYS", "SYSS": "VDDIO_SYS",
        "USB": "VDD_USB", "MODEM": "VDDIO_MODEM"}
def ring(pads, chip):
    """layout/padring.tcl: where every pad goes"""
    bank = lambda names, b: [n for n in names if n != "-" and S[n][1] == b]
    # the inner balls' pads next to the pads of the balls beside them
    front = list(WEST)
    for ball, n in sorted(INNER.items(), key=lambda x: ROWS.index(x[0][0]), reverse=True): front.insert(2 * ROWS.index(ball[0]) + 2, n)
    sides = {"WEST": [("FRONT", bank(front, "VDDIO_FRONT")[::-1])], "EAST": [("EMMC", bank(EAST, "VDDIO_EMMC")[::-1]), ("MEM", bank(EAST, "VDDIO_MEM")[::-1])],
             "NORTH": [("SYSN", bank(NORTH, "VDDIO_SYS"))],
             "SOUTH": [("SYSS", bank(WEST, "VDDIO_SYS") + bank(SOUTH, "VDDIO_SYS")), ("USB", bank(SOUTH, "VDD_USB")), ("MODEM", bank(SOUTH, "VDDIO_MODEM") + bank(EAST, "VDDIO_MODEM")[::-1])]}
    out = ["# Written by tools/pinmap.py. Pads per side, bottom to top or left to right; {part of the ring} {pads}"]
    for side, parts in sides.items():
        out.append(f"set ring_{side} {{")
        for part, names in parts:
            sig = [f"pad_{m}" for n in names for m in (n, n + "_B") if m in pads]
            sup = re.findall(rf"pwr_{part}_\w+", chip)
            # supply pads evenly between the signals, each supply next to its ground
            sup = sorted(set(sup), key=lambda p: (p[-1], ("IOVdd0", "IOVss0", "Vdd0", "Vss0").index(p.split("_")[2][:-1] + "0")))
            step, line = len(sig) / len(sup), []
            for i, p in enumerate(sup): line += sig[round(i * step):round((i + 1) * step)] + [p] if i % 2 else [p] + sig[round(i * step):round((i + 1) * step)]
            assert sorted(line) == sorted(sig + sup)
            out.append(f"    {part} {{{' '.join(line)}}}")
        out.append("}")
    out += ["# supply of each part's pads"] + [f"set ring_supply({k}) {v}" for k, v in RING.items()]
    return "\n".join(out) + "\n"

def soc_ports():
    """every port bit of the SoC, e.g. cam_data[3]"""
    src = re.sub(r"//.*", "", open(os.path.join(ROOT, "rtl/aurora_g1r1_soc.sv")).read())
    head = src[src.index("module aurora_g1r1_soc"):]; head = head[:head.index(");")]
    return {n: (int(m) + 1 if m else 1) for m, n in re.findall(r"(?:input|output)\s+wire\s+(?:\[(\d+):0\]\s+)?(\w+)", head)}

def check(b):
    err = []
    names = list(b.values())
    if len(b) != 256: err.append(f"{len(b)} balls instead of 256")
    for n in S:
        if names.count(n) != 1: err.append(f"{n} is on {names.count(n)} balls")
    for n in set(names) - set(S) - set(SUPPLY): err.append(f"{n} has no definition")
    for s in SUPPLY:
        if s not in names: err.append(f"no ball for {s}")
    # the chip with its pads: one pad per signal ball, by the same name; the RAM bus has two
    chip = open(os.path.join(ROOT, "rtl/g1r1_chip.sv")).read()
    pads = dict(reversed(m) for m in re.findall(r"sg13g2_IOPad(\w+)\s+pad_(\w+) \(", chip))
    for n, (d, *_) in S.items():
        kind = "".join(k for k in ("InOut", "TriOut", "Out", "In") if pads.get(n, "").startswith(k))[:5]
        if kind[:2] not in {"I": ("In",), "O": ("Ou", "Tr"), "IO": ("In",), "OD": ("In",)}[d] or (d != "I" and kind == "In"):
            err.append(f"{n}: pad {pads.get(n)} in g1r1_chip.sv does not fit direction {d}")
    for n in pads:
        if n not in S and n.removesuffix("_B") not in S: err.append(f"pad {n} in g1r1_chip.sv has no ball")
    for n in re.findall(r"pwr_(\w+)_IOVdd0", chip):
        if n not in RING: err.append(f"supply part {n} is not in the ring")
    if open(RINGTCL).read() != ring(pads, chip): err.append("layout/padring.tcl is out of date, run tools/pinmap.py")
    # against the design: every port is on a pin or listed as inside, and no port bit drives two pins
    ports, used = soc_ports(), {}
    for n, (d, _, _, rtl, state, _) in S.items():
        if (state == TODO) != (not rtl): err.append(f"{n}: state and port do not agree")
        for p in rtl.split():
            base, bit = re.fullmatch(r"(\w+)(?:\[(\d+)\])?", p).groups()
            if base not in ports: err.append(f"{n}: the design has no port {base}"); continue
            if bit and int(bit) >= ports[base]: err.append(f"{n}: {p} is out of range")
            if p in used and p not in ("emmc_dat_oe", "ram_dq_oe"): err.append(f"{p} is on {used[p]} and {n}")
            used[p] = n
    for p, width in ports.items():
        if p in ("gpio_in", "gpio_out") or any(p.startswith(i) for i in INSIDE): continue
        bits = {u for u in used if u.split("[")[0] == p}
        if not bits: err.append(f"port {p} is not on any pin")
        elif any("[" in u for u in bits) and len(bits) != width: err.append(f"port {p}: only {len(bits)} of {width} bits")
    # fast signals need ground close by; each pad supply must be next to its own signals
    for (r, c), n in b.items():
        if FAST.match(n) and not any(b.get((r + i, c + j)) == "VSS" for i in range(-2, 3) for j in range(-2, 3)):
            err.append(f"{n}: no ground within two balls")
        if n in S and not any(b.get((r + i, c + j)) == S[n][1] for i in range(-5, 6) for j in range(-5, 6)):
            err.append(f"{n}: no {S[n][1]} ball within five balls")
    return err

COLOUR = {"VSS": "#d9dbdf", "VDD": "#e34948", "VDDIO_MEM": "#4a3aa7", "VDDIO_EMMC": "#1baf7a", "VDDIO_MODEM": "#eb6834",
          "VDDIO_FRONT": "#2a78d6", "VDDIO_SYS": "#8a6d3b", "VDD_USB": "#c2307d"}
def picture(b):
    from PIL import Image, ImageDraw, ImageFont
    D, P, X, Y = "/usr/share/fonts/truetype/dejavu/DejaVuSans", 104, 120, 190
    f = lambda s, bold="": ImageFont.truetype(f"{D}{bold}.ttf", s)
    im = Image.new("RGB", (X + N * P + 60, Y + N * P + 230), "white"); d = ImageDraw.Draw(im)
    d.text((40, 30), "Aurora G1 rev 1: ball map, seen from above", "#1c1d20", f(38, "-Bold"))
    d.text((40, 88), "256 balls, 0.8 mm apart, 13 x 13 mm. Filled = supply, outlined = signal in that supply's colour.", "#55585f", f(24))
    for i in range(N):
        d.text((X + i * P + P // 2, Y - 22), str(i + 1), "#55585f", f(24), anchor="mm")
        d.text((X - 30, Y + i * P + P // 2), ROWS[i], "#55585f", f(24), anchor="mm")
    for (r, c), n in b.items():
        x, y = X + c * P + P // 2, Y + r * P + P // 2
        col = COLOUR[n if n in SUPPLY else S[n][1]]
        box = (x - 47, y - 47, x + 47, y + 47)
        if n in SUPPLY: d.ellipse(box, fill=col)
        else: d.ellipse(box, fill="white", outline=col, width=5)
        ink = "#1c1d20" if n not in SUPPLY or n == "VSS" else "white"
        text = n.replace("VDDIO_", "IO_").split("_", 1)
        for k, t in enumerate(text):
            s = 19
            while f(s, "-Bold").getlength(t) > 80: s -= 1
            d.text((x, y + (k - (len(text) - 1) / 2) * 21), t, ink, f(s, "-Bold"), anchor="mm")
    x, y = X, Y + N * P + 40
    for s in COLOUR:
        w = 60 + f(24).getlength(s) + 40
        if x + w > im.width - 40: x, y = X, y + 60
        d.ellipse((x, y, x + 34, y + 34), fill=COLOUR[s]); d.text((x + 46, y + 17), s, "#1c1d20", f(24), anchor="lm"); x += w
    im.save(PNG)

if __name__ == "__main__":
    b = balls(); text = table(b)
    if "--check" not in sys.argv:
        chip = open(os.path.join(ROOT, "rtl/g1r1_chip.sv")).read()
        open(RINGTCL, "w").write(ring(set(re.findall(r"\bpad_(\w+) \(", chip)), chip))
    err = check(b)
    if "--check" in sys.argv:
        if open(CSV).read() != text: err.append("docs/pins.csv is out of date, run tools/pinmap.py")
    else:
        open(CSV, "w").write(text); picture(b)
    for e in err: print("ERROR", e)
    count = lambda st: sum(v[4] == st for v in S.values())
    print(f"{len(S)} signals: {count(RTL)} {RTL}, {count(PART)} {PART}, {count(TODO)} {TODO}; "
          + ", ".join(f"{s} {list(b.values()).count(s)}" for s in SUPPLY))
    print("FAIL" if err else "PASS"); sys.exit(bool(err))
