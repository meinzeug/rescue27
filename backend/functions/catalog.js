'use strict';

const {db, FieldPath, ref, id, text, check, allowed, hash, summary} = require('./shared');

function normalize(value) {
  return value.toLocaleLowerCase('de-DE').replace(/ß/g, 'ss').normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, ' ').trim();
}

const synonyms = [
  ['flex','winkelschleifer','trennschleifer'],
  ['akkubohrer','akkuschrauber','bohrschrauber'],
  ['bohrhammer','schlagbohrer','schlagbohrmaschine'],
  ['heckenschere','strauchschere'], ['gartenschere','rosenschere'],
  ['powerbank','zusatzakku','solarakku'],
  ['hochdruckreiniger','karcher']
];
function matches(device, query) {
  const searchable = normalize([device.name, device.number, device.category, device.note].join(' '));
  return normalize(query).split(' ').every(word =>
    (synonyms.find(group => group.includes(word)) || [word]).some(term => searchable.includes(term)));
}

// Never serialize a Firestore document directly. The borrower, pending requests,
// conflicts and label credentials have separate visibility boundaries.
async function present(c, me, d, degree, scanned = false) {
  const owner = me.id === d.ownerId;
  const party = owner || me.id === d.borrowerId;
  const limited = degree == null;
  allowed(!limited || (party && d.borrowerId));
  const ownerProfile = await c.user(d.ownerId);
  const holder = party && d.borrowerId ? await c.user(d.borrowerId) : null;
  const conflicts = owner ? await c.load(d.conflict || []) : [];
  return {
    id:d.id, name:d.name, ownerId:d.ownerId, ownerName:ownerProfile?.name || 'Ehemaliges Mitglied',
    number:d.number, degree:degree ?? (owner ? 0 : 1), share:limited ? 0 : d.share,
    note:limited ? '' : d.note, category:limited ? '' : d.category, place:limited ? '' : d.place,
    version:d.version, loaned:Boolean(d.borrowerId), hasPhoto:!limited && !!d.photo, restricted:limited,
    requested:d.pending.some(row => row.uid === me.id),
    manual:party && d.manual, reported:party && d.reported,
    conflict:conflicts.filter(Boolean).map(summary),
    ...(holder ? {borrowerId:holder.id,borrowerName:holder.name} : {}),
    ...(!limited && (owner || scanned) ? {code:d.code} : {})
  };
}

async function search(c, me, data) {
  const graph = data.mine === true ? {distance:new Map([[me.id,0]]),incomplete:false} : await c.graph(me);
  const owners = [...graph.distance.keys()];
  const query = text(data.query ?? '',120);
  const items = [];
  let group = 0, after = '', examined = 0;
  if (data.cursor) {
    const match = /^(\d{1,2})\.([a-zA-Z0-9_-]{0,80})$/.exec(text(data.cursor,90));
    check(match);
    group = Number(match[1]);
    after = match[2];
  }
  // Firestore supports up to 30 disjunctions. Read only as far as necessary,
  // with an independent budget for pages containing many hidden/non-matches.
  const stats = () => process.env.FUNCTIONS_EMULATOR === 'true'
    ? {stats:{profileReads:c.reads,deviceReads:examined}} : {};
  while (group * 30 < owners.length) {
    const slice = owners.slice(group*30,(group+1)*30);
    let q = db.collection('devices').where('ownerId','in',slice).orderBy(FieldPath.documentId());
    if (after) q = q.startAfter(after);
    const page = await c.tx.get(q.limit(25));
    examined += page.size;
    for (let i=0; i<page.docs.length; i++) {
      const doc = page.docs[i], d = doc.data();
      after = doc.id;
      const degree = graph.distance.get(d.ownerId);
      if (d.removed || degree > d.share || !matches(d,query)) continue;
      items.push(await present(c,me,d,degree));
      if (items.length === 20) {
        const more = i+1 < page.size || page.size === 25 || (group+1)*30 < owners.length;
        return {items,cursor:more ? group+'.'+after : null,incomplete:graph.incomplete,...stats()};
      }
    }
    if (page.size < 25) { group++; after = ''; }
    if (examined >= 125 && group*30 < owners.length) {
      return {items,cursor:group+'.'+after,incomplete:true,...stats()};
    }
  }
  return {items,cursor:null,incomplete:graph.incomplete,...stats()};
}

async function getVisible(c,me,data) {
  let key = data.id;
  if (data.action === 'scan') {
    check(typeof data.code === 'string' && /^[A-Za-z0-9_-]{32}$/.test(data.code));
    key = (await c.tx.get(ref('labels',hash(data.code)))).data()?.deviceId;
  }
  allowed(key);
  const d = (await c.tx.get(ref('devices',id(key)))).data();
  allowed(d && (data.action !== 'scan' || d.code === data.code));
  const degree = await c.degree(me,d);
  allowed(degree != null);
  if (data.action === 'photo') {
    check(d.photo, 'not-found', 'Kein Foto hinterlegt.');
    return {path:d.photo};
  }
  return present(c,me,d,degree,data.action === 'scan');
}

async function loans(c,me) {
  const items = [], requests = [];
  const docs = await c.tx.get(db.collection('devices').where('parties','array-contains',me.id).limit(101));
  for (const doc of docs.docs.slice(0,100)) {
    const d = doc.data(), owner = d.ownerId === me.id;
    if (d.borrowerId && (owner || d.borrowerId === me.id)) {
      items.push(await present(c,me,d,await c.degree(me,d)));
    }
    for (const row of d.pending) {
      if (!owner && row.uid !== me.id) continue;
      const sender = await c.user(row.uid);
      if (await c.degree(sender,d) == null) continue;
      requests.push({id:d.id,deviceId:d.id,deviceName:d.name,ownerId:d.ownerId,
        ownerName:(await c.user(d.ownerId)).name,uid:sender.id,name:sender.name,
        message:row.message,version:d.version});
    }
  }
  return {items,requests,incomplete:docs.size>100};
}
module.exports = {present, search, getVisible, loans};
