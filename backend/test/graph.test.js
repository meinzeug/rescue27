'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {seed,link,deny,dep} = require('./helpers');
const sharp = dep('sharp');
const found = (actor,query='') => actor.api('search',{query}).then(r => r.items.filter(d=>d.degree>0));

test('02 · Six accounts in a chain expose exactly one through four foreign devices',async t => {
  const people = await seed('ABCDEF');
  for (let i=0;i<people.length;i++) {
    await people[i].api('save',{name:'Gerät '+i});
    if (i) await link(people[i-1],people[i]);
  }
  const [a,,,d,,f] = people;
  for (let radius=1;radius<=4;radius++) {
    await a.api('profile',{depth:radius});
    const rows = await found(a);
    assert.deepEqual(rows.map(x=>x.degree).sort(),Array.from({length:radius},(_,i)=>i+1));
    assert.ok(!rows.some(x=>x.ownerId===f.uid));
    assert.ok(rows.every(x=>!('code' in x) && !('friends' in x)));
  }
  await t.test('03 · Alternate route is shortest and deduplicated',async () => {
    await link(a,d);
    const rows = await found(a);
    assert.equal(rows.filter(x=>x.ownerId === d.uid).length,1);
    assert.equal(rows.find(x=>x.ownerId === d.uid).degree,1);
    assert.equal(rows.find(x=>x.ownerId === f.uid).degree,3);
  });
});

test('04 · Device, photo, QR, invitations and approval use current sharing limits',async () => {
  const [a,b,c] = await seed('ABC');
  await link(a,b); await link(b,c);
  const buffer = await sharp({create:{width:24,height:28,channels:3,background:'orange'}})
    .withExif({IFD0:{Artist:'Private test metadata'}}).jpeg().toBuffer();
  const saved = await c.api('save',{name:'Winkelschleifer',share:1,photo:buffer.toString('base64')});
  const args = {id:saved.id};
  assert.equal((await found(a,'Flex')).length,0);
  for (const action of ['detail','photo','request']) await deny(a.api(action,args));
  await deny(a.api('scan',{code:saved.code}));
  await c.api('save',{...args,name:saved.name,share:2});
  assert.equal((await found(a,'Flex')).length,1);
  assert.equal((await a.api('detail',args)).degree,2);
  assert.equal((await a.api('scan',{code:saved.code})).id,saved.id);
  const photo = await a.api('photo',args);
  const metadata = await sharp(Buffer.from(photo.photo,'base64')).metadata();
  assert.equal(metadata.format,'jpeg');
  assert.equal(metadata.exif,undefined);
  await a.api('request',args);
  await b.api('profile',{relay:false});
  assert.equal((await found(a)).length,0);
  assert.equal((await found(b)).length,1);
  await deny(c.api('approve',{...args,uid:a.uid}));
  for (const action of ['detail','photo','request']) await deny(a.api(action,args));
  await deny(a.api('scan',{code:saved.code}));
  await b.api('profile',{relay:true});
  await a.api('profile',{depth:1});
  await deny(a.api('photo',args));
  await deny(c.api('approve',{...args,uid:a.uid}));
});

test('05 · Losing one of two paths preserves access, a block closes both',async () => {
  const [a,b,c,d] = await seed('ABCD');
  for (const pair of [[a,b],[b,c],[a,d],[d,c]]) await link(...pair);
  const tool = await c.api('save',{name:'Gartenschere'});
  assert.equal((await found(a)).length,1);
  await d.api('removeFriend',{uid:c.uid});
  assert.equal((await found(a)).length,1);
  await link(d,c);
  await c.api('block',{uid:a.uid});
  assert.equal((await found(a)).length,0);
  await deny(a.api('request',{id:tool.id,ownerId:a.uid,degree:1}));
  await deny(a.api('detail',{id:tool.id}));
  await deny(a.api('scan',{code:tool.code}));
  await c.api('unblock',{uid:a.uid});
  assert.equal((await found(a)).length,1);
});
