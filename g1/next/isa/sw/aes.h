/* AES-128, counter mode: plain C with one 1 KB table, and with RISC-V's standard instructions (Zkn). */
static uint8_t sbox[256]; static uint32_t te[256];
static void aes_tables(void)
{
	uint8_t p = 1, q = 1;
	do {
		p = p ^ p << 1 ^ (p & 0x80 ? 0x1B : 0); q ^= q << 1; q ^= q << 2; q ^= q << 4; if (q & 0x80) q ^= 9;
		#define RL8(x, s) (uint8_t)((x) << (s) | (x) >> (8 - (s)))
		sbox[p] = q ^ RL8(q, 1) ^ RL8(q, 2) ^ RL8(q, 3) ^ RL8(q, 4) ^ 0x63;
	} while (p != 1);
	sbox[0] = 0x63;
	for (int i = 0; i < 256; i++) { uint8_t s = sbox[i], d = s << 1 ^ (s & 0x80 ? 0x1B : 0); te[i] = d | s << 8 | s << 16 | (uint32_t)(s ^ d) << 24; }
}
static void aes_key(const uint32_t *k, uint32_t *r)
{
	uint8_t rc = 1;
	for (int i = 0; i < 4; i++) r[i] = k[i];
	for (int i = 4; i < 44; i++) {
		uint32_t t = r[i - 1];
		if (!(i & 3)) { t = t >> 8 | t << 24; t = sbox[t & 255] | sbox[t >> 8 & 255] << 8 | sbox[t >> 16 & 255] << 16 | (uint32_t)sbox[t >> 24] << 24; t ^= rc; rc = rc << 1 ^ (rc & 0x80 ? 0x1B : 0); }
		r[i] = r[i - 4] ^ t;
	}
}
#define ROL(x, n) ((x) << (n) | (x) >> (32 - (n)))
static void aes_c(const uint32_t *r, uint64_t lo, uint64_t hi, uint64_t out[2])
{
	uint32_t a = (uint32_t)lo ^ r[0], b = (uint32_t)(lo >> 32) ^ r[1], c = (uint32_t)hi ^ r[2], d = (uint32_t)(hi >> 32) ^ r[3];
	for (int i = 1; i < 10; i++) {
		r += 4;
		#define T(w, x, y, z, k) (te[w & 255] ^ ROL(te[x >> 8 & 255], 8) ^ ROL(te[y >> 16 & 255], 16) ^ ROL(te[z >> 24], 24) ^ k)
		uint32_t e = T(a, b, c, d, r[0]), f = T(b, c, d, a, r[1]), g = T(c, d, a, b, r[2]), h = T(d, a, b, c, r[3]);
		a = e; b = f; c = g; d = h;
	}
	r += 4;
	#define S(w, x, y, z, k) ((sbox[w & 255] | sbox[x >> 8 & 255] << 8 | sbox[y >> 16 & 255] << 16 | (uint32_t)sbox[z >> 24] << 24) ^ k)
	out[0] = S(a, b, c, d, r[0]) | (uint64_t)S(b, c, d, a, r[1]) << 32; out[1] = S(c, d, a, b, r[2]) | (uint64_t)S(d, a, b, c, r[3]) << 32;
}
#ifdef ZKN
#define AES_(n, a, b) ({ uint64_t r_; asm(".insn r OP, 0, " #n ", %0, %1, %2" : "=r"(r_) : "r"(a), "r"(b)); r_; })
#define ES(a, b)  AES_(0x19, a, b)		/* aes64es  */
#define ESM(a, b) AES_(0x1B, a, b)		/* aes64esm */
static inline void aes_hw(const uint64_t *k, uint64_t a, uint64_t b, uint64_t out[2])
{
	a ^= k[0]; b ^= k[1];
	#pragma GCC unroll 9
	for (int i = 1; i < 10; i++) { uint64_t c = ESM(a, b) ^ k[2 * i], d = ESM(b, a) ^ k[2 * i + 1]; a = c; b = d; }
	out[0] = ES(a, b) ^ k[20]; out[1] = ES(b, a) ^ k[21];
}
#endif
