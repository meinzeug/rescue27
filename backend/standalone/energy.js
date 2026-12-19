'use strict';

const intervalSeconds = 120;
const maxAge = 300000;
const minRefreshGap = 60000; // Shared across scheduled and authenticated manual checks.
function httpsLink(value) {
  const url = new URL(value);
  if (url.protocol !== 'https:' || url.username || url.password || url.href.length > 1500) throw Error('Link');
  return url.href;
}
function field(value,size) {
  if(typeof value !== 'string' || value.length > size || /[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(value)) throw Error('Format');
  return value.trim();
}
// Construct public records from an allowlist. No login, raw provider payload,
// user location or individually geocoded incident is part of this snapshot.
function publicRows(input) {
  if (!Array.isArray(input) || !input.length || input.length>150) throw Error('Unvollständige Quelle');
  return input.map(r=>{
    if (!/^[A-Z]{2}$/.test(r.code)) throw Error('Länderkennung');
    const row = {code:r.code,country:field(r.country,90),title:field(r.title,160),detail:field(r.detail??'',650)};
    if (!row.title || !row.country) throw Error('Unvollständige Meldung');
    if (r.url) row.url=httpsLink(r.url);
    if (r.date) {
      if (!/^\d{4}-\d\d-\d\d$/.test(r.date) || new Date(r.date).toISOString().slice(0,10)!==r.date) throw Error('Datum');
      row.date=r.date;
    }
    if (r.count!=null) {
      if (!Number.isSafeInteger(r.count) || r.count<0) throw Error('Anzahl');
      row.count=r.count;
    }
    if (r.percent!=null) {
      if (!Number.isFinite(r.percent) || r.percent<0 || r.percent>150) throw Error('Füllstand');
      row.percent=r.percent;
    }
    return row;
  });
}

function createEnergy(db, providers, {now=Date.now, schedule=setInterval, cancel=clearInterval}={}) {
  db.exec('CREATE TABLE IF NOT EXISTS energy_snapshot (id INTEGER PRIMARY KEY CHECK(id=1), body TEXT NOT NULL)');
  const save = db.prepare('INSERT OR REPLACE INTO energy_snapshot(id,body) VALUES(1,?)');
  let prior;
  try { prior=JSON.parse(db.prepare('SELECT body FROM energy_snapshot WHERE id=1').get()?.body??'null'); }
  catch { prior=null; }
  let checkedAt=Number.isSafeInteger(prior?.checkedAt)?prior.checkedAt:0;
  let sources=providers.map(({id,kind,name,url,coverage})=>{
    const old=prior?.sources?.find(s=>s.id===id && s.kind===kind);
    const item={id,kind,name,url:httpsLink(url),coverage,rows:[],stale:true,lastSuccess:0};
    if (old?.lastSuccess && old.lastSuccess<=now()) {
      try {item.rows=publicRows(old.rows);item.lastSuccess=old.lastSuccess;} catch { /* discard incomplete cache */ }
    }
    return item;
  });
  let timer, pending, startedAt=null, closed=false;
  function snapshot() {
    const current=now();
    return {checkedAt,intervalSeconds,sources:sources.map(s=>({...s,stale:
      s.stale || !s.lastSuccess || current<s.lastSuccess || current-s.lastSuccess>maxAge}))};
  }
  async function run() {
    const updated=await Promise.all(providers.map(async(p,i)=>{
      const previous=sources[i];
      let deadline;
      try {
        const timeout=new Promise((_,reject)=>{
          deadline=setTimeout(()=>reject(new Error('Zeitüberschreitung')),30000);
          deadline.unref();
        });
        const rows=publicRows(await Promise.race([p.load(),timeout]));
        return {...previous,rows,lastSuccess:now(),stale:false};
      }catch{
        console.warn('Energielage: Quelle nicht aktualisiert',p.id);
        return {...previous,stale:true};
      }finally{clearTimeout(deadline);}
    }));
    if(closed)return;
    sources=updated;
    checkedAt=now();
    try { save.run(JSON.stringify(snapshot())); }
    catch { console.warn('Energielage: Letzter Stand konnte nicht gespeichert werden.'); }
  }
  function coolingDown(){
    return startedAt !== null && now() - startedAt < minRefreshGap;
  }
  function refresh(){
    if (closed || !providers.length) return Promise.resolve();
    if (pending) return pending;
    if (coolingDown()) return Promise.resolve();
    startedAt=now();
    pending=run().finally(()=>{pending=null;});
    return pending;
  }
  async function manualRefresh(){
    const refreshStatus = closed || !providers.length ? 'unavailable' :
      pending ? 'shared' : coolingDown() ? 'recent' : 'performed';
    if (refreshStatus==='shared' || refreshStatus==='performed') await refresh();
    return {...snapshot(),refreshStatus};
  }
  function start(){
    if (closed || timer || !providers.length) return;
    timer=schedule(refresh,intervalSeconds*1000);
    timer.unref?.();
    void refresh();
  }
  function stop(){
    closed=true;
    if(timer)cancel(timer);
  }
  return {start,refresh,manualRefresh,snapshot,stop};
}
module.exports={createEnergy,publicRows};
