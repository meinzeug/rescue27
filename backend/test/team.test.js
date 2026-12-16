'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {account,call,link,seed,deny,project,dep,randomUUID} = require('./helpers');
const {getFirestore,Timestamp} = dep('firebase-admin/firestore');
const db = getFirestore(dep('firebase-admin/app').initializeApp({projectId:project}));
const read = actor => actor.api('teamGet');
const get = actor => read(actor).then(r=>r.team);
const change = (actor,action,data={}) => actor.api(action,{opId:randomUUID(),...data});
const invalid = promise => assert.rejects(promise,{code:'INVALID_ARGUMENT'});
const conflict = promise => assert.rejects(promise,{code:'FAILED_PRECONDITION'});
const create = actor => change(actor,'teamCreate',{name:'Am Wasserturm'});
const alter = (lead,friend,role) => change(lead,'teamMember',{uid:friend.uid,role});
async function invite(lead,friend,role='Lage') {
  await change(lead,'teamInvite',{uid:friend.uid,role});
  const {invites} = await read(friend);
  assert.equal(invites.length,1); return invites[0];
}
async function bringIn(lead,friend,role) {
  await link(lead,friend);
  const {id} = await invite(lead,friend,role);
  await change(friend,'teamJoin',{id});
}

test('22 · Private team, no global administrator, one-use invitation with explicit acceptance',async () => {
  const [a,b,c,d] = await seed('ABCD');
  await assert.rejects(call(null,'teamGet'),{code:'UNAUTHENTICATED'});
  await create(a);
  await create(d);
  await link(a,b);
  const group = await get(a);
  assert.equal(group.role,'Leitung');
  assert.equal(group.members.length,1);
  assert.equal((await read(a)).uid,a.uid);
  assert.notEqual((await get(d)).id,group.id);
  await conflict(change(d,'teamNote',{text:'Falscher Schreibtisch',expectedTeam:group.id}));
  await conflict(change(d,'teamLeave',{expectedTeam:group.id}));
  await change(a,'teamNote',{text:'Übung läuft',expectedTeam:group.id});
  assert.equal((await get(a)).notes.length,1);
  await invalid(d.api('teamGet',{teamId:group.id}));
  await invalid(change(c,'teamCreate',{name:'Übernahme',role:'Leitung'}));
  await deny(change(a,'teamInvite',{uid:c.uid,role:'Lage'}));
  await invalid(change(a,'teamInvite',{uid:b.uid,role:'Leitung'}));
  const offer = await invite(a,b);
  assert.equal(offer.name,group.name);
  assert.equal(offer.role,'Lage');
  assert.equal((await get(a)).pending[0].uid,b.uid);
  assert.equal((await get(b)),null);
  await deny(change(c,'teamJoin',{id:offer.id}));
  await deny(change(b,'teamJoin',{id:group.id}));
  await invalid(change(b,'teamJoin',{id:offer.id,role:'Leitung'}));
  await change(b,'teamJoin',{id:offer.id});
  assert.equal((await get(b)).role,'Lage');
  assert.equal((await get(a)).pending.length,0);
  await deny(change(b,'teamJoin',{id:offer.id}));
  await deny(alter(b,a,'remove'));
  await deny(alter(d,b,'remove'));
  assert.equal((await get(d)).members.length,1);
  await conflict(create(b));
});

test('23 · Scoped tasks, role changes, revocation, conflict detection and journal deduplication',async () => {
  const [a,b,c,d] = await seed('ABCD');
  await create(a); await bringIn(a,b); await bringIn(a,c,'Koordination');
  const job = {title:'Radiomeldung notieren',uid:b.uid,status:'Offen',due:0,note:'Quelle und Uhrzeit'};
  await deny(change(b,'teamTask',job));
  await deny(change(c,'teamTask',{...job,uid:d.uid}));
  await deny(change(c,'teamInvite',{uid:d.uid,role:'Lage'}));
  await deny(alter(c,b,'Koordination'));
  await change(c,'teamTask',job);
  const first = (await get(b)).tasks[0];
  const start = {id:first.id,version:first.version,status:'In Arbeit'};
  await deny(change(b,'teamTask',{...start,uid:a.uid}));
  await deny(change(b,'teamTask',{...start,title:'Geändert'}));
  await deny(change(b,'teamTask',{...start,status:'Entfernt'}));
  await change(b,'teamTask',start);
  await conflict(change(c,'teamTask',start));
  await alter(a,c,'Lage');
  assert.equal((await get(c)).role,'Lage');
  await deny(change(c,'teamTask',{...start,version:2,status:'Erledigt'}));
  await alter(a,b,'Koordination');
  await change(b,'teamTask',{...start,version:2,status:'Erledigt'});
  const note = {opId:randomUUID(),text:'Übung beendet'};
  await change(b,'teamNote',note); await change(b,'teamNote',note);
  await invalid(change(b,'teamNote',{...note,text:'Überschrieben'}));
  await invalid(change(b,'teamNote',{text:'Ort',lat:12,lon:24}));
  await invalid(change(a,'teamTask',{...job,location:{lat:33,lon:22}}));
  assert.equal((await get(a)).notes.length,1);
  assert.equal((await get(c)).notes[0].name,'B');
  await alter(a,b,'remove');
  assert.equal((await get(b)),null);
  await deny(change(b,'teamNote',{text:'Fremd'}));
  await deny(change(b,'teamTask',{...start,version:4}));
  const current = await get(a);
  assert.equal(current.tasks[0].uid,'');
  assert.equal(current.tasks[0].version,4);
  assert.equal(current.notes[0].name,'Ehemaliges Mitglied');
  await change(a,'teamTask',{id:first.id,version:4,status:'Entfernt'});
  assert.equal((await get(a)).tasks.length,0);
});

test('24 · Decline, cancel, expiry, friendship removal and block invalidate old access',async () => {
  const [a,b,c] = await seed('ABC');
  await create(a);
  await link(a,b);
  const old = await invite(a,b);
  await change(b,'teamJoin',{id:old.id,decline:true});
  await deny(change(b,'teamJoin',{id:old.id}));
  const second = await invite(a,b);
  await alter(a,b,'remove');
  await deny(change(b,'teamJoin',{id:second.id}));
  const third = await invite(a,b);
  await db.doc('teamOffers/'+third.id).update({expires:Timestamp.fromMillis(Date.now()-1000)});
  assert.equal((await read(b)).invites.length,0);
  assert.equal((await get(a)).pending.length,0);
  await deny(change(b,'teamJoin',{id:third.id}));
  const fourth = await invite(a,b);
  await a.api('removeFriend',{uid:b.uid});
  await link(a,b);
  await deny(change(b,'teamJoin',{id:fourth.id}));
  await bringIn(a,c,'Koordination');
  await c.api('block',{uid:a.uid});
  assert.equal(await get(c),null);
  assert.equal((await get(a)).members.length,1);
  await deny(change(c,'teamTask',{title:'Falscher Zugriff'}));
});

test('25 · Leaving, owner dissolution and account deletion clean up team pointers and invitations',async () => {
  const [a,b,c,d] = await seed('ABCD');
  await create(a); await bringIn(a,b); await bringIn(a,c);
  await change(b,'teamLeave');
  assert.equal(await get(b),null);
  await link(a,d);
  const offer = await invite(a,d);
  const key = (await get(a)).id;
  await change(a,'teamLeave');
  assert.equal((await db.doc('teams/'+key).get()).exists,false);
  assert.equal(await get(c),null);
  await deny(change(d,'teamJoin',{id:offer.id}));
  await create(a);
  const join = await invite(a,b);
  await change(b,'teamJoin',{id:join.id});
  await b.api('deleteAccount');
  assert.equal((await get(a)).members.length,1);
  const join2 = await invite(a,c);
  await change(c,'teamJoin',{id:join2.id});
  await invite(a,d);
  await a.api('deleteAccount');
  assert.equal(await get(c),null);
  assert.equal((await read(d)).invites.length,0);
  await create(c);
});

test('26 · No direct team database access, bounded journal and 100-task limit',async () => {
  const a = await account('Leitung A'), b = await account('Unbeteiligtes Konto');
  await create(a);
  const team = await get(a);
  const url = 'http://127.0.0.1:8080/v1/projects/'+project+'/databases/(default)/documents/teams';
  for (const actor of [a,b]) for (const [path,method] of [[url,'GET'],[url+'/'+team.id,'GET'],[url+'/'+team.id,'DELETE']]) {
    const res = await fetch(path,{method,headers:{Authorization:'Bearer '+actor.token}});
    assert.equal(res.status,403);
    await res.arrayBuffer();
  }
  const tasks = Array.from({length:100},(_,i)=>({id:String(i),title:'Aufgabe '+i,uid:'',version:1,due:0,note:'',status:'Offen'}));
  const notes = Array.from({length:100},(_,i)=>({id:String(i),text:'Bericht '+i,uid:a.uid,at:Date.now()-i}));
  await db.doc('teams/'+team.id).update({tasks,notes});
  await assert.rejects(change(a,'teamTask',{title:'Zu viel'}),{code:'RESOURCE_EXHAUSTED'});
  await invalid(change(a,'teamNote',{text:'x'.repeat(1001)}));
  await change(a,'teamNote',{text:'Aktuell'});
  const data = await get(a);
  assert.equal(data.notes.length,100);
  assert.equal(data.notes[0].text,'Aktuell');
  assert.equal(data.notes[99].text,'Bericht 98');
  assert.equal(data.tasks.length,100);
});
