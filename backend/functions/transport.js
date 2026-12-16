'use strict';

const {createHash,createPublicKey,verify} = require('node:crypto');
const {allowed,check,id,text} = require('./shared');
const unpack = value => Buffer.from(value,'base64url');
function json(value) {
  try { return JSON.parse(value); } catch { check(false); }
}

function signed(key, fields, signature) {
  const keyBytes = unpack(text(key,43,true));
  const signatureBytes = unpack(text(signature,86,true));
  check(keyBytes.length===32 && signatureBytes.length===64);
  const pub = createPublicKey({key:{kty:'OKP',crv:'Ed25519',x:key},format:'jwk'});
  allowed(verify(null,Buffer.from(JSON.stringify(fields)),pub,signatureBytes));
}

// Only the already-public contact card and transportation header are inspected.
// Devices still verify signatures, decrypt messages, check revisions and sign ACKs.
function readCard(keyId,card) {
  const p = json(unpack(card).toString('utf8'));
  check(p && typeof p === 'object');
  const {name,ed,x,sig} = p;
  text(name,60,true);
  check(unpack(text(x,43,true)).length === 32 && unpack(x).some(n=>n!==0));
  const computed = createHash('sha256').update(JSON.stringify([ed,x])).digest().subarray(0,20);
  allowed(keyId === computed.toString('base64url'));
  signed(ed,['rescue27-identity-1',name,ed,x],sig);
  return ed;
}

function readEnvelope(me,contact,data,envelope) {
  const p = json(envelope);
  check(p && typeof p === 'object' && p.v===1 && p.id===data.id && p.expires===data.expires
    && [0,1,2].includes(p.priority) && typeof p.box==='string'
    && /^[a-zA-Z0-9_-]+$/.test(p.box) && unpack(p.box).length>=40);
  const sender = me.keys.find(k=>k.keyId===id(p.from));
  allowed(sender && contact.keys.some(k=>k.keyId===id(p.to)));
  const ed = readCard(sender.keyId,sender.card);
  signed(ed,['rescue27-packet-1',p.v,p.id,p.from,p.to,p.expires,p.priority,p.box],p.sig);
  return p.to;
}
module.exports = {readCard,readEnvelope};
