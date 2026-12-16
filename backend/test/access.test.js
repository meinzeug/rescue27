'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {call,account,link,project,deny} = require('./helpers');
test('01 · Public reachability, authenticated profiles and private one-use invitations',async () => {
  assert.deepEqual(await call(null,'ping'),{ok:true});
  await assert.rejects(call(null,'search'),{code:'UNAUTHENTICATED'});
  const a = await account('Ada'), b = await account('Ben'), c = await account('Clara');
  const p = await a.api('profile');
  assert.equal(p.depth,1); assert.equal(p.share,1); assert.equal(p.relay,false);
  const {code} = await a.api('invite');
  assert.match(code,/^[A-Z2-9]{10}$/);
  await assert.rejects(a.api('accept',{code}),{code:'FAILED_PRECONDITION'});
  assert.equal((await b.api('preview',{code})).name,'Ada');
  assert.deepEqual((await b.api('friends')).friends,[]);
  await b.api('accept',{code});
  await deny(c.api('accept',{code}));
  assert.equal((await a.api('friends')).friends[0].uid,b.uid);
  assert.equal((await b.api('friends')).friends[0].uid,a.uid);
  await assert.rejects(link(a,b),{code:'ALREADY_EXISTS'});
});

test('17 · Hosting routes invitations locally, verification files are valid JSON',async () => {
  const url = 'http://127.0.0.1:5000/';
  const res = await fetch(url+'invite/23456789AB');
  assert.equal(res.status,200);
  assert.match(await res.text(),/RESCUE27/);
  assert.equal(res.headers.get('referrer-policy'),'no-referrer');
  for (const name of ['assetlinks.json','apple-app-site-association']) {
    const file = await fetch(url+'.well-known/'+name);
    assert.equal(file.status,200);
    assert.match(file.headers.get('content-type'),/application\/json/);
    await file.json();
  }
});
