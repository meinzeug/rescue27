'use strict';
const {randomInt} = require('node:crypto');
const {Timestamp} = require('firebase-admin/firestore');
const {disconnectTeam} = require('./team');
const {check, allowed, text, id, ref, profile, blocked, connected, summary, without, add, hash} = require('./shared');

function makeProfile(uid, name) {
  return {id:uid, name, depth:1, share:1, relay:false, friends:[], blocked:[], village:[], keys:[]};
}
const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const newCode = () => Array.from({length:10}, () => alphabet[randomInt(alphabet.length)]).join('');
const invitation = code => ref('invites',hash(code));
const already = 'Ihr seid schon befreundet.';
const invalid = 'Diese Einladung ist nicht mehr gültig.';

async function social(c, me, data) {
  const {tx, uid} = c;
  const {action} = data;
  if (action === 'profile' || action === 'friends') {
    const patch = {};
    if (action === 'profile') {
      if ('name' in data) patch.name = text(data.name,60,true);
      for (const key of ['depth','share']) if (key in data) {
        check(Number.isInteger(data[key]) && data[key] >= (key === 'share' ? 0 : 1) && data[key] <= 4);
        patch[key] = data[key];
      }
      if ('relay' in data) {
        check(typeof data.relay === 'boolean');
        patch.relay = data.relay;
      }
    }
    const people = await c.load([...me.friends, ...me.blocked]);
    const friends = [], excluded = [];
    for (const p of people) {
      if (!p) continue;
      if (me.blocked.includes(p.id)) {
        excluded.push(summary(p));
      } else if (connected(me,p)) {
        const village = me.village.includes(p.id), invited = p.village.includes(me.id);
        friends.push({...summary(p),village,invited,mutual:village && invited});
      }
    }
    if (Object.keys(patch).length) tx.update(profile(uid),patch);
    if (action === 'friends') return {friends};
    return {id:uid, name:me.name, depth:me.depth, share:me.share, relay:me.relay,
      ...patch, friends, blocked:excluded};
  }
  if (action === 'invite') {
    const code = newCode(), expires = Date.now()+24*3600000;
    tx.create(invitation(code), {uid,expires:Timestamp.fromMillis(expires)});
    return {code,name:me.name,expires};
  }
  if (action === 'preview' || action === 'accept') {
    const code = text(data.code,20,true).toUpperCase();
    check(code.length === 10 && [...code].every(ch => alphabet.includes(ch)));
    const token = (await tx.get(invitation(code))).data();
    check(token && token.expires.toMillis() > Date.now(), 'not-found', invalid);
    check(token.uid !== uid, 'failed-precondition', 'Das ist deine eigene Einladung.');
    const peer = await c.user(token.uid);
    check(peer && !blocked(me,peer), 'not-found', invalid);
    check(!connected(me,peer),'already-exists',already);
    if (action === 'accept') {
      check(me.friends.length < 150 && peer.friends.length < 150, 'resource-exhausted', 'Freundesliste voll.');
      tx.update(profile(uid), {friends:add(me.friends,peer.id)});
      tx.update(profile(peer.id), {friends:add(peer.friends,uid)});
      tx.delete(invitation(code));
    }
    return summary(peer);
  }
  const other = id(data.uid);
  check(other !== uid);
  const peer = await c.user(other);
  if (action === 'unblock') {
    tx.update(profile(uid), {blocked:without(me.blocked,other)});
    return {ok:true};
  }
  if (action === 'village') {
    allowed(connected(me,peer));
    check(typeof data.enabled === 'boolean');
    tx.update(profile(uid), {village:(data.enabled ? add : without)(me.village,other)});
    if (!data.enabled) markRevoked(tx,me,peer);
    return {ok:true};
  }
  if (action === 'block' && me.blocked.includes(other)) return {ok:true};
  allowed(peer && (action === 'block' ? (await c.graph(me)).distance.has(other) : connected(me,peer)));
  const patch = {friends:without(me.friends,other), village:without(me.village,other)};
  await disconnectTeam(tx,me,peer);
  if (action === 'block') patch.blocked = add(me.blocked,other);
  tx.update(profile(uid),patch);
  tx.update(profile(other), {friends:without(peer.friends,uid), village:without(peer.village,uid)});
  markRevoked(tx,me,peer);
  return {ok:true};
}

// Rotating the shared epoch prevents pre-revocation mail reappearing on rejoining.
function markRevoked(tx,a,b) {
  tx.set(ref('revocations',hash([a.id,b.id].sort().join('|'))), {members:[a.id,b.id], time:Date.now()});
}
module.exports = {makeProfile,social};
