'use strict';

const {FieldValue} = require('./runtime');
const {db, auth, bucket, ref, profile, hash, check, without, randomId} = require('./shared');
const {participants} = require('./lending');
const {quotaFor} = require('./bridge');
const {eraseTeamMembership} = require('./team');

async function purge(query, remove = doc => doc.ref.delete()) {
  for (;;) {
    const page = await query.limit(50).get();
    if (page.empty) return;
    await Promise.all(page.docs.map(remove));
  }
}

async function deleteAccount(token,uid) {
  check(Number.isFinite(token?.auth_time) && token.auth_time <= Date.now()/1000+30 && Date.now()/1000-token.auth_time <= 300,
    'failed-precondition','Bitte melde dich vor dem Löschen erneut an.');
  const self = profile(uid);
  const marker = await self.get();
  if (marker.exists) {
    // Deletion can be retried after interruption. Never remove the Auth account
    // until the protected records have been cleaned up.
    await self.update({deleting:true});
    await eraseTeamMembership(uid);
    await quotaFor(uid).delete();
    for (const field of ['friends','blocked','village']) {
      await purge(db.collection('profiles').where(field,'array-contains',uid),
        doc => doc.ref.update({[field]:FieldValue.arrayRemove(uid)}));
    }
    await purge(db.collection('devices').where('ownerId','==',uid),async doc => {
      const d = doc.data();
      await ref('labels',hash(d.code)).delete();
      await doc.ref.delete();
    });
    for (const field of ['parties','eligible','conflict']) {
      await purge(db.collection('devices').where(field,'array-contains',uid), doc =>
        db.runTransaction(async tx => {
          const d = (await tx.get(doc.ref)).data();
          if (!d) return;
          d.pending = d.pending.filter(p => p.uid !== uid);
          d.eligible = without(d.eligible,uid);
          d.conflict = without(d.conflict,uid);
          if (d.borrowerId === uid) {
            // Keep the owner's return route without retaining the deleted UID.
            d.borrowerId = 'removed-'+randomId();
            d.reported = true;
            d.version++;
          }
          if (d.conflict.length < 2) d.conflict = [];
          d.parties = participants(d);
          tx.set(doc.ref,d);
        }));
    }
    for (const [collection,field] of [['operations','uid'],['operations','target'],['invites','uid'],['registrations','uid'],
      ['mail','from'],['mail','to'],['labels','uid']]) {
      await purge(db.collection(collection).where(field,'==',uid));
    }
    await purge(db.collection('revocations').where('members','array-contains',uid));
    await bucket().deleteFiles({prefix:'photos/'+uid+'/'});
    await self.delete();
  }
  await auth.deleteUser(uid);
  return {ok:true};
}

module.exports = {deleteAccount};
