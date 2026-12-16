'use strict';

const test=require('node:test');
const assert=require('node:assert/strict');
const {generateKeyPairSync,randomBytes,sign}=require('node:crypto');
const {OAuth2Client}=require('google-auth-library');
const {createGoogleVerifier}=require('./google');

// Only in-memory RSA keys. The SDK does the real signature verification.
// Every verifier below captures a local fetch mock before any token is sent.
const pair=()=>generateKeyPairSync('rsa',{modulusLength:2048});
const good=pair(),other=pair();
const pem=key=>key.publicKey.export({format:'pem',type:'spki'});
const kid='local-key-01';
const nonce=randomBytes(32).toString('base64url');
const clientId='123-web.apps.googleusercontent.com';
const androidClientId='123-android.apps.googleusercontent.com';
const options={clientId,androidClientId};
const sub='900000000000000012345';
const base64=json=>Buffer.from(JSON.stringify(json)).toString('base64url');
function token(changes={},header={},key=good) {
  const now=Math.floor(Date.now()/1000);
  const claims={aud:clientId,iss:'https://accounts.google.com',iat:now-5,exp:now+3500,nonce,sub,
    email:'must-not-link@example.invalid',email_verified:true,name:'Local test',...changes};
  const text=base64({alg:'RS256',typ:'JWT',kid,...header})+'.'+base64(claims);
  return text+'.'+sign('RSA-SHA256',Buffer.from(text),key.privateKey).toString('base64url');
}
const keys=(data={[kid]:pem(good)},headers={})=>Response.json(data,{headers:{'cache-control':'public, max-age=3600, must-revalidate',...headers}});
function local(t,provider=()=>keys(),config=options) {
  const calls=[];
  t.mock.method(globalThis,'fetch',async(url,params)=>{
    calls.push({url,params});
    return provider(calls.length);
  });
  return {calls,verify:createGoogleVerifier(config)};
}
function rejected(promise) {
  return assert.rejects(promise,error=>{
    assert.equal(error.message,'Google-Anmeldung fehlgeschlagen.');
    assert.equal(error.cause,undefined);
    assert.ok(!error.stack.includes(nonce) && !error.stack.includes(sub));
    return true;
  });
}

test('ungültige Konfiguration aktiviert keine beliebigen OAuth-Clients',t=>{
  const fetch=t.mock.method(globalThis,'fetch',async()=>{throw Error('offline');});
  for(const bad of [undefined,{},null,{clientId:''},{clientId:'*'},{clientId:'https://example.com'},
    {clientId:' 123-web.apps.googleusercontent.com'},{clientId:[clientId]},{clientId,androidClientId:'falsch'},
    {clientId,androidClientId:42}]) assert.throws(()=>createGoogleVerifier(bad));
  assert.equal(fetch.mock.callCount(),0);
});

test('echte RSA-Prüfung für Web und Android, nur die unveränderte sub wird zurückgegeben',async t=>{
  const {calls,verify}=local(t);
  for(const azp of [clientId,androidClientId,undefined]){
    for(const iss of ['accounts.google.com','https://accounts.google.com']){
      assert.deepEqual(await verify(token({azp,iss}),nonce),{sub});
    }
  }
  assert.deepEqual(await verify(token({sub:'Case-Sensitive_01',email_verified:false}),nonce),{sub:'Case-Sensitive_01'});
  assert.equal(calls.length,1);
  const {url,params}=calls[0];
  assert.equal(url,'https://www.googleapis.com/oauth2/v1/certs');
  assert.equal(params.redirect,'error');
  assert.equal(params.method,'GET');
  assert.equal(params.credentials,'omit');
  assert.equal(params.body,undefined);
  assert.deepEqual(params.headers,{Accept:'application/json'});
  assert.ok(params.signal instanceof AbortSignal);
});

test('ohne Android-Konfiguration ist ausschließlich der Web-Client als azp zulässig',async t=>{
  const {calls,verify}=local(t,undefined,{clientId,androidClientId:''});
  for(const azp of [androidClientId,null,'',123,[clientId]]) await rejected(verify(token({azp}),nonce));
  assert.equal(calls.length,0);
  assert.deepEqual(await verify(token({azp:clientId}),nonce),{sub});
});

test('falsche Zielgruppe, Aussteller, Zeit, Nonce oder Nutzerkennung scheitern vor externem Abruf',async t=>{
  const {verify,calls}=local(t);
  const now=Math.floor(Date.now()/1000);
  for(const changes of [
    {aud:androidClientId},{aud:[clientId]},{aud:'wrong'},{aud:undefined},
    {azp:'other.apps.googleusercontent.com'},{azp:null},{azp:[androidClientId]},
    {iss:'googleapis.com'},{iss:'http://accounts.google.com'},{iss:'https://accounts.google.com/'},
    {iss:undefined},{nonce:undefined},{nonce:nonce+'1'},{nonce:randomBytes(32).toString('base64url')},
    {nonce:[nonce]},{nonce:'😀'.repeat(nonce.length)},{sub:null},{sub:''},{sub:' '},{sub:['1']},
    {sub:'a'.repeat(256)},{sub:'person\nname'},{sub:'ä'},{sub:1234},
    {iat:now+120},{iat:now-1200},{iat:null},{iat:String(now)},{iat:now-1.5},
    {exp:now},{exp:now-1},{exp:String(now+50)},{exp:now+8000},{exp:null},{exp:now+100.5},
    {iat:now+5,exp:now+3},{iat:undefined},{exp:undefined}
  ]) await rejected(verify(token(changes),nonce));
  const signed=token();
  for(const value of [undefined,null,'','tiny','-'.repeat(129),'?'.repeat(32),[nonce],nonce+'x'])
    await rejected(verify(signed,value));
  assert.equal(calls.length,0);
});

test('JWS-Umschlag und RSA-Signaturlänge werden vor dem Abruf streng begrenzt',async t=>{
  const {verify,calls}=local(t);
  const parts=token().split('.');
  for(const input of [null,1,[token()],{},'','.','abc.def.ghi','*'.repeat(16385),
    parts.join('.')+'=',parts.join('.')+'.extra',parts[0]+'.'+parts[1]+'.AA',
    '___.'+parts.slice(1).join('.'),base64(null)+'.'+parts.slice(1).join('.'),
    parts[0]+'.'+base64([])+'.'+parts[2]])await rejected(verify(input,nonce));
  for(const header of [{alg:'none'},{alg:'HS256'},{alg:'ES256'},{kid:undefined},{kid:'../key'},
    {kid:'a'.repeat(129)},{kid:{}},{typ:'other'},{jku:'https://example.invalid/keys'},
    {x5u:'https://example.invalid/cert'},{crit:['jku']},{b64:false}])
    await rejected(verify(token({},header),nonce));
  assert.equal(calls.length,0);
});

test('fremde Signaturen, veränderte Nutzdaten und unbekannte kid können keine Identität belegen',async t=>{
  const {calls,verify}=local(t);
  await rejected(verify(token({}, {},other),nonce));
  const pieces=token().split('.');
  pieces[1]=base64({...JSON.parse(Buffer.from(pieces[1],'base64url')),sub:'changed'});
  await rejected(verify(pieces.join('.'),nonce));
  await rejected(verify(token({},{kid:'another-issuer'}),nonce));
  assert.equal(calls.length,1);
  assert.deepEqual(await verify(token(),nonce),{sub});
});

test('eine gemeinsame Schlüsselladung bei parallelen Logins und begrenzte gleichzeitige Prüfungen',async t=>{
  let finish;
  const wait=new Promise(resolve=>{finish=resolve;});
  const {verify,calls}=local(t,async()=>{await wait;return keys();});
  const signed=token();
  const checks=Array.from({length:24},()=>verify(signed,nonce));
  await rejected(verify(signed,nonce));
  assert.equal(calls.length,1);
  finish();
  assert.ok((await Promise.all(checks)).every(row=>row.sub===sub));
  assert.deepEqual(await verify(signed,nonce),{sub});
  assert.equal(calls.length,1);
});

test('Ausfall der Zertifikatsquelle führt zu kurzer Abrufpause und keinen offengelegten Fehlerdaten',async t=>{
  let clock=Date.now();
  t.mock.method(Date,'now',()=>clock);
  const {calls,verify}=local(t,n=>{if(n===1)throw Error('Private Daten '+nonce);return keys();});
  const signed=token();
  await rejected(verify(signed,nonce));
  await rejected(verify(signed,nonce));
  assert.equal(calls.length,1);
  clock+=16000;
  assert.deepEqual(await verify(signed,nonce),{sub});
  assert.equal(calls.length,2);
});

test('abgelaufene Cache-Antworten mit veralteten Schlüsseln werden abgewiesen',async t=>{
  const {calls,verify}=local(t,()=>keys(undefined,{'cache-control':'max-age=60',age:'90'}));
  const signed=token();
  await rejected(verify(signed,nonce));
  await rejected(verify(signed,nonce));
  assert.equal(calls.length,1);
});

test('unpassende Zertifikate, Redirects, falsches Format und übergroße Antworten scheitern',async t=>{
  let response;
  const mock=t.mock.method(globalThis,'fetch',async()=>response);
  const small=generateKeyPairSync('rsa',{modulusLength:1024});
  const ecc=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
  const signed=token();
  const bad=[
    new Response(null,{status:302,headers:{Location:'https://example.invalid'}}),
    new Response(null,{status:429}),new Response(null,{status:503}),new Response('{}'),
    new Response('{broken',{headers:{'content-type':'application/json'}}),
    keys(null),keys([]),keys({}),keys({[kid]:true}),keys({[kid]:'bad'}),
    keys({[kid]:pem(small)}),keys({[kid]:pem(ecc)}),keys({[kid]:pem(good),'../path':pem(good)}),
    keys(undefined,{'content-length':'100000'}),keys({[kid]:'a'.repeat(70000)})
  ];
  for(response of bad)await rejected(createGoogleVerifier(options)(signed,nonce));
  assert.equal(mock.mock.callCount(),bad.length);
});

test('die signierte SDK-Antwort wird separat geprüft, kein Vertrauen in die Vorprüfung',async t=>{
  const {verify,calls}=local(t);
  const signed=token(),payload=JSON.parse(Buffer.from(signed.split('.')[1],'base64url'));
  let current;
  t.mock.method(OAuth2Client.prototype,'verifyIdToken',async()=>({getPayload:()=>current}));
  for(current of [undefined,{},null,{...payload,iss:'other'},{...payload,sub:null},{...payload,nonce:'x'},
    {...payload,aud:androidClientId},{...payload,azp:'other'},{...payload,exp:1}])await rejected(verify(signed,nonce));
  assert.equal(calls.length,0);
});

test('ein während des Zertifikatsabrufs abgelaufenes Token wird abgewiesen',async t=>{
  let clock=Date.now();
  t.mock.method(Date,'now',()=>clock);
  const {verify}=local(t,()=>{clock+=30000;return keys();});
  await rejected(verify(token({exp:Math.floor(clock/1000)+15}),nonce));
});
