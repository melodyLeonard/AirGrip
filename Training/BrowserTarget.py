"""Local Chrome measurement page. Run in the BrowserCheck data directory."""
import json,secrets,time,subprocess,sys,tempfile
from pathlib import Path
from http.server import HTTPServer, BaseHTTPRequestHandler
token='/'+secrets.token_hex(12)
title='AirGrip Local Check '+secrets.token_hex(5)
Path('title').write_text(title)
page="""<!doctype html><meta charset=utf-8><title>TITLE</title>
<style>
body{margin:0;color:#eff7ff;font:21px system-ui;background:#102434;overscroll-behavior:none}
main{width:200000px;height:200000px;background-image:linear-gradient(#547587 1px,transparent 1px),linear-gradient(90deg,#547587 1px,transparent 1px);background-size:80px 80px}
section{position:fixed;top:50%;left:50%;transform:translate(-50%,-50%);width:70%;padding:36px;border-radius:20px;background:#102434ed;box-shadow:0 10px 50px #0019;text-align:center}
strong{color:#77decb;letter-spacing:.12em;font-size:16px}h1{font-size:31px}p{color:#bcd4ea}output{font:19px ui-monospace,monospace}
</style><main></main><section><strong>AIRGRIP · CHROME CHECK</strong><h1>Preparing saved gestures</h1><output></output><p>No gestures needed. Keep this window in front.<br>Press Esc to stop.</p></section>
<script>
let id='',z=0,events=[],x=0,y=0,grid=document.querySelector('main')
function report(...row){events.push([Date.now(),id,...row])}
function show(){document.querySelector('output').textContent='X '+Math.round(scrollX-x)+' · Y '+Math.round(scrollY-y)+' · Zoom '+Math.round(100*Math.exp(z))+'%'}
addEventListener('wheel',e=>{
 report('w',e.deltaX,e.deltaY,+e.metaKey,+e.ctrlKey,+e.isTrusted)
 if(e.metaKey || e.ctrlKey){e.preventDefault();z=Math.max(-3,Math.min(3,z-e.deltaY*.002));grid.style.backgroundSize=(80*Math.exp(z))+'px '+(80*Math.exp(z))+'px';report('scale',z);show()}
},{passive:false})
addEventListener('scroll',()=>{report('s',scrollX-x,scrollY-y);show()})
addEventListener('resize',()=>report('resize',innerWidth,innerHeight,devicePixelRatio))
addEventListener('blur',()=>report('blur'))
async function poll(){
 try{
 const r=await fetch(location.pathname,{method:'POST',body:JSON.stringify(events.splice(0))})
 const next=await r.text()
 if(next!=id){
 id=next;z=0;grid.style.backgroundSize='80px 80px';scrollTo(100000,100000);x=scrollX;y=scrollY;show()
 const [v,c,i]=id.split(' · ')
 document.querySelector('h1').textContent='Motion '+v+' · '+(['One-hand zoom','Spread both hands','Bring hands together','Pan left','Pan right','Palm pan right','Scroll up','Scroll down','Swipe up','Horizontal tosses','Downward toss','Drag and release','Toss down','Toss up','Still hand','Grab and release','Index scroll','Scroll to grab','Paired zoom','Zoom to scroll','Fast switches','Release and rest','Finger scroll'][+i]||'Ready')
 report('start',innerWidth,innerHeight,devicePixelRatio)
 }
 }catch{}
 setTimeout(poll,70)
}poll()
</script>""".replace('TITLE',title)
class Server(BaseHTTPRequestHandler):
 def log_message(self,*_):pass
 def respond(self,data,mime='text/plain'):
  b=data.encode();self.send_response(200);self.send_header('Content-Type',mime+'; charset=utf-8');self.send_header('Cache-Control','no-store');self.send_header('Content-Length',str(len(b)));self.end_headers();self.wfile.write(b)
 def do_GET(self):
  if self.path!=token:return self.send_error(404)
  self.respond(page,'text/html')
 def do_POST(self):
  size=int(self.headers.get('Content-Length',0))
  if self.path!=token or not 0<size<131072:return self.send_error(400)
  for row in json.loads(self.rfile.read(size)):print(json.dumps(row),flush=True)
  self.respond(Path('case').read_text() if Path('case').exists() else '')
srv=HTTPServer(('127.0.0.1',0),Server);srv.timeout=.3
url='http://127.0.0.1:'+str(srv.server_port)+token
Path('url').write_text(url)
with tempfile.TemporaryDirectory(prefix="AirGripChrome") as profile:
 proc=subprocess.Popen(['/Applications/Google Chrome.app/Contents/MacOS/Google Chrome','--user-data-dir='+profile,'--no-first-run','--no-default-browser-check','--disable-background-networking','--window-size=860,620','--app='+url],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
 Path('ready').write_text(str(proc.pid))
 end=time.monotonic()+600
 try:
  while time.monotonic()<end and proc.poll() is None and not Path('stop').exists():srv.handle_request()
 finally:
  if proc.poll() is None:proc.terminate();proc.wait(timeout=8)
