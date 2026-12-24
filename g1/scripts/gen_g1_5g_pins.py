#!/usr/bin/env python3
"""Draft external signal list of the Aurora G1-5G package (bottom balls plus the PoP memory lands)."""
import csv
import os

# group, signal, count, direction, level, connects to
S = [
    ("5G radio", "RF_RXD_P/N[1:0]", 4, "in", "serial, JESD204C class", "5G RF transceiver, receive samples (2 lanes)"),
    ("5G radio", "RF_TXD_P/N[0]", 2, "out", "serial, JESD204C class", "5G RF transceiver, transmit samples"),
    ("5G radio", "RF_REFCLK_P/N", 2, "in", "LVDS", "reference clock from the transceiver"),
    ("5G radio", "RF_SYSREF_P/N, RF_SYNC_N", 3, "in/out", "LVDS / 1.2 V", "sample timing"),
    ("5G radio", "RF_SPI (CLK, CS, MOSI, MISO)", 4, "in/out", "1.2 V", "transceiver control"),
    ("5G radio", "RFFE0/1 (SCLK, SDATA)", 4, "in/out", "1.2 V", "power amplifiers, switches, antenna tuners"),
    ("5G radio", "RF_GPO[7:0]", 8, "out", "1.2 V", "transmit/receive switching, amplifier enables"),
    ("5G radio", "RF_RESET_N, RF_IRQ", 2, "in/out", "1.2 V", "transceiver"),
    ("5G radio", "SIM0 (CLK, DATA, RST)", 3, "in/out", "1.8 V", "eSIM"),
    ("Camera", "CSI0_CLK, CSI0_D[3:0] P/N", 10, "in", "MIPI D-PHY", "12 MP main camera, 4 lanes"),
    ("Camera", "CSI1_CLK, CSI1_D[1:0] P/N", 6, "in", "MIPI D-PHY", "tracking camera, 2 lanes"),
    ("Camera", "CAM_MCLK[1:0], CAM_RST[1:0], CAM_I2C[1:0]", 8, "in/out", "1.8 V", "camera control"),
    ("Camera", "REC_LED", 1, "out", "1.8 V", "recording light, hard-wired to camera power in hardware"),
    ("Display", "DSI0/DSI1 CLK, D[1:0] P/N", 12, "out", "MIPI D-PHY", "left and right HUD, 2 lanes each"),
    ("Display", "DISP_TE[1:0], DISP_RST[1:0]", 4, "in/out", "1.8 V", "display timing and reset"),
    ("Storage", "UFS TX/RX 2 lanes P/N, REFCLK, RST_N", 10, "in/out", "M-PHY / 1.2 V", "UFS 3.1 flash"),
    ("USB", "USB3 TX/RX P/N, USB2 D+/D-, CC[1:0], VBUS_DET", 9, "in/out", "USB", "charging, debug, factory load"),
    ("PCIe", "PCIe 1 lane TX/RX/REFCLK P/N, CLKREQ, RST, WAKE", 9, "in/out", "PCIe Gen 3", "Wi-Fi/BT, or a companion modem in option B"),
    ("Wi-Fi/BT", "SDIO (CLK, CMD, D[3:0]), BT UART (4), WAKE[1:0]", 12, "in/out", "1.8 V", "Wi-Fi/Bluetooth chip"),
    ("GNSS", "GNSS UART (2), PPS", 3, "in/out", "1.8 V", "position receiver"),
    ("Audio", "I2S/TDM (BCLK, LRCLK, SDO, SDI, MCLK)", 5, "in/out", "1.8 V", "audio codec and speaker amplifiers"),
    ("Audio", "PDM_CLK[1:0], PDM_DAT[1:0]", 4, "in/out", "1.8 V", "3 to 4 microphones"),
    ("Sensors", "I3C[1:0], SENSOR_INT[3:0]", 8, "in/out", "1.8 V", "motion, compass, pressure, light"),
    ("Touch", "TOUCH_I2C, INT, RST", 4, "in/out", "1.8 V", "temple touchpad"),
    ("Power control", "SPMI (CLK, DATA), PMIC_INT, PWR_EN[2:0], RESET_N", 7, "in/out", "1.8 V", "power-management chip"),
    ("System", "XTAL_IN/OUT, SLEEP_CLK", 3, "in", "analog / 1.8 V", "38.4 MHz crystal, 32.768 kHz clock"),
    ("System", "JTAG (TCK, TMS, TDI, TDO, TRST), debug UART (2), BOOT_MODE[2:0]", 10, "in/out", "1.8 V", "bring-up, test"),
    ("System", "GPIO[23:0]", 24, "in/out", "1.8 V", "spare"),
    ("Analog", "PHY calibration resistors, thermal diode, test", 8, "analog", "", ""),
    ("Power", "core, CPU, GPU, NPU, modem, SRAM, I/O and PHY supplies", 110, "power", "0.55 to 1.8 V", "power-management chip"),
    ("Power", "VSS", 130, "ground", "", ""),
]
MEM = ("Memory (top side)", "LPDDR5X 64-bit package-on-package lands", 496, "in/out", "0.5 / 1.05 V", "16 GB LPDDR5X package, standard land pattern")


def main():
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "g1-5g", "aurora-g1-5g-signals.csv")
    with open(out, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["group", "signal", "balls", "direction", "level", "connects to"])
        w.writerows(S)
        w.writerow(["TOTAL bottom side", "", sum(r[2] for r in S), "", "", "draft; supply and ground counts are estimates"])
        w.writerow(MEM)
    print("signals", sum(r[2] for r in S if r[0] != "Power"), "bottom balls", sum(r[2] for r in S))


if __name__ == "__main__":
    main()
