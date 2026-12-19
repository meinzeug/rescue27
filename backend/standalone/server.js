'use strict';
// A single local process owns both SQLite connections. The service is only
// reachable through the TLS reverse proxy, never on a public interface.
process.env.RESCUE27_SELFHOST = '1';
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const {randomBytes, createHash, timingSafeEqual, scrypt} = require('node:crypto');
const {promisify} = require('node:util');
const {DatabaseSync} = require('node:sqlite');
const {checkPantry} = require('./stock');
const {installCalls} = require('./calls');
const {createGoogleVerifier} = require('./google');
const derive = promisify(scrypt);
const hash = text => createHash('sha256').update(text).digest('hex');
const cookieName = '__Host-rescue27';
const sessionTime = 90 * 86400;
const origin = 'https://rescue.dorfspy.de';
const errors = {
  'invalid-argument':400,unauthenticated:401,'permission-denied':403,'not-found':404,
  'already-exists':409,aborted:409,'failed-precondition':412,'resource-exhausted':429,
  'deadline-exceeded':504,unavailable:503,'out-of-range':400,unimplemented:501
};
function ensure(ok,code='invalid-argument',message='Bitte prüfe deine Eingaben.') {
  if (!ok) throw Object.assign(new Error(message), {code});
}
const usernameOf = body => typeof body.username === 'string' ? body.username.toLowerCase().trim() : '';
function reply(res, status, value) {
  res.writeHead(status, {'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});
  res.end(JSON.stringify(value));
}
async function bodyOf(req) {
  ensure(/^application\/json(?:\s*;|$)/i.test(req.headers['content-type']||''));
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    ensure(size <= 3200000,'invalid-argument','Anfrage zu groß.');
    chunks.push(chunk);
  }
  let body;
  try {body=JSON.parse(Buffer.concat(chunks).toString('utf8'));} catch {ensure(false);}
  ensure(body && typeof body==='object' && !Array.isArray(body));
  return body;
}

function openDb(file) {
  const db=new DatabaseSync(file);
  db.exec('PRAGMA foreign_keys=ON; PRAGMA journal_mode=WAL; PRAGMA busy_timeout=5000; PRAGMA synchronous=FULL; PRAGMA secure_delete=ON;');
  return db;
}

function createServer({dataDir, serviceFactory, webRoot=path.resolve(__dirname,'../dashboard'), energySources=[],
  downloadDir=path.resolve(__dirname,'../../download'), googleClientId=null, googleAndroidClientId, googleVerify}){
  const verifyGoogle=googleClientId && (googleVerify || createGoogleVerifier({
    clientId:googleClientId,androidClientId:googleAndroidClientId
  }));
  const challenges=new Map();
  fs.mkdirSync(dataDir,{recursive:true, mode:0o700});
  const accounts=openDb(path.join(dataDir,'accounts.sqlite'));
  const energy=require('./energy').createEnergy(accounts, energySources);
  const db=openDb(path.join(dataDir,'village.sqlite'));
  accounts.exec(`
    CREATE TABLE IF NOT EXISTS users (
      uid TEXT PRIMARY KEY, username TEXT UNIQUE NOT NULL, name TEXT NOT NULL, salt TEXT NOT NULL, verifier BLOB NOT NULL
    );
    CREATE TABLE IF NOT EXISTS google_accounts (
      subject_hash TEXT PRIMARY KEY, uid TEXT UNIQUE NOT NULL REFERENCES users(uid) ON DELETE CASCADE
    );
    CREATE TABLE IF NOT EXISTS sessions (
      id TEXT PRIMARY KEY, uid TEXT NOT NULL REFERENCES users(uid) ON DELETE CASCADE,
      issued INTEGER NOT NULL, expires INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS by_uid ON sessions(uid,expires);
    CREATE TABLE IF NOT EXISTS pantries (
      uid TEXT PRIMARY KEY REFERENCES users(uid) ON DELETE CASCADE,
      version INTEGER NOT NULL, state TEXT NOT NULL, updated INTEGER NOT NULL,
      operation TEXT NOT NULL, digest TEXT NOT NULL
    );`);
  const family=require('./family').createFamily(accounts);
  const query = sql=>accounts.prepare(sql);
  const auth = {
    async getUser(uid){
      const user=query('SELECT uid,name AS displayName FROM users WHERE uid=?').get(uid);
      if(!user)throw Object.assign(new Error('Unbekanntes Konto.'),{code:'auth/user-not-found'});
      return {...user,disabled:false};
    },
    async deleteUser(uid){query('DELETE FROM users WHERE uid=?').run(uid);calls?.invalidateUser(uid);}
  };
  let calls;
  const make=serviceFactory || require('../functions/selfhost').createService;
  const rescue=make({db,auth,dataDir});
  function spaceAvailable(){
    const disk=fs.statfsSync(dataDir);
    ensure(disk.bavail*disk.bsize>2*1024**3,'unavailable','Speicherplatz knapp. Bitte später erneut versuchen.');
  }
  const maintain=()=>rescue.maintenance?.().catch(()=>console.error('Maintenance failed'));
  maintain();
  const maintenance=setInterval(maintain,15*60000);
  maintenance.unref();
  const counters=new Map();
  function limit(key,count,ms=60000) {
    const now=Date.now();
    const seen=counters.get(key);
    if(!seen || now>=seen.until) {
      ensure(counters.size<30000,'resource-exhausted','Bitte warte einen Moment.');
      counters.set(key,{n:1,until:now+ms});
    }else{
      ensure(++seen.n<=count,'resource-exhausted','Zu viele Anfragen. Bitte versuche es später erneut.');
    }
  }
  const clean=setInterval(()=>{
    for(const [key,v] of counters)if(v.until<=Date.now())counters.delete(key);
    for(const [key,v] of challenges)if(v.until<=Date.now())challenges.delete(key);
    query('DELETE FROM sessions WHERE expires<=?').run(Date.now());
  },60000);
  clean.unref();
  let hashes=0;
  async function passwordHash(password,salt){
    ensure(typeof password==='string' && password.length>=12 && password.length<=128,
      'invalid-argument','Das Passwort braucht 12 bis 128 Zeichen.');
    ensure(hashes<3,'resource-exhausted','Anmeldungen ausgelastet. Bitte erneut versuchen.');
    hashes++;
    try{return await derive(password,salt,32,{N:65536,r:8,p:2,maxmem:96*1024*1024});}
    finally{hashes--;}
  }
  const publicUser=user=>({uid:user.uid,username:user.username,name:user.name,authProvider:user.google?'google':'password'});
  const sessionHeader=(token,seconds)=>cookieName+'='+token+'; HttpOnly; Secure; SameSite=Strict; Path=/; Max-Age='+seconds;
  function sessionOf(req) {
    const bearer=/^Bearer ([a-zA-Z0-9_-]{43})$/.exec(req.headers.authorization||'');
    const cookie=(req.headers.cookie||'').split(';').map(s=>s.trim()).find(s=>s.startsWith(cookieName+'='));
    const token=bearer?.[1] || cookie?.slice(cookieName.length+1);
    if(!token || token.length!==43) return null;
    return query(`SELECT s.id,s.issued,u.uid,u.username,u.name,g.uid IS NOT NULL AS google
      FROM sessions s JOIN users u ON s.uid=u.uid LEFT JOIN google_accounts g ON g.uid=u.uid
      WHERE s.id=? AND s.expires>?`).get(hash(token),Date.now());
  }
  // Only the issuing browser may redeem a web challenge. In the native app the
  // nonce is carried by Credential Manager. Deletion also requires the exact
  // live session which requested the operation, on both platforms.
  const bindingName='__Host-rescue27-google=';
  const bindingOf=req=>(req.headers.cookie||'').split(';').map(c=>c.trim())
      .find(c=>c.startsWith(bindingName))?.slice(bindingName.length);
  function challenge(req,res,client,body,ip){
    ensure(verifyGoogle,'unavailable','Google-Anmeldung ist nicht eingerichtet.');
    limit('challenge:'+ip,48,300000);
    ensure(challenges.size<12000,'resource-exhausted','Bitte warte einen Moment.');
    const deleting=body.purpose==='delete';
    ensure(deleting || body.purpose===undefined);
    const session=deleting && sessionOf(req);
    if(deleting)ensure(session?.google,'unauthenticated','Bitte erneut mit Google anmelden.');
    const nonce=randomBytes(32).toString('base64url');
    let binding=null;
    if(client==='web'){
      const current=bindingOf(req);
      binding=current && /^[\w-]{43}$/.test(current)?current:randomBytes(32).toString('base64url');
      res.setHeader('Set-Cookie',bindingName+binding+'; HttpOnly; Secure; SameSite=Strict; Path=/; Max-Age=300');
    }
    challenges.set(hash(nonce),{client,binding,sessionId:session?.id,until:Date.now()+300000});
    return {nonce};
  }
  async function googleIdentity(req,body,client,sessionId){
    ensure(verifyGoogle,'unavailable','Google-Anmeldung ist nicht eingerichtet.');
    const message='Google-Anmeldung ungültig oder abgelaufen. Bitte erneut versuchen.';
    ensure(typeof body.nonce==='string' && /^[\w-]{43}$/.test(body.nonce),'unauthenticated',message);
    const key=hash(body.nonce), entry=challenges.get(key);
    ensure(entry && entry.client===client && entry.until>Date.now() && entry.sessionId===sessionId &&
      (client!=='web'||bindingOf(req)===entry.binding),'unauthenticated',message);
    challenges.delete(key); // consume before any asynchronous work
    let identity;
    try {identity=await verifyGoogle(body.credential,body.nonce);}catch {ensure(false,'unauthenticated',message);}
    ensure(identity?.sub && typeof identity.sub==='string' && entry.until>Date.now(),'unauthenticated',message);
    return hash('google:'+identity.sub);
  }
  async function googleAccess(req,body,ip,client,res){
    limit('auth:'+ip,18,300000);
    const subject=await googleIdentity(req,body,client);
    let account=query(`SELECT u.uid,u.username,u.name,1 AS google FROM google_accounts g
      JOIN users u ON u.uid=g.uid WHERE g.subject_hash=?`).get(subject);
    const create=!account;
    if(create){
      limit('register:'+ip,8,3600000);
      spaceAvailable();
      const uid=randomBytes(16).toString('hex');
      account={uid,username:'r27-'+uid.slice(0,20),name:'Mitglied '+uid.slice(0,6),google:true};
      accounts.exec('BEGIN IMMEDIATE');
      try{
        // Keep the existing users schema. Password logins explicitly exclude
        // these accounts. No email, profile, ID token or Google password saved.
        query('INSERT INTO users VALUES (?,?,?,?,?)').run(uid,account.username,account.name,randomBytes(16).toString('hex'),randomBytes(32));
        query('INSERT INTO google_accounts VALUES (?,?)').run(subject,uid);
        accounts.exec('COMMIT');
      }catch(error){accounts.exec('ROLLBACK');throw error;}
    }
    return issueSession(account,create,client,res);
  }
  async function access(body,create,ip,client,res){
    limit('auth:'+ip,18,300000);
    const username=usernameOf(body);
    ensure(/^[a-z0-9][a-z0-9._-]{2,39}$/.test(username),'invalid-argument','Nutzername mit 3 bis 40 Zeichen erforderlich.');
    limit('login:'+ip+':'+username,8,300000);
    let account;
    if(create){
      spaceAvailable();
      limit('register:'+ip,8,3600000);
      ensure(typeof body.name==='string' && body.name.trim().length>0 && body.name.trim().length<=50 && !/[\x00-\x1f<>]/.test(body.name));
      const salt=randomBytes(16).toString('hex');
      const verifier=await passwordHash(body.password,salt);
      const uid=randomBytes(16).toString('hex');
      account={uid,username,name:body.name.trim()};
      const added=query('INSERT OR IGNORE INTO users VALUES (?,?,?,?,?)').run(uid,username,account.name,salt,verifier);
      ensure(added.changes===1,'already-exists','Dieser Nutzername ist bereits belegt.');
    }else{
      account=query('SELECT * FROM users WHERE username=? AND NOT EXISTS (SELECT 1 FROM google_accounts WHERE uid=users.uid)').get(username);
      const candidate=await passwordHash(body.password,account?.salt||randomBytes(16).toString('hex'));
      ensure(account && timingSafeEqual(account.verifier,candidate),'unauthenticated','Nutzername oder Passwort stimmt nicht.');
    }
    return issueSession(account,create,client,res);
  }
  async function issueSession(account,create,client,res){
    const uid=account.uid;
    const now=Date.now();
    const token=randomBytes(32).toString('base64url');
    try{
      const info=await rescue({data:{action:'profile'},auth:{uid,token:{auth_time:Math.floor(now/1000)}}});
      account.name=info.name || account.name;
    } catch(e) {if(create)await auth.deleteUser(uid);throw e;}
    query('DELETE FROM sessions WHERE uid=? AND id NOT IN (SELECT id FROM sessions WHERE uid=? AND expires>? ORDER BY issued DESC LIMIT 11)').run(uid,uid,now);
    query('INSERT INTO sessions VALUES (?,?,?,?)').run(hash(token),uid,now,now+sessionTime*1000);
    if(client==='web')res.setHeader('Set-Cookie',sessionHeader(token,sessionTime));
    return {user:publicUser(account),...(client==='app'?{token}:{})};
  }

  function pantry(uid,body){
    // No await between read, compare and write. A single worker owns this DB.
    const current=query('SELECT * FROM pantries WHERE uid=?').get(uid);
    const version=current?.version||0;
    const snapshot=()=>({version,state:current?JSON.parse(current.state):null,updatedAt:current?.updated||0});
    if(body.action==='pantryGet')return snapshot();
    const op=body.operationId;
    ensure(typeof op==='string' && /^[a-zA-Z0-9_-]{16,96}$/.test(op) && Number.isSafeInteger(body.baseVersion) && body.baseVersion>=0);
    checkPantry(body.state,ensure);
    const raw=JSON.stringify(body.state);
    ensure(Buffer.byteLength(raw)<=1024*1024,'invalid-argument','Der Vorrat ist zu groß.');
    const digest=hash(raw);
    if(current && current.operation===op){
      ensure(current.digest===digest,'aborted','Vorgangsnummer wurde bereits verwendet.');
      return snapshot();
    }
    ensure(body.baseVersion===version,'aborted','Der Vorrat hat sich auf einem anderen Gerät geändert.');
    const updated=Date.now();
    query(`INSERT INTO pantries VALUES (?,?,?,?,?,?) ON CONFLICT(uid) DO UPDATE SET
          version=excluded.version,state=excluded.state,updated=excluded.updated,operation=excluded.operation,digest=excluded.digest`)
        .run(uid,version+1,raw,updated,op,digest);
    return {version:version+1,state:body.state,updatedAt:updated};
  }

  const types={'.html':'text/html; charset=utf-8','.css':'text/css; charset=utf-8','.js':'text/javascript; charset=utf-8','.webp':'image/webp','.svg':'image/svg+xml','.png':'image/png','.woff2':'font/woff2','.ico':'image/x-icon'};
  const handbookAssets=new Set(['wohnung','haus','wildnis','vorsorge','touren','kueche']
    .map(name=>'/handbook/'+name+'.json'));
  const handbookArtwork=new Set([1,2,3,4,5,6].map(sheet=>'/fieldart/tafel'+sheet+'.webp'));
  function serveStatic(req,res,url){
    let filename, handbook=handbookAssets.has(url);
    if(handbook || handbookArtwork.has(url) || url==='/pantry/model.js'||url==='/pantry/supplies.js'||url==='/pantry/bbk-data.js'){
      filename=path.resolve(__dirname,'../../mobile/assets'+url);
    }else{
      if(url==='/')url='/index.html';
      ensure(/^\/(?:[A-Za-z0-9_-]+\/)*[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test(url),'not-found','Nicht gefunden.');
      filename=path.join(webRoot,url);
    }
    const mime=handbook?'application/json; charset=utf-8':types[path.extname(filename)];
    ensure(mime && fs.existsSync(filename) && fs.lstatSync(filename).isFile(),'not-found','Nicht gefunden.');
    res.writeHead(200,{'Content-Type':mime,'Cache-Control':'no-cache'});
    if(req.method==='HEAD')res.end();else fs.createReadStream(filename).on('error',()=>res.destroy()).pipe(res);
  }

  async function handle(req,res){
    const gis=verifyGoogle?' https://accounts.google.com/gsi/':'';
    res.setHeader('Content-Security-Policy',`default-src 'self'; base-uri 'none'; script-src 'self'${gis && gis+'client'}; style-src 'self'${gis && gis+'style'}; img-src 'self' blob: data:; connect-src 'self'${gis}; frame-src 'self'${gis}; object-src 'none'; frame-ancestors 'none'; form-action 'self'`);
    res.setHeader('Cross-Origin-Opener-Policy','same-origin-allow-popups');
    res.setHeader('X-Content-Type-Options','nosniff');
    res.setHeader('Referrer-Policy','strict-origin-when-cross-origin');
    res.setHeader('Permissions-Policy','geolocation=(), microphone=(), camera=()');
    const ip = req.headers['x-real-ip'] || req.socket.remoteAddress;
    const url=req.url.split('?')[0];
    if(url.startsWith('/download/'))return require('./download').serveDownload(req,res,url,downloadDir);
    if(!url.startsWith('/api/')){
      ensure(['GET','HEAD'].includes(req.method),'not-found','Nicht gefunden.');
      return serveStatic(req,res,url);
    }
    limit('api:'+ip,600);
    if(req.method==='GET' && url==='/api/auth/google/config')return reply(res,200,{clientId:googleClientId});
    if(req.method==='GET' && url==='/api/energy') return reply(res,200,energy.snapshot());
    if(req.method==='GET' && url==='/api/health') {
      accounts.prepare('SELECT 1').get();db.prepare('SELECT 1').get();
      return reply(res,200,{ok:true,service:'rescue27'});
    }
    if(req.method==='GET' && url==='/api/session'){
      const session=sessionOf(req);
      ensure(session,'unauthenticated','Bitte anmelden.');
      return reply(res,200,{user:publicUser(session)});
    }
    ensure(req.method==='POST','not-found','Nicht gefunden.');
    const client=req.headers['x-rescue-client'];
    ensure(client==='app'||client==='web','permission-denied','Ungültiger Client.');
    if(client==='web' || req.headers.origin) ensure(req.headers.origin===origin,'permission-denied','Ungültige Herkunft.');
    if(client==='app')ensure(!req.headers.cookie,'permission-denied','Keine Cookies für App-Anfragen.');
    const body=await bodyOf(req);
    if(url==='/api/auth/google/challenge')return reply(res,200,challenge(req,res,client,body,ip));
    if(url==='/api/auth/google')return reply(res,200,await googleAccess(req,body,ip,client,res));
    if(url==='/api/rescue' && body.action==='ping')return reply(res,200,{ok:true,service:'rescue27'});
    if(url==='/api/login'||url==='/api/register')return reply(res,200,await access(body,url==='/api/register',ip,client,res));
    if(url==='/api/product' && client==='app'){
      limit('productsIP:'+ip,30);
      return reply(res,200,await require('./products').lookupProduct(body.barcode));
    }
    const s=sessionOf(req);
    ensure(s && (!req.headers['x-rescue-user'] || s.uid===req.headers['x-rescue-user']),
      'unauthenticated','Bitte erneut anmelden.');
    if(url==='/api/energy/refresh'){
      ensure(client==='web','permission-denied','Nur im Dashboard verfügbar.');
      ensure(Object.keys(body).length===0);
      limit('energyRefresh:'+s.uid,3);
      limit('energyRefreshIP:'+ip,15);
      return reply(res,200,await energy.manualRefresh());
    }
    if(url==='/api/logout'){
      query('DELETE FROM sessions WHERE id=?').run(s.id);
      calls.invalidate(s.id);
      if(client==='web')res.setHeader('Set-Cookie',sessionHeader('',0));
      return reply(res,200,{ok:true});
    }
    const uid=s.uid;
    if(url==='/api/delete'){
      limit('delete:'+uid,5,300000);
      if(s.google){
        const subject=await googleIdentity(req,body,client,s.id);
        ensure(query('SELECT 1 FROM google_accounts WHERE subject_hash=? AND uid=?').get(subject,uid),
          'permission-denied','Bitte dasselbe Google-Konto verwenden.');
      }else{
        const user=query('SELECT salt,verifier FROM users WHERE uid=?').get(uid);
        const digest=await passwordHash(body.password,user.salt);
        ensure(timingSafeEqual(user.verifier,digest),'permission-denied','Passwort stimmt nicht.');
      }
      ensure(sessionOf(req)?.uid===uid,'unauthenticated','Bitte erneut anmelden.');
      await rescue({data:{action:'deleteAccount'},auth:{uid,token:{auth_time:Math.floor(Date.now()/1000)}}});
      if(client==='web')res.setHeader('Set-Cookie',sessionHeader('',0));
      return reply(res,200,{ok:true});
    }
    ensure(url==='/api/rescue','not-found','Nicht gefunden.');
    ensure(typeof body.action==='string' && body.action!=='deleteAccount','permission-denied','Aktion gesperrt.');
    if(body.action==='profile' && 'name' in body)ensure(typeof body.name==='string' && body.name.trim().length<=50 && !/[\x00-\x1f<>]/.test(body.name));
    if(!['pantryGet','profile','friends','loans','search','detail','scan','photo','teamGet','mailPull','bridgePull','remove','productLookup','familyGet','familyShare','familyLeave','familyDelete','familyRemove','familyRevoke'].includes(body.action))spaceAvailable();
    if(body.action.startsWith('family')){
      if(['familyInvite','familyJoin','familyPreview'].includes(body.action)){
        limit('familyCode:'+uid,20,300000);
        limit('familyIP:'+ip,60,300000);
      }
      if(body.action==='familyCreate')limit('newFamily:'+uid,16,3600000);
      return reply(res,200,family(uid,body));
    }
    if(body.action==='productLookup'){
      limit('products:'+uid,30);
      limit('productsIP:'+ip,80);
      return reply(res,200,await require('./products').lookupProduct(body.barcode));
    }
    if(body.action==='pantryGet'||body.action==='pantryPut')return reply(res,200,pantry(uid,body));
    if(body.action==='save' && body.photo)limit('photo:'+uid,25,3600000);
    const result=await rescue({data:body,auth:{uid,token:{auth_time:Math.floor(s.issued/1000)}}});
    if(body.action==='block'||body.action==='removeFriend')calls.disconnect(uid,body.uid);
    if(body.action==='profile' && result.name && result.name!==s.name){
      query('UPDATE users SET name=? WHERE uid=?').run(result.name,uid);
    }
    return reply(res,200,result);
  }
  const server=http.createServer({requestTimeout:30000,headersTimeout:12000},(req,res)=>{
    handle(req,res).catch(e=>{
      if(res.headersSent)return res.destroy();
      const known=Object.hasOwn(errors,e.code);
      if(!known)console.error('Internal error',e.name,String(e.code||'unknown').slice(0,40));
      const code=known?e.code:'internal';
      reply(res,known?errors[code]:500,{error:{code,message:known?e.message:'Anfrage fehlgeschlagen.'}});
    });
  });
  calls=installCalls(server,{sessionOf,rescue});
  server.once('listening',energy.start);
  const close=server.close.bind(server);
  server.close=(...args)=>{energy.stop();calls.close();return close(...args);};
  server.on('close',()=>{clearInterval(clean);clearInterval(maintenance);db.close();accounts.close();});
  return server;
}
module.exports={createServer};
if(require.main===module){
  process.umask(0o077);
  const server=createServer({dataDir:process.env.RESCUE27_DATA_DIR||'/var/lib/rescue27',
    googleClientId:process.env.RESCUE27_GOOGLE_WEB_CLIENT_ID||null,
    googleAndroidClientId:process.env.RESCUE27_GOOGLE_ANDROID_CLIENT_ID,
    energySources:[...require('./energy-sources').providers(),...require('./energy-gas').sources]});
  server.listen(18427,'127.0.0.1');
  for(const signal of ['SIGINT','SIGTERM'])process.once(signal,()=>server.close());
}
