"""Mix a fixed second hand from the same recording into a one-hand replay."""
import json, sys, math
frames = [json.loads(l) for l in open(sys.argv[1])]
def span(p):
    return max(.84 * math.dist(p[0][:2],p[9][:2]), math.dist(p[5][:2],p[17][:2]))
def opened(p):
    return min(p[i][2] for i in [0,4,8,9,5,17])>.4 and p[0][1]-p[9][1]>.7*span(p) and math.dist(p[4][:2],p[8][:2])>1.2*span(p)
p=next(h for f in frames for h in f['hands'] if opened(h))
s=span(p)
rest=[[x+4*s,y+2.8*s,c] for x,y,c in p]
for i,f in enumerate(frames):
    if len(f['hands'])==1:
        f['hands'].insert(i%2,rest)
    print(json.dumps(f))
