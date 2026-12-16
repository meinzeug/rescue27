'use strict';

// The checklist is another view of the household. Only normal cart/stock
// entries are saved. Search, selection and the 3/10-day comparison stay local
// to this visit, including when returning from another screen.
const bbk = (() => {
  const { groups, sources } = window.BBK_DATA;
  const items = groups.flatMap((group) => group.items);
  const byId = new Map(items.map((entry) => [entry.id, entry]));
  const item = (id) => byId.get(id);
  const water = items.find((entry) => entry.product === 'water');
  const decimal = new Intl.NumberFormat('de-DE', { maximumFractionDigits: 3 });
  const amount = (qty, unit) =>
    decimal.format(qty) + ' ' + esc(qty === 1 ? unitLabels[unit] || unit : unit);
  const quantity = (qty) =>
    input('qty', qty, 'type="number" step="0.001" min="0.001" max="99999" inputmode="decimal" required');
  const pack = (entry) => M.products[entry.product]?.pack;
  const label = (entry) => esc(entry.unit) + (pack(entry) ? ' à ' + esc(pack(entry)) : '');
  const foodNote = (entries) =>
    entries.some((entry) => !entry.product && entry.category === 'Essen')
      ? '<p class="fine">Lebensmittel ohne Katalogpackung landen zunächst unter „Kochvorrat oder ungeprüft“ mit 0 kcal. Prüfe im Vorrat die Lagerung und ergänze die Kalorien vom Etikett.</p>'
      : '';
  // A full render follows every saved change. Keep searches and filters
  // cheap even on a phone with a long inventory history.
  const snapshot = new Map();
  function refreshStatus() {
    for (const entry of items) snapshot.set(entry.id, M.bbkStatus(state, entry));
  }
  const status = (entry) => snapshot.get(entry.id);
  const count = (entries, key) => entries.filter((entry) => status(entry)[key] > 0).length;
  function entry() {
    refreshStatus();
    return `<div class="panel bbk-entry">${linkRow('bbk', 'list-checks', 'BBK-Empfehlungen',
      count(items, 'have') + ' vorhanden · ' + count(items, 'pending') + ' geplant')}</div>`;
  }
  function waterCard() {
    const { have, goal, pending, missing, buy } = M.bbkWater(state, view.horizon);
    const left = Math.max(0, missing - pending);
    return `<section class="bbk-water">
      <div class="between"><h2>${icon('droplet', 20)} Wasser</h2>
      <div class="bbk-period" role="group" aria-label="Wasser für">
        ${[3, 10].map((n) => btn('bbkDays', days(n), '', n, `aria-pressed="${n === view.horizon}"`)).join('')}
      </div></div>
      ${btn('stockCategory','<b>'+amount(have, 'l')+'</b> von '+amount(goal,'l')+' vorhanden'+icon('chevron-right',15),'water-value','Wasser')}
      ${meter(have, goal)}
      <p>${btn('bbkCart',amount(pending, 'l')+' geplant'+icon('chevron-right',14),'water-planned',water.id)} · ${amount(left, 'l')} noch einzuplanen</p>
      ${buy && water ? btn('bbkWater', icon('list-plus', 19) + amount(buy, water.unit) + ' à ' + esc(pack(water)) + ' einplanen', 'primary wide') : ''}
      <small>${people()} · 2 l pro Person und Tag zum Trinken und Kochen. Dein Ziel von ${state.days} Tagen bleibt gleich.</small>
    </section>`;
  }
  const link = (source) =>
    `<a class="bbk-source" href="${esc(source.url)}">${icon('external-link', 16)}${esc(source.title)}</a>`;
  const normalize = (s) => s.toLowerCase().replace(/ä/g, 'ae').replace(/ö/g, 'oe')
    .replace(/ü/g, 'ue').replace(/ß/g, 'ss').replace(/[-/]/g, ' ');
  function itemRow(entry) {
    const { have, pending } = status(entry);
    return `<div class="bbk-item"><label class="bbk-choice">
      <input type="checkbox" name="bbkSelect" value="${esc(entry.id)}" ${view.chosen.has(entry.id) ? 'checked' : ''}>
      <span class="grow"><strong>${esc(entry.name)}</strong>
        <small>${label(entry)}</small>
      </span></label>
        ${have ? btn('bbkStock',icon('package-check',16)+amount(have,entry.unit)+' vorhanden'+icon('chevron-right',14),'bbk-have',entry.id) : ''}
        ${pending ? btn('bbkCart',icon('shopping-basket',16)+amount(pending,entry.unit)+' geplant'+icon('chevron-right',14),'bbk-planned',entry.id) : ''}
    </div>`;
  }
  function results() {
    const terms = normalize(query.trim()).split(/\s+/).filter(Boolean);
    let matches = 0;
    const sections = groups.map((group) => {
      const shown = group.items.filter((entry) => {
        const { have, pending } = status(entry);
        if (filter === 'Offen' && (have || pending)) return false;
        if (filter === 'Vorhanden' && !have) return false;
        if (filter === 'Geplant' && !pending) return false;
        const text = normalize([group.title, entry.name, entry.category, entry.unit, pack(entry)].join(' '));
        return terms.every((term) => text.includes(term));
      });
      if (!shown.length) return '';
      matches += shown.length;
      const src = sources.find((s) => s.id === group.source);
      const expanded = terms.length || filter !== 'Alle' || view.expanded.has(group.id);
      return `<details class="panel bbk-group" data-group="${esc(group.id)}" ${expanded ? 'open' : ''}>
        <summary>${bubble(group.items[0].category)}<span class="grow"><strong>${esc(group.title)}</strong>
        <small>${shown.length} Artikel · ${count(shown, 'have')} vorhanden · ${count(shown, 'pending')} geplant</small></span></summary>
        ${shown.map(itemRow).join('')}
        <div class="bbk-tips"><strong>${icon('lightbulb', 18)} Tipps für deinen Haushalt</strong>
        <ul>${group.tips.map((tip) => `<li>${esc(tip)}</li>`).join('')}</ul>
        ${src ? link(src) : ''}</div>
      </details>`;
    }).join('');
    if (!matches)
      return empty('Keine passenden Artikel', 'Versuche einen anderen Begriff oder zeige alle Artikel an.',
        'search', btn('bbkClear', 'Alle Artikel zeigen', 'secondary'));
    return `<p class="bbk-hint" role="status">${matches} Artikel · Wähle einen oder mehrere aus.</p>${sections}`;
  }
  function dock() {
    if (!view.chosen.size) return '';
    return `<div class="bbk-dock"><div class="between">
      <strong role="status">${view.chosen.size} ausgewählt</strong>
      ${btn('bbkReset', 'Auswahl löschen', 'link')}</div>
      <div class="pair">${btn('bbkAdd', icon('package-check', 18) + 'Schon da', 'secondary', 'stock')}
      ${btn('bbkAdd', icon('list-plus', 18) + 'Einkauf', 'primary', 'cart')}</div>
    </div>`;
  }
  function page() {
    refreshStatus();
    return pageTitle('BBK-Empfehlungen', '', true) +
      `<div class="bbk">
        ${waterCard()}
        <h2>Deine Checkliste</h2>
        <div class="bbk-counts">
          ${btn('bbkFilter',icon('package-check',18)+count(items,'have')+' vorhanden'+icon('chevron-right',14),'bbk-summary','Vorhanden')}
          ${btn('bbkFilter',icon('shopping-basket',18)+count(items,'pending')+' geplant'+icon('chevron-right',14),'bbk-summary','Geplant')}
        </div>
        <p class="fine">Gezählt werden Artikelarten. Ein Artikel kann schon da sein und zusätzlich auf der Liste stehen. Prüfe die Mengen für deinen Haushalt.</p>
        <label class="search">${icon('search', 20)}<input type="search" value="${esc(query)}" placeholder="Artikel oder Gruppe suchen" aria-label="Artikel oder Gruppe suchen" id="bbk-query"></label>
        ${chips(['Alle', 'Offen', 'Geplant', 'Vorhanden'])}
        <div id="bbk-results">${results()}</div>
        <details class="panel bbk-sources">
          <summary>Quellen und Einordnung</summary>
          <p>Auswahl nach Empfehlungen des Bundesamts für Bevölkerungsschutz und Katastrophenhilfe (BBK). Packungsgrößen und Einkaufsbeispiele stammen von RESCUE27. Die Links öffnen sich online.</p>
          ${sources.map(link).join('')}
        </details>
        <div id="bbk-selection">${dock()}</div>
      </div>`;
  }

  document.addEventListener('toggle', (event) => {
    const target = event.target;
    if (view.page !== 'bbk' || !target.dataset?.group || !target.isConnected || query.trim() || filter !== 'Alle') return;
    if (target.open) view.expanded.add(target.dataset.group);
    else view.expanded.delete(target.dataset.group);
  }, true);
  document.addEventListener('input', (event) => {
    if (event.target.id !== 'bbk-query') return;
    query = event.target.value;
    $('#bbk-results').innerHTML = results();
  });
  document.addEventListener('change', (event) => {
    const el = event.target;
    if (el.name !== 'bbkSelect' || view.page !== 'bbk') return;
    $('#notice').classList.remove('visible');
    if (el.checked) view.chosen.add(el.value);
    else view.chosen.delete(el.value);
    $('#bbk-selection').innerHTML = dock();
    const bar = $('.bbk-dock');
    if (bar && el.getBoundingClientRect().bottom > bar.getBoundingClientRect().top)
      el.scrollIntoView({ block: 'center' });
  });

  function confirm(entries, destination, suggested = 1) {
    const cart = destination === 'cart';
    const rows = entries.map((entry) => {
      const { have, pending } = status(entry);
      return `<section class="bbk-add">
        ${input('items', entry.id, 'type="hidden"')}
        <strong>${esc(entry.name)}</strong>
        <small>${amount(have, entry.unit)} vorhanden · ${amount(pending, entry.unit)} geplant</small>
        ${field('Zusätzliche Menge in ' + label(entry),
          entry.product ? numeric('qty', suggested) : quantity(suggested))}
      </section>`;
    });
    modal(cart ? 'Einkauf planen' : 'Schon vorhanden',
      `<p>Trage nur die zusätzliche Menge ein. Jeder Eintrag kommt zum bisherigen Stand dazu.</p>
       ${cart ? field('Markt', pickMarket(state.market)) : ''}
       ${rows.join('')}
       ${entries.length === 1 ? dateField() : '<small>Einzelne Prüfdaten kannst du später je Artikel ergänzen.</small>'}
       ${foodNote(entries)}
       <p id="bbk-error" role="alert" hidden></p>
       ${submit(cart ? 'Auf die Einkaufsliste' : 'In den Vorrat eintragen', cart ? 'list-plus' : 'package-check')}`,
      'bbk', destination);
  }
  const initial = () => ({ page:'bbk', chosen:new Set(), expanded:new Set(), horizon:10 });
  Object.assign(actions, {
    bbk: () => go('bbk', initial()),
    bbkDays: (id) => {
      view.horizon = Number(id);
      $('.bbk-water').outerHTML = waterCard();
    },
    bbkWater: () => {
      const { buy } = M.bbkWater(state, view.horizon);
      if (buy && water) confirm([water], 'cart', buy);
    },
    bbkAdd: (destination) => confirm([...view.chosen].map(item), destination),
    bbkReset: () => {
      view.chosen.clear();
      for (const el of app.querySelectorAll('[name="bbkSelect"]')) el.checked = false;
      $('#bbk-selection').innerHTML = '';
    },
    bbkClear: () => {
      query = '';
      filter = 'Alle';
      render();
      $('#bbk-query').focus();
    },
  });
  forms.bbk = (data, destination, fd) => {
    const ids = fd.getAll('items');
    const quantities = fd.getAll('qty');
    const market = data.market || state.market;
    // Stage a batch so that a full list or one bad quantity cannot leave a
    // partial purchase behind when the user corrects the dialog and retries.
    const draft = { ...state, [destination]: state[destination].slice() };
    if (!ids.length || !ids.every((id, index) =>
      M.addBbk(draft, item(id), Number(quantities[index]), destination, market, data.date || ''))) {
      const error = $('#bbk-error');
      error.textContent = 'Keine Änderung gespeichert. Prüfe Mengen und Datum oder schaffe Platz auf der Liste.';
      error.hidden = false;
      return;
    }
    state[destination] = draft[destination];
    for (const id of ids) view.chosen.delete(id);
    save();
    closeSheet();
    if (destination === 'cart') marketFilter = market;
    render();
    toast(ids.length + (destination === 'cart' ? ' Artikel auf die Einkaufsliste gesetzt' : ' Artikel eingelagert'));
  };

  return { page, entry, item, amount, quantity, foodNote, initial };
})();
