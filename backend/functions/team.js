'use strict';

const {Timestamp,FieldValue} = require('firebase-admin/firestore');
const {db,randomId,id,text,check,allowed,hash,ref,profile,connected,summary} = require('./shared');

const teamFields = {
  teamGet:[], teamCreate:['name'], teamInvite:['uid','role'], teamJoin:['id','decline'],
  teamLeave:[], teamMember:['uid','role'], teamTask:['id','title','uid','status','due','note','version'],
  teamNote:['text']
};
const teamActions = new Set(Object.keys(teamFields));
const teamRef = key => ref('teams',key);
const offerRef = key => ref('teamOffers',key);
const OWNER = 'Leitung', COORD = 'Koordination', REPORT = 'Lage';
const roles = [COORD,REPORT];
const states = ['Offen','In Arbeit','Erledigt'];
const member = (team,uid) => team?.members.find(m => m.uid === uid);
const full = ok => check(ok,'resource-exhausted','Bitte schaffe zuerst wieder Platz im Team.');
const pairKey = (a,b) => hash([a,b].sort().join('|'));
const ok = {ok:true};
async function offers(tx,field,key,active=true) {
  let query = db.collection('teamOffers').where(field,'==',key);
  if (active) query = query.where('expires','>',Timestamp.now());
  const docs = await tx.get(query);
  return docs.docs.map(doc => doc.data());
}
async function group(tx,person) {
  if (!person.teamId) return null;
  const team = (await tx.get(teamRef(person.teamId))).data();
  allowed(team && member(team,person.id));
  return team;
}
async function view(c,me,team) {
  const people = await c.load(me.friends);
  const friends = people.filter(p => connected(me,p)).map(summary);
  const invites = [];
  for (const offer of await offers(c.tx,'recipient',me.id)) {
    const lead = await c.user(offer.owner);
    if (!connected(me,lead) || lead.teamId !== offer.teamId) continue;
    invites.push({id:offer.id,name:offer.name,ownerName:lead.name,role:offer.role,
      expires:offer.expires.toMillis()});
  }
  const answer = {uid:me.id,team:null,invites,friends};
  if (!team) return answer;
  const role = member(team,me.id).role;
  const accounts = await c.load(team.members.map(m => m.uid));
  const names = new Map(accounts.filter(Boolean).map(p=>[p.id,p.name]));
  const members = team.members.filter(m => names.has(m.uid)).map(m=>({...m,name:names.get(m.uid)}));
  const pending = [];
  if (team.owner === me.id) {
    for (const offer of await offers(c.tx,'teamId',team.id)) {
      const target = await c.user(offer.recipient);
      if (connected(me,target)) pending.push({uid:target.id,name:target.name,role:offer.role});
    }
  }
  const notes = team.notes.map(({id,uid,at,text})=>({id,name:names.get(uid) || 'Ehemaliges Mitglied',at,text}));
  answer.team = {id:team.id,name:team.name,members,role,tasks:team.tasks,notes,pending};
  return answer;
}

async function invite(c,me,team,data) {
  allowed(team.owner === me.id);
  const peer = id(data.uid);
  check(roles.includes(data.role));
  allowed(connected(me,await c.user(peer)) && !member(team,peer));
  const active = await offers(c.tx,'teamId',team.id);
  check(!active.some(p => p.recipient === peer),'already-exists','Einladung bereits verschickt.');
  full(active.length + team.members.length < 30);
  full((await offers(c.tx,'recipient',peer)).length < 30);
  const key = randomId();
  c.tx.create(offerRef(key), {id:key,teamId:team.id,name:team.name,owner:me.id,recipient:peer,
    pair:pairKey(me.id,peer),role:data.role,expires:Timestamp.fromMillis(Date.now()+48*3600000)});
}
async function join(c,me,data) {
  const key = offerRef(id(data.id));
  const offer = (await c.tx.get(key)).data();
  allowed(offer && offer.recipient === me.id && offer.expires.toMillis() > Date.now());
  if (data.decline === true) {
    c.tx.delete(key);
    return;
  }
  check(data.decline == null || data.decline === false);
  check(!me.teamId,'failed-precondition','Verlasse zuerst dein aktuelles Team.');
  const team = (await c.tx.get(teamRef(offer.teamId))).data();
  allowed(team && team.owner === offer.owner && connected(me,await c.user(offer.owner)));
  full(team.members.length < 30);
  team.members.push({uid:me.id,role:offer.role});
  c.tx.update(profile(me.id),{teamId:team.id});
  c.tx.set(teamRef(team.id),team);
  c.tx.delete(key);
}

// A removed person loses all access. Release their assignments, invalidate old
// task versions and retain the text of shared notes without the profile link.
function detach(tx,team,uid) {
  team.members = team.members.filter(m => m.uid !== uid);
  for (const task of team.tasks) if (task.uid === uid) {
    task.uid = '';
    task.version++;
  }
  for (const note of team.notes) if (note.uid === uid) note.uid = '';
  tx.set(teamRef(team.id),team);
  tx.update(profile(uid),{teamId:FieldValue.delete()});
}
async function leave(tx,team,uid) {
  if (team.owner !== uid) return detach(tx,team,uid);
  const outstanding = await offers(tx,'teamId',team.id,false);
  for (const m of team.members) tx.update(profile(m.uid),{teamId:FieldValue.delete()});
  for (const offer of outstanding) tx.delete(offerRef(offer.id));
  tx.delete(teamRef(team.id));
}

async function changeMember(c,me,team,data) {
  allowed(team.owner === me.id && data.uid !== me.id);
  const peer = id(data.uid);
  const entry = member(team,peer);
  if (data.role === 'remove') {
    if (entry) return detach(c.tx,team,peer);
    const offer = (await offers(c.tx,'teamId',team.id)).find(o=>o.recipient===peer);
    allowed(offer);
    c.tx.delete(offerRef(offer.id));
    return;
  }
  allowed(entry && connected(me,await c.user(peer)));
  check(roles.includes(data.role));
  entry.role = data.role;
  c.tx.set(teamRef(team.id),team);
}

function changeTask(me,team,input) {
  const role = member(team,me.id).role;
  const existing = input.id ? team.tasks.find(t=>t.id===id(input.id)) : null;
  if (input.id) allowed(existing);
  if (role === REPORT) {
    allowed(existing && existing.uid === me.id && states.includes(input.status));
    for (const field of ['title','uid','due','note']) {
      allowed(input[field] == null || input[field] === existing[field]);
    }
  }
  if (existing) {
    check(input.version === existing.version,'failed-precondition','Aufgabe wurde geändert. Bitte neu laden.');
    if (input.status === 'Entfernt') {
      team.tasks = team.tasks.filter(t => t.id !== existing.id);
      return;
    }
  } else full(team.tasks.length < 100);
  const task = existing || {id:randomId(),uid:'',status:'Offen',due:0,note:'',version:0};
  task.title = text(input.title ?? task.title,100,true);
  task.note = text(input.note ?? task.note,500);
  task.due = input.due ?? task.due;
  task.status = input.status ?? task.status;
  task.uid = input.uid ?? task.uid;
  check(states.includes(task.status) && Number.isSafeInteger(task.due) && task.due >= 0 &&
    task.due < 253402300800000);
  allowed(task.uid === '' || member(team,task.uid));
  task.version++;
  if (!existing) team.tasks.unshift(task);
}

async function teamAction(c,me,data) {
  const tx = c.tx, action = data.action;
  check(Object.keys(data).every(k => ['action','opId','expectedTeam',...teamFields[action]].includes(k)));
  const team = await group(tx,me);
  if ('expectedTeam' in data) {
    check(team && data.expectedTeam === team.id,'failed-precondition','Team gewechselt. Bitte neu laden.');
  }
  if (action === 'teamGet') return view(c,me,team);
  // A retry can only acknowledge exactly the original mutation. The ledger
  // contains no journal text, credentials, team membership or plaintext tasks.
  const key = data.opId ? ref('operations',hash(me.id+'|'+id(data.opId))) : null;
  const fingerprint = hash(JSON.stringify([action,data.expectedTeam,...teamFields[action].map(k=>data[k])]));
  if (key) {
    const before = (await tx.get(key)).data();
    if (before) {
      check(before.fingerprint === fingerprint,'invalid-argument','Vorgangsnummer bereits verwendet.');
      return ok;
    }
  }
  if (action === 'teamCreate') {
    check(!team,'failed-precondition','Du hast bereits ein Team.');
    const key = randomId();
    tx.create(teamRef(key), {id:key,name:text(data.name,60,true),owner:me.id,
      members:[{uid:me.id,role:OWNER}],tasks:[],notes:[]});
    tx.update(profile(me.id),{teamId:key});
  } else if (action === 'teamJoin') {
    await join(c,me,data);
  } else {
    allowed(team);
    if (action === 'teamInvite') await invite(c,me,team,data);
    else if (action === 'teamLeave') await leave(tx,team,me.id);
    else if (action === 'teamMember') await changeMember(c,me,team,data);
    else {
      if (action === 'teamTask') changeTask(me,team,data);
      else if (action === 'teamNote') {
        team.notes.unshift({id:randomId(),at:Date.now(),uid:me.id,text:text(data.text,1000,true)});
        team.notes = team.notes.slice(0,100);
      } else check(false);
      tx.set(teamRef(team.id),team);
    }
  }
  if (key) tx.create(key,{uid:me.id,action,fingerprint,expires:Timestamp.fromMillis(Date.now()+90*86400000)});
  return ok;
}

// Called within the same transaction as removing the friendship or blocking.
async function disconnectTeam(tx,a,b) {
  const pair = await offers(tx,'pair',pairKey(a.id,b.id),false);
  if (a.teamId && a.teamId === b.teamId) {
    const team = await group(tx,a);
    if (team.owner === a.id || team.owner === b.id) {
      detach(tx,team,team.owner === a.id ? b.id : a.id);
    }
  }
  for (const offer of pair) tx.delete(offerRef(offer.id));
}
async function eraseTeamMembership(uid) {
  await db.runTransaction(async tx => {
    const me = (await tx.get(profile(uid))).data();
    const invitations = await offers(tx,'recipient',uid,false);
    if (me?.teamId) await leave(tx,await group(tx,me),uid);
    for (const offer of invitations) tx.delete(offerRef(offer.id));
  });
}
module.exports = {teamAction,teamActions,eraseTeamMembership,disconnectTeam};
