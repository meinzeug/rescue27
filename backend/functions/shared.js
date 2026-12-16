'use strict';

const {createHash, randomBytes} = require('node:crypto');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore, FieldPath} = require('firebase-admin/firestore');
const {getStorage} = require('firebase-admin/storage');
const {getAuth} = require('firebase-admin/auth');
const {HttpsError} = require('firebase-functions/v2/https');

initializeApp();
const db = getFirestore();
const auth = getAuth();
const bucket = () => getStorage().bucket();
const hash = value => createHash('sha256').update(value).digest('hex');
const randomId = () => randomBytes(24).toString('base64url');
function check(condition, code = 'invalid-argument', message = 'Bitte überprüfe deine Angaben.') {
  if (!condition) throw new HttpsError(code, message);
}
function allowed(condition) {
  check(condition, 'permission-denied', 'Kein Zugriff. Bitte aktualisiere die Ansicht.');
}
function text(value, max, required = false) {
  check(typeof value === 'string' && value.length <= max && (!required || value.trim()));
  return value.trim();
}
function id(value) {
  check(typeof value === 'string' && /^[a-zA-Z0-9_:-]{1,160}$/.test(value));
  return value;
}
const ref = (collection, key) => db.collection(collection).doc(id(key));
const profile = uid => ref('profiles', uid);
const blocked = (a,b) => a.blocked.includes(b.id) || b.blocked.includes(a.id);
const connected = (a,b) => a && b && !blocked(a,b) && a.friends.includes(b.id) && b.friends.includes(a.id);
const mutual = (a,b) => connected(a,b) && a.village.includes(b.id) && b.village.includes(a.id);
const summary = p => ({id:p.id, uid:p.id, name:p.name});
const without = (list,key) => list.filter(x => x !== key);
const add = (list,key) => [...new Set([...list,key])];

// One read snapshot per invocation. In particular, permission checks for a loan
// and its final write cannot straddle a concurrent friendship or sharing change.
class Context {
  constructor(tx, uid) {
    this.tx = tx;
    this.uid = uid;
    this.cache = new Map();
    this.graphs = new Map();
    this.reads = 0;
  }
  async load(uids) {
    const missing = [...new Set(uids)].filter(uid => !this.cache.has(uid));
    if (missing.length) {
      const docs = await this.tx.getAll(...missing.map(profile));
      this.reads += docs.length;
      for (const doc of docs) {
        const data = doc.data();
        this.cache.set(doc.id, data && !data.deleting ? data : null);
      }
    }
    return uids.map(uid => this.cache.get(uid));
  }
  async user(uid) { return (await this.load([uid]))[0]; }
  async graph(from) {
    if (this.graphs.has(from.id)) return this.graphs.get(from.id);
    // Social radius is a server-side preference. Only consented intersections
    // are expanded. Breadth-first traversal gives shortest permissible paths.
    const distance = new Map([[from.id,0]]);
    let frontier = [from], incomplete = false;
    for (let depth = 1; depth <= from.depth && frontier.length; depth++) {
      const candidates = new Map();
      for (const previous of frontier) {
        if (depth > 1 && !previous.relay) continue;
        for (const uid of previous.friends) {
          if (distance.has(uid) || from.blocked.includes(uid)) continue;
          if (!candidates.has(uid)) candidates.set(uid, []);
          candidates.get(uid).push(previous);
        }
      }
      const ids = [...candidates.keys()].sort();
      const capacity = Math.max(0, 240 - distance.size);
      if (ids.length > capacity) incomplete = true;
      frontier = [];
      for (const person of await this.load(ids.slice(0,capacity))) {
        if (!person || blocked(from,person)) continue;
        if (!candidates.get(person.id).some(prev => connected(prev,person))) continue;
        distance.set(person.id,depth);
        frontier.push(person);
      }
    }
    const result = {distance,incomplete};
    this.graphs.set(from.id,result);
    return result;
  }
  async degree(viewer, device) {
    if (!viewer || device.removed) return null;
    if (viewer.id === device.ownerId) return 0;
    if (device.share === 0) return null;
    const owner = await this.user(device.ownerId);
    if (!owner || blocked(viewer,owner)) return null;
    if (connected(viewer,owner)) return 1;
    if (device.share < 2 || viewer.depth < 2) return null;
    const degree = (await this.graph(viewer)).distance.get(device.ownerId);
    return degree && degree <= device.share ? degree : null;
  }
}

module.exports = {db, FieldPath, auth, bucket, hash, randomId, check, allowed, text, id,
  ref, profile, blocked, connected, mutual, summary, without, add, Context};
