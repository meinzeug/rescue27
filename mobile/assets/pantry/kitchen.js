'use strict';
const batch = (r) =>
  view.page === 'recipe' && view.slot != null && view.id === r.id
    ? dinner(view.slot).qty
    : (state.servings[r.id] ?? (r.category === 'Ohne Kochen' ? state.people : state.people * 2));
const favorite = (id) => state.favorites.includes(id);
function favButton(r, cls = 'fav') {
  return btn(
    'fav',
    icon('heart', 20),
    cls + (favorite(r.id) ? ' liked' : ''),
    r.id,
    `aria-label="${r.title} merken" aria-pressed="${favorite(r.id)}"`
  );
}
function photo(r) {
  const n = R.indexOf(r);
  return `<span class="photo" aria-hidden="true"><span style="background-position:${(n % 3) * 50}% ${(Math.floor(n / 3) * 100) / 3}%"></span></span>`;
}
const recipeMeta = (r, n = batch(r)) =>
  `<span class="meta">${icon('clock', 14)} ${r.minutes} Min. <i></i>${icon('users-round', 15)} ${portions(n)}</span>`;
function recipeCard(r, d = null) {
  return `<article class="recipe-card">${btn(d ? 'openDinner' : 'recipe', photo(r) + `<strong>${r.title}</strong>${recipeMeta(r, d?.qty)}`, 'recipe-btn', d ? d.slot : r.id)}${favButton(r)}</article>`;
}
function simpleRecipe(r) {
  return btn(
    'recipe',
    `${photo(r)}<span class="grow"><strong>${r.title}</strong>${recipeMeta(r)}</span>${icon('chevron-right', 18)}`,
    'line linkrow mini-recipe',
    r.id
  );
}
function recipesPage() {
  return (
    pageTitle('Rezepte', ib('guide', 'book-open', 'Sicher aufbewahren')) +
    (view.chooseCook ? block('Kochmodus', 'Wähle ein Rezept, passe die Portionen an und tippe auf „Kochen starten“.', 'chef-hat') : '') +
    rowLinks(quick('calendar','Kochkalender','','calendar-days'),quick('cooked','Vorgekocht','','snowflake')) +
    searchBox('Rezept oder Zutat suchen') +
    chips(['Alle', 'Favoriten', 'Eintopf', 'Ofen', 'Pfanne', 'Ohne Kochen']) +
    '<div id="results">' +
    recipeResults() +
    '</div><div class="panel mt">' +
    linkRow('guide', 'shield-check', 'Sicher aufbewahren', 'Einkochautomat und Kühlzeiten') +
    '</div>'
  );
}
function recipeResults() {
  const rows = R.filter(
    (r) =>
      (filter === 'Alle' || filter === r.category || (filter === 'Favoriten' && favorite(r.id))) &&
      [r.title, ...r.ingredients.map((i) => i.name)]
        .join(' ')
        .toLowerCase()
        .includes(query.trim().toLowerCase())
  );
  return rows.length
    ? `<div class="recipe-grid">${rows.map((r) => recipeCard(r)).join('')}</div>`
    : empty(
        'Keine Rezepte gefunden',
        filter === 'Favoriten'
          ? 'Mit dem Herz speicherst du deine Lieblingsrezepte.'
          : 'Probiere einen anderen Suchbegriff oder Filter.',
        'chef-hat', btn('clearScope','Alle Rezepte zeigen','secondary')
      );
}
function amount(n, u) {
  if ((u === 'g' || u === 'ml') && n >= 1000)
    return (n / 1000).toLocaleString('de-DE', { maximumFractionDigits: 3 }) + ' ' + (u === 'g' ? 'kg' : 'l');
  return fmt(n) + ' ' + u;
}
function stepper(n, min, max, act) {
  return `<div class="stepper">${btn(act, icon('minus', 18), '', -1, `aria-label="Weniger" ${n <= min ? 'disabled' : ''}`)}${btn('portionDialog', '<b>'+n+'</b>', 'portion-number', '', 'aria-label="Portionen direkt eingeben"')}${btn(act, icon('plus', 18), '', 1, `aria-label="Mehr" ${n >= max ? 'disabled' : ''}`)}</div>`;
}
function recipePage() {
  const r = recipe(view.id),
    n = batch(r),
    extra = n - state.people,
    cold = r.category === 'Ohne Kochen';
  return `<div class="recipe-hero">${photo(r)}${ib('back', 'arrow-left', 'Zurück', '', 'round photo-back')}${favButton(r, 'round photo-fav')}</div>
    <div class="recipe-intro"><div class="meta">${icon('clock', 16)} ${r.minutes} Min. <i></i> ${quick('recipeFilter',r.category,r.category)} <i></i> ca. ${r.kcal} kcal pro Portion</div>
    <h1>${r.title}</h1><p>${r.intro}</p></div>
    <section class="banner batch">
      <div class="between"><div><strong>Portionen gesamt</strong><small>${Math.min(state.people, n)} für heute · ${Math.max(0, extra)} extra</small></div>${stepper(n, view.slot != null ? state.people : 1, view.slot != null ? state.people + 48 : 60, 'servings')}</div>
      ${
        cold
          ? '<p>Erst vor dem Essen mischen. Ohne Kühlung keine Reste einplanen.</p>'
          : `<p>${extra > 0 ? `Bei täglich gleicher Menge ergeben sich in 4 Wochen <b>${extra * 28} Extraportionen</b>. Plane Platz zum Einfrieren ein.` : 'Erhöhe die Menge, um zusätzlich für später zu kochen.'}</p>`
      }
      ${n > 6 ? '<p>In mehreren Durchgängen garen und kühlen. Die Zeitangaben gelten für eine Familienportion.</p>' : ''}
      ${view.slot != null ? `<small>Im Kochkalender für ${eveningName(view.slot)} gespeichert.</small>` : ''}
    ${rowLinks(quick('portionDialog','Menge eingeben'),quick('calendar','Kochkalender',view.slot!=null?Math.floor(view.slot/7)+1:''))}</section>
    ${btn('startCook', icon('chef-hat', 20) + (state.cook?.id === r.id ? 'Weiterkochen' : 'Kochen starten'), 'primary wide mt', r.id)}
    ${heading('Zutaten', 'ingredients', 'Zur Einkaufsliste')}
    <div class="panel ingredients">${ingredientRows(r,n)}</div>
    ${heading('Zubereitung')}<ol class="steps">${r.steps.map((s) => `<li><strong>${s.title}</strong><p>${s.text}</p></li>`).join('')}</ol>
    ${block('Aufbewahren', r.storage, 'snowflake')}
    <div class="panel mt">${linkRow('guide', 'shield-check', 'Einkochen und Botulismus', 'Was ist im Wasserbad sicher?')}</div>
    ${btn('saveMeal', icon('package-plus') + 'Portionen einlagern', 'primary wide mt', r.id)}`;
}
function cookPage() {
  const c = state.cook,
    r = recipe(c.id),
    s = r.steps[c.index];
  return (
    pageTitle('Kochmodus', btn('back', 'Verlassen', 'link'), false) +
    `<div class="panel">${simpleRecipeInfo(r, c.qty)}</div>
    <div class="cookBar">${meter(c.index + 1, r.steps.length)}</div>
    <span class="overline">Schritt ${c.index + 1} von ${r.steps.length}</span>
    <h1 class="stepTitle">${s.title}</h1><p class="stepText">${s.text}</p>
    ${
      s.minutes
        ? `<div class="timer"><span>${icon('timer', 26)} <b id="timerLabel" role="timer">${timerLabel()}</b></span>
    ${btn('timer', c.end ? 'Stoppen' : 'Timer starten', 'secondary')}${ib('resetTimer', 'rotate-ccw', 'Timer zurücksetzen', '', 'plain')}</div>
    <p class="fine">Der Timer gilt für diesen Schritt. Kein Alarm im Hintergrund.</p>`
        : ''
    }
    <details class="panel tip"><summary>Zutaten für ${portions(c.qty)}</summary>
    <div class="ingredients">${ingredientRows(r,c.qty)}</div></details>
    ${rowLinks(quick('cookOverview','Alle Schritte'),quick('guide','Aufbewahrung'))}
    ${c.index === r.steps.length - 1 ? block('Für später', r.storage, 'snowflake') : ''}
    <div class="cook-actions between">${c.index ? ib('prevStep', 'arrow-left', 'Voriger Schritt') : ''}
    ${btn('nextStep', (c.index === r.steps.length - 1 ? 'Kochen abschließen' : 'Nächster Schritt') + icon('arrow-right', 19), 'primary grow')}</div>`
  );
}
function simpleRecipeInfo(r, n) {
  return `<button type="button" data-action="cookOverview" class="line linkrow mini-recipe">${photo(r)}<span class="grow"><strong>${r.title}</strong><small>${portions(n)}</small></span>${icon('chevron-right',18)}</button>`;
}
function timerLabel() {
  const c = state.cook;
  const seconds = c.end
    ? Math.max(0, Math.ceil((c.end - Date.now()) / 1000))
    : (c.left ?? recipe(c.id).steps[c.index].minutes * 60);
  return seconds === 0 ? 'Fertig' : Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
}
setInterval(() => {
  const el = $('#timerLabel');
  if (el && state.cook?.end) {
    el.textContent = timerLabel();
    if (state.cook.end <= Date.now()) {
      state.cook.left = 0;
      state.cook.end = null;
      save();
      render();
      toast('Timer abgelaufen. Garzustand prüfen.');
    }
  }
}, 500);
function moveStep(diff) {
  const c = state.cook;
  c.index += diff;
  c.end = null;
  c.left = null;
  save();
  render(0);
}
function mealSheet(id, fromCook = false) {
  const r = recipe(id),
    n = fromCook ? state.cook.qty : batch(r);
  const cold = r.category === 'Ohne Kochen';
  modal(
    'Portionen einlagern',
    `<h3>${r.title}</h3>
    ${field('Davon für später', input('qty', Math.max(1, n - state.people), `type="number" inputmode="numeric" min="1" max="${n}" required`))}
    ${field('Lagerort', choose('place', arrOptions(cold ? ['Kühlschrank'] : ['Gefrierfach', 'Kühlschrank']), cold ? 'Kühlschrank' : 'Gefrierfach'))}
    ${block('Heute zubereitet', r.storage, 'snowflake')}
    <p class="fine">Wir vermerken einen Prüftermin. Tiefgekühltes prüfen wir nach 30 Tagen. Kühlvorrat zählt separat vom Notvorrat.</p>
    ${submit('Einlagern', 'package-plus')}
    ${fromCook ? btn('endCook', 'Alles direkt gegessen', 'link wide') : ''}`,
    'meal',
    id
  );
}
Object.assign(actions, {
  recipe: (id) => go('recipe', { id }),
  fav: (id, b) => {
    if (favorite(id)) state.favorites = state.favorites.filter((v) => v !== id);
    else state.favorites.push(id);
    save();
    if (view.page === 'recipes' && filter === 'Favoriten') render();
    else {
      b.classList.toggle('liked', favorite(id));
      b.setAttribute('aria-pressed', String(favorite(id)));
    }
    toast(favorite(id) ? 'Als Favorit gespeichert' : 'Aus Favoriten entfernt');
  },
  servings: (d) => {
    const r = recipe(view.id);
    if (view.slot != null)
      state.dinners[view.slot] = {
        id: r.id,
        extra: Math.max(0, Math.min(48, dinner(view.slot).extra + Number(d))),
      };
    else state.servings[r.id] = Math.max(1, Math.min(60, batch(r) + Number(d)));
    save();
    render();
  },
  ingredients: (selected='') => {
    const r = recipe(view.id),
      qty = batch(r);
    modal(
      'Zutaten einkaufen',
      `<p>${r.title} · ${portions(qty)}</p>
    ${field('Markt', pickMarket(state.market))}<p class="fine">Lass weg, was du schon zu Hause hast.</p>
    <div class="checks">${r.ingredients.map((i, n) => `<label class="line"><input type="checkbox" name="items" ${selected==='' || +selected===n ? 'checked' : ''} value="${n}"><span class="grow">${i.name}</span><b>${amount(i.amount * qty, i.unit)}</b></label>`).join('')}</div>
    ${submit('Auf die Einkaufsliste', 'list-plus')}`,
      'ingredients',
      r.id
    );
  },
  startCook: (id) => {
    if (state.cook?.id === id && state.cook.qty === batch(recipe(id))) return go('cook');
    if (state.cook) {
      modal(
        'Kochmodus wechseln?',
        `<p>Der bisherige Fortschritt für ${recipe(state.cook.id).title} (${portions(state.cook.qty)}) wird ersetzt.</p>${btn('newCook', 'Neu starten', 'primary wide', id)}${btn('resume', 'Bisheriges Rezept fortsetzen', 'secondary wide mt')}`
      );
    } else actions.newCook(id);
  },
  newCook: (id) => {
    state.cook = { id, index: 0, qty: batch(recipe(id)) };
    save();
    go('cook');
  },
  resume: () => go('cook'),
  prevStep: () => moveStep(-1),
  nextStep: () => {
    const c = state.cook;
    if (c.index + 1 < recipe(c.id).steps.length) moveStep(1);
    else mealSheet(c.id, true);
  },
  timer: () => {
    const c = state.cook;
    if (c.end) {
      c.left = Math.max(0, Math.ceil((c.end - Date.now()) / 1000));
      c.end = null;
    } else c.end = Date.now() + (c.left || recipe(c.id).steps[c.index].minutes * 60) * 1000;
    save();
    render();
  },
  resetTimer: () => {
    state.cook.end = null;
    state.cook.left = null;
    save();
    render();
  },
  saveMeal: (id) => mealSheet(id),
  endCook: () => {
    state.cook = null;
    save();
    go('home', {}, true);
    toast('Kochen abgeschlossen');
  },
});
forms.ingredients = ({ market }, id, fd) => {
  const items = fd.getAll('items');
  if (!items.length) {
    sheet.querySelector('.fine').textContent = 'Wähle mindestens eine Zutat.';
    return;
  }
  M.addIngredients(state, recipe(id), batch(recipe(id)), items, market);
  save();
  go('shop', {market});
  toast(items.length + ' Zutaten übernommen');
};
forms.meal = ({ place, qty }, id) => {
  const r = recipe(id),
    today = M.localDate();
  const after =
    place === 'Gefrierfach'
      ? 30
      : r.category === 'Ohne Kochen'
        ? 0
        : ['paprika', 'curry', 'nudeln'].includes(id)
          ? 1
          : 2;
  const expires = new Date(Date.now() + after * 86400000);
  state.stock.push({
    id: M.uid(),
    name: r.title,
    recipe: id,
    category: 'Gekocht',
    unit: 'Portionen',
    qty: +qty,
    place,
    created: today,
    date: after > 0 && after <= 2 ? M.localDate(expires) : M.offset(today, after),
    deadline: after > 0 && after <= 2 ? expires.getTime() : null,
    checkTime:
      after > 0 && after <= 2
        ? expires.toLocaleTimeString('de-DE', { hour: '2-digit', minute: '2-digit' })
        : '',
  });
  if (view.page === 'cook') state.cook = null;
  save();
  go('stock', {}, true);
  toast(portions(+qty) + ' eingelagert');
};
