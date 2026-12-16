'use strict';

const {createHash} = require('node:crypto');
const {Timestamp} = require('firebase-admin/firestore');
const {db, FieldPath, ref, hash, check} = require('./shared');

const DAY = 86400000;
const LIFETIME = 7 * DAY;
const PAGE = 25;
const PACKET_BYTES = 13 * 1024;
const channelFor = bucket => hash('rescue27.bridge.channel.1|' + bucket);
const quotaFor = uid => ref('bridgeUsage', hash('rescue27.bridge.usage.1|' + uid));
const bucketCode = s => typeof s === 'string' && /^[a-f0-9]{32}$/.test(s);
const shortId = s => typeof s === 'string' && /^[A-Za-z0-9_-]{22}$/.test(s);
const credit = ok => check(ok, 'resource-exhausted', 'Internetbrücke ausgelastet. Bitte später erneut versuchen.');

// Quotas are attached to a relay. Never record the addressed channels or IDs.
async function reserve(c,kind,now) {
  const meter = quotaFor(c.uid);
  const old = (await c.tx.get(meter)).data() || {};
  const day = Math.floor(now / DAY), minute = Math.floor(now / 60000);
  const state = {
    day, minute, expires:Timestamp.fromMillis((day+2)*DAY),
    puts:old.day === day ? old.puts : 0,
    pulls:old.day === day ? old.pulls : 0,
    bytes:old.day === day ? old.bytes : 0,
    burst:old.minute === minute ? old.burst : 0
  };
  credit(++state.burst <= 90);
  if (kind === 'bridgePut') credit(++state.puts <= 2400);
  else credit(++state.pulls <= 12000 && state.bytes < 64*1024*1024);
  return size => {
    state.bytes += size;
    credit(state.bytes <= 64*1024*1024);
    c.tx.set(meter,state);
  };
}

// Reject unexpected public fields. The intended recipient must always verify
// and decrypt locally. Store only a digest of the daily routing secret.
function parseParcel(data,now) {
  const {id,bucket,expires,parcel} = data;
  check(bucketCode(bucket) && shortId(id) && Number.isSafeInteger(expires) &&
    expires > now && expires <= now + LIFETIME);
  check(typeof parcel === 'string' && Buffer.byteLength(parcel) <= PACKET_BYTES);
  let p;
  try { p = JSON.parse(parcel); } catch { check(false); }
  check(p && typeof p === 'object' && !Array.isArray(p) && Object.keys(p).length === 6 &&
    p.id === id && p.expires === expires && p.bucket === bucket && shortId(p.tag) &&
    Number.isInteger(p.hops) && p.hops >= 1 && p.hops <= 12 &&
    typeof p.sealed === 'string' && p.sealed.length <= 12288 && /^[a-zA-Z0-9_-]+$/.test(p.sealed));
  const decoded = Buffer.from(p.sealed,'base64url');
  check(decoded.length >= 40 && decoded.toString('base64url') === p.sealed);
  const digest = createHash('sha256').update(p.sealed,'utf8').digest();
  check(digest.subarray(0,16).toString('base64url') === id);
  return p;
}

async function put(c,data,now) {
  const p = parseParcel(data,now);
  const save = await reserve(c,'bridgePut',now);
  const channel = channelFor(p.bucket);
  const key = ref('bridgeMessages', hash(channel + '|' + p.id));
  const current = (await c.tx.get(key)).data();
  if (current) {
    // Different routes may use different numbers of hops. First copy wins.
    // Replays cannot extend the expiry, reset hops, change the body or reorder it.
    const first = JSON.parse(current.body);
    check(first.tag === p.tag && first.sealed === p.sealed && first.expires === p.expires,
      'already-exists','Diese Nachricht wurde bereits anders gespeichert.');
  } else {
    c.tx.create(key, {channel, body:JSON.stringify({...p,bucket:null}), created:now,
      expires:Timestamp.fromMillis(p.expires)});
  }
  save(0);
  return {ok:true};
}

async function pull(c,data,now) {
  const {buckets,cursor} = data;
  check(Array.isArray(buckets) && buckets.length > 0 && buckets.length <= 25 && buckets.every(bucketCode));
  const destinations = new Map(buckets.map(bucket => [channelFor(bucket),bucket]));
  const channels = [...destinations.keys()].sort();
  const scope = hash(channels.join('|')).slice(0,32);
  // Exclude expired documents before taking a page, including while Firestore's
  // asynchronous TTL cleanup is still pending. Server-assigned arrival order
  // gives new messages priority. Document IDs break ties when paging.
  let query = db.collection('bridgeMessages').where('channel','in',channels)
    .where('created','>',now-LIFETIME).where('expires','>',Timestamp.fromMillis(now))
    .orderBy('created','desc').orderBy('expires','desc').orderBy(FieldPath.documentId(),'desc');
  if (cursor != null) {
    check(typeof cursor === 'string' && cursor.length <= 140);
    const match = /^([a-f0-9]{32})\.(\d{13})\.(\d{13})\.([a-f0-9]{64})$/.exec(cursor);
    check(match && match[1] === scope);
    query = query.startAfter(Number(match[2]), Timestamp.fromMillis(Number(match[3])), match[4]);
  }
  const save = await reserve(c,'bridgePull',now);
  const result = await c.tx.get(query.limit(PAGE+1));
  const rows = result.docs.slice(0,PAGE);
  let cursorNext = null;
  if (result.size > PAGE) {
    const last = rows.at(-1), entry = last.data();
    cursorNext = [scope,entry.created,entry.expires.toMillis(),last.id].join('.');
  }
  const items = [];
  for (const row of rows) {
    const entry = row.data(), bucket = destinations.get(entry.channel);
    const expires = entry.expires.toMillis();
    if (!bucket || expires <= Date.now()) continue;
    const message = JSON.parse(entry.body);
    items.push({id:message.id, bucket, expires, parcel:JSON.stringify({...message,bucket})});
  }
  save(Buffer.byteLength(JSON.stringify(items)));
  return {items,cursor:cursorNext};
}

async function bridge(c,data) {
  const now = Date.now();
  return data.action === 'bridgePut' ? put(c,data,now) : pull(c,data,now);
}
module.exports = {bridge,quotaFor};
