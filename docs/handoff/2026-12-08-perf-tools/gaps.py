"""Gaps between consecutive Flutter frame starts during activity bursts.
A burst = frames whose starts are < 200 ms apart. For each burst: duration,
frames, fps, share of gaps >= 25 ms (missed vsync), max gap, worst frame elapsed,
and the nearest route event."""
import json, sys
ev=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]
fr=sorted([e for e in ev if e['type']=='frame'], key=lambda e:e['startTime'])
routes=[e for e in ev if e['type']=='route']
bursts=[]; cur=[fr[0]]
for a,b in zip(fr,fr[1:]):
    if b['startTime']-a['startTime']<200_000: cur.append(b)
    else: bursts.append(cur); cur=[b]
bursts.append(cur)
t0=fr[0]['startTime']; w0=fr[0]['wall']
allg=[];allmiss=0
print(f"{'t(s)':>6} {'dur':>5} {'frm':>4} {'fps':>4} {'miss%':>5} {'maxgap':>6} {'maxel':>5} route")
for b in bursts:
    if len(b)<15: continue
    g=[(y['startTime']-x['startTime'])/1000 for x,y in zip(b,b[1:])]
    dur=(b[-1]['startTime']-b[0]['startTime'])/1e6
    miss=sum(1 for x in g if x>=25)
    allg+=g; allmiss+=miss
    wb=b[0]['wall']; near=[r['loc'] for r in routes if wb-300_000<=r['wall']<=b[-1]['wall']]
    print(f"{(b[0]['startTime']-t0)/1e6:6.1f} {dur:5.2f} {len(b):4d} {len(b)/dur if dur else 0:4.0f} {100*miss/len(g):5.1f} {max(g):6.0f} {max(x['elapsed'] for x in b)/1000:5.1f} {','.join(sorted(set(near)))}")
print(f"\nALL bursts: gaps {len(allg)}, missed-vsync gaps {100*allmiss/len(allg):.1f}%")
