'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {account,project,dep} = require('./helpers');
const {initializeApp} = dep('firebase-admin/app');
const {getStorage} = dep('firebase-admin/storage');
const {getFirestore} = dep('firebase-admin/firestore');
const app = initializeApp({projectId:project,storageBucket:project+'.appspot.com'});
const db = getFirestore(app);

async function forbidden(url, tokens, options={}) {
  for (const token of tokens) {
    const headers = {...options.headers};
    if (token) headers.Authorization = 'Bearer '+token;
    const res = await fetch(url,{...options,headers});
    assert.ok([403,401].includes(res.status), 'Unexpected direct access response '+res.status);
    await res.arrayBuffer();
  }
}
test('14 · Firestore blocks get/list/create/update/delete even with an owner token',async () => {
  const who = await account('Privat');
  const tokens = [null,who.token];
  const base = 'http://127.0.0.1:8080/v1/projects/'+project+'/databases/(default)/documents/profiles';
  const self = base+'/'+who.uid;
  await forbidden(base,tokens); await forbidden(self,tokens);
  const write = {method:'PATCH',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({fields:{name:{stringValue:'Falsch'}}})};
  await forbidden(self,tokens,write);
  await forbidden(base+'/other',tokens,write);
  await forbidden(self,tokens,{method:'DELETE'});
  assert.equal((await who.api('profile')).name,'Privat');
});
test('15 · Storage blocks raw file, metadata, listing, upload and removal',async () => {
  const who = await account('Privat');
  const tokens = [null,who.token];
  const path = 'photos/'+who.uid+'/restricted.jpg';
  await getStorage(app).bucket().file(path).save(Buffer.from('fixture'),{resumable:false});
  const base = 'http://127.0.0.1:9199/v0/b/'+project+'.appspot.com/o';
  const self = base+'/'+encodeURIComponent(path);
  await forbidden(self,tokens); await forbidden(self+'?alt=media',tokens);
  await forbidden(base+'?prefix=photos%2F',tokens);
  await forbidden(base+'?name='+encodeURIComponent(path)+'&uploadType=media',tokens,
    {method:'POST',headers:{'Content-Type':'image/jpeg'},body:'fixture'});
  await forbidden(self,tokens,{method:'DELETE'});
  assert.equal((await getStorage(app).bucket().file(path).exists())[0],true);
});

test('16 · Branched three-way graph, 120 devices, bounded paged search with read counts',async t => {
  const root = await account('Wurzel',{depth:4,relay:true,share:4});
  const group = [root.uid,...Array.from({length:120},(_,i) => 'fixture'+i)];
  const batch = db.batch();
  for (let i=0;i<group.length;i++) {
    const uid = group[i];
    const children = group.slice(i*3+1,i*3+4);
    const friends = i ? [...children,group[Math.floor((i-1)/3)]] : children;
    batch.set(db.doc('profiles/'+uid),{id:uid,name:'Test '+i,relay:true,depth:4,share:4,
      friends,keys:[],blocked:[],village:[]});
    if (i) batch.set(db.doc('devices/'+uid),{ownerId:uid,id:uid,name:'Werkzeug '+i,
      share:4,number:String(i),note:'',place:'',category:'',version:1,reported:false,
      borrowerId:null,manual:false,conflict:[],pending:[],parties:[]});
  }
  await batch.commit();
  const ids = new Set();
  const start = performance.now();
  let pages = 0, cursor = null, profiles = 0, devices = 0, first = null;
  do {
    const result = await root.api('search',{cursor});
    assert.ok(result.items.length<=20 && !result.incomplete);
    for (const item of result.items) {
      assert.ok(!ids.has(item.id));
      ids.add(item.id);
    }
    cursor = result.cursor;
    pages++;
    profiles += result.stats.profileReads;
    devices += result.stats.deviceReads;
    first ??= {profiles,devices,ms:Math.round(performance.now()-start)};
    assert.ok(pages<12);
  } while (cursor);
  t.diagnostic(JSON.stringify({first,pages,profiles,devices,ms:Math.round(performance.now()-start)}));
  assert.equal(ids.size,120);
});
