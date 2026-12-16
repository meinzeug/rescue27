'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes,randomUUID,generateKeyPairSync,sign,createHash} = require('node:crypto');
const {mkdtempSync,rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {DatabaseSync} = require('node:sqlite');

process.env.RESCUE27_SELFHOST = '1';
const {createService} = require('../functions/selfhost');
const sharp = require(require.resolve('sharp',{paths:[join(__dirname,'../functions'),join(__dirname,'../standalone')]}));
const fresh = () => randomBytes(16).toString('hex');
const denied = promise => assert.rejects(promise,{code:'permission-denied'});
const invalid = promise => assert.rejects(promise,{code:'invalid-argument'});
const now = () => Math.floor(Date.now()/1000);
const missing = () => Object.assign(new Error('Missing account'),{code:'auth/user-not-found'});

function model(t) {
  const dataDir = mkdtempSync(join(tmpdir(),'rescue27-service-'));
  const filename = join(dataDir,'model.sqlite');
  const accounts = new Map();
  const auth = {
    async getUser(uid) {
      if (!accounts.has(uid)) throw missing();
      return accounts.get(uid);
    },
    async deleteUser(uid) {
      if (!accounts.delete(uid)) throw missing();
    }
  };
  const ctx = {dataDir,filename,auth,accounts};
  ctx.reopen = ()=>{
    ctx.db?.close();
    ctx.db = new DatabaseSync(filename);
    ctx.service = createService({db:ctx.db,dataDir,auth});
  };
  ctx.reopen();
  t.after(()=>{
    ctx.db.close();
    rmSync(dataDir,{recursive:true,force:true});
  });
  ctx.person = async displayName=>{
    const uid = fresh();
    accounts.set(uid,{uid,displayName,disabled:false});
    const api = (action,payload={},auth_time=now())=>ctx.service({
      auth:{uid,token:{auth_time}},data:{action,...payload}
    });
    await api('profile');
    return {uid,api};
  };
  ctx.count = kind=>ctx.db.prepare('SELECT count(*) AS n FROM r27_docs WHERE kind=?').get(kind).n;
  ctx.photos = ()=>ctx.db.prepare('SELECT count(*) AS n FROM r27_photos').get().n;
  return ctx;
}
async function connect(a,b) {
  const {code} = await a.api('invite');
  assert.equal((await b.api('preview',{code})).uid,a.uid);
  await b.api('accept',{code});
  await assert.rejects(b.api('accept',{code}),{code:'not-found'});
}
async function jpeg() {
  const image = await sharp({create:{width:1700,height:850,channels:3,background:'#369'}})
    .withExif({IFD0:{Artist:'Remove this tag'}}).jpeg().toBuffer();
  return image.toString('base64');
}

test('no Firebase import, public ping, strict identity, auth recency and payload limits',async t=>{
  const m = model(t);
  assert.deepEqual(await m.service({data:{action:'ping'}}),{ok:true});
  for (const uid of [undefined,'A'.repeat(32),'x','/'+'x'.repeat(31)]) {
    await assert.rejects(m.service({auth:{uid},data:{action:'profile'}}),{code:'unauthenticated'});
  }
  await denied(m.service({auth:{uid:fresh()},data:{action:'profile'}}));
  const a = await m.person('Lou');
  assert.equal((await a.api('profile')).name,'Lou');
  m.accounts.get(a.uid).disabled = true;
  await denied(a.api('profile'));
  m.accounts.get(a.uid).disabled = false;
  await invalid(a.api('profile',{name:{bad:1}}));
  await invalid(a.api('detail',{id:"' OR 1=1"}));
  await assert.rejects(a.api('save',{photo:'a'.repeat(3*1024*1024+1)}),{code:'resource-exhausted'});
  for (const at of [0,null,now()-310,now()+3600]) {
    await assert.rejects(a.api('deleteAccount',{},at),{code:'failed-precondition'});
  }
  assert.equal(m.count('profiles'),1);
  assert.ok(!Object.keys(require.cache).some(path=>/node_modules\/firebase-(admin|functions)\//.test(path)));
});

test('two people borrow a device, survive restart, return it and replay earlier actions safely',async t=>{
  const m = model(t), a = await m.person('Mika'), b = await m.person('Kira');
  const save = {name:'Winkelschleifer',opId:randomUUID()};
  const {id,code} = await a.api('save',save);
  assert.equal((await a.api('save',save)).id,id);
  await denied(b.api('scan',{code}));
  assert.deepEqual((await b.api('search')).items,[]);
  await connect(a,b);
  assert.equal((await b.api('scan',{code})).id,id);
  assert.equal((await b.api('search',{query:'Flex'})).items[0].id,id);
  await denied(b.api('save',{id,name:'Unzulässig'}));
  await denied(b.api('approve',{id,uid:b.uid}));
  const request = {id,version:1,opId:randomUUID(),message:'Samstag?'};
  await b.api('request',request);
  await b.api('request',request);
  assert.equal((await a.api('loans')).requests.length,1);
  assert.equal((await a.api('loans')).requests[0].message,request.message);
  const grant = {id,uid:b.uid,version:1,opId:randomUUID()};
  await a.api('approve',grant);
  m.reopen();
  for (const person of [a,b]) assert.equal((await person.api('loans')).items[0].borrowerId,b.uid);
  await denied(b.api('return',{id}));
  await b.api('report',{id});
  assert.equal((await a.api('detail',{id})).reported,true);
  await a.api('return',{id,version:2});
  await b.api('request',request);
  await a.api('approve',grant);
  assert.deepEqual(await a.api('loans'),{items:[],requests:[],incomplete:false});
  assert.equal(m.db.prepare('PRAGMA integrity_check').get().integrity_check,'ok');
  assert.deepEqual(m.db.prepare('PRAGMA foreign_key_check').all(),[]);
});

test('concurrent grants serialize even across two handles, redaction and block take immediate effect',async t=>{
  const m = model(t), a = await m.person('Lea'), b = await m.person('Liv'), c = await m.person('Leo');
  await connect(a,b); await connect(a,c);
  const {id} = await a.api('save',{name:'Leiter',note:'Im Hof'});
  await Promise.all([b.api('request',{id}),c.api('request',{id})]);
  const second = new DatabaseSync(m.filename);
  const other = createService({db:second,dataDir:m.dataDir,auth:m.auth});
  try {
    const results = await Promise.allSettled([a.api('approve',{id,uid:b.uid}),
      other({auth:{uid:a.uid},data:{action:'approve',id,uid:c.uid}})]);
    assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
    assert.equal(results.find(r=>r.status==='rejected').reason.code,'already-exists');
  } finally { second.close(); }
  const who = (await a.api('loans')).items[0].borrowerId;
  const [borrower,observer] = who === b.uid ? [b,c] : [c,b];
  assert.ok(!('borrowerId' in await observer.api('detail',{id})));
  await a.api('block',{uid:borrower.uid});
  await denied(borrower.api('detail',{id}));
  const restricted = (await borrower.api('loans')).items[0];
  assert.equal(restricted.restricted,true);
  assert.equal(restricted.note,'');
  await a.api('remove',{id}); await a.api('return',{id});
  assert.equal(m.count('devices'),0);
  assert.equal(m.count('labels'),0);
});

test('photos are private cleaned JPEGs and rollback includes bytes, labels and operation log',async t=>{
  const m = model(t), a = await m.person('Max'), b = await m.person('Mia');
  const photo = await jpeg();
  const {id} = await a.api('save',{name:'Bollerwagen',photo});
  await denied(b.api('photo',{id}));
  await connect(a,b);
  m.reopen();
  const bytes = Buffer.from((await b.api('photo',{id})).photo,'base64');
  const info = await sharp(bytes).metadata();
  assert.equal(info.format,'jpeg');
  assert.equal(info.width,1280);
  assert.equal(info.exif,undefined);
  await denied(b.api('save',{id,name:'Fremd',photo}));
  await invalid(a.api('save',{name:'Bild',photo:'bm90YW5pbWFnZQ=='}));
  // Force a late storage failure after all prior changes in this request.
  m.db.exec(`CREATE TEMP TRIGGER fail_ledger BEFORE INSERT ON r27_docs
    WHEN NEW.kind='operations' BEGIN SELECT RAISE(ABORT,'rollback test'); END`);
  await assert.rejects(a.api('save',{name:'Neu',photo,opId:randomUUID()}),{code:'internal'});
  m.db.exec('DROP TRIGGER fail_ledger');
  assert.equal(m.db.isTransaction,false);
  assert.equal(m.count('devices'),1);
  assert.equal(m.count('labels'),1);
  assert.equal(m.count('operations'),0);
  assert.equal(m.photos(),1);
  await a.api('save',{id,name:'Wagen',share:0});
  await denied(b.api('photo',{id}));
  await a.api('save',{id,name:'Wagen',photo:''});
  assert.equal(m.photos(),0);
  await assert.rejects(a.api('photo',{id}),{code:'not-found'});
});

test('traversal is consent based, search has stable pagination and untrusted text cannot alter a query',async t=>{
  const m = model(t), a = await m.person('Nika'), b = await m.person('Nik'), c = await m.person('Noa');
  await connect(a,b); await connect(b,c);
  await a.api('profile',{depth:2});
  for (let i=0;i<27;i++) await c.api('save',{name:'Gerät '+i,share:2});
  assert.deepEqual((await a.api('search')).items,[]);
  await b.api('profile',{relay:true});
  const first = await a.api('search');
  const second = await a.api('search',{cursor:first.cursor});
  assert.equal(first.items.length,20);
  assert.equal(second.items.length,7);
  assert.equal(new Set([...first.items,...second.items].map(d=>d.id)).size,27);
  assert.ok(first.items.every(d=>d.degree===2 && !d.code));
  await invalid(a.api('search',{cursor:"0.'; DROP TABLE r27_docs"}));
  await a.api('block',{uid:c.uid});
  assert.deepEqual((await a.api('search')).items,[]);
  assert.equal(m.count('devices'),27);
});

test('team membership, scoped roles, conflict check, duplicate journal entry and immediate revocation',async t=>{
  const m = model(t), a = await m.person('Kai'), b = await m.person('Kim'), c = await m.person('Kay');
  await connect(a,b);
  await a.api('teamCreate',{name:'Nord'});
  const expectedTeam = (await a.api('teamGet')).team.id;
  await denied(a.api('teamInvite',{uid:c.uid,role:'Lage'}));
  await a.api('teamInvite',{uid:b.uid,role:'Lage',expectedTeam});
  const {id} = (await b.api('teamGet')).invites[0];
  await denied(c.api('teamJoin',{id}));
  await b.api('teamJoin',{id});
  await denied(b.api('teamTask',{title:'Fremde Aufgabe'}));
  await a.api('teamMember',{uid:b.uid,role:'Koordination'});
  await b.api('teamTask',{title:'Wasser zählen',uid:b.uid});
  const task = (await a.api('teamGet')).team.tasks[0];
  const move = {id:task.id,status:'In Arbeit',version:task.version};
  await b.api('teamTask',move);
  await assert.rejects(a.api('teamTask',move),{code:'failed-precondition'});
  const note = {text:'Begonnen',opId:randomUUID()};
  await b.api('teamNote',note); await b.api('teamNote',note);
  await a.api('block',{uid:b.uid});
  assert.equal((await b.api('teamGet')).team,null);
  await denied(b.api('teamNote',{text:'Zu spät'}));
  const group = (await a.api('teamGet')).team;
  assert.equal(group.notes.length,1);
  assert.equal(group.notes[0].name,'Ehemaliges Mitglied');
  assert.equal(group.tasks[0].uid,'');
  await a.api('teamLeave');
  assert.equal(m.count('teams'),0);
});

function phone(name) {
  const {privateKey,publicKey} = generateKeyPairSync('ed25519');
  const ed = publicKey.export({format:'jwk'}).x;
  const x = generateKeyPairSync('x25519').publicKey.export({format:'jwk'}).x;
  const keyId = createHash('sha256').update(JSON.stringify([ed,x])).digest().subarray(0,20).toString('base64url');
  const signed = fields=>sign(null,Buffer.from(JSON.stringify(fields)),privateKey).toString('base64url');
  const sig = signed(['rescue27-identity-1',name,ed,x]);
  const card = Buffer.from(JSON.stringify({name,ed,x,sig})).toString('base64url');
  return {key:{keyId,card},message(uid,to) {
    const expires = Date.now()+600000, id = randomUUID(), box = randomBytes(160).toString('base64url');
    const sig = signed(['rescue27-packet-1',1,id,keyId,to,expires,2,box]);
    const envelope = JSON.stringify({v:1,id,from:keyId,to,expires,priority:2,box,sig});
    return {uid,id,envelope,expires};
  }};
}
test('signed envelopes require mutual permission, matching key and live consent, including replay',async t=>{
  const m = model(t), a = await m.person('Eva'), b = await m.person('Tom'), c = await m.person('Lin');
  await connect(a,b);
  const x = phone('Eva'), y = phone('Tom');
  await a.api('registerKey',x.key); await b.api('registerKey',y.key);
  await denied(c.api('registerKey',x.key));
  const packet = x.message(b.uid,y.key.keyId);
  await a.api('village',{uid:b.uid,enabled:true});
  await denied(a.api('mailSend',packet));
  await b.api('village',{uid:a.uid,enabled:true});
  assert.deepEqual((await a.api('keys',{uid:b.uid})).keys,[y.key]);
  const changed = JSON.stringify({...JSON.parse(packet.envelope),priority:0});
  await denied(a.api('mailSend',{...packet,envelope:changed}));
  await a.api('mailSend',packet); await a.api('mailSend',packet);
  assert.equal(m.count('mail'),1);
  m.reopen();
  await denied(c.api('mailPull',{keyId:y.key.keyId}));
  assert.deepEqual((await b.api('mailPull')).items,[{...packet,uid:a.uid}]);
  await b.api('mailDelete',{id:packet.id,uid:a.uid});
  await a.api('mailSend',packet);
  assert.deepEqual((await b.api('mailPull')).items,[]);
  await a.api('mailSend',x.message(b.uid,y.key.keyId));
  await b.api('village',{uid:a.uid,enabled:false});
  await b.api('village',{uid:a.uid,enabled:true});
  assert.deepEqual((await b.api('mailPull')).items,[]);
  await a.api('deleteAccount');
  assert.equal(m.count('registrations'),1);
  assert.equal(m.count('revocations'),0);
  assert.equal(m.count('mail'),0);
});

function parcel(bucket) {
  const sealed = randomBytes(100).toString('base64url'), expires = Date.now()+3600000;
  const id = createHash('sha256').update(sealed).digest().subarray(0,16).toString('base64url');
  const tag = randomBytes(16).toString('base64url');
  return {id,bucket,expires,parcel:JSON.stringify({id,tag,sealed,expires,bucket,hops:1})};
}
test('bridge uses secret buckets, rejects forgery, pages tied arrivals and expires backlog',async t=>{
  const m = model(t), a = await m.person('Relay'), b = await m.person('Ziel');
  const buckets = [fresh(),fresh()];
  const rows = Array.from({length:27},(_,i)=>parcel(buckets[i%2]));
  for (const row of rows) await a.api('bridgePut',row);
  await a.api('bridgePut',rows[0]);
  const fake = {...JSON.parse(rows[0].parcel),sealed:randomBytes(80).toString('base64url')};
  await invalid(a.api('bridgePut',{...rows[0],parcel:JSON.stringify(fake)}));
  await invalid(a.api('bridgePull',{buckets:Array.from({length:26},fresh)}));
  assert.equal(m.count('bridgeMessages'),27);
  const stored = m.db.prepare("SELECT body FROM r27_docs WHERE kind='bridgeMessages'").all();
  assert.ok(stored.every(({body})=>![a.uid,b.uid,...buckets].some(value=>body.includes(value))));
  const stamp = Date.now()-10000;
  m.db.prepare(`UPDATE r27_docs SET body=json_set(body,'$.created',?,'$.expires',?)
    WHERE kind='bridgeMessages'`).run(stamp,stamp+3600000);
  assert.deepEqual((await b.api('bridgePull',{buckets:[fresh()]})).items,[]);
  const first = await b.api('bridgePull',{buckets});
  await invalid(b.api('bridgePull',{buckets:[fresh()],cursor:first.cursor}));
  const last = await b.api('bridgePull',{buckets,cursor:first.cursor});
  assert.equal(first.items.length,25);
  assert.equal(last.items.length,2);
  assert.equal(last.cursor,null);
  assert.deepEqual(new Set([...first.items,...last.items].map(p=>p.id)),new Set(rows.map(p=>p.id)));
  await a.api('deleteAccount');
  assert.equal(m.count('bridgeUsage'),1);
  assert.equal(m.count('bridgeMessages'),27);
  m.db.prepare(`UPDATE r27_docs SET body=json_set(body,'$.expires',?) WHERE kind='bridgeMessages'`).run(stamp);
  assert.deepEqual(await m.service.maintenance(),{expired:27,deleted:0,pending:0});
  assert.deepEqual((await b.api('bridgePull',{buckets})).items,[]);
});

test('data removal is atomic, separate auth removal resumes after restart and no profile is recreated',async t=>{
  const m = model(t), a = await m.person('Besitz'), b = await m.person('Ausleihe');
  await connect(a,b);
  const {id} = await a.api('save',{name:'Karre'});
  await a.api('assign',{id,uid:b.uid,opId:randomUUID()});
  await b.api('save',{name:'Tisch',photo:await jpeg(),opId:randomUUID()});
  await b.api('teamCreate',{name:'Gruppe'});
  await b.api('teamInvite',{uid:a.uid,role:'Lage'});
  await b.api('invite');
  // If the model commit fails, deleting the external account would strand data.
  m.db.exec(`CREATE TEMP TRIGGER fail_delete BEFORE INSERT ON r27_pending_deletions
    BEGIN SELECT RAISE(ABORT,'rollback deletion'); END`);
  await assert.rejects(b.api('deleteAccount'),{code:'internal'});
  m.db.exec('DROP TRIGGER fail_delete');
  assert.ok(m.accounts.has(b.uid));
  assert.equal(m.photos(),1);
  assert.equal((await a.api('loans')).items[0].borrowerId,b.uid);
  assert.equal((await a.api('teamGet')).invites.length,1);
  const original = m.auth.deleteUser;
  m.auth.deleteUser = async ()=>{throw new Error('Temporary failure');};
  // More expired documents than one sweep can remove must not outlive their owner.
  m.db.prepare(`WITH RECURSIVE rows(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM rows WHERE i<300)
    INSERT INTO r27_docs(kind,id,body) SELECT 'operations','old'||i,json_object('uid',?,'expires',1) FROM rows`).run(b.uid);
  await assert.rejects(b.api('deleteAccount'),{code:'unavailable'});
  assert.equal(m.count('operations'),0);
  m.reopen();
  await assert.rejects(b.api('profile'),{code:'unavailable'});
  assert.equal((await m.service.maintenance()).pending,1);
  assert.ok(m.accounts.has(b.uid));
  assert.equal(m.count('profiles'),1);
  assert.equal(m.count('devices'),1);
  assert.equal(m.count('labels'),1);
  assert.equal(m.count('teams'),0);
  assert.equal(m.count('teamOffers'),0);
  assert.equal(m.count('invites'),0);
  assert.equal(m.count('operations'),0);
  assert.equal(m.photos(),0);
  assert.equal((await a.api('friends')).friends.length,0);
  assert.ok(!('borrowerId' in (await a.api('loans')).items[0]));
  assert.equal(m.db.prepare("SELECT count(*) AS n FROM r27_docs WHERE instr(body,?)>0").get(b.uid).n,0);
  m.auth.deleteUser = original;
  assert.deepEqual(await m.service.maintenance(),{expired:0,deleted:1,pending:0});
  assert.ok(!m.accounts.has(b.uid));
  await denied(b.api('profile'));
  await a.api('return',{id});
  assert.equal((await a.api('loans')).items.length,0);
});

test('auth removal can be acknowledged after an interrupted response or already-completed deletion',async t=>{
  const m = model(t), a = await m.person('Mara'), b = await m.person('Lars');
  const original = m.auth.deleteUser;
  m.auth.deleteUser = async uid=>{ await original(uid); throw new Error('Response interrupted'); };
  await assert.rejects(a.api('deleteAccount'),{code:'unavailable'});
  await assert.rejects(b.api('deleteAccount'),{code:'unavailable'});
  m.auth.deleteUser = original;
  m.reopen();
  assert.deepEqual(await a.api('deleteAccount'),{ok:true});
  assert.deepEqual(await m.service.maintenance(),{expired:0,deleted:1,pending:0});
  assert.equal(m.count('profiles'),0);
});

test('async service contexts isolate two independent stores and bound queued work',async t=>{
  const a = model(t), b = model(t);
  const one = await a.person('Eins');
  b.accounts.set(one.uid,{uid:one.uid,displayName:'Zwei',disabled:false});
  const readB = ()=>b.service({data:{action:'profile'},auth:{uid:one.uid}});
  let resume;
  const blocker = new Promise(resolve=>{resume=resolve;});
  const get = a.auth.getUser;
  a.auth.getUser = async uid=>{await blocker;return get(uid);};
  const calls = Array.from({length:64},()=>one.api('profile'));
  try {
    await assert.rejects(one.api('profile'),{code:'resource-exhausted'});
    assert.equal((await readB()).name,'Zwei');
  } finally { resume(); }
  for (const result of await Promise.all(calls)) assert.equal(result.name,'Eins');
});
