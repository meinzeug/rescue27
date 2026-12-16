'use strict';
const tabs = [
  ['home', 'house', 'Heute'],
  ['plan', 'calendar-days', 'Plan'],
  ['recipes', 'chef-hat', 'Rezepte'],
  ['shop', 'shopping-basket', 'Einkauf'],
  ['stock', 'package-open', 'Vorrat'],
];
function render(scroll = window.scrollY) {
  const sections = {
    home,
    plan: planPage,
    calendar: calendarPage,
    recipes: recipesPage,
    stock: stockPage,
    bbk: bbk.page,
    gear: gearPage,
    shop: shoppingPage,
    recipe: recipePage,
    cook: cookPage,
    settings: settingsPage,
    calcs: calcsPage,
    guide: guidePage,
  };
  const page = view.page;
  app.innerHTML = sections[page]();
  const section =
    {
      calendar: 'plan',
      gear: 'stock',
      bbk: 'stock',
      recipe: 'recipes',
      cook: 'recipes',
      settings: 'home',
      calcs: 'home',
      guide: 'recipes',
    }[page] || page;
  nav.hidden = page === 'cook';
  nav.innerHTML = tabs
    .map(([id, i, label]) =>
      btn(
        'tab',
        `<span>${icon(i, 23)}${id === 'shop' && state.cart.length ? `<em>${state.cart.length}</em>` : ''}</span>${label}`,
        'navitem',
        id,
        id === section ? 'aria-current="page"' : ''
      )
    )
    .join('');
  const selected = app.querySelector('.chip.on');
  if (selected)
    selected.parentNode.scrollLeft = Math.max(
      0,
      selected.offsetLeft - window.innerWidth / 2 + selected.offsetWidth / 2
    );
  window.scrollTo(0, scroll);
}
function home() {
  const s = M.summary(state),
    week = M.currentWeek(state),
    { tasks } = S.weeks[week - 1];
  const checked = tasks.filter((t) => state.done[t.id]).length;
  const urgent = state.stock.filter((r) => r.date && r.date <= M.offset(M.localDate(), 3));
  const stats = [
    [
      'Wasser',
      'droplet',
      fmt(Math.min(s.liters, 9999)) + (s.liters > 9999 ? '+' : '') + ' / ' + fmt(s.waterGoal) + ' l',
      'water',
    ],
    ['Essen', 'utensils', (s.foodDays > 999 ? '999+' : s.foodDays) + ' / ' + state.days + ' Tage', 'food'],
    ['Ausrüstung', 'backpack', s.ready + ' / ' + s.equipment + ' Artikel', 'gear'],
  ];
  return `<header class="between topbar">${embedded ? '<strong class="pantry-heading">Mein Haushalt</strong>' : logo}<div class="inline">${btn('settings', icon('users-round', 17) + people() + icon('chevron-down', 14), 'people')}${ib('settings', 'settings', 'Einstellungen', '', 'plain')}</div></header>
    <section class="summary">
      <div class="hero">
        <img src="img/pantry.webp" alt="" class="pantry-art">
        <div class="hero-copy">
          ${btn('calculations', 'Dein Notvorrat' + icon('info', 15), 'hero-label')}
          <h1 class="count"><button type="button" class="count-link" data-action="calculations"><b>${s.days > 99 ? '99+' : s.days}</b><span>von ${state.days} Tagen</span></button></h1>
          ${meter(s.days, state.days)}
          ${btn('addStock', icon('plus', 18) + 'Einlagern', 'primary compact')}
        </div>
      </div>
      <div class="stats">${stats.map(([label, i, value, id]) => btn('stat', `<span>${icon(i, 17)}${label}${icon('chevron-right',12)}</span><strong>${value}</strong>`, 'stat ' + id, id)).join('')}</div>
    </section>
    ${urgent.length ? `<div class="panel mt">${linkRow('due', 'calendar-clock', 'Fristen prüfen', urgent.length + ' bald fällig oder überfällig')}</div>` : ''}
    ${state.cook ? `<div class="panel mt">${linkRow('resume', 'cooking-pot', 'Weiterkochen', recipe(state.cook.id).title + ' · Schritt ' + (state.cook.index + 1))}</div>` : ''}
    ${heading('Dein 4-Wochen-Plan', 'plan', 'Zum Plan')}
    ${btn(
      'plan',
      `<div class="weekline"><span class="calendarIcon">${icon('calendar-check', 25)}</span><div class="grow"><small>Woche ${week} von 4</small><strong>${S.weeks[week - 1].title}</strong></div>${icon('chevron-right', 21)}</div>
      <div class="weektrack">${S.weeks.map((w, i) => `<span class="${i + 1 === week ? 'now' : ''} ${w.tasks.every((t) => state.done[t.id]) ? 'checked' : ''}"></span>`).join('')}</div>
      <div class="between caption"><span>${checked} von ${tasks.length} Aufgaben erledigt</span><span>${shortDate(M.offset(state.start, (week - 1) * 7))} – ${shortDate(M.offset(state.start, 7 * week - 1))}</span></div>`,
      'panel weekcard'
    )}
    ${bbk.entry()}
    <div class="panel mt">${linkRow('calendar','calendar-days','Kochkalender','Abende, Portionen und Wochenzutaten')}${state.cart.length ? linkRow('shopping','shopping-basket','Einkaufsliste',state.cart.filter(r=>!r.checked).length+' offen · '+state.cart.length+' insgesamt') : ''}</div>
    ${heading('Heute vorkochen', 'allRecipes', 'Alle Rezepte')}
    <div class="rail">${recipeRail()}</div>
    ${s.portions ? `<div class="panel mt">${linkRow('cooked', 'snowflake', portions(s.portions) + ' vorgekocht', 'Kühlvorrat ansehen')}</div>` : ''}
    <div class="panel mt">${linkRow('guide', 'shield-check', 'Sicher aufbewahren', 'Einkochen, kühlen und einfrieren')}</div>`;
}
function planPage() {
  const w = view.week || M.currentWeek(state),
    plan = M.plan(state, w),
    week = S.weeks[w - 1];
  const missing = plan.rows.filter((r) => r.need),
    toBuy = missing.filter((r) => r.buy);
  const step = (w * state.days) / 4;
  return (
    pageTitle('4-Wochen-Plan', ib('settings', 'settings-2', 'Plan anpassen')) +
    `${weekTabs(w, 'week')}
    <section class="banner"><span class="overline">${shortDate(M.offset(state.start, (w - 1) * 7))} – ${shortDate(M.offset(state.start, w * 7 - 1))} · ${people()}</span>
    <h2>${week.title}</h2><p>${week.description}</p>${meter(plan.complete, plan.total)}
    <small>${plan.complete} von ${plan.total} Aufgaben und Vorratszielen erreicht</small>
    ${rowLinks(quick('planGoals','Vorratsziele'), quick('calendar','Kochabende',w), quick('shopping','Einkauf'))}</section>
    ${bbk.entry()}
    ${heading('Diese Woche')}
    <div class="panel">${week.tasks
      .map(
        (
          t
        ) => `<div class="line task">${btn('task', state.done[t.id] ? icon('check', 16) : '', 'tick ' + (state.done[t.id] ? 'yes' : ''), t.id, `aria-label="${t.title}" aria-pressed="${!!state.done[t.id]}"`)}
      <details class="grow"><summary>${t.title}</summary><p>${t.detail}</p></details></div>`
      )
      .join('')}</div>
    ${menuOverview(w)}
    <div id="weekly-goals">${heading('Vorratsziele', 'calculations', 'Berechnung')}</div>
    <p class="muted">Bis Ende der Woche sind ${fmt(step)} ${step === 1 ? 'Tag' : 'Tage'} für ${people()} vorgesehen. Mengen gelten insgesamt, inklusive der Vorwochen.</p>
    ${toBuy.length ? btn('planCart', icon('list-plus') + toBuy.length + ' fehlende Artikel planen', 'primary wide', w) : btn('shopping', icon('shopping-basket') + (missing.length ? 'Einkaufsliste ansehen' : 'Einkauf öffnen'), 'secondary wide')}
    <div class="panel mt">${plan.rows
      .map(({ p, have, want, need, pending }) =>
        btn(
          'product',
          `
      ${bubble(p.category)}<span class="grow"><strong>${p.name}</strong><small>${p.pack}${need && pending ? ' · ' + pending + ' auf Liste' : ''}</small></span><b>${have} / ${want}</b>${icon(need ? 'plus' : 'circle-check', 18)}`,
          'line linkrow',
          p.id
        )
      )
      .join('')}</div>
    <p class="fine">Stückzahlen je Packungsgröße. Tippe auf einen Artikel, um vorhandene Bestände einzutragen. Andere Wassergrößen werden in Flaschen umgerechnet. Eigene Lebensmittel zählen zur Reichweite, die Beispielliste bleibt separat.</p>
    ${w < 4 ? btn('week', 'Woche ' + (w + 1) + ' ansehen' + icon('arrow-right', 18), 'secondary wide', w + 1) : ''}`
  );
}
function settingsPage() {
  return (
    pageTitle('Dein Haushalt', '', true) +
    `<form data-form="settings" class="panel formbox">
    ${field('Personen im Haushalt', choose('people', Object.fromEntries(Array.from({ length: 12 }, (_, i) => [i + 1, i + 1 + (i ? ' Personen' : ' Person')])), state.people))}
    ${field('Vorratsziel', choose('days', Object.fromEntries([7, 10, 14, 30, 60, 90].map((d) => [d, d + ' Tage'])), state.days))}
    ${field('Start des 4-Wochen-Plans', input('start', state.start, 'type="date" required min="2000-01-01" max="' + M.localDate() + '"'))}
    ${field('Bevorzugter Markt', pickMarket(state.market))}
    <p class="fine">Der Plan rechnet mit Erwachsenen-Richtwerten. Passe die Auswahl an Kinder, Allergien und besondere Bedürfnisse an. Änderungen lassen deine Vorräte und die Einkaufsliste unberührt.</p>
    ${submit('Speichern')}</form>
    <div class="panel mt">${linkRow('calculations', 'info', 'So rechnet rescue27')}${linkRow('guide', 'shield-check', 'Sicher aufbewahren')}</div>
    <p class="fine">RESCUE27 · Vorräte<br>Alle Eingaben bleiben auf diesem Gerät. Beim Löschen der App-Daten oder Deinstallieren gehen sie verloren. Externe Links öffnen sich im Browser.</p>`
  );
}
function calcsPage() {
  const s = M.summary(state);
  return (
    pageTitle('Deine Reichweite', '', true) +
    `<section class="banner"><span class="overline">${people()} · Ziel ${days(state.days)}</span>
    <h2>${days(s.days)} ohne Strom</h2><p>Wasser für ${days(s.waterDays)} und Essen für ${days(s.foodDays)}. Der kleinere Wert zählt.</p>${rowLinks(quick('settings','Ziel ändern'),quick('plan','Wochenplan'))}</section>
    <article class="prose"><h2>Wasser und Essen</h2>
    <p><strong>${fmt(s.liters)} von ${fmt(s.waterGoal)} l</strong> Trinkwasser. Gerechnet wird mit 1,5 l zum Trinken und 0,5 l zum Kochen je Person und Tag. Brauchwasser kommt dazu.</p>${rowLinks(quick('stockCategory','Trinkwasser ansehen','Wasser'),quick('bbk','Wasser planen'))}
    <p><strong>${fmt(s.kcal)} von ${fmt(s.energyGoal)} kcal</strong> aus ungekühlt haltbaren, direkt essbaren Lebensmitteln. Als Planwert dienen 2.200 kcal pro erwachsener Person und Tag. Bereits fällige Einträge zählen ab dem Folgetag nicht mehr.</p>${rowLinks(quick('stockCategory','Essensvorrat','Essen'),quick('recipeFilter','Ohne Kochen','Ohne Kochen'))}
    <h2>Was der Wert aussagt</h2><p>Die Reichweite ist eine Schätzung in ganzen Tagen. Packungsgrößen und Energiegehalt können abweichen. Persönlicher Bedarf, Nährstoffverteilung, Medikamente und Ausrüstung sind gesondert zu prüfen. Berücksichtige Kinder, Haustiere, Hitze, Erkrankungen und Allergien.</p>
    <p>Der Einkaufsvorschlag verteilt ganze Packungen auf vier Wochen. Das BBK empfiehlt möglichst zehn Tage. Dein eigenes Ziel darf darüber oder darunter liegen. Prüfe bei langen Zeiträumen Lagerplatz, Gewicht und Haltbarkeit.</p>
    <h2>Gekochte Portionen</h2><p>Deine ${portions(s.portions)} im Kühl- und Gefriervorrat sind separat vermerkt. Sie brauchen eine durchgehende Kühlkette und oft Strom zum Aufwärmen. Datumsangaben sind Erinnerungen und keine Sicherheitsgarantie.</p>${rowLinks(quick('cooked','Portionen ansehen'),quick('guide','Kühlzeiten'))}
    <h2>Quellen</h2><p><a href="https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/So-koennen-Sie-sich-vorbereiten/Bevorraten/bevorraten_node.html">BBK · Essen und Trinken bevorraten</a></p>
    <p><a href="https://www.ernaehrungsvorsorge.de/private-vorsorge/notvorrat/vorratstabelle/">BLE · Beispielvorrat für Erwachsene</a></p>
    <p><a href="https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/Ratgeber-Checkliste/ratgeber-checkliste_node.html">BBK · Checkliste für Krisen</a></p></article>`
  );
}
Object.assign(actions, {
  allRecipes: () => go('recipes'),
  plan: () => go('plan'),
  shopping: () => go('shop', {market:'Alle'}),
  week: (id) => {
    view.week = Number(id);
    render(0);
  },
  task: (id) => {
    state.done[id] = !state.done[id];
    save();
    render();
  },
  planCart: (w) => {
    const rows = M.plan(state, +w).rows.filter((r) => r.buy);
    modal(
      'Woche ' + w + ' einkaufen',
      `<p>Vorhandene Packungen und Artikel auf deiner Liste sind bereits abgezogen. Wähle aus, was du hier kaufen möchtest.</p>${field('Markt', pickMarket(state.market))}
      <div class="preview checks">${rows.map((r) => `<label class="line"><input type="checkbox" name="items" checked value="${r.p.id}"><span class="grow">${r.p.name} · ${r.p.pack}</span><b>× ${r.buy}</b></label>`).join('')}</div>
      ${submit('Auf die Einkaufsliste', 'list-plus')}`,
      'planCart',
      w
    );
  },
});
forms.planCart = ({ market }, w, fd) => {
  const selected = fd.getAll('items');
  if (!selected.length) {
    sheet.querySelector('p').textContent = 'Wähle mindestens einen Artikel.';
    return;
  }
  const n = M.addPlan(state, +w, market, selected);
  save();
  go('shop', {market});
  toast(n + ' Artikel auf die Liste gesetzt');
};
forms.settings = (d) => {
  const changed = state.people !== +d.people;
  Object.assign(state, { people: +d.people, days: +d.days, market: d.market, start: d.start });
  if (changed) state.servings = {};
  save();
  back();
  toast('Haushalt gespeichert');
};
if (embedded) {
  // Start only once, after the correct profile has been read successfully.
  window.startPantry = (saved, page) => {
    if (saved !== null) Object.assign(state, saved);
    openPantryTarget(page, true);
    delete window.startPantry;
    window.jumpPantry = key => openPantryTarget(key);
    window.pantryHasDraft = () => pantryDraftOpen() || !!view.chosen?.size ||
      historyStack.some(entry => !!entry.view.chosen?.size);
    return document.getElementById('main').children.length > 0;
  };
} else {
  render(0);
  if (readError) toast('Gespeicherte Daten waren nicht lesbar.');
  else save();
}
let lastDate = M.localDate();
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && lastDate !== M.localDate() && !pantryDraftOpen()) {
    lastDate = M.localDate();
    render();
  }
});
