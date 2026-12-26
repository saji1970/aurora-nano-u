// NR cell search and broadcast channel receiver, integer only, no libraries.
// Runs on the R1 core; the PSS search, FFT and SSS search run in g1_modem_ss.
//
//   PSS peak -> carrier offset -> 4 FFTs -> SSS -> PCI -> DMRS (beam index, channel)
//   -> soft bits -> descramble -> polar decode -> CRC -> MIB
//
// Assumes 30 kHz subcarrier spacing and Lmax = 8 (bands from 3 to 6 GHz, such as n77 and n78).
#include "../baremetal/g1.h"
#include "nr_rx.h"
#include "nr_tables.h"

#define SYM_LEN   274        // 256 + 18 cyclic prefix
#define PEAK_LAG  261        // PSS_POS minus the first useful PSS sample (filter + window)
#define BACKOFF   4          // start the FFT this many samples inside the cyclic prefix

static int16_t  yi[4][240], yq[4][240];      // received subcarriers, 4 symbols
static int32_t  llr_e[864];

static uint32_t cordic_atan2(int32_t y, int32_t x) {        // 2^32 = one turn
    uint32_t a = 0;
    while (y > (1 << 28) || y < -(1 << 28) || x > (1 << 28) || x < -(1 << 28)) { x >>= 1; y >>= 1; }
    if (x < 0) { x = -x; y = -y; a = 0x80000000u; }
    for (int i = 0; i < 20; i++) {
        int32_t dx = y >> i, dy = x >> i;
        if (y > 0) { x += dx; y -= dy; a += cordic_atan[i]; }
        else       { x -= dx; y += dy; a -= cordic_atan[i]; }
    }
    return a;
}

// ------------------------------------------------ Gold sequence, TS 38.211 5.2.1
typedef struct { uint32_t x1, x2; } gold_t;
static int gold_bit(gold_t *g) {
    int b = (int)((g->x1 ^ g->x2) & 1);
    g->x1 = (g->x1 >> 1) | (((g->x1 ^ (g->x1 >> 3)) & 1) << 30);
    g->x2 = (g->x2 >> 1) | (((g->x2 ^ (g->x2 >> 1) ^ (g->x2 >> 2) ^ (g->x2 >> 3)) & 1) << 30);
    return b;
}
static void gold_init(gold_t *g, uint32_t c_init, int skip) {
    g->x1 = 1; g->x2 = c_init;
    for (int i = 0; i < 1600 + skip; i++) gold_bit(g);
}

// ------------------------------------------------ one OFDM symbol through the FFT engine
static void fft_symbol(int s, uint32_t first, uint32_t pss_first, uint32_t inc) {
    MDM_NCO_INC   = inc;
    MDM_NCO_PHASE = inc * (first - pss_first);
    MDM_FFT_ADDR  = first & 2047;
    MDM_EVENT = MDM_EV_FFT;
    MDM_CTRL  = MDM_START_FFT;
    while (!(MDM_EVENT & MDM_EV_FFT)) ;
    for (int k = 0; k < 240; k++) {
        uint32_t v = MDM_FFT((k - 120) & 255);
        yi[s][k] = (int16_t)v; yq[s][k] = (int16_t)(v >> 16);
    }
}

// ------------------------------------------------ polar code, N = 512
static int32_t pl[1024];                 // stage of length n lives at pl[n .. 2n-1]
static uint8_t px[512], pu[512], frozen_map[512];

// Successive cancellation. Fills pu[] with decisions, px[] with the re-encoded word.
static void polar_sc(int n, int at) {
    int32_t *l = &pl[n];
    if (n == 1) {
        px[at] = pu[at] = frozen_map[at] ? 0 : (l[0] < 0);
        return;
    }
    int h = n / 2;
    int32_t *d = &pl[h];
    for (int i = 0; i < h; i++) {
        int32_t a = l[i], b = l[i + h];
        int32_t aa = a < 0 ? -a : a, ab = b < 0 ? -b : b, m = aa < ab ? aa : ab;
        d[i] = ((a ^ b) < 0) ? -m : m;
    }
    polar_sc(h, at);
    for (int i = 0; i < h; i++) d[i] = l[i + h] + (px[at + i] ? -l[i] : l[i]);
    polar_sc(h, at + h);
    for (int i = 0; i < h; i++) px[at + i] ^= px[at + h + i];
}

static uint32_t crc24c(const uint8_t *b, int n) {
    uint32_t r = 0;
    for (int i = 0; i < n; i++) {
        r ^= (uint32_t)b[i] << 23;
        r = (r & 0x800000u) ? ((r << 1) ^ 0xB2B117u) & 0xFFFFFFu : (r << 1) & 0xFFFFFFu;
    }
    return r;
}

static int pbch_decode(int pci, int ibar, nr_cell_t *c) {
    static const uint8_t sub[32] = { 0, 1, 2, 4, 3, 5, 6, 7, 8, 16, 9, 17, 10, 18, 11, 19,
                                     12, 20, 13, 21, 14, 22, 15, 23, 24, 25, 26, 28, 27, 29, 30, 31 };
    static const uint8_t G[32] = { 16, 23, 18, 17, 8, 30, 10, 6, 24, 7, 0, 5, 3, 2, 1, 4,
                                   9, 11, 12, 13, 14, 15, 19, 20, 21, 22, 25, 26, 27, 28, 29, 31 };
    // descramble; coded bits beyond 512 repeat the first ones; undo the sub-block interleaver
    gold_t g;
    gold_init(&g, (uint32_t)pci, ibar * 864);
    for (int i = 0; i < 512; i++) { pl[512 + i] = 0; frozen_map[i] = 1; }
    for (int e = 0; e < 864; e++) {
        int32_t l = gold_bit(&g) ? -llr_e[e] : llr_e[e];
        int n = e & 511;
        pl[512 + sub[n >> 4] * 16 + (n & 15)] += l;
    }
    for (int i = 0; i < 56; i++) frozen_map[polar_info[i]] = 0;
    polar_sc(512, 0);
    uint8_t b[56], a[32];
    for (int i = 0; i < 56; i++) b[polar_il[i]] = pu[polar_info[i]];
    if (crc24c(b, 56) != 0) return 0;
    int any = 0;
    for (int i = 0; i < 56; i++) any |= b[i];
    if (!any) return 0;                                   // all-zero passes any CRC

    // second scrambling, TS 38.212 7.1.2, Lmax = 8
    gold_init(&g, (uint32_t)pci, 29 * (2 * b[G[7]] + b[G[8]]));
    for (int i = 0; i < 32; i++)
        a[i] = (i == G[10] || i == G[7] || i == G[8]) ? b[i] : (uint8_t)(b[i] ^ gold_bit(&g));

    // payload de-interleaving, TS 38.212 7.1.1, then the MIB fields of TS 38.331
    uint8_t m[24];
    int js = 0, jo = 14;
    for (int i = 0; i < 24; i++) m[i] = (i >= 1 && i < 7) ? a[G[js++]] : a[G[jo++]];
    #define FIELD(at, n) ({ int v_ = 0; for (int i_ = 0; i_ < (n); i_++) v_ = 2 * v_ + m[(at) + i_]; v_; })
    c->sfn = (FIELD(1, 6) << 4) | (a[G[6]] << 3) | (a[G[7]] << 2) | (a[G[8]] << 1) | a[G[9]];
    c->hrf = a[G[10]];
    c->scs_common = m[7];
    c->kssb       = FIELD(8, 4);
    c->dmrs_pos   = m[12];
    c->pdcch_cfg  = FIELD(13, 8);
    c->barred     = m[21];
    c->intra_freq = m[22];
    return 1;
}

// ------------------------------------------------ channel estimate and soft bits

// one run of consecutive DMRS (every 4th subcarrier from k0) and the data around them
static int soft_bits(int s, int k0, int kend, const int32_t *ri, const int32_t *rq, int nd, int v, int out) {
    int32_t si[60], sq[60];
    for (int i = 0; i < nd; i++) {                         // smooth over three pilots
        int l = i ? i - 1 : i, r = i < nd - 1 ? i + 1 : i;
        si[i] = (ri[l] + 2 * ri[i] + ri[r]) >> 2;
        sq[i] = (rq[l] + 2 * rq[i] + rq[r]) >> 2;
    }
    for (int k = k0; k < kend; k++) {
        int off = k - k0 - v;
        if ((off & 3) == 0) continue;                      // a pilot
        int i = off >> 2, f = off & 3;                     // between pilots i and i + 1
        int32_t ci, cq;
        if (i < 0)            { ci = 4 * si[0];      cq = 4 * sq[0]; }
        else if (i >= nd - 1) { ci = 4 * si[nd - 1]; cq = 4 * sq[nd - 1]; }
        else { ci = (4 - f) * si[i] + f * si[i + 1]; cq = (4 - f) * sq[i] + f * sq[i + 1]; }
        llr_e[out++] = (yi[s][k] * ci + yq[s][k] * cq) >> 4;     // real part of y conj(h)
        llr_e[out++] = (yq[s][k] * ci - yi[s][k] * cq) >> 4;     // imaginary part
    }
    return out;
}

static int try_peak(nr_cell_t *c) {
    // carrier offset from the angle between the two PSS halves (64 samples apart at 3.84 Msps)
    int32_t ai = (int32_t)MDM_A_I >> 5, aq = (int32_t)MDM_A_Q >> 5;
    int32_t bi = (int32_t)MDM_B_I >> 5, bq = (int32_t)MDM_B_Q >> 5;
    int32_t ang = (int32_t)cordic_atan2(bq * ai - bi * aq, bi * ai + bq * aq);
    int nid2 = (int)MDM_PSS_NID2;
    ang -= pss_half_angle[nid2];
    uint32_t inc = (uint32_t)-(ang >> 7);
    c->cfo_hz = (int32_t)(((int64_t)ang * 60000) >> 32);   // one turn = 3.84 MHz / 64

    uint32_t p0 = MDM_PSS_POS - PEAK_LAG - BACKOFF;
    for (int s = 0; s < 4; s++) fft_symbol(s, p0 + (uint32_t)(s * SYM_LEN), p0, inc);

    // SSS with the channel taken out by the PSS on the same subcarriers
    for (int n = 0; n < 127; n++) {
        int k = 56 + n;
        int32_t v = (yi[2][k] * yi[0][k] + yq[2][k] * yq[0][k]) >> 3;
        int m = n + 43 * nid2; if (m >= 127) m -= 127;
        if (pss_x[m]) v = -v;
        MDM_SSS_SOFT(n) = (uint32_t)(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
    }
    MDM_EVENT = MDM_EV_SSS;
    MDM_CTRL  = MDM_START_SSS;
    while (!(MDM_EVENT & MDM_EV_SSS)) ;
    c->pci = 3 * (int)MDM_SSS_NID1 + nid2;
    c->sss_best = MDM_SSS_BEST; c->sss_second = MDM_SSS_SECOND;

    // pilots: 60 in symbol 1, 12 + 12 in symbol 2, 60 in symbol 3; try the 8 beam indices
    static int32_t zi[144], zq[144];
    static int16_t pi_[144], pq_[144];
    int v = c->pci & 3, np = 0;
    for (int s = 1; s < 4; s++)
        for (int k = v; k < 240; k += 4)
            if (s != 2 || k < 48 || k >= 192) { pi_[np] = yi[s][k]; pq_[np] = yq[s][k]; np++; }
    uint32_t best = 0; int ibar = 0;
    for (int pass = 0; pass < 9; pass++) {                 // the last pass keeps the winner
        int ib = pass < 8 ? pass : ibar;
        gold_t g;
        gold_init(&g, ((uint32_t)(ib + 1) * (uint32_t)(c->pci / 4 + 1) << 11) + ((uint32_t)(ib + 1) << 6) + (uint32_t)v, 0);
        uint32_t score = 0; int32_t gi = 0, gq = 0;
        for (int i = 0; i < 144; i++) {
            int sr = gold_bit(&g), sj = gold_bit(&g);       // pilot = (1-2 sr) + j (1-2 sj)
            int32_t a = pi_[i], b = pq_[i];
            zi[i] = (sr ? -a : a) + (sj ? -b : b);
            zq[i] = (sr ? -b : b) - (sj ? -a : a);
            gi += zi[i]; gq += zq[i];
            if ((i & 3) == 3) { gi >>= 2; gq >>= 2; score += (uint32_t)(gi * gi + gq * gq); gi = gq = 0; }
        }
        if (pass < 8 && score > best) { best = score; ibar = ib; }
    }
    c->ssb_index = ibar;
    int o = soft_bits(1, 0, 240, zi, zq, 60, v, 0);
    o = soft_bits(2, 0, 48, zi + 60, zq + 60, 12, v, o);
    o = soft_bits(2, 192, 240, zi + 72, zq + 72, 12, v, o);
    soft_bits(3, 0, 240, zi + 84, zq + 84, 60, v, o);
    return pbch_decode(c->pci, ibar, c);
}

int nr_find_cell(nr_cell_t *c, uint32_t max_samples) {
    uint32_t t0 = MDM_SAMPLES;
    c->found = 0; c->peaks = 0;
    MDM_EVENT = 7;
    while (!c->found) {
        MDM_EVENT = MDM_EV_CAPTURE;
        MDM_CTRL  = MDM_START_SEARCH;
        while (!(MDM_EVENT & MDM_EV_CAPTURE))
            if (MDM_SAMPLES - t0 > max_samples) return 0;
        c->peaks++;
        c->found = try_peak(c);
        if (!c->found && MDM_SAMPLES - t0 > max_samples) return 0;
    }
    return 1;
}
