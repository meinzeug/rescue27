'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {join}=require('node:path');
const {tmpdir}=require('node:os');
const {once}=require('node:events');
const {randomUUID}=require('node:crypto');
const {createServer}=require('./server');
const model=require('../../mobile/assets/pantry/model');
const recipes=require('../../mobile/assets/pantry/recipes');
const origin='https://rescue.dorfspy.de';

test('TLS proxy contract, private stock, persistence and revocation', async t=>{
  const dataDir=fs.mkdtempSync(join(tmpdir(),'rescue27-http-'));
  let base, server;
  async function start(){
    server=createServer({dataDir}).listen(0,'127.0.0.1');
    await once(server,'listening');
    base='http://127.0.0.1:'+server.address().port;
  }
  async function stop(){
    if(server?.listening){server.close();await once(server,'close');}
  }
  t.after(async()=>{await stop();fs.rmSync(dataDir,{recursive:true,force:true});});
  await start();
  async function call(path,body,token,status=200,extra={}){
    const headers={'Content-Type':'application/json','X-Rescue-Client':'app',...extra};
    if(token)headers.Authorization='Bearer '+token;
    const r=await fetch(base+'/api/'+path,{method:body?'POST':'GET',headers,body:JSON.stringify(body)});
    const data=await r.json();
    assert.equal(r.status,status,path+' '+(body?.action||'')+' '+(data.error?.code||''));
    assert.equal(r.headers.get('cache-control'),'no-store');
    return {...data,cookie:r.headers.get('set-cookie')};
  }
  const login={name:'Katja',username:'katja',password:randomUUID()};
  const a=await call('register',login);
  const b=await call('register',{...login,username:'marco',name:'Marco'});
  assert.equal(a.cookie,null);
  assert.notEqual(a.user.uid,b.user.uid);
  assert.equal((await call('session',undefined,a.token)).user.uid,a.user.uid);
  await call('login',{...login,password:randomUUID()},null,401);
  await call('login',login,null,403,{'X-Rescue-Client':'web',Origin:'https://example.org'});
  const web=await call('login',login,null,200,{'X-Rescue-Client':'web',Origin:origin});
  assert.equal(web.token,undefined);
  assert.match(web.cookie,/^__Host-rescue27=.+; HttpOnly; Secure; SameSite=Strict; Path=\//);
  const cookie=web.cookie.split(';')[0];
  const admin={action:'pantryGet'};
  await call('rescue',admin,null,403,{Cookie:cookie});
  await call('rescue',admin,null,401,{'X-Rescue-Client':'web',Origin:origin,Cookie:cookie,'X-Rescue-User':b.user.uid});
  const state=model.fresh();
  const extra=require('../../mobile/assets/pantry/bbk-data').groups.flatMap(g=>g.items).find(r=>!r.product);
  assert(model.addBbk(state,extra,2,'cart','Netto'));
  const fake=structuredClone(state);
  fake.cart[0].name='Unerwarteter Inhalt';
  await call('rescue',{action:'pantryPut',baseVersion:0,state:fake,operationId:randomUUID()},a.token,400);
  model.addPlan(state,1,'NP');
  state.cart.find(entry=>entry.product).checked=true;
  model.checkout(state,'Alle');
  model.addIngredients(state,recipes[0],5,[0,1,2],'Kaufland');
  state.cook={id:'paprika',qty:5,index:1,left:null,end:null};
  state.dinners={'3':{id:'',extra:0},'14':{id:'curry',extra:3}};
  state.done.space=true;
  state.stock.push({id:'s',name:'Notfallbeutel',category:'Gesundheit',unit:'Packungen',kcal:0,liters:0,place:'Regal',qty:2,date:''});
  const put={action:'pantryPut',baseVersion:0,state,operationId:randomUUID()};
  const first=await call('rescue',put,a.token);
  assert.equal(first.version,1);
  assert.deepEqual((await call('rescue',put,a.token)),first);
  await call('rescue',{...put,operationId:randomUUID()},a.token,409);
  await call('rescue',{...put,state:{...state,people:3}},a.token,409);
  for(const unsafe of [{days:13},{start:'2025-02-29'},{favorites:['x']},{cook:{id:'abc'}},
      {stock:[{product:'constructor',id:'s',qty:2,place:'Regal'}]},
      {stock:[{...state.stock.at(-1),name:'<img onerror=alert(1)>'}]},JSON.parse('{"__proto__":{"bad":true}}')]){
    await call('rescue',{...put,baseVersion:1,operationId:randomUUID(),state:{...state,...unsafe}},a.token,400);
  }
  await stop();
  await start();
  assert.deepEqual((await call('rescue',admin,null,200,{'X-Rescue-Client':'web',Origin:origin,Cookie:cookie})).state,state);
  assert.equal((await call('rescue',{...admin,uid:a.user.uid},b.token)).state,null);
  await call('rescue',{action:'deleteAccount'},a.token,403);
  await call('delete',{password:randomUUID()},a.token,403);
  await call('delete',{password:login.password},a.token);
  await call('session',undefined,a.token,401);
  await call('session',undefined,null,401,{Cookie:cookie});
  const recreated=await call('register',login);
  assert.notEqual(recreated.user.uid,a.user.uid);
  assert.equal((await call('rescue',admin,recreated.token)).state,null);
  await call('logout',{},b.token);
  await call('session',undefined,b.token,401);
  const root=await fetch(base);
  assert.equal(root.status,200);
  assert.match(root.headers.get('content-security-policy'),/frame-ancestors 'none'/);
  for(const route of ['/pantry/model.js','/pantry/supplies.js','/pantry/bbk-data.js','/app.js','/dashboard.css','/navigation.css','/stock-links.css']){
    assert.equal((await fetch(base+route)).status,200,route);
  }
  let handbookCount=0, urgentCount=0;
  for(const area of ['wohnung','haus','wildnis','vorsorge','touren','kueche']){
    const response=await fetch(base+'/handbook/'+area+'.json');
    assert.equal(response.status,200);
    assert.match(response.headers.get('content-type'),/^application\/json/);
    const {cards,sources}=await response.json();
    handbookCount+=cards.length;
    for(const card of cards){
      assert.ok(card.steps.length===3 && Object.hasOwn(sources,card.source));
      if(card.urgent){
        assert.ok(['wohnung','haus','wildnis'].includes(area),'Acute guidance belongs in Grundwissen');
        urgentCount++;
      }
    }
  }
  assert.equal(handbookCount,5110);
  assert.equal(urgentCount,22);
  for(const sheet of [1,2,3,4,5,6]){
    const response=await fetch(base+'/fieldart/tafel'+sheet+'.webp');
    assert.equal(response.status,200);
    assert.equal(response.headers.get('content-type'),'image/webp');
    const data=Buffer.from(await response.arrayBuffer());
    assert.match(data.toString('ascii',0,12),/^RIFF....WEBP$/s);
  }
  for(const bad of ['tafel0.webp','tafel7.webp','something.webp','%2e%2e%2fpantry.webp']){
    assert.equal((await fetch(base+'/fieldart/'+bad)).status,404);
  }
  for(const route of ['/server.js','/pantry/recipes.js','/handbook/nope.json','/accounts.sqlite','/%2e%2e%2fserver.js']){
    assert.equal((await fetch(base+route)).status,404,route);
  }
});
