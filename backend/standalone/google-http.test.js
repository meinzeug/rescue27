'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {join}=require('node:path');
const {tmpdir}=require('node:os');
const {once}=require('node:events');
const {DatabaseSync}=require('node:sqlite');
const {createServer}=require('./server');
const origin='https://rescue.dorfspy.de';
const clientId='12345-example.apps.googleusercontent.com';

test('Google: one-time login, web binding, app, restart, password isolation and reauthentication',async t=>{
  const dataDir=fs.mkdtempSync(join(tmpdir(),'rescue27-google-'));
  let base,server;
  const start=async (enabled=true)=>{
    server=createServer({dataDir,googleClientId:enabled?clientId:null,
      googleVerify:async(credential,nonce)=>{
        assert.match(nonce,/^[\w-]{43}$/);
        if(!['subject-one','subject-two'].includes(credential)) throw Error('untrusted token');
        return {sub:credential};
      }}).listen(0,'127.0.0.1');
    await once(server,'listening');
    base='http://127.0.0.1:'+server.address().port+'/api/';
  };
  const stop=async()=>{if(server?.listening){server.close();await once(server,'close');}};
  t.after(async()=>{await stop();fs.rmSync(dataDir,{recursive:true,force:true});});
  async function call(route,body,headers={},status=200){
    const res=await fetch(base+route,{method:body?'POST':'GET',body:JSON.stringify(body),
      headers:{'X-Rescue-Client':'app','Content-Type':'application/json',...headers}});
    const data=await res.json();
    assert.equal(res.status,status,route+' '+data.error?.message);
    assert.equal(res.headers.get('cache-control'),'no-store');
    return {...data,cookie:res.headers.get('set-cookie')?.split(';')[0]};
  }
  const config='auth/google/config',challenge='auth/google/challenge',login='auth/google';
  const web={'X-Rescue-Client':'web',Origin:origin};
  await start(false);
  assert.equal((await call(config)).clientId,null);
  await call(challenge,{},{},503);
  await stop();
  await start();
  assert.equal((await call(config)).clientId,clientId);
  await call(challenge,{},{...web,Origin:'https://example.org'},403);
  const a=await call(challenge,{},web);
  const proof={credential:'subject-one',nonce:a.nonce};
  assert.match(a.cookie,/^__Host-rescue27-google=/);
  await call(login,proof,{},401);
  await call(login,proof,web,401);
  const browser={...web,Cookie:a.cookie};
  const first=await call(login,proof,browser);
  assert.equal(first.user.authProvider,'google');
  assert.equal(first.token,undefined);
  assert(!JSON.stringify(first).includes(proof.credential));
  await call(login,proof,browser,401);
  const cookie={...web,Cookie:first.cookie};
  assert.deepEqual((await call('session',undefined,cookie)).user,first.user);
  await call('login',{username:first.user.username,password:'wrong-password-123'},{},401);
  const invalid={credential:'invalid',nonce:(await call(challenge,{})).nonce};
  await call(login,invalid,{},401);
  await call(login,{...proof,nonce:invalid.nonce},{},401);
  const stale=(await call(challenge,{})).nonce;
  await stop();
  const db=new DatabaseSync(join(dataDir,'accounts.sqlite'));
  const subject=db.prepare('SELECT subject_hash FROM google_accounts').get().subject_hash;
  db.close();
  assert.match(subject,/^[a-f0-9]{64}$/);
  await start();
  await call(login,{...proof,nonce:stale},{},401);
  const fresh=async(headers={},body={},credential=proof.credential)=>({credential,nonce:(await call(challenge,body,headers)).nonce});
  const app=await call(login,await fresh());
  assert.equal(app.cookie,undefined);
  assert.deepEqual(app.user,first.user);
  const bearer={Authorization:'Bearer '+app.token};
  const purpose={purpose:'delete'};
  await call(challenge,purpose,{},401);
  await call('delete',{password:'wrong-password-123'},bearer,401);
  await call('delete',await fresh(),bearer,401);
  await call('delete',await fresh(bearer,purpose,'subject-two'),bearer,403);
  const remove=await fresh(bearer,purpose);
  await call(login,remove,{},401);
  const otherSession={Authorization:'Bearer '+(await call(login,await fresh())).token};
  await call('delete',remove,otherSession,401);
  await call('delete',remove,bearer);
  await call('session',undefined,cookie,401);
  await call('session',undefined,bearer,401);
  const account=await call(login,await fresh());
  assert.notEqual(account.user.uid,app.user.uid);
});
