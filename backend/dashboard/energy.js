import { $, actions, session, esc, icon, button, pill, empty, date, view, sheet, rememberView, note } from './ui.js';

const sections = {
  power: ['Stromausfälle','zap-off'],
  storage: ['Gasspeicher','flame'],
  gas: ['Gasversorgung','activity'],
  news: ['Meldungen','notebook-tabs'],
};
const notes = {
  power: 'Die Quellen erfassen nur einen Teil der Störungen. Fehlende Meldungen schließen einen Stromausfall vor Ort nicht aus. Prüfe bei Bedarf deinen örtlichen Netzbetreiber.',
  storage: 'Füllstände gelten für den jeweiligen Messtag. Die Balken enden bei 100 %. Höhere gemeldete Werte stehen als Zahl daneben.',
  gas: 'Die Lageberichte der Behörden ordnen die Versorgung ein. Ein Speicherfüllstand allein beschreibt die Versorgungslage nicht.',
  news: 'Die Auswahl zeigt öffentliche Mitteilungen. Den vollständigen Wortlaut und mögliche Aktualisierungen findest du bei der jeweiligen Behörde.',
};
const refreshMs = 120000;
const staleMs = 300000;
const percent = n => Number(n).toLocaleString('de-DE',{maximumFractionDigits:2}) + ' %';
const text = value => typeof value === 'string' ? value.trim() : '';
const country = row => text(row.country) || text(row.code);
const codeOf = row => text(row.code).toUpperCase() || country(row);
const hasCount = row => Number.isSafeInteger(row?.count) && row.count >= 0;
const hasLevel = row => Number.isFinite(row?.percent) && row.percent >= 0;
const reading = n => n.toLocaleString('de-DE') + (n === 1 ? ' Meldung' : ' Meldungen');
const lower = value => text(value).toLocaleLowerCase('de');
const formatTime = n => n > 0 && !isNaN(new Date(n)) ? date(n) : 'Noch kein erfolgreicher Abruf';
const stamped = value => /^\d{4}-\d\d-\d\d$/.test(value || '') && !isNaN(new Date(value + 'T12:00')) ?
  date(value + 'T12:00',false) : '';
let data, timer, expiry, request, failed = false, section = 'power', query = '', filter = '';

function outdated() {
  return !data?.checkedAt || Date.now() - data.checkedAt > staleMs || failed;
}
function sourceState(s) {
  if (!s.lastSuccess) return 'Keine Daten';
  if (s.stale || outdated()) return 'Älterer Stand';
  return 'Abgerufen';
}
function link(url, label) {
  let target;
  try { target = new URL(url); } catch { return ''; }
  if (target.protocol !== 'https:' || target.username || target.password) return '';
  return `<a class="energy-link" href="${esc(target.href)}" target="_blank" rel="noopener noreferrer">
    <span>${esc(label)}</span>${icon('external-link',15)}</a>`;
}
function card(kind, code, label) {
  const count = kind === 'power', hasValue = count ? hasCount : hasLevel;
  // Coverage can overlap. Display a single named source, never sum reports.
  const choices = data.sources.filter(s => s.kind === kind && s.lastSuccess)
    .flatMap(s => s.rows.filter(r => codeOf(r) === code && hasValue(r)).map(r => ({s,r})))
    .sort((a,b)=> Number(!!a.s.stale)-Number(!!b.s.stale) || b.s.lastSuccess-a.s.lastSuccess);
  const chosen = choices[0], row = chosen?.r;
  const title = count ? 'Stromausfälle · regional' : 'Gasspeicher';
  const value = !row ? 'Keine Angabe' : count ? reading(row.count) : percent(row.percent);
  const details = [text(chosen?.s.name),stamped(row?.date)].filter(Boolean);
  return `<button type="button" class="energy-stat" data-action="energyFocus" data-id="${kind}-${code}">
    <span class="energy-eyebrow">${icon(sections[kind][1],18)} ${title} · ${esc(label)}</span>
    <strong>${esc(value)}</strong>
    <span class="energy-byline">${esc(details.join(' · ') || 'Quellen ansehen')}</span>
    ${chosen && (chosen.s.stale || outdated()) ? '<span class="energy-stale">Älterer Stand</span>' : ''}
    ${icon('chevron-right',17)}</button>`;
}
function overview() {
  return card('power','DE','DE') + card('storage','DE','DE') + card('storage','EU','EU');
}
function sourceRow(row,source,ref) {
  const name = country(row), code = text(row.code), title = text(row.title);
  const report = section === 'news' || section === 'gas' || source.id === 'mowas';
  const head = report ? title || name : name || title;
  const detail = [head !== title && title,head !== name && name,text(row.detail)].filter(Boolean);
  const measurement = stamped(row.date);
  let value = '';
  if (section === 'storage') {
    value = hasLevel(row) ? `<span class="energy-level"><b>${esc(percent(row.percent))}</b>
      <progress value="${Math.min(row.percent,100)}" max="100" aria-label="Füllstand ${esc(name)}"></progress></span>` :
      pill('Füllstand unbekannt','neutral');
  }
  if (section === 'power' && (!report || hasCount(row))) {
    value = hasCount(row) ? `<b class="energy-count">${esc(reading(row.count))}</b>` :
      pill('Anzahl unbekannt','neutral');
  }
  return `<button type="button" class="energy-row" data-action="readingDetails" data-id="${ref}">
    <span class="energy-code">${esc(code || '–')}</span>
    <span class="energy-body"><strong>${esc(head || 'Meldung')}</strong>
      ${detail.map(t=>`<span class="energy-detail">${esc(t)}</span>`).join('')}
      <span class="energy-foot">${measurement ?
        `<small>${section === 'storage' ? 'Messtag' : 'Stand'} ${esc(measurement)}</small>` : ''}
        <span class="energy-open">Details und Quelle ${icon('chevron-right',16)}</span></span>
    </span>${value ? `<span class="energy-reading">${value}</span>` : ''}</button>`;
}
function sectionSources() {
  return (data?.sources || []).filter(s=>s.kind === section);
}
function options() {
  const countries = new Map();
  for (const s of sectionSources()) for (const r of s.rows) {
    if (codeOf(r) && country(r)) countries.set(codeOf(r),country(r));
  }
  const rank = code=>code==='DE' ? 0 : code==='EU' ? 1 : 2;
  const entries = [...countries].sort(([a,x],[b,y])=>rank(a)-rank(b)||x.localeCompare(y,'de'));
  if (!countries.has(filter)) filter='';
  const el = $('#energy-country');
  const html = '<option value="">Alle Länder</option>' +
    entries.map(([code,label])=>`<option value="${esc(code)}">${esc(label)}</option>`).join('');
  if (el.innerHTML !== html) el.innerHTML = html;
  el.value = filter;
}
actions.readingDetails = ref => {
  const [s,r]=ref.split('-').map(Number);
  const source=data?.sources[s];
  const row=source?.rows[r];
  if (!row || source.kind!==section) return;
  const amount=section==='storage' ? (hasLevel(row)?percent(row.percent):'Füllstand unbekannt') :
    section==='power' && hasCount(row) ? reading(row.count) : '';
  const label=country(row);
  const when=stamped(row.date);
  const code=codeOf(row);
  sheet([sections[section][0],label].filter(Boolean).join(' · '),
    (amount?'<h2>'+esc(amount)+'</h2>':'')+
    (row.title?'<h3>'+esc(row.title)+'</h3>':'')+(row.detail?'<p class="preserve">'+esc(row.detail)+'</p>':'')+
    (when?'<p>Stand · '+esc(when)+'</p>':'')+
    '<div class="section-head"><b>'+esc(source.name)+'</b>'+pill(sourceState(source),!source.lastSuccess || source.stale || outdated()?'warn':'')+'</div>'+
    (source.lastSuccess?'<small>Quelle abgerufen · '+esc(formatTime(source.lastSuccess))+'</small>':'')+
    (source.coverage?'<p>'+esc(source.coverage)+'</p>':'')+
    (link(row.url,'Originalmeldung öffnen') || link(source.url,'Quelle öffnen'))+
    note(notes[section])+
    '<div class="actions">'+(code ? button('energyArea','Alle Einträge für '+label,'list-filter','',code) : '')+
      button('preparedness','BBK-Checkliste','list-checks')+'</div>');
};
actions.energyArea = code => {
  actions.close();
  choose(section,code);
  $('#energy-country').focus();
};
actions.preparedness = () => actions.navigate('pantry',{tab:'bbk'});
function sourcePanel(source,rows) {
  const current = source.lastSuccess && !source.stale && !outdated();
  const clock = source.lastSuccess ? `Letzter erfolgreicher Abruf · ${formatTime(source.lastSuccess)}` : 'Noch kein erfolgreicher Abruf';
  const noRows = source.lastSuccess ? 'Die Quelle liefert derzeit keine Einträge für diese Ansicht.' :
    'Aus dieser Quelle liegen noch keine Daten vor.';
  return `<section class="panel energy-source">
    <div class="section-head"><div class="grow"><h2>${esc(source.name)}</h2>
      <small>${esc(clock)}</small></div>
      ${pill(sourceState(source),current ? '' : 'warn')}</div>
    <div class="energy-coverage"><p>${esc(source.coverage)}</p>${link(source.url,'Quelle öffnen')}</div>
    ${rows.length ? rows.map(({row,ref})=>sourceRow(row,source,ref)).join('') : `<p class="energy-missing">${esc(noRows)}</p>`}
  </section>`;
}
function drawSources() {
  const sources = sectionSources(), term = lower(query);
  const html = sources.map(s => {
    const sourceIndex=data.sources.indexOf(s);
    const rows = s.rows.map((row,i)=>({row,ref:sourceIndex+'-'+i})).filter(({row:r})=>(!filter || filter===codeOf(r)) &&
      lower([r.code,r.country,r.title,r.detail].join(' ')).includes(term));
    if (!rows.length && (term || filter)) return '';
    return sourcePanel(s,rows);
  }).join('');
  $('#energy-results').innerHTML = html || (term || filter ?
    empty('Keine passenden Einträge','Versuche es mit einem anderen Land oder Suchwort.','search',
      button('energyReset','Filter zurücksetzen','rotate-ccw')) :
    empty('Noch keine Daten','Die Quellen werden beim nächsten Abruf erneut geprüft.','clock'));
}
function drawSection() {
  for (const b of document.querySelectorAll('.energy-tabs button')) {
    b.setAttribute('aria-pressed',String(b.dataset.id === section));
  }
  $('#energy-info').textContent = notes[section];
  $('#energy-query').value = query;
  options();
  drawSources();
}
function choose(kind,code='') {
  if (!Object.hasOwn(sections,kind)) return;
  section=kind; filter=code; query='';
  drawSection();
  rememberView({kind:section,country:filter});
}
actions.energyKind = kind=>choose(kind);
actions.energyReset = ()=>{choose(section);$('#energy-query').focus();};
actions.energyFocus = id=>{
  const [kind,code] = id.split('-');
  choose(kind,code);
  $('.energy-tabs [aria-pressed=true]').focus({preventScroll:true});
  $('.energy-tabs').scrollIntoView({block:'start'});
};
function drawTime() {
  const checked = data?.checkedAt ? `Serverprüfung · ${formatTime(data.checkedAt)}` : 'Noch keine Serverprüfung';
  const warning = failed ? data ? 'Abruf fehlgeschlagen. Der letzte Stand bleibt sichtbar.' :
    'Energiedaten konnten nicht geladen werden.' :
    !data?.checkedAt ? 'Erste Prüfung steht aus.' : outdated() ? 'Die Serverprüfung liegt mehr als fünf Minuten zurück.' : '';
  $('#energy-time').innerHTML = `${icon('clock',16)}<span>${esc(checked)}</span>
    <span>Automatischer Abruf alle 2 Minuten</span>`;
  $('#energy-alert').innerHTML = warning ?
    `<div class="energy-warning">${icon('triangle-alert',18)}<span class="grow">${esc(warning)}</span>
      ${button('energyRefresh','Erneut laden','refresh-cw','link')}</div>` : '';
}
function draw() {
  clearTimeout(expiry);
  if (data?.checkedAt && !outdated()) {
    const remaining = data.checkedAt + staleMs - Date.now() + 1;
    if (remaining > 0 && remaining <= staleMs + 1) expiry=setTimeout(draw,remaining);
  }
  drawTime();
  if (!data) {
    $('#energy-content').hidden = true;
    return;
  }
  $('#energy-content').hidden=false;
  $('#energy-overview').innerHTML=overview();
  drawSection();
}
function valid(value) {
  return Number.isSafeInteger(value?.checkedAt) && value.checkedAt >= 0 &&
    Array.isArray(value.sources) && value.sources.every(s=>s &&
      Object.hasOwn(sections,s.kind) && typeof s.name==='string' && Array.isArray(s.rows) &&
      s.rows.every(r=>r && typeof r==='object') && Number.isSafeInteger(s.lastSuccess) && s.lastSuccess>=0);
}
function manualResult(result) {
  const count = result.sources.filter(s=>s.stale || !s.lastSuccess).length;
  const report = count ? ` Nicht aktuell: ${count} von ${result.sources.length} Quellen.` : '';
  if (result.refreshStatus==='unavailable') return 'Keine Quellen zur Aktualisierung verfügbar.';
  if (result.refreshStatus==='recent') return 'Letzte Prüfung übernommen. Quellenabrufe beginnen frühestens im Abstand von 60 Sekunden.'+report;
  return (result.refreshStatus==='shared' ? 'Laufende Prüfung abgeschlossen.' : 'Prüfung aller Energiebereiche abgeschlossen.')+report;
}
async function load(manual=false) {
  if (request || session.page !== 'energy' || document.hidden) return;
  const active = request = new AbortController();
  const timeout = setTimeout(()=>active.abort(),manual ? 38000 : 25000);
  const refresh = $('[data-action=energyRefresh]');
  refresh.setAttribute('aria-disabled','true');
  const status = $('#energy-manual-status');
  if (manual) status.textContent = 'Alle Energiebereiche werden geprüft …';
  let manualMessage = '';
  $('#energy-page').setAttribute('aria-busy','true');
  try {
    const response = await fetch(manual ? '/api/energy/refresh' : '/api/energy', {
      method:manual ? 'POST' : 'GET', cache:'no-store', credentials:manual ? 'same-origin' : 'omit',
      ...(manual ? {headers:{'Content-Type':'application/json','X-Rescue-Client':'web','X-Rescue-User':session.user.uid},body:'{}'} : {}),
      redirect:'error', signal:active.signal,
    });
    if (manual && response.status===401 && request===active) {
      actions.expired();
      return;
    }
    if (!response.ok) {
      if (manual && response.status===429) throw new Error('cooldown');
      throw new Error();
    }
    const result = await response.json();
    if (manual && !['performed','shared','recent','unavailable'].includes(result?.refreshStatus)) throw new Error();
    if (!valid(result) || (data?.checkedAt && (!result.checkedAt || !result.sources.length))) throw new Error();
    if (request !== active) return;
    data=result; failed=false;
    if (manual) manualMessage=manualResult(result);
  } catch (error) {
    if (request !== active) return;
    if (manual) manualMessage=error.message==='cooldown'
      ? 'Zu viele Anfragen. Bitte versuche es in einer Minute erneut.'
      : 'Manuelle Aktualisierung fehlgeschlagen. Der letzte verfügbare Stand bleibt sichtbar.';
    else failed=true;
  } finally {
    clearTimeout(timeout);
    if (request === active) {
      request=null;
      $('#energy-page').removeAttribute('aria-busy');
      refresh.removeAttribute('aria-disabled');
      draw();
      if (manual) status.textContent = manualMessage;
    }
  }
}
actions.energyRefresh = () => load(true);
function resume() {
  clearInterval(timer);
  if (document.hidden || session.page !== 'energy') return;
  void load();
  timer = setInterval(load,refreshMs);
}
export function clearEnergy() {
  clearInterval(timer);
  clearTimeout(expiry);
  document.removeEventListener('visibilitychange',resume);
  request?.abort();
  request=null; data=null; failed=false;
  section='power'; query=''; filter='';
}
export function energyPage(route) {
  if (route) {
    section=Object.hasOwn(sections,route.kind)?route.kind:'power';
    filter=route.country || ''; query='';
    if (data && $('#energy-page')) drawSection();
  }
  if (!$('#energy-page')) {
    view(`<div id="energy-page">
      <header class="energy-title"><h1>Energielage</h1>
        <div class="actions"><p>Deutschland und Europa</p>${button('energyRefresh','Alle Daten aktualisieren','refresh-cw')}${button('preparedness','BBK-Checkliste','list-checks','link')}</div></header>
      <div id="energy-manual-status" role="status" class="energy-manual-status"></div>
      <div id="energy-time" class="energy-time" role="status">${icon('clock',16)} Energiedaten werden geladen …</div>
      <div id="energy-alert" role="status"></div>
      <div id="energy-content" hidden>
        <div id="energy-overview" class="energy-overview"></div>
        <div class="energy-tabs" role="group" aria-label="Bereich der Energielage">
          ${Object.entries(sections).map(([id,[label,glyph]])=>button('energyKind',label,glyph,'',id)).join('')}
        </div>
        <section class="panel energy-filter">
          <div class="filters">
            <label class="search">${icon('search')}<input id="energy-query" type="search" maxlength="160" placeholder="Land oder Meldung suchen" aria-label="Land oder Meldung suchen"></label>
            <label class="filter"><span class="sr">Land</span><select id="energy-country"></select></label>
          </div>
          <div class="energy-context">${icon('info',17)}<p id="energy-info"></p></div>
        </section>
        <div id="energy-results"></div>
      </div>
    </div>`);
    $('#energy-query').addEventListener('input',e=>{query=e.target.value;drawSources();});
    $('#energy-country').addEventListener('change',e=>{filter=e.target.value;rememberView({kind:section,country:filter});drawSources();});
    document.addEventListener('visibilitychange',resume);
  }
  resume();
}
