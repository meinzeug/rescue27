'use strict';

const {createHash,randomBytes,randomInt} = require('node:crypto');
const model = require('../../mobile/assets/pantry/model');

// The bit positions are persisted. Health is never a shareable category.
const categories = ['Wasser','Essen','Ausrüstung','Hygiene'];
const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const id = ()=>randomBytes(16).toString('base64url');
const digest = value=>createHash('sha256').update('rescue27.family.1|'+value).digest('hex');
const newCode = ()=>Array.from({length:16},()=>alphabet[randomInt(alphabet.length)]).join('');
const zone = new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Berlin'});
const fields = {
  familyGet:[], familyCreate:['name','label'], familyInvite:['id'], familyRevoke:['id','inviteId'],
  familyPreview:['code'], familyJoin:['code','label'], familyShare:['id','categories'],
  familyLabel:['id','label'], familyLeave:['id'], familyRemove:['id','memberId'], familyDelete:['id']
};
function check(ok,code='invalid-argument',message='Bitte überprüfe deine Angaben.') {
  if (!ok) throw Object.assign(new Error(message),{code});
}
const allowed = ok=>check(ok,'permission-denied','Keine Berechtigung für diesen Verbund.');
function cleanLabel(value) {
  check(typeof value==='string' && value.length<=160 &&
    !/[<>\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value));
  const result = value.normalize('NFC').trim().replace(/ +/g,' ');
  check(result.length>=1 && result.length<=40);
  return result;
}
const labelKey = label=>label.normalize('NFKC').toLocaleLowerCase('de-DE');
function codeHash(value) {
  check(typeof value==='string' && value.length<=64 && /^[a-zA-Z0-9\s-]+$/.test(value));
  const code = value.replace(/[\s-]/g,'').toUpperCase();
  check(code.length===16 && [...code].every(c=>alphabet.includes(c)));
  return digest(code);
}
function maskOf(list) {
  check(Array.isArray(list) && list.length<=categories.length &&
    list.every(c=>categories.includes(c)) && new Set(list).size===list.length);
  return list.reduce((n,c)=>n | (1 << categories.indexOf(c)),0);
}
const categoriesOf = mask=>categories.filter((_,i)=>mask & (1<<i));

function current(row,today) {
  return row.place==='Regal' && (!row.date || row.date>=today) &&
    (row.deadline==null || row.deadline>Date.now());
}
function customText(value) {
  return typeof value==='string' && value.length<=240 && value.trim().length>0 &&
    !/[<>\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value);
}
function customItem(row,today) {
  return !!row && !row.product && !row.recipe && categories.includes(row.category) &&
    current(row,today) && customText(row.name) && customText(row.unit) &&
    Number.isFinite(row.qty) && row.qty>0 && row.qty<=1e9;
}
const normalized = text=>text.normalize('NFKC').trim().replace(/\s+/gu,' ').toLocaleLowerCase('de-DE');
const amount = n=>Number(n.toPrecision(14));

// Build an allowlisted projection on every read. Only individually approved
// custom names and units can cross this boundary, never their private row IDs.
function projectPantry(state,selected,updatedAt,today=zone.format(Date.now()),customIds=[]) {
  const mask = maskOf(selected);
  if ((!mask && !customIds.length) || !state) return null;
  if (!Number.isInteger(state.people) || state.people<1 || state.people>12 ||
      ![7,10,14,30,60,90].includes(state.days) || !Number.isSafeInteger(updatedAt) ||
      !Array.isArray(state.stock) || !Array.isArray(state.cart)) return null;
  const counts = {}, pending = {}, custom = new Map(), grants = new Set(customIds);
  let liters = (mask & 1) ? 0 : null, kcal = (mask & 2) ? 0 : null;
  function item(row) {
    if (!row || typeof row.product!=='string' || !Object.hasOwn(model.products,row.product) ||
        !Number.isFinite(row.qty) || row.qty<=0 || row.qty>1e9 || row.recipe) return null;
    const product = model.products[row.product];
    if (row.category && product.category!==row.category) return null;
    return selected.includes(product.category) ? product : null;
  }
  for (const row of state.stock) {
    const p = item(row);
    if (!p) {
      if (!row || !grants.has(row.id) || !customItem(row,today)) continue;
      const key = JSON.stringify([normalized(row.name),normalized(row.unit)]);
      const value = custom.get(key) || {name:row.name.trim(),unit:row.unit.trim(),qty:0};
      value.qty += row.qty;
      custom.set(key,value);
      if (liters!==null && row.category==='Wasser' && Number.isFinite(row.liters)) liters+=row.liters*row.qty;
      if (kcal!==null && row.category==='Essen' && Number.isFinite(row.kcal)) kcal+=row.kcal*row.qty;
      continue;
    }
    if (!current(row,today)) continue;
    counts[p.id] = (counts[p.id] || 0)+row.qty;
    if (p.category==='Wasser') liters += p.liters*row.qty;
    if (p.category==='Essen') kcal += p.kcal*row.qty;
  }
  // Checked items remain shopping intentions until checkout has actually
  // moved them to the shelf. Group identical catalog units across all shops.
  for (const row of state.cart) {
    const p = item(row);
    if (p) pending[p.id] = (pending[p.id] || 0)+row.qty;
  }
  if (!mask && !custom.size) return null;
  for (const rows of [counts,pending]) for (const key of Object.keys(rows)) rows[key] = amount(rows[key]);
  return {updatedAt,people:state.people,days:state.days,
    liters:liters==null ? null : amount(liters),kcal:kcal==null ? null : amount(kcal),counts,pending,
    custom:[...custom.values()].map(item=>({...item,qty:amount(item.qty)}))};
}

function createFamily(db) {
  db.exec(`
    PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS family_groups (
      id TEXT PRIMARY KEY, name TEXT NOT NULL, owner_uid TEXT NOT NULL REFERENCES users(uid) ON DELETE CASCADE,
      created INTEGER NOT NULL
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS family_owner ON family_groups(owner_uid);
    CREATE TABLE IF NOT EXISTS family_members (
      id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES family_groups(id) ON DELETE CASCADE,
      uid TEXT NOT NULL REFERENCES users(uid) ON DELETE CASCADE, label TEXT NOT NULL, label_key TEXT NOT NULL,
      mask INTEGER NOT NULL DEFAULT 0 CHECK(mask BETWEEN 0 AND 15), joined INTEGER NOT NULL,
      UNIQUE(group_id,uid), UNIQUE(group_id,label_key)
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS family_by_user ON family_members(uid,group_id);
    CREATE TABLE IF NOT EXISTS family_custom (
      member_id TEXT NOT NULL REFERENCES family_members(id) ON DELETE CASCADE,
      row_id TEXT NOT NULL, name TEXT NOT NULL, unit TEXT NOT NULL, category TEXT NOT NULL,
      PRIMARY KEY(member_id,row_id)
    ) STRICT, WITHOUT ROWID;
    -- Removing, renaming or reclassifying an approved item immediately drops
    -- its grant. Changing it back between requests cannot restore consent.
    CREATE TRIGGER IF NOT EXISTS family_stock_change AFTER UPDATE OF state ON pantries
    WHEN EXISTS (SELECT 1 FROM family_members m JOIN family_custom c ON c.member_id=m.id WHERE m.uid=NEW.uid)
    BEGIN
      DELETE FROM family_custom
      WHERE member_id IN (SELECT id FROM family_members WHERE uid=NEW.uid)
        AND (row_id,name,unit,category) NOT IN (
          SELECT json_extract(r.value,'$.id'),json_extract(r.value,'$.name'),
                 json_extract(r.value,'$.unit'),json_extract(r.value,'$.category')
          FROM json_each(NEW.state,'$.stock') r
          WHERE json_extract(r.value,'$.place')='Regal'
            AND json_type(r.value,'$.id')='text' AND json_type(r.value,'$.name')='text'
            AND json_type(r.value,'$.unit')='text' AND json_type(r.value,'$.category')='text'
            AND coalesce(json_extract(r.value,'$.product'),'')=''
            AND coalesce(json_extract(r.value,'$.recipe'),'')=''
        );
    END;
    CREATE TRIGGER IF NOT EXISTS family_stock_delete AFTER DELETE ON pantries BEGIN
      DELETE FROM family_custom WHERE member_id IN (SELECT id FROM family_members WHERE uid=OLD.uid);
    END;
    CREATE TABLE IF NOT EXISTS family_invites (
      id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES family_groups(id) ON DELETE CASCADE,
      code_hash TEXT NOT NULL UNIQUE, expires INTEGER NOT NULL
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS family_pending ON family_invites(group_id,expires);
    CREATE INDEX IF NOT EXISTS family_expiry ON family_invites(expires);
  `);
  const query = sql=>db.prepare(sql);
  const known = query('SELECT 1 FROM users WHERE uid=?');
  const groups = query(`SELECT g.id,g.name,g.owner_uid,m.id AS me FROM family_members m
    JOIN family_groups g ON g.id=m.group_id WHERE m.uid=? ORDER BY g.created,g.id`);
  const members = query(`SELECT id,uid,label,mask FROM family_members WHERE group_id=?
    ORDER BY (uid=?) DESC,joined,id`);
  const pantry = query('SELECT version,state,updated FROM pantries WHERE uid=?');
  const customRows = query('SELECT row_id,name,unit,category FROM family_custom WHERE member_id=? ORDER BY row_id');
  const clearCustom = query('DELETE FROM family_custom WHERE member_id=?');
  const addCustom = query('INSERT INTO family_custom(member_id,row_id,name,unit,category) VALUES(?,?,?,?,?)');
  const active = query('SELECT id,expires FROM family_invites WHERE group_id=? AND expires>? ORDER BY expires,id');
  const invite = query(`SELECT i.id,i.group_id,i.expires,g.name,m.label AS ownerLabel
    FROM family_invites i JOIN family_groups g ON g.id=i.group_id
    JOIN family_members m ON m.group_id=g.id AND m.uid=g.owner_uid
    WHERE i.code_hash=? AND i.expires>?`);
  const prune = query(`DELETE FROM family_invites WHERE id IN
    (SELECT id FROM family_invites WHERE expires<=? ORDER BY expires LIMIT 128)`);
  const membership = query('SELECT id FROM family_members WHERE group_id=? AND uid=?');
  const taken = query('SELECT id FROM family_members WHERE group_id=? AND label_key=?');
  const size = query('SELECT count(*) AS n FROM family_members WHERE group_id=?');
  const addGroup = query('INSERT INTO family_groups(id,name,owner_uid,created) VALUES(?,?,?,?)');
  const addMember = query('INSERT INTO family_members(id,group_id,uid,label,label_key,joined) VALUES(?,?,?,?,?,?)');
  const addInvite = query('INSERT INTO family_invites(id,group_id,code_hash,expires) VALUES(?,?,?,?)');
  const dropInvite = query('DELETE FROM family_invites WHERE group_id=? AND id=?');
  const dropMember = query('DELETE FROM family_members WHERE group_id=? AND id=?');
  const dropGroup = query('DELETE FROM family_groups WHERE id=? AND owner_uid=?');
  const share = query('UPDATE family_members SET mask=? WHERE id=?');
  const rename = query('UPDATE family_members SET label=?,label_key=? WHERE id=?');

  function view(uid,now) {
    const today = zone.format(now);
    function projection(member,selection) {
      const approved = customRows.all(member.id);
      const customIds = [], customGrants = [];
      let summary = null;
      if (member.mask || approved.length) {
        const row = pantry.get(member.uid);
        let state;
        if (row) {
          try { state = JSON.parse(row.state); } catch { /* an unreadable pantry stays private */ }
        }
        if (approved.length && Array.isArray(state?.stock)) {
          const byId = new Map(state.stock.map(s=>[s.id,s]));
          for (const grant of approved) {
            const s = byId.get(grant.row_id);
            if (customItem(s,today) && s.name===grant.name && s.unit===grant.unit &&
                s.category===grant.category) {
              customIds.push(s.id);
              if (member.uid===uid) customGrants.push({id:s.id,name:s.name,unit:s.unit,category:s.category});
            }
          }
        }
        summary = projectPantry(state,selection,row?.updated,today,customIds);
      }
      return member.uid===uid ? {summary,customIds,customGrants} : {summary};
    }
    return groups.all(uid).map(g=>{
      const owner = g.owner_uid===uid;
      return {id:g.id,name:g.name,owner,me:g.me,
        members:members.all(g.id,g.owner_uid).map(m=>{
          const selection = categoriesOf(m.mask);
          return {id:m.id,label:m.label,owner:m.uid===g.owner_uid,categories:selection,
            ...projection(m,selection)};
        }),
        invites:owner ? active.all(g.id,now).map(i=>({id:i.id,expires:i.expires})) : []};
    });
  }
  function uniqueLabel(groupId,label,memberId) {
    const before = taken.get(groupId,labelKey(label));
    check(!before || before.id===memberId,'already-exists','Dieser Haushaltsname ist im Verbund bereits vergeben.');
  }

  function apply(uid,body,now) {
    check(known.get(uid),'unauthenticated','Bitte erneut anmelden.');
    const {action} = body;
    if (action==='familyGet') return {};
    if (action!=='familyPreview') prune.run(now);
    const mine = groups.all(uid);
    if (action==='familyCreate' || action==='familyJoin' || action==='familyPreview') {
      let entry;
      if (action!=='familyCreate') {
        entry = invite.get(codeHash(body.code),now);
        check(entry,'not-found','Diese Einladung ist nicht mehr gültig.');
        if (action==='familyPreview') return {name:entry.name,ownerLabel:entry.ownerLabel,expires:entry.expires};
        check(!membership.get(entry.group_id,uid),'already-exists','Du gehörst bereits zu diesem Verbund.');
      }
      check(mine.length<8,'resource-exhausted','Du kannst bis zu acht Verbunden angehören.');
      const groupId = entry?.group_id || id(), label = cleanLabel(body.label);
      if (!entry) addGroup.run(groupId,cleanLabel(body.name),uid,now);
      check(size.get(groupId).n<12,'resource-exhausted','Der Verbund ist voll.');
      uniqueLabel(groupId,label);
      addMember.run(id(),groupId,uid,label,labelKey(label),now);
      if (entry) check(dropInvite.run(groupId,entry.id).changes===1,'not-found','Einladung verbraucht.');
      return {id:groupId};
    }
    const group = mine.find(g=>g.id===body.id);
    allowed(group);
    const isOwner = group.owner_uid===uid;
    if (action==='familyShare') {
      const ids = Object.hasOwn(body,'customIds') ? body.customIds : [];
      check(Array.isArray(ids) && ids.length<=32 && new Set(ids).size===ids.length &&
        ids.every(key=>typeof key==='string' && /^[a-zA-Z0-9_-]{1,96}$/.test(key)));
      const versioned = Object.hasOwn(body,'pantryVersion');
      const row = ids.length || versioned ? pantry.get(uid) : null;
      if (versioned) {
        check(Number.isSafeInteger(body.pantryVersion) && body.pantryVersion>=0);
        check(body.pantryVersion===(row?.version ?? 0),'aborted','Vorrat geändert. Bitte prüfe die Auswahl erneut.');
      }
      share.run(maskOf(body.categories),group.me);
      clearCustom.run(group.me);
      if (ids.length) {
        const stock = row ? JSON.parse(row.state).stock : [];
        const byId = new Map(stock.map(s=>[s.id,s]));
        const today = zone.format(now);
        for (const key of ids) {
          const item = byId.get(key);
          check(customItem(item,today),'failed-precondition','Bitte prüfe deine Auswahl im synchronisierten Regal.');
          addCustom.run(group.me,key,item.name,item.unit,item.category);
        }
      }
    }
    else if (action==='familyLabel') {
      const label = cleanLabel(body.label);
      uniqueLabel(group.id,label,group.me);
      rename.run(label,labelKey(label),group.me);
    } else if (action==='familyLeave') {
      check(!isOwner,'failed-precondition','Als Ersteller kannst du den Verbund auflösen.');
      dropMember.run(group.id,group.me);
    } else {
      allowed(isOwner);
      if (action==='familyInvite') {
        check(size.get(group.id).n+active.all(group.id,now).length<12,'resource-exhausted',
          'Alle zwölf Plätze sind belegt oder reserviert.');
        const inviteId = id(), code = newCode(), expires = now+48*3600000;
        addInvite.run(inviteId,group.id,digest(code),expires);
        return {code,inviteId,expires};
      }
      if (action==='familyRevoke') {
        check(dropInvite.run(group.id,body.inviteId).changes===1,'not-found','Einladung nicht gefunden.');
      } else if (action==='familyRemove') {
        check(body.memberId!==group.me,'failed-precondition','Als Ersteller kannst du den Verbund auflösen.');
        check(dropMember.run(group.id,body.memberId).changes===1,'not-found','Haushalt nicht gefunden.');
      } else if (action==='familyDelete') dropGroup.run(group.id,uid);
      else check(false);
    }
    return {};
  }

  return (uid,body)=>{
    check(typeof uid==='string' && /^[a-z0-9]{32}$/.test(uid),'unauthenticated','Bitte erneut anmelden.');
    check(body && typeof body==='object' && !Array.isArray(body) &&
      typeof body.action==='string' && Object.hasOwn(fields,body.action));
    const required = body.action==='familyShare'
      ? [...fields.familyShare,...['customIds','pantryVersion'].filter(key=>Object.hasOwn(body,key))]
      : fields[body.action];
    check(Object.keys(body).length===required.length+1 && required.every(key=>Object.hasOwn(body,key)));
    for (const key of ['id','memberId','inviteId']) if (required.includes(key)) {
      check(typeof body[key]==='string' && /^[a-zA-Z0-9_-]{22}$/.test(body[key]));
    }
    // A code can be consumed only once. There is no await between membership
    // checks, writes and returning a fresh snapshot of the caller's own groups.
    const readOnly = body.action==='familyGet' || body.action==='familyPreview';
    db.exec(readOnly ? 'BEGIN' : 'BEGIN IMMEDIATE');
    try {
      const now = Date.now();
      const result = apply(uid,body,now);
      if (body.action!=='familyPreview') result.groups = view(uid,now);
      db.exec('COMMIT');
      return result;
    } catch (error) {
      if (db.isTransaction) db.exec('ROLLBACK');
      throw error;
    }
  };
}
module.exports = {createFamily,projectPantry};
