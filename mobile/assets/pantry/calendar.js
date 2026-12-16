'use strict';
// An editable suggestion for each evening. Dates follow the household's plan start.
const menu = [
  'paprika',
  'linsen',
  'nudeln',
  'gulasch',
  'curry',
  'kartoffeln',
  'blech',
  'chili',
  'graupen',
  'paprika',
  'erbsen',
  'nudeln',
  'blech',
  'gulasch',
  'curry',
  'linsen',
  'kartoffeln',
  'chili',
  'graupen',
  'paprika',
  'nudeln',
  'gulasch',
  'blech',
  'erbsen',
  'curry',
  'linsen',
  'kartoffeln',
  'chili',
];
const slotDate = (slot) => M.offset(state.start, slot);
const eveningName = (slot) =>
  new Date(slotDate(slot) + 'T12:00:00').toLocaleDateString('de-DE', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  });
function dinner(slot) {
  const d = state.dinners[slot] || { id: menu[slot], extra: state.people };
  return { slot, r: recipe(d.id), extra: d.id ? d.extra : 0, qty: d.id ? state.people + d.extra : 0 };
}
const weekMenu = (w) => Array.from({ length: 7 }, (_, i) => dinner((w - 1) * 7 + i));
const sumExtras = (arr) => arr.reduce((sum, d) => sum + d.extra, 0);
function todaySlot() {
  return menu.findIndex((_, slot) => slotDate(slot) === M.localDate());
}
function recipeRail() {
  const slot = todaySlot(),
    current = slot >= 0 ? dinner(slot) : null;
  const list = current?.r ? [current.r, ...R.filter((r) => r !== current.r)] : R;
  return list
    .slice(0, 6)
    .map((r, i) => recipeCard(r, i === 0 && current?.r ? current : null))
    .join('');
}
function weekTabs(w, action) {
  return `<div class="segments">${S.weeks.map((v, i) => btn(action, 'Woche ' + (i + 1), w === i + 1 ? 'on' : '', i + 1, `aria-pressed="${w===i+1}"`)).join('')}</div>`;
}
function menuOverview(w) {
  const meals = weekMenu(w).filter((d) => d.r);
  return (
    heading('Kochen für später', 'calendar', 'Kochkalender') +
    `<div class="panel">${meals.length ? dinnerLine(meals.find((d) => slotDate(d.slot) === M.localDate()) || meals[0]) : ''}
      ${linkRow('calendar', 'calendar-days', meals.length + ' Kochabende · ' + sumExtras(meals) + ' extra', 'Woche ' + w + ' anpassen und einkaufen', w)}</div>`
  );
}
function dinnerLine({ slot, r, qty }) {
  return `<div class="line dinner">${btn(
    r ? 'openDinner' : 'editDinner',
    `${r ? photo(r) : bubble('Gekocht')}<span class="grow"><small>${eveningName(slot)}${r ? ' · ' + portions(qty) : ''}</small><strong>${r ? r.title : 'Freier Abend'}</strong></span>`,
    'grow linkrow mini-recipe',
    slot
  )}
    ${ib('editDinner', 'pencil', 'Kochabend ändern · ' + eveningName(slot), slot, 'plain')}</div>`;
}
function calendarPage() {
  const w = view.week,
    meals = weekMenu(w),
    month = menu.map((_, i) => dinner(i));
  const extra = sumExtras(month);
  return (
    pageTitle('Kochkalender', '', true) +
    weekTabs(w, 'menuWeek') +
    `<div class="banner"><span class="overline">${people()} · 4 Wochen</span>
      <h2>${btn('cookingSummary', extra + ' Extraportionen geplant' + icon('chevron-right',18),'calendar-total')}</h2>
      <p>${extra >= state.people ? 'Das entspricht ' + Math.floor(extra / state.people) + ' weiteren Abendessen für deinen Haushalt. ' : ''}Kühlplatz prüfen. Erst eingelagerte Portionen zählen zum Kühlvorrat.</p>
      ${rowLinks(quick('setExtras','Alle Abende anpassen','','sliders-horizontal'),quick('cooked','Kühlvorrat'))}</div>
    ${heading('Woche ' + w + ' · ' + sumExtras(meals) + ' extra')}
    <div class="panel">${meals.map(dinnerLine).join('')}</div>
    <p class="fine">Vorschläge für sieben Abende. Tippe auf den Stift, um ein Gericht zu tauschen, die Portionen zu ändern oder einen Abend freizuhalten.</p>
    ${meals.some((d) => d.r) ? btn('weeklyCart', icon('shopping-basket', 19) + 'Zutaten für Woche ' + w, 'primary wide', w) : ''}`
  );
}
function weekIngredients(w) {
  const combined = new Map();
  for (const d of weekMenu(w)) {
    if (!d.r) continue;
    for (const i of d.r.ingredients) {
      const k = i.name + '|' + i.unit;
      if (!combined.has(k)) combined.set(k, { ...i, amount: 0 });
      combined.get(k).amount += i.amount * d.qty;
    }
  }
  return [...combined.values()];
}
Object.assign(actions, {
  calendar: (w) => go('calendar', { week: +w || view.week || M.currentWeek(state) }),
  menuWeek: (w) => {
    view.week = +w;
    render(0);
  },
  openDinner: (slot) => {
    const d = dinner(+slot);
    go('recipe', { id: d.r.id, slot: +slot });
  },
  editDinner: (i) => {
    const d = dinner(+i);
    modal(
      eveningName(+i),
      `
      ${field('Abendessen', choose('dish', Object.fromEntries([['', 'Freier Abend'], ...R.filter((r) => r.category !== 'Ohne Kochen').map((r) => [r.id, r.title])]), d.r?.id || ''))}
      ${field('Extraportionen für später', input('extra', d.extra, 'type="number" min="0" max="48" inputmode="numeric" required'))}
      <p class="fine">Zum Abendessen kommen ${portions(state.people)} für den Haushalt dazu. Freie Abende zählen mit null Portionen.</p>
      ${submit('Kochabend speichern')}`,
      'dinner',
      i
    );
  },
  setExtras: () =>
    modal(
      'Alle Kochabende',
      `
    ${field('Extraportionen pro Kochabend', input('extra', state.people, 'type="number" min="0" max="48" inputmode="numeric" required'))}
    <p class="fine">Ersetzt die bisher geplanten Extraportionen aller vier Wochen. Gerichte und freie Abende bleiben erhalten. Die Einkaufsliste ändert sich erst, wenn du Zutaten hinzufügst.</p>
    ${submit('Für alle Kochabende übernehmen')}`,
      'extras'
    ),
  weeklyCart: (w) => {
    const ingredients = weekIngredients(+w);
    modal(
      'Woche ' + w + ' einkaufen',
      `${field('Markt', pickMarket(state.market))}
      <p class="fine">Gleiche Zutaten sind zusammengezählt. Wähle ab, was schon da ist. Ausgewählte Mengen kommen zur bestehenden Liste hinzu.</p>
      <div class="checks">${ingredients.map((x, i) => `<label class="line"><input type="checkbox" name="items" checked value="${i}"><span class="grow">${x.name}</span><b>${amount(x.amount, x.unit)}</b></label>`).join('')}</div>
      ${submit('Zutaten hinzufügen', 'list-plus')}`,
      'weeklyCart',
      w
    );
  },
});
forms.dinner = (d, i) => {
  state.dinners[i] = { id: d.dish, extra: +d.extra };
  save();
  closeSheet();
  render();
  toast('Kochabend gespeichert');
};
forms.extras = (d) => {
  menu.forEach((_, i) => {
    const entry = dinner(i);
    if (entry.r) state.dinners[i] = { id: entry.r.id, extra: +d.extra };
  });
  save();
  closeSheet();
  render();
  toast('Portionen angepasst');
};
forms.weeklyCart = ({ market }, w, fd) => {
  const items = fd.getAll('items');
  if (!items.length) {
    sheet.querySelector('.fine').textContent = 'Wähle mindestens eine Zutat.';
    return;
  }
  M.addIngredients(state, { ingredients: weekIngredients(+w) }, 1, items, market);
  save();
  go('shop', {market});
  toast(items.length + ' Zutaten übernommen');
};
