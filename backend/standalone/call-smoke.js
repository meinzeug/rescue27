'use strict';

// Default: isolated loopback. A remote run requires an explicit HTTPS origin
// in RESCUE27_SMOKE_URL. Two registrations, no real contacts or media.
const {randomBytes,generateKeyPairSync} = require('node:crypto');
const {mkdtempSync,rmSync} = require('node:fs');
const {once} = require('node:events');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {WebSocket} = require('ws');

const check = ok=>{if (!ok) throw Error('Unexpected response');};
const publicKey = ()=>generateKeyPairSync('x25519').publicKey.export({format:'jwk'}).x;
const headers = token=>({'X-Rescue-Client':'app',...(token ? {Authorization:'Bearer '+token} : {})});
function deadline(promise) {
  let timer;
  const timeout = new Promise((_,reject)=>{ timer = setTimeout(()=>reject(Error('Timeout')),15000); });
  return Promise.race([promise,timeout]).finally(()=>clearTimeout(timer));
}

async function connect(origin,p) {
  const url = new URL('/api/calls',origin);
  url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
  const socket = p.socket = new WebSocket(url,{headers:{...headers(p.token),'X-Rescue-User':p.uid},
    handshakeTimeout:15000,followRedirects:false,perMessageDeflate:false,maxPayload:34*1024});
  const inbox = [];
  let receive,failed=false;
  function incoming(value) {
    if (receive) { const take=receive; receive=null; take(value); }
    else inbox.push(value);
  }
  function stop() { failed=true; incoming(null); }
  p.closed = new Promise(resolve=>socket.once('close',code=>{stop(); resolve(code);}));
  socket.on('error',stop);
  socket.on('message',(data,binary)=>{
    try { incoming(binary ? data : JSON.parse(data.toString('utf8'))); }
    catch { stop(); }
  });
  p.next = async type=>{
    const item = inbox.length ? inbox.shift() : failed ? null :
      await deadline(new Promise(resolve=>{receive=resolve;}));
    check(type==='media' ? Buffer.isBuffer(item) : item?.type===type);
    return item;
  };
  p.send = body=>socket.send(Buffer.isBuffer(body) ? body : JSON.stringify(body));
  await p.next('ready');
}

async function exercise(a,b,video) {
  const first = publicKey(), second = publicKey();
  a.send({type:'call',uid:b.uid,key:first,video:true});
  const dial = await a.next('ringing'), offer = await b.next('incoming');
  const id = dial.id;
  check(id && offer.id===id && offer.uid===a.uid && dial.uid===b.uid && offer.video===true && offer.key===first);
  b.send({type:'accept',id,key:second,video});
  const caller = await a.next('connected'), callee = await b.next('connected');
  check(caller.id===id && callee.id===id && caller.uid===b.uid && callee.uid===a.uid &&
    caller.key===second && callee.key===first && caller.video===video && callee.video===video);
  // Random bytes exercise the relay only. They are never decoded as media.
  const forward = randomBytes(video ? 33*1024 : 740), back = randomBytes(video ? 31*1024 : 812);
  a.send(forward); b.send(back);
  check((await b.next('media')).equals(forward));
  check((await a.next('media')).equals(back));
  b.send({type:'hangup',id});
  for (const p of [a,b]) {
    const ended = await p.next('ended');
    check(ended.id===id && ended.reason==='hangup');
  }
}

async function run(origin) {
  const people = [];
  let phase = 'Erreichbarkeit';
  async function post(endpoint,body,token,expected=200) {
    const response = await fetch(origin+'/api/'+endpoint,{method:'POST',redirect:'error',
      headers:{...headers(token),'Content-Type':'application/json'},body:JSON.stringify(body),
      signal:AbortSignal.timeout(30000)});
    const result = await response.json();
    if (response.status !== expected) throw Object.assign(Error('HTTP'),{status:response.status});
    return result;
  }
  async function register(name) {
    const p = {username:'probe-'+randomBytes(12).toString('hex'),password:randomBytes(32).toString('base64url')};
    people.push(p);
    const result = await post('register',{...p,name});
    p.token = result.token;
    check(typeof p.token==='string' && p.token.length===43 && result.user?.username===p.username);
    p.uid = result.user.uid;
    p.api = (action,body={})=>post('rescue',{action,...body},p.token);
    return p;
  }
  async function cleanup(p) {
    p.socket?.terminate();
    const {username,password} = p;
    // Recover from a lost registration, logout or delete response without
    // registering again. Never attempt to operate on an unrelated account.
    let token = p.cleanupToken || p.token;
    for (let attempt=0;attempt<2;attempt++) {
      if (!token) {
        try {
          const login = await post('login',{username,password});
          check(login.user.username===username && (!p.uid || login.user.uid===p.uid));
          token = login.token;
        } catch (error) { if (error.status===401) return; throw error; }
      }
      try {
        check((await post('delete',{password},token)).ok);
        await post('rescue',{action:'profile'},token,401);
        return;
      } catch (error) {
        if (attempt) throw error;
        token = null;
      }
    }
  }

  try {
    check((await post('rescue',{action:'ping'})).ok);
    phase = 'Registrierung';
    const a=await register('Anrufprobe A'), b=await register('Anrufprobe B');
    check(a.uid && b.uid && a.uid!==b.uid);
    phase = 'Freundschaft';
    const {code} = await a.api('invite');
    check((await b.api('accept',{code})).uid===a.uid);
    check((await a.api('friends')).friends.some(p=>p.uid===b.uid));
    check((await b.api('friends')).friends.some(p=>p.uid===a.uid));
    phase = 'WebSocket-Verbindung';
    await connect(origin,a); await connect(origin,b);
    phase = 'Videoangebot mit reiner Audioannahme';
    await exercise(a,b,false);
    phase = 'Videoannahme und beidseitige Testpakete';
    await exercise(b,a,true);
    phase = 'Abmeldung und Sitzungsentzug';
    for (const p of people) {
      const login = await post('login',{username:p.username,password:p.password});
      check(login.user?.uid===p.uid && login.token && login.token!==p.token);
      p.cleanupToken = login.token;
      check((await post('logout',{},p.token)).ok);
      check(await deadline(p.closed)===4003);
      await post('rescue',{action:'profile'},p.token,401);
    }
  } catch (error) {
    console.error('Anruftest fehlgeschlagen bei „'+phase+'“'+(error.status ? ' (HTTP '+error.status+')' : '')+'.');
    process.exitCode = 1;
  } finally {
    let unresolved = 0;
    for (const p of people) {
      try { await cleanup(p); } catch { unresolved++; }
    }
    if (unresolved) {
      console.error('Kontolöschung für '+unresolved+' temporäre Konten konnte nicht bestätigt werden.');
      process.exitCode = 1;
    }
  }
  if (!process.exitCode) console.log('Audioannahme, Video, beidseitige Pakete, Abmeldung und Löschung beider Konten geprüft.');
}

async function main() {
  const target = process.env.RESCUE27_SMOKE_URL;
  if (target) {
    const url = new URL(target);
    const loopback = url.protocol==='http:' && ['localhost','127.0.0.1','[::1]'].includes(url.hostname);
    check((loopback || url.origin==='https://rescue.dorfspy.de') && !url.username && !url.password &&
      url.pathname==='/' && !url.search && !url.hash);
    return run(url.origin);
  }
  const {createServer} = require('./server');
  const dataDir = mkdtempSync(join(tmpdir(),'rescue27-call-smoke-'));
  let server;
  try {
    server = createServer({dataDir}).listen(0,'127.0.0.1');
    await once(server,'listening');
    await run('http://127.0.0.1:'+server.address().port);
  } finally {
    if (server) await new Promise(resolve=>server.close(resolve));
    rmSync(dataDir,{recursive:true,force:true});
  }
}
main().catch(()=>{
  console.error('Lokaler Server oder RESCUE27_SMOKE_URL konnte nicht verwendet werden.');
  process.exitCode = 1;
});
