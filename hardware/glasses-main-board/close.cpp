// Closes the last open connections that Freerouting leaves. It takes an open net, finds the cheapest way through on a
// 0.05 mm grid, lifts any signal in the way and routes that one again, until nothing is left. Ground and supply copper,
// pads and the board edge never move. Reads route/copper.txt (written by route.py import), writes route/closed.txt.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <fstream>
#include <iostream>
#include <map>
#include <queue>
#include <random>
#include <set>
#include <sstream>
#include <string>
#include <vector>
using namespace std;

const double G = 0.05, SAFE = 0.004;
double LIFT = 5, GROW = 0.5;                  // cost of lifting a signal, and how much dearer each time
double bw, bh, nx0, nx1, ny, EDGE, TRACK, GAP, VIA, DRILL, HOLEGAP;
int W, H, L;
struct Item { char kind; int net, layers; double x0, y0, x1, y1, w, drill; bool on = true; };   // P pad (w = corner radius), T track, V via
vector<Item> items;
vector<string> name;
vector<bool> fixedNet;
vector<double> anger;                       // how often a net has been lifted: makes it dearer to lift again

double dist(const Item& o, double x, double y) {            // from a point to the item's copper
    if (o.kind == 'P') {
        double dx = max({o.x0 + o.w - x, x - o.x1 + o.w, 0.0}), dy = max({o.y0 + o.w - y, y - o.y1 + o.w, 0.0});
        return hypot(dx, dy) - o.w;
    }
    double vx = o.x1 - o.x0, vy = o.y1 - o.y0, n = vx * vx + vy * vy, t = n ? clamp(((x - o.x0) * vx + (y - o.y0) * vy) / n, 0.0, 1.0) : 0;
    return hypot(x - o.x0 - t * vx, y - o.y0 - t * vy) - o.w / 2;
}
double holeDist(const Item& o, double x, double y) {
    return o.drill > 0 ? hypot(x - (o.x0 + o.x1) / 2, y - (o.y0 + o.y1) / 2) - o.drill / 2 : 1e9;
}
bool trackHits(const Item& o, double x, double y) {
    return dist(o, x, y) < TRACK / 2 + GAP + SAFE || holeDist(o, x, y) < TRACK / 2 + HOLEGAP + SAFE;
}
bool viaHits(const Item& o, double x, double y) {
    return dist(o, x, y) < max(VIA / 2 + GAP, DRILL / 2 + HOLEGAP) + SAFE || holeDist(o, x, y) < VIA / 2 + HOLEGAP + SAFE;
}
bool inBoard(double x, double y, double g) {
    return g <= x && x <= bw - g && g <= y && y <= bh - g && !(nx0 - g < x && x < nx1 + g && y > ny - g);
}
const float NEVER = 1e9f;

struct Node { int l, i, j; };

// Route a whole net from scratch. Adds its items; returns the nets it ran over, or false if there is no way at all.
bool route(int net, set<int>& hit) {
    vector<float> tc(size_t(L) * W * H, 0), vc(size_t(W) * H, 0);
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        double x = i * G, y = j * G;
        if (!inBoard(x, y, EDGE + TRACK / 2 + SAFE)) for (int l = 0; l < L; l++) tc[(size_t(l) * H + j) * W + i] = NEVER;
        if (!inBoard(x, y, EDGE + VIA / 2 + SAFE)) vc[size_t(j) * W + i] = NEVER;
    }
    for (auto& o : items) if (o.on) {
        double r = 0.45 + (o.kind == 'P' ? 0 : o.w / 2) + o.drill / 2;
        int i0 = max(0, int((min(o.x0, o.x1) - r) / G)), i1 = min(W - 1, int((max(o.x0, o.x1) + r) / G) + 1);
        int j0 = max(0, int((min(o.y0, o.y1) - r) / G)), j1 = min(H - 1, int((max(o.y0, o.y1) + r) / G) + 1);
        bool hard = o.kind == 'P' || fixedNet[o.net];
        float cost = hard ? NEVER : float(LIFT * (1 + GROW * anger[o.net]));
        for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) {
            double x = i * G, y = j * G;
            if (o.net == net && net) {                      // a via in an own pad only if there is no other way (order it filled and capped)
                if (o.kind == 'P' && dist(o, x, y) < VIA / 2 + 0.03) vc[size_t(j) * W + i] += 5;
                continue;
            }
            if (viaHits(o, x, y)) vc[size_t(j) * W + i] += cost;
            for (int l = 0; l < L; l++) if (o.layers >> l & 1) if (trackHits(o, x, y)) tc[(size_t(l) * H + j) * W + i] += cost;
        }
    }
    auto id = [&](int l, int i, int j) { return (size_t(l) * H + j) * W + i; };
    vector<Item> pads, made;
    for (auto& o : items) if (o.on && o.kind == 'P' && o.net == net) pads.push_back(o);
    vector<Node> tree;
    auto seeds = [&](const Item& p) {
        vector<Node> s;
        for (int l = 0; l < L; l++) if (p.layers >> l & 1) s.push_back({l, int(lround((p.x0 + p.x1) / 2 / G)), int(lround((p.y0 + p.y1) / 2 / G))});
        return s;
    };
    tree = seeds(pads[0]);
    vector<bool> done(pads.size(), false);
    done[0] = true;
    vector<Node> path;
    for (size_t left = pads.size() - 1; left; left--) {
        vector<float> best(tc.size(), 1e30f);
        vector<int> from(tc.size(), -1);
        map<size_t, int> goal;
        for (size_t k = 0; k < pads.size(); k++) if (!done[k]) for (auto& s : seeds(pads[k])) goal[id(s.l, s.i, s.j)] = k;
        priority_queue<pair<float, size_t>, vector<pair<float, size_t>>, greater<>> q;
        for (auto& s : tree) { best[id(s.l, s.i, s.j)] = 0; q.push({0, id(s.l, s.i, s.j)}); }
        size_t end = SIZE_MAX;
        while (!q.empty()) {
            auto [c, u] = q.top(); q.pop();
            if (c > best[u]) continue;
            if (goal.count(u)) { end = u; break; }
            int l = u / (size_t(W) * H), j = u / W % H, i = u % W;
            auto go = [&](size_t v, float d) { if (d < 1e8f && c + d < best[v]) { best[v] = c + d; from[v] = int(u); q.push({c + d, v}); } };
            for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) if ((a || b) && i + a >= 0 && i + a < W && j + b >= 0 && j + b < H) {
                size_t v = id(l, i + a, j + b);
                go(v, float(G * (a && b ? 1.414 : 1)) + tc[v]);
            }
            float vv = vc[size_t(j) * W + i];
            if (vv < 1e8f) for (int m = 0; m < L; m++) if (m != l) go(id(m, i, j), 0.8f + vv + tc[id(m, i, j)]);
        }
        if (end == SIZE_MAX) return false;
        done[goal[end]] = true;
        vector<Node> p;
        for (size_t u = end;; u = from[u]) {
            p.push_back({int(u / (size_t(W) * H)), int(u % W), int(u / W % H)});
            if (from[u] < 0) break;
        }
        for (size_t k = 0; k + 1 < p.size();) {
            size_t m = k + 1;
            if (p[k].l != p[m].l) {
                made.push_back({'V', net, (1 << L) - 1, p[k].i * G, p[k].j * G, p[k].i * G, p[k].j * G, VIA, DRILL});
            } else {
                while (m + 1 < p.size() && p[m + 1].l == p[k].l && p[m + 1].i - p[m].i == p[k + 1].i - p[k].i && p[m + 1].j - p[m].j == p[k + 1].j - p[k].j) m++;
                made.push_back({'T', net, 1 << p[k].l, p[k].i * G, p[k].j * G, p[m].i * G, p[m].j * G, TRACK, 0});
            }
            k = m;
        }
        tree.insert(tree.end(), p.begin(), p.end());
        path.insert(path.end(), p.begin(), p.end());
    }
    for (auto& p : pads) for (auto& s : seeds(p)) made.push_back({'T', net, 1 << s.l, (p.x0 + p.x1) / 2, (p.y0 + p.y1) / 2, s.i * G, s.j * G, TRACK, 0});
    for (auto& o : items) if (o.on && o.net != net && o.kind != 'P' && !fixedNet[o.net]) {
        bool bad = false;
        for (auto& n : path) if (!bad && (o.layers >> n.l & 1)) bad = trackHits(o, n.i * G, n.j * G);
        for (auto& m : made) if (!bad && m.kind == 'V') bad = viaHits(o, m.x0, m.y0);
        if (bad) hit.insert(o.net);
    }
    items.insert(items.end(), made.begin(), made.end());
    return true;
}

int main(int argc, char** argv) {
    int seed = argc > 1 ? atoi(argv[1]) : 1;
    ifstream in("route/copper.txt");
    string line;
    deque<int> open;
    set<int> changed;
    while (getline(in, line)) {
        stringstream s(line);
        string k;
        s >> k;
        if (k == "board") s >> bw >> bh >> nx0 >> nx1 >> ny >> EDGE >> TRACK >> GAP >> VIA >> DRILL >> HOLEGAP >> L;
        else if (k == "net") { string n; int f, o; s >> n >> f >> o; if (o) open.push_back(name.size()); name.push_back(n); fixedNet.push_back(f); }
        else { Item o; o.kind = k[0]; s >> o.net >> o.layers >> o.x0 >> o.y0 >> o.x1 >> o.y1 >> o.w >> o.drill; items.push_back(o); }
    }
    W = int(bw / G) + 1; H = int(bh / G) + 1;
    // Order and luck decide whether the lifting dies out, so start afresh with other costs until one try succeeds.
    const auto items0 = items;
    const auto open0 = open;
    mt19937 rnd(seed);
    uniform_real_distribution<double> u(0, 1);
    for (int tries = 1; tries <= 400; tries++) {
        items = items0; open = open0; changed.clear();
        anger.assign(name.size(), 0);
        for (auto& a : anger) a = u(rnd);
        LIFT = pow(10, 1.5 * u(rnd)); GROW = pow(10, -1.5 * u(rnd));
        size_t least = open.size();
        for (int turn = 0, still = 0; !open.empty() && turn < 150 && still < 30; turn++, still++) {
            size_t pick = u(rnd) * open.size();
            int net = open[pick];
            open.erase(open.begin() + pick);
            for (auto& o : items) if (o.net == net && o.kind != 'P') o.on = false;
            set<int> hit;
            if (!route(net, hit)) { cout << "no way at all for " << name[net] << "\n"; return 1; }
            changed.insert(net);
            for (int n : hit) {
                anger[n] += 1;
                for (auto& o : items) if (o.net == n && o.kind != 'P') o.on = false;
                if (find(open.begin(), open.end(), n) == open.end()) open.push_back(n);
            }
            if (open.size() < least) { least = open.size(); still = 0; }
            if (open.size() > 12) break;
        }
        cout << "try " << tries << ": " << open.size() << " open, " << changed.size() << " nets routed again" << endl;
        if (open.empty()) break;
    }
    if (!open.empty()) return 1;
    ofstream out("route/closed.txt");
    for (int n : changed) out << "net " << name[n] << "\n";
    out.precision(9);
    for (auto& o : items) if (o.on && o.kind != 'P' && changed.count(o.net)) out << o.kind << " " << name[o.net] << " " << o.layers << " " << o.x0 << " " << o.y0 << " " << o.x1 << " " << o.y1 << "\n";
}
