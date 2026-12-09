# Aurora-Nano-U bring-up test for a Raspberry Pi Pico (MicroPython).
#
# Works for both tape-out routes (IHP SG13G2 and SCL 180 nm): the SPI
# protocol and memory map are the same. Copy this file to the Pico as
# main.py, wire it as in test-plan.md, and watch the serial console.
#
# Wiring (Pico pin -> chip pad):
#   GP2  SPI0 SCK  -> spi_sck        GP3  SPI0 TX  -> spi_mosi
#   GP4  SPI0 RX   <- spi_miso       GP5  GPIO out -> spi_cs_n
#   GP6  GPIO out  -> rst_n          GP7  GPIO in  <- irq_done
#   GP8  GPIO in   <- busy           GP9  PWM      -> clk (system clock)
# Pico I/O is 3.3 V, the same as the chip's pad supply (IOVDD = 3.3 V).
#
# The chip samples SPI in its own clock domain, so the system clock must be
# at least 8x the SPI clock. Defaults: 10 MHz system clock, 1 MHz SPI.
import random
import time
from machine import Pin, SPI, PWM

SYS_CLK_HZ = 10_000_000
SPI_HZ = 1_000_000

spi = SPI(0, baudrate=SPI_HZ, polarity=0, phase=0, bits=8, firstbit=SPI.MSB,
          sck=Pin(2), mosi=Pin(3), miso=Pin(4))
cs_n = Pin(5, Pin.OUT, value=1)
rst_n = Pin(6, Pin.OUT, value=0)
irq_done = Pin(7, Pin.IN)
busy = Pin(8, Pin.IN)
clk = PWM(Pin(9))
clk.freq(SYS_CLK_HZ)
clk.duty_u16(32768)

# ---------------- SPI protocol ----------------

def write(addr, data):
    cs_n(0)
    spi.write(bytes([0x02, addr >> 8, addr & 0xFF]) + bytes(data))
    cs_n(1)


def read(addr, n):
    cs_n(0)
    spi.write(bytes([0x0B, addr >> 8, addr & 0xFF, 0x00]))
    out = spi.read(n, 0x00)
    cs_n(1)
    return out


# ---------------- golden model (same as tb/gen_vectors.py) ----------------

def s8(v):
    return v - 256 if v & 0x80 else v


def s4(v):
    return v - 16 if v & 0x8 else v


def golden(w, x, rows, chunks, shift, wbase, int4, relu):
    acc_out, q_out = [], []
    for r in range(rows):
        acc = 0
        for k in range(chunks):
            i = r * chunks + k
            for j in range(8):
                if int4:
                    word = wbase + i // 2
                    bit = 32 * (i % 2) + 4 * j
                    wv = s4((w[word * 8 + bit // 8] >> (bit % 8)) & 0xF)
                else:
                    wv = s8(w[(wbase + i) * 8 + j])
                acc += wv * s8(x[8 * k + j])
        acc_out.append(acc & 0xFFFFFFFF)
        v = acc if shift == 0 else (acc + (1 << (shift - 1))) >> shift
        if relu and v < 0:
            v = 0
        q_out.append(max(-128, min(127, v)) & 0xFF)
    return q_out, acc_out


# ---------------- tests ----------------

def run_one(rng, int4, relu, rows, chunks, shift, wbase):
    w = bytes(rng.getrandbits(8) for _ in range(1024))
    x = bytes(rng.getrandbits(8) for _ in range(64))
    write(0x0000, w)
    write(0x0800, x)
    write(0x0F01, [rows, chunks, shift, 0, wbase])
    t0 = time.ticks_us()
    write(0x0F00, [(relu << 2) | (int4 << 1) | 1])
    while not (read(0x0F04, 1)[0] & 0x02):
        if time.ticks_diff(time.ticks_us(), t0) > 1_000_000:
            return 1, "timeout waiting for DONE"
    q_exp, a_exp = golden(w, x, rows, chunks, shift, wbase, int4, relu)
    q = read(0x0C00, rows)
    a = read(0x0D00, 4 * rows)
    errs = 0
    for r in range(rows):
        acc = a[4 * r] | (a[4 * r + 1] << 8) | (a[4 * r + 2] << 16) | (a[4 * r + 3] << 24)
        if q[r] != q_exp[r] or acc != a_exp[r]:
            errs += 1
    return errs, "rows=%d cols=%d int4=%d relu=%d shift=%d" % (rows, 8 * chunks, int4, relu, shift)


def main(seed=1, n=50):
    rst_n(0)
    time.sleep_ms(10)
    rst_n(1)
    time.sleep_ms(1)

    chip_id = read(0x0F0F, 1)[0]
    print("ID register: 0x%02x (expect 0xa5)" % chip_id)
    if chip_id != 0xA5:
        print("FAIL: no response. Check supplies, clock, reset and SPI wiring.")
        return

    # memory test: walking patterns through the 1 KB weight memory
    for pat in (0x00, 0xFF, 0x55, 0xAA):
        write(0x0000, bytes([pat]) * 1024)
        if read(0x0000, 1024) != bytes([pat]) * 1024:
            print("FAIL: weight memory pattern 0x%02x" % pat)
            return
    print("weight memory: 4 patterns OK")

    rng = random.Random(seed) if hasattr(random, "Random") else random
    if rng is random:
        random.seed(seed)
    total = 0
    for t in range(n):
        int4 = t % 2
        relu = (t // 2) % 2
        chunks = 1 + (t % 8)
        rows = 1 + (t * 7) % 32
        need = rows * chunks // (2 if int4 else 1) + 1
        wbase = 0 if need > 100 else (t * 3) % (128 - need)
        errs, desc = run_one(rng, int4, relu, rows, chunks, t % 16, wbase)
        total += errs
        print("test %2d %-45s %s" % (t, desc, "OK" if errs == 0 else "%d row errors" % errs))
    print("PASS" if total == 0 else "FAIL: %d row errors" % total)


main()
