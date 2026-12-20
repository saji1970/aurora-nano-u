"""cocotb tests for pwm4: every check compares the RTL with tests/model.py."""
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer

from model import ID, Pwm4Model

CLK_NS = 20          # 50 MHz
SCK_HALF_NS = 100    # 5 MHz SPI: clk = 10 x SCK


async def reset(dut):
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    dut.rst_n.value = 0
    dut.spi_sck.value = 0
    dut.spi_cs_n.value = 1
    dut.spi_mosi.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def spi(dut, tx):
    """Mode 0 transaction; returns the bytes read on MISO."""
    dut.spi_cs_n.value = 0
    await Timer(SCK_HALF_NS, unit="ns")
    rx = []
    for b in tx:
        r = 0
        for i in range(7, -1, -1):
            dut.spi_mosi.value = (b >> i) & 1
            await Timer(SCK_HALF_NS, unit="ns")
            r = (r << 1) | int(dut.spi_miso.value)   # sampled at the rising edge
            dut.spi_sck.value = 1
            await Timer(SCK_HALF_NS, unit="ns")
            dut.spi_sck.value = 0
        rx.append(r)
    await Timer(SCK_HALF_NS, unit="ns")
    dut.spi_cs_n.value = 1
    await Timer(2 * SCK_HALF_NS, unit="ns")
    return rx


async def both(dut, m, tx):
    got = await spi(dut, tx)
    want = m.transfer(tx)
    assert got == want, f"SPI {[hex(x) for x in tx]}: chip {[hex(x) for x in got]} model {[hex(x) for x in want]}"


async def measure(dut, m):
    """Wait for the settings to become active, then count high clocks per channel over one period."""
    await ClockCycles(dut.clk, 2 * m.period_clocks() + 10)
    n = m.period_clocks()
    highs = [0, 0, 0, 0]
    for _ in range(n):
        await RisingEdge(dut.clk)
        v = int(dut.pwm.value)
        for ch in range(4):
            highs[ch] += (v >> ch) & 1
    tick = m.regs[1] + 1
    for ch in range(4):
        want = m.high_ticks(ch) * tick
        assert highs[ch] == want, f"pwm[{ch}] high {highs[ch]} clocks, model {want} (duty {m.regs[2 + ch]})"


@cocotb.test()
async def id_and_reset_values(dut):
    await reset(dut)
    m = Pwm4Model()
    assert int(dut.pwm.value) == 0
    await both(dut, m, [0x80] + [0] * 8)          # read 0x00.. 0x07 (6, 7 do not exist)
    got = await spi(dut, [0x80])
    assert got == [ID]


@cocotb.test()
async def write_read_back(dut):
    await reset(dut)
    m = Pwm4Model()
    await both(dut, m, [0x00, 0xFF, 7, 1, 2, 3, 4, 0x55])   # CTRL masks to 4 bits, 0x06 ignored
    await both(dut, m, [0x80, 0, 0, 0, 0, 0, 0, 0])
    await both(dut, m, [0x83, 0, 0])                          # read from the middle
    await both(dut, m, [0x7F, 9])                             # unknown address
    await both(dut, m, [0xFF, 0, 0])                          # read wraps past 0x7F to 0x00


@cocotb.test()
async def pwm_duty_and_enable(dut):
    await reset(dut)
    m = Pwm4Model()
    await both(dut, m, [0x02, 0, 1, 128, 255])                # duty 0, 1, 50 %, max
    await both(dut, m, [0x00, 0b1111])
    await measure(dut, m)
    await both(dut, m, [0x00, 0b0101])                        # disable channels 1 and 3
    await both(dut, m, [0x01, 2])                             # prescale: tick = 3 clocks
    await measure(dut, m)


@cocotb.test()
async def random_settings(dut):
    await reset(dut)
    m = Pwm4Model()
    rnd = random.Random(4572)
    for _ in range(6):
        await both(dut, m, [0x00, rnd.randrange(16), rnd.randrange(4)] + [rnd.randrange(256) for _ in range(4)])
        await both(dut, m, [0x80] + [0] * 6)
        await measure(dut, m)
    for _ in range(40):                                       # random register traffic
        a = rnd.randrange(10)
        if rnd.random() < 0.5:
            await both(dut, m, [a] + [rnd.randrange(256) for _ in range(rnd.randrange(1, 4))])
        else:
            await both(dut, m, [0x80 | a] + [0] * rnd.randrange(1, 5))


@cocotb.test()
async def glitch_free_update(dut):
    """A duty change mid-period must not show up until the next period starts."""
    await reset(dut)
    m = Pwm4Model()
    await both(dut, m, [0x02, 200])
    await both(dut, m, [0x00, 1])
    await measure(dut, m)
    # wait for a rising edge of pwm[0] (period start), then change the duty
    while int(dut.pwm.value) & 1:
        await FallingEdge(dut.clk)
    while not int(dut.pwm.value) & 1:
        await FallingEdge(dut.clk)
    t0 = 0
    cocotb.start_soon(spi(dut, [0x02, 10]))
    high = 0
    while int(dut.pwm.value) & 1:
        await FallingEdge(dut.clk)
        high += 1
        t0 += 1
    assert high == 200, f"period with the change in flight was {high} clocks high, want 200"
