'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {seed,link,deny,randomUUID,call} = require('./helpers');

async function workshop() {
  const [owner,x,y] = await seed('ABC');
  await link(owner,x); await link(owner,y);
  const tool = await owner.api('save',{name:'Akkuschrauber'});
  return {owner,x,y,tool,id:tool.id};
}

test('06 · Competing approvals atomically select one borrower, observers see no identity',async () => {
  const {owner,x,y,id} = await workshop();
  await x.api('request',{id}); await y.api('request',{id});
  assert.equal((await owner.api('loans')).requests.length,2);
  assert.equal((await y.api('detail',{id})).loaned,false);
  const results = await Promise.allSettled([x,y].map(p =>
    owner.api('approve',{id,uid:p.uid,version:1,opId:randomUUID()})));
  const rejected = results.filter(r=>r.status==='rejected');
  assert.equal(rejected.length,1);
  assert.equal(rejected[0].reason.message,'Schon vergeben');
  const held = await owner.api('loans');
  assert.equal(held.items.length,1); assert.equal(held.requests.length,0);
  const observer = held.items[0].borrowerId === x.uid ? y : x;
  const redacted = await observer.api('detail',{id});
  assert.equal(redacted.loaned,true);
  assert.ok(!('borrowerId' in redacted) && !('borrowerName' in redacted));
  await owner.api('return',{id,version:held.items[0].version});
  assert.equal((await observer.api('detail',{id})).loaned,false);
});

test('07 · Independent Flex sessions, one-tap transition, durable state and replay safety',async () => {
  const [a,b] = await seed('AB');
  await link(a,b);
  const op = {opId:randomUUID(),name:'Winkelschleifer'};
  const {id} = await a.api('save',op);
  assert.equal((await a.api('save',op)).id,id);
  const q = {id,opId:randomUUID(),version:1,message:'Am Samstag?'};
  assert.equal((await b.api('search',{query:'Flex'})).items[0].id,id);
  await b.api('request',q); await b.api('request',q);
  const requests = (await a.api('loans')).requests;
  assert.equal(requests.length,1); assert.equal(requests[0].message,q.message);
  assert.equal((await b.api('loans')).requests[0].deviceId,id);
  const yes = {id,uid:b.uid,version:1,opId:randomUUID()};
  await a.api('approve',yes);
  // New requests with fresh transport state read only the backend's persisted view.
  for (const actor of [a,b]) {
    const active = await call(actor.token,'loans');
    assert.equal(active.items[0].borrowerId,b.uid);
    assert.equal(active.items[0].manual,false);
  }
  await a.api('return',{id,version:2,opId:randomUUID()});
  await a.api('approve',yes);
  await b.api('request',q);
  for (const actor of [a,b]) {
    assert.equal((await actor.api('loans')).items.length,0);
    assert.equal((await actor.api('loans')).requests.length,0);
  }
});

test('08 · Manual direct assignment, report, block, private return and removal',async () => {
  const {owner,x,y,id} = await workshop();
  await deny(y.api('assign',{id,uid:x.uid}));
  await deny(x.api('save',{id,name:'Unzulässig'}));
  await owner.api('assign',{id,uid:x.uid,opId:randomUUID(),version:1});
  assert.equal((await x.api('loans')).items[0].manual,true);
  await x.api('report',{id});
  assert.equal((await owner.api('detail',{id})).reported,true);
  await owner.api('block',{uid:x.uid});
  await deny(x.api('detail',{id}));
  const restricted = (await x.api('loans')).items[0];
  assert.equal(restricted.restricted,true);
  assert.equal(restricted.hasPhoto,false); assert.ok(!restricted.code);
  await owner.api('remove',{id});
  assert.equal((await owner.api('loans')).items[0].restricted,true);
  await owner.api('return',{id});
  assert.equal((await x.api('loans')).items.length,0);
  await deny(owner.api('detail',{id}));
});

test('09 · Unique labels survive rename and reprint, replacement invalidates only one tag',async () => {
  const {owner,x,tool,id} = await workshop();
  const other = await owner.api('save',{name:tool.name});
  assert.notEqual(other.code,tool.code);
  assert.notEqual(other.number,tool.number);
  assert.match(tool.code,/^[A-Za-z0-9_-]{32}$/);
  assert.equal((await owner.api('save',{id,name:'Schrauber'})).code,tool.code);
  assert.equal((await owner.api('search',{mine:true,query:tool.number})).items[0].code,tool.code);
  const replacement = await owner.api('replaceCode',{id});
  assert.notEqual(replacement.code,tool.code);
  await deny(x.api('scan',{code:tool.code}));
  assert.equal((await x.api('scan',{code:replacement.code})).id,id);
  assert.equal((await x.api('scan',{code:other.code})).id,other.id);
});

test('10 · QR scan alone never lends, unknown users receive no details',async () => {
  const [a,b,c] = await seed('ABC');
  await link(a,b);
  const {code,id} = await a.api('save',{name:'Leiter'});
  await deny(c.api('scan',{code}));
  for (const actor of [a,b,b]) assert.equal((await actor.api('scan',{code})).loaned,false);
  assert.equal((await a.api('loans')).requests.length,0);
  await b.api('request',{id});
  assert.equal((await b.api('scan',{code})).requested,true);
  await b.api('withdraw',{id});
  assert.equal((await a.api('loans')).requests.length,0);
  await b.api('request',{id});
  await a.api('decline',{id,uid:b.uid});
  assert.equal((await b.api('loans')).requests.length,0);
  await a.api('save',{id,name:'Leiter',share:0});
  await deny(b.api('scan',{code}));
});

test('11 · Two offline commitments stay locked until owner reconciles',async () => {
  const {owner,x,y,id} = await workshop();
  const one = {id,uid:x.uid,version:1,offline:true,opId:randomUUID()};
  const two = {id,uid:y.uid,version:1,offline:true,opId:randomUUID()};
  await owner.api('assign',one);
  assert.equal((await owner.api('assign',two)).conflict,true);
  await owner.api('assign',two);
  const held = await owner.api('detail',{id});
  assert.equal(held.loaned,true);
  assert.equal(held.conflict.length,2);
  assert.equal((await x.api('detail',{id})).conflict.length,0);
  await assert.rejects(owner.api('return',{id}),{code:'FAILED_PRECONDITION'});
  await owner.api('resolve',{id,uid:y.uid,version:held.version});
  assert.equal((await y.api('loans')).items[0].borrowerId,y.uid);
  assert.equal((await x.api('loans')).items.length,0);
  await owner.api('return',{id});
  await owner.api('assign',one);
  assert.equal((await owner.api('detail',{id})).loaned,false);
});
