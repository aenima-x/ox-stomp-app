"""Reversible write test: may ONLY write normalized_value of the plate reverb Mix control."""
import sys,json;sys.path.insert(0,sys.argv[1])
from ox2 import *
n=json.load(open(sys.argv[1]+'/nodes.json'))
dev=next(p for p,v in n.items() if v.get('type')=='device');base=next(p for p,v in n.items() if v.get('type')=='bus' and v.get('name')=='MASTER')+'/effects/effect_3/controls/'
c=[p for p,v in n.items() if p.startswith(base) and v.get('name')=='Mix'];assert len(c)==1,c
CTL=c[0];W=CTL+'/normalized_value';print('control',CTL.split('/effects/')[1])
class T(Ox2):
    ev=[]
    def dec(s,f):
        m=super().dec(f)
        if m['mid'] is None or not m['mid'].startswith(s.id) or m['pid'] is not None and m['mid']!=getattr(s,'cur',None):s.ev.append((round(time.time()-t0,3),m))
        return m
    def reg(s,path):
        k=(4718,path)
        if k not in s.ids:s.ids[k]=s.gate(1,{'path':path,'port':4718},t=3)['data']['pathId']
        return s.ids[k]
    def act(s,path,action,data=None,cmd=None,t=2):
        assert (action==2 and path==W) or action in(4,5),'write not allowed'
        i=s.reg(path);s.n+=1;mid=s.cur=f'{s.id}:{s.n}'
        par=(fb(10,st(cmd)) if cmd else b'')+fb(11,st(mid))
        p=fb(1,fv(2,i))+fb(2,par)+fv(3,action)+(fb(4,st(json.dumps(data))) if data is not None else b'')
        s.raw(cobs_enc(fb(1,s.id.encode())+fb(2,p)));return s.wait(mid,t)
t0=time.time();o=T();print('hs',o.handshake(2),bool(o.gate(4,{'deflate':True},t=2)))
def rd():
    d=o.get(4718,CTL,t=3)['data']['properties'];return {k:d[k] for k in('value','real_value','normalized_value','string_value')}
def pan():return {k:o.get(4715,'/panel/emperor_state/'+k+'/value' if 0 else '/panel/emperor_state/'+k,t=2)['data'] for k in('current_preset_modified','bypassed_reverb','current_rig_index')}
orig=rd();print('BEFORE',orig,pan())
new=round(orig['normalized_value']+.05,4);assert 0<=new<=.4,new
print('subscribe ->',o.act(CTL,4))
try:
    r=o.act(W,2,new,'set_command');print('SET',new,'->',r);time.sleep(.4);print('DURING',rd(),pan())
finally:
    r=o.act(W,2,orig['normalized_value'],'set_command');print('RESTORE ->',r);time.sleep(.4);end=rd();print('AFTER',end,pan());print('RESTORED OK' if end==orig else 'MISMATCH')
    list(o.frames(.5));print('unsubscribe',bool(o.act(CTL,5)))
print('events',len(o.ev));[print(e) for e in o.ev[:12]];print('elapsed',round(time.time()-t0,1))
