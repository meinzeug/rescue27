import { $, actions, rpc, esc, icon, button, tool, field, input, select, note, pill, row, tile,
  heading, panel, empty, fmt, date, view, sheet, close, toast, confirmAction, ApiError } from './ui.js';
import { createChecklist } from './bbk.js';

const M = window.Model;
const S = window.SUPPLIES;
const categories = {Essen:'utensils', Wasser:'droplet', Ausrüstung:'backpack', Hygiene:'hand-heart',
  Gesundheit:'briefcase-medical', Gekocht:'cooking-pot'};
const units = {Stück:'Stück', Packungen:'Packung', Flaschen:'Flasche', Gläser:'Glas', Dosen:'Dose',
  Portionen:'Portion', Sets:'Set', Rollen:'Rolle', Päckchen:'Päckchen'};
const amount = (qty,unit) => Number(qty).toLocaleString('de-DE',{maximumFractionDigits:3}) + ' ' + (qty === 1 ? units[unit] || unit : unit);
const people = n => n + (n === 1 ? ' Person' : ' Personen');
const days = n => fmt(n) + (n === 1 ? ' Tag' : ' Tage');
const short = iso => date(iso + 'T12:00',false);
const info = item => M.products[item.product] || item;
const glyph = p => tile(categories[p.category] || 'package', p.category === 'Essen' ? 'orange' : p.category === 'Wasser' ? 'blue' : '');
const due = item => item.date && item.date <= M.offset(M.localDate(),3);
const find = id => state.stock.find(item => item.id === id);
let state, version, updatedAt, pending, tab, week, filter, search;
const checklist = createChecklist(() => state, change, amount);

export function clearPantry() {
  state = version = pending = updatedAt = week = null;
  checklist.reset();
  tab = 'stock'; filter = ''; search = '';
}
function read(packet) {
  if (!Number.isInteger(packet.version) || (!packet.state && packet.version) ||
      (packet.state && !Array.isArray(packet.state.stock))) {
    throw new ApiError('Vorratsdaten konnten nicht gelesen werden. Bitte aktualisiere die Seite.');
  }
  state = {...M.fresh(), ...packet.state};
  version = packet.version;
  updatedAt = packet.updatedAt;
  week ||= M.currentWeek(state);
}
export async function pantryPage() {
  read(await rpc('pantryGet'));
  render();
}
function snapshot(s) {
  return `${people(s.people)} · ${days(s.days)} als Ziel · ${s.stock.length} Einträge · ${s.cart.length} auf der Liste`;
}
async function put(next, baseVersion, message) {
  let packet;
  try {
    packet = await rpc('pantryPut',{state:next, baseVersion, operationId:crypto.randomUUID()});
  } catch (e) {
    if (e.code !== 'aborted') throw e;
    const remote = await rpc('pantryGet');
    pending = {next,remote};
    sheet('Zwei unterschiedliche Stände', `<p>Seit dem Laden wurden deine Vorräte an anderer Stelle geändert. Noch ist nichts überschrieben.</p>
      <div class="box"><h3>Server · ${esc(date(remote.updatedAt))}</h3><p>${esc(snapshot(remote.state || M.fresh()))}</p>
      ${button('takeRemote','Serverstand laden','refresh-cw')}</div>
      <div class="box"><h3>Dein Entwurf in diesem Fenster</h3><p>${esc(snapshot(next))}</p>
      ${button('takeLocal','Entwurf übernehmen','save')}</div>
      ${note('Die Auswahl gilt für den gesamten Haushalt einschließlich Einkaufslisten, Rezepten und Einstellungen. Es gibt keine automatische Zusammenführung.','triangle-alert')}`);
    return;
  }
  read(packet);
  pending = null;
  close();
  render();
  toast(message);
}
function change(edit, message = 'Vorrat aktualisiert.') {
  const draft = structuredClone(state);
  edit(draft);
  return put(draft,version,message);
}
actions.takeRemote = () => {
  read(pending.remote); pending = null; close(); render(); toast('Serverstand geladen.');
};
actions.takeLocal = () => confirmAction('Serverstand ersetzen?',
  'Dein vollständiger Entwurf ersetzt den zuletzt angezeigten Serverstand. Die dortigen Änderungen gehen verloren.',
  'Serverstand ersetzen',() => put(pending.next,pending.remote.version,'Entwurf gespeichert.'),true);

function metric(label, iconName, text, total, value, max, tone = '') {
  return `<div class="metric"><div class="inline">${tile(iconName,tone)}<h3>${esc(label)}</h3></div>
    <div><b>${esc(text)}</b> <small>${esc(total)}</small></div>
    <progress aria-label="${esc(label)}" max="${max}" value="${Math.min(value,max)}"></progress></div>`;
}
function render() {
  const s = M.summary(state);
  const links = button('goals',people(state.people),'users-round') + button('stockAdd','Einlagern','plus','primary');
  const tabs = {stock:'Bestand',week:'Vier-Wochen-Plan',cart:'Einkaufsliste',bbk:'BBK-Checkliste'};
  view(heading('Mein Vorrat',updatedAt ? 'Zuletzt gespeichert am ' + date(updatedAt) : 'Richte deinen Haushalt ein und zähle, was bereits da ist.',links) +
    `<section class="summary"><div class="hero-copy"><span class="overline">Reichweite ohne Strom</span>
      <div class="number"><strong>${fmt(s.days)}</strong> von ${esc(fmt(state.days))} Tagen</div>
      <progress aria-label="Vorratsziel" max="${Number(state.days)}" value="${Math.min(s.days,state.days)}"></progress>
      ${button('calculation','So wird gerechnet','info','link')}</div>
      <div class="art"><img src="/pantry.webp" alt="" width="840" height="560"></div></section>
    <section class="metrics">
      ${metric('Trinkwasser','droplet',fmt(s.liters)+' l','von '+fmt(s.waterGoal)+' l',s.liters,s.waterGoal,'blue')}
      ${metric('Essen','utensils',days(s.foodDays),'von '+days(state.days),s.kcal,s.energyGoal,'orange')}
      ${metric('Ausstattung','backpack',s.ready+' von '+s.equipment,'Zielen',s.ready,s.equipment)}
    </section>
    <div class="tabs pantry-tabs">${Object.entries(tabs).map(([id,t]) => button('pantryTab',t,'',tab===id?'active':'',id)).join('')}</div>
    <div id="tab"></div>`);
  renderTab();
}
actions.pantryTab = key => { tab = key; render(); };
function renderTab() {
  if (tab === 'week') return plan();
  if (tab === 'cart') return cart();
  if (tab === 'bbk') return checklist.render();
  const dueCount = state.stock.filter(due).length;
  $('#tab').innerHTML = panel('Im Haushalt',`
    <div class="filters"><label class="search">${icon('search')}${input('search',search,'type="search" aria-label="Im Vorrat suchen" placeholder="Im Vorrat suchen" maxlength="120"')}</label>
    <label class="filter"><span class="sr">Kategorie</span>${select('category',{'':'Alle Kategorien',due:'Jetzt prüfen (' + dueCount + ')', ...Object.fromEntries(Object.keys(categories).map(k=>[k,k]))},filter)}</label></div>
    <div id="items"></div>`,button('goals','Ziel ändern','goal','link'));
  $('#tab [name=search]').addEventListener('input',e => {search = e.target.value; renderRows();});
  $('#tab [name=category]').addEventListener('change',e => {filter = e.target.value; renderRows();});
  renderRows();
}
function renderRows() {
  const rows = state.stock.filter(item => {
    const p = info(item);
    const matches = !filter || (filter === 'due' ? due(item) : p.category === filter);
    return matches && [p.name,p.category,p.pack,item.place].join(' ').toLocaleLowerCase('de').includes(search.trim().toLocaleLowerCase('de'));
  }).sort((a,b) => (a.date || '9999').localeCompare(b.date || '9999'));
  $('#items').innerHTML = rows.map(item => {
    const p = info(item);
    const label = [p.category,p.pack,item.place].filter(Boolean).join(' · ');
    const when = item.date && [short(item.date),item.checkTime].filter(Boolean).join(' ');
    return row(glyph(p),p.name,label,
      `<strong>${esc(amount(item.qty,p.unit))}</strong>` + tool('stockEdit','Bearbeiten · ' + p.name,'pencil',item.id),
      when ? pill((M.expired(item) ? 'Frist überschritten · ' : 'Prüfen am ') + when,due(item) ? 'warn' : 'neutral') : '');
  }).join('') || (state.stock.length ? empty('Nichts gefunden','Ändere die Suche oder die Kategorie.','search') :
    empty('Dein erster Eintrag','Zum Start kannst du zum Beispiel deine Wasserflaschen zählen.','package-open',button('stockAdd','Einlagern','plus')));
}

actions.goals = () => sheet('Dein Haushalt',`
  <div class="pair">${field('Personen',select('people',Array.from({length:12},(_,i)=>i+1),state.people))}
  ${field('Ziel in Tagen',select('days',[7,10,14,30,60,90],state.days))}</div>
  ${field('Start des Vier-Wochen-Plans',input('start',state.start,'type="date" min="2000-01-01" max="'+M.localDate()+'" required'))}
  ${field('Bevorzugter Markt',select('market',Object.keys(M.markets),state.market))}
  ${note('Bei einer anderen Haushaltsgröße werden die Portionsvorgaben für deine Rezepte neu berechnet. Deine Vorräte bleiben erhalten.')}`,
  data => change(d => {
    if (d.people !== +data.people) d.servings = {};
    Object.assign(d,{people:+data.people,days:+data.days,market:data.market,start:data.start});
    week = M.currentWeek(d);
  },'Haushalt gespeichert.'));
actions.calculation = () => {
  const s = M.summary(state);
  sheet('Deine Reichweite',`<p>Für ${people(state.people)} reicht das Trinkwasser rechnerisch ${days(s.waterDays)}, das Essen ${days(s.foodDays)}. Der kleinere Wert zählt.</p>
    <p>Wir rechnen pro Person und Tag mit 2 Litern Trinkwasser einschließlich Kochwasser und 2.200 kcal. Für Essen zählen nur ungekühlt haltbare, direkt essbare Vorräte im Regal. Einträge mit überschrittener Frist fallen heraus.</p>
    <p>Die Ausstattung zählt erreichte Mengen aus dem Katalog für Hygiene, Gesundheit und Ausrüstung.</p>
    ${note('Die Schätzung orientiert sich an Erwachsenen. Prüfe den tatsächlichen Bedarf deines Haushalts, auch für Kinder, Tiere und persönliche Medikamente.')}`);
};
actions.stockAdd = () => {
  sheet('Vorrat einlagern',button('stockCustom','Eigenen Artikel erfassen','plus','primary') +
    `<label class="search">${icon('search')}${input('query','','type="search" aria-label="Artikel suchen" placeholder="Katalog durchsuchen"')}</label><div id="catalog"></div>`);
  const draw = query => {
    $('#catalog').innerHTML = S.products.filter(p => (p.name+' '+p.category).toLowerCase().includes(query.toLowerCase()))
      .map(p => `<button class="pick" type="button" data-action="stockProduct" data-id="${esc(p.id)}">${glyph(p)}
        <span class="grow"><b>${esc(p.name)}</b><small>${esc(p.pack)}</small></span>${icon('chevron-right')}</button>`).join('')
      || '<p>Kein passender Artikel im Katalog.</p>';
  };
  draw('');
  $('#sheet [name=query]').addEventListener('input',e => draw(e.target.value));
};
actions.stockProduct = product => edit({product,qty:1});
actions.stockCustom = () => edit({category:'Essen',unit:'Stück',qty:1});
actions.stockEdit = id => edit(find(id));
function customFields(category, item) {
  if (category === 'Wasser') return field('Liter Trinkwasser je Einheit',input('liters',item.liters || 1,'type="number" step="0.01" min="0.01" max="1000" required'));
  if (category !== 'Essen') return note('Die Wochenziele für Ausstattung berücksichtigen nur Katalogartikel.');
  return field('Lagerung',select('place',{Regal:'Ungekühlt haltbar und direkt essbar',Kochvorrat:'Kochvorrat oder ungeprüft',Kühlschrank:'Kühlschrank',Gefrierfach:'Gefrierfach'},item.place || 'Kochvorrat')) +
    field('kcal je Einheit laut Etikett',input('kcal',item.kcal ?? '','type="number" min="0" max="99999" placeholder="0, wenn unbekannt" required')) +
    note('Nur direkt essbare, ungekühlt haltbare Lebensmittel zählen zur Reichweite. Unsicher eingekochte Gläser nicht eintragen oder probieren.');
}
function edit(item) {
  const custom = !item.product && !item.recipe, p = info(item);
  const fixed = item.recipe ? note('Gekocht am ' + short(item.created) + ' · ' + item.place + '. Prüftermin ' + short(item.date) + ' ' + (item.checkTime || '') + '. Die Frist bleibt unverändert.','clock') : '';
  sheet(item.id ? 'Eintrag bearbeiten' : 'Einlagern',`
    ${custom ? field('Bezeichnung',input('name',item.name,'required maxlength="80" pattern=".*\\S.*"')) +
      field('Kategorie',select('category',Object.keys(categories).filter(k=>k!=='Gekocht'),item.category)) +
      '<div id="customFields" class="stack">'+customFields(item.category,item)+'</div>'
      : `<div class="inline">${glyph(p)}<div><h3>${esc(p.name)}</h3><small>${esc(p.pack || item.place)}</small></div></div>`}
    <div class="pair">${field('Menge',input('qty',item.qty,custom?'type="number" min="0.001" step="0.001" max="999999" required':'type="number" min="1" max="99999" required'))}
    ${field('Einheit',custom ? input('unit',item.unit,'list="stockUnits" maxlength="40" pattern=".*\\S.*" required autocomplete="off"')+'<datalist id="stockUnits">'+[...Object.keys(units),'kg','g','l','ml','Paar'].map(unit=>'<option value="'+esc(unit)+'"></option>').join('')+'</datalist>' : input('unit',p.unit,'readonly'))}</div>
    ${fixed || field('Prüfdatum (optional)',input('date',item.date,'type="date" min="1900-01-01" max="9999-12-31"'))}
    ${p.hint ? note(p.hint) : ''}
    ${item.id ? '<div class="actions">'+(item.qty>=1?button('takeOne','1 entnehmen','minus','',item.id):'')+button('removeStock','Löschen','trash-2','link destructive',item.id)+'</div>' : ''}`,
    data => change(d => {
      const r = item.id ? d.stock.find(r=>r.id===item.id) : {...item,id:M.uid(),place:'Regal'};
      r.qty = Number(data.qty);
      if (!r.recipe) r.date = data.date || '';
      if (custom) Object.assign(r,{name:data.name,category:data.category,place:data.place || 'Regal',unit:data.unit,kcal:+data.kcal || 0,liters:+data.liters || 0});
      if (!item.id) d.stock.push(r);
      filter = search = ''; tab = 'stock';
    }),item.id ? 'Speichern' : 'Einlagern');
  if (custom) $('#sheet [name=category]').addEventListener('change',e => {
    $('#customFields').innerHTML = customFields(e.target.value,e.target.value===item.category ? item : {});
  });
}
actions.takeOne = id => change(d => {
  const i = d.stock.findIndex(r=>r.id===id);
  d.stock[i].qty = +(d.stock[i].qty-1).toFixed(3);
  if (d.stock[i].qty <= 0) d.stock.splice(i,1);
},'Eine Einheit entnommen.');
actions.removeStock = id => confirmAction('Eintrag löschen?',info(find(id)).name + ' vollständig aus deinem Vorrat entfernen?',
  'Löschen', () => change(d=>{ d.stock=d.stock.filter(r=>r.id!==id); },'Eintrag gelöscht.'),true);

function plan() {
  const details = S.weeks[week-1], stage = M.plan(state,week);
  const shopping = stage.rows.filter(r=>r.buy);
  $('#tab').innerHTML = panel(details.title,
    `<p>${esc(details.description)}</p><div class="tabs weeks">${[1,2,3,4].map(n=>button('week','Woche '+n,'',week===n?'active':'',n)).join('')}</div>
      ${stage.tasks.map(t=>row(tile(state.done[t.id] ? 'circle-check':'list-checks'),t.title,t.detail,
          button('toggleTask',state.done[t.id] ? 'Erledigt' : 'Abhaken','check',state.done[t.id] ? 'soft' : '',t.id))).join('')}`,
    pill(stage.complete + ' von ' + stage.total + ' Zielen')) +
    panel('Noch einzukaufen',`<p>Beispielmengen bis Ende der Woche. Vorräte und Artikel auf deiner Liste sind bereits abgezogen.</p>
      ${shopping.map(({p,buy})=>row(glyph(p),p.name,p.pack,`<b>${esc(amount(buy,p.unit))}</b>`)).join('') || note('Alle fehlenden Artikel stehen bereits auf der Liste oder sind im Vorrat.','check')}`,
    shopping.length ? button('planAdd','Zur Einkaufsliste','list-plus','primary') : '');
}
actions.week = n => { week = Number(n); plan(); };
actions.toggleTask = id => change(d=>{d.done[id]=!d.done[id];},'Wochenplan aktualisiert.');
actions.planAdd = () => sheet('Einkauf planen',field('Markt',select('market',Object.keys(M.markets),state.market))+
  note('Packungsgrößen und Sortiment können je Filiale abweichen. Die Liste zeigt keine Live-Verfügbarkeit.'),
  ({market})=>change(d=>{M.addPlan(d,week,market);tab='cart';},'Einkaufsliste aktualisiert.'),'Fehlende Artikel hinzufügen');
function cart() {
  const checked = state.cart.filter(r=>r.checked).length;
  $('#tab').innerHTML = panel('Einkaufsliste',Object.keys(M.markets).map(market=>{
    const rows = state.cart.filter(r=>r.market===market);
    if (!rows.length) return '';
    return `<h3 class="group">${esc(market)}</h3>` + rows.map(r=>row(tile(r.checked?'circle-check':'shopping-basket'),r.name,
      [amount(r.qty,r.unit),r.pack,r.bbk && 'BBK-Checkliste'].filter(Boolean).join(' · '),
      button('cartCheck',r.checked?'Gekauft':'Abhaken','check',r.checked?'soft':'',r.id) +
      tool('cartRemove','Von der Liste entfernen · '+r.name,'trash-2',r.id))).join('');
  }).join('') || empty('Die Liste ist leer','Im Vier-Wochen-Plan kannst du fehlende Artikel übernehmen.','shopping-basket',button('pantryTab','Zum Plan','arrow-right','','week')),
  checked ? button('cartFinish','Einkauf abschließen','package-check','primary') : '');
}
actions.cartCheck = id => change(d=>{const r=d.cart.find(x=>x.id===id);r.checked=!r.checked;},'Einkaufsliste aktualisiert.');
actions.cartRemove = id => confirmAction('Von der Liste entfernen?',state.cart.find(r=>r.id===id).name+' aus der Einkaufsliste löschen?','Entfernen',
  ()=>change(d=>{d.cart=d.cart.filter(r=>r.id!==id);},'Artikel entfernt.'),true);
actions.cartFinish = () => {
  const checkFood = state.cart.some(r=>r.checked && r.bbk && checklist.isFood(r.bbk));
  confirmAction('Einkauf abschließen?',
    'Für alle Märkte werden abgehakte Katalogartikel und Artikel der BBK-Checkliste eingelagert. Andere abgehakte freie Artikel und Rezeptzutaten verschwinden von der Liste.' +
    (checkFood ? ' Prüfe bei neuen Kochvorräten die Lagerung und kcal im Bestand.' : ' Prüfe anschließend Menge und Datum.'),
    'Einkauf übernehmen',()=>change(d=>{M.checkout(d,'Alle');tab='stock';filter=search='';},'Einkauf abgeschlossen.'));
};
