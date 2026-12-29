// scan_faults MODEL RANDOM AIMED [VECTORS N]: how many faults does the scan test find?
//
// MODEL is written by scan_model.py. A fault is a wire, or one branch of a wire, that is always
// 0 or always 1. For each block of 64 patterns the good chip is calculated with three values
// (0, 1, unknown), then every fault not found yet: its effect is followed through the logic until
// it dies out or arrives at a flip-flop, whose value the tester sees. Faults are dropped once
// found. The first RANDOM patterns are random, with different shares of ones and with runs of
// equal bits, which wide comparisons need. Each of the AIMED patterns after them is made for one
// fault that is still missing: go back from the wire to the flip-flops that give it the other value,
// and forward along the easiest way to a flip-flop. Whether it works is for the simulation to say.
// VECTORS receives N patterns with the expected answers, for sim/scan_tb.cpp, which tries them on the
// gates: a third from the start, a third where the reset pin takes part, a third from the end.
#include <algorithm>
#include <array>
#include <map>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <thread>
#include <vector>
typedef uint64_t u64;
struct V { u64 c0, c1; };                       // can be 0, can be 1; both = unknown
struct Gate { int out, n, in[6]; u64 t; };
struct Flop { int q, d, en, async; };
struct Fault { int net, sink, pin; bool one, found, reach; };       // sink -1: the whole wire; >= 0 a gate; <= -2 a flip-flop, pin 0 D, 1 enable
static std::vector<Gate> g; static std::vector<Flop> f; static std::vector<int> level;
static std::vector<std::vector<int>> gates_at, d_at, en_at;
static int nets, ng, nf, nc, rst;

static V eval(const Gate &x, const V *in) {
    V r{0, 0};
    for (int k = 0; k < 1 << x.n; k++) {
        u64 m = ~0ull; for (int i = 0; i < x.n; i++) m &= k >> i & 1 ? in[i].c1 : in[i].c0;
        if (x.t >> k & 1) r.c1 |= m; else r.c0 |= m;
    }
    return r;
}
static V mux(V s, V a, V b) { return {(s.c1 & a.c0) | (s.c0 & b.c0), (s.c1 & a.c1) | (s.c0 & b.c1)}; }
static u64 differ(V a, V b) { return (a.c0 & ~a.c1 & b.c1 & ~b.c0) | (a.c1 & ~a.c0 & b.c0 & ~b.c1); }

// For every kind of cell: the smallest sets of inputs that decide the output, and those that
// let one input through
struct Cube { int mask, val; };
struct Kind { std::vector<Cube> give[2], pass[6]; };
static std::map<std::pair<u64, int>, Kind> kinds;
static const Kind &kind(const Gate &x) {
    auto [it, fresh] = kinds.try_emplace({x.t, x.n}); Kind &k = it->second;
    if (fresh) for (int size = 0; size <= x.n; size++) for (int mask = 0; mask < 1 << x.n; mask++) if (__builtin_popcount(mask) == size)
        for (int val = mask;; val = (val - 1) & mask) {
            auto has = [&](std::vector<Cube> &l) { for (auto &c : l) if ((c.mask & mask) == c.mask && (val & c.mask) == c.val) return true; return false; };
            int seen = 0; for (int m = 0; m < 1 << x.n; m++) if ((m & mask) == val) seen |= 1 << (x.t >> m & 1);
            if (seen != 3 && !has(k.give[seen >> 1])) k.give[seen >> 1].push_back({mask, val});
            for (int i = 0; i < x.n; i++) if (!(mask >> i & 1)) {
                bool ok = true; for (int m = 0; m < 1 << x.n; m++) if ((m & mask) == val && (x.t >> m & 1) == (x.t >> (m ^ 1 << i) & 1)) ok = false;
                if (ok && !has(k.pass[i])) k.pass[i].push_back({mask, val});
            }
            if (!val) break;
        }
    return k;
}
static const int NEVER = 1 << 28;
struct Aim {                                            // makes one pattern for one fault
    const std::vector<int> &drv; const std::vector<V> &init; std::vector<std::array<int, 2>> cost; std::vector<int> out; std::vector<char> free_;
    std::vector<int> want, mark, trail; int id = 0, budget = 0; std::mt19937 r{7};
    Aim(const std::vector<int> &d, const std::vector<V> &in, const std::vector<int> &order) : drv(d), init(in), cost(nets, {NEVER, NEVER}), out(nets, NEVER), free_(nets, 0), want(nets), mark(nets, 0) {
        for (auto &x : f) free_[x.q] = 1;
        free_[rst] = 1;
        for (int n = 0; n < nets; n++) if (free_[n]) cost[n] = {1, 1}; else if (init[n].c0 != init[n].c1) cost[n][init[n].c1 != 0] = 0;
        for (int i : order) for (int v = 0; v < 2; v++) for (auto &c : kind(g[i]).give[v]) cost[g[i].out][v] = std::min(cost[g[i].out][v], price(g[i], c) + 1);
        for (auto &x : f) { out[x.d] = std::min(out[x.d], x.en < 0 ? 0 : cost[x.en][1]); if (x.en >= 0) out[x.en] = std::min(out[x.en], 2); }
        for (int k = (int)order.size() - 1; k >= 0; k--) { auto &x = g[order[k]]; if (out[x.out] < NEVER) for (int i = 0; i < x.n; i++) out[x.in[i]] = std::min(out[x.in[i]], through(x, i)); }
    }
    int price(const Gate &x, const Cube &c) { int s = 0; for (int i = 0; i < x.n; i++) if (c.mask >> i & 1) s = std::min(NEVER, s + cost[x.in[i]][c.val >> i & 1]); return s; }
    int through(const Gate &x, int i) { int b = NEVER; for (auto &c : kind(x).pass[i]) b = std::min(b, std::min(NEVER, out[x.out] + price(x, c) + 1)); return b; }
    void undo(size_t to) { while (trail.size() > to) { mark[trail.back()] = 0; trail.pop_back(); } }
    bool all(const Gate &x, const Cube &c) { for (int i = 0; i < x.n; i++) if (c.mask >> i & 1 && !set(x.in[i], c.val >> i & 1)) return false; return true; }
    bool any(const Gate &x, const std::vector<Cube> &l) {        // the cheapest set first, then the others
        int order[64], cst[64], m = std::min<int>(l.size(), 64);
        for (int i = 0; i < m; i++) { order[i] = i; cst[i] = price(x, l[i]) + r() % 3; }
        std::sort(order, order + m, [&](int a, int b) { return cst[a] < cst[b]; });
        for (int i = 0; i < m && cst[order[i]] < NEVER; i++) { size_t t = trail.size(); if (all(x, l[order[i]])) return true; undo(t); if (budget <= 0) return false; }
        return false;
    }
    bool set(int n, int v) {
        if (mark[n] == id) return want[n] == v;
        if (--budget <= 0 || cost[n][v] >= NEVER) return false;
        mark[n] = id; want[n] = v; trail.push_back(n);
        if (free_[n] || drv[n] < 0) return true;
        auto &x = g[drv[n]]; return any(x, kind(x).give[v]);
    }
    bool make(const Fault &x) {
        id++; trail.clear(); budget = 4000;
        if (!set(x.net, !x.one)) return false;
        int n = x.net;
        if (x.sink <= -2) { auto &c = f[-2 - x.sink]; return x.pin || c.en < 0 || set(c.en, 1); }
        if (x.sink >= 0) { if (!any(g[x.sink], kind(g[x.sink]).pass[x.pin])) return false; n = g[x.sink].out; }
        for (int hop = 0; hop < 500; hop++) {
            // the ways on from here, cheapest first
            std::vector<std::array<int, 3>> ways;
            for (int s : d_at[n]) ways.push_back({f[s].en < 0 ? 0 : cost[f[s].en][1], -1, s});
            for (int s : en_at[n]) ways.push_back({2, -2, s});
            for (int s : gates_at[n]) for (int k = 0; k < g[s].n; k++) if (g[s].in[k] == n && out[g[s].out] < NEVER) ways.push_back({through(g[s], k) + (int)(r() % 4), s, k});
            std::sort(ways.begin(), ways.end()); bool on = false;
            for (size_t w = 0; w < ways.size() && w < 8 && ways[w][0] < NEVER; w++) {
                size_t t = trail.size(); auto [c, s, k] = ways[w];
                if (s == -1) { if (f[k].en < 0 || set(f[k].en, 1)) return true; }
                else if (s == -2) return true;
                else if (any(g[s], kind(g[s]).pass[k])) { n = g[s].out; on = true; break; }
                undo(t);
            }
            if (!on) return false;
        }
        return false;
    }
};

int main(int argc, char **argv) {
    FILE *m = fopen(argv[1], "r"); int randoms = atoi(argv[2]), patterns = randoms + atoi(argv[3]); std::vector<int> len;
    auto num = [&] { long long v; if (fscanf(m, "%lld", &v) != 1) exit(2); return v; };
    nets = num(); ng = num(); nf = num(); nc = num(); rst = num();
    for (int i = 0; i < nc; i++) len.push_back(num());
    f.resize(nf); for (auto &x : f) { x.q = num(); x.d = num(); x.en = num(); x.async = num(); }
    g.resize(ng); for (auto &x : g) { x.out = num(); if (fscanf(m, "%llu", (unsigned long long *)&x.t) != 1) exit(2); x.n = num(); for (int i = 0; i < x.n; i++) x.in[i] = num(); }
    std::vector<V> init(nets, V{~0ull, ~0ull}); for (int n = num(); n--;) { int k = num(); init[k] = num() ? V{0, ~0ull} : V{~0ull, 0}; }
    // order the gates so that inputs come first
    std::vector<int> drv(nets, -1), lev(nets, 0), need(ng, 0); gates_at.resize(nets); d_at.resize(nets); en_at.resize(nets); level.assign(ng, 0);
    for (int i = 0; i < ng; i++) drv[g[i].out] = i;
    for (int i = 0; i < ng; i++) for (int k = 0; k < g[i].n; k++) { gates_at[g[i].in[k]].push_back(i); need[i] += drv[g[i].in[k]] >= 0; }
    for (int i = 0; i < nf; i++) { d_at[f[i].d].push_back(i); if (f[i].en >= 0) en_at[f[i].en].push_back(i); }
    std::vector<int> order; for (int i = 0; i < ng; i++) if (!need[i]) order.push_back(i);
    for (size_t k = 0; k < order.size(); k++) {
        int i = order[k]; for (int j = 0; j < g[i].n; j++) if (drv[g[i].in[j]] >= 0) level[i] = std::max(level[i], level[drv[g[i].in[j]]] + 1);
        for (int s : gates_at[g[i].out]) if (!--need[s]) order.push_back(s);
    }
    if ((int)order.size() != ng) printf("%d gates are in loops and stay unknown\n", ng - (int)order.size());
    int levels = *std::max_element(level.begin(), level.end()) + 1;
    // which wires can reach a flip-flop at all?
    std::vector<char> reach(nets, 0); for (auto &x : f) { reach[x.d] = 1; if (x.en >= 0) reach[x.en] = 1; }
    for (int k = (int)order.size() - 1; k >= 0; k--) { auto &x = g[order[k]]; if (reach[x.out]) for (int i = 0; i < x.n; i++) reach[x.in[i]] = 1; }
    std::vector<Fault> faults; std::vector<char> isq(nets, 0); for (auto &x : f) isq[x.q] = 1;
    for (int n = 0; n < nets; n++) {
        if (drv[n] < 0 && !isq[n]) continue;
        size_t fan = gates_at[n].size() + d_at[n].size() + en_at[n].size();
        for (int v = 0; v < 2; v++) {
            faults.push_back({n, -1, 0, (bool)v, false, (bool)reach[n]});
            if (fan > 1) {
                for (int s : gates_at[n]) for (int k = 0; k < g[s].n; k++) if (g[s].in[k] == n) faults.push_back({n, s, k, (bool)v, false, (bool)reach[g[s].out]});
                for (int s : d_at[n]) faults.push_back({n, -2 - s, 0, (bool)v, false, true});
                for (int s : en_at[n]) faults.push_back({n, -2 - s, 1, (bool)v, false, true});
            }
        }
    }
    std::vector<V> good(nets); std::vector<u64> state(nf); std::mt19937_64 r(2026);
    FILE *vec = argc > 5 ? fopen(argv[4], "w") : nullptr; int want = argc > 5 ? atoi(argv[5]) : 0;
    size_t total = 0, found = 0, blind = 0; for (auto &x : faults) (x.reach ? total : blind)++;
    printf("%zu faults that can show at a flip-flop, %zu that only lead to memories, pins or the test port\n", total, blind);
    std::vector<int> todo; for (size_t i = 0; i < faults.size(); i++) if (faults[i].reach) todo.push_back(i);
    Aim aim(drv, init, order); std::vector<uint8_t> tries(faults.size(), 0); size_t next_target = 0, made = 0;
    for (int b = 0; b * 64 < patterns; b++) {
        // patterns
        static const int share[] = {128, 128, 64, 192, 26, 230, 128, 128};
        int p1 = share[b & 7], run = (b >> 3) % 3 == 0 ? 0 : (b >> 3) % 3 == 1 ? 6 : 15;       // run/16: chance to repeat the neighbour's bit
        u64 rmask = b % 8 == 7 ? r() | r() : ~0ull;                    // RST_N; low in a quarter of these patterns
        auto word = [&](int p) { u64 w = 0; for (int i = 0; i < 8; i++) { u64 x = r(); w = p >> i & 1 ? w | x : w & x; } return w; };
        u64 prev = 0;
        for (int i = 0; i < nf; i++) { u64 keep = 0; if (run) { u64 a = r(), c = r(), d = r(), e = r(); keep = run == 15 ? a | c | d | e : (a & c) | (d & e & a); }
            prev = state[i] = (word(p1) & ~keep) | (prev & keep); }
        if (b * 64 >= randoms) {
            if (b * 64 < randoms + 64) std::shuffle(todo.begin(), todo.end(), r);
            rmask = ~0ull;
            for (int k = 0; k < 64; k++) for (int look = 0; look < 400; look++) {
                if (next_target >= todo.size()) next_target = 0;
                int t = todo[next_target++]; if (tries[t] >= 3) continue;
                tries[t]++; if (!aim.make(faults[t])) continue;
                made++; u64 bit = 1ull << k;
                for (int n : aim.trail) if (aim.mark[n] == aim.id && n == rst && !aim.want[n]) rmask &= ~bit;
                for (int i = 0; i < nf; i++) if (aim.mark[f[i].q] == aim.id) state[i] = aim.want[f[i].q] ? state[i] | bit : state[i] & ~bit;
                break;
            }
        }
        std::copy(init.begin(), init.end(), good.begin());
        good[rst] = {~rmask, rmask};
        for (int i = 0; i < nf; i++) { u64 s = f[i].async ? state[i] & rmask : state[i]; good[f[i].q] = {~s, s}; }
        for (int i : order) { V in[6]; for (int k = 0; k < g[i].n; k++) in[k] = good[g[i].in[k]]; good[g[i].out] = eval(g[i], in); }
        auto next = [&](const Flop &x, V q, V d, V en) { V v = x.en < 0 ? d : mux(en, d, q); return x.async ? V{v.c0 | ~rmask, v.c1 & rmask} : v; };
        if (vec && (b == 0 || b == 7 || (b + 1) * 64 >= patterns)) for (int k = 0; k < std::min(64, want / 3); k++) {
            // one line for each: reset pin, what is shifted in, what comes out (0, 1, or - for unknown)
            fprintf(vec, "%d ", (int)(rmask >> k & 1)); for (int i = 0; i < nf; i++) fputc('0' + (state[i] >> k & 1), vec); fputc(' ', vec);
            for (int i = 0; i < nf; i++) { V v = next(f[i], good[f[i].q], good[f[i].d], f[i].en < 0 ? V{0, 0} : good[f[i].en]); bool z = v.c0 >> k & 1, o = v.c1 >> k & 1; fputc(z && o ? '-' : o ? '1' : '0', vec); }
            fputc('\n', vec);
        }
        std::atomic<size_t> at{0};
        auto work = [&] {
            std::vector<V> bad(nets); std::vector<int> mark(nets, -1), queued(ng, -1), touched; std::vector<std::vector<int>> bucket(levels); std::vector<int> seen(nf, -1); int id = 0;
            for (;;) {
                size_t from = at.fetch_add(512); if (from >= todo.size()) break;
                for (size_t t = from; t < std::min(from + 512, todo.size()); t++) {
                    Fault &x = faults[todo[t]]; id++; touched.clear(); u64 hit = 0;
                    V stuck = x.one ? V{0, ~0ull} : V{~0ull, 0}, was = good[x.net];
                    if (!((x.one ? was.c0 & ~was.c1 : was.c1 & ~was.c0))) continue;                    // never the other value: nothing to see
                    auto val = [&](int n) { return mark[n] == id ? bad[n] : good[n]; };
                    int top = levels;
                    auto change = [&](int n, V v) {
                        bad[n] = v; mark[n] = id;
                        for (int s : gates_at[n]) if (queued[s] != id) { queued[s] = id; bucket[level[s]].push_back(s); top = std::min(top, level[s]); }
                        for (int s : d_at[n]) if (seen[s] != id) { seen[s] = id; touched.push_back(s); }
                        for (int s : en_at[n]) if (seen[s] != id) { seen[s] = id; touched.push_back(s); }
                    };
                    if (x.sink == -1) change(x.net, stuck);
                    else if (x.sink >= 0) { V in[6]; auto &c = g[x.sink]; for (int k = 0; k < c.n; k++) in[k] = k == x.pin ? stuck : good[c.in[k]]; V v = eval(c, in), o = good[c.out]; if (v.c0 != o.c0 || v.c1 != o.c1) change(c.out, v); }
                    else { auto &c = f[-2 - x.sink]; V q = good[c.q], d = good[c.d], e = c.en < 0 ? V{0, 0} : good[c.en]; hit = differ(next(c, q, d, e), x.pin ? next(c, q, d, stuck) : next(c, q, stuck, e)); }
                    for (int l = top; l < levels; l++) {
                        for (size_t j = 0; j < bucket[l].size(); j++) {
                            auto &c = g[bucket[l][j]]; if (x.sink == -1 && c.out == x.net) continue;
                            V in[6]; for (int k = 0; k < c.n; k++) in[k] = val(c.in[k]);
                            V v = eval(c, in), o = good[c.out]; if (v.c0 != o.c0 || v.c1 != o.c1) change(c.out, v);
                        }
                        bucket[l].clear();
                    }
                    for (int s : touched) { auto &c = f[s]; V none{0, 0}; hit |= differ(next(c, good[c.q], good[c.d], c.en < 0 ? none : good[c.en]), next(c, good[c.q], val(c.d), c.en < 0 ? none : val(c.en))); if (hit) break; }
                    if (hit) x.found = true;
                }
            }
        };
        std::vector<std::thread> th; for (int i = 0; i < 4; i++) th.emplace_back(work); for (auto &t : th) t.join();
        todo.erase(std::remove_if(todo.begin(), todo.end(), [&](int i) { return faults[i].found; }), todo.end());
        found = total - todo.size();
        if ((b + 1 & b) == 0 || (b + 1) * 64 >= patterns) { printf("%6d patterns: %.2f %% of the faults found\n", (b + 1) * 64, 100.0 * found / total); fflush(stdout); }
    }
    printf("%zu aimed patterns; %zu faults still missing, see missed.txt\n", made, todo.size());
    if (FILE *u = fopen("missed.txt", "w")) { for (int i : todo) fprintf(u, "%d %d %d\n", faults[i].net, faults[i].sink, faults[i].one); fclose(u); }
}
