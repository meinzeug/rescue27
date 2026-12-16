import { $, actions, rpc, esc, icon, button, tool, field, input, select, note, pill, row, tile,
  heading, panel, empty, fmt, date, view, sheet, close, toast, confirmAction, rememberView, ApiError } from './ui.js';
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
const money = new Intl.NumberFormat('de-DE',{style:'currency',currency:'EUR'});
const priceKey = (row,market=row.market)=>market+'|'+(row.product||row.id);
const cost = row=>{
  const price=state.prices[priceKey(row)];
  return Number.isFinite(price)?money.format(price*(row.product?row.qty:1)):'';
};
const due = item => item.date && item.date <= M.offset(M.localDate(),3);
const find = id => state.stock.find(item => item.id === id);
let state, version, updatedAt, pending, tab, week, filter, search;
let cartSearch='', marketFilter='', cartStatus='', planMode='buy';
const basket = ['Ausrüstung','Hygiene','Gesundheit'];
const tabNames = {stock:'Bestand',week:'Vier-Wochen-Plan',cart:'Einkaufsliste',bbk:'BBK-Checkliste'};
const checklist = createChecklist(() => state, change, amount);

export function clearPantry() {
  state = version = pending = updatedAt = week = null;
  checklist.reset();
  tab = 'stock'; filter = search = cartSearch = marketFilter = cartStatus = ''; planMode='buy';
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
export async function pantryPage(options = {}) {
  read(await rpc('pantryGet'));
  if (options.tab || options.filter || !tab) {
    tab=Object.hasOwn(tabNames,options.tab)?options.tab:'stock';
    filter=Object.hasOwn(categories,options.filter) || ['due','equipment'].includes(options.filter) ? options.filter : '';
    search=cartSearch=marketFilter=cartStatus='';
    planMode='buy';
  }
  if ([1,2,3,4].includes(+options.week)) week=+options.week;
  render();
}
function remember(replace=false) {
  rememberView({tab,...(tab==='stock' && filter ? {filter}:{}),...(tab==='week'?{week}:{})},replace);
}
function reveal() {
  const panel=$('#tab');
  panel.focus({preventScroll:true});
  if (panel.getBoundingClientRect().top>window.innerHeight*0.55 || panel.getBoundingClientRect().top<0)
    $('.pantry-tabs').scrollIntoView({block:'start'});
}
function jump(next,category='',query='') {
  if ($('#sheet').open) close();
  tab=next;
  if (next==='stock') {filter=category; search=query;}
  if (next==='cart') {cartSearch=query; marketFilter=cartStatus='';}
  if (next==='week') planMode='buy';
  remember(); render(); reveal();
}
actions.stockFocus = category=>jump('stock',category);
actions.stockMatch = name=>jump('stock','',name);
actions.cartMatch = name=>jump('cart','',name);
actions.bbkMatch = name=>{checklist.search(name);jump('bbk');};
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
  remember(true); render();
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

function metric(key, label, iconName, text, total, value, max, tone = '') {
  return `<button type="button" class="metric stock-metric" data-action="stockFocus" data-id="${key}">
    <span class="inline">${tile(iconName,tone)}<span class="stock-label">${esc(label)}</span>${icon('chevron-right',17)}</span>
    <span><b>${esc(text)}</b> <small>${esc(total)}</small></span>
    <progress aria-label="${esc(label)}" max="${max}" value="${Math.min(value,max)}"></progress></button>`;
}
function render() {
  const s = M.summary(state);
  const links = button('goals',people(state.people),'users-round') + button('stockAdd','Einlagern','plus','primary');
  const tabs = {...tabNames,cart:'Einkaufsliste ('+state.cart.length+')'};
  view(heading('Mein Vorrat',updatedAt ? 'Zuletzt gespeichert am ' + date(updatedAt) : 'Richte deinen Haushalt ein und zähle, was bereits da ist.',links) +
    `<section class="summary"><div class="hero-copy"><span class="overline">Reichweite ohne Strom</span>
      <button type="button" class="number stock-range" data-action="calculation"><strong>${fmt(s.days)}</strong> von ${esc(fmt(state.days))} Tagen ${icon('chevron-right',18)}</button>
      <progress aria-label="Vorratsziel" max="${Number(state.days)}" value="${Math.min(s.days,state.days)}"></progress>
      ${button('calculation','So wird gerechnet','info','link')}</div>
      <div class="art"><img src="/pantry.webp" alt="" width="840" height="560"></div></section>
    <section class="metrics">
      ${metric('Wasser','Trinkwasser','droplet',fmt(s.liters)+' l','von '+fmt(s.waterGoal)+' l',s.liters,s.waterGoal,'blue')}
      ${metric('Essen','Essen','utensils',days(s.foodDays),'von '+days(state.days),s.kcal,s.energyGoal,'orange')}
      ${metric('equipment','Ausstattung','backpack',s.ready+' von '+s.equipment,'Zielen',s.ready,s.equipment)}
    </section>
    <div class="tabs pantry-tabs">${Object.entries(tabs).map(([id,t]) => button('pantryTab',t,'',tab===id?'active':'',id)).join('')}</div>
    <div id="tab" tabindex="-1"></div>`);
  $('.pantry-tabs .active')?.setAttribute('aria-current','page');
  renderTab();
}
actions.pantryTab = key => jump(key);
function insight() {
  const s=M.summary(state);
  if (!['Essen','Wasser','equipment'].includes(filter)) return '';
  const water=filter==='Wasser', food=filter==='Essen';
  const unit=water?' l':food?' kcal':' Ziele';
  const total=water?s.liters:food?s.kcal:s.ready, goal=water?s.waterGoal:food?s.energyGoal:s.equipment;
  const gap=Math.max(0,goal-total);
  const title=fmt(total)+' von '+fmt(goal)+unit;
  const text=water?'Mit dem vorhandenen Trinkwasser kommt ihr '+days(s.waterDays)+' aus.':
    food?'Nur direkt essbares Essen im Regal zählt. Kühlware und abgelaufene Einträge zählen nicht mit.':
    'Für die Ziele zählen Katalogartikel aus Ausrüstung, Hygiene und Gesundheit.';
  return `<div class="stock-insight"><div><b>${esc(title)}</b><small>${gap?'Noch offen · '+esc(fmt(gap)+unit):'Ziel erreicht'} · ${esc(text)}</small></div>
    <div class="actions">${button('stockFinal','Zielmengen prüfen','list-checks','soft')}${button(water?'stockProduct':'stockAdd','Einlagern','plus','',water?'water':'')}</div></div>`;
}
actions.stockFinal=()=>{week=4;jump('week'); planMode='all'; plan();};
function renderTab() {
  if (tab === 'week') return plan();
  if (tab === 'cart') return cart();
  if (tab === 'bbk') return checklist.render();
  const dueCount = state.stock.filter(due).length;
  $('#tab').innerHTML = panel('Im Haushalt',`
    ${insight()}
    <div class="stock-shortcuts">${dueCount ? button('stockFocus','Jetzt prüfen ('+dueCount+')','clock',filter==='due'?'soft':'link','due'):''}
      ${button('pantryTab','Geplante Einkäufe ('+state.cart.length+')','shopping-basket','link','cart')}
      ${button('navigate','Familie','house','link','family')}</div>
    <div class="filters"><label class="search">${icon('search')}${input('search',search,'type="search" aria-label="Im Vorrat suchen" placeholder="Im Vorrat suchen" maxlength="120"')}</label>
    <label class="filter"><span class="sr">Kategorie</span>${select('category',{'':'Alle Kategorien',due:'Jetzt prüfen (' + dueCount + ')',equipment:'Gesamte Ausstattung', ...Object.fromEntries(Object.keys(categories).map(k=>[k,k]))},filter)}</label></div>
    <div id="items"></div>`,button('goals','Ziel ändern','goal','link'));
  $('#tab [name=search]').addEventListener('input',e => {search = e.target.value; renderRows();});
  $('#tab [name=category]').addEventListener('change',e => {filter = e.target.value; remember(); renderTab(); $('#tab [name=category]').focus({preventScroll:true});});
  renderRows();
}
function renderRows() {
  const rows = state.stock.filter(item => {
    const p = info(item);
    const matches = !filter || (filter === 'due' ? due(item) : filter==='equipment' ? basket.includes(p.category) : p.category === filter);
    return matches && [p.name,p.category,p.pack,item.place].join(' ').replace(/\s+/gu,' ').toLocaleLowerCase('de').includes(search.trim().replace(/\s+/gu,' ').toLocaleLowerCase('de'));
  }).sort((a,b) => (a.date || '9999').localeCompare(b.date || '9999'));
  $('#items').innerHTML = rows.map(item => {
    const p = info(item);
    const label = [p.category,p.pack,item.place].filter(Boolean).join(' · ');
    const when = item.date && [short(item.date),item.checkTime].filter(Boolean).join(' ');
    return `<button class="pick stock-pick" type="button" data-action="stockEdit" data-id="${esc(item.id)}">
      ${glyph(p)}<span class="grow"><b>${esc(p.name)}</b><small>${esc(label)}</small>
      ${when ? pill((M.expired(item) ? 'Frist überschritten · ' : 'Prüfen am ') + when,due(item) ? 'warn' : 'neutral') : ''}</span>
      <strong>${esc(amount(item.qty,p.unit))}</strong>${icon('pencil',17)}</button>`;
  }).join('') || (state.stock.length ? empty('Keine passenden Einträge','Prüfe den Filter oder ergänze deinen Vorrat.','search',button('stockFocus','Alle anzeigen','rotate-ccw')) :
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
    <div class="actions">${button('stockFocus','Trinkwasser','droplet','soft','Wasser')}${button('stockFocus','Essen','utensils','soft','Essen')}${button('goals','Ziel anpassen','goal')}${button('pantryTab','Zum Wochenplan','arrow-right','link','week')}</div>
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
    ${item.id && item.product ? button('planEntry','Ziel, Bestand und Einkauf ansehen','list-checks','link',item.product) : ''}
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
  const details=S.weeks[week-1], stage=M.plan(state,week);
  const gates={buy:r=>r.buy>0,pending:r=>r.pending>0,ready:r=>!r.need,all:()=>true};
  const titles={buy:'Noch offen',pending:'Geplant',ready:'Gedeckt',all:'Alle Ziele'};
  const shopping=stage.rows.filter(gates.buy);
  const rows=stage.rows.filter(gates[planMode]).map(({p,buy,pending,need,want,have})=>{
    const status=buy?'Fehlen · '+amount(buy,p.unit):need?'Auf der Liste':'Gedeckt';
    const total=p.liters ? fmt(M.summary(state).liters)+' l vorhanden' : fmt(have)+' von '+amount(want,p.unit);
    return `<button type="button" class="pick stock-pick" data-action="planEntry" data-id="${esc(p.id)}">
      ${glyph(p)}<span class="grow"><b>${esc(p.name)}</b><small>${esc([p.pack,total,pending?fmt(pending)+' geplant':''].filter(Boolean).join(' · '))}</small></span>
      ${pill(status,buy?'warn':need?'neutral':'')}${icon('chevron-right',17)}</button>`;
  }).join('');
  $('#tab').innerHTML=panel(details.title,
    `<div class="tabs weeks">${[1,2,3,4].map(n=>button('week','Woche '+n,'',week===n?'active':'',n)).join('')}</div>
    <p>${esc(details.description)}</p>
    ${stage.tasks.map(t=>row(tile(state.done[t.id]?'circle-check':'list-checks'),t.title,t.detail,
      button('toggleTask',state.done[t.id]?'Erledigt':'Abhaken','check',state.done[t.id]?'soft':'',t.id))).join('')}`,
    button('planFilter',stage.complete+' von '+stage.total+' Zielen','goal','link','all'))+
    panel('Einkauf bis Woche '+week,`
      <div class="stock-switch">${Object.entries(titles).map(([key,title])=>button('planFilter',title+' ('+stage.rows.filter(gates[key]).length+')','',planMode===key?'soft':'',key)).join('')}</div>
      <small>Vorrat und geplante Einkäufe sind abgezogen. Wähle einen Artikel für die Einzelmengen.</small>
      ${rows || empty('Keine Artikel in dieser Auswahl','Schau dir alle Ziele oder die Einkaufsliste an.','list-checks',
      button('planFilter','Alle Ziele','','','all')+button('pantryTab','Zur Liste','shopping-basket','link','cart'))}`,
      shopping.length ? button('planAdd','Alle offenen Artikel planen','list-plus','primary') : button('pantryTab','Zur Liste','shopping-basket','','cart'));
  $('.weeks .active')?.setAttribute('aria-current','step');
  $('.stock-switch .soft')?.setAttribute('aria-pressed','true');
}
actions.week=n=>{week=Number(n); remember(); plan(); $('.weeks .active')?.focus({preventScroll:true});};
actions.planFilter=mode=>{planMode=mode;plan();$('.stock-switch .soft')?.focus();};
actions.toggleTask=id=>change(d=>{d.done[id]=!d.done[id];},'Wochenplan aktualisiert.');
actions.planEntry=id=>{
  const n=tab==='week'?week:4;
  const entry=M.plan(state,n).rows.find(r=>r.p.id===id);
  if (!entry) return;
  const {p,want,have,pending,buy}=entry;
  const target=p.liters?fmt(state.people*state.days*n/2)+' l':amount(want,p.unit);
  const current=p.liters?fmt(M.summary(state).liters)+' l':amount(have,p.unit);
  const matches=state.stock.some(r=>r.product===id);
  sheet(p.name,`<div class="box"><h3>Bis Woche ${n} · ${esc(target)}</h3><small>${esc(p.pack)}</small></div>
    ${button(matches||p.liters?'planStock':'stockProduct','Vorrat · '+current+(matches||p.liters?'':' · Ergänzen'),'boxes','soft',id)}
    ${pending ? button('cartMatch','Einkauf · '+amount(pending,p.unit),'shopping-basket','',p.name):''}
    ${buy?button('planAdd',amount(buy,p.unit)+' einplanen','list-plus','primary',id):note(pending?'Der restliche Bedarf ist bereits eingeplant oder gedeckt.':'Diese Zielmenge ist vorhanden.','circle-check')}
    ${p.hint?note(p.hint):''}
    <div class="actions">${matches||p.liters?button('stockProduct','Einlagern','plus','link',id):''}
    ${checklist.hasProduct(id)?button('bbkMatch','In der BBK-Liste','book-open','link',p.name):''}</div>`);
};
actions.planStock=id=>id==='water'?jump('stock','Wasser'):jump('stock','',M.products[id].name);
actions.planAdd=id=>{
  const n=tab==='week'?week:4;
  sheet('Einkauf planen',field('Markt',select('market',Object.keys(M.markets),state.market))+
    note('Packungsgrößen und Sortiment können je Filiale abweichen. Die Liste zeigt keine Live-Verfügbarkeit.'),
    ({market})=>change(d=>{M.addPlan(d,n,market,id?[id]:null);tab='cart';cartSearch=marketFilter=cartStatus='';},'Einkaufsliste aktualisiert.'),
    id?'Artikel hinzufügen':'Fehlende Artikel hinzufügen');
};
function cart() {
  const list=state.cart.filter(r=>!marketFilter||r.market===marketFilter);
  const checked=list.filter(r=>r.checked).length;
  $('#tab').innerHTML=panel('Einkaufsliste',state.cart.length?`
    <div class="filters"><label class="search">${icon('search')}${input('cartSearch',cartSearch,'type="search" aria-label="Einkauf durchsuchen" placeholder="Einkauf durchsuchen" maxlength="120"')}</label>
      <label class="filter"><span class="sr">Markt</span>${select('cartMarket',{'':'Alle Märkte',...Object.fromEntries(Object.keys(M.markets).map(m=>[m,m]))},marketFilter)}</label></div>
    <div class="stock-switch">${[['','Alle',list.length],['open','Offen',list.length-checked],['done','Gekauft',checked]].map(([key,title,n])=>button('cartFilter',title+' ('+n+')','',cartStatus===key?'soft':'',key)).join('')}</div>
    <div id="cartRows"></div>`:empty('Die Liste ist leer','Übernimm Artikel aus dem Plan oder der Checkliste.','shopping-basket',
      button('pantryTab','Zum Plan','arrow-right','','week')+button('pantryTab','Zur BBK-Liste','book-open','link','bbk')),
      checked?button('cartFinish','Einkauf abschließen ('+checked+')','package-check','primary'):button('pantryTab','Zum Wochenplan','list-plus','link','week'));
  if (!state.cart.length) return;
  $('#tab [name=cartSearch]').addEventListener('input',e=>{cartSearch=e.target.value;cartRows();});
  $('#tab [name=cartMarket]').addEventListener('change',e=>{marketFilter=e.target.value;cart();$('#tab [name=cartMarket]')?.focus();});
  $('.stock-switch .soft')?.setAttribute('aria-pressed','true');
  cartRows();
}
function cartRows() {
  $('#cartRows').innerHTML=Object.keys(M.markets).map(market=>{
    if (marketFilter && market!==marketFilter) return '';
    const rows=state.cart.filter(r=>r.market===market && (!cartStatus||r.checked===(cartStatus==='done')) &&
      r.name.toLocaleLowerCase('de').includes(cartSearch.trim().toLocaleLowerCase('de')));
    if (!rows.length) return '';
    return `<h3 class="group">${esc(market)}</h3>`+rows.map(r=>`<div class="row stock-cart">
      <button type="button" class="inline grow stock-line" data-action="cartEdit" data-id="${esc(r.id)}">
      ${tile(r.checked?'circle-check':'shopping-basket')}<span class="grow"><b>${esc(r.name)}</b>
      <small>${esc([amount(r.qty,r.unit),r.pack,cost(r),r.bbk&&'BBK-Checkliste'].filter(Boolean).join(' · '))}</small></span>${icon('pencil',16)}</button>
      <div class="actions">${button('cartCheck',r.checked?'Gekauft':'Abhaken','check',r.checked?'soft':'',r.id)}
      ${tool('cartRemove','Von der Liste entfernen · '+r.name,'trash-2',r.id)}</div></div>`).join('');
  }).join('')||empty('Keine passenden Einkäufe','Ändere die Suche oder die Auswahl.','search',button('pantryTab','Alle Einkäufe','rotate-ccw','','cart'));
}
actions.cartFilter=value=>{cartStatus=value;cart();$('.stock-switch .soft')?.focus({preventScroll:true});};
actions.cartEdit=id=>{
  const r=state.cart.find(r=>r.id===id);
  const price=state.prices[priceKey(r)];
  sheet(r.name,field('Menge in '+r.unit,input('qty',r.qty,'type="number" step="'+(r.product?'1':'0.001')+'" min="'+(r.product?'1':'0.001')+'" max="999999" required'))+
    field('Markt',select('market',Object.keys(M.markets),r.market))+
    field(r.product?'Preis je Einheit in €':'Preis für diese Menge in €',input('price',price??'','type="number" step="0.01" min="0" max="999999" placeholder="Unbekannt"'))+
    '<small>'+(r.product?'Der Stückpreis gilt für diesen Artikel im gewählten Markt.':'Bei einer Mengenänderung entfallen die bisherigen Preise für diese Zeile.')+'</small>'+
    (r.product?button('planEntry','Ziel und Bestand','boxes','soft',r.product):r.bbk?button('bbkMatch','Zur BBK-Checkliste','book-open','soft',r.name):note('Freie Artikel und Rezeptzutaten musst du nach dem Kauf selbst einlagern.')),
    data=>change(d=>{
      const entry=d.cart.find(row=>row.id===id);
      if (!entry.product && entry.qty!==+data.qty) for (const m of Object.keys(M.markets)) delete d.prices[m+'|'+id];
      entry.qty=+data.qty; entry.market=data.market;marketFilter='';
      if (data.price==='') delete d.prices[priceKey(entry)];
      else d.prices[priceKey(entry)]=+data.price;
    },'Einkauf angepasst.'));
  const market=$('#sheet [name=market]'), qty=$('#sheet [name=qty]');
  const refreshPrice=()=>{$('#sheet [name=price]').value=!r.product && +qty.value!==r.qty?'':(state.prices[priceKey(r,market.value)]??'');};
  market.addEventListener('change',refreshPrice);
  if (!r.product) qty.addEventListener('input',refreshPrice);
};
actions.cartCheck=id=>change(d=>{const r=d.cart.find(x=>x.id===id);r.checked=!r.checked;},'Einkaufsliste aktualisiert.');
actions.cartRemove=id=>confirmAction('Von der Liste entfernen?',state.cart.find(r=>r.id===id).name+' aus der Einkaufsliste löschen?','Entfernen',
  ()=>change(d=>{d.cart=d.cart.filter(r=>r.id!==id);},'Artikel entfernt.'),true);
actions.cartFinish=()=>{
  const scope=marketFilter||'Alle';
  const checked=state.cart.filter(r=>r.checked && (!marketFilter || r.market===scope));
  const free=checked.filter(r=>!r.bbk&&!r.product);
  const automatic=checked.length-free.length;
  sheet('Einkauf abschließen?',`<h3>${esc(marketFilter||'Alle Märkte')} · ${checked.length} abgehakt</h3>
    <p>${automatic} Einträge werden eingelagert. Der Abschluss umfasst auch ausgeblendete Treffer des gewählten Marktes.</p>
    ${free.length?note(free.length+' freie Artikel oder Zutaten werden nur von der Liste entfernt. Lagere sie bei Bedarf selbst ein.','circle-alert'):''}
    ${checked.some(r=>r.bbk&&checklist.isFood(r.bbk))?note('Prüfe bei neuen Kochvorräten die Lagerung und kcal im Bestand.'):''}
    <details class="family-help"><summary>Artikel prüfen</summary>${checked.map(r=>row('',r.name,r.market+' · '+amount(r.qty,r.unit))).join('')}</details>`,
    ()=>change(d=>{M.checkout(d,scope);tab='stock';filter=search=cartSearch=marketFilter=cartStatus='';},'Einkauf abgeschlossen.'),'Einkauf übernehmen');
};
