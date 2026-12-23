import json,collections,re,sys,math
from pathlib import Path
rows=collections.defaultdict(list)
for line in Path('events').read_text().splitlines():
 t,id,*v=json.loads(line)
 if id:rows[id].append((t,v))
print('case | trusted wheels | zoom + / - | scale min/max % | scroll X+ / X- | Y+ / Y- | largest gap ms')
for id,items in rows.items():
 wheel=[(t,v) for t,v in items if v[0]=='w']
 scale=[100]+[100*math.exp(v[1]) for t,v in items if v[0]=='scale']
 scroll=[(0,0)]+[v[1:] for t,v in items if v[0]=='s']
 dx,dy=([b[i]-a[i] for a,b in zip(scroll,scroll[1:])] for i in range(2))
 zoom=[-v[2] for t,v in wheel if v[3] or v[4]]
 def dist(d):return tuple(round(sum(max(0,k*x) for x in d)) for k in (1,-1))
 gaps=[b[0]-a[0] for a,b in zip(wheel,wheel[1:])]
 print(id,'|',sum(v[5] for _,v in wheel),'|',dist(zoom),'|',round(min(scale)),round(max(scale)),'|',dist(dx),'|',dist(dy),'|',max(gaps,default=0))
print('Window outcomes')
for line in Path('runner.log').read_text().splitlines():
 if any(x in line for x in ['finish','stopped','error','waiting']):print(line)
