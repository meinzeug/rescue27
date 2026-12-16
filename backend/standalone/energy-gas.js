'use strict';

// BFE Open Government Data, terms_by. Keep author, dataset title and link
// together in public metadata. The publication timestamp is NOT a gas day.
const dataset = 'https://opendata.swiss/de/dataset/energiedashboard-ch-fullstande-gasspeicher-eu';
const csvUrl = 'https://www.bfe-ogd.ch/ogd102_fuellstand_gasspeicher.csv';
const reportUrl = 'https://www.bundesnetzagentur.de/DE/Gasversorgung/aktuelle_gasversorgung/artikel.html';
const alternateUrl = 'https://bundesnetzagentur.de/DE/Gasversorgung/aktuelle_gasversorgung/start.html';
const regions = new Map([
  ['Germany', ['DE', 'Deutschland']], ['EU', ['EU', 'Europäische Union']],
  ['Austria', ['AT', 'Österreich']], ['France', ['FR', 'Frankreich']], ['Italy', ['IT', 'Italien']]
]);
const number = new Intl.NumberFormat('de-DE', {maximumFractionDigits: 3});
const berlin = new Intl.DateTimeFormat('sv-SE', {timeZone:'Europe/Berlin'});
const day = 86400000;
function validDate(value) {
  return /^20\d\d-\d\d-\d\d$/.test(value) && Number.isFinite(Date.parse(value)) &&
    new Date(value).toISOString().slice(0,10) === value;
}
function numeric(value, max) {
  if (!/^\d{1,5}(?:\.\d{1,8})?$/.test(value) || Number(value) > max)
    throw new Error('Unplausibler Speicherwert');
  return Number(value);
}

// The BFE file uses simple, unquoted columns. Validate the header by name,
// keep each country's own last observation and never derive EU from a subset.
function storageRows(text) {
  const lines = text.trim().split(/\r?\n/);
  const fields = lines.shift().split(',').map(s=>s.trim());
  const indices = ['Datum','Speicherregion','Speicherstand_TWh','Lagerkapazitaet_prozent'].map(field=>{
    const i = fields.indexOf(field);
    if (i < 0 || fields.lastIndexOf(field) !== i) throw new Error('Unbekannte Gasspeicher-Spalten');
    return i;
  });
  const latest = new Map();
  for (const line of lines) {
    if (!line.trim()) continue;
    const columns = line.split(',');
    if (columns.length !== fields.length) throw new Error('Unvollständige Gasspeicher-Zeile');
    const [date,region,amount,share] = indices.map(i=>columns[i].trim());
    if (!regions.has(region)) continue;
    if (!validDate(date)) throw new Error('Ungültiger Speichertag');
    const previous = latest.get(region);
    if (previous && date < previous.date) continue;
    // The operator may report more than 100% of nominal working capacity.
    const percent = numeric(share,150), twh = numeric(amount,10000);
    if (previous?.date === date && (previous.percent !== percent || previous.twh !== twh))
      throw new Error('Widersprüchliche Gasspeicherwerte');
    latest.set(region,{date,percent,twh});
  }
  if (!latest.has('Germany') || !latest.has('EU')) throw new Error('Gasspeicherwerte für Deutschland oder EU fehlen');
  const rows = [];
  for (const [region,[code,country]] of regions) {
    if (!latest.has(region)) continue;
    const {date,percent,twh} = latest.get(region);
    rows.push({code,country,date,percent,title:'Gasspeicher · ' + country,
      detail:number.format(twh) + ' TWh gespeichert. Der Füllstand bezieht sich auf die Speicherkapazität und sagt allein nichts über eine Mangellage aus.',
      url:dataset});
  }
  return rows;
}

const months = ['januar','februar','märz','april','mai','juni','juli','august','september','oktober','november','dezember'];
function germanDate(input) {
  const match = /^(\d{1,2})\.\s*([a-zä]+|\d{1,2}\.)\s*(20\d\d)$/i.exec(input.trim());
  if (!match) return null;
  const month = match[2].endsWith('.') ? Number(match[2].slice(0,-1)) : 1+months.indexOf(match[2].toLowerCase());
  const iso = match[3] + '-' + String(month).padStart(2,'0') + '-' + match[1].padStart(2,'0');
  return validDate(iso) ? iso : null;
}

const heading = /<h2\b[^>]{0,512}>\s*Aktuelle Lagebewertung vom\s+([^<>]{1,50})<\/h2>/i;
function extractReport(html) {
  const match = heading.exec(html);
  if (!match) return null;
  const before = html.slice(0,match.index).toLowerCase();
  if (before.lastIndexOf('<!--') > before.lastIndexOf('-->') ||
      ['script','style','template'].some(t=>before.lastIndexOf('<'+t)>before.lastIndexOf('</'+t+'>')))
    throw new Error('Verdeckte Lageüberschrift');
  const body = html.slice(match.index+match[0].length);
  // Only the list immediately following the dated heading. Never use news,
  // archive links or chart timestamps elsewhere on the same government page.
  const list = /^\s*<ul\b[^>]{0,512}>([\s\S]*?)<\/ul>/i.exec(body);
  return list && {stamp:match[1],list:list[1]};
}
function plain(html) {
  const entities = {nbsp:' ',auml:'ä',ouml:'ö',uuml:'ü',Auml:'Ä',Ouml:'Ö',Uuml:'Ü',szlig:'ß',amp:'&',shy:'',ndash:'–',quot:'"'};
  return html.replace(/<[^>]*>/g,' ').replace(/&(#x[\da-f]{1,6}|#\d{1,7}|[a-z]{2,6});/gi,(_,key)=>{
    if (key[0]!=='#') return entities[key] ?? ' ';
    const code = key[1].toLowerCase()==='x' ? parseInt(key.slice(2),16) : Number(key.slice(1));
    return code>0 && code<=0x10ffff ? String.fromCodePoint(code) : ' ';
  }).replace(/[\p{Cc}\p{Cf}\p{Cs}<>]/gu,' ').replace(/\s+/gu,' ').replace(/ +([.,!?])/g,'$1').trim();
}

function gasRows(html,url=reportUrl) {
  const report = extractReport(html);
  const date = report && germanDate(plain(report.stamp));
  if (!date || /<(?:script|style|template|iframe)\b|<!--/i.test(report.list))
    throw new Error('Keine lesbare datierte Gaslage');
  const sentences = [];
  for (const [,content] of report.list.matchAll(/<li\b[^>]{0,512}>([\s\S]*?)<\/li>/gi)) {
    sentences.push(...plain(content).split(/(?<!\d\.)(?<=[.!?])\s+(?=[A-ZÄÖÜ])/u));
  }
  // An old, lifted stage is frequently mentioned BEFORE the active one.
  // Only directly asserted present-tense statements qualify as a title.
  const stages = new Set(), condition = new Set(), security = new Set();
  for (const text of sentences) {
    const active = /^(?:(?:Seit dem (\d{1,2}\. [a-zä]+ 20\d\d)|Derzeit|Aktuell|In Deutschland) )?gilt (?:in Deutschland )?die\s*(Frühwarnstufe|Alarmstufe|Notfallstufe)(?: des Notfallplans Gas)?(?: in Deutschland)?\.$/i.exec(text);
    if (active && (!active[1] || (germanDate(active[1]) && germanDate(active[1]) <= date))) {
      stages.add(active[2][0].toUpperCase()+active[2].slice(1).toLowerCase());
      continue;
    }
    // Export discrete facts only. Never copy arbitrary HTML or prose into the app.
    const state = /^Die Gasversorgung(?: in Deutschland)? ist (?:derzeit |aktuell |weiterhin )?(stabil|angespannt|kritisch|gefährdet|nicht stabil)\.$/i.exec(text);
    const assured = /^Die Versorgungssicherheit(?: in Deutschland)? ist (?:derzeit |aktuell |weiterhin )?(gewährleistet|nicht gewährleistet|nicht mehr gewährleistet|gefährdet)\.$/i.exec(text);
    if (state) condition.add(state[1].toLowerCase());
    if (assured) security.add(assured[1].toLowerCase());
  }
  if ([stages,condition,security].some(s=>s.size>1) || (!stages.size && !condition.size && !security.size))
    throw new Error('Gaslage nicht eindeutig auswertbar');
  const stage = [...stages][0];
  const title = stage ? 'Notfallplan Gas · ' + stage : 'Gasversorgung · Lagebewertung';
  const facts = [];
  if (condition.size) facts.push('die Gasversorgung als '+[...condition][0]);
  if (security.size) facts.push('die Versorgungssicherheit als '+[...security][0]);
  const detail = facts.length ? 'Die Bundesnetzagentur bewertet '+facts.join(' und ')+'.' :
    'Die Bundesnetzagentur nennt diese Stufe im datierten Lagebericht. Bitte beachte dort die vollständige Einschätzung für Deutschland.';
  return [{code:'DE',country:'Deutschland',date,title,detail,url}];
}

function checkDates(rows, now, storage) {
  const today = berlin.format(now);
  if (rows.some(row=>row.date > today)) throw new Error('Gasdaten aus der Zukunft');
  // A truncated historical CSV must not be presented as a fresh update.
  // Also re-evaluate 304 hits if the upstream daily series has stopped.
  if (storage && rows.some(row=>Date.parse(today)-Date.parse(row.date)>7*day))
    throw new Error('Tägliche Gasspeicherdaten veraltet');
}

async function readBody(response,storage) {
  const type = (response.headers.get('content-type')||'').split(';')[0].trim().toLowerCase();
  const suitable = storage ? ['text/csv','application/csv','text/plain','binary/octet-stream','application/octet-stream'].includes(type) :
    ['text/html','application/xhtml+xml'].includes(type);
  if (!response.body || !suitable || Number(response.headers.get('content-length')) > 4*1024*1024) {
    await response.body?.cancel();
    throw new Error('Gasquelle liefert kein passendes Format');
  }
  const maxBytes = storage ? 2*1024*1024 : 512*1024;
  const decoder = new TextDecoder('utf-8',{fatal:true});
  let text='',size=0,nextCheck=0;
  for await (const chunk of response.body) {
    const remaining = maxBytes-size;
    text += decoder.decode(chunk.subarray(0,remaining),{stream:true});
    size+=chunk.length;
    // The BNetzA report precedes megabytes of unrelated chart markup.
    if (!storage && size>=nextCheck) {
      nextCheck=size+8192;
      if (extractReport(text)) return text;
    }
    if (size>maxBytes) throw new Error('Gasquelle überschreitet Größenlimit');
  }
  return text+decoder.decode();
}

// Only these fixed public origins are contacted. Keep validators and the
// handful of projected values per URL, never full HTTP bodies or user data.
function loader(storage,fetchImpl,now) {
  const cache = new Map();
  const urls = storage ? [csvUrl] : [reportUrl,alternateUrl];
  return async function load() {
    const signal = AbortSignal.timeout(22000);
    for (const url of urls) {
      const previous = cache.get(url);
      const headers = {'User-Agent':'RESCUE27 (https://rescue.dorfspy.de)',
        Accept:storage ? 'text/csv, application/octet-stream, binary/octet-stream, text/plain' : 'text/html'};
      if (previous?.etag) headers['If-None-Match']=previous.etag;
      if (previous?.modified) headers['If-Modified-Since']=previous.modified;
      let response;
      try {
        response = await fetchImpl(url,{headers,credentials:'omit',redirect:'manual',
          signal:storage ? signal : AbortSignal.any([signal,AbortSignal.timeout(10000)])});
      } catch {
        if (url===reportUrl && !signal.aborted) continue;
        throw new Error('Gasquelle nicht erreichbar');
      }
      if (response.status===304 && previous) {
        checkDates(previous.rows,now(),storage);
        return previous.rows;
      }
      if (response.status!==200) {
        await response.body?.cancel();
        if (url===reportUrl && [404,502,503,504].includes(response.status)) continue;
        throw new Error('Gasquelle antwortet mit HTTP '+response.status);
      }
      const text = await readBody(response,storage);
      const rows = storage ? storageRows(text) : gasRows(text,url);
      checkDates(rows,now(),storage);
      for (const row of rows) Object.freeze(row);
      Object.freeze(rows);
      cache.set(url,{rows,etag:response.headers.get('etag'),modified:response.headers.get('last-modified')});
      return rows;
    }
    throw new Error('Keine erreichbare Gasquelle');
  };
}

function createSources({fetchImpl=globalThis.fetch,now=Date.now}={}) {
  return [
    {id:'storage',kind:'storage',name:'Bundesamt für Energie (BFE) · GIE/AGSI',url:dataset,
      coverage:'energiedashboard.ch · Füllstände Gasspeicher EU. Täglich für Deutschland, EU, Österreich, Frankreich und Italien. Angezeigt wird der jeweilige Messtag. Die Veröffentlichung kann später erfolgen.',
      load:loader(true,fetchImpl,now)},
    {id:'gas',kind:'gas',name:'Bundesnetzagentur · Gasversorgung',url:reportUrl,
      coverage:'Deutschlandweite Lagebewertung zum angegebenen Berichtstag. Für die Einschätzung ist kein fester Veröffentlichungstakt ausgewiesen. Örtliche Störungen sind separat zu prüfen.',
      load:loader(false,fetchImpl,now)}
  ];
}
module.exports={sources:createSources(),createSources};
