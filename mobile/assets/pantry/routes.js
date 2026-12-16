
'use strict';

// These shortcuts only change the current view. Storage and recipe actions
// keep using the normal forms, including the safety and checkout prompts.
function quick(action, label, id = '', glyph = 'chevron-right') {
  return btn(action, esc(label) + icon(glyph, 15), 'quick', id);
}
function rowLinks(...links) {
  return `<div class="quick-links">${links.join('')}</div>`;
}
function guidePage() {
  return pageTitle('Sicher aufbewahren', '', true) +
    `<div class="panel">${linkRow('guideJump','shield-check','Unsichere Gläser','Entsorgung und Hilfe','1')}
    ${linkRow('guideJump','heart-pulse','Botulismus erkennen','Warnzeichen und Notruf','2')}
    ${linkRow('guideJump','book-open','Einkochautomat','Geeignete Rezepte und Quellen','4')}</div>
    <article class="prose">${GUIDE}</article>
    <div class="panel mt">${linkRow('cooked','snowflake','Vorgekochte Portionen')}
    ${linkRow('due','calendar-clock','Fristen prüfen')}
    ${linkRow('recipeFilter','utensils','Gerichte ohne Kochen','','Ohne Kochen')}</div>`;
}
function stockSummary(s) {
  const cat = filter === 'Wasser' || filter === 'Essen' ? filter : '';
  if (!cat) return '';
  const water = cat === 'Wasser';
  const unit = water ? ' l' : ' kcal', have = water ? s.liters : s.kcal, goal = water ? s.waterGoal : s.energyGoal;
  return `<section class="focus-box">
    ${btn('calculations',`<span class="grow"><strong>${fmt(have)} von ${fmt(goal)}${unit}</strong>
      <small>${days(water ? s.waterDays : s.foodDays)} ohne Strom · gesamter Haushalt</small></span>${icon('chevron-right',18)}`,'detail-line')}
    ${meter(have,goal)}
    ${rowLinks(quick('plan','Wochenbedarf'),water ? quick('bbk','Wasser planen') : quick('recipeFilter','Ohne Kochen','Ohne Kochen'))}
  </section>`;
}
function focusNotice(label) {
  return `<div class="scope-note">${icon('list-filter',17)}<strong class="grow">${esc(label)}</strong>${btn('clearScope','Alle zeigen','link')}</div>`;
}
function cartMatches(r) {
  switch (view.scope) {
    case 'checked': return r.checked;
    case 'open': return !r.checked;
    case 'missing': return linePrice(r) == null;
    case 'priced': return linePrice(r) != null;
    case 'item': {
      const entry = bbk.item(view.bbkItem);
      return entry && (entry.product ? r.product === entry.product : r.bbk === entry.id);
    }
    default: return true;
  }
}
function stockMatches(r) {
  if (!view.bbkItem) return true;
  const entry = bbk.item(view.bbkItem);
  return !!entry && M.bbkStatus({stock:[r],cart:[]},entry).have > 0;
}
const cartFilters = {checked:'Abgehakt',open:'Noch offen',priced:'Mit Preis',missing:'Ohne Preis'};
function cartDetails() {
  const rows = state.cart.filter(r => marketFilter === 'Alle' || marketFilter === r.market);
  const known = rows.filter(r=>linePrice(r)!=null);
  const checked = rows.filter(r=>r.checked);
  const n = {checked:checked.length,open:rows.length-checked.length,priced:known.length,missing:rows.length-known.length};
  modal('Einkauf im Überblick',`<p>${esc(marketFilter === 'Alle' ? 'Alle Märkte' : marketFilter)} · ${rows.length} Einträge</p>
    <div class="panel">${Object.entries(cartFilters).map(([id,label])=>linkRow('showCart',
      {checked:'circle-check',open:'shopping-basket',priced:'receipt-euro',missing:'tag'}[id],label + ' · ' + n[id],
      id==='priced' && n[id] ? 'Zusammen ' + money.format(known.reduce((sum,r)=>sum+linePrice(r),0)) : '',id)).join('')}</div>
    <p class="fine">Nur eingetragene Preise zählen. Abschließen kannst du den Einkauf in der ungefilterten Liste des Marktes.</p>
    ${btn('shopping','Gesamte Einkaufsliste','secondary wide')}`);
}
function cookingSummary() {
  const rows = [1,2,3,4].map(w=>{
    const meals = weekMenu(w).filter(d=>d.r);
    return linkRow('showWeek','calendar-days','Woche '+w+' · '+portions(sumExtras(meals))+' extra',
      meals.length+' Kochabende · '+shortDate(slotDate((w-1)*7))+' – '+shortDate(slotDate(w*7-1)),w);
  });
  modal('Geplante Extraportionen',`<div class="panel">${rows.join('')}</div>
    <div class="panel mt">${linkRow('cooked','snowflake','Im Kühlvorrat',portions(M.summary(state).portions)+' eingelagert')}
    ${linkRow('guide','shield-check','Kühlen und einfrieren')}</div>`);
}
function ingredientRows(r,n) {
  return r.ingredients.map((i,k)=>btn('ingredientInfo',
    `<span class="grow">${esc(i.name)}</span><b>${amount(i.amount*n,i.unit)}</b>${icon('chevron-right',16)}`,
    'between ingredient-link',k)).join('');
}
function ingredientInfo(index) {
  const cooking = view.page === 'cook', r = recipe(cooking ? state.cook.id : view.id);
  const n = cooking ? state.cook.qty : batch(r), i = r.ingredients[+index];
  modal(esc(i.name),`<p>${esc(r.title)} · ${portions(n)}</p>
    <div class="panel preview"><div class="between"><span>Pro Portion</span><b>${amount(i.amount,i.unit)}</b></div>
    <div class="between"><span>Insgesamt</span><b>${amount(i.amount*n,i.unit)}</b></div></div>
    <div class="panel mt">${linkRow('findStock','package-open','Im Vorrat suchen',esc(i.name),i.name)}
    ${linkRow('findRecipes','chef-hat','Weitere Rezepte damit','',i.name)}</div>
    ${cooking ? '' : btn('singleIngredient',icon('list-plus',18)+'Diese Zutat einplanen','primary wide mt',index)}`);
}
function cookOverview() {
  const c=state.cook, r=recipe(c.id);
  modal(esc(r.title),`<p>${portions(c.qty)} · ${r.minutes} Min. · Schritt ${c.index+1} von ${r.steps.length}</p>
    <ol class="steps">${r.steps.map((s,i)=>`<li ${i===c.index?'aria-current="step"':''}><strong>${esc(s.title)}</strong><p>${esc(s.text)}</p></li>`).join('')}</ol>
    ${block('Aufbewahren',r.storage,'snowflake')}
    ${btn('close','Weiterkochen','primary wide mt')}`);
}
function portionDialog() {
  const r=recipe(view.id), min=view.slot!=null?state.people:1, max=view.slot!=null?state.people+48:60;
  modal('Portionen anpassen',`<p>${esc(r.title)} · ${people()}</p>
    ${field('Portionen insgesamt',input('qty',batch(r),`type="number" inputmode="numeric" min="${min}" max="${max}" required`))}
    <p class="fine">Alle Zutatenmengen werden neu berechnet. Bereits geplante Einkäufe bleiben erhalten.</p>
    ${submit('Menge übernehmen')}`,'recipeQty');
}
forms.recipeQty = ({qty})=>{
  const delta = Number(qty)-batch(recipe(view.id));
  closeSheet();
  if (delta) actions.servings(delta);
  toast(portions(Number(qty))+' eingestellt');
};
Object.assign(actions,{
  clearScope:()=>{
    delete view.scope;
    delete view.bbkItem;
    query='';
    filter='Alle';
    render(0);
  },
  stockCategory:stockFilter,
  recipeFilter:id=>go('recipes',{filter:id}),
  findStock:name=>go('stock',{query:name}),
  findRecipes:name=>go('recipes',{query:name}),
  cartDetails,
  showCart:scope=>go('shop',{scope}),
  guideJump:id=>{
    const el=app.querySelectorAll('.prose details')[+id];
    if (el) {el.open=true;el.scrollIntoView({block:'start'});}
  },
  cookingSummary,
  showWeek:id=>{closeSheet();actions.menuWeek(id);},
  ingredientInfo,
  singleIngredient:id=>actions.ingredients(id),
  cookOverview,
  portionDialog,
  planGoals:()=>app.querySelector('#weekly-goals')?.scrollIntoView({block:'start'}),
  bbkStock:id=>go('stock',{bbkItem:id}),
  bbkCart:id=>go('shop',{scope:'item',bbkItem:id,market:'Alle'}),
  bbkFilter:id=>{
    query='';
    filter=id;
    render();
    $('#bbk-query')?.scrollIntoView({block:'start'});
  },
});
