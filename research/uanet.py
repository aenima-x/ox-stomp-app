"""Minimal UANet-over-serial client. READ-ONLY by design: only GET + gateway path registration."""
import os,sys,json,time,termios,select,glob,fcntl,struct,uuid,zlib
def _t(i):
    c=i
    if c&0x80:c^=0x89
    for _ in range(7):
        c<<=1
        if c&0x80:c^=0x89
    return c&0x7f
T=[_t(i) for i in range(256)]
def crc7(b):
    r=0
    for o in b:r=T[((r<<1)^o)&0xff]
    return r
def cobs_enc(p):
    out=bytearray([0])
    for o in [0]+list(range(253,len(p),253)):
        n=p[o:o+253];b=bytes(n)+bytes([crc7(n)+1])
        for seg in b.split(b'\0'): out.append(len(seg)+1);out+=seg
    out.append(0);return bytes(out)
def cobs_dec(f):  # f without delimiters
    out=bytearray()
    for o in range(0,len(f),255):
        b=f[o:o+255];d=bytearray();i=0
        while i<len(b):
            c=b[i];d+=b[i+1:i+c];i+=c
            if i<len(b):d.append(0)
        if d[-1]-1!=crc7(d[:-1]):raise ValueError('crc')
        out+=d[:-1]
    return bytes(out)
def vi(n):
    o=bytearray()
    while True:
        b=n&127;n>>=7
        o.append(b|(128 if n else 0))
        if not n:return bytes(o)
def fv(k,n):return vi(k<<3)+vi(n) if n else b''
def fb(k,b):return vi(k<<3|2)+vi(len(b))+b
def st(s):return fb(1,s.encode())
def parse(b):
    i=0;r={}
    def rv():
        nonlocal i
        s=v=0
        while True:
            x=b[i];i+=1;v|=(x&127)<<s;s+=7
            if x<128:return v
    while i<len(b):
        k=rv();w=k&7;k>>=3
        if w==0:r[k]=rv()
        elif w==2:n=rv();r[k]=b[i:i+n];i+=n
        elif w==5:i+=4
        elif w==1:i+=8
        else:raise ValueError('wire')
    return r
def ms(b):
    if b is None:return None
    m=parse(b)
    if 2 in m:return zlib.decompress(parse(m[2])[2]).decode()
    return m.get(1,b'').decode()
class Ox:
    def __init__(s,framed=False,verbose=False):
        s.framed=framed;s.v=verbose;s.id='mac:'+str(uuid.uuid4());s.n=0;s.buf=b'';s.ids={};s.rev={}
        port=glob.glob('/dev/cu.usbmodem*')[0]
        s.fd=os.open(port,os.O_RDWR|os.O_NOCTTY|os.O_NONBLOCK)
        a=termios.tcgetattr(s.fd);a[0]=a[1]=a[3]=0;a[2]=termios.CS8|termios.CREAD|termios.CLOCAL;a[4]=a[5]=termios.B115200
        a[6][termios.VMIN]=0;a[6][termios.VTIME]=0
        termios.tcsetattr(s.fd,termios.TCSANOW,a);termios.tcflush(s.fd,termios.TCIOFLUSH)
        fcntl.ioctl(s.fd,termios.TIOCMBIS,struct.pack('I',termios.TIOCM_DTR|termios.TIOCM_RTS))
    def raw(s,b):
        while b:
            select.select([],[s.fd],[],2);n=os.write(s.fd,b);b=b[n:]
    def frames(s,t):
        end=time.time()+t
        while time.time()<end:
            while s.buf.count(b'\0')>=2 or (s.buf and s.buf[0]!=0):
                i=s.buf.find(b'\0')
                if i<0:break
                j=s.buf.find(b'\0',i+1)
                if j<0:break
                f=s.buf[i+1:j]
                if not f: s.buf=s.buf[j:];continue
                s.buf=s.buf[j+1:];yield f
            r,_,_=select.select([s.fd],[],[],0.05)
            if r:
                d=os.read(s.fd,65536)
                if d:
                    if s.v:print('RX',d[:80].hex(' '),len(d))
                    s.buf+=d
                else:time.sleep(.01)
    def handshake(s,t=4):
        s.raw(cobs_enc(b''))
        for f in s.frames(t):
            if f==b'\x02\x01':return True
        return False
    def pkt(s,path,params,action,data=None,gw=0):
        assert action in(1,3) and (action==1 or gw),'read-only client'
        p=fb(1,path)+fb(2,params)+fv(3,action)
        if data is not None:p+=fb(4,st(json.dumps(data,separators=(',',':'))))
        p+=fv(5,gw)
        if s.framed:p=fb(1,s.id.encode())+fb(2,p)
        s.raw(cobs_enc(p))
    def dec(s,f):
        p=parse(cobs_dec(f))
        if s.framed:p=parse(p.get(3,b''))
        path=parse(p.get(1,b''));par=parse(p.get(2,b''))
        d=ms(p.get(3))
        return dict(pid=path.get(2),mid=ms(par.get(11)),data=json.loads(d) if d else None,gw=p.get(4,0),err=ms(p.get(5)))
    def wait(s,mid,t):
        for f in s.frames(t):
            try:m=s.dec(f)
            except Exception as e:
                print('decode error',e,f[:60].hex(' '));continue
            if m['mid']==mid:return m
            if s.v:print('other',m)
        return None
    def gate(s,cmd,data,t=6):
        s.n+=1;mid=f'{s.id}:{s.n}'
        s.pkt(fb(1,fb(2,st('/'))),fb(11,st(mid)),3,data,cmd);return s.wait(mid,t)
    def get(s,port,path,t=8,flat=True,recursive=False,levels=0,noinfo=False):
        k=(port,path)
        if k not in s.ids:
            r=s.gate(1,{'path':path,'port':port})
            if not r or not r['data'] or 'pathId' not in r['data']:return {'err':f'register failed: {r}','data':None}
            s.ids[k]=r['data']['pathId']
        s.n+=1;mid=f'{s.id}:{s.n}'
        par=fv(3,1)+(fv(4,1) if noinfo else b'')+fv(6,int(flat))+fv(8,int(recursive))+fb(11,st(mid))+fv(12,levels)
        s.pkt(fv(2,s.ids[k]),par,1);return s.wait(mid,t) or {'err':'timeout','data':None}
