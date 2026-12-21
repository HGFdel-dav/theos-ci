#!/usr/bin/env python3
import copy,json,pathlib,unittest
import read_evidence as r
ROOT=pathlib.Path(__file__).resolve().parents[2];P=ROOT/'debs/DYYY'
def tree(n=130):
    nodes=[{'id':i+10,'parent':1 if i==0 else 10,'type':'TestForeground','depth':0 if i==0 else 1,'sub':n-1 if i==0 else 0} for i in range(n)]
    rows=[]
    for part in range((n+63)//64):
        rows.append(dict(schema='live-preview-carrier-evidence-2',version='41.1.42',pid=123,session='p123-500000',record=1,
            part=part,parts=(n+63)//64,kind='tree',captured=2000,mono=500,content_identity_known=False,
            node_count=n,root_id=10,page_id=1,limit=256,node_offset=part*64,nodes=nodes[part*64:(part+1)*64],
            truncated=False,ancestors_complete=True,ancestors=[{'id':1,'parent':0,'type':'UIView'}]))
    return rows
def enc(rows):return [json.dumps(x).encode() for x in rows]
class Reader(unittest.TestCase):
    def reject(self,rows):
        with self.assertRaises(r.InvalidEvidence):r.assemble(enc(rows))
    def test_all_tree_boundaries(self):
        for n in [1,63,64,65,128,130,192,256]:
            with self.subTest(n=n):
                a=r.assemble(enc(tree(n)));self.assertEqual(len(a[0]['nodes']),n);self.assertTrue(a[0]['tree_complete'])
    def test_missing_any_piece(self):
        for i in range(3):
            a=tree();a.pop(i);self.reject(a)
    def test_duplicate_piece(self):self.reject(tree()+[tree()[0]])
    def test_order_not_required(self):self.assertEqual(len(r.assemble(enc(tree()[::-1]))[0]['nodes']),130)
    def test_metadata_mixing(self):
        for key,val in [('kind','hits'),('pid',55),('version','41.1.41'),('record',2),('captured',2010),('mono',510),('root_id',20)]:
            a=tree();a[1][key]=val
            with self.subTest(key=key):self.reject(a)
    def test_wrong_part_or_offset(self):
        for key,val in [('part',5),('part',-1),('parts',True),('node_offset',63),('node_count',257),('limit',255)]:
            a=tree();a[0][key]=val
            with self.subTest(key=key):self.reject(a)
    def test_duplicate_node(self):a=tree();a[1]['nodes'][0]['id']=10;self.reject(a)
    def test_bad_parent(self):a=tree();a[2]['nodes'][0]['parent']=999;self.reject(a)
    def test_missing_declared_child(self):
        a=tree(1);a[0]['nodes'][0]['sub']=1;self.reject(a)
    def test_wrong_depth(self):a=tree();a[2]['nodes'][0]['depth']=2;self.reject(a)
    def test_ancestor_cycle(self):
        a=tree(1);a[0]['ancestors']=[{'id':1,'parent':1,'type':'UIView'},{'id':1,'parent':0,'type':'UIView'}];self.reject(a)
    def test_wrong_root(self):a=tree();a[0]['nodes'][0]['id']=999;self.reject(a)
    def test_bad_ancestor(self):
        a=tree(1);a[0]['ancestors'][0]['id']=2;self.reject(a)
    def test_truncated_is_not_complete(self):
        a=tree(1);a[0]['truncated']=True;self.assertFalse(r.assemble(enc(a))[0]['tree_complete'])
    def test_short_ancestor_chain_not_complete(self):
        a=tree(1);a[0]['ancestors_complete']=False;self.assertFalse(r.assemble(enc(a))[0]['tree_complete'])
    def test_no_content_identity_claim(self):a=tree(1);a[0]['content_identity_known']=True;self.reject(a)
    def test_nan(self):a=tree(1);a[0]['mono']=float('nan');self.reject(a)
    def test_json_duplicate_key(self):
        b=enc(tree(1))[0].replace(b'"pid": 123',b'"pid":123,"pid":123')
        with self.assertRaises(r.InvalidEvidence):r.assemble([b])
    def test_no_empty_or_oversize(self):
        for b in [b'',b' '*65537,b'[1]',b'null',b'{']:
            with self.subTest(size=len(b)),self.assertRaises(r.InvalidEvidence):r.assemble([b])
    def test_non_tree_single_part(self):
        a=tree(1)[0];a['kind']='hits';self.assertEqual(r.assemble(enc([a]))[0]['kind'],'hits')
class SourceScope(unittest.TestCase):
    def test_no_touch_or_hit_override_added(self):
        xm=(P/'DYYY.xm').read_text();self.assertEqual(xm.count('DYYYCarrierEvidenceHitTest((UIView *)self, point, event, hit);'),3)
        for s in xm.split('DYYYCarrierEvidenceHitTest((UIView *)self, point, event, hit);')[1:]:self.assertTrue(s.lstrip().startswith('return hit;'))
    def test_no_io_on_main_in_recorder(self):
        s=(P/'DYYYCarrierEvidenceRecorder.inc').read_text();self.assertNotIn('writeToFile',s);self.assertNotIn('NSTemporaryDirectory',s)
        self.assertEqual(s.count('DYYYCarrierEvidenceStoreSave('),1)
        self.assertLess(s.index('dispatch_async(gDYYYCEWriter,'),s.index('DYYYCarrierEvidenceStoreSave('))
    def test_exact_reasons_retained(self):
        s=(P/'DYYYPreviewPathTrace.m').read_text();allowed=s.split('static const char *const allowed[] =',1)[1].split('};',1)[0]
        for reason in ['measure_limit','measure_reject_node','child_changed','invalid_offset','lost_page']:self.assertIn('"'+reason+'"',allowed)
    def test_next_turn_flush_not_twelve_hit_threshold(self):
        s=(P/'DYYYCarrierEvidenceRecorder.inc').read_text();self.assertIn('next-main-turn',s);self.assertIn('after-dispatch',s);self.assertNotIn('count >= 12',s)
    def test_real_writer_release_excluded(self):
        s=(P/'Makefile').read_text();part=s.split('ifeq ($(DYYY_LIVE_PREVIEW_DIAGNOSTICS),1)',1)[1].split('endif',1)[0]
        self.assertIn('DYYYCarrierEvidenceStore.c',part)
    def test_same_batch_timestamp_and_part_count(self):
        s=(P/'DYYYCarrierEvidenceRecorder.inc').read_text();self.assertIn('d[@"captured"] = @(captured)',s)
        self.assertIn('d[@"node_offset"] = @(first)',s);self.assertIn('DYYYCEBatchReason',s)
    def test_start_only_at_visible_preview_not_global_touch(self):
        s=(P/'DYYYCarrierEvidenceRecorder.inc').read_text();enabled=s.split('static BOOL DYYYCEEnabled(',1)[1].split('static NSString *DYYYCESession',1)[0]
        self.assertNotIn('gDYYYCEStart =',enabled)
        for name in ('SetPage','Tree'):
            body=s.split('void DYYYCarrierEvidence'+name+'(',1)[1].split('\n}',1)[0]
            self.assertIn('gDYYYCEStart = CACurrentMediaTime()',body);self.assertIn('DYYYCEViewInActivePage',body)
    def test_receipt_capacity_reserved_and_enqueue_not_write(self):
        s=(P/'DYYYPreviewPathTrace.m').read_text();r=(P/'DYYYCarrierEvidenceRecorder.inc').read_text()
        self.assertIn('DYYY_PP_TRACE_FILE_MAX - 256u * 1024u',s);self.assertIn('DYYYPPBoundedEnqueue(b,YES)',r)
        self.assertIn('queued-not-written',r);self.assertIn('saved == total ? @"written" : @"write-failed"',r)
if __name__=='__main__':unittest.main(verbosity=2)
