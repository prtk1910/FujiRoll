import http.server as http, subprocess as sp, threading, secrets, json, re, shutil, socket, sys
from pathlib import Path
root=Path(__file__).resolve().parent
config=root/'destination.json'
photos=root/'Photos'
photos.mkdir(exist_ok=True)
key='/'+secrets.token_urlsafe(22)+'/'
lock=threading.Lock()
status='Connect to browse your card'
phase='idle'
catalog=[]
proc=None
guard=threading.RLock()
if config.exists(): photos=Path(json.loads(config.read_text()))
def destination(folder):
 global photos,thumbs,stop
 photos=folder
 thumbs=photos/'.fuji-roll-thumbs'
 stop=photos/'.fuji-roll-stop'
destination(photos)
def choose():
 result=sp.run(['osascript','-e','tell application "Finder" to activate','-e','tell application "Finder" to return POSIX path of (choose folder with prompt "Import Fuji Roll photos into this folder")'],capture_output=True,text=True)
 if result.returncode:
  if '-128' in result.stderr: return
  raise OSError(result.stderr)
 folder=Path(result.stdout.rstrip('\n'))
 if not folder.is_dir(): raise OSError('Folder unavailable')
 import tempfile
 with tempfile.NamedTemporaryFile(dir=folder): pass
 tmp=config.with_suffix('.tmp')
 tmp.write_text(json.dumps(str(folder)))
 tmp.replace(config)
 destination(folder)
def imported(name):
 return re.fullmatch(r'[\w-]+_(?:JPG\.jpg|RAF\.raf)',name,re.I) and not (photos/name).is_symlink()

def sync():
 global status,phase,proc
 try:
  before=sum(imported(p.name) is True for p in photos.glob('*'))
  with open(root/'transfer.log','w') as log:
   with sp.Popen([root/'pull'],cwd=photos,stdin=sp.PIPE,stdout=log,stderr=sp.PIPE,text=True) as p:
    proc=p
    timer=threading.Timer(1800,p.kill)
    timer.start()
    try:
     for line in p.stderr:
      log.write(line)
      with guard:
       if line.startswith('Photo '): catalog.append(line.split()[1])
       if phase=='stopping':
        if line.startswith('Ready'): p.stdin.write('\n'); p.stdin.flush()
        continue
       if line.startswith('Checking'): status=line.strip()
       if line.startswith('Ready'):
        phase='ready'
        status='Choose a day or tap individual photos'
       if line.startswith('Saving'): status=line.strip()
     rc=p.wait()
    finally: timer.cancel()
  n=sum(imported(p.name) is True for p in photos.glob('*'))-before
  status=f'{n} new files imported' if not rc else {2:'Cannot reach camera. Join its Wi-Fi and retry.',3:'Pairing failed. Restart Wireless Communication and accept FujiRoll.'}.get(rc,f'Import interrupted ({rc}). {n} saved. Reconnect and retry.')
 except Exception as e: status=str(e)
 finally:
  with guard:
   if phase=='stopping': status='Stopped. Completed photos kept.'
   phase='idle'
   proc=None
   lock.release()
class Handler(http.BaseHTTPRequestHandler):
 def log_message(self,*args): pass
 def send(self,data,mime='application/json'):
  self.send_response(200)
  self.send_header('Content-Type',mime)
  self.send_header('Cache-Control','no-store')
  self.send_header('Referrer-Policy','no-referrer')
  self.send_header('Content-Length',str(len(data)))
  self.end_headers()
  self.wfile.write(data)
 def do_GET(self):
  if not self.path.startswith(key): return self.send_error(404)
  name=self.path[len(key):]
  if not name: return self.send((root/'index.html').read_bytes(),'text/html; charset=utf-8')
  if name=='folder': return self.send(json.dumps(str(photos) if self.client_address[0]=='127.0.0.1' else None).encode())
  if name=='state': return self.send(json.dumps([status,phase,catalog,sorted([p.name for p in photos.glob('*') if imported(p.name)],reverse=True)]).encode())
  if name.startswith('thumb/') and re.fullmatch(r'[\w-]+\.(?:jpg|raf)',name[6:]) and (thumbs/name[6:]).is_file():
   return self.send((thumbs/name[6:]).read_bytes(),'image/jpeg')
  if imported(name) and (photos/name).is_file(): return self.send((photos/name).read_bytes(),'application/octet-stream' if name.endswith('.raf') else 'image/jpeg')
  self.send_error(404)
 def do_POST(self):
  global status,phase
  if self.headers.get('X-Import')!='1': return self.send_error(403)
  with guard:
   if self.path==key+'folder' and phase=='idle' and self.client_address[0]=='127.0.0.1':
    try: choose()
    except OSError as e: return self.send_error(400,'Cannot use destination')
   elif self.path==key+'scan' and phase=='idle':
    try: thumbs.mkdir(exist_ok=True)
    except OSError:
     status='Destination unavailable. Choose another folder.'
     return self.send(b'{}')
    stop.unlink(missing_ok=True)
    lock.acquire()
    catalog.clear()
    phase='scan'
    status='Connecting… Accept FujiRoll on the camera'
    threading.Thread(target=sync,daemon=True).start()
   elif self.path==key+'stop' and phase!='idle':
    stop.touch()
    if phase=='ready':
     proc.stdin.write('\n'); proc.stdin.flush()
    phase='stopping'
    status='Stopping after current file…'
   elif self.path==key+'save' and phase=='ready':
    try:
     names=json.loads(self.rfile.read(min(2000000,int(self.headers.get('Content-Length','0')))))
     if not isinstance(names,list) or not names or not set(names)<=set(catalog): raise ValueError
    except (ValueError,TypeError): return self.send_error(400)
    phase='saving'
    status='Importing selection…'
    stream=proc.stdin
    def submit():
     try:
      stream.write('\n'.join(dict.fromkeys(names))+'\n\n')
      stream.flush()
     except (OSError,ValueError): pass
    threading.Thread(target=submit,daemon=True).start()
   else: return self.send_error(409)
  self.send(b'{}')
if __name__=='__main__':
 share='--share' in sys.argv
 server=http.ThreadingHTTPServer(('0.0.0.0' if share else '127.0.0.1',8787),Handler)
 url='http://127.0.0.1:8787'+key
 print(url,flush=True)
 if share: print('iPhone: http://'+socket.gethostname().split('.')[0]+'.local:8787'+key,flush=True)
 if '--open' in sys.argv: sp.run(['open',url])
 server.serve_forever()
