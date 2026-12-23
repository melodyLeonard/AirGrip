#!/bin/bash
# Usage: CheckContinuousZoom.sh IMG_0033.jsonl IMG_0034.jsonl [non-fan controls...]
# The source JSONL files are produced by ExtractHands.swift, not bundled.
set -euo pipefail
[[ $# -ge 2 ]] || { echo "Provide opening and closing landmark recordings"; exit 2; }
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
base="$(cd "$(dirname "$0")/.." && pwd)"
swiftc "$base"/{Gesture,Natural,Express}.swift "$base/Training/FanBench.swift" -o "$dir/bench"
python3 - "$dir" "$@" <<'PY'
import json,math,os,sys,subprocess
from pathlib import Path
tmp=Path(sys.argv[1])
def run(clip,apps):
    env=dict(os.environ,TRACE="1")
    env.pop("APPS",None)
    if apps:env["APPS"]="1"
    lines=subprocess.check_output([tmp/'bench',clip],env=env,text=True).splitlines()
    return [(float(t),int(p)) for t,p,_ in (l.split() for l in lines[:-1])]
for file,sign,expected in [(sys.argv[2],1,8),(sys.argv[3],-1,14)]:
    masked=tmp/'masked'
    with open(file) as src,masked.open("w") as out:
        for line in src:
            frame=json.loads(line)
            for p in frame['hands']:
                if math.dist(p[4][:2],p[8][:2]) < 50:p[4][2]=0
            print(json.dumps(frame),file=out)
    for clip in (file,masked):
        for apps in (False,True):
            trace=run(clip,apps)
            assert trace==run(clip,apps), "replay changed between runs"
            groups=[]
            for t,p in trace:
                assert 0 < sign*p <= 15,(file,t,p)
                if not groups or t-groups[-1][-1][0]>.32:groups.append([])
                groups[-1].append((t,p))
            assert len(groups)==expected,(file,len(groups),expected)
            assert all((len(g)==1 if apps else len(g)>3) for g in groups)
            print('Apps' if apps else 'Canvas','hidden thumb' if clip==masked else 'original',len(groups),'strokes',len(trace),'updates',sum(p for t,p in trace),'total')
for path in sys.argv[4:]:
    for apps in (False,True):
        assert not run(path,apps),('unexpected single-hand zoom',path,apps)
print('Passed',len(sys.argv)-4,'control clips in both modes')
PY
