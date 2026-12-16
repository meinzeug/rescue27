'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes,randomUUID} = require('node:crypto');
const {DatabaseSync} = require('node:sqlite');
const {mkdtempSync,rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {once} = require('node:events');
const {createFamily,projectPantry} = require('./family');
const model = require('../../mobile/assets/pantry/model');
const {checkPantry} = require('./stock');

const freshId = ()=>randomBytes(16).toString('hex');
const all = ['Wasser','Essen','Ausrüstung','Hygiene'];
const fails = (code,fn)=>assert.throws(fn,{code});
const denied = fn=>fails('permission-denied',fn);
const categories = ['Wasser','Essen'];
const stock = (product,qty,fields={})=>({id:freshId(),product,qty,place:'Regal',...fields});
const own = (id,name,qty,fields={})=>({id,name,qty,unit:'kg',category:'Essen',place:'Regal',kcal:100,liters:0,...fields});
const cart = (product,qty,market='Netto',checked=false)=>({id:freshId(),product,qty,market,
  name:'PRIVATE_CART_TEXT',unit:'PRIVATE_UNIT',checked});
function example() {
  const state = model.fresh();
  state.people=3; state.days=10;
  state.stock=[
    stock('water',2),stock('water',3),stock('water',900,{date:'2001-01-01'}),
    stock('oats',3),stock('oats',34,{place:'Kochvorrat'}),stock('oats',9,{place:'Kühlschrank'}),
    stock('firstaid',990),stock('soap',2),stock('radio',1),
    own('rowA','Rote Bohnen',1.25),own('rowB','rote   BOHNEN',0.5,{unit:'KG'}),
    own('rowC','Privat',100),own('rowD','Quellwasser',2,{category:'Wasser',kcal:0,liters:5,unit:'Kanister'}),
    own('rowE','PRIVATE_MEDICATION',8,{category:'Gesundheit'}),
    own('rowF','PRIVATE_EXPIRED',30,{date:'2000-01-01'}),own('rowG','PRIVATE_FREEZER',20,{place:'Gefrierfach'})
  ];
  state.cart=[cart('water',2),cart('water',5,'Kaufland',true),cart('oats',6,'NP'),cart('firstaid',1),
    {id:'privateCart',name:'PRIVATE_INGREDIENT',qty:4,unit:'Stück',market:'Netto',checked:false}];
  state.prices={'NP|oats':9999.87};
  state.done.medication=true;
  checkPantry(state,ok=>assert.ok(ok));
  return state;
}
function fixture(t) {
  const db=new DatabaseSync(':memory:');
  t.after(()=>db.close());
  db.exec(`PRAGMA foreign_keys=ON;
    CREATE TABLE users(uid TEXT PRIMARY KEY);
    CREATE TABLE pantries(uid TEXT PRIMARY KEY REFERENCES users(uid) ON DELETE CASCADE,
      version INTEGER NOT NULL,state TEXT NOT NULL,updated INTEGER NOT NULL);`);
  const family=createFamily(db);
  const person=()=>{
    const uid=freshId();
    db.prepare('INSERT INTO users(uid) VALUES(?)').run(uid);
    return {uid,api:(action,body={})=>family(uid,{action,...body}),
      save:(state,updated=Date.now())=>db.prepare(`INSERT INTO pantries VALUES(?,1,?,?)
        ON CONFLICT(uid) DO UPDATE SET version=version+1,state=excluded.state,updated=excluded.updated`)
        .run(uid,JSON.stringify(state),updated),
      remove:()=>db.prepare('DELETE FROM users WHERE uid=?').run(uid)};
  };
  return {db,person,family,a:person(),b:person(),c:person()};
}
const create = (a,name='Nord',label='Oben')=>a.api('familyCreate',{name,label}).id;
const invite = (a,id)=>a.api('familyInvite',{id});
const joinGroup = (a,b,id,label='Unten')=>b.api('familyJoin',{code:invite(a,id).code,label});
const group = (a,id)=>a.api('familyGet').groups.find(g=>g.id===id);
const member = (a,id,label='Unten')=>group(a,id).members.find(m=>m.label===label);

test('projection sums only shared catalog shelf items and keeps pending purchases separate',()=>{
  const state=example();
  assert.equal(projectPantry(state,[],123),null);
  const projected=projectPantry(state,all,123);
  assert.deepEqual(projected,{updatedAt:123,people:3,days:10,kcal:5550,liters:7.5,
    counts:{water:5,oats:3,soap:2,radio:1},pending:{water:7,oats:6},custom:[]});
  const water=projectPantry(state,['Wasser'],123);
  assert.deepEqual(water.counts,{water:5});
  assert.equal(water.kcal,null);
  assert.equal(projectPantry(state,['Hygiene'],123).liters,null);
  fails('invalid-argument',()=>projectPantry(state,['Gesundheit'],123));
  assert.ok(!JSON.stringify(projected).includes('PRIVATE_'));
  model.checkout(state,'Kaufland');
  const next=projectPantry(state,['Wasser'],456);
  assert.deepEqual(next.counts,{water:10});
  assert.deepEqual(next.pending,{water:2});
  assert.equal(next.liters,15);
});

test('one-use invitation, private preview, consent defaults and opaque member IDs',async t=>{
  const {db,a,b,c}=fixture(t);
  a.save(example()); b.save(example());
  const id=create(a);
  const entry=invite(a,id);
  assert.match(entry.code,/^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{16}$/);
  assert.ok(Math.abs(entry.expires-Date.now()-48*3600000)<10000);
  assert.ok(!JSON.stringify(db.prepare('SELECT * FROM family_invites').all()).includes(entry.code));
  assert.ok(!JSON.stringify(a.api('familyGet')).includes(entry.code));
  const code=entry.code.toLowerCase().match(/.{1,4}/g).join(' - ');
  assert.deepEqual(b.api('familyPreview',{code}),{name:'Nord',ownerLabel:'Oben',expires:entry.expires});
  fails('already-exists',()=>a.api('familyJoin',{code,label:'Gast'}));
  fails('already-exists',()=>b.api('familyJoin',{code,label:'OBEN'}));
  const race=await Promise.allSettled([b,c].map(p=>Promise.resolve().then(()=>p.api('familyJoin',{code,label:'Unten'}))));
  assert.equal(race.filter(x=>x.status==='fulfilled').length,1);
  assert.equal(race.find(x=>x.status==='rejected').reason.code,'not-found');
  fails('not-found',()=>c.api('familyPreview',{code}));
  const home=group(b,id);
  assert.equal(home.members.length,2);
  assert.ok(home.members.every(m=>m.summary===null && !m.categories.length));
  assert.ok(!JSON.stringify(home).includes(a.uid) && !JSON.stringify(home).includes(b.uid));
  assert.equal(home.me,member(a,id).id);
  assert.ok(!Object.hasOwn(member(a,id),'customIds'));
  assert.deepEqual(member(b,id).customIds,[]);
  assert.equal(group(c,id),undefined);
});

test('owners can revoke unused invitations, expiration is effective before sweeping',t=>{
  const {a,b,c,db}=fixture(t);
  const id=create(a);
  joinGroup(a,b,id);
  const entry=invite(a,id);
  const {inviteId,code}=entry;
  assert.equal(group(a,id).invites[0].id,inviteId);
  assert.deepEqual(group(b,id).invites,[]);
  denied(()=>b.api('familyRevoke',{id,inviteId}));
  denied(()=>b.api('familyInvite',{id}));
  a.api('familyRevoke',{id,inviteId});
  fails('not-found',()=>c.api('familyJoin',{code,label:'Dritter'}));
  const expired=invite(a,id);
  db.prepare('UPDATE family_invites SET expires=1 WHERE id=?').run(expired.inviteId);
  assert.deepEqual(group(a,id).invites,[]);
  fails('not-found',()=>c.api('familyPreview',{code:expired.code}));
  fails('not-found',()=>c.api('familyJoin',{code:expired.code,label:'Dritter'}));
});

test('only members can share their own current pantry, permissions and labels are group specific',t=>{
  const {a,b,c}=fixture(t);
  const first=create(a), second=create(c,'Süd');
  joinGroup(a,b,first); joinGroup(c,b,second);
  b.api('familyShare',{id:first,categories});
  assert.equal(member(a,first).summary,null);
  const inventory=example();
  b.save(inventory,1000);
  assert.equal(member(a,first).summary.updatedAt,1000);
  assert.equal(member(c,second).summary,null);
  assert.notEqual(member(a,first).id,member(c,second).id);
  inventory.stock.push(stock('water',5));
  b.save(inventory,2000);
  assert.equal(member(a,first).summary.liters,15);
  assert.equal(member(a,first).summary.updatedAt,2000);
  denied(()=>c.api('familyShare',{id:first,categories:all}));
  fails('invalid-argument',()=>b.api('familyShare',{id:first,categories,uid:a.uid}));
  fails('invalid-argument',()=>a.api('familyGet',{id:first}));
  fails('invalid-argument',()=>b.api('familyShare',{id:first,categories:['Gesundheit']}));
  fails('invalid-argument',()=>b.api('familyShare',{id:first,categories:['Wasser','Wasser']}));
  b.api('familyShare',{id:first,categories:[]});
  assert.equal(member(a,first).summary,null);
  b.api('familyLabel',{id:first,label:'West'});
  assert.ok(member(a,first,'West'));
  assert.ok(member(c,second,'Unten'));
});

test('individually authorized entries aggregate by normalized name and unit, never by ID or price',t=>{
  const {a,b,c}=fixture(t), first=create(a), second=create(c);
  joinGroup(a,b,first); joinGroup(c,b,second);
  b.save(example());
  const customIds=['rowA','rowB','rowD'];
  b.api('familyShare',{id:first,categories:[],customIds,pantryVersion:1});
  b.api('familyShare',{id:second,categories:[],customIds:['rowC']});
  assert.deepEqual(member(b,first).customIds,customIds);
  assert.deepEqual(member(b,first).customGrants[0],
    {id:'rowA',name:'Rote Bohnen',unit:'kg',category:'Essen'});
  const shared=member(a,first);
  assert.deepEqual(shared.summary.custom,[{name:'Rote Bohnen',unit:'kg',qty:1.75},{name:'Quellwasser',unit:'Kanister',qty:2}]);
  assert.equal(shared.summary.kcal,null);
  assert.equal(shared.summary.liters,null);
  assert.deepEqual(member(c,second).summary.custom,[{name:'Privat',unit:'kg',qty:100}]);
  assert.ok(!Object.hasOwn(shared,'customIds'));
  assert.ok(!Object.hasOwn(shared,'customGrants'));
  b.api('familyShare',{id:first,categories,customIds});
  const summary=member(a,first).summary;
  assert.equal(summary.liters,17.5);
  assert.equal(summary.kcal,5725);
  const raw=JSON.stringify(shared);
  for (const secret of ['rowA','rowB','rowC','rowD','PRIVATE_','9999.87','Regal','Kaufland','Privat','medication']) {
    assert.ok(!raw.includes(secret));
  }
  for(const disallowed of ['rowE','rowF','rowG','privateCart','missing']) {
    fails('failed-precondition',()=>b.api('familyShare',{id:first,categories:[],customIds:['rowA',disallowed]}));
    assert.deepEqual(member(b,first).customIds,customIds);
    assert.deepEqual(member(a,first).summary,summary);
  }
  fails('invalid-argument',()=>b.api('familyShare',{id:first,categories,customIds:Array.from({length:33},freshId)}));
  fails('invalid-argument',()=>b.api('familyShare',{id:first,categories,customIds:['rowA','rowA']}));
  b.api('familyShare',{id:first,categories});
  assert.deepEqual(member(a,first).summary.custom,[]);
});

test('stale dialogs, renamed rows, changed units and repurchases require fresh consent',t=>{
  const {db,a,b}=fixture(t), id=create(a);
  joinGroup(a,b,id);
  const state=example(), row=state.stock.find(x=>x.id==='rowA');
  b.save(state);
  const share=()=>b.api('familyShare',{id,categories:[],customIds:['rowA']});
  share();
  row.qty=9.5;
  b.save(state);
  assert.equal(member(a,id).summary.custom[0].qty,9.5);
  fails('aborted',()=>b.api('familyShare',{id,categories,customIds:['rowA'],pantryVersion:1}));
  for (const [field,changed] of [['name','Anders'],['unit','Stück'],['category','Gesundheit'],['place','Kochvorrat']]) {
    const old=row[field];
    row[field]=changed; b.save(state);
    row[field]=old; b.save(state);
    assert.deepEqual(member(b,id).customIds,[]);
    assert.equal(member(a,id).summary,null);
    share();
  }
  state.stock=state.stock.filter(x=>x!==row); b.save(state);
  state.stock.push(row); b.save(state);
  assert.equal(member(a,id).summary,null);
  share();
  db.prepare('DELETE FROM pantries WHERE uid=?').run(b.uid);
  b.save(state);
  assert.equal(member(a,id).summary,null);
});

test('joining, owner removal, departure, account deletion and dissolution cascade atomically',t=>{
  const {db,a,b,c}=fixture(t), id=create(a), other=create(c);
  joinGroup(a,b,id); joinGroup(c,b,other);
  b.save(example());
  const memberId=member(a,id).id;
  denied(()=>b.api('familyRemove',{id,memberId:group(a,id).me}));
  fails('failed-precondition',()=>a.api('familyLeave',{id}));
  fails('failed-precondition',()=>a.api('familyRemove',{id,memberId:group(a,id).me}));
  fails('not-found',()=>c.api('familyRemove',{id:other,memberId}));
  denied(()=>b.api('familyDelete',{id}));
  b.api('familyShare',{id,categories,customIds:['rowC']});
  a.api('familyRemove',{id,memberId});
  assert.equal(group(b,id),undefined);
  assert.ok(group(b,other));
  denied(()=>b.api('familyShare',{id,categories}));
  joinGroup(a,b,id);
  assert.notEqual(member(a,id).id,memberId);
  assert.equal(member(a,id).summary,null);
  b.api('familyLeave',{id:other});
  assert.equal(group(b,other),undefined);
  joinGroup(c,b,other);
  b.api('familyShare',{id:other,categories:[],customIds:['rowA']});
  const open=invite(a,id);
  a.remove();
  assert.equal(group(b,id),undefined);
  fails('not-found',()=>c.api('familyPreview',{code:open.code}));
  fails('unauthenticated',()=>a.api('familyGet'));
  b.remove();
  assert.equal(group(c,other).members.length,1);
  c.api('familyDelete',{id:other});
  for (const table of ['family_groups','family_members','family_invites','family_custom']) {
    assert.equal(db.prepare('SELECT count(*) AS n FROM '+table).get().n,0);
  }
  assert.deepEqual(db.prepare('PRAGMA foreign_key_check').all(),[]);
});

test('one account can belong to several groups, with at most twelve reserved or joined households',t=>{
  const {a,person}=fixture(t), id=create(a);
  const offers=Array.from({length:11},()=>invite(a,id));
  fails('resource-exhausted',()=>invite(a,id));
  for (const [i,{code}] of offers.entries()) person().api('familyJoin',{code,label:'Haushalt '+i});
  assert.equal(group(a,id).members.length,12);
  fails('resource-exhausted',()=>invite(a,id));
  for (let i=0;i<7;i++) create(a,'Verbund '+i);
  fails('resource-exhausted',()=>create(a,'Weiter'));
  assert.equal(a.api('familyGet').groups.length,8);
});

test('nutrition totals use matching known units only, never shopping, hygiene or unshared data',()=>{
  const state=model.fresh();
  state.stock=[
    stock('oats',2,{kcal:999999,liters:5000}),stock('water',2,{kcal:900000,liters:80}),
    own('a','Seife',2,{category:'Hygiene',kcal:9000,liters:1000}),
    own('b','Hafer',1,{category:'Essen',liters:200,kcal:150}),
    own('c','Quelle',3,{category:'Wasser',liters:2,kcal:30000}),
    own('d','Verband',10,{category:'Gesundheit',liters:500,kcal:40000})
  ];
  const inventory=projectPantry(state,all,321,undefined,['a','b','c','d']);
  assert.equal(inventory.kcal,3850);
  assert.equal(inventory.liters,9);
  assert.equal(inventory.custom.length,3);
  assert.equal(projectPantry(state,all,321).kcal,3700);
  assert.equal(projectPantry(state,all,321).liters,3);
});

test('authenticated HTTP integration keeps raw stock private and cascades account deletion',async t=>{
  const dataDir=mkdtempSync(join(tmpdir(),'rescue27-households-'));
  const server=require('./server').createServer({dataDir}).listen(0,'127.0.0.1');
  t.after(async()=>{
    await new Promise(resolve=>server.close(resolve));
    rmSync(dataDir,{recursive:true,force:true});
  });
  await once(server,'listening');
  const base='http://127.0.0.1:'+server.address().port+'/api/';
  async function send(path,body,token,status=200) {
    const response=await fetch(base+path,{method:'POST',redirect:'error',
      headers:{'Content-Type':'application/json','X-Rescue-Client':'app',...(token?{Authorization:'Bearer '+token}:{})},
      body:JSON.stringify(body)});
    const result=await response.json();
    assert.equal(response.status,status,body.action+' '+(result.error?.code || ''));
    return result;
  }
  async function household(name) {
    const password=randomUUID();
    const {token}=await send('register',{username:randomUUID(),password,name});
    return {api:(action,rest={},status)=>send('rescue',{action,...rest},token,status),
      remove:()=>send('delete',{password},token)};
  }
  await send('rescue',{action:'familyGet'},null,401);
  const a=await household('Erste'), b=await household('Zweite');
  const {id}=await a.api('familyCreate',{name:'Probe',label:'Oben'});
  await b.api('familyShare',{id,categories},403);
  const {code}=await a.api('familyInvite',{id});
  await b.api('familyJoin',{code,label:'Unten'});
  const state=example();
  const save=(baseVersion)=>b.api('pantryPut',{state,baseVersion,operationId:randomUUID()});
  const read=async()=> (await a.api('familyGet')).groups[0].members.find(m=>m.label==='Unten');
  await save(0);
  assert.equal((await read()).summary,null);
  await b.api('familyShare',{id,categories,customIds:['rowA'],pantryVersion:1});
  assert.equal((await read()).summary.custom[0].name,'Rote Bohnen');
  state.stock.find(s=>s.id==='rowA').name='Privat nach Änderung';
  await save(1);
  assert.deepEqual((await read()).summary.custom,[]);
  await b.api('familyShare',{id,categories,customIds:['rowA'],pantryVersion:1},409);
  await b.remove();
  assert.equal((await a.api('familyGet')).groups[0].members.length,1);
  await a.remove();
});
