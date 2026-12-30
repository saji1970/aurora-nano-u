// Routes a small, very full board with laser holes (parts.py: MICRO = True). All nets are routed at once and may cross at
// first. Crossing gets dearer every round until none is left (the PathFinder method). 0.05 mm grid.
// Signal layers 0..5 = board layers 1, 2, 4, 7, 9, 10. Laser holes join 0-1 and 4-5, buried holes join 1 to 4 and the planes.
// Reads route/copper.txt (route.py pads), writes route/closed.txt.   ./weave [seed] [rounds]
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <queue>
#include <random>
#include <sstream>
#include <string>
#include <vector>
using namespace std;

const double G = 0.05, SAFE = 0.004, LASER = 0.25, BURIED = 0.35, BURIED_DRILL = 0.15;
double bw, bh, nx0, nx1, ny, EDGE, TRACK, GAP, VIA, DRILL, HOLEGAP;
int W, H, L;
// Nine maps: a track's centre on layer 0..5, a laser hole's centre on top (6) or below (7), a buried hole's centre (8).
enum { TOP = 6, LOW = 7, DEEP = 8, MAPS = 9 };
const int SPAN[3][2] = {{0, 1}, {4, 5}, {1, 4}};       // layers a hole of each kind has copper on
double R[4][3];                                        // clearance between centres: item (track, laser, buried) and what is placed
struct Pad { int net, layers; double x0, y0, x1, y1, r; };
struct Hole { int kind, x, y; };
struct Net { vector<int> cells; vector<Hole> holes; vector<vector<int>> paths; };
vector<string> name;
vector<bool> plane;
vector<vector<Pad>> pads;
vector<Net> nets;
vector<int> owner[MAPS];                               // which net's pad covers this spot: 0 none, -1 several or nobody's
vector<uint16_t> used[MAPS];                           // how many routed bits of copper forbid this spot
vector<float> past[MAPS];                              // how often it was fought over
double PF = 0.5;

int at(int x, int y) { return y * W + x; }
int kindOf(int map) { return map < 6 ? 0 : map < 8 ? 1 : 2; }

void stamp(int item, int layer0, int layer1, int x, int y, int add) {
    for (int m = 0; m < MAPS; m++) {
        int a = m < 6 ? m : SPAN[m - 6][0], b = m < 6 ? m : SPAN[m - 6][1];
        if (b < layer0 || a > layer1) continue;
        double r = R[item][kindOf(m)];
        int n = int(r / G);
        for (int j = max(0, y - n); j <= min(H - 1, y + n); j++) for (int i = max(0, x - n); i <= min(W - 1, x + n); i++)
            if (hypot(i - x, j - y) * G < r) used[m][at(i, j)] += add;
    }
}
void place(int n, int add) {
    for (int c : nets[n].cells) { int l = c / (W * H), k = c % (W * H); stamp(0, l, l, k % W, k / W, add); }
    for (auto& h : nets[n].holes) stamp(h.kind == 2 ? 2 : 1, SPAN[h.kind][0], SPAN[h.kind][1], h.x, h.y, add);
}
float cost(int n, int m, int k) {
    int o = owner[m][k];
    if (o && o != n) return 1e9f;
    return (1 + past[m][k]) * (1 + float(PF) * used[m][k]);
}

vector<float> best;
vector<int> from, mark;
int now = 0;

// Two holes of one net may sit exactly on each other (filled) or 0.2 mm apart, nothing between.
bool crowded(const Hole& a, const Hole& b) {
    if (SPAN[a.kind][1] < SPAN[b.kind][0] || SPAN[b.kind][1] < SPAN[a.kind][0]) return false;
    double d = hypot(a.x - b.x, a.y - b.y) * G;
    auto drill = [](int k) { return k == 2 ? BURIED_DRILL : 0.1; };
    return d > 0 && d < (drill(a.kind) + drill(b.kind)) / 2 + 0.2 + SAFE;
}

bool route(int n) {
    Net& t = nets[n];
    t = Net();
    int A = W * H;
    vector<vector<int>> ends;
    for (auto& p : pads[n]) {
        vector<int> e;
        int k = at(int(lround((p.x0 + p.x1) / 2 / G)), int(lround((p.y0 + p.y1) / 2 / G)));
        for (int l = 0; l < L; l++) if (p.layers >> l & 1) e.push_back(l * A + k);
        ends.push_back(e);
    }
    vector<int> goal(plane[n] ? 0 : 0), tree;
    vector<char> isTree(size_t(L) * A, 0);
    auto join = [&](const vector<int>& v) { for (int c : v) if (!isTree[c]) { isTree[c] = 1; tree.push_back(c); } };
    vector<char> done(ends.size(), 0);
    if (!plane[n]) { join(ends[0]); done[0] = 1; }
    for (size_t left = ends.size() - (plane[n] ? 0 : 1); left; left--) {
        // A plane net: every pad looks for copper that already reaches the plane, or for a place to drill down to it.
        // Any other net: from the tree to the nearest pad that is not joined yet.
        now++;
        priority_queue<pair<float, int>, vector<pair<float, int>>, greater<>> q;
        auto push = [&](int c, float d, int f) { if (mark[c] != now || d < best[c]) { mark[c] = now; best[c] = d; from[c] = f; q.push({d, c}); } };
        size_t who = 0;
        vector<int> want;
        if (plane[n]) { while (done[who]) who++; for (int c : ends[who]) push(c, 0, -1); }
        else {
            for (int c : tree) push(c, 0, -1);
            for (size_t e = 0; e < ends.size(); e++) if (!done[e]) want.insert(want.end(), ends[e].begin(), ends[e].end());
            sort(want.begin(), want.end());
        }
        int end = -1, drill = -1;
        float drillCost = 1e8f;
        while (!q.empty()) {
            auto [d, u] = q.top(); q.pop();
            if (d > best[u]) continue;
            if (plane[n] ? d >= drillCost || isTree[u] : binary_search(want.begin(), want.end(), u)) { end = d >= drillCost ? drill : u; if (d < drillCost) drill = -1; break; }
            int l = u / A, k = u % A, x = k % W, y = k / W;
            for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) if ((a || b) && x + a >= 0 && x + a < W && y + b >= 0 && y + b < H) {
                float c = cost(n, l, at(x + a, y + b));
                if (c < 1e8f) push(l * A + at(x + a, y + b), d + float(G * (a && b ? 1.4142 : 1)) * c, u);
            }
            for (int h = 0; h < 3; h++) if (l >= SPAN[h][0] && l <= SPAN[h][1]) {
                float c = cost(n, 6 + h, k);
                if (c > 1e8f) continue;
                Hole hole{h, x, y};
                bool close = false;
                for (auto& o : t.holes) close = close || crowded(hole, o);
                for (int v = u, w = from[u], steps = 0; !close && w >= 0 && steps < 12; v = w, w = from[w], steps++) if (v / A != w / A) {
                    int lo = min(v / A, w / A), hi = max(v / A, w / A);
                    close = crowded(hole, {hi <= 1 ? 0 : lo >= 4 ? 1 : 2, v % A % W, v % A / W});
                }
                c = d + (h == 2 ? 0.6f : 0.35f) * c + (close ? 3 : 0);     // dear, not forbidden: a pad may have no other way
                if (h == 2 && plane[n] && c < drillCost) { drillCost = c; drill = u; }
                for (int m = SPAN[h][0]; m <= SPAN[h][1]; m++) if (m != l) push(m * A + k, c, u);
            }
        }
        if (end < 0 && drill >= 0) end = drill;
        else if (end >= 0 && plane[n] && isTree[end]) drill = -1;
        if (end < 0) { cout << "no way at all for " << name[n] << endl; return false; }
        vector<int> p;
        for (int u = end; u >= 0; u = from[u]) p.push_back(u);
        if (plane[n] && drill >= 0) t.holes.push_back({2, end % A % W, end % A / W});
        for (size_t i = 0; i + 1 < p.size(); i++) {
            int a = p[i] / A, b = p[i + 1] / A;
            if (a != b) { int lo = min(a, b), hi = max(a, b); t.holes.push_back({hi <= 1 ? 0 : lo >= 4 ? 1 : 2, p[i] % A % W, p[i] % A / W}); }
        }
        for (int c : p) if (!isTree[c]) t.cells.push_back(c);
        if (plane[n]) { done[who] = 1; join(ends[who]); }
        else for (size_t e = 0; e < ends.size(); e++) if (!done[e] && find(ends[e].begin(), ends[e].end(), end) != ends[e].end()) { done[e] = 1; join(ends[e]); break; }
        join(p);
        t.paths.push_back(p);
    }
    return true;
}
bool fights(int n) {                                   // call with the net taken off the maps
    int A = W * H;
    for (int c : nets[n].cells) if (used[c / A][c % A]) return true;
    for (auto& h : nets[n].holes) if (used[6 + h.kind][at(h.x, h.y)]) return true;
    return false;
}

int main(int argc, char** argv) {
    int seed = argc > 1 ? atoi(argv[1]) : 1, rounds = argc > 2 ? atoi(argv[2]) : 200;
    ifstream in("route/copper.txt");
    string line;
    while (getline(in, line)) {
        stringstream s(line);
        string k;
        s >> k;
        if (k == "board") s >> bw >> bh >> nx0 >> nx1 >> ny >> EDGE >> TRACK >> GAP >> VIA >> DRILL >> HOLEGAP >> L;
        else if (k == "net") { string n; s >> n; name.push_back(n); plane.push_back(n == "GND" || n == "+1V8" || n == "+1V2"); pads.emplace_back(); }
        else if (k == "P") { Pad p; double d; s >> p.net >> p.layers >> p.x0 >> p.y0 >> p.x1 >> p.y1 >> p.r >> d; pads[p.net].push_back(p); }
    }
    W = int(bw / G) + 1; H = int(bh / G) + 1;
    double half[3] = {TRACK / 2, LASER / 2, BURIED / 2};
    for (int a = 0; a < 3; a++) for (int b = 0; b < 3; b++) {
        R[a][b] = half[a] + half[b] + GAP + SAFE;
        if (a == 2) R[a][b] = max(R[a][b], BURIED_DRILL / 2 + HOLEGAP + half[b] + SAFE);
        if (b == 2) R[a][b] = max(R[a][b], BURIED_DRILL / 2 + HOLEGAP + half[a] + SAFE);
    }
    for (int m = 0; m < MAPS; m++) {
        owner[m].assign(W * H, 0); used[m].assign(W * H, 0); past[m].assign(W * H, 0);
        double e = EDGE + half[kindOf(m)] + SAFE;
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (x * G < e || y * G < e || x * G > bw - e || y * G > bh - e) owner[m][at(x, y)] = -1;
        for (size_t n = 0; n < pads.size(); n++) for (auto& p : pads[n]) {
            int mask = m < 6 ? 1 << m : (1 << SPAN[m - 6][0] | 1 << SPAN[m - 6][1]);
            if (!(p.layers & mask)) continue;
            double r = half[kindOf(m)] + GAP + SAFE;
            for (int y = max(0, int((p.y0 - r) / G)); y <= min(H - 1, int((p.y1 + r) / G) + 1); y++)
                for (int x = max(0, int((p.x0 - r) / G)); x <= min(W - 1, int((p.x1 + r) / G) + 1); x++) {
                    double dx = max({p.x0 + p.r - x * G, x * G - p.x1 + p.r, 0.0}), dy = max({p.y0 + p.r - y * G, y * G - p.y1 + p.r, 0.0});
                    int& o = owner[m][at(x, y)];
                    if (hypot(dx, dy) - p.r < r && (!n || o != int(n))) o = o || !n ? -1 : int(n);
                }
        }
    }
    best.assign(size_t(L) * W * H, 0); from = vector<int>(best.size()); mark = vector<int>(best.size(), 0);
    nets.resize(name.size());
    mt19937 rnd(seed);
    vector<int> todo;
    for (size_t n = 1; n < name.size(); n++) if (pads[n].size() > 1 || (plane[n] && pads[n].size())) todo.push_back(n);
    const auto all = todo;
    for (int turn = 1; turn <= rounds && !todo.empty(); turn++) {
        shuffle(todo.begin(), todo.end(), rnd);
        for (int n : todo) { place(n, -1); if (!route(n)) return 1; place(n, 1); }
        todo.clear();
        int spots = 0;
        for (int n : all) {
            place(n, -1);
            if (fights(n)) {
                todo.push_back(n);
                int A = W * H;
                for (int c : nets[n].cells) if (used[c / A][c % A]) { past[c / A][c % A] += 0.4f; spots++; }
                for (auto& h : nets[n].holes) if (used[6 + h.kind][at(h.x, h.y)]) { past[6 + h.kind][at(h.x, h.y)] += 0.8f; spots++; }
            }
            place(n, 1);
        }
        PF = min(PF * 1.25, 60.0);
        cout << "round " << turn << ": " << todo.size() << " nets still cross, " << spots << " spots" << endl;
    }
    cout << "still crossing:";
    for (int n : todo) cout << " " << name[n];
    cout << endl;
    ofstream out("route/closed.txt");
    out.precision(9);
    int A = W * H;
    for (int n : all) {
        for (auto& h : nets[n].holes) out << "V " << name[n] << " " << (h.kind == 0 ? 3 : h.kind == 1 ? 48 : 30) << " " << h.x * G << " " << h.y * G << " " << h.x * G << " " << h.y * G << "\n";
        for (auto& p : nets[n].paths) for (size_t k = 0; k + 1 < p.size();) {
            size_t m = k + 1;
            if (p[k] / A == p[m] / A) {
                while (m + 1 < p.size() && p[m + 1] / A == p[k] / A && p[m + 1] - p[m] == p[k + 1] - p[k]) m++;
                out << "T " << name[n] << " " << (1 << p[k] / A) << " " << p[k] % A % W * G << " " << p[k] % A / W * G << " " << p[m] % A % W * G << " " << p[m] % A / W * G << "\n";
            }
            k = m;
        }
        for (auto& p : pads[n]) {
            double x = (p.x0 + p.x1) / 2, y = (p.y0 + p.y1) / 2;
            for (int l = 0; l < L; l++) if (p.layers >> l & 1) out << "T " << name[n] << " " << (1 << l) << " " << x << " " << y << " " << lround(x / G) * G << " " << lround(y / G) * G << "\n";
        }
    }
    return todo.empty() ? 0 : 1;
}
