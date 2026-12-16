'use strict';

const test=require('node:test');
const assert=require('node:assert/strict');
const {createLookup,validBarcode}=require('./products');
const example='3017624010701';
const makeCode=n=>{
  const prefix=String(800000000000+n);
  const sum=[...prefix].reduce((a,c,i)=>a+Number(c)*(i%2 ? 3 : 1),0);
  return prefix+String((10-sum%10)%10);
};
const json=value=>Response.json(value);
const product=(fields={},code=example)=>json({status:1,code,product:{code,...fields}});
const redirect=location=>new Response(null,{status:302,headers:{location}});
const unavailable=promise=>assert.rejects(promise,{code:'unavailable'});
const limited=promise=>assert.rejects(promise,{code:'resource-exhausted'});

test('GTIN-8/12/13/14 checksum, length and ASCII are validated before any request',async()=>{
  let calls=0;
  const lookup=createLookup({fetchImpl:async url=>{
    calls++;
    const code=new URL(url).pathname.split('/').pop();
    return product({},code);
  }});
  for (const code of ['96385074','036000291452',example,'10012345000017']) {
    assert.ok(validBarcode(code));
    assert.equal((await lookup(code)).barcode,code);
    await assert.rejects(lookup(code.slice(0,-1)+(Number(code.at(-1))+1)%10),{code:'invalid-argument'});
  }
  for (const code of ['','00000000',1,Number(example),null,{},' '+example,example+'\n','123456789',
    '01234567890',example+'/extra','０３６０００２９１４５２']) {
    await assert.rejects(lookup(code),{code:'invalid-argument'});
  }
  assert.equal(calls,4);
});

test('minimal v2 request and response, German label, verified metric amount and kcal per 100',async()=>{
  const lookup=createLookup({fetchImpl:async (url,options)=>{
    const u=new URL(url);
    assert.equal(u.origin,'https://world.openfoodfacts.org');
    assert.equal(u.pathname,'/api/v2/product/'+example);
    assert.deepEqual([...u.searchParams.keys()],['fields','product_type']);
    assert.equal(u.searchParams.get('product_type'),'all');
    assert.equal(options.redirect,'manual');
    assert.equal(options.credentials,'omit');
    assert.deepEqual(Object.keys(options.headers).sort(),['Accept','User-Agent']);
    assert.match(options.headers['User-Agent'],/^Rescue27\/[\d.]+ \(https:\/\/rescue\.dorfspy\.de\)$/);
    assert.ok(options.signal instanceof AbortSignal);
    return product({product_type:'food',product_name_de:'  Beispiel  ',product_name:'Example',
      product_quantity:'125',product_quantity_unit:'g',brands:'Muster',
      nutriments:{'energy-kcal_100g':144,'energy-kcal_serving':60},private_field:'unrelated'});
  }});
  assert.deepEqual(await lookup(example),{found:true,barcode:example,name:'Beispiel',brand:'Muster',
    quantity:125,unit:'g',kcal100:144,source:'Open Food Facts · ODbL',
    url:'https://world.openfoodfacts.org/product/'+example});
});

test('unknown, ambiguous or unsafe details remain null and zero kcal remains zero',async()=>{
  const get=fields=>createLookup({fetchImpl:async()=>product(fields)})(example);
  const empty=await get({product_name:'<b>Foo</b>',brands:'x'.repeat(161),product_quantity:9,
    quantity:'6 x 50 g',nutriments:{'energy-kcal_serving':41}});
  for (const field of ['name','brand','quantity','unit','kcal100']) assert.equal(empty[field],null);
  const water=await get({product_name_de:'bad\u202e',product_name:'Water',quantity:'1,5 l ℮',
    nutriments:{'energy-kcal_100g':'0'}});
  assert.deepEqual([water.name,water.quantity,water.unit,water.kcal100],['Water',1500,'ml',0]);
  const unitless=await get({product_quantity:'200',quantity:'1 Portion',nutriments:{'energy-kcal_100g':-3}});
  assert.equal(unitless.kcal100,null);assert.equal(unitless.quantity,null);
  for (const fields of [{quantity:'0,4 kg'},{product_quantity:400,product_quantity_unit:'g'}]) {
    const p=await get(fields);
    assert.equal(p.quantity,400);assert.equal(p.unit,'g');
  }
  const normalized=await createLookup({fetchImpl:async()=>product({},'0036000291452')})('036000291452');
  assert.equal(normalized.barcode,'036000291452');
});

test('partner lookups rebuild the fixed URL and never take food calories from non-food records',async()=>{
  for (const [type,host,name] of [['beauty','world.openbeautyfacts.org','Open Beauty Facts'],
    ['product','world.openproductsfacts.org','Open Products Facts'],['petfood','world.openpetfoodfacts.org','Open Pet Food Facts']]) {
    let count=0;
    const lookup=createLookup({fetchImpl:async url=>{
      if (++count===1) return redirect('https://'+host+'/api/v2/product/'+example+'.json?field=untrusted');
      const u=new URL(url);
      assert.equal(u.origin,'https://'+host);
      assert.equal(u.pathname,'/api/v2/product/'+example);
      assert.deepEqual([...u.searchParams.keys()],['fields']);
      return product({product_type:type,product_name:'Beispiel',nutriments:{'energy-kcal_100g':50}});
    }});
    const result=await lookup(example);
    assert.equal(count,2);assert.equal(result.source,name+' · ODbL');assert.equal(result.kcal100,null);
    assert.equal(result.url,'https://'+host+'/product/'+example);
  }
});

test('rejects unknown origins, redirect loops, different numbers and malformed responses',async()=>{
  const path='/api/v2/product/'+example;
  for (const target of ['http://world.openbeautyfacts.org'+path,'https://example.org'+path,
    'https://world.openfoodfacts.org.example.org'+path,'https://user@world.openfoodfacts.org'+path,
    'https://world.openfoodfacts.org:8443'+path,'https://world.openfoodfacts.org/extra',
    'https://world.openfoodfacts.org/api/v2/product/96385074','/relative']) {
    let calls=0;
    await unavailable(createLookup({fetchImpl:async()=>{calls++;return redirect(target);}})(example));
    assert.equal(calls,1);
  }
  let calls=0;
  await unavailable(createLookup({fetchImpl:async()=>{calls++; return redirect('https://world.openbeautyfacts.org'+path);}})(example));
  assert.equal(calls,2);
  for (const response of [product({},'96385074'),product({product_type:'unknown'}),json(null),
    json({status:1,product:{}}),new Response('not json'),new Response('{',{headers:{'Content-Type':'application/json'}}),
    new Response(null,{status:503}),new Response('{}',{headers:{'Content-Type':'application/json','Content-Length':'9999999'}}),
    json({status:1,code:example,product:{extra:'x'.repeat(128*1024)}})]) {
    await unavailable(createLookup({fetchImpl:async()=>response})(example));
  }
});

test('positive and negative results expire after 24 hours, duplicate in-flight reads share one request',async()=>{
  for (const create of [()=>product({}),()=>json({status:0,code:example}),()=>new Response(null,{status:404})]) {
    let n=0, time=10;
    const lookup=createLookup({now:()=>time,fetchImpl:async()=>{n++;return create();}});
    const [a,b]=await Promise.all([lookup(example),lookup(example)]);
    assert.deepEqual(a,b);assert.equal(n,1);
    time+=86400000-1;
    assert.deepEqual(await lookup(example),a);assert.equal(n,1);
    time++;
    await lookup(example);assert.equal(n,2);
    if (!a.found) assert.equal(a.url,null);
  }
});

test('upstream budget, cooldown and timeout errors are bounded and temporary',async()=>{
  let time=0,count=0;
  const lookup=createLookup({now:()=>time,fetchImpl:async()=>{count++;return new Response(null,{status:404});}});
  for (let i=0;i<15;i++) await lookup(makeCode(i));
  await limited(lookup(makeCode(15)));
  assert.equal(count,15);
  await lookup(makeCode(2));
  time+=60001;
  await lookup(makeCode(15));
  assert.equal(count,16);
  let first=true;
  const pause=createLookup({now:()=>time,fetchImpl:async()=>{
    if (first) {first=false; return new Response(null,{status:429,headers:{'Retry-After':'120'}});}
    return product();
  }});
  await limited(pause(example));
  time+=90000;await limited(pause(example));
  time+=30001;assert.equal((await pause(example)).found,true);
  let before=true;
  const timeout=createLookup({fetchImpl:async()=>{
    if (before) {before=false;throw new DOMException('interrupted','TimeoutError');}
    return product();
  }});
  await assert.rejects(timeout(example),{code:'deadline-exceeded'});
  assert.equal((await timeout(example)).found,true);
});
