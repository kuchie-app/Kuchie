"""Summarise a recorder JSONL: per-screen and per-transition frame stats + Dart memory.
Usage: python3 -I analyze.py run.jsonl [budget_ms]
"""
import json, re, sys

path = sys.argv[1]
budget = float(sys.argv[2]) if len(sys.argv) > 2 else 16.7
events = [json.loads(l) for l in open(path) if l.strip()]

def norm(loc):
    loc = re.sub(r'/\d+', '/:id', loc or '?')
    return loc

def pct(vals, p):
    if not vals: return 0.0
    v = sorted(vals); k = min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))
    return v[k]

route = 'start'; route_wall = None; prev_route = None
screen, trans = {}, {}
mems = []
TRANS_US = 700_000
for e in events:
    t = e['type']
    if t == 'route':
        new = norm(e['loc'])
        if new != route:
            prev_route, route, route_wall = route, new, e['wall']
    elif t == 'mem':
        mems.append((e['wall'], (e.get('heap') or 0) + (e.get('ext') or 0), e.get('heap') or 0, e.get('ext') or 0))
    elif t == 'frame':
        f = (e['elapsed'] / 1000, e['build'] / 1000, e['raster'] / 1000)
        if route_wall is not None and e['wall'] - route_wall < TRANS_US:
            key = f'{prev_route} -> {route}'
            trans.setdefault(key, []).append(f)
        else:
            screen.setdefault(route, []).append(f)

def report(title, groups):
    print(f'\n== {title} (budget {budget} ms) ==')
    print(f"{'':48s} {'frames':>6s} {'p50':>6s} {'p90':>6s} {'p99':>6s} {'max':>6s} {'jank%':>6s} {'build90':>7s} {'rast90':>7s}")
    rows = []
    for k, fs in groups.items():
        tot = [f[0] for f in fs]; b = [f[1] for f in fs]; r = [f[2] for f in fs]
        jank = 100 * sum(1 for x in tot if x > budget) / len(tot)
        rows.append((jank, k, len(fs), pct(tot, 50), pct(tot, 90), pct(tot, 99), max(tot), pct(b, 90), pct(r, 90)))
    for jank, k, n, p50, p90, p99, mx, b90, r90 in sorted(rows, key=lambda x: -x[0]):
        if n < 5: continue
        print(f'{k[:48]:48s} {n:6d} {p50:6.1f} {p90:6.1f} {p99:6.1f} {mx:6.0f} {jank:6.1f} {b90:7.1f} {r90:7.1f}')

allf = [f for fs in list(screen.values()) + list(trans.values()) for f in fs]
if allf:
    tot = [f[0] for f in allf]
    print(f'ALL: {len(allf)} frames, p50 {pct(tot,50):.1f} ms, p90 {pct(tot,90):.1f}, p99 {pct(tot,99):.1f}, '
          f'jank {100*sum(1 for x in tot if x>budget)/len(tot):.1f}%, '
          f'build p90 {pct([f[1] for f in allf],90):.1f}, raster p90 {pct([f[2] for f in allf],90):.1f}')
report('Steady on screen (scroll, animations)', screen)
report('Transitions (first 700 ms after a route change)', trans)
if mems:
    mb = lambda x: x / 1048576
    print(f"\nDart memory: heap+external peak {mb(max(m[1] for m in mems)):.0f} MB, "
          f"heap peak {mb(max(m[2] for m in mems)):.0f} MB, external (images etc.) peak {mb(max(m[3] for m in mems)):.0f} MB, "
          f"end {mb(mems[-1][1]):.0f} MB")
