'use strict';

const {isAbsolute} = require('node:path');
const {within} = require('./runtime');
const {openStore,ServiceError} = require('./sqlite-store');
const {rescue} = require('./service');

const stores = new WeakMap();
const queues = new Map();
const uidFormat = /^[a-z0-9]{32}$/;
const busy = () => new ServiceError('resource-exhausted','Server ausgelastet. Bitte versuche es später erneut.');
const invalid = () => new ServiceError('invalid-argument','Bitte überprüfe deine Angaben.');

// The HTTP boundary already limits the body. Bound the outstanding decoded
// requests as well, and snapshot their flat payloads before they enter the queue.
function snapshot(request) {
  const input = request?.data;
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw invalid();
  const data = Object.create(null);
  let bytes = 0;
  const keys = Object.keys(input);
  if (keys.length > 40) throw invalid();
  for (const key of keys) {
    if (!/^[a-zA-Z][a-zA-Z0-9_]{0,40}$/.test(key)) throw invalid();
    const value = input[key];
    if (typeof value === 'string') {
      bytes += Buffer.byteLength(value);
      if (bytes > 3*1024*1024) throw busy();
      data[key] = value;
    } else if (value === null || typeof value === 'boolean' || Number.isFinite(value)) {
      data[key] = value;
    } else if (key === 'buckets' && Array.isArray(value) && value.length <= 25 &&
        value.every(v=>typeof v === 'string' && v.length === 32)) {
      data[key] = value.slice();
      bytes += value.length * 128;
    } else throw invalid();
  }
  if (typeof data.action !== 'string') throw invalid();
  const uid = request.auth?.uid;
  if (data.action !== 'ping' && (typeof uid !== 'string' || !uidFormat.test(uid)))
    throw new ServiceError('unauthenticated','Bitte melde dich an.');
  return {data,auth:{uid,token:{auth_time:request.auth?.token?.auth_time}},bytes};
}

// Serialize all async work for a model, including two adapters wrapping the
// same file. SQLite itself also locks the writer across separate processes.
async function serialize(key,bytes,work) {
  let queue = queues.get(key);
  if (!queue) {
    queue = {tail:Promise.resolve(),count:0,bytes:0};
    queues.set(key,queue);
  }
  if (queue.count >= 64 || queue.bytes + bytes > 16*1024*1024) throw busy();
  queue.count++;
  queue.bytes += bytes;
  const result = queue.tail.then(work);
  queue.tail = result.catch(()=>{});
  try { return await result; }
  catch (error) {
    if (error instanceof ServiceError) throw error;
    if ([5,6].includes(error?.errcode & 255))
      throw new ServiceError('unavailable','Datenbank belegt. Bitte später erneut versuchen.',{cause:error});
    throw new ServiceError('internal','Vorgang konnte nicht abgeschlossen werden.',{cause:error});
  } finally {
    queue.count--;
    queue.bytes -= bytes;
    if (queue.count === 0) queues.delete(key);
  }
}

// Supply a dedicated DatabaseSync handle. Nothing outside this adapter may
// issue statements on that handle while it is serving requests. Auth must
// have its own connection and database. Photos are private SQLite blobs.
function createService({db,dataDir,auth}) {
  if (!isAbsolute(dataDir) || typeof auth?.getUser !== 'function' || typeof auth?.deleteUser !== 'function')
    throw new TypeError('Expected absolute private data directory and auth provider');
  let store = stores.get(db);
  if (!store) {
    store = openStore(db);
    stores.set(db,store);
  }
  const key = db.location() || db;
  const find = db.prepare('SELECT uid FROM r27_pending_deletions WHERE uid=?');
  const done = db.prepare('DELETE FROM r27_pending_deletions WHERE uid=?');
  const later = db.prepare('UPDATE r27_pending_deletions SET requested=? WHERE uid=?');
  const oldest = db.prepare('SELECT uid FROM r27_pending_deletions ORDER BY requested LIMIT 32');
  const total = db.prepare('SELECT count(*) AS n FROM r27_pending_deletions');
  const runtime = {...store.runtime,auth:{
    async getUser(uid) {
      const account = await auth.getUser(uid);
      if (!account || account.uid !== uid) throw new ServiceError('permission-denied','Kein Zugriff.');
      return account;
    },
    // The true auth deletion runs only after a successful durable model commit.
    async deleteUser(uid) { store.deleteUser(uid); }
  }};

  async function transaction(work) {
    db.exec('BEGIN IMMEDIATE');
    try {
      const result = await work();
      db.exec('COMMIT');
      return result;
    } catch (error) {
      if (db.isTransaction) db.exec('ROLLBACK');
      throw error;
    }
  }

  async function finishDeletion(uid) {
    try { await auth.deleteUser(uid); }
    catch (error) {
      if (error?.code !== 'auth/user-not-found') {
        later.run(Date.now(),uid);
        throw new ServiceError('unavailable','Kontolöschung wird erneut versucht.',{cause:error});
      }
    }
    done.run(uid);
  }

  async function service(request) {
    const call = snapshot(request);
    if (call.data.action === 'ping') return {ok:true};
    const uid = call.auth.uid;
    return serialize(key,call.bytes,async ()=>{
      const result = await transaction(async ()=>{
        store.sweep();
        // Rechecking under BEGIN IMMEDIATE prevents a second process from
        // re-creating the profile between data erasure and auth removal.
        if (find.get(uid)) return null;
        return within(runtime,()=>rescue(call));
      });
      if (result === null || call.data.action === 'deleteAccount') {
        await finishDeletion(uid);
        if (call.data.action !== 'deleteAccount')
          throw new ServiceError('permission-denied','Dieses Konto wurde gelöscht.');
        return {ok:true};
      }
      return result;
    });
  }

  // Optional startup and periodic housekeeping. No network, process timers or
  // shutdown hooks are installed here. Every read also enforces expiration.
  service.maintenance = () => serialize(key,0,async ()=>{
    const expired = await transaction(()=>{
      let count = 0;
      for (let i=0; i<16; i++) {
        const n = store.sweep();
        count += n;
        if (n < 256) break;
      }
      return count;
    });
    let deleted = 0;
    for (const {uid} of oldest.all()) {
      try { await finishDeletion(uid); deleted++; }
      catch (error) { if (error.code !== 'unavailable') throw error; }
    }
    return {expired,deleted,pending:total.get().n};
  });
  return service;
}

module.exports = {createService};
