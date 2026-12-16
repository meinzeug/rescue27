'use strict';

const {createPublicKey, timingSafeEqual} = require('node:crypto');
const {OAuth2Client} = require('google-auth-library');

const issuers = ['accounts.google.com', 'https://accounts.google.com'];
const certsUrl = 'https://www.googleapis.com/oauth2/v1/certs';
const maxBytes = 64 * 1024;
const clientPattern = /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,196}\.apps\.googleusercontent\.com$/;
const noncePattern = /^[A-Za-z0-9_-]{22,128}$/;
const keyPattern = /^[A-Za-z0-9_-]{1,128}$/;
const record = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const denied = () => new Error('Google-Anmeldung fehlgeschlagen.');

function decode(segment) {
  if (!/^[A-Za-z0-9_-]+$/.test(segment)) throw denied();
  const bytes = Buffer.from(segment,'base64url');
  if (bytes.toString('base64url') !== segment) throw denied();
  return bytes;
}
function json(bytes) {
  const value = JSON.parse(new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes));
  if (!record(value)) throw denied();
  return value;
}
function claims(payload,nonce,clientId,androidClientId) {
  const now = Math.floor(Date.now()/1000);
  if (!record(payload) || !issuers.includes(payload.iss) || payload.aud !== clientId ||
      (Object.hasOwn(payload,'azp') && payload.azp !== clientId &&
        (!androidClientId || payload.azp !== androidClientId)) ||
      typeof payload.sub !== 'string' || !/^[!-~]{1,255}$/.test(payload.sub) ||
      !Number.isSafeInteger(payload.exp) || !Number.isSafeInteger(payload.iat) ||
      payload.exp <= now || payload.exp <= payload.iat || payload.exp-payload.iat > 7200 ||
      payload.iat > now+30 || payload.iat < now-600 ||
      typeof payload.nonce !== 'string' || !noncePattern.test(payload.nonce) ||
      payload.nonce.length !== nonce.length ||
      !timingSafeEqual(Buffer.from(payload.nonce),Buffer.from(nonce))) throw denied();
}

// Reject malformed or unrelated input before a cold certificate fetch. These
// untrusted claims never establish identity. Recheck the signed ticket below.
function preflight(credential,nonce,clientId,androidClientId) {
  if (typeof credential !== 'string' || credential.length > 16384 ||
      typeof nonce !== 'string' || !noncePattern.test(nonce)) throw denied();
  const pieces = credential.split('.');
  if (pieces.length !== 3 || pieces[0].length > 1024 || pieces[2].length > 684) throw denied();
  const header = json(decode(pieces[0]));
  if (header.alg !== 'RS256' || typeof header.kid !== 'string' || !keyPattern.test(header.kid) ||
      (Object.hasOwn(header,'typ') && header.typ !== 'JWT') ||
      Object.keys(header).some(k=>!['alg','kid','typ'].includes(k)) ||
      ![256,384,512].includes(decode(pieces[2]).length)) throw denied();
  claims(json(decode(pieces[1])),nonce,clientId,androidClientId);
}

async function certificates(fetchImpl) {
  // This is the only outbound request. No token, nonce, kid, user-supplied
  // URL, cookies or application credentials are ever sent to the endpoint.
  const response = await fetchImpl(certsUrl,{
    method:'GET',redirect:'error',credentials:'omit',signal:AbortSignal.timeout(6000),
    headers:{Accept:'application/json'}
  });
  if (response.status !== 200 || !response.body ||
      !/^application\/json(?:\s*;|$)/i.test(response.headers.get('content-type')||'') ||
      Number(response.headers.get('content-length')) > maxBytes) {
    await response.body?.cancel();
    throw denied();
  }
  let size=0;
  const chunks=[];
  for await (const chunk of response.body) {
    size += chunk.byteLength;
    if (size > maxBytes) throw denied();
    chunks.push(chunk);
  }
  const data = json(Buffer.concat(chunks,size));
  const keys = Object.entries(data);
  if (!keys.length || keys.length > 32) throw denied();
  for (const [kid,pem] of keys) {
    if (!keyPattern.test(kid) || typeof pem !== 'string' || pem.length > 8192 ||
        !/^-----BEGIN (?:CERTIFICATE|PUBLIC KEY)-----\r?\n/.test(pem)) throw denied();
    const publicKey = createPublicKey(pem);
    if (publicKey.asymmetricKeyType !== 'rsa' || !(publicKey.asymmetricKeyDetails.modulusLength >= 2048))
      throw denied();
  }
  // The SDK caches these PEM keys by max-age. Never extend the provider's
  // limit, including when a shared cache has already held the response.
  const control=response.headers.get('cache-control')||'';
  const advertised=/(?:^|,)\s*max-age=(\d{1,9})\s*(?:,|$)/i.exec(control)?.[1];
  const lifetime=Number(advertised||0);
  const age=Number(response.headers.get('age')||0);
  if (!Number.isSafeInteger(age) || age < 0 || (advertised && age > lifetime)) throw denied();
  const ttl = /(?:no-store|no-cache)/i.test(control) ? 0 : Math.min(86400,lifetime-age);
  return {data,headers:new Headers({'cache-control':'max-age='+Math.max(0,ttl)})};
}

// OAuth2Client checks Google's signature and caches the signing keys. Limit
// cache misses, including groups of concurrent requests and provider outages.
function certificateTransport(fetchImpl) {
  let pending, retryAt=0;
  return {async request(options) {
    if (options.url !== certsUrl || (options.method && options.method !== 'GET')) throw denied();
    if (pending) return pending;
    if (Date.now() < retryAt) throw denied();
    retryAt = Date.now()+15000;
    pending = certificates(fetchImpl).finally(()=>{pending=undefined;});
    return pending;
  }};
}

function createGoogleVerifier({clientId,androidClientId}={}) {
  if (typeof clientId !== 'string' || !clientPattern.test(clientId) ||
      (androidClientId != null && androidClientId !== '' &&
        (typeof androidClientId !== 'string' || !clientPattern.test(androidClientId))))
    throw new Error('Ungültige Google-Client-ID.');
  const client = new OAuth2Client({
    clientId,issuers,useAuthRequestParameters:false,
    transporter:certificateTransport(globalThis.fetch)
  });
  let active=0;
  return async function verify(credential,nonce) {
    if (active >= 24) throw denied();
    active++;
    try {
      preflight(credential,nonce,clientId,androidClientId);
      const ticket = await client.verifyIdToken({idToken:credential,audience:clientId,maxExpiry:7500});
      const payload = ticket.getPayload();
      claims(payload,nonce,clientId,androidClientId);
      return {sub:payload.sub};
    } catch {
      // SDK errors can include the entire JWT or decoded profile data.
      throw denied();
    } finally {
      active--;
    }
  };
}

module.exports={createGoogleVerifier};
