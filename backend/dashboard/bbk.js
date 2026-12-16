import { $, actions, esc, icon, button, field, input, select, note, pill, tile, empty, sheet, ApiError } from './ui.js';

export function createChecklist(getState, change, amount) {
  const M = window.Model;
  const { groups, sources } = window.BBK_DATA;
  const items = new Map(groups.flatMap(g => g.items.map(i => [i.id, i])));
  const water = [...items.values()].find(i => i.product === 'water');
  const sourceById = new Map(sources.map(s => [s.id, s]));
  const statusOptions = {all:'Alle Artikel', open:'Noch offen', have:'Im Vorrat', pending:'Geplant'};
  const symbols = {Wasser:'droplet', Essen:'utensils', Ausrüstung:'backpack', Gesundheit:'briefcase-medical', Hygiene:'hand-heart'};
  const lower = text => text.trim().toLocaleLowerCase('de');
  let range, query, filter, expanded;

  function reset() {
    range = 3;
    query = '';
    filter = 'all';
    expanded = new Set(groups.length ? [groups[0].id] : []);
  }
  reset();

  function sourceLink(id) {
    const source = sourceById.get(id);
    return source && source.url.startsWith('https://') ?
      `<a class="bbk-source" href="${esc(source.url)}" rel="noopener noreferrer" target="_blank">
        ${icon('book-open',16)}<span>${esc(source.title)}</span>${icon('external-link',15)}</a>` : '';
  }
  function status(item,{have,pending},interactive=true) {
    const link=(name,value,action,target,tone)=>{
      const content=esc(name)+' <b>'+esc(amount(value,item.unit))+'</b>';
      if (!interactive) return '<span>'+content+'</span>';
      return `<button type="button" class="stock-inline ${tone}" data-action="${action}" data-id="${esc(target)}">
        ${content}${icon(value?'chevron-right':'plus',14)}</button>`;
    };
    return `<div class="bbk-levels">
      ${link('Vorrat',have,have?'stockMatch':'bbkStock',have?item.name:item.id,'present')}
      ${link('Geplant',pending,pending?'cartMatch':'bbkCart',pending?item.name:item.id,'planned')}</div>`;
  }
  function waterGuide() {
    const state = getState(), {goal,have,pending,missing,buy} = M.bbkWater(state,range);
    const target = state.people === 1 ? 'eine Person' : state.people + ' Personen';
    const number=(label,l,action,id='')=>`<button class="stock-figure" type="button" data-action="${action}" data-id="${esc(id)}">
      <small>${label} ${icon('chevron-right',14)}</small><b>${esc(amount(l,'l'))}</b></button>`;
    const suggestion = buy ? 'Noch ' + amount(buy,water.unit) + ' à 1,5 l einplanen' :
      missing ? 'Die geplanten Flaschen decken den Rest, sobald du sie eingelagert hast.' :
        'Dein Trinkwasservorrat deckt diese Etappe ab.';
    return `<div class="section-head">
        <div class="inline">${tile('droplet','blue')}<div><h3>Trinkwasser für ${esc(target)}</h3>
          <small>2 l pro Person und Tag, inklusive Kochwasser</small></div></div>
        <div class="bbk-range" role="group" aria-label="Orientierung für Trinkwasser">
          ${[3,10].map(n => `<button type="button" data-action="bbkRange" data-id="${n}"
            aria-pressed="${range === n}">${n} Tage</button>`).join('')}
        </div>
      </div>
      <div class="bbk-numbers">${number('Ziel',goal,'bbkGoal')}${number('Vorrat',have,'stockFocus','Wasser')}${number('Geplant',pending,pending?'cartMatch':'bbkCart',pending?water.name:water.id)}
        ${number('Noch zu planen',Math.max(0,missing-pending),buy?'bbkWater':pending?'cartMatch':'stockFocus',buy?water.id:pending?water.name:'Wasser')}</div>
      <div class="bbk-suggestion">${buy ? button('bbkWater',suggestion,'list-plus','primary',water.id) :
        `${icon('circle-check',18)}<span>${esc(suggestion)}</span>`}</div>`;
  }
  function entry({item,level}) {
    const product = M.products[item.product];
    const label = [item.category, product?.pack].filter(Boolean).join(' · ');
    return `<div class="bbk-item" role="group" aria-label="${esc(item.name)}">
      <div><h3>${esc(item.name)}</h3><small>${esc(label)}</small>${status(item,level)}</div>
      <div class="actions">${button('bbkCart','Planen','list-plus','soft',item.id)}
        ${button('bbkStock','Einlagern','package-plus','',item.id)}</div></div>`;
  }
  function drawGroups() {
    const state = getState(), text = lower(query), filtering = !!text || filter !== 'all';
    let count = 0;
    const sections = groups.map(group => {
      const rows = group.items.map(item => ({item,level:M.bbkStatus(state,item)}));
      const visible = rows.filter(({item,level}) => {
        if (filter === 'open' && (level.have || level.pending)) return false;
        if (filter === 'have' && !level.have || filter === 'pending' && !level.pending) return false;
        const p = M.products[item.product];
        return lower([group.title,item.name,item.category,p?.name,p?.pack].join(' ')).includes(text);
      });
      if (!visible.length && (filtering || rows.length)) return '';
      count += visible.length;
      const have = rows.filter(r => r.level.have).length, planned = rows.filter(r => r.level.pending).length;
      const overview = filtering ? `${visible.length} von ${rows.length} angezeigt` :
        rows.length ? `${have} von ${rows.length} im Vorrat · ${planned} geplant` : 'Hinweise';
      const symbol = symbols[group.items[0]?.category] || 'clipboard-list';
      return `<details class="bbk-group panel" data-group="${esc(group.id)}" ${filtering || expanded.has(group.id) ? 'open' : ''}>
        <summary>${tile(symbol)}<span class="grow"><b>${esc(group.title)}</b><small>${esc(overview)}</small></span>
          ${icon('chevron-down')}</summary>
        <details class="bbk-advice stock-tips"><summary>Tipps und Quelle ${icon('chevron-down',16)}</summary>${group.tips.length ?
          `<ul>${group.tips.map(t=>`<li>${esc(t)}</li>`).join('')}</ul>` : ''}${sourceLink(group.source)}</details>
        ${visible.map(entry).join('')}</details>`;
    }).join('');
    $('#bbk-results').textContent = count + ' Artikel angezeigt';
    $('#bbk-groups').innerHTML = sections || empty('Keine Treffer','Ändere die Suche oder den Filter.','search',
      button('bbkReset','Alle Artikel zeigen','rotate-ccw'));
  }
  function render() {
    const cart = getState().cart.length;
    $('#tab').innerHTML = `<section class="panel bbk-heading">
        <div class="section-head"><div class="inline"><h2>BBK-Checkliste</h2>${pill('Optional','neutral')}</div>
          ${button('pantryTab',`Einkaufsliste (${cart})`,'shopping-basket','link','cart')}</div>
        <p>Wähle aus, was dein Haushalt braucht. Diese Auswahl folgt den Empfehlungen des Bundesamts für Bevölkerungsschutz und Katastrophenhilfe (BBK). Dein Tagesziel bleibt unverändert.</p>
        ${water ? `<section id="bbk-water" aria-label="Trinkwasser planen">${waterGuide()}</section>` : ''}
        <div class="filters"><label class="search">${icon('search')}${input('bbkQuery',query,'type="search" aria-label="Checkliste durchsuchen" placeholder="Checkliste durchsuchen" maxlength="120"')}</label>
          <label class="filter"><span class="sr">Status</span>${select('bbkFilter',statusOptions,filter)}</label></div>
        <small class="bbk-help"><b id="bbk-results" aria-live="polite"></b> · Auch abgehakte Einkäufe bleiben bis zum Abschluss geplant.</small>
      </section><div id="bbk-groups"></div>`;
    $('#tab [name=bbkQuery]').addEventListener('input',e=>{query=e.target.value;drawGroups();});
    $('#tab [name=bbkFilter]').addEventListener('change',e=>{filter=e.target.value;drawGroups();});
    $('#bbk-groups').addEventListener('toggle', e => {
      if (lower(query) || filter !== 'all' || !e.target.matches('details[data-group]')) return;
      const key = e.target.dataset.group;
      if (e.target.open) expanded.add(key);
      else expanded.delete(key);
    },true);
    drawGroups();
  }
  function add(id, destination, initial = 1) {
    const item = items.get(id), state = getState(), isCart = destination === 'cart';
    const product = M.products[item.product], level = M.bbkStatus(state,item);
    const food = !item.product && item.category === 'Essen';
    const detail = [item.category,product?.pack].filter(Boolean).join(' · ');
    const title = isCart ? 'Einkauf planen' : 'Vorrat ergänzen';
    const hint = isCart ? 'Beim Abschluss des Einkaufs wandert der abgehakte Artikel in deinen Bestand.' :
      'Diese Menge kommt als eigener Eintrag zum Bestand hinzu. Die Einkaufsliste bleibt unverändert.';
    sheet(title,`<div class="box"><h3>${esc(item.name)}</h3><small>${esc(detail)}</small>${status(item,level,false)}</div>
      <div class="pair">${field('Zusätzliche Menge',input('qty',initial,
        `type="number" min="${product ? 1 : 0.001}" step="${product ? 1 : 0.001}" max="99999" required`))}
        ${field('Einheit',input('unit',item.unit,'readonly'))}</div>
      ${isCart ? field('Markt',select('market',Object.keys(M.markets),state.market)) :
        field('Prüfdatum (optional)',input('date','','type="date" min="1900-01-01" max="9999-12-31"'))}
      ${note(hint + (food ? ' Neue Lebensmittel starten als Kochvorrat mit 0 kcal. Prüfe Lagerung und Energieangabe im Bestand.' : ''))}`,
      data => change(d => {
        if (!M.addBbk(d,item,Number(data.qty),destination,data.market || d.market,data.date || '')) {
          throw new ApiError('Ergänzung nicht möglich. Prüfe Menge, Datum und den Platz auf deiner Liste.');
        }
      },item.name + (isCart ? ' zur Einkaufsliste hinzugefügt.' : ' eingelagert.')),
      isCart ? 'Zur Einkaufsliste' : 'Einlagern');
  }
  actions.bbkGoal=()=>{
    const s=getState();
    sheet('Trinkwasser für '+range+' Tage',`<h3>${s.people} × ${range} Tage × 2 l = ${esc(amount(2*s.people*range,'l'))}</h3>
      <p>Diese Etappe gilt nur in der Checkliste. Dein persönliches Ziel für den Vorrat bleibt bei ${s.days} Tagen.</p>
      ${button('goals','Haushalt und Ziel ändern','users-round')}${button('stockFocus','Trinkwasser prüfen','droplet','soft','Wasser')}`);
  };
  actions.bbkRange = value => {
    range = value === '10' ? 10 : 3;
    $('#bbk-water').innerHTML = waterGuide();
    $('#bbk-water [aria-pressed=true]').focus({preventScroll:true});
  };
  actions.bbkWater = id => add(id,'cart',M.bbkWater(getState(),range).buy);
  actions.bbkCart = id => add(id,'cart');
  actions.bbkStock = id => add(id,'stock');
  actions.bbkReset = () => {query='';filter='all';render();$('#tab [name=bbkQuery]').focus();};
  return {render,reset,search:name=>{query=name;filter='all';},hasProduct:id=>[...items.values()].some(i=>i.product===id),isFood:id=>items.get(id)?.category === 'Essen'};
}
