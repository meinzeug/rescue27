'use strict';

const test = require('node:test');
const {randomBytes,generateKeyPairSync,sign,createHash} = require('node:crypto');
const assert = require('node:assert/strict');
const {seed,link,deny,randomUUID} = require('./helpers');

function phone(name) {
  const {privateKey,publicKey} = generateKeyPairSync('ed25519');
  const ed = publicKey.export({format:'jwk'}).x;
  const x = generateKeyPairSync('x25519').publicKey.export({format:'jwk'}).x;
  const keyId = createHash('sha256').update(JSON.stringify([ed,x])).digest().subarray(0,20).toString('base64url');
  const signed = fields => sign(null,Buffer.from(JSON.stringify(fields)),privateKey).toString('base64url');
  const sig = signed(['rescue27-identity-1',name,ed,x]);
  const card = Buffer.from(JSON.stringify({name,ed,x,sig})).toString('base64url');
  function send(uid,target) {
    const expires = Date.now()+120000, id = randomUUID();
    // Public, signed transport fields. The server does not hold a decryption key.
    const box = randomBytes(160).toString('base64url');
    const sig = signed(['rescue27-packet-1',1,id,keyId,target,expires,2,box]);
    const envelope = JSON.stringify({v:1,id,from:keyId,to:target,expires,priority:2,box,sig});
    return {uid,id,envelope,expires};
  }
  return {key:{keyId,card},send};
}

test('12 · Only mutually opted-in direct contacts can exchange public cards and opaque envelopes',async () => {
  const [a,b,c] = await seed('ABC');
  await link(a,b); await link(b,c);
  const author = phone('Änne'), {key} = phone('Ben');
  const item = author.send(b.uid,key.keyId);
  await a.api('registerKey',author.key);
  await b.api('registerKey',key);
  await deny(c.api('registerKey',key));
  await a.api('village',{uid:b.uid,enabled:true});
  await deny(a.api('keys',{uid:b.uid}));
  await deny(a.api('mailSend',item));
  assert.equal((await b.api('friends')).friends.find(p=>p.uid===a.uid).invited,true);
  await b.api('village',{uid:a.uid,enabled:true});
  assert.equal((await a.api('friends')).friends[0].mutual,true);
  assert.deepEqual((await a.api('keys',{uid:b.uid})).keys,[key]);
  await deny(a.api('village',{uid:c.uid,enabled:true}));
  await deny(a.api('mailSend',{...item,uid:c.uid}));
  const changed = {...JSON.parse(item.envelope),priority:0};
  await deny(a.api('mailSend',{...item,envelope:JSON.stringify(changed)}));
  await a.api('mailSend',item);
  await a.api('mailSend',item);
  const second = phone('Tablet');
  await b.api('registerKey',second.key);
  assert.deepEqual((await b.api('mailPull',{keyId:second.key.keyId})).items,[]);
  assert.deepEqual((await c.api('mailPull')).items,[]);
  assert.deepEqual((await b.api('mailPull')).items,[{...item,uid:a.uid}]);
  await c.api('mailDelete',{id:item.id,uid:a.uid});
  assert.equal((await b.api('mailPull')).items.length,1);
  await b.api('mailDelete',{id:item.id,uid:a.uid});
  await a.api('mailSend',item);
  assert.equal((await b.api('mailPull')).items.length,0);
  await assert.rejects(a.api('mailSend',{...item,id:randomUUID(),expires:Date.now()-1}),{code:'INVALID_ARGUMENT'});
  await a.api('mailSend',author.send(b.uid,key.keyId));
  await b.api('village',{uid:a.uid,enabled:false});
  await b.api('village',{uid:a.uid,enabled:true});
  assert.equal((await b.api('mailPull')).items.length,0);
  await b.api('block',{uid:a.uid});
  await deny(a.api('keys',{uid:b.uid}));
  await deny(a.api('mailSend',item));
});

test('13 · Deleting an account revokes access and preserves anonymous return',async () => {
  const [a,b] = await seed('AB');
  await link(a,b);
  const {id} = await a.api('save',{name:'Wasserwaage'});
  await a.api('assign',{id,uid:b.uid});
  await b.api('save',{name:'Leiter'});
  await b.api('deleteAccount');
  assert.equal((await a.api('friends')).friends.length,0);
  assert.equal((await a.api('loans')).items.length,1);
  await a.api('return',{id});
  assert.equal((await a.api('loans')).items.length,0);
  await assert.rejects(b.api('profile'),e=>['UNAUTHENTICATED','PERMISSION_DENIED'].includes(e.code));
});
