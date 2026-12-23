"""Temporary loopback scroll test. No browser or camera permissions required."""
import json, secrets, time
from http.server import HTTPServer, BaseHTTPRequestHandler

token = '/' + secrets.token_hex(12)
page = """<!doctype html><meta charset="utf-8"><title>AirGrip • Scroll check</title>
<style>
body{margin:0;background:#10212b;color:#f0f7f7;font:24px system-ui;overscroll-behavior:none}
section{height:240px;border-top:1px solid #65858f;display:flex;align-items:center;justify-content:space-between;padding:0 6vw;font:500 44px ui-monospace,monospace}
section:nth-child(2n){background:#163846}
article{position:fixed;top:50%;left:50%;transform:translate(-50%,-50%);background:#f4fbf9;color:#132e35;padding:36px 48px;border-radius:24px;text-align:center;box-shadow:0 10px 50px #001a}
strong{font-size:18px;letter-spacing:3px;color:#23665f} h1{font-size:34px;margin:16px 0}
p{line-height:1.5;margin:8px auto}output{display:block;margin-top:20px;color:#14675a;font-weight:600}
</style><main></main><article><strong>AIRGRIP &nbsp; / &nbsp; MOTION 9</strong>
<h1>Scroll with your index finger</h1><p>Keep the pointer over this page.<br>Move up slowly, then flick up.<br>Pause for two seconds. Repeat downward.</p>
<output>Ready</output></article>
<script>
const root=document.querySelector('main'), out=document.querySelector('output');
for(let i=-100;i<=100;i++)root.insertAdjacentHTML('beforeend','<section><span>'+i+'</span><span>'+i+'</span></section>');
scrollTo(0,(root.offsetHeight-innerHeight)/2);
let y=scrollY,events=[],up=0,down=0;
addEventListener('scroll',()=>{let d=scrollY-y;y=scrollY;if(!d)return;
events.push([Math.round(performance.now()),Math.round(d)]);
up+=Math.max(0,d);down+=Math.max(0,-d);
out.textContent='Page ↑ '+Math.round(up)+' px   ·   Page ↓ '+Math.round(down)+' px'});
setInterval(()=>{if(events.length)fetch(location.pathname,{method:'POST',body:JSON.stringify(events.splice(0)),keepalive:true}).catch(()=>{})},300);
</script>"""
class Check(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_GET(self):
        if self.path != token: return self.send_error(404)
        self.send_response(200)
        self.send_header('Content-Type','text/html; charset=utf-8')
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        self.wfile.write(page.encode())
    def do_POST(self):
        size=int(self.headers.get('Content-Length',0))
        if self.path!=token or not 0<size<8192:return self.send_error(400)
        for t,d in json.loads(self.rfile.read(size)):
            if type(t)==type(d)==int: print(t,d,flush=True)
        self.send_response(204);self.end_headers()
server=HTTPServer(('127.0.0.1',0),Check)
server.timeout=1
print('http://127.0.0.1:'+str(server.server_port)+token,flush=True)
deadline=time.monotonic()+300
while time.monotonic()<deadline:server.handle_request()
