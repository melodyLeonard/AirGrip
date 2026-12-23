"""Fit gesture scale from reviewed directional clips. Last third is reserved for replay."""
import json, math, statistics, sys
def section(path,sign):
    rows=[json.loads(x) for x in open(path)]
    split=rows[-1]['t']*2/3
    strokes=[]; last=None; current=[]
    for r in rows:
        if r['t']>=split: break
        h=r['hands']
        if len(h)!=2 or any(p[i][2]<.32 for p in h for i in [0,9]):continue
        a,b=sorted(h,key=lambda p:p[9][0])
        dist=lambda p,q:math.dist(p[:2],q[:2])
        span=.42*(dist(a[0],a[9])+dist(b[0],b[9]))
        length=dist(a[9],b[9])
        if span<32 or length<1.54*span:continue
        if last:
            t,d,lx,rx=last
            if r['t']-t<.11 and (length-d)*sign>.025*span and min((lx-a[9][0])*sign,(b[9][0]-rx)*sign)>-.03*span:
                if current and t-current[-1][0]>.12:
                    strokes.append(current);current=[]
                current.append((r['t'],abs(math.log(length/d)),(length-d)*sign/span))
        last=r['t'],length,a[9][0],b[9][0]
    strokes.append(current)
    travel=[sum(x[1] for x in s) for s in strokes if len(s)>=4 and sum(x[2] for x in s)>1]
    print(path.split('/')[-1],len(travel),'strokes, median log separation change',round(statistics.median(travel),4))
    return statistics.median(travel)
if __name__=='__main__':
    # Match both directions to the same target command distance per typical gesture.
    for name,sign in [('zoom',1),('out',-1)]:
        typical=section(sys.argv[1]+'/'+name,sign)
        print('pixels per log unit',round(320/typical))
