'use strict';

// The server is the only poller. URLs are fixed here, never supplied by a
// client or taken from links of a downloaded feed for subsequent requests.
function reader(url, format, maxBytes) {
  let previous, etag, modified;
  return async () => {
    const headers = { 'User-Agent': 'RESCUE27/2.4 (https://rescue.dorfspy.de)', Accept: format };
    if (etag) headers['If-None-Match'] = etag;
    if (modified) headers['If-Modified-Since'] = modified;
    const response = await fetch(url, {headers, redirect:'error', signal:AbortSignal.timeout(20000)});
    if (response.status === 304 && previous) return previous;
    if (response.status !== 200 || Number(response.headers.get('content-length')) > maxBytes) {
      await response.body?.cancel();
      throw new Error('Datenquelle nicht verfügbar');
    }
    const chunks = [];
    let used = 0;
    for await (const bytes of response.body) {
      used += bytes.length;
      if (used > maxBytes) throw new Error('Antwort zu lang');
      chunks.push(bytes);
    }
    const body = Buffer.concat(chunks).toString('utf8');
    // Keep only successful representations, so a failed parse cannot poison a 304.
    const decoded = format === 'application/json' ? JSON.parse(body) : body;
    etag = response.headers.get('etag');
    modified = response.headers.get('last-modified');
    previous = decoded;
    return decoded;
  };
}

const countries = new Set(('AL AD AT BY BE BA BG HR CY CZ DK EE FI FR DE GR HU IS IE IT XK LV LI LT LU MT MD MC ME NL MK NO PL PT RO SM RS SK SI ES SE CH TR UA GB VA').split(' '));
const names = new Intl.DisplayNames(['de'], {type:'region'});
const de = {code:'DE',country:'Deutschland'};
function stamp(input) {
  const ms = Date.parse(input);
  if (!Number.isFinite(ms)) throw new Error('Quellenzeit fehlt');
  return ms;
}
const fmt = new Intl.DateTimeFormat('de-DE',{dateStyle:'short',timeStyle:'short',timeZone:'Europe/Berlin'});
const berlinDay = new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Berlin'});
function gridRows(body, now = Date.now()) {
  const generated = stamp(body?.generatedAt);
  if (generated < now - 60 * 60000 || generated > now + 5 * 60000 ||
      !Array.isArray(body.sources) || !Array.isArray(body.outages)) throw new Error('Betreiberübersicht veraltet');
  const groups = new Map(), active = new Map(), totals = new Map();
  for (const item of body.outages) {
    if (item?.source) totals.set(item.source, (totals.get(item.source) || 0) + 1);
  }
  for (const feed of body.sources) {
    if (!feed.enabled || !countries.has(feed.country) || typeof feed.id !== 'string') continue;
    const code = feed.country;
    if (!groups.has(code)) groups.set(code, {all:0, available:0, counts:new Set(), operators:new Set(), oldest:generated});
    const group = groups.get(code);
    group.all++;
    const time = Date.parse(feed.fetchedAt);
    if (!feed.ok || feed.stale || feed.count !== (totals.get(feed.id) || 0) ||
        !(time >= now - 60*60000 && time <= now + 5*60000)) continue;
    group.oldest = Math.min(group.oldest, time);
    group.available++;
    group.operators.add(String(feed.operators || feed.name || code).slice(0,100));
    active.set(feed.id, group);
  }
  if (!active.size) throw new Error('Keine aktuelle Betreiberquelle');
  for (const entry of body.outages) {
    const group = active.get(entry.source);
    if (!group || entry.kind !== 'unplanned' || !entry.id || groups.get(entry.country) !== group) continue;
    // Do not redistribute operator-level records, locations, causes or customer data.
    group.counts.add(entry.source + '/' + entry.id);
  }
  const rows = [];
  for (const [code, group] of groups) {
    const count = group.counts.size;
    const title = !group.available ? 'Aktuell keine verlässlichen Daten' :
      count ? (count === 1 ? 'Eine ungeplante Unterbrechung' : count + ' ungeplante Unterbrechungen') :
      'Kein Treffer in den erfassten Netzen';
    const operators = [...group.operators].join(', ');
    const when = group.available ? ' Stand ' + fmt.format(group.oldest) + ' Uhr (Berlin).' : '';
    rows.push({code,country:names.of(code),title,
      ...(group.available ? {count, date:berlinDay.format(group.oldest)} : {}),
      detail:group.available + ' von ' + group.all + ' erfassten Betreiberquellen aktuell.' + when +
        (operators ? ' ' + (operators.length > 420 ? operators.slice(0,416) + ' …' : operators) + '.' : '') +
        (code === 'DE' ? ' Regionale Abdeckung. Für deinen Ort bitte den örtlichen Netzbetreiber prüfen.' : ''),
      url:'https://powercut.io/' + code.toLowerCase() + '/'});
  }
  return rows.sort((a,b) => Number(b.code==='DE')-Number(a.code==='DE') ||
    (b.count??-1) - (a.count??-1) || a.country.localeCompare(b.country,'de'));
}

function warningRows(entries) {
  if (!Array.isArray(entries) || entries.some(v => !v || typeof v.id!=='string' || typeof v.i18nTitle?.de!=='string'))
    throw new Error('Warnungsformat unbekannt');
  const energy=/strom(?:ausf[aä]ll|abschaltung|unterbrechung|versorgung|störung|netz)|blackout|elektrizitätsversorgung|gasmangel|gasversorgung|ausfall (?:der )?energieversorgung/i;
  const rows = entries.filter(v=>!['Cancel','Test','Exercise'].includes(v.type) &&
      energy.test(v.i18nTitle.de) && !/testwarnung|probealarm|entwarnung|übungswarnung/i.test(v.i18nTitle.de))
    .sort((a,b)=>Date.parse(b.startDate)-Date.parse(a.startDate))
    .slice(0,40).map(v=>({...de, title:v.i18nTitle.de.slice(0,160),
      date:berlinDay.format(stamp(v.startDate)),
      detail:'Hinweis aus dem Bundeswarnportal. Seit ' + fmt.format(stamp(v.startDate)) +
        ' Uhr (Berlin). Bitte Wortlaut, Gebiet und Gültigkeit im Original prüfen.',
      url:'https://warnung.bund.de/meldung/' + encodeURIComponent(v.id)}));
  if (!rows.length) rows.push({...de,title:'Keine passende Energiewarnung gefunden',
    detail:'Die ausgewerteten Warntitel enthalten keinen Treffer. Örtliche Störungen sind trotzdem möglich.'});
  return rows;
}

function xmlText(value) {
  const entities = {amp:'&',lt:'<',gt:'>',quot:'"',apos:"'"};
  return value.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g,'$1').replace(/&(#x[\da-f]+|#\d+|amp|lt|gt|quot|apos);/gi,(_,key)=>{
    if (key[0]!=='#') return entities[key] || '';
    const n = key[1].toLowerCase()==='x' ? parseInt(key.slice(2),16) : Number(key.slice(1));
    return n > 0 && n<=0x10ffff ? String.fromCodePoint(n) : '';
  }).replace(/\u00ad/g,'').replace(/\s+/g,' ').trim();
}

function newsRows(xml) {
  if (!/<rss\b/i.test(xml) || !/<\/rss>/i.test(xml)) throw new Error('RSS fehlt');
  const rows = [];
  for (const part of xml.split(/<item(?:\s[^>]*)?>/i).slice(1,151)) {
    const item=part.split('</item>')[0];
    const title = xmlText(item.match(/<title>([\s\S]*?)<\/title>/i)?.[1] || '');
    const link = xmlText(item.match(/<link>([\s\S]*?)<\/link>/i)?.[1] || '');
    if (!title || !/^https?:\/\/www\.bundesnetzagentur\.de\/SharedDocs\/Pressemitteilungen\//i.test(link)) continue;
    const url = new URL(link);
    url.protocol='https:';
    const match = url.pathname.match(/\/(20\d\d)([01]\d)([0-3]\d)[_.-]/);
    const pub = Date.parse(item.match(/<pubDate>([^<]+)<\/pubDate>/i)?.[1]);
    const date = Number.isFinite(pub)?new Date(pub).toISOString().slice(0,10):match?match.slice(1).join('-'):null;
    const hasEnergy = /energie|strom|elektriz|gas|wasserstoff|netz(?:ausbau|entwicklungsplan|entgelt)|übertragungsnetz|wind(kraft| an land|energie)|solar|photovoltaik|kraftwerk|versorgungs(sicherheit|lage)|stromtrasse/i.test(title);
    rows.push({...de,title:title.slice(0,160),url:url.href,...(date?{date}:{}),hasEnergy,
      detail:'Pressemitteilung der Bundesnetzagentur. Keine örtliche Stromausfallwarnung.'});
  }
  if (!rows.length) throw new Error('Kein lesbarer RSS-Eintrag');
  const selected = rows.filter(row=>row.hasEnergy);
  if (!selected.length) return [{...de,title:'Keine neuen Energiebeiträge im aktuellen Feed',
    detail:'Weitere Themen stehen im allgemeinen Pressebereich der Bundesnetzagentur.'}];
  return selected.slice(0,12).map(({hasEnergy,...row})=>row);
}

function providers() {
  const map = reader('https://powercut.io/api/now.json','application/json',10000000);
  const warnings = reader('https://warnung.bund.de/api31/mowas/mapData.json','application/json',2000000);
  const rss = reader('https://www.bundesnetzagentur.de/SiteGlobals/Functions/RSSFeed/DE/RSSNewsfeed/RSSNewsfeed_Pressemitteilungen.xml?nn=654666','application/rss+xml, application/xml, text/xml',1000000);
  return [
    {id:'mowas',kind:'power',name:'Bundeswarnportal · MoWaS',url:'https://warnung.bund.de/',
      coverage:'Deutschlandweit nach Energiebegriffen gefilterte Warntitel. Nicht alle Ausfälle lösen eine Warnung aus. Bei Gefahr das Warnportal oder NINA prüfen.',
      load:async()=>warningRows(await warnings())},
    {id:'grid',kind:'power',name:'powercut.io · Betreiberübersicht',url:'https://powercut.io/#data-license-v1',
      coverage:'Eigene Zählung ungeplanter Ausfälle aus den aktiven europäischen Quellen. Regional begrenzt, in Deutschland derzeit München und Südhessen. Meldungen sind keine Haushaltszahlen. Quelle etwa alle zehn Minuten aktualisiert.',
      load:async()=>gridRows(await map())},
    {id:'bnetza',kind:'news',name:'Bundesnetzagentur · Presse',url:'https://www.bundesnetzagentur.de/DE/Service/RSSNewsfeed/rssnewsfeed.html',
      coverage:'Energiebezogene Titel im aktuellen RSS-Feed. Die Bundesnetzagentur veröffentlicht nach Anlass. Die Auswahl ist kein vollständiges Archiv.',
      load:async()=>newsRows(await rss())}
  ];
}
module.exports = {providers,gridRows,warningRows,newsRows};
