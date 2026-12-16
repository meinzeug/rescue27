'use strict';

// This storage interface implements only the operations used by the domain.
// Collection names and indexed paths come from these fixed allowlists. User
// values, including ids, cursors and array elements, always use parameters.
const collections = new Set(['profiles','devices','labels','invites','mail','registrations',
  'revocations','operations','teamOffers','teams','bridgeUsage','bridgeMessages']);
const links = new Map([
  ['profiles',['friends','blocked','village']],
  ['devices',['parties','eligible','conflict']],
  ['revocations',['members']]
]);
const fields = new Set(['ownerId','uid','target','from','to','inbox','pending',
  'recipient','teamId','pair','channel','created']);
const indexes = {
  devices:['ownerId'],operations:['uid','target'],invites:['uid'],registrations:['uid'],
  mail:['from','to'],labels:['uid'],teamOffers:['recipient','teamId','pair']
};
function accessPath(kind,filters) {
  // With ORDER BY id and no statistics, SQLite otherwise prefers to walk the
  // primary key of an entire collection, even for one person's private inbox.
  const has = key=>filters.some(f=>f.key === key && (f.op === '==' || f.op === 'in'));
  if (kind === 'bridgeMessages' && has('channel')) return ' INDEXED BY r27_bridge';
  if (kind === 'mail' && has('inbox')) return ' INDEXED BY r27_inbox';
  const field = indexes[kind]?.find(has);
  return field ? ' INDEXED BY r27_'+kind+'_'+field : '';
}
const documentId = Symbol('documentId'), unset = Symbol('delete'), remove = Symbol('remove');
const FieldPath = {documentId:()=>documentId};
const FieldValue = {delete:()=>unset, arrayRemove:value=>({[remove]:value})};
class Timestamp {
  constructor(ms) {
    if (!Number.isSafeInteger(ms)) throw new TypeError('Invalid timestamp');
    this.ms = ms;
  }
  static fromMillis(ms) { return new Timestamp(ms); }
  static now() { return new Timestamp(Date.now()); }
  toMillis() { return this.ms; }
  toJSON() { return this.ms; }
}
class ServiceError extends Error {
  constructor(code,message,options) { super(message,options); this.code = code; }
}
const tooMuch = () => new ServiceError('resource-exhausted','Zu viele Daten für diesen Vorgang.');
function column(field) {
  if (field === documentId) return 'id';
  if (field === 'expires') return 'expires';
  if (!fields.has(field)) throw new TypeError('Unsupported field');
  return "json_extract(body,'$." + field + "')";
}
function bind(value) {
  if (value instanceof Timestamp) return value.toMillis();
  if (typeof value === 'boolean') return Number(value);
  if (typeof value === 'string' || Number.isSafeInteger(value)) return value;
  throw new TypeError('Unsupported parameter');
}
function initialize(db) {
  db.exec(`
    PRAGMA busy_timeout=3000;
    PRAGMA foreign_keys=ON;
    PRAGMA secure_delete=ON;
    PRAGMA temp_store=MEMORY;
    PRAGMA trusted_schema=OFF;
    PRAGMA journal_mode=WAL;
    PRAGMA synchronous=FULL;
    BEGIN IMMEDIATE;
    CREATE TABLE IF NOT EXISTS r27_docs (
      kind TEXT NOT NULL, id TEXT NOT NULL, body TEXT NOT NULL
        CHECK (json_valid(body) AND length(CAST(body AS BLOB)) <= 1048576),
      expires INTEGER GENERATED ALWAYS AS (json_extract(body,'$.expires')) VIRTUAL,
      PRIMARY KEY (kind,id)
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS r27_expiry ON r27_docs(expires) WHERE expires IS NOT NULL;
    CREATE TABLE IF NOT EXISTS r27_links (
      kind TEXT NOT NULL, id TEXT NOT NULL, field TEXT NOT NULL, member TEXT NOT NULL,
      PRIMARY KEY (kind,field,member,id),
      FOREIGN KEY (kind,id) REFERENCES r27_docs(kind,id) ON DELETE CASCADE
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS r27_links_doc ON r27_links(kind,id);
    CREATE TABLE IF NOT EXISTS r27_photos (
      path TEXT PRIMARY KEY, uid TEXT NOT NULL, bytes BLOB NOT NULL
        CHECK (length(bytes) BETWEEN 1 AND 4194304)
    ) STRICT;
    CREATE INDEX IF NOT EXISTS r27_photos_uid ON r27_photos(uid);
    CREATE TABLE IF NOT EXISTS r27_pending_deletions (
      uid TEXT PRIMARY KEY, requested INTEGER NOT NULL
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS r27_cleanup ON r27_pending_deletions(requested);
    CREATE INDEX IF NOT EXISTS r27_bridge ON r27_docs(
      json_extract(body,'$.channel'),json_extract(body,'$.created') DESC,expires DESC,id DESC
    ) WHERE kind='bridgeMessages';
    CREATE INDEX IF NOT EXISTS r27_inbox ON r27_docs(
      json_extract(body,'$.inbox'),json_extract(body,'$.pending'),expires
    ) WHERE kind='mail';
  `);
  for (const [kind,list] of Object.entries(indexes)) {
    for (const field of list) {
      db.exec('CREATE INDEX IF NOT EXISTS r27_' + kind + '_' + field + ' ON r27_docs(' +
        column(field) + ",id) WHERE kind='" + kind + "'");
    }
  }
  db.exec('COMMIT');
}

function openStore(sql) {
  if (sql.isTransaction) throw new Error('The model needs an independent SQLite connection');
  try { initialize(sql); } catch (error) {
    if (sql.isTransaction) sql.exec('ROLLBACK');
    throw error;
  }
  const read = sql.prepare('SELECT body FROM r27_docs WHERE kind=? AND id=? AND (expires IS NULL OR expires>?)');
  const write = 'INSERT INTO r27_docs(kind,id,body) VALUES(?,?,?) ON CONFLICT(kind,id) DO UPDATE SET body=excluded.body';
  const upsert = sql.prepare(write);
  const create = sql.prepare(write + ' WHERE expires IS NOT NULL AND expires<=?');
  const erase = sql.prepare('DELETE FROM r27_docs WHERE kind=? AND id=?');
  const unlink = sql.prepare('DELETE FROM r27_links WHERE kind=? AND id=?');
  const link = sql.prepare('INSERT INTO r27_links(kind,id,field,member) VALUES(?,?,?,?)');
  const sweep = sql.prepare(`DELETE FROM r27_docs WHERE (kind,id) IN
    (SELECT kind,id FROM r27_docs WHERE expires<=? ORDER BY expires LIMIT 256)`);
  const storePhoto = sql.prepare('INSERT INTO r27_photos(path,uid,bytes) VALUES(?,?,?)');
  const getPhoto = sql.prepare('SELECT bytes FROM r27_photos WHERE path=?');
  const dropPhoto = sql.prepare('DELETE FROM r27_photos WHERE path=?');
  const dropUserPhotos = sql.prepare('DELETE FROM r27_photos WHERE uid=?');
  const queueRemoval = sql.prepare('INSERT INTO r27_pending_deletions(uid,requested) VALUES(?,?) ON CONFLICT DO NOTHING');
  // Ordinary reads hide expired data, including any backlog beyond a sweep's
  // limit. Remove even those invisible references before committing an erasure.
  const expiredPersonal = sql.prepare(`DELETE FROM r27_docs WHERE expires<=?
    AND kind IN ('invites','mail','operations','teamOffers')
    AND ? IN (json_extract(body,'$.uid'),json_extract(body,'$.target'),json_extract(body,'$.from'),
      json_extract(body,'$.to'),json_extract(body,'$.recipient'),json_extract(body,'$.owner'))`);

  function snapshot(ref,row) {
    return {ref,id:ref.id,exists:!!row,data() {
      if (!row) return undefined;
      const obj = JSON.parse(row.body);
      if (obj.expires != null) obj.expires = Timestamp.fromMillis(obj.expires);
      return obj;
    }};
  }

  class Document {
    constructor(kind,id) {
      if (typeof id !== 'string' || !/^[a-zA-Z0-9_:-]{1,160}$/.test(id)) throw new TypeError('Invalid id');
      this.kind = kind;
      this.id = id;
    }
    get() { return snapshot(this,read.get(this.kind,this.id,Date.now())); }
    delete() { erase.run(this.kind,this.id); }
    update(patch) {
      const current = this.get().data();
      if (!current) throw new ServiceError('not-found','Eintrag nicht mehr verfügbar.');
      for (const [key,value] of Object.entries(patch)) {
        if (value === unset) delete current[key];
        else if (value?.[remove] != null) current[key] = current[key].filter(x=>x !== value[remove]);
        else current[key] = value;
      }
      this.put(current);
    }
    put(value,insertOnly=false) {
      const {kind,id} = this;
      const json = JSON.stringify(value);
      if (Buffer.byteLength(json) > 1048576) throw tooMuch();
      if (insertOnly) {
        if (!create.run(kind,id,json,Date.now()).changes)
          throw new ServiceError('already-exists','Eintrag bereits vorhanden.');
      } else upsert.run(kind,id,json);
      if (!links.has(kind)) return;
      unlink.run(kind,id);
      for (const field of links.get(kind)) {
        for (const member of new Set(value[field] || [])) link.run(kind,id,field,member);
      }
    }
  }

  class Query {
    constructor(kind,filters=[],order=[],cursor=null,limit=null) {
      if (!collections.has(kind)) throw new TypeError('Unsupported collection');
      Object.assign(this,{kind,filters,order,cursor,max:limit});
    }
    doc(key) { return new Document(this.kind,key); }
    where(key,op,value) {
      return new Query(this.kind,[...this.filters,{key,op,value}],this.order,this.cursor,this.max);
    }
    orderBy(key,direction='asc') {
      if (!['asc','desc'].includes(direction)) throw new TypeError('Unsupported order');
      return new Query(this.kind,this.filters,[...this.order,{key,direction}],this.cursor,this.max);
    }
    limit(n) {
      if (!Number.isInteger(n) || n < 1 || n > 256) throw tooMuch();
      return new Query(this.kind,this.filters,this.order,this.cursor,n);
    }
    startAfter(...values) { return new Query(this.kind,this.filters,this.order,values,this.max); }
    get() {
      const where = ["kind='" + this.kind + "'",'(expires IS NULL OR expires>?)'];
      const args = [Date.now()];
      for (const {key,op,value} of this.filters) {
        if (op === 'array-contains') {
          if (!links.get(this.kind)?.includes(key)) throw new TypeError('Unsupported membership');
          where.push('id IN (SELECT id FROM r27_links WHERE kind=? AND field=? AND member=?)');
          args.push(this.kind,key,bind(value));
        } else if (op === 'in') {
          if (!Array.isArray(value) || !value.length || value.length > 30) throw tooMuch();
          where.push(column(key)+' IN ('+value.map(()=>'?').join(',')+')');
          args.push(...value.map(bind));
        } else if (op === '==' || op === '>') {
          where.push(column(key)+(op === '==' ? '=?' : '>?'));
          args.push(bind(value));
        } else throw new TypeError('Unsupported filter');
      }
      const order = this.order.length ? this.order : [{key:documentId,direction:'asc'}];
      if (this.cursor) {
        const direction = order[0].direction;
        if (this.cursor.length !== order.length || order.some(o=>o.direction !== direction))
          throw new TypeError('Invalid cursor shape');
        where.push('('+order.map(o=>column(o.key)).join(',')+')'+(direction === 'desc' ? '<' : '>')+
          '('+this.cursor.map(()=>'?').join(',')+')');
        args.push(...this.cursor.map(bind));
      }
      const query = 'SELECT id,body FROM r27_docs' + accessPath(this.kind,this.filters) +
        ' WHERE ' + where.join(' AND ') +
        ' ORDER BY ' + order.map(o=>column(o.key)+' '+o.direction).join(',') + ' LIMIT ?';
      const rows = sql.prepare(query).all(...args,this.max ?? 257);
      if (rows.length > 256) throw tooMuch();
      const docs = rows.map(row=>snapshot(this.doc(row.id),row));
      return {docs,size:docs.length,empty:!docs.length};
    }
  }

  const tx = {
    get:ref=>ref.get(),
    getAll(...refs) { return refs.map(ref=>ref.get()); },
    create:(ref,doc)=>ref.put(doc,true),
    set:(ref,doc)=>ref.put(doc),
    delete:ref=>ref.delete(),
    update:(ref,patch)=>ref.update(patch)
  };
  const db = {
    collection:kind=>new Query(kind),
    runTransaction(handler) {
      // The service opens one transaction around the entire operation, including
      // account cleanup, ownership checks and the corresponding private photos.
      if (!sql.isTransaction) throw new Error('No active transaction');
      return handler(tx);
    }
  };
  const bucket = {
    file(path) {
      const parts = /^photos\/([a-z0-9]{32})\/[a-zA-Z0-9_-]{32}\.jpg$/.exec(path);
      if (!parts) throw new TypeError('Invalid photo key');
      return {
        save(bytes) { storePhoto.run(path,parts[1],bytes); },
        download() {
          const row = getPhoto.get(path);
          if (!row) throw new ServiceError('not-found','Foto nicht mehr verfügbar.');
          return [Buffer.from(row.bytes)];
        },
        delete() { dropPhoto.run(path); }
      };
    },
    deleteFiles({prefix}) {
      const parts = /^photos\/([a-z0-9]{32})\/$/.exec(prefix);
      if (!parts) throw new TypeError('Invalid photo prefix');
      dropUserPhotos.run(parts[1]);
    }
  };
  return {
    runtime:{db,bucket:()=>bucket,Timestamp,FieldValue,FieldPath,HttpsError:ServiceError},
    sweep:()=>sweep.run(Date.now()).changes,
    deleteUser(uid) {
      expiredPersonal.run(Date.now(),uid);
      queueRemoval.run(uid,Date.now());
    }
  };
}
module.exports = {openStore,ServiceError};
