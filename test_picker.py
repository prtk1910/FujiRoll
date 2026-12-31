import server as s,tempfile,urllib.request as u,json,time
with tempfile.TemporaryDirectory() as d:
 s.root=s.photos=s.Path(d)
 s.stop=s.root/'.fuji-roll-stop'
 p=s.root/'pull'
 p.write_text("""#!/bin/sh
echo 'Photo 20261227_DSCF1_JPG.jpg' >&2
echo 'Photo 20261230_DSCF2_JPG.jpg' >&2
echo Ready >&2
while read f && test -n "$f"; do touch "$f"; done
exit 0
""")
 p.chmod(0o700)
 h=s.http.ThreadingHTTPServer(('127.0.0.1',0),s.Handler)
 s.threading.Thread(target=h.serve_forever,daemon=True).start()
 url='http://127.0.0.1:'+str(h.server_port)+s.key
 def post(action,names=[]):
  u.urlopen(u.Request(url+action,data=json.dumps(names).encode(),headers={'X-Import':'1'}))
 def wait(phase):
  for _ in range(100):
   state=json.load(u.urlopen(url+'state'))
   if state[1]==phase:return state
   time.sleep(.03)
  raise Exception(state)
 post('scan')
 _,_,items,saved=wait('ready')
 assert not saved and len(items)==2
 post('save',items[1:])
 assert wait('idle')[3]==items[1:]
 post('scan')
 wait('ready')
 post('stop')
 assert wait('idle')[3]==items[1:]
 print('Picker tests passed')
