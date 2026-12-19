'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {DatabaseSync}=require('node:sqlite');
const fs=require('node:fs');
const {join}=require('node:path');
const {tmpdir}=require('node:os');
const {once}=require('node:events');
const {createEnergy,publicRows}=require('./energy');
const {gridRows,newsRows,warningRows}=require('./energy-sources');
const {createServer}=require('./server');
const when='2026-03-03T08:13:46Z', base=Date.parse(when);
const probe={id:'one',kind:'power',name:'Beispiel',url:'https://example.org/',coverage:'Testgebiet'};
const row={country:'Deutschland',code:'DE',title:'Teststand',detail:'Testgebiet',date:'2026-03-03',count:3};

test('only European, enabled and current operator reports contribute to current interruptions',()=>{
  const feed={country:'DE',enabled:true,ok:true,stale:false,fetchedAt:when,count:0,operators:'Regional'};
  const data={generatedAt:when,sources:[
    {...feed,id:'a',count:3},{...feed,id:'b',stale:true,count:1},{...feed,id:'c',country:'IT',ok:false},
    {...feed,id:'d',country:'GB'},{...feed,id:'e',country:'US'},{...feed,id:'off',country:'FR',enabled:false},
    {...feed,id:'f',country:'ES',count:38}],
    outages:[{kind:'planned',country:'DE',id:'1',source:'a'},
      {kind:'unplanned',country:'DE',id:'2',source:'a',place:'PRIVATE',lat:21.5},
      {kind:'unplanned',country:'DE',id:'2',source:'a'},
      {kind:'unplanned',country:'DE',id:'3',source:'b'}]};
  const result=gridRows(data,base);
  assert.equal(result.length,4);
  assert.equal(result[0].code,'DE');
  assert.equal(result[0].count,1);
  assert.match(result[0].detail,/1 von 2/);
  assert.equal(result.find(r=>r.code==='GB').count,0);
  assert.equal(result.find(r=>r.code==='IT').count,undefined);
  assert.equal(result.find(r=>r.code==='ES').count,undefined);
  assert.doesNotMatch(JSON.stringify(result),/PRIVATE|21\.5/);
  assert.throws(()=>gridRows(data,base+3700000));
  assert.throws(()=>gridRows({...data,sources:[]},base));
});

test('public warnings omit cancellations, test messages and unrelated events',()=>{
  const entry={id:'sample1',startDate:when,type:'Alert',i18nTitle:{de:'Stromausfall in der Region'}};
  const rows=warningRows([entry,{...entry,type:'Cancel'},{...entry,i18nTitle:{de:'Entwarnung Stromausfall'}},
    {...entry,i18nTitle:{de:'Probealarm zum Stromausfall'}},{...entry,i18nTitle:{de:'Starkregen'}}]);
  assert.equal(rows.length,1);
  assert.equal(rows[0].date, '2026-03-03');
  assert.match(rows[0].url,/^https:\/\/warnung.bund.de\//);
  assert.equal(warningRows([])[0].count,undefined);
  assert.throws(()=>warningRows([{id:'missing'}]));
});

test('RSS handles encoded German titles, excludes unrelated topics and rejects foreign links',()=>{
  const post=(title,domain='www.bundesnetzagentur.de')=>'<item><title>'+title+'</title><link>http://'+domain+
    '/SharedDocs/Pressemitteilungen/DE/2026/20260303_X.html</link></item>';
  const items='<rss>'+post('Telefonie')+post('Strom &amp; W&#228;rme')+post('Gas','elsewhere.invalid')+'</rss>';
  const rows=newsRows(items);
  assert.equal(rows.length,1);
  assert.equal(rows[0].date,'2026-03-03');
  assert.equal(rows[0].title,'Strom & Wärme');
  assert.match(rows[0].url,/^https:\/\/www.bundesnetzagentur.de\//);
  assert.throws(()=>newsRows('<html>Fehler</html>'));
});

test('one poll per two minutes, independent failure, persistent fallback and restart',async t=>{
  const db=new DatabaseSync(':memory:');
  t.after(()=>db.close());
  let now=base, run, cancelled=false, hit=0, failed=false;
  const dependencies={now:()=>now, schedule:(fn,delay)=>{
    run=fn;assert.equal(delay,120000);return 123;
  },cancel:timer=>{assert.equal(timer,123);cancelled=true;}};
  const sources=[
    {...probe,load:async()=>{hit++;if(failed)throw Error('offline');return [{...row,raw:'sensitive'}];}},
    {...probe,id:'two',load:async()=>[{...row,count:hit}]},
  ];
  const e=createEnergy(db,sources,dependencies);
  assert.equal(e.snapshot().checkedAt,0);
  e.start();
  await Promise.all([e.refresh(),e.refresh()]);
  const first=e.snapshot();
  assert.equal(hit,1);
  assert.equal(first.intervalSeconds,120);
  assert.equal(first.sources[0].stale,false);
  assert.equal(first.sources[0].rows[0].raw,undefined);
  failed=true;
  now+=120000;
  await run();
  assert.equal(hit,2);
  const next=e.snapshot();
  assert.equal(next.checkedAt,now);
  assert.equal(next.sources[0].lastSuccess,base);
  assert.equal(next.sources[0].stale,true);
  assert.equal(next.sources[0].rows[0].count,3);
  assert.equal(next.sources[1].rows[0].count,2);
  assert.equal(next.sources[1].stale,false);
  now+=310000;
  assert.ok(e.snapshot().sources.every(s=>s.stale));
  e.stop();
  assert.ok(cancelled);
  const recovered=createEnergy(db,sources,dependencies);
  assert.equal(recovered.snapshot().sources[0].lastSuccess,base);
  assert.deepEqual(recovered.snapshot().sources[0].rows,[row]);
  assert.ok(recovered.snapshot().sources.every(s=>s.stale));
  recovered.stop();
});

test('invalid upstream records never become a valid snapshot',()=>{
  for (const bad of [{url:'javascript:alert(1)'},{count:-2},{percent:Infinity},{date:'2026-02-29'},{code:'bad'}]) {
    assert.throws(()=>publicRows([{...row,...bad}]));
  }
  assert.throws(()=>publicRows([]));
  assert.equal(publicRows([{...row,percent:100.3}])[0].percent,100.3);
});

test('public energy requests serve a shared cache and do not trigger upstream queries',async t=>{
  const dataDir=fs.mkdtempSync(join(tmpdir(),'rescue27-energy-'));
  let received=0;
  const server=createServer({dataDir,energySources:[{...probe,load:async()=>{received++;return [row];}}]}).listen(0,'127.0.0.1');
  t.after(async()=>{await new Promise(r=>server.close(r));fs.rmSync(dataDir,{recursive:true,force:true});});
  await once(server,'listening');
  const url='http://127.0.0.1:'+server.address().port+'/api/energy';
  for(let n=0;n<3;n++){
    const response=await fetch(url);
    assert.equal(response.status,200);
    assert.equal(response.headers.get('cache-control'),'no-store');
    const data=await response.json();
    assert.deepEqual(data.sources[0].rows,[row]);
  }
  assert.equal(received,1);
});

test('manual refresh checks every category, coalesces, retains failed sources and shares cooldown',async t=>{
  const db=new DatabaseSync(':memory:');
  t.after(()=>db.close());
  let now=base, run, finishPower, phase=1;
  const counts={power:0,storage:0,gas:0,news:0};
  const providers=Object.keys(counts).map(kind=>({...probe,id:kind,kind,load:async()=>{
    counts[kind]++;
    if (kind==='power' && phase===2) await new Promise(resolve=>{finishPower=resolve;});
    if (kind==='storage' && phase===2) throw Error('offline');
    return [{...row,title:'Testlauf '+phase}];
  }}));
  const e=createEnergy(db,providers,{now:()=>now,schedule:fn=>{run=fn;return 1;},cancel:()=>{}});
  t.after(()=>e.stop());
  e.start();
  await e.refresh();
  now+=59999;
  assert.equal((await e.manualRefresh()).refreshStatus,'recent');
  assert.deepEqual(Object.values(counts),[1,1,1,1]);
  now+=1;
  phase=2;
  const first=e.manualRefresh(), joined=e.manualRefresh();
  finishPower();
  const [initiated, shared]=await Promise.all([first,joined]);
  assert.equal(initiated.refreshStatus,'performed');
  assert.equal(shared.refreshStatus,'shared');
  assert.deepEqual(initiated.sources,shared.sources);
  assert.deepEqual(Object.values(counts),[2,2,2,2]);
  assert.equal(initiated.sources[1].stale,true);
  assert.equal(initiated.sources[1].rows[0].title,'Testlauf 1');
  assert.equal(initiated.sources[1].lastSuccess,base);
  assert.equal(initiated.sources[3].rows[0].title,'Testlauf 2');
  now+=59999;
  await run();
  assert.deepEqual(Object.values(counts),[2,2,2,2]);
});

test('manual energy HTTP action requires a signed-in same-origin web client and enforces a quota',async t=>{
  const dataDir=fs.mkdtempSync(join(tmpdir(),'rescue27-energy-manual-'));
  let received=0;
  const server=createServer({dataDir,energySources:[{...probe,load:async()=>{received++;return [row];}}]}).listen(0,'127.0.0.1');
  t.after(async()=>{await new Promise(r=>server.close(r));fs.rmSync(dataDir,{recursive:true,force:true});});
  await once(server,'listening');
  const base='http://127.0.0.1:'+server.address().port+'/api/';
  function post(path, body={}, headers={}) {
    return fetch(base+path,{method:'POST',headers:{'content-type':'application/json','x-rescue-client':'web',
      origin:'https://rescue.dorfspy.de',...headers},body:JSON.stringify(body)});
  }
  assert.equal((await fetch(base+'energy/refresh')).status,404);
  assert.equal((await post('energy/refresh')).status,401);
  const registered=await post('register',{username:'energytester',name:'Energie Test',password:'only a local test password'});
  assert.equal(registered.status,200);
  const cookie=registered.headers.get('set-cookie').split(';')[0];
  assert.equal((await post('energy/refresh',{}, {cookie,origin:'https://elsewhere.test'})).status,403);
  assert.equal((await post('energy/refresh',{kind:'gas'}, {cookie})).status,400);
  for (let i=0;i<3;i++) {
    const response=await post('energy/refresh',{}, {cookie});
    assert.equal(response.status,200);
    const result=await response.json();
    assert.equal(result.refreshStatus,'recent');
    assert.deepEqual(result.sources[0].rows,[row]);
  }
  assert.equal((await post('energy/refresh',{}, {cookie})).status,429);
  assert.equal(received,1);
});
