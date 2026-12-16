'use strict';

// Default: a disposable loopback server and two temporary SQLite files.
// Existing server: explicitly set RESCUE27_SMOKE_URL to its origin.
const {randomBytes,randomUUID} = require('node:crypto');
const {mkdtempSync,rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {once} = require('node:events');

function check(ok) { if (!ok) throw new Error('Unexpected response'); }

async function run(origin) {
  let phase = 'Erreichbarkeit';
  const people = [];
  const post = async (endpoint,body,token,expected=200)=>{
    const headers = {'Content-Type':'application/json','X-Rescue-Client':'app'};
    if (token) headers.Authorization = 'Bearer '+token;
    const response = await fetch(origin+'/api/'+endpoint,{
      method:'POST',headers,body:JSON.stringify(body),redirect:'error',signal:AbortSignal.timeout(30000)
    });
    const data = await response.json();
    if (response.status !== expected) throw Object.assign(new Error('HTTP'),{status:response.status});
    return data;
  };
  async function register(name) {
    const username = 'smoke-'+randomBytes(12).toString('hex');
    const password = randomBytes(32).toString('base64url');
    const person = {username,password};
    people.push(person);
    const {user,token} = await post('register',{username,password,name});
    person.token = token;
    check(typeof token === 'string' && token.length === 43 && user?.username === username && user.uid);
    person.uid = user.uid;
    person.api = (action,body={},expected)=>post('rescue',{action,...body},token,expected);
    return person;
  }
  async function cleanup(person) {
    const {username,password} = person;
    let token = person.token;
    // A lost registration response can still mean the account was created.
    if (!token) {
      try { token = (await post('login',{username,password})).token; }
      catch (error) { if (error.status === 401) return; throw error; }
    }
    check((await post('delete',{password},token)).ok);
    await post('rescue',{action:'profile'},token,401);
  }
  try {
    check((await post('rescue',{action:'ping'})).ok);
    phase = 'Registrierung';
    const a = await register('Verleihprobe'), b = await register('Ausleihprobe');
    check(a.uid !== b.uid);
    phase = 'Einladung und Freundschaft';
    const {code} = await a.api('invite');
    check((await b.api('preview',{code})).uid === a.uid);
    await b.api('accept',{code});
    check((await a.api('friends')).friends.some(p=>p.uid===b.uid));
    phase = 'Gerät und Eigentumsrechte';
    const {id,version} = await a.api('save',{name:'Wasserwaage',share:1,opId:randomUUID()});
    check(id && (await b.api('search',{query:'Wasserwaage'})).items.some(d=>d.id===id));
    await b.api('remove',{id},403);
    phase = 'Anfrage und Freigabe';
    await b.api('request',{id,version,opId:randomUUID()});
    check((await a.api('loans')).requests.some(r=>r.id===id && r.uid===b.uid));
    await a.api('approve',{id,version,uid:b.uid,opId:randomUUID()});
    const held = (await b.api('loans')).items.find(d=>d.id===id);
    check(held?.borrowerId === b.uid && held.loaned);
    phase = 'Rückgabe';
    await a.api('return',{id,version:held.version,opId:randomUUID()});
    check((await b.api('loans')).items.length===0 && !(await a.api('detail',{id})).loaned);
  } catch (error) {
    console.error('Test fehlgeschlagen bei „'+phase+'“'+(error.status ? ' (HTTP '+error.status+')' : '')+'.');
    process.exitCode = 1;
  } finally {
    const removed = await Promise.allSettled(people.map(cleanup));
    const failed = removed.filter(r=>r.status==='rejected').length;
    if (failed) {
      console.error('Löschung für '+failed+' temporäre Konten konnte nicht bestätigt werden.');
      process.exitCode = 1;
    }
  }
  if (!process.exitCode) console.log('Ausleihe, Rechte, Rückgabe und Löschung beider Konten erfolgreich geprüft.');
}

async function main() {
  const target = process.env.RESCUE27_SMOKE_URL;
  if (target) {
    const url = new URL(target);
    const local = url.protocol === 'http:' && ['localhost','127.0.0.1','[::1]'].includes(url.hostname);
    check((local || url.origin === 'https://rescue.dorfspy.de') && !url.username && !url.password &&
      url.pathname === '/' && !url.search && !url.hash);
    return run(url.origin);
  }
  const {createServer} = require('./server');
  const dataDir = mkdtempSync(join(tmpdir(),'rescue27-smoke-'));
  let server;
  try {
    server = createServer({dataDir});
    server.listen(0,'127.0.0.1');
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
