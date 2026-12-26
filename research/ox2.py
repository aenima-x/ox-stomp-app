import threading,queue
from uanet import *
import uanet
class Ox2(uanet.Ox):
    def __init__(s,**k):
        super().__init__(True,**k);s.q=queue.Queue();s.stop=False
        s.th=threading.Thread(target=s._rd,daemon=True);s.th.start()
    def _rd(s):
        buf=bytearray()
        while not s.stop:
            r,_,_=select.select([s.fd],[],[],0.1)
            if not r:continue
            d=os.read(s.fd,1<<16)
            if not d:time.sleep(.002);continue
            s.last=time.time();buf+=d
            while True:
                i=buf.find(0)
                if i<0:break
                f=bytes(buf[:i]);del buf[:i+1]
                if f:s.q.put(f)
    def frames(s,t):
        end=time.time()+t
        while time.time()<end:
            try:yield s.q.get(timeout=max(.01,min(.2,end-time.time())))
            except queue.Empty:pass
    def wait(s,mid,t):
        for f in s.frames(t):
            try:m=s.dec(f)
            except Exception as e:
                bad=[]
                for n,o in enumerate(range(0,len(f),255)):
                    try:cobs_dec(f[o:o+255])
                    except Exception:bad.append(n)
                return {'mid':mid,'data':None,'err':f'corrupt frame len={len(f)} blocks={len(f)//255+1} bad={bad[:6]}'}
            if m['mid']==mid:return m
        return None
