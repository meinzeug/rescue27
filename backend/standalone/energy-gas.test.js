'use strict';

const test=require('node:test');
const assert=require('node:assert/strict');
const {sources,createSources}=require('./energy-gas');

const now=()=>Date.parse('2026-03-16T08:30:00Z');
const header='Datum,Speicherregion,Speicherstand_TWh,Lagerkapazitaet_prozent';
const core='2026-03-14,Germany,110.4,44.1\n2026-03-14,EU,620.1,54.2';
const csv=(text=core)=>'\uFEFF'+header+'\n'+text+'\n';
const assessment='Die alte Alarmstufe wurde aufgehoben. Seit dem 1. Juli 2025 gilt die<strong>Fr&uuml;hwarnstufe</strong>.';
const section=(first=assessment,second='Die Gasversorgung in Deutschland ist stabil. Die Versorgungssicherheit ist gewährleistet.',date='15. März 2026')=>
  '<html><body><a>Aktuelle Lagebewertung vom 20. Mai 2021</a><h2>Aktuelle Lagebewertung vom '+date+'</h2>\n<ul><li>'+first+'</li><li>'+second+'</li></ul>'+
  '<h2>Tägliche Daten</h2><ul><li>Derzeit gilt die Notfallstufe.</li></ul></body></html>';
const raw=(text,type='binary/octet-stream',headers={})=>new Response(text,{headers:{'Content-Type':type,...headers}});
const html=(text=section())=>raw(text,'text/html;charset=utf-8');
const use=(fetchImpl,clock=now)=>createSources({fetchImpl,now:clock});
const store=text=>use(async()=>raw(text))[0].load();
const report=text=>use(async()=>html(text))[1].load();

test('öffentliche Quellen nennen Herausgeber, Herkunft und Veröffentlichungstakt',()=>{
  assert.deepEqual(sources.map(s=>[s.id,s.kind]),[['storage','storage'],['gas','gas']]);
  assert.match(sources[0].name,/Bundesamt für Energie .*BFE.*GIE\/AGSI/);
  assert.match(sources[0].coverage,/Füllstände Gasspeicher EU.*Täglich/);
  assert.equal(new URL(sources[0].url).hostname,'opendata.swiss');
  assert.match(sources[1].name,/Bundesnetzagentur/);
  assert.match(sources[1].coverage,/Berichtstag/);
});

test('je Gebiet eigener Messtag, unsortierte Daten, EU unverändert, auch null und über 100 Prozent',async()=>{
  const text=csv(core+'\n2026-03-15,France,0,0\n2026-03-14,Austria,41.8,100.3\n2026-03-14,Italy,50,31.8\n'+
    '2026-03-12,Germany,117,45.0\n2026-03-13,EU,623.8,55.0\n2026-03-15,Elsewhere,99,77').replaceAll('\n','\r\n');
  const rows=await store(text);
  assert.deepEqual(rows.map(r=>[r.code,r.date,r.percent]),[
    ['DE','2026-03-14',44.1],['EU','2026-03-14',54.2],['AT','2026-03-14',100.3],
    ['FR','2026-03-15',0],['IT','2026-03-14',31.8]]);
  assert.match(rows[0].detail,/110,4 TWh/);
  for (const row of rows) assert.equal(row.url,sources[0].url);
});

test('BFE-Spalten werden anhand des Headernamens zugeordnet',async()=>{
  const rows=await store('Info,Lagerkapazitaet_prozent,Datum,Speicherregion,Speicherstand_TWh\n'+
    'a,35.8,2026-03-14,EU,300.2\nb,42,2026-03-16,Germany,99.9');
  assert.deepEqual(rows.map(r=>r.percent),[42,35.8]);
});

test('keine leeren, widersprüchlichen, veralteten oder erfundenen Speicherwerte',async()=>{
  for (const broken of [
    '',csv(''),csv(core.split('\n')[0]),csv(core.replace('Germany','else')),
    csv().replace('Lagerkapazitaet_prozent','Prognose'),csv().replace('2026-03-14','2026-02-29'),
    csv().replace('2026-03-14','2026-03-17'),csv().replaceAll('2026-03-14','2012-01-02'),
    csv(core+'\n2026-03-14,Germany,111.1,44.1'),csv(core+'\n2026-03-15,Germany,70'),
    ...['','-1','Infinity','1124','12x','NaN','0x12','2e1'].map(value=>csv().replace('44.1',value))
  ]) await assert.rejects(store(broken));
});

test('der datierte Bericht zählt, nicht Archivdaten oder die aufgehobene Alarmstufe',async()=>{
  const [row]=await report(section());
  assert.equal(row.code,'DE');
  assert.equal(row.date,'2026-03-15');
  assert.equal(row.title,'Notfallplan Gas · Frühwarnstufe');
  assert.match(row.detail,/als stabil und die Versorgungssicherheit als gewährleistet/);
  assert.ok(!('percent' in row));
  assert.equal(row.url,sources[1].url);
});

test('amtliche Negationen bleiben erhalten, keine Ableitung einer Stufe aus Füllwerten',async()=>{
  const [critical]=await report(section('In Deutschland gilt die Notfallstufe des Notfallplans Gas.',
    'Die Gasversorgung ist nicht stabil. Die Versorgungssicherheit ist nicht mehr gewährleistet.','16.03.2026'));
  assert.match(critical.title,/Notfallstufe/);
  assert.match(critical.detail,/nicht stabil.*nicht mehr gewährleistet/);
  const [neutral]=await report(section('Falls die Alarmstufe gilt, gelten weitere Regeln. Der Füllstand liegt unter 40 Prozent.',
    'Die Gasversorgung ist angespannt.'));
  assert.equal(neutral.title,'Gasversorgung · Lagebewertung');
  assert.match(neutral.detail,/angespannt/);
  assert.doesNotMatch(neutral.detail,/40|Alarmstufe/);
  const [stage]=await report(section('Aktuell gilt die Alarmstufe.', 'Ein anderer Text.'));
  assert.match(stage.title,/Alarmstufe/);
  assert.doesNotMatch(stage.detail,/stabil|gewährleistet|anderer Text/);
});

test('unbekannte, verdeckte, zukünftige und widersprüchliche Lageabschnitte brechen ab',async()=>{
  for(const broken of [
    section('Früher galt die Notfallstufe.','Die Gaspreise sind stabil.'),
    section('Seit dem 17. März 2026 gilt die Alarmstufe.',''),
    section('Derzeit gilt die Notfallstufe.','In Deutschland gilt die Alarmstufe.'),
    section('Die Gasversorgung ist stabil.','Die Gasversorgung ist kritisch.'),
    section().replace('15. März','31. April'),section().replace('15. März','17. März'),
    section().replace('<h2>','<h3>'),'<script>'+section()+'</script>',
    section('<script>Derzeit gilt die Alarmstufe.</script>'),'kein Bericht'
  ]) await assert.rejects(report(broken));
});

test('bedingte Abrufe verwenden nur validierte Daten und prüfen das Alter bei HTTP 304 erneut',async()=>{
  const calls=[];
  let clock=now();
  const provider=use(async(url,options)=>{
    calls.push({url,options});
    if(calls.length===1)return raw(csv(),'text/csv',{etag:'"valid"','Last-Modified':'Mon, 16 Mar 2026 07:30:00 GMT'});
    if(calls.length===2)return raw('kaputt','text/csv',{etag:'"invalid"'});
    return new Response(null,{status:304});
  },()=>clock)[0];
  const rows=await provider.load();
  await assert.rejects(provider.load());
  assert.deepEqual(await provider.load(),rows);
  assert.throws(()=>{rows[0].percent=9;},TypeError);
  clock+=8*86400000;
  await assert.rejects(provider.load(),/veraltet/);
  for(const {url,options} of calls) {
    assert.equal(url,'https://www.bfe-ogd.ch/ogd102_fuellstand_gasspeicher.csv');
    assert.equal(options.redirect,'manual');
    assert.equal(options.credentials,'omit');
    assert.ok(options.signal instanceof AbortSignal);
    assert.ok(!('Authorization' in options.headers));
  }
  assert.equal(calls[2].options.headers['If-None-Match'],'"valid"');
  assert.equal(calls[2].options.headers['If-Modified-Since'],'Mon, 16 Mar 2026 07:30:00 GMT');
});

test('nur fester Zweitlink der Behörde, keine Weiterleitungen, kein Umgehen von Abrufgrenzen',async()=>{
  const urls=[];
  const gas=use(async url=>{
    urls.push(url);
    return urls.length===1 ? new Response(null,{status:404}) : html();
  })[1];
  const [result]=await gas.load();
  assert.deepEqual(urls.map(url=>new URL(url).hostname),['www.bundesnetzagentur.de','bundesnetzagentur.de']);
  assert.equal(result.url,urls[1]);
  for(const status of [301,302,304,401,403,429]) {
    let count=0;
    const loader=use(async()=>{count++;return new Response(null,{status,headers:{Location:'https://example.com'}});})[1];
    await assert.rejects(loader.load());
    assert.equal(count,1);
  }
});

test('falscher Datentyp, ungültiges UTF-8 und übergroße Antworten scheitern unabhängig',async()=>{
  const [one,two]=use(async url=>url.endsWith('.csv') ? raw(csv(),'text/html') : html());
  const values=await Promise.allSettled([one.load(),two.load()]);
  assert.deepEqual(values.map(v=>v.status),['rejected','fulfilled']);
  await assert.rejects(store(new Uint8Array([0xff])));
  await assert.rejects(store('a'.repeat(2*1024*1024+1)),/Größenlimit/);
  await assert.rejects(report('b'.repeat(512*1024+1)),/Größenlimit/);
  await assert.rejects(use(async()=>raw(csv(),'text/csv',{'Content-Length':'9999999'}))[0].load());
});

test('gestückelte UTF-8-Daten und frühzeitiges Beenden nach vollständigem Lageabschnitt',async()=>{
  const encoded=Buffer.from(section()),offset=encoded.indexOf('ä')+1;
  let cancelled=false;
  const stream=new ReadableStream({
    start(c){c.enqueue(encoded.subarray(0,offset));c.enqueue(encoded.subarray(offset));c.enqueue(Buffer.alloc(9000,32));},
    cancel(){cancelled=true;}
  });
  const result=await use(async()=>html(stream))[1].load();
  assert.equal(result[0].date,'2026-03-15');
  assert.ok(cancelled);
});

test('optionaler Live-Abruf von BFE und Bundesnetzagentur',{skip:process.env.RESCUE27_GAS_LIVE!=='1',timeout:25000},async()=>{
  const [storage,gas]=await Promise.all(sources.map(s=>s.load()));
  assert.deepEqual(storage.map(r=>r.code),['DE','EU','AT','FR','IT']);
  assert.equal(gas.length,1);
  assert.equal(gas[0].code,'DE');
  for(const row of [...storage,...gas]){
    assert.match(row.date,/^20\d\d-\d\d-\d\d$/);
    assert.ok(row.country && row.title.length<=160 && row.detail.length<=650);
    assert.equal(new URL(row.url).protocol,'https:');
  }
  console.log(storage.map(r=>[r.code,r.date,r.percent]),gas[0].date,gas[0].title,gas[0].detail);
});
