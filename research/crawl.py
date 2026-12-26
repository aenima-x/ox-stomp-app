import sys,json;sys.path.insert(0,sys.argv[1])
from ox2 import *
t0=time.time();o=Ox2();o.handshake(2);o.gate(4,{'deflate':True},t=2)
nodes={};errs={}
def crawl(root,budget,maxd=12):
    s=time.time();stack=[(root,0)]
    while stack and time.time()-s<budget:
        p,d=stack.pop();r=o.get(4718,p,t=3)
        if r['data'] is None:errs[p]=r['err'];continue
        nodes[p]=r['data'].get('properties',{}) if isinstance(r['data'],dict) else r['data']
        if d<maxd and isinstance(r['data'],dict):stack+=[(p+'/'+c['path'],d+1) for c in r['data'].get('children') or []]
    print(root,'nodes',len(nodes),'pending',len(stack),'errs',len(errs),round(time.time()-t0,1),'s',flush=True)
dev='/devices/'+o.get(4718,'/devices')['data']['children'][0]['path']
crawl(dev,25);crawl('/presets',25,4)
json.dump(nodes,open('nodes.json','w'),indent=0,ensure_ascii=False);print('errors',list(errs.items())[:5])
import collections
print(collections.Counter(v.get('type') for v in nodes.values() if isinstance(v,dict)).most_common(25))
print('\n== effects loaded ==')
for p,v in sorted(nodes.items()):
    if isinstance(v,dict) and p.startswith(dev) and '/effects/' in p and p.count('/')==p[:p.index('/effects/')].count('/')+2:
        q={k:x for k,x in v.items() if x not in(None,'',False) and k in('name','plugin_name','plugin_id','plugin','enabled','preset_name','bypass','power','type')}
        if len(q)>1:print(p.replace(dev,''),q)
print('\n== presets ==')
ps=[(p,v) for p,v in nodes.items() if p.startswith('/presets/') and isinstance(v,dict) and v.get('name')]
print(len(ps));[print(p[:90],v.get('name'),v.get('type')) for p,v in ps[:14]]
