'use strict';

const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs/promises');
const {join}=require('node:path');
const {tmpdir}=require('node:os');
const {createHash}=require('node:crypto');
const {once}=require('node:events');
const http=require('node:http');
const {serveDownload}=require('./download');

const apk='/download/rescue27.apk';
const checksum=apk+'.sha256';
const data=Buffer.from([0x50,0x4b,3,4,0,9,10,26,127,128,255,42]);
const digest=createHash('sha256').update(data).digest('hex')+'  rescue27.apk\n';

async function setup(t) {
  const root=await fs.mkdtemp(join(tmpdir(),'rescue27-download-'));
  const dir=join(root,'files');
  await fs.mkdir(dir);
  await fs.writeFile(join(dir,'rescue27.apk'),data);
  await fs.writeFile(join(dir,'rescue27.apk.sha256'),digest);
  const server=http.createServer((req,res)=>{
    serveDownload(req,res,req.url.split('?')[0],dir).catch(error=>res.destroy(error));
  });
  t.after(async()=>{
    if(server.listening){
      server.closeAllConnections();
      await new Promise(resolve=>server.close(resolve));
    }
    await fs.rm(root,{recursive:true,force:true});
  });
  server.listen(0,'127.0.0.1');
  await once(server,'listening');
  function request(path=apk,headers={},method='GET'){
    return new Promise((resolve,reject)=>{
      const req=http.request({host:'127.0.0.1',port:server.address().port,path,headers,method,agent:false},res=>{
        const parts=[];
        res.on('data',part=>parts.push(part));
        res.on('end',()=>resolve({status:res.statusCode,headers:res.headers,body:Buffer.concat(parts)}));
        res.on('error',reject);
      });
      req.on('error',reject);
      req.end();
    });
  }
  return {request,root,dir};
}

test('feste Downloadnamen, APK-Bytes und passende Prüfsummendatei',async t=>{
  const {request}=await setup(t);
  for(const [path,name,type,content] of [
    [apk+'?name=falsch.apk','rescue27.apk','application/vnd.android.package-archive',data],
    [checksum,'rescue27.apk.sha256','text/plain; charset=utf-8',Buffer.from(digest)]
  ]){
    const r=await request(path);
    assert.equal(r.status,200);
    assert.equal(r.headers['content-type'],type);
    assert.equal(r.headers['content-disposition'],'attachment; filename="'+name+'"');
    assert.equal(r.headers['accept-ranges'],'bytes');
    assert.equal(Number(r.headers['content-length']),content.length);
    assert.equal(r.headers['cache-control'],'no-cache');
    assert.equal(r.headers['x-content-type-options'],'nosniff');
    assert.deepEqual(r.body,content);
    for(const headers of [{},{Range:'bytes=0-2'}]){
      const head=await request(path,headers,'HEAD');
      assert.equal(head.status,200);
      assert.equal(head.body.length,0);
      assert.equal(head.headers['content-length'],r.headers['content-length']);
      assert.equal(head.headers['content-type'],type);
      assert.equal(head.headers.etag,r.headers.etag);
    }
  }
});

test('Teilabrufe mit Start, Ende, Suffix und größerer Obergrenze',async t=>{
  const {request}=await setup(t);
  for(const [range,start,end] of [
    ['bytes=0-0',0,0],['bytes=3-7',3,7],['bytes=10-',10,11],['bytes=-3',9,11],
    ['bytes=-100',0,11],['bytes=8-99999999999999999999',8,11],['BYTES=1-3',1,3]
  ]){
    const r=await request(apk,{Range:range});
    assert.equal(r.status,206,range);
    assert.equal(r.headers['content-range'],'bytes '+start+'-'+end+'/'+data.length);
    assert.equal(Number(r.headers['content-length']),end-start+1);
    assert.deepEqual(r.body,data.subarray(start,end+1));
  }
  const short=await request(checksum,{Range:'bytes=0-5'});
  assert.equal(short.status,206);
  assert.equal(short.body.toString(),digest.slice(0,6));
  assert.equal((await request(apk,{Range:'unknown=0-2'})).status,200);
});

test('unmögliche Bereiche und Mehrfachabrufe liefern 416 mit Dateigröße',async t=>{
  const {request,dir}=await setup(t);
  for(const range of ['bytes=12-','bytes=6-1','bytes=-0','bytes=-','bytes=0-1,4-5','bytes=abc','bytes=18446744073709551616-']){
    const r=await request(apk,{Range:range});
    assert.equal(r.status,416,range);
    assert.equal(r.headers['content-range'],'bytes */12');
    assert.equal(r.body.length,0);
  }
  await fs.truncate(join(dir,'rescue27.apk'),0);
  const empty=await request();
  assert.equal(empty.status,200);
  assert.equal(empty.body.length,0);
  const r=await request(apk,{Range:'bytes=0-'});
  assert.equal(r.status,416);
  assert.equal(r.headers['content-range'],'bytes */0');
});

test('Versionswechsel unterbricht einen alten Teilabruf, auch bei gleicher Dateigröße',async t=>{
  const {request,dir}=await setup(t);
  const {etag}= (await request()).headers;
  const cached=await request(apk,{'If-None-Match':etag});
  assert.equal(cached.status,304);
  assert.equal(cached.body.length,0);
  const resume={Range:'bytes=2-','If-Range':etag};
  assert.equal((await request(apk,resume)).status,206);
  const replacement=Buffer.alloc(data.length,19);
  await fs.writeFile(join(dir,'next'),replacement);
  await fs.rename(join(dir,'next'),join(dir,'rescue27.apk'));
  const updated=await request(apk,resume);
  assert.equal(updated.status,200);
  assert.notEqual(updated.headers.etag,etag);
  assert.deepEqual(updated.body,replacement);
});

test('ausschließlich die beiden erlaubten Namen und lesende Methoden',async t=>{
  const {request,dir}=await setup(t);
  await fs.writeFile(join(dir,'secret'),'privat');
  for(const path of ['/download/','/download/secret','/download/../secret',apk+'/extra',apk+'.old',
    '/download/%72escue27.apk','/download//rescue27.apk','/download/..%2Fsecret']){
    const r=await request(path);
    assert.equal(r.status,404,path);
    assert.equal(r.body.length,0);
  }
  for(const method of ['POST','PUT','DELETE']){
    const r=await request(apk,{},method);
    assert.equal(r.status,405);
    assert.equal(r.headers.allow,'GET, HEAD');
  }
  await fs.unlink(join(dir,'rescue27.apk'));
  assert.equal((await request()).status,404);
});

test('Dateiverweise, Verzeichnisse und verlinkte Downloadordner bleiben gesperrt',async t=>{
  const {request,root,dir}=await setup(t);
  const hidden=join(root,'private');
  await fs.writeFile(hidden,'privat');
  for(const name of ['rescue27.apk','rescue27.apk.sha256']){
    const path=join(dir,name);
    await fs.unlink(path);
    await fs.symlink(hidden,path);
    for(const method of ['GET','HEAD']){
      const r=await request('/download/'+name,{Range:'bytes=1-'},method);
      assert.equal(r.status,404);
      assert.equal(r.body.length,0);
    }
    await fs.unlink(path);
    await fs.mkdir(path);
    assert.equal((await request('/download/'+name)).status,404);
  }
  await fs.rename(dir,join(root,'old'));
  await fs.writeFile(join(root,'rescue27.apk'),'privat');
  await fs.symlink(root,dir,'dir');
  assert.equal((await request(apk)).status,404);
});
