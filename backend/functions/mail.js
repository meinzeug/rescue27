'use strict';
const {readCard,readEnvelope} = require('./transport');
const {Timestamp} = require('firebase-admin/firestore');
const {db, hash, check, allowed, text, id, ref, profile, mutual} = require('./shared');

function mailRef(from,to,key) {
  return ref('mail',hash([from,to,key].join('|')));
}
async function mailbox(c,me,data) {
  const {tx,uid} = c;
  const {action} = data;
  if (action === 'registerKey') {
    const keyId = id(data.keyId), card = text(data.card,8192,true);
    readCard(keyId,card);
    const owner = ref('registrations',keyId);
    const before = (await tx.get(owner)).data();
    allowed(!before || before.uid===uid);
    const other = me.keys.find(k => k.keyId === keyId);
    if (other?.card !== card) {
      check(other || me.keys.length < 12,'resource-exhausted','Zu viele registrierte Handys.');
      tx.set(owner,{uid});
      tx.update(profile(uid), {keys:[...me.keys.filter(k=>k.keyId!==keyId),{keyId,card}]});
    }
    return {ok:true};
  }
  if (action === 'removeKey') {
    const key = id(data.keyId);
    if (me.keys.some(k=>k.keyId===key)) tx.delete(ref('registrations',key));
    tx.update(profile(uid),{keys:me.keys.filter(k=>k.keyId!==key)});
    return {ok:true};
  }
  if (action === 'mailPull') {
    const target = data.keyId || me.keys[0]?.keyId;
    if (!target) return {items:[]};
    allowed(me.keys.some(k=>k.keyId===target));
    const list = await tx.get(db.collection('mail').where('inbox','==',hash(uid+'|'+target))
      .where('pending','==',true).orderBy('expires').limit(20));
    const senders = [...new Set(list.docs.map(doc => doc.data().from))];
    const contacts = await c.load(senders);
    const revoked = senders.length ? await tx.getAll(...senders.map(sender =>
      ref('revocations',hash([sender,uid].sort().join('|'))))) : [];
    const items = [];
    for (const doc of list.docs) {
      const m = doc.data(), i = senders.indexOf(m.from);
      if (m.expires.toMillis() <= Date.now() || !mutual(me,contacts[i]) ||
          (revoked[i].data()?.time || 0) >= m.created) {
        tx.delete(doc.ref);
        continue;
      }
      items.push({uid:m.from,id:m.id,envelope:m.envelope,expires:m.expires.toMillis()});
    }
    return {items};
  }
  const peer = id(data.uid);
  if (action === 'mailDelete') {
    // Deleting an inbox item only changes transport state. It is not a receipt.
    const msg = mailRef(peer,uid,id(data.id)), doc = await tx.get(msg);
    if (doc.exists) tx.update(msg,{pending:false,envelope:''});
    return {ok:true};
  }
  const contact = await c.user(peer);
  allowed(mutual(me,contact));
  if (action === 'keys') return {keys:contact.keys};
  const key = id(data.id);
  const now = Date.now();
  check(Number.isSafeInteger(data.expires) && data.expires>now && data.expires<=now+7*86400000);
  const envelope = text(data.envelope,102400,true);
  check(Buffer.byteLength(envelope)<=102400);
  const target = readEnvelope(me,contact,data,envelope);
  const msg = mailRef(uid,peer,key), existing = (await tx.get(msg)).data();
  if (!existing) tx.create(msg, {from:uid,to:peer,inbox:hash(peer+'|'+target),id:key,created:now,pending:true,
    envelope,expires:Timestamp.fromMillis(data.expires)});
  return {ok:true};
}
module.exports = {mailbox};
