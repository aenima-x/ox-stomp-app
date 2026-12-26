"""Reversible selector probe. Never touches preset save/delete, system or registration paths."""
import sys,json,subprocess;sys.path.insert(0,sys.argv[1])
from ox2 import *
n=json.load(open(sys.argv[1]+'/nodes.json'));dev=next(p for p,v in n.items() if v.get('type')=='device');ES='/panel/emperor_state'
CT=[p for p,v in n.items() if p.startswith(dev) and v.get('type') in('effect_control','output_control','bus_control','track_control')]
OKS={'current_cab_selection','current_mic1_selection','current_mic2_selection','current_room_mic_selection','current_rig_index','current_rig_set_index','bypassed_reverb','bypassed_delay','bypassed'}
nm={p.split('/')[-1]:v['name'] for p,v in n.items() if v.get('type') in('bus','track')}
def short(p):
    q=p[len(dev)+1:].split('/');return nm.get(q[1],q[1])+'/'+'/'.join(x for x in q[2:] if x!='controls')
class W(Ox2):
    def set(s,port,path,val,t=2):
        assert (port==4715 and path.startswith(ES+'/') and path.split('/')[-1] in OKS) or (port==4718 and path[:-17] in CT and path.endswith('/normalized_value')),path
        k=(port,path)
        if k not in s.ids:s.ids[k]=s.gate(1,{'path':path,'port':port},t=2)['data']['pathId']
        s.n+=1;mid=f'{s.id}:{s.n}'
        s.raw(cobs_enc(fb(1,s.id.encode())+fb(2,fb(1,fv(2,s.ids[k]))+fb(2,fb(10,st('set_command'))+fb(11,st(mid)))+fv(3,2)+fb(4,st(json.dumps(val))))))
        r=s.wait(mid,t);return (r or {}).get('err') or (r or {}).get('data')
t0=time.time();o=W();o.handshake(2);o.gate(4,{'deflate':True},t=2)
def snap():
    d={}
    for p in CT:
        r=o.get(4718,p,t=2)['data']
        if r:d[p]=(r['properties'].get('normalized_value'),r['properties'].get('string_value'))
    e=o.get(4715,ES,t=2)['data']['properties'];return d,{k:v for k,v in e.items() if k not in('midi_cc_map','rig_sets','midi_pc_map')}
def diff(a,b,lim=14):
    x=[f'{short(p)}: {a[0][p][1]}→{b[0].get(p,(0,"?"))[1]}' for p in a[0] if a[0][p]!=b[0].get(p)]
    y=[f'ES.{k}: {a[1][k]}→{b[1].get(k)}' for k in a[1] if a[1][k]!=b[1].get(k) and k!='last_preset_uid']
    return len(x),x[:lim],y
A=snap();print('controls',len(A[0]),round(time.time()-t0,1),'s')
def raw(port,path,action,data=None,par=b'',t=2):
    k=(port,path)
    if action==3:assert path=='/presets/devices/ox-stomp/load'
    if k not in o.ids:o.ids[k]=o.gate(1,{'path':path,'port':port},t=2)['data']['pathId']
    o.n+=1;mid=f'{o.id}:{o.n}'
    o.raw(cobs_enc(fb(1,o.id.encode())+fb(2,fb(1,fv(2,o.ids[k]))+fb(2,par+fb(11,st(mid)))+fv(3,action)+(fb(4,st(json.dumps(data))) if data is not None else b''))))
    r=o.wait(mid,t) or {'err':'timeout'};return r.get('err') or r.get('data')
def fix():
    b=snap()
    for p in A[0]:
        if A[0][p]!=b[0].get(p) and A[0][p][0] is not None:o.set(4718,p+'/normalized_value',A[0][p][0])
def rep(label,r,lim=6):
    time.sleep(.6);c,x,y=diff(A,snap(),lim);print(f'\n# {label} -> {r}\n changed {c}');[print('  ',i) for i in x+y]
E_=lambda k,v:o.set(4715,ES+'/'+k,v)
D=dev.split('/')[-1]
def vs():
    now=snap();return [f"{short(p)}: {n[p].get('string_value')}→{now[0][p][1]}" for p in CT if n[p].get('normalized_value') is not None and abs(n[p]['normalized_value']-now[0][p][0])>1e-4],now[1]['bypassed']
if '--restore' in sys.argv: # reload the original rig and re-apply bypass
    print('load',raw(4718,'/presets/devices/ox-stomp/load',3,{'session_uid':D,'preset_uid':'c15aedc889e6486a9427e32c72652787'}));time.sleep(.8)
    E_('bypassed',False);time.sleep(.4);E_('bypassed',True);time.sleep(.5)
d,b=vs();print('pedal vs original snapshot: differences',len(d),d[:12],'bypassed',b,round(time.time()-t0,1),'s')
