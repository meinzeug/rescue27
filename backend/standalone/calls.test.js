'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {randomBytes,randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {mkdtempSync,rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const {WebSocket} = require('ws');
const {createServer} = require('./server');

const key = ()=>randomBytes(32).toString('base64url');
const headers = token=>({'X-Rescue-Client':'app',...(token ? {Authorization:'Bearer '+token} : {})});
async function fixture(t,serviceFactory) {
  const dataDir = mkdtempSync(join(tmpdir(),'rescue27-calls-'));
  const server = createServer({dataDir,serviceFactory}).listen(0,'127.0.0.1');
  const sockets = new Set();
  t.after(async()=>{
    for (const ws of sockets) ws.terminate();
    await new Promise(resolve=>server.close(resolve));
    rmSync(dataDir,{recursive:true,force:true});
  });
  await once(server,'listening');
  const host = '127.0.0.1:'+server.address().port+'/api/';
  const endpoint = 'ws://'+host+'calls';
  async function post(path,body,token) {
    const response = await fetch('http://'+host+path,{method:'POST',redirect:'error',
      headers:{...headers(token),'Content-Type':'application/json'},body:JSON.stringify(body)});
    const result = await response.json();
    assert.equal(response.status,200,path+' '+(result.error?.code || ''));
    return result;
  }
  async function person(name) {
    const credentials = {username:randomUUID(),password:key(),name};
    const {user,token} = await post('register',credentials);
    return {uid:user.uid,token,name,
      api:(action,fields={})=>post('rescue',{action,...fields},token),
      logout:()=>post('logout',{},token),
      remove:(current=token)=>post('delete',{password:credentials.password},current),
      login:async()=>({uid:user.uid,token:(await post('login',credentials)).token})};
  }
  async function refused(expected,customHeaders,path='') {
    const ws = new WebSocket(endpoint+path,{headers:customHeaders,followRedirects:false});
    sockets.add(ws);
    await new Promise((resolve,reject)=>{
      ws.once('open',()=>reject(Error('Unexpected upgrade')));
      ws.once('error',reject);
      ws.once('unexpected-response',(req,res)=>{
        res.resume();
        if (res.statusCode===expected && !res.headers.location) resolve();
        else reject(Error('Unexpected status '+res.statusCode));
      });
    });
    sockets.delete(ws);
  }
  async function open(user) {
    const ws = new WebSocket(endpoint,{headers:{...headers(user.token),'X-Rescue-User':user.uid},
      perMessageDeflate:false,followRedirects:false});
    sockets.add(ws);
    const queue = [];
    let waiting;
    const closed = new Promise(resolve=>ws.once('close',code=>{
      sockets.delete(ws);
      resolve(code);
    }));
    ws.on('error',()=>{});
    ws.on('message',(body,binary)=>{
      const entry = binary ? body : JSON.parse(body.toString('utf8'));
      if (waiting) { const take=waiting; waiting=null; take(entry); }
      else queue.push(entry);
    });
    async function read(type,timeout=8000) {
      const result = queue.length ? queue.shift() : await new Promise((resolve,reject)=>{
        assert.ok(!waiting);
        const timer = setTimeout(()=>reject(Error('Timed out waiting for '+type)),timeout);
        waiting = value=>{ clearTimeout(timer); resolve(value); };
      });
      if (type === 'media') assert.ok(Buffer.isBuffer(result));
      else if (type) assert.equal(result.type,type);
      return result;
    }
    await read('ready');
    const send = msg=>ws.send(Buffer.isBuffer(msg) ? msg : JSON.stringify(msg));
    return {uid:user.uid,ws,send,read,closed};
  }
  return {person,open,refused,dataDir};
}
async function link(a,b) { await b.api('accept',{code:(await a.api('invite')).code}); }
async function setup(t,serviceFactory) {
  const f = await fixture(t,serviceFactory);
  const a = await f.person('Alex'), b = await f.person('Robin');
  await link(a,b);
  return {...f,a,b,x:await f.open(a),y:await f.open(b)};
}
async function ring(x,y,video=false) {
  const first = key();
  x.send({type:'call',uid:y.uid,key:first,video});
  const sent = await x.read('ringing'), incoming = await y.read('incoming');
  assert.match(sent.id,/^[A-Za-z0-9_-]{22}$/);
  assert.ok(sent.uid === y.uid && incoming.uid === x.uid && incoming.id === sent.id);
  assert.ok(incoming.key === first && incoming.video === video);
  assert.equal(sent.name,'Robin');
  assert.equal(incoming.name,'Alex');
  return {id:sent.id,first,video};
}
async function accept(x,y,offer,video=false) {
  const second = key();
  y.send({type:'accept',id:offer.id,key:second,video});
  const outgoing = await x.read('connected'), incoming = await y.read('connected');
  assert.ok(outgoing.id===offer.id && incoming.id===offer.id && outgoing.key===second &&
    incoming.key===offer.first && outgoing.uid===y.uid && incoming.uid===x.uid);
  assert.equal(outgoing.video,video && offer.video);
  assert.equal(incoming.video,outgoing.video);
}
async function ended(x,y,reason) {
  for (const p of [x,y]) assert.equal((await p.read('ended')).reason,reason);
}

test('upgrade requires a current app bearer on the exact path without cookies, Origin or redirects',async t=>{
  const f = await fixture(t), a = await f.person('Sky');
  await f.refused(401,headers());
  await f.refused(401,headers(key()));
  await f.refused(403,{Authorization:headers(a.token).Authorization});
  await f.refused(403,{...headers(a.token),Cookie:'x=y'});
  await f.refused(403,{...headers(a.token),Origin:'https://example.org'});
  await f.refused(401,{...headers(a.token),'X-Rescue-User':'x'.repeat(32)});
  await f.refused(404,headers(a.token),'?token=forbidden');
  await f.refused(404,headers(a.token),'/');
  const first = await f.open(a);
  const fresh = await a.login(), second = await f.open(fresh);
  assert.equal(await first.closed,4001);
  await a.logout();
  await f.refused(401,headers(a.token));
  assert.equal(second.ws.readyState,WebSocket.OPEN);
  await a.remove(fresh.token);
  assert.equal(await second.closed,4003);
});

test('direct mutual contacts only, no offline handoff, no acceptance by caller or media while ringing',async t=>{
  const {a,b,x,y,person,open} = await setup(t);
  const c = await person('Kim'), z = await open(c);
  await link(b,c); await b.api('profile',{relay:true}); await a.api('profile',{depth:2});
  const request = {type:'call',uid:c.uid,key:key(),video:false};
  x.send(request);
  assert.equal((await x.read('error')).reason,'unavailable');
  x.send({...request,uid:b.uid,key:'A'.repeat(43)});
  assert.equal((await x.read('error')).reason,'invalid');
  const offer = await ring(x,y,true);
  x.send(randomBytes(128));
  x.send({type:'accept',id:offer.id,key:key(),video:true});
  assert.equal((await x.read('error')).reason,'invalid');
  z.send({...request,uid:b.uid});
  assert.equal((await z.read('error')).reason,'busy');
  y.send({type:'decline',id:offer.id});
  await ended(x,y,'declined');
  y.ws.close(); await y.closed;
  x.send({...request,uid:b.uid});
  assert.equal((await x.read('error')).reason,'unavailable');
});

test('explicit video negotiation, opaque media in both directions, cancellation and revocation',async t=>{
  const {a,b,x,y} = await setup(t);
  const audio = await ring(x,y,true);
  await accept(x,y,audio,false);
  const payload = randomBytes(1600);
  x.send(payload);
  assert.ok((await y.read('media')).equals(payload));
  y.send({type:'hangup',id:audio.id});
  await ended(x,y,'hangup');
  const video = await ring(x,y,true);
  await accept(x,y,video,true);
  const large = randomBytes(34*1024);
  y.send(large);
  assert.ok((await x.read('media')).equals(large));
  x.send({type:'hangup',id:audio.id});
  assert.equal((await x.read('error')).reason,'invalid');
  await a.api('block',{uid:b.uid});
  await ended(x,y,'revoked');
  x.send({type:'call',uid:b.uid,key:key(),video:false});
  assert.equal((await x.read('error')).reason,'unavailable');
});

test('caller may cancel during lookup or ringing without leaving the peer busy',async t=>{
  const {x,y} = await setup(t);
  x.send({type:'call',uid:y.uid,key:key(),video:false});
  x.send({type:'cancel'});
  const response = await x.read();
  if (response.type==='ringing') {
    await y.read('incoming'); await ended(x,y,'hangup');
  } else {
    assert.equal(response.type,'error');
    assert.equal(response.reason,'cancelled');
  }
  await ring(x,y);
  x.send({type:'cancel'});
  await ended(x,y,'hangup');
});

test('logout and expired sessions disconnect live peers and invalidate the bearer',async t=>{
  const {b,x,y,dataDir,refused} = await setup(t);
  await accept(x,y,await ring(x,y));
  await b.logout();
  assert.equal(await y.closed,4003);
  assert.equal((await x.read('ended')).reason,'revoked');
  await refused(401,headers(b.token));
  const accounts = new DatabaseSync(join(dataDir,'accounts.sqlite'));
  try { accounts.prepare('UPDATE sessions SET expires=0 WHERE uid=?').run(x.uid); }
  finally { accounts.close(); }
  x.send({type:'call',uid:y.uid,key:key(),video:false});
  assert.equal(await x.closed,4003);
});

test('an oversized frame closes the sending socket and ends the call',async t=>{
  const {x,y} = await setup(t);
  await accept(x,y,await ring(x,y,true),true);
  x.send(randomBytes(34*1024+1));
  assert.equal(await x.closed,1009);
  assert.equal((await y.read('ended')).reason,'disconnected');
});

test('permission recheck also ends calls after a withdrawal outside the HTTP handler',async t=>{
  let direct;
  const {a,b,x,y} = await setup(t,options=>{
    direct = require('../functions/selfhost').createService(options);
    return direct;
  });
  await accept(x,y,await ring(x,y));
  // Use the actual model, deliberately skipping the server's disconnect hook.
  await direct({auth:{uid:b.uid},data:{action:'removeFriend',uid:a.uid}});
  await ended(x,y,'revoked');
});

test('rapidly exceeding the media byte budget closes the sender',async t=>{
  const {x,y} = await setup(t);
  await accept(x,y,await ring(x,y,true),true);
  for (let i=0;i<11;i++) x.send(randomBytes(34*1024));
  assert.equal(await x.closed,1008);
});

test('unanswered calls expire after thirty seconds on both devices',{timeout:45000},async t=>{
  const {x,y} = await setup(t);
  const started = Date.now();
  const offer = await ring(x,y);
  assert.equal((await x.read('ended',37000)).reason,'timeout');
  assert.equal((await y.read('ended')).reason,'timeout');
  assert.ok(Date.now()-started>=29900);
  y.send({type:'accept',id:offer.id,key:key(),video:false});
  assert.equal((await y.read('error')).reason,'invalid');
});
