'use strict';

const assert = require('node:assert/strict');
const {randomUUID, randomBytes} = require('node:crypto');
const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const dep = createRequire(resolve(__dirname,'../functions/package.json'));
const project = 'demo-rescue27';
const emulator = 'http://127.0.0.1:5001/'+project+'/europe-west3/rescue';
const authUrl = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:';
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8080', 'Use npm test in backend.');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:9099');
assert.equal(process.env.FIREBASE_STORAGE_EMULATOR_HOST, '127.0.0.1:9199');
assert.equal(process.env.GCLOUD_PROJECT,project);
function call(token,action,args = {}) {
  const headers = {'Content-Type':'application/json'};
  if (token) headers.Authorization = 'Bearer '+token;
  return fetch(emulator,{method:'POST',headers,body:JSON.stringify({data:{action,...args}})})
    .then(async res => {
      const body = await res.json();
      if (body.error) throw Object.assign(Error(body.error.message),{code:body.error.status});
      assert.ok(res.ok, action);
      return body.result;
    });
}
async function account(name, options = {}) {
  const input = {email:randomUUID()+'@example.invalid',password:randomBytes(24).toString('base64url'),returnSecureToken:true};
  const res = await fetch(authUrl+'signUp?key=demo',{method:'POST',
    headers:{'Content-Type':'application/json'},body:JSON.stringify(input)});
  assert.equal(res.status,200);
  const {idToken,localId} = await res.json();
  const api = (action,args) => call(idToken,action,args);
  const p = await api('profile',{name,...options});
  assert.equal(p.id,localId);
  return {uid:localId,api,token:idToken};
}
async function link(a,b) {
  const {code} = await a.api('invite');
  await b.api('accept',{code});
}
const deny = promise => assert.rejects(promise,e=>['PERMISSION_DENIED','NOT_FOUND'].includes(e.code));
async function seed(names) {
  const actors = [];
  for (const name of names) actors.push(await account(name, {depth:4,share:4,relay:true}));
  return actors;
}
module.exports = {call,account,link,seed,deny,project,dep,randomUUID};
