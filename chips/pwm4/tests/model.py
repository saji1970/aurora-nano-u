"""Reference model of pwm4 (SPEC.md), transaction level: registers, SPI replies, PWM waveform."""

ID = 0xA5
NREG = 6


class Pwm4Model:
    def __init__(self):
        self.regs = [0] * NREG          # CTRL, PRESCALE, DUTY0..3

    def read(self, a):
        a &= 0x7F
        if a >= NREG:
            return 0
        return self.regs[a] & (0x0F if a == 0 else 0xFF)

    def transfer(self, tx):
        """One CS-low transaction: tx bytes in, the bytes MISO returns out."""
        if not tx:
            return []
        cmd = tx[0]
        rx = [ID]
        a = cmd & 0x7F
        if cmd & 0x80:                  # read: data bytes return addr, addr+1, ...
            for _ in tx[1:]:
                rx.append(self.read(a))
                a = (a + 1) & 0x7F
        else:
            for b in tx[1:]:
                rx.append(0)
                if a < NREG:
                    self.regs[a] = b & (0x0F if a == 0 else 0xFF)
                a = (a + 1) & 0x7F
        return rx

    def high_ticks(self, ch):
        """Ticks pwm[ch] is high in one 256-tick period once the settings are active."""
        return self.regs[2 + ch] if (self.regs[0] >> ch) & 1 else 0

    def period_clocks(self):
        return 256 * (self.regs[1] + 1)
