'use strict';

const {randomBytes} = require('node:crypto');
const {WebSocketServer,WebSocket} = require('ws');

const FRAME = 34 * 1024, WINDOW = 350 * 1024;
const UID = /^[a-z0-9]{32}$/;
function publicKey(value) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(value)) return false;
  const bytes = Buffer.from(value,'base64url');
  return bytes.some(x=>x !== 0) && bytes.toString('base64url') === value;
}
const exact = (message,...keys) => Object.keys(message).length === keys.length + 1 &&
  keys.every(key=>Object.hasOwn(message,key));

// Single-process relay. No user directories, signalling history, media files,
// diagnostics containing identities, or queues for offline devices.
function installCalls(server,{sessionOf,rescue}) {
  const wss = new WebSocketServer({
    noServer:true,clientTracking:false,perMessageDeflate:false,closeTimeout:1500,
    maxPayload:FRAME,maxBufferedChunks:128,maxFragments:64,maxPendingAutoPongs:8
  });
  const online = new Map(), limits = new Map();
  let stopped = false;

  function allow(uid,kind,cap) {
    const now = Date.now();
    let budget = limits.get(uid);
    if (!budget || budget.until <= now) {
      if (!budget && limits.size >= 4096) return false;
      budget = {until:now+60000,connect:0,dial:0};
      limits.set(uid,budget);
    }
    return ++budget[kind] <= cap;
  }
  const active = p=>p && online.get(p.uid) === p && p.ws.readyState === WebSocket.OPEN;
  const paired = call=>call.from.call === call && call.to.call === call;
  function send(p,value) {
    if (!active(p)) return;
    if (p.ws.bufferedAmount > 512*1024) return drop(p,1013);
    const binary = Buffer.isBuffer(value);
    p.ws.send(binary ? value : JSON.stringify(value),{binary,compress:false},error=>{
      if (error) drop(p,1011);
    });
  }
  const reject = (p,reason)=>send(p,{type:'error',reason});
  function end(call,reason) {
    if (!paired(call)) return;
    clearTimeout(call.ring);
    clearTimeout(call.guard);
    call.from.call = call.to.call = null;
    call.key = null;
    for (const p of [call.from,call.to]) send(p,{type:'ended',id:call.id,reason});
  }
  function drop(p,code) {
    if (online.get(p.uid) !== p) return;
    online.delete(p.uid);
    p.pending = null;
    p.request = null;
    if (p.call) end(p.call,code===4003 ? 'revoked' : 'disconnected');
    if (code && p.ws.readyState === WebSocket.OPEN) p.ws.close(code);
  }

  function authenticated(p) {
    if (!active(p)) return false;
    let current;
    try { current = sessionOf(p.request); } catch { /* fail closed */ }
    if (current?.id === p.sid && current.uid === p.uid) return true;
    drop(p,4003);
    return false;
  }
  async function friend(p,uid) {
    const result = await rescue({data:{action:'friends'},
      auth:{uid:p.uid,token:{auth_time:Math.floor(p.issued/1000)}}});
    return result.friends.find(person=>(person.uid ?? person.id) === uid);
  }
  async function permitted(from,to) {
    if (!authenticated(from) || !authenticated(to)) return false;
    try {
      // 'friends' contains only confirmed, direct and mutually unblocked contacts.
      const target = await friend(from,to.uid);
      if (!target || !active(from) || !active(to)) return false;
      const caller = await friend(to,from.uid);
      if (!caller || !authenticated(from) || !authenticated(to)) return false;
      return {from:caller.name,to:target.name};
    } catch { return false; }
  }

  function watch(call) {
    call.checked = Date.now();
    call.guard = setTimeout(async ()=>{
      if (!paired(call)) return;
      const granted = await permitted(call.from,call.to);
      if (!paired(call)) return;
      if (!granted) return end(call,'revoked');
      watch(call);
    },2000);
    call.guard.unref();
  }

  async function dial(p,msg) {
    if (p.pending || p.call) return reject(p,'busy');
    if (!allow(p.uid,'dial',12)) return reject(p,'rate-limit');
    const to = online.get(msg.uid);
    if (!to || to === p) return reject(p,'unavailable');
    const attempt = {uid:to.uid};
    p.pending = attempt;
    const names = await permitted(p,to);
    if (p.pending !== attempt) return;
    p.pending = null;
    if (!names || !active(to) || !active(p)) return reject(p,'unavailable');
    if (p.call || to.call || to.pending) return reject(p,'busy');
    const id = randomBytes(16).toString('base64url');
    const call = {from:p,to,id,key:msg.key,video:msg.video,state:'ringing',until:Date.now()+30000};
    p.call = to.call = call;
    call.ring = setTimeout(()=>end(call,'timeout'),30000);
    call.ring.unref();
    watch(call);
    send(p,{type:'ringing',id,uid:to.uid,name:names.to});
    if (paired(call)) send(to,{type:'incoming',id,uid:p.uid,name:names.from,key:msg.key,video:msg.video});
  }
  async function accept(call,msg) {
    call.state = 'accepting';
    const ok = await permitted(call.from,call.to);
    if (!paired(call)) return;
    if (Date.now() >= call.until) return end(call,'timeout');
    if (!ok) return end(call,'revoked');
    clearTimeout(call.ring);
    call.checked = Date.now();
    call.state = 'connected';
    const base = {type:'connected',id:call.id,video:call.video && msg.video};
    send(call.from,{...base,uid:call.to.uid,key:msg.key});
    if (paired(call)) send(call.to,{...base,uid:call.from.uid,key:call.key});
    call.key = null;
  }

  function signal(p,msg) {
    if (!authenticated(p)) return;
    const invalid = ()=>reject(p,'invalid');
    if (!msg || typeof msg !== 'object' || Array.isArray(msg)) return invalid();
    if (msg.type === 'call') {
      if (!exact(msg,'uid','key','video') || typeof msg.uid !== 'string' || !UID.test(msg.uid) ||
          !publicKey(msg.key) || typeof msg.video !== 'boolean') return invalid();
      return dial(p,msg);
    }
    const call = p.call;
    if (msg.type === 'cancel' && exact(msg)) {
      if (p.pending) { p.pending = null; return reject(p,'cancelled'); }
      if (call?.from === p) return end(call,'hangup');
      return invalid();
    }
    if (!call || call.id !== msg.id) return invalid();
    if (msg.type === 'hangup' && exact(msg,'id')) return end(call,'hangup');
    if (p !== call.to || call.state !== 'ringing') return invalid();
    if (msg.type === 'decline' && exact(msg,'id')) return end(call,'declined');
    if (msg.type === 'accept' && exact(msg,'id','key','video') && publicKey(msg.key) &&
        typeof msg.video === 'boolean') return accept(call,msg);
    return invalid();
  }

  function receive(p,bytes,binary) {
    if (!active(p)) return;
    const now = Date.now();
    if (now >= p.reset) {
      p.reset = now+1000;
      p.frames = p.bytes = p.signals = 0;
    }
    if (binary) {
      if (++p.frames > 100 || (p.bytes += bytes.length) > WINDOW) return drop(p,1008);
      const call = p.call;
      if (!call || call.state !== 'connected' || bytes.length < 16) return;
      // Do not queue late media, and stop forwarding if the next permissions
      // check stalls. Clients authenticate the opaque payload and its sequence.
      if (now-call.checked > 3000) return;
      const peer = call.from === p ? call.to : call.from;
      if (peer.ws.bufferedAmount > 128*1024) return;
      if (now >= call.nextSessionCheck || !call.nextSessionCheck) {
        if (!authenticated(p) || !authenticated(peer)) return;
        call.nextSessionCheck = now+500;
      }
      send(peer,bytes);
      return;
    }
    if (++p.signals > 16 || bytes.length > 512) return drop(p,1008);
    let msg;
    try { msg = JSON.parse(bytes.toString('utf8')); }
    catch { return reject(p,'invalid'); }
    const result = signal(p,msg);
    if (result) result.catch(()=>drop(p,1011));
  }

  function connected(ws,session,authorization) {
    const {uid,id:sid,issued} = session;
    const old = online.get(uid);
    if (old) drop(old,4001);
    const p = {uid,sid,issued,ws,request:{headers:{authorization}},nextCheck:0,
      reset:0,pingAt:Date.now()+20000,alive:true};
    online.set(uid,p);
    ws.on('error',()=>drop(p,1011));
    ws.on('close',()=>drop(p));
    ws.on('pong',()=>{p.alive=true;});
    ws.on('message',(data,binary)=>receive(p,data,binary));
    send(p,{type:'ready'});
  }
  function upgrade(req,socket,head) {
    const refuse = status=>{
      socket.end('HTTP/1.1 '+status+'\r\nConnection: close\r\nContent-Length: 0\r\nCache-Control: no-store\r\n\r\n');
    };
    socket.on('error',()=>socket.destroy());
    if (stopped || req.method !== 'GET' || req.url !== '/api/calls') return refuse('404 Not Found');
    const h = req.headers;
    if (h['x-rescue-client'] !== 'app' || h.cookie != null || h.origin != null ||
        h['sec-websocket-protocol'] != null) return refuse('403 Forbidden');
    if (!/^Bearer [a-zA-Z0-9_-]{43}$/.test(h.authorization || '') ||
        req.headersDistinct.authorization?.length !== 1) return refuse('401 Unauthorized');
    let session;
    try { session = sessionOf(req); } catch { return refuse('503 Service Unavailable'); }
    if (!session?.id || !UID.test(session.uid) || !Number.isFinite(session.issued) ||
        (h['x-rescue-user'] != null && h['x-rescue-user'] !== session.uid)) return refuse('401 Unauthorized');
    if ((!online.has(session.uid) && online.size >= 512) || !allow(session.uid,'connect',20))
      return refuse('429 Too Many Requests');
    wss.handleUpgrade(req,socket,head,ws=>connected(ws,session,h.authorization));
  }
  const timer = setInterval(()=>{
    const now = Date.now();
    for (const [uid,budget] of limits) if (budget.until <= now) limits.delete(uid);
    for (const p of online.values()) {
      if (now >= p.nextCheck) {
        p.nextCheck = now+5000;
        if (!authenticated(p)) continue;
      }
      if (now >= p.pingAt && active(p)) {
        if (!p.alive) { p.ws.terminate(); drop(p); continue; }
        p.alive = false;
        p.pingAt = now+20000;
        p.ws.ping();
      }
    }
  },1000);
  timer.unref();

  function disconnect(uid,peer) {
    for (const [a,b] of [[uid,peer],[peer,uid]]) {
      const p = online.get(a);
      if (!p) continue;
      if (p.pending && p.pending.uid === b) { p.pending = null; reject(p,'unavailable'); }
      if (p.call && p.call.to.uid === b) end(p.call,'revoked');
    }
  }
  function invalidate(sid) {
    for (const p of online.values()) if (p.sid === sid) drop(p,4003);
  }
  function invalidateUser(uid) {
    const p = online.get(uid);
    if (p) drop(p,4003);
  }
  function close() {
    if (stopped) return;
    stopped = true;
    clearInterval(timer);
    server.off('upgrade',upgrade);
    for (const p of online.values()) drop(p,1001);
    limits.clear();
    wss.close();
  }
  server.on('upgrade',upgrade);
  server.once('close',close);
  return {close,disconnect,invalidate,invalidateUser};
}
module.exports = {installCalls};
