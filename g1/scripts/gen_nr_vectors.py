#!/usr/bin/env python3
"""Make 5G NR test signals for the cell-search receiver.

The transmit side comes from py3gpp (pip install py3gpp), an independent implementation of the 3GPP
physical layer that is itself checked against MATLAB vectors. So the receiver is
not tested against its own tables. py3gpp is AGPL and is only a test tool: nothing from it
is in the RTL or the firmware.

Each case is one stretch of 7.68 Msps baseband: other downlink traffic, one SS/PBCH block
(30 kHz subcarrier spacing), more traffic; then multipath, carrier offset and noise.
Output: <out>/<case>.iq (int16 I, Q pairs) and <out>/<case>.txt (expected result).
"""
import argparse
import os
import numpy as np
import py3gpp

NFFT, CP, FS = 256, 18, 7.68e6


def mib_bits(sfn, scs_common, kssb, dmrs_pos, pdcch, barred, intra):
    f = lambda v, n: [(v >> (n - 1 - i)) & 1 for i in range(n)]
    return np.array([0] + f(sfn >> 4, 6) + [scs_common] + f(kssb, 4) + [dmrs_pos] + f(pdcch, 8) + [barred, intra, 0])


def ssb_grid(rng, pci, ssb_idx, sfn, hrf, mib):
    """256 subcarriers x 4 symbols; the block sits on subcarriers 0..239 of its own 240."""
    qpsk = lambda n: ((1 - 2 * rng.integers(0, 2, n)) + 1j * (1 - 2 * rng.integers(0, 2, n))) / np.sqrt(2)
    g = np.zeros((240, 4), complex)
    g[56:183, 0] = np.asarray(py3gpp.nrPSS(pci % 3)).ravel()
    g[56:183, 2] = np.asarray(py3gpp.nrSSS(pci)).ravel()
    enc = py3gpp.nrBCH(mib, sfn, hrf, 8, 0, pci)
    data = py3gpp.nrPBCH(pci, ssb_idx, enc)
    dmrs = py3gpp.nrPBCHDMRS(pci, ssb_idx)
    v = pci % 4
    d = r = 0
    for sym in (1, 2, 3):
        for k in range(240):
            if sym == 2 and 48 <= k < 192:
                continue
            if k % 4 == v:
                g[k, sym] = dmrs[r]; r += 1
            else:
                g[k, sym] = data[d]; d += 1
    assert (d, r) == (432, 144)
    full = np.zeros((NFFT, 4), complex)          # index = subcarrier - 120 mod 256
    full[(np.arange(240) - 120) % NFFT] = g
    for k in range(120, 136):                    # neighbours outside the block
        full[k % NFFT] = qpsk(4)
    return full


def ofdm(grid):
    x = np.fft.ifft(grid, axis=0) * np.sqrt(NFFT)
    return np.concatenate([np.concatenate([x[-CP:, s], x[:, s]]) for s in range(grid.shape[1])])


def make(seed, pci, snr_db, cfo_hz, paths, ssb_idx, sfn, hrf, start=None, blocks=1, cell=True):
    rng = np.random.default_rng(seed)
    mib = dict(sfn=sfn, scs_common=1, kssb=int(rng.integers(0, 16)), dmrs_pos=int(rng.integers(0, 2)),
               pdcch=int(rng.integers(0, 256)), barred=int(rng.integers(0, 2)), intra=int(rng.integers(0, 2)))
    traffic = lambda n: ofdm(((1 - 2 * rng.integers(0, 2, (NFFT, n))) + 1j * (1 - 2 * rng.integers(0, 2, (NFFT, n)))) / np.sqrt(2))
    lead = int(rng.integers(600, 3000)) if start is None else start
    out = [traffic(12)[:lead]]
    for _ in range(blocks):
        out += [ofdm(ssb_grid(rng, pci, ssb_idx, sfn, hrf, mib_bits(**mib))) if cell else traffic(4), traffic(6)]
    x = np.concatenate(out)
    h = np.zeros(max(d for d, _ in paths) + 1, complex)
    for d, a in paths:
        h[d] += a * np.exp(2j * np.pi * rng.random())
    h /= np.linalg.norm(h)
    x = np.convolve(x, h)[:len(x)]
    x = x * np.exp(2j * np.pi * (cfo_hz * np.arange(len(x)) / FS + rng.random()))
    x = x + 10 ** (-snr_db / 20) * (rng.normal(size=len(x)) + 1j * rng.normal(size=len(x))) / np.sqrt(2)
    x = x / np.sqrt(np.mean(np.abs(x) ** 2)) * 420      # AGC: rms 420 of 2047, about 14 dB headroom
    iq = np.clip(np.round(np.stack([x.real, x.imag], 1)), -2048, 2047).astype("<i2")
    if not cell:
        return iq, "NOCELL"
    exp = "PCI=%d SSB=%d SFN=%d HRF=%d SCS=%d KSSB=%d DMRS=%d PDCCH=%d BARRED=%d INTRA=%d" % (
        pci, ssb_idx, sfn, hrf, mib["scs_common"], mib["kssb"], mib["dmrs_pos"], mib["pdcch"], mib["barred"], mib["intra"])
    return iq, exp


LOS = [(0, 1.0)]
URBAN = [(0, 1.0), (2, 0.6), (5, 0.4), (9, 0.2)]      # echoes to 1.2 us

DEMO = {
    "strong":   dict(seed=1, pci=500, snr_db=20, cfo_hz=0, paths=LOS, ssb_idx=0, sfn=357, hrf=0),
    "offset":   dict(seed=2, pci=1007, snr_db=10, cfo_hz=3500, paths=LOS, ssb_idx=3, sfn=1023, hrf=1),
    "street":   dict(seed=3, pci=123, snr_db=8, cfo_hz=-2200, paths=URBAN, ssb_idx=5, sfn=84, hrf=0),
    "weak":     dict(seed=4, pci=334, snr_db=0, cfo_hz=1200, paths=URBAN, ssb_idx=7, sfn=610, hrf=1),
    "nocell":   dict(seed=5, pci=0, snr_db=10, cfo_hz=0, paths=LOS, ssb_idx=0, sfn=0, hrf=0, cell=False),
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--sweep", type=int, default=0, help="random cases per SNR point instead of the demo set")
    ap.add_argument("--snr", type=float, nargs="*", default=[10, 3, 0, -3, -6])
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    cases = dict(DEMO)
    if a.sweep:
        cases = {}
        rng = np.random.default_rng(2026)
        for s in a.snr:
            for i in range(a.sweep):
                cases["snr%+g_%02d" % (s, i)] = dict(
                    seed=int(rng.integers(1 << 30)), pci=int(rng.integers(1008)), snr_db=s,
                    cfo_hz=float(rng.uniform(-4000, 4000)), paths=URBAN if i % 2 else LOS,
                    ssb_idx=int(rng.integers(8)), sfn=int(rng.integers(1024)), hrf=int(rng.integers(2)))
    for name, kw in cases.items():
        iq, exp = make(**kw)
        iq.tofile(os.path.join(a.out, name + ".iq"))
        open(os.path.join(a.out, name + ".txt"), "w").write(exp + "\n")


if __name__ == "__main__":
    main()
