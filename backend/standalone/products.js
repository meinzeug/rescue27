'use strict';

const {version} = require('./package.json');
const sites = {
  food:['world.openfoodfacts.org','Open Food Facts'],
  beauty:['world.openbeautyfacts.org','Open Beauty Facts'],
  product:['world.openproductsfacts.org','Open Products Facts'],
  petfood:['world.openpetfoodfacts.org','Open Pet Food Facts']
};
const byHost = new Map(Object.entries(sites).map(([type,[host]])=>[host,type]));
const fields = 'code,product_type,product_name_de,product_name,brands,product_quantity,product_quantity_unit,quantity,nutriments';
const ttl = 24*60*60*1000;
const maxBytes = 128*1024;
class ProductError extends Error {
  constructor(code,message) { super(message); this.code=code; }
}
const unavailable = ()=>new ProductError('unavailable','Der Produktkatalog ist derzeit nicht erreichbar.');
const limited = ()=>new ProductError('resource-exhausted','Zu viele Kataloganfragen. Bitte versuche es später erneut.');
const record = value=>value!==null && typeof value==='object' && !Array.isArray(value);

function validBarcode(code) {
  if (typeof code!=='string' || ![8,12,13,14].includes(code.length) || !/^\d+$/.test(code) || /^0+$/.test(code)) return false;
  let sum=0, weight=3;
  for (let i=code.length-2;i>=0;i--) {
    sum+=Number(code[i])*weight;
    weight=4-weight;
  }
  return (sum+Number(code.at(-1)))%10===0;
}
// OFF may normalize the leading zeros of an EAN or UPC. Other digits must match.
const matches = (a,b)=>validBarcode(b) && a.padStart(14,'0')===b.padStart(14,'0');
function safeText(value,max) {
  if (typeof value!=='string' || value.length>max || /[<>\p{Cc}\p{Cf}\p{Cs}]/u.test(value)) return null;
  return value.trim().replace(/\s+/gu,' ').normalize('NFC') || null;
}
function numeric(value,max) {
  if (typeof value==='string' && /^\d{1,9}(?:[.,]\d{1,9})?$/.test(value)) value=Number(value.replace(',','.'));
  return Number.isFinite(value) && value>=0 && value<=max ? value : null;
}
function packageSize(p) {
  const size=numeric(p.product_quantity,1e8);
  const unit=safeText(p.product_quantity_unit,8)?.toLowerCase();
  if (size>0 && (unit==='g' || unit==='ml')) return [size,unit];
  // Only an unambiguous printed amount is usable as fallback. No estimates
  // from serving counts, pack names, generic categories or nutrient values.
  const text=safeText(p.quantity,80);
  const match=/^(\d{1,8}(?:[.,]\d{1,6})?)\s*(kg|g|l|cl|ml)\s*℮?$/i.exec(text || '');
  if (!match) return [null,null];
  const measure=match[2].toLowerCase();
  const amount=Number(match[1].replace(',','.'))*({kg:1000,g:1,l:1000,cl:10,ml:1})[measure];
  if (!(amount>0 && amount<=1e8)) return [null,null];
  return [Number(amount.toPrecision(14)),measure.endsWith('g') ? 'g':'ml'];
}
function empty(barcode,type) {
  return {found:false,barcode,name:null,brand:null,quantity:null,unit:null,kcal100:null,
    source:sites[type][1]+' · ODbL',url:null};
}
function project(data,barcode,type) {
  if (!record(data) || (data.code!=null && !matches(barcode,data.code))) throw unavailable();
  if (data.status===0) return empty(barcode,type);
  const p=data.product;
  if (data.status!==1 || !record(p) || !matches(barcode,p.code ?? data.code)) throw unavailable();
  if (p.product_type!=null) {
    if (typeof p.product_type!=='string' || !Object.hasOwn(sites,p.product_type)) throw unavailable();
    if (type!=='food' && p.product_type!==type) throw unavailable();
    type=p.product_type;
  }
  const [quantity,unit]=packageSize(p);
  return {...empty(barcode,type),found:true,
    name:safeText(p.product_name_de,200) || safeText(p.product_name,200),
    brand:safeText(p.brands,160),quantity,unit,
    kcal100:type==='food' && record(p.nutriments) ? numeric(p.nutriments['energy-kcal_100g'],1000) : null,
    url:'https://'+sites[type][0]+'/product/'+(p.code ?? data.code)};
}
async function boundedJSON(response) {
  const contentType=response.headers.get('content-type') || '';
  if (!/^application\/json(?:\s*;|$)/i.test(contentType) || !response.body ||
      Number(response.headers.get('content-length'))>maxBytes) {
    await response.body?.cancel();
    throw unavailable();
  }
  const chunks=[];
  let size=0;
  for await (const chunk of response.body) {
    size+=chunk.byteLength;
    if (size>maxBytes) throw unavailable();
    chunks.push(chunk);
  }
  return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
}

function createLookup({fetchImpl=globalThis.fetch,now=Date.now}={}) {
  const cache=new Map(), pending=new Map(), starts=[];
  let pausedUntil=0;
  function reserve() {
    const time=now();
    while (starts.length && starts[0]<=time-60000) starts.shift();
    if (starts.length>=15 || time<pausedUntil) throw limited();
    starts.push(time);
  }
  async function load(barcode) {
    const signal=AbortSignal.timeout(6500);
    let type='food', code=barcode;
    try {
      for (let hop=0;hop<=1;hop++) {
        reserve();
        // Domains, route, fields and headers are owned by this service. Never
        // forward incoming headers, user identity or a redirect target verbatim.
        const url='https://'+sites[type][0]+'/api/v2/product/'+code+'?fields='+fields+
          (hop===0 ? '&product_type=all' : '');
        const response=await fetchImpl(url,{signal,redirect:'manual',credentials:'omit',
          headers:{Accept:'application/json','User-Agent':'Rescue27/'+version+' (https://rescue.dorfspy.de)'}});
        if (response.status===200) return project(await boundedJSON(response),barcode,type);
        await response.body?.cancel();
        if (response.status===404) return empty(barcode,type);
        if (response.status===429) {
          const retry=Number(response.headers.get('retry-after'));
          pausedUntil=now()+1000*Math.min(3600,Math.max(60,Number.isFinite(retry) ? retry : 60));
          throw limited();
        }
        if (hop || ![301,302,303,307,308].includes(response.status)) throw unavailable();
        const target=new URL(response.headers.get('location'));
        const path=/^\/api\/v2\/product\/(\d{8,14})(?:\.json)?\/?$/.exec(target.pathname);
        if (target.protocol!=='https:' || target.username || target.password || target.port ||
            target.hash || !byHost.has(target.hostname) || !path || !matches(barcode,path[1])) throw unavailable();
        type=byHost.get(target.hostname);
        code=path[1];
      }
    } catch (error) {
      if (error instanceof ProductError) throw error;
      if (signal.aborted || error?.name==='TimeoutError' || error?.name==='AbortError')
        throw new ProductError('deadline-exceeded','Die Produktsuche hat zu lange gedauert.');
      throw unavailable();
    }
  }
  return async barcode=>{
    if (!validBarcode(barcode)) throw new ProductError('invalid-argument','Ungültige Artikelnummer oder Prüfziffer.');
    const saved=cache.get(barcode);
    if (saved && saved.until>now()) return saved.result;
    if (pending.has(barcode)) return pending.get(barcode);
    if (pending.size>=4) throw limited();
    const request=load(barcode).then(value=>{
      const result=Object.freeze(value);
      if (saved) { clearTimeout(saved.timer); cache.delete(barcode); }
      if (cache.size>=512) {
        const first=cache.keys().next().value;
        clearTimeout(cache.get(first).timer);
        cache.delete(first);
      }
      const timer=setTimeout(()=>cache.delete(barcode),ttl);
      timer.unref();
      cache.set(barcode,{result,until:now()+ttl,timer});
      return result;
    }).finally(()=>pending.delete(barcode));
    pending.set(barcode,request);
    return request;
  };
}

module.exports={lookupProduct:createLookup(),createLookup,validBarcode};
