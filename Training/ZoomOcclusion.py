"""Create landmark-only replay cases, with a simulated synchronized secondary view."""
import sys, math, json, copy
mode = sys.argv[1]
assert mode in ['single', 'spread', 'close', 'extra']
lag = int(sys.argv[2]) if len(sys.argv)>2 else 0
history = []
for i, line in enumerate(sys.stdin):
    row = json.loads(line)
    view = copy.deepcopy(row['hands'])[::-1]
    for h in view:
        for point in h:
            point[0], point[1] = point[0]*.66+20, point[1]*.66+8
    history.append(view)
    row.update(backup=history.pop(0) if len(history)>lag else [], skew=lag/30 if lag else .016)
    if mode == 'single':
        for h in row['hands']:
            if min(h[4][2],h[8][2]) >= .32 and math.dist(h[4][:2],h[8][:2]) < 65:
                h[3][2]=h[4][2]=0
            if i%7<2:
                h[20][2]=0
    elif mode == 'extra':
        if i==12 and len(row['hands']) == 1:
            other = copy.deepcopy(row['hands'][0])
            for p in other: p[0] += 420
            other[4][0] += 175
            row['hands'].append(other)
    else:
        onset=24 if mode=='spread' else 16
        offset=i-onset
        if offset in (1,3,4,11,13,15) and len(row['hands'])==2:
            a,b=row['hands']
            a[8][2]=0
            if offset<10: b[4][2]=0
            else: a[12][2]=a[16][2]=0
    print(json.dumps(row,separators=(',',':')))
