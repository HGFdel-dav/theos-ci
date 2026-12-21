#!/usr/bin/env python3
"""Offline strict v2 evidence reassembler. Never access a device or discard pieces."""
import json, math, re, pathlib
class InvalidEvidence(ValueError): pass
def need(ok, why):
    if not ok: raise InvalidEvidence(why)
def uint(n, minimum=0): return type(n) is int and n>=minimum
def unique(pairs):
    out={}
    for k,v in pairs:
        need(k not in out,'duplicate JSON key');out[k]=v
    return out
def finite(x):
    if isinstance(x,float): need(math.isfinite(x),'nonfinite')
    elif isinstance(x,dict):
        for v in x.values(): finite(v)
    elif isinstance(x,list):
        for v in x: finite(v)
def decode(raw):
    need(0<len(raw)<=65536,'size')
    try: d=json.loads(raw,object_pairs_hook=unique,parse_constant=lambda x: (_ for _ in ()).throw(InvalidEvidence('nonfinite')))
    except (ValueError,UnicodeError,RecursionError) as e: raise InvalidEvidence('malformed JSON') from e
    finite(d);need(type(d) is dict,'object')
    need(d.get('schema')=='live-preview-carrier-evidence-2','schema')
    need(isinstance(d.get('version'),str) and re.fullmatch(r'[0-9]+(?:\.[0-9]+){1,3}',d['version']),'version')
    need(uint(d.get('pid'),1) and isinstance(d.get('session'),str),'pid/session')
    need(re.fullmatch(r'p'+str(d['pid'])+r'-[0-9]{1,20}',d['session']),'session')
    need(uint(d.get('record'),1) and uint(d.get('part')) and uint(d.get('parts'),1),'number')
    need(1<=d['parts']<=4 and d['part']<d['parts'],'part-range')
    need(d.get('content_identity_known') is False,'identity-not-proven')
    need(d.get('kind') in ('tree','touch','hits','action'),'kind')
    for k in ('captured','mono'):
        need(type(d.get(k)) in (int,float) and d[k]>0,'time')
    if d['kind']=='tree':
        need(uint(d.get('node_count'),1) and d['node_count']<=256,'node-count')
        need(d['parts']==(d['node_count']+63)//64,'tree-parts')
        need(d.get('limit')==256 and uint(d.get('page_id'),1) and uint(d.get('root_id'),1),'tree-binding')
        need(type(d.get('truncated')) is bool and type(d.get('ancestors_complete')) is bool,'completeness')
        need(type(d.get('nodes')) is list and type(d.get('ancestors')) is list,'tree-arrays')
        need(0<len(d['ancestors'])<=12 and d.get('node_offset')==d['part']*64,'tree-offset')
        need(len(d['nodes'])==min(64,d['node_count']-d['node_offset']),'chunk-size')
        for row in d['nodes']+d['ancestors']:
            need(type(row) is dict and uint(row.get('id'),1) and uint(row.get('parent')),'node-id')
            need(isinstance(row.get('type'),str),'node-type')
    else:
        need(d['parts']==1 and d['part']==0,'single-part-kind')
    return d
def assemble(pieces):
    need(0<len(pieces)<=32,'piece-count')
    groups={}
    for raw in pieces:
        d=decode(raw);key=(d['pid'],d['session'],d['record'])
        a=groups.setdefault(key,[]);need(all(x['part']!=d['part'] for x in a),'duplicate-part');a.append(d)
    out=[]
    for key,parts in sorted(groups.items()):
        parts.sort(key=lambda d:d['part']);base=parts[0]
        need(len(parts)==base['parts'] and [d['part'] for d in parts]==list(range(base['parts'])),'missing-part')
        meta=lambda d:{k:v for k,v in d.items() if k not in ('nodes','node_offset','part')}
        need(all(meta(d)==meta(base) for d in parts),'mixed-record')
        merged=dict(base);merged['parts_verified']=True
        if base['kind']=='tree':
            nodes=[n for d in parts for n in d['nodes']];ids=[n['id'] for n in nodes]
            need(len(nodes)==base['node_count'] and len(ids)==len(set(ids)),'node-set')
            need(nodes[0]['id']==base['root_id'],'root')
            known={}
            for i,n in enumerate(nodes):
                need(uint(n.get('depth')) and n['depth']<=18,'depth')
                if i: need(n['parent'] in known and n['depth']==known[n['parent']]+1,'parent-chain')
                else: need(n['depth']==0,'root-depth')
                known[n['id']]=n['depth']
            ancestors=base['ancestors'];expected=nodes[0]['parent'];ancestor_ids=set()
            for a in ancestors:
                need(a['id']==expected and a['id'] not in known and a['id'] not in ancestor_ids,'ancestor-chain')
                ancestor_ids.add(a['id']);expected=a['parent']
            if base['ancestors_complete']: need(ancestors[-1]['id']==base['page_id'],'ancestor-page')
            child_counts={n['id']:0 for n in nodes}
            for n in nodes[1:]:child_counts[n['parent']]+=1
            for n in nodes:
                need(uint(n.get('sub')),'sub-count')
                need(child_counts[n['id']]<=n['sub'],'extra-child')
                if not base['truncated']:need(child_counts[n['id']]==n['sub'],'missing-child')
            merged['nodes']=nodes;merged['tree_complete']=not base['truncated'] and base['ancestors_complete']
        out.append(merged)
    return out
if __name__=='__main__':
    import argparse
    ap=argparse.ArgumentParser();ap.add_argument('directory',type=pathlib.Path);a=ap.parse_args();root=a.directory
    paths=list(root.iterdir());need(len(paths)<=64,'directory-limit');need(not any(p.name.endswith('.part') for p in paths),'orphan-part')
    files=sorted(p for p in paths if p.name.startswith('carrier-evidence-') and p.suffix=='.json')
    need(all(not p.is_symlink() and p.is_file() and p.stat().st_size<=65536 for p in files),'regular-bounded-files')
    result=assemble([p.read_bytes() for p in files])
    print(json.dumps({'status':'ALL_PRESENT_PARTS_VERIFIED_NOT_DEVICE_BEHAVIOR','records':len(result),'complete_trees':sum(r.get('tree_complete',False) for r in result)}))
