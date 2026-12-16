'use strict';

const {Timestamp} = require('firebase-admin/firestore');
const {randomId, hash, check, allowed, text, id, ref, connected, add} = require('./shared');
const {present} = require('./catalog');

const unavailable = () => check(false, 'already-exists', 'Schon vergeben');
const stale = () => check(false,'failed-precondition','Der Stand hat sich geändert. Bitte neu laden.');
const free = {borrowerId:null, manual:false, reported:false, conflict:[], eligible:[], loanBase:null};
const ownersOnly = new Set(['save','remove','replaceCode','approve','assign','decline','return','resolve']);
const tag = d => ref('labels',hash(d.code));
const labels = new Set(['save','replaceCode']);

function participants(d) {
  const members = [...d.pending.map(row => row.uid)];
  if (d.borrowerId) members.push(d.borrowerId);
  return members.length ? [...new Set([d.ownerId,...members])] : [];
}

async function mutate(c, me, data, uploaded) {
  const {tx,uid} = c, {action} = data;
  if (data.offline) check(data.opId && Number.isInteger(data.version) && data.version >= 1);
  // A replayed mutation must never re-lend a returned item or resurrect a request.
  // Never cache full documents: a replay must observe revocations and redactions.
  const key = data.opId ? ref('operations',hash(uid+'|'+id(data.opId))) : null;
  const previous = key && (await tx.get(key)).data();
  if (previous) {
    check(previous.action === action && previous.source === (data.id || '') &&
      previous.target === (data.uid || ''), 'invalid-argument', 'Vorgangsnummer bereits verwendet.');
    if (!labels.has(action)) return {response:{ok:true,...(previous.conflict?{conflict:true}:{})}};
    const existing = (await tx.get(ref('devices', previous.id))).data();
    allowed(existing && existing.ownerId === uid && !existing.removed);
    return {response:await present(c,me,existing,0)};
  }

  const creating = action === 'save' && !data.id;
  const device = creating ? {
    id:randomId(), ownerId:uid, version:0, share:me.share, code:randomId(),
    number:randomId().replace(/[_-]/g,'').slice(0,8).toUpperCase(),
    name:'', category:'', place:'', note:'', photo:null, pending:[], ...free
  } : (await tx.get(ref('devices',id(data.id)))).data();
  allowed(device);
  const d = device, owner = d.ownerId === uid;
  if (ownersOnly.has(action)) allowed(owner);
  if (d.removed) allowed(['return','report','resolve'].includes(action));
  let oldPhoto = null, erase = false, conflict = false;
  const mismatch = data.version != null && data.version !== d.version;
  const writes = [];
  if (action === 'save') {
    if (mismatch && !creating) stale();
    d.name = text(data.name,100,true);
    for (const [field,max] of [['category',60],['place',100],['note',500]]) {
      if (field in data) d[field] = text(data[field],max);
    }
    if (data.share != null) {
      check(Number.isInteger(data.share) && data.share >= 0 && data.share <= 4);
      d.share = data.share;
    }
    if (typeof data.photo === 'string') {
      oldPhoto = d.photo;
      d.photo = uploaded || null;
    }
    if (creating) writes.push(() => tx.create(tag(d), {deviceId:d.id,uid}));
    d.version++;
  } else if (action === 'remove') {
    if (mismatch) stale();
    writes.push(() => tx.delete(tag(d)));
    oldPhoto = d.photo;
    if (d.borrowerId) {
      Object.assign(d,{removed:true,share:0,pending:[],photo:null,note:'',category:'',place:''});
      d.version++;
    } else erase = true;
  } else if (action === 'replaceCode') {
    if (mismatch) stale();
    const before = tag(d);
    d.code = randomId();
    d.version++;
    writes.push(() => { tx.delete(before); tx.create(tag(d),{deviceId:d.id,uid}); });
  } else if (action === 'request') {
    allowed(!owner && await c.degree(me,d) != null);
    if (d.borrowerId) unavailable();
    if (mismatch) stale();
    if (!d.pending.some(r => r.uid === uid)) {
      check(d.pending.length < 50,'resource-exhausted','Zu viele offene Anfragen.');
      d.pending.push({uid, message:text(data.message ?? '',500)});
    }
  } else if (action === 'decline' || action === 'withdraw') {
    if (mismatch) stale();
    const requester = action === 'decline' ? id(data.uid) : uid;
    d.pending = d.pending.filter(r => r.uid !== requester);
  } else if (action === 'approve' || action === 'assign') {
    const target = id(data.uid), peer = await c.user(target);
    allowed(peer && target !== uid);
    const manual = action === 'assign';
    allowed(manual ? connected(me,peer) : await c.degree(peer,d) != null);
    if (d.borrowerId) {
      // Only a competing offline action based on the same recorded snapshot
      // produces a reconciliation. An ordinary double tap can never reserve it.
      if (d.borrowerId !== target) {
        if (!data.offline || data.version !== d.loanBase) unavailable();
        allowed(manual || d.eligible.includes(target));
        check(d.conflict.length < 20,'resource-exhausted','Bitte kläre zuerst die Ausleihe.');
        d.conflict = add(add(d.conflict,d.borrowerId),target);
        d.version++;
        conflict = true;
      }
    } else {
      if (mismatch) stale();
      const eligible = d.pending.map(row => row.uid);
      allowed(manual || eligible.includes(target));
      Object.assign(d,{borrowerId:target, manual, eligible, loanBase:d.version, pending:[]});
      d.version++;
    }
  } else if (action === 'resolve') {
    if (mismatch) stale();
    const target = id(data.uid);
    allowed(d.conflict.includes(target));
    if (target !== d.borrowerId) {
      const peer = await c.user(target);
      allowed(peer && (connected(me,peer) || await c.degree(peer,d) != null));
    }
    Object.assign(d,{borrowerId:target, conflict:[], manual:true, reported:false, loanBase:null, eligible:[]});
    d.version++;
  } else if (action === 'report') {
    allowed(d.borrowerId === uid);
    if (mismatch) stale();
    d.reported = true;
  } else if (action === 'return') {
    if (mismatch && d.borrowerId) stale();
    check(!d.conflict.length,'failed-precondition','Bitte wähle zuerst aus, wer das Gerät hat.');
    if (d.borrowerId) {
      Object.assign(d,free);
      d.version++;
    }
    erase = !!d.removed;
  } else check(false);

  d.parties = participants(d);
  const response = labels.has(action) ? await present(c,me,d,0) :
    {ok:true,...(conflict ? {conflict:true} : {})};
  for (const write of writes) write();
  if (erase) tx.delete(ref('devices',d.id));
  else if (creating) tx.create(ref('devices',d.id),d);
  else tx.set(ref('devices',d.id),d);
  if (key) tx.create(key, {uid,action,id:d.id,source:data.id || '',target:data.uid || '',conflict,
    expires:Timestamp.fromMillis(Date.now()+90*86400000)});
  return {response,oldPhoto,used:!!uploaded && d.photo===uploaded};
}
module.exports = {mutate, participants, free};
