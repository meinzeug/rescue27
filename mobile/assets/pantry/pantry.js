'use strict';
const categories = Object.keys(catIcons);
const byId = (id) => state.stock.find((row) => row.id === id);
const cartById = (id) => state.cart.find((row) => row.id === id);
const productInfo = (row) => M.products[row.product] || row;
const dueSoon = (row) => row.date && row.date <= M.offset(M.localDate(), 3);
const unitLabels = {
  Stück: 'Stück',
  Packungen: 'Packung',
  Flaschen: 'Flasche',
  Gläser: 'Glas',
  Dosen: 'Dose',
  Portionen: 'Portion',
  Sets: 'Set',
  Rollen: 'Rolle',
  Päckchen: 'Päckchen',
};
function unitCount(qty, unit) {
  return fmt(qty) + ' ' + esc(qty === 1 ? unitLabels[unit] || unit : unit);
}
function stockPage() {
  const s = M.summary(state);
  return (
    pageTitle('Mein Vorrat', ib('addStock', 'plus', 'Vorrat hinzufügen', '', 'round dark')) +
    `<section class="banner stockbanner"><button type="button" class="stock-value" data-action="calculations"><strong>${days(s.days)}</strong><small>ohne Strom ${icon('chevron-right',13)}</small></button>
      <button type="button" class="stock-value" data-action="cooked"><strong>${portions(s.portions)}</strong><small>vorgekocht ${icon('chevron-right',13)}</small></button>${ib('calculations', 'info', 'Reichweite verstehen', '', 'plain')}</section>
    ${stockSummary(s)}
    ${view.scope === 'own' ? focusNotice('Eigene Artikel') : ''}
    ${view.bbkItem ? focusNotice(bbk.item(view.bbkItem).name) : ''}
    ${bbk.entry()}
    ${searchBox('Vorrat durchsuchen')}${chips(['Alle', 'Bald fällig', ...categories])}
    <div id="results">${stockResults()}</div>
    ${state.stock.length ? btn('addStock', icon('plus', 18) + 'Vorrat hinzufügen', 'secondary wide mt') : ''}
    <div class="panel mt">${linkRow('guide', 'shield-check', 'Sicher aufbewahren')}</div>`
  );
}
function stockResults() {
  const rows = state.stock
    .filter((r) => {
      const p = productInfo(r);
      return (
        stockMatches(r) && (filter === 'Alle' || filter === p.category || (filter === 'Bald fällig' && dueSoon(r))) &&
        [p.name, p.category, r.place, r.barcode].join(' ').toLowerCase().includes(query.trim().toLowerCase())
      );
    })
    .sort((a, b) => (a.date || 'z').localeCompare(b.date || 'z'));
  if (!state.stock.length)
    return empty(
      'Was hast du schon da?',
      'Trage Wasser, Essen und Ausrüstung ein. Der Plan zieht deinen Bestand automatisch ab.',
      'package-open',
      btn('addStock', icon('plus', 18) + 'Ersten Vorrat eintragen', 'primary')
    );
  if (!rows.length) return empty('Keine passenden Einträge', 'Ändere die Suche oder den Filter.', 'search',btn('clearScope','Alle Einträge zeigen','secondary'));
  return `<div class="panel">${rows
    .map((r) => {
      const p = productInfo(r);
      const date = r.date
        ? `<small class="${dueSoon(r) ? 'warning' : ''}">${M.expired(r, M.localDate()) ? 'Überfällig' : r.recipe ? 'Prüfen' : 'Datum'} · ${dateText(r.date)}${r.checkTime ? ' · ' + r.checkTime : ''}</small>`
        : '';
      return btn(
        'editStock',
        `${bubble(p.category)}<span class="grow"><strong>${esc(p.name)}</strong>
      <small>${r.product ? unitCount(r.qty, p.unit) : bbk.amount(r.qty, p.unit)}${p.pack ? ' à ' + esc(p.pack) : r.liters ? ' à ' + fmt(r.liters) + ' l' : ''} · ${esc(r.place)}</small>${date}</span>${icon('chevron-right', 18)}`,
        'line linkrow',
        r.id
      );
    })
    .join('')}</div>
  <p class="fine">Nach Datum sortiert. Tippe auf einen Eintrag, um Mengen zu ändern oder Verbrauch zu buchen. Überfällige Einträge zählen nicht mit.</p>`;
}
function catalog() {
  modal(
    'Vorrat hinzufügen',
    `${window.rescueCanScan ? btn('scanProduct', icon('search', 18)+'Barcode scannen', 'primary wide mb') : ''}
    ${btn('custom', icon('pencil', 18) + 'Eigener Artikel', 'secondary wide')}
    <p class="fine">Wähle die passende Packung. Gerichte lagerst du direkt aus einem Rezept ein.</p>
    <div class="panel">${S.products.map((p) => btn('product', `${bubble(p.category)}<span class="grow"><strong>${p.name}</strong><small>${p.pack}</small></span>${icon('plus', 18)}`, 'line linkrow', p.id)).join('')}</div>`
  );
}
const dateField = (date = '') =>
  field(
    'Prüfdatum oder MHD (optional)',
    input('date', date, 'type="date" min="2000-01-01" max="2199-12-31"')
  );
function stockDialog(row) {
  const p = productInfo(row),
    custom = !row.product && !row.recipe,
    editing = Boolean(row.id);
  const title = editing ? 'Eintrag bearbeiten' : 'Vorrat einlagern';
  modal(
    title,
    `
    ${
      custom
        ? `${field('Bezeichnung', input('name', row.name, 'required maxlength="80" placeholder="z. B. Dosenbrot" pattern=".*\\S.*"'))}
      ${field('Kategorie', choose('category', arrOptions(categories.filter((c) => c !== 'Gekocht')), row.category))}
      <div id="customDetails">${customDetails(row.category, row)}</div>`
        : `<h3>${esc(p.name)}</h3><p class="muted">${p.pack || row.place}${row.created ? ' · gekocht am ' + dateText(row.created) : ''}</p>`
    }
    ${row.barcode ? '<p class="fine">GTIN ' + esc(row.barcode) + '</p>' + input('barcode',row.barcode,'type="hidden"') : ''}
    ${row.importNote ? '<p class="fine">' + esc(row.importNote) + '</p>' : ''}
    ${row.recipe ? block('Lagerhinweis', recipe(row.recipe).storage, 'snowflake') : ''}
    <div class="pair">${field('Menge', custom ? input('qty',row.qty,'type="number" inputmode="decimal" min="0.001" max="99999" step="0.001" required') : numeric('qty', row.qty))}
      ${custom ? field('Einheit', input('unit', row.unit, 'list="stock-units" required maxlength="80" pattern=".*\\S.*"') + '<datalist id="stock-units">' + Object.keys(unitLabels).map(u=>'<option value="'+esc(u)+'"></option>').join('') + '</datalist>') : field('Einheit', input('unit', p.unit, 'readonly'))}</div>
    ${row.recipe ? `<p>Prüfen am ${dateText(row.date)} ${row.checkTime || ''}</p>` : dateField(row.date)}
    ${p.hint ? block('Gut zu wissen', p.hint) : ''}
    ${submit(editing ? 'Änderungen speichern' : 'Einlagern', editing ? 'check' : 'package-plus')}
    ${editing ? `<div class="pair">${btn('consume', '1 entnehmen', 'secondary', row.id)}${btn('removeStock', icon('trash-2', 17) + 'Löschen', 'danger', row.id)}</div>` : ''}`,
    'stock',
    row.id || row.product || ''
  );
}
function customDetails(cat, row = {}) {
  if (cat === 'Essen')
    return (
      field(
        'Lagerung',
        choose(
          'place',
          {
            Regal: 'Ungekühlt und direkt essbar',
            Kochvorrat: 'Kochvorrat oder ungeprüft',
            Kühlschrank: 'Kühlschrank',
            Gefrierfach: 'Gefrierfach',
          },
          row.place
        )
      ) +
      field(
        'kcal je Einheit laut Etikett',
        input(
          'kcal',
          row.kcal ?? '',
          'type="number" inputmode="numeric" min="0" max="99999" required placeholder="0, wenn unbekannt"'
        )
      ) +
      '<p class="fine">Nur direkt essbare, ungekühlt haltbare Ware zählt zur Reichweite. Unsicher eingekochte Gläser nicht eintragen oder probieren.</p>'
    );
  if (cat === 'Wasser')
    return field(
      'Liter Trinkwasser je Einheit',
      input(
        'liters',
        row.liters || 1,
        'type="number" inputmode="decimal" min="0.01" max="1000" step="0.01" required'
      )
    );
  return '<p class="fine">Ergänzt deine persönliche Liste. Für die automatischen Wochenziele wähle den passenden Katalogartikel.</p>';
}
function changeStock(id, amount) {
  const row = byId(id);
  row.qty -= amount;
  if (row.qty <= 0) state.stock = state.stock.filter((r) => r.id !== id);
  save();
  closeSheet();
  render();
  toast('Bestand aktualisiert');
}
function stockFilter(label) {
  go('stock',{filter:label});
}
Object.assign(actions, {
  addStock: catalog,
  product: (id) => stockDialog({ product: id, qty: 1 }),
  custom: () => stockDialog({ category: 'Essen', unit: 'Stück', qty: 1 }),
  editStock: (id) => stockDialog(byId(id)),
  consume: (id) => changeStock(id, 1),
  removeStock: (id) =>
    modal(
      'Eintrag löschen?',
      `<p>${esc(productInfo(byId(id)).name)} aus dem Bestand entfernen?</p>${btn('confirmRemove', 'Löschen', 'danger wide', id)}${btn('close', 'Abbrechen', 'secondary wide mt')}`
    ),
  confirmRemove: (id) => changeStock(id, byId(id).qty),
  stat: (id) => (id === 'gear' ? go('gear') : stockFilter(id==='water'?'Wasser':'Essen')),
  due: () => stockFilter('Bald fällig'),
  cooked: () => stockFilter('Gekocht'),
});
document.addEventListener('change', (e) => {
  if (e.target.name === 'category' && $('#customDetails'))
    $('#customDetails').innerHTML = customDetails(e.target.value);
});
forms.stock = (d, id) => {
  let row = byId(id);
  if (!row) {
    row = { id: M.uid(), place: 'Regal' };
    if (id) row.product = id;
    state.stock.push(row);
  }
  row.qty = +d.qty;
  if (!row.recipe) row.date = d.date || '';
  if (!row.recipe && !row.product)
    Object.assign(row, {
      name: d.name.trim(),
      category: d.category,
      place: d.place || 'Regal',
      unit: d.unit.trim(),
      ...(d.barcode ? {barcode:d.barcode} : {}),
      kcal: +d.kcal || 0,
      liters: +d.liters || 0,
    });
  save();
  closeSheet();
  render();
  toast('Vorrat aktualisiert');
};

const visibleCart = () => state.cart.filter((r) => marketFilter === 'Alle' || r.market === marketFilter);
const priceKey = (r, m) => (r.product ? m + '|' + r.product : m + '|' + r.id);
const priceOf = (r, m = r.market) => state.prices[priceKey(r, m)];
const linePrice = (r, m = r.market) =>
  priceOf(r, m) == null ? null : priceOf(r, m) * (r.product ? r.qty : 1);
function shoppingPage() {
  const rows = visibleCart().filter(cartMatches),
    checked = rows.filter((r) => r.checked);
  const known = rows.filter((r) => linePrice(r) != null);
  const total = known.reduce((sum, r) => sum + linePrice(r), 0);
  const links = Object.entries(M.markets).filter(([m]) => marketFilter === 'Alle' || m === marketFilter);
  return (
    pageTitle('Einkaufsliste', ib('newCart', 'plus', 'Artikel hinzufügen', '', 'round dark')) +
    chips(['Alle', ...Object.keys(M.markets)], marketFilter, 'market') +
    `${view.scope ? focusNotice(view.scope==='item'?bbk.item(view.bbkItem).name:cartFilters[view.scope]) : ''}
    <button type="button" class="between shopstats" data-action="cartDetails"><span class="grow"><strong>${checked.length} von ${rows.length} abgehakt</strong><small>${known.length} Artikel mit Preis</small></span><b>${known.length ? money.format(total) : '– €'}</b>${icon('chevron-right',17)}</button>
    ${
      rows.length
        ? `<div class="panel">${rows
            .map((r) => {
              const price = linePrice(r);
              return `<div class="line buy ${r.checked ? 'taken' : ''}">${btn('checkBuy', r.checked ? icon('check', 16) : '', 'tick ' + (r.checked ? 'yes' : ''), r.id, `aria-label="${esc(r.name)} abhaken" aria-pressed="${r.checked}"`)}
        ${btn(
          'editBuy',
          `<span class="grow"><strong>${esc(r.name)}</strong><small>${r.product ? unitCount(r.qty, r.unit) + ' à ' + esc(r.pack) : r.bbk ? bbk.amount(r.qty, r.unit) : amount(r.qty, esc(r.unit))} · ${esc(r.market)}</small></span>
        ${price == null ? icon('pencil', 17) : `<b>${money.format(price)}</b>`}`,
          'linkrow grow',
          r.id
        )}</div>`;
            })
            .join('')}</div>
    <p class="fine">Tippe auf einen Artikel für Markt, Menge und Preis. Nur deine eigenen Preise werden summiert. Pfand ggf. ergänzen.</p>
    ${view.scope ? btn('clearScope','Zur vollständigen Marktliste','secondary wide') : checked.length ? btn('checkout', icon('check', 18) + 'Einkauf abschließen', 'primary wide checkout') : ''}`
        : empty(
            view.scope ? 'Keine passenden Einträge' : 'Deine Liste ist leer',
            view.scope ? 'Wähle einen anderen Markt oder zeige die ganze Liste.' : marketFilter === 'Alle'
              ? 'Übernimm fehlende Vorräte oder die Zutaten für ein Rezept.'
              : 'Für ' + marketFilter + ' ist noch nichts eingeplant.',
            'shopping-basket',
            view.scope ? btn('clearScope','Alle zeigen','secondary') : btn('plan', 'Zum Wochenplan' + icon('arrow-right', 18), 'primary')
          )
    }
    <div class="panel mt">${linkRow('newCart', 'list-plus', 'Artikel hinzufügen')}${linkRow('plan', 'calendar-days', 'Bedarf aus dem Plan')}${linkRow('allRecipes', 'chef-hat', 'Zutaten aus Rezepten')}${linkRow('bbk','list-checks','BBK-Empfehlungen')}</div>
    ${heading('Märkte und Angebote')}
    <div class="panel">${links.map(([m, url]) => `<a href="${url}" class="line linkrow">${icon('store', 20)}<span class="grow">${m === 'NP' ? 'NP · EDEKA / nah & gut' : m === 'Netto' ? 'Netto Marken-Discount' : m}</span>${icon('external-link', 17)}</a>`).join('')}</div>
    <p class="fine">Die Links öffnen die Marktsuche oder Angebote im Browser. Viele NP-Märkte werden auf EDEKA oder nah &amp; gut umgestellt. Preise und Verfügbarkeit vor Ort prüfen.</p>`
  );
}
function priceInputs(r) {
  const market = r.market;
  return (
    field(
      r.product ? 'Preis pro Packung in €' : 'Gesamtpreis für diesen Artikel in €',
      input(
        'price',
        priceOf(r) ?? '',
        'type="number" step="0.01" min="0" max="99999" inputmode="decimal" placeholder="optional"'
      )
    ) +
    `<small>${Object.keys(M.markets)
      .map((m) => m + ' ' + (priceOf(r, m) == null ? '–' : money.format(priceOf(r, m))))
      .join(' · ')}</small>`
  );
}
function buyDialog(r) {
  const p = M.products[r.product];
  const checklist = r.bbk && bbk.item(r.bbk);
  modal(
    r.id ? 'Artikel bearbeiten' : 'Neuer Artikel',
    `
    ${p ? `<h3>${p.name} · ${p.pack}</h3><p class="fine">${p.hint}</p>` : r.bbk ? `<h3>${esc(r.name)}</h3><p class="fine">BBK-Empfehlungen · Wird beim Abschließen in den Vorrat übernommen.</p>${input('name', r.name, 'type="hidden"')}` : field('Artikel', input('name', r.name, 'required maxlength="80" pattern=".*\\S.*"'))}
    <div class="pair">${field('Menge', p ? numeric('qty', r.qty) : r.bbk ? bbk.quantity(r.qty) : input('qty', r.qty, 'type="number" step="0.01" inputmode="decimal" min="0.01" max="999999" required'))}
    ${field('Einheit', input('unit', r.unit, p || r.bbk ? 'readonly' : 'required maxlength="20" pattern=".*\\S.*"'))}</div>
    ${field('Markt', pickMarket(r.market))}
    <div id="priceInputs">${priceInputs(r)}</div>
    ${p || r.bbk ? dateField(r.date) : '<p class="fine">Dieser Artikel ist für den Alltag und wird beim Abschließen von der Liste entfernt. Vorräte aus dem Wochenplan werden automatisch eingelagert.</p>'}
    ${checklist ? bbk.foodNote([checklist]) : ''}
    ${submit('Speichern')}
    ${r.id ? btn('removeBuy', icon('trash-2', 17) + 'Von Liste entfernen', 'danger wide', r.id) : ''}`,
    'buy',
    r.id || ''
  );
}
Object.assign(actions, {
  market: (m) => {
    marketFilter = m;
    render(0);
  },
  checkBuy: (id) => {
    const r = cartById(id);
    r.checked = !r.checked;
    save();
    render();
  },
  newCart: () =>
    buyDialog({ market: marketFilter === 'Alle' ? state.market : marketFilter, qty: 1, unit: 'Stück' }),
  editBuy: (id) => buyDialog(cartById(id)),
  removeBuy: (id) => {
    state.cart = state.cart.filter((r) => r.id !== id);
    save();
    closeSheet();
    render();
    toast('Artikel entfernt');
  },
  checkout: () => {
    const checked = visibleCart().filter((r) => r.checked),
      n = checked.filter((r) => r.product || r.bbk).length,
      extras = checked.filter((r) => r.bbk).map((r) => bbk.item(r.bbk)).filter(Boolean);
    modal(
      'Einkauf abschließen?',
      `<p>${n ? 'In den Vorrat kommen ' + n + ' Artikel. ' : ''}${checked.length - n ? checked.length - n + ' Alltagsartikel oder Zutaten verschwinden von der Liste. ' : ''}Offene Artikel bleiben stehen.</p>
      ${n ? '<p class="fine">Kontrolliere Menge und Packungsgröße. Datumsangaben kannst du auch später im Vorrat ergänzen.</p>' : ''}
      ${bbk.foodNote(extras)}
      ${btn('confirmCheckout', icon('check', 19) + 'Einkauf übernehmen', 'primary wide')}${btn('close', 'Abbrechen', 'secondary wide mt')}`
    );
  },
  confirmCheckout: () => {
    const result = M.checkout(state, marketFilter);
    save();
    closeSheet();
    render();
    toast(result.archived ? result.archived + ' Vorratsartikel eingelagert' : 'Einkauf abgeschlossen');
  },
});
document.addEventListener('change', (e) => {
  if (
    ['qty', 'unit', 'name'].includes(e.target.name) &&
    $('#priceInputs') &&
    !cartById(e.target.form.dataset.id)?.product
  ) {
    e.target.form.elements.price.value = '';
  }
  if (e.target.name === 'market' && $('#priceInputs')) {
    const r = cartById(e.target.form.dataset.id) || {};
    $('#priceInputs').innerHTML = priceInputs({ ...r, market: e.target.value });
  }
});
forms.buy = (d, id) => {
  let r = cartById(id);
  if (!r) {
    r = { id: M.uid(), checked: false };
    state.cart.push(r);
  }
  if (!r.product) {
    if (r.qty !== +d.qty || r.unit !== d.unit.trim() || r.name !== d.name.trim()) {
      for (const m of Object.keys(M.markets)) delete state.prices[priceKey(r, m)];
    }
    Object.assign(r, { name: d.name.trim(), unit: d.unit.trim() });
  }
  Object.assign(r, { market: d.market, qty: +d.qty, date: d.date || '' });
  if (d.price !== '') state.prices[priceKey(r, r.market)] = +d.price;
  else delete state.prices[priceKey(r, r.market)];
  if (marketFilter !== 'Alle') marketFilter = r.market;
  save();
  closeSheet();
  render();
  toast('Einkaufsliste aktualisiert');
};

function gearPage() {
  const { rows } = M.plan(state, 4),
    s = M.summary(state);
  return (
    pageTitle('Ausrüstung', '', true) +
    `<section class="banner"><h2>${s.ready} von ${s.equipment} Artikeln</h2>
      <p>Trage ein, was du bereits hast. Fehlendes kannst du über den Wochenplan einkaufen.</p>${meter(s.ready, s.equipment)}</section>
    ${['Ausrüstung', 'Hygiene', 'Gesundheit']
      .map(
        (cat) =>
          heading(cat === 'Ausrüstung' ? 'Licht, Strom und Alltag' : cat) +
          '<div class="panel">' + linkRow('stockCategory','package-open','Bestand ansehen',cat,cat) +
          rows
            .filter((row) => row.p.category === cat)
            .map(({ p, have, want, need }) =>
              btn(
                'product',
                `${bubble(cat)}<span class="grow"><strong>${p.name}</strong><small>${p.pack}</small></span><b>${have} / ${want}</b>${icon(need ? 'plus' : 'circle-check', 18)}`,
                'line linkrow',
                p.id
              )
            )
            .join('') +
          '</div>'
      )
      .join('')}
    ${block('Persönliche Medikamente', 'Prüfe Verfallsdatum und Lagerbedingungen für jede Person. Kläre die passende Reserve mit Arztpraxis oder Apotheke.', 'pill')}
    ${btn('personal', icon('plus', 18) + 'Gesundheitsartikel eintragen', 'secondary wide')}
    ${btn('plan', 'Zum Wochenplan' + icon('arrow-right', 18), 'primary wide mt')}`
  );
}
actions.personal = () => stockDialog({ category: 'Gesundheit', unit: 'Packungen', qty: 1 });

// The native reader returns structured, untrusted public catalogue fields.
// Always open an editable draft. A scan alone never changes the household.
actions.scanProduct = () => {
  if (!window.rescueCanScan || !embedded) return;
  closeSheet();
  window.RescueStore.postMessage('product.scan');
};
window.rescueProduct = (item) => {
  if (!item || typeof item.barcode !== 'string' || !/^(?:\d{8}|\d{12,14})$/.test(item.barcode)) return false;
  const clean = (s) => typeof s === 'string' ? s.replace(/[<>\u0000-\u001f]/g, ' ').trim() : '';
  const size = Number.isFinite(item.quantity) && item.quantity > 0 && ['g','ml'].includes(item.unit)
    ? fmt(item.quantity) + ' ' + item.unit : '';
  const old = state.stock.find((r) => !r.product && !r.recipe && r.barcode === item.barcode);
  const source = clean(item.source);
  const food = source.startsWith('Open Food Facts');
  const label = [clean(item.name), clean(item.brand)].filter(Boolean).join(' · ');
  const calculated = food && size && Number.isFinite(item.kcal100) && item.kcal100 >= 0
    ? Math.round(item.kcal100 * item.quantity / 100) : null;
  const row = {
    barcode: item.barcode,
    name: (label || old?.name || '').slice(0, 80),
    qty: 1,
    unit: size || old?.unit || 'Stück',
    category: old?.category || (food ? 'Essen' : source.startsWith('Open Beauty') ? 'Hygiene' : 'Ausrüstung'),
    place: old?.place || (food ? 'Kochvorrat' : 'Regal'),
    kcal: calculated !== null && calculated <= 99999 ? calculated : old?.kcal,
    liters: old?.liters,
    importNote: item.found
      ? [source, 'Bitte Menge, Lagerung und Angaben mit der Packung abgleichen.'].filter(Boolean).join(' · ')
      : old ? 'Vorschlag aus deinem letzten Eintrag. Neue Menge und Datum prüfen.' : 'Unbekannter Artikel. Bitte die Angaben ergänzen.',
  };
  go('stock');
  stockDialog(row);
  return true;
};
