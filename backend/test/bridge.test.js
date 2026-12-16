'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes,createHash} = require('node:crypto');
const {account,call,project,dep} = require('./helpers');
const {getFirestore,Timestamp} = dep('firebase-admin/firestore');
const db = getFirestore(dep('firebase-admin/app').initializeApp({projectId:project}));
const digest = value => createHash('sha256').update(value).digest('hex');
const ref = value => createHash('sha256').update(value,'utf8').digest().subarray(0,16).toString('base64url');
const fresh = () => randomBytes(16).toString('hex');
const short = () => randomBytes(16).toString('base64url');
const channel = bucket => digest('rescue27.bridge.channel.1|' + bucket);
const row = p => db.doc('bridgeMessages/'+digest(channel(p.bucket)+'|'+p.id));
const meter = user => db.doc('bridgeUsage/'+digest('rescue27.bridge.usage.1|' + user.uid));
const invalid = promise => assert.rejects(promise,{code:'INVALID_ARGUMENT'});

function parcel(bucket=fresh(),bytes=160) {
  const sealed = randomBytes(bytes).toString('base64url');
  return {id:ref(sealed),tag:short(),sealed,expires:Date.now()+3600000,bucket,hops:1};
}
function wire(p) {
  return {id:p.id,bucket:p.bucket,parcel:JSON.stringify(p),expires:p.expires};
}
test('18 · Unrelated authenticated relays carry ciphertext without user or sender directories',async () => {
  const a = await account('Transit'), b = await account('Empfang'), c = await account('Fremd');
  const p = parcel(), buckets = [p.bucket];
  await assert.rejects(call(null,'bridgePut',wire(p)),{code:'UNAUTHENTICATED'});
  await assert.rejects(call(null,'bridgePull',{buckets}),{code:'UNAUTHENTICATED'});
  assert.deepEqual(await a.api('bridgePut',wire(p)),{ok:true});
  await c.api('bridgePut',wire({...p,hops:12}));
  await a.api('bridgePut',wire(p));
  const result = await b.api('bridgePull',{buckets});
  assert.deepEqual(result,{items:[wire(p)],cursor:null});
  assert.deepEqual((await b.api('bridgePull',{buckets:[p.bucket,p.bucket]})).items,[wire(p)]);
  assert.deepEqual((await c.api('bridgePull',{buckets:[fresh()]})).items,[]);
  await invalid(c.api('bridgeDelete',wire(p)));
  for (const edit of [{tag:short()},{expires:p.expires+100000}]) {
    await assert.rejects(c.api('bridgePut',wire({...p,...edit})),{code:'ALREADY_EXISTS'});
  }
  assert.deepEqual((await b.api('bridgePull',{buckets})).items,[wire(p)]);
  const stored = JSON.stringify((await row(p).get()).data());
  for (const value of [a.uid,b.uid,c.uid,p.bucket]) assert.ok(!stored.includes(value));
  const url = 'http://127.0.0.1:8080/v1/projects/'+project+'/databases/(default)/documents/bridgeMessages';
  for (const [path,method] of [[url,'GET'],[url+'/'+row(p).id,'GET'],[url+'/'+row(p).id,'DELETE']]) {
    const res = await fetch(path,{method,headers:{Authorization:'Bearer '+a.token}});
    assert.equal(res.status,403);
    await res.arrayBuffer();
  }
  await a.api('deleteAccount');
  assert.equal((await meter(a).get()).exists,false);
  // A relay cannot erase someone else's in-flight mail by deleting its account.
  assert.deepEqual((await b.api('bridgePull',{buckets})).items,[wire(p)]);
});

test('19 · Invalid hashes, expiry, hops, payload size, unknown fields and channel scans rejected',async () => {
  const a = await account('Validierung'), p = parcel();
  for (const edit of [{sealed:parcel().sealed},{id:short()},{tag:'x'},{expires:Date.now()-1},
    {expires:Date.now()+8*86400000},{hops:0},{hops:13},{hops:1.5},{uid:a.uid},{bucket:'-'},
    {bucket:'A'.repeat(32)},parcel(p.bucket,39),parcel(p.bucket,9217)]) {
    await invalid(a.api('bridgePut',wire({...p,...edit})));
  }
  for (const edit of [{parcel:'x'.repeat(13*1024+1)},{parcel:'{'},{parcel:'null'},
    {id:short()},{bucket:fresh()},{expires:p.expires+1}]) {
    await invalid(a.api('bridgePut',{...wire(p),...edit}));
  }
  for (const buckets of [null,[],['*'],["F".repeat(32)],['a'.repeat(31)],Array.from({length:26},fresh)]) {
    await invalid(a.api('bridgePull',{buckets}));
  }
  await a.api('bridgePut',wire(parcel(p.bucket,9216)));
  assert.equal((await a.api('bridgePull',{buckets:[p.bucket,...Array.from({length:24},fresh)]})).items.length,1);
});

test('20 · Newest first, tied pages, expired backlog and isolated pagination',async () => {
  const who = await account('Seiten'), buckets = [fresh(),fresh()];
  const items = Array.from({length:51},(_,i) => parcel(buckets[i%2]));
  const batch = db.batch(), now = Date.now();
  function stage(p,created) {
    batch.set(row(p), {channel:channel(p.bucket),body:JSON.stringify({...p,bucket:null}),created,
      expires:Timestamp.fromMillis(p.expires)});
  }
  for (const p of items) stage(p,now-30000);
  for (let i=0;i<60;i++) stage({...parcel(buckets[0]),expires:now-1},now-10000);
  await batch.commit();
  const recent = parcel(buckets[1]);
  await who.api('bridgePut',wire(recent));
  let cursor = null, ids = [];
  for (const size of [25,25,2]) {
    const page = await who.api('bridgePull',{buckets,cursor});
    assert.equal(page.items.length,size);
    if (!cursor) {
      assert.equal(page.items[0].id,recent.id);
      await invalid(who.api('bridgePull',{buckets:[fresh()],cursor:page.cursor}));
    }
    ids.push(...page.items.map(m=>m.id));
    cursor = page.cursor;
  }
  assert.equal(cursor,null);
  assert.deepEqual(new Set(ids),new Set([...items,recent].map(p=>p.id)));
  await invalid(who.api('bridgePull',{buckets,cursor:'invalid'}));
});

test('21 · Account-specific, transactional usage and output limits',async () => {
  const who = await account('Kontingent'), other = await account('Anderes Konto');
  const p = parcel(), buckets = [p.bucket];
  await who.api('bridgePut',wire(p));
  const quota = meter(who);
  for (const [change,action,args] of [[{puts:2400},'bridgePut',wire(p)],[{pulls:12000},'bridgePull',{buckets}],
    [{bytes:64*1024*1024-1},'bridgePull',{buckets}]]) {
    await quota.update({day:Math.floor(Date.now()/86400000),puts:0,pulls:0,bytes:0,...change});
    await assert.rejects(who.api(action,args),{code:'RESOURCE_EXHAUSTED'});
  }
  assert.deepEqual((await other.api('bridgePull',{buckets})).items,[wire(p)]);
  await quota.update({day:0});
  assert.deepEqual((await who.api('bridgePull',{buckets})).items,[wire(p)]);
  assert.equal((await quota.get()).data().pulls,1);
});
