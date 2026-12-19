import { $, actions, esc, field, fmt, guard, icon, input, note, view } from './ui.js';

const sections = {
  wohnung: ['Wohnung & Alltag', 'Trinkwasser, Stromausfall, Vorrat und Gesundheit.', 'house'],
  haus: ['Haus & Umgebung', 'Brandschutz, Starkregen, Haustechnik und Nachbarschaft.', 'shield-check'],
  wildnis: ['Draußen & Wildnis', 'Verirren, Kälte, Wetter und Übernachten.', 'leaf'],
  vorsorge: ['Vorsorge & Übungen', 'Absprachen, Warnmeldungen und Packproben.', 'list-checks'],
  touren: ['Touren & Orientierung', 'Wegweiser, Umkehrzeiten und Offline-Navigation.', 'backpack'],
  kueche: ['Vorratsküche', 'Kalte Gerichte, Suppen, Frühstück und mehr.', 'utensils'],
};
const PAGE_SIZE = 24;
// Index order is the same as the six 3×3 image sheets in the Android app.
const art = [
  'water', 'bottle', 'food', 'can', 'bowl', 'bag', 'medicine', 'firstaid', 'hygiene',
  'hands', 'toilet', 'baby', 'pet', 'people', 'neighbor', 'phone', 'radio', 'battery',
  'solar', 'light', 'plug', 'fire', 'smoke', 'gas', 'leave', 'home', 'door',
  'window', 'stairs', 'tools', 'car', 'book', 'document', 'calendar', 'clock', 'check',
  'map', 'compass', 'whistle', 'tent', 'tree', 'mountain', 'rain', 'flood', 'wind',
  'snow', 'sun', 'heat', 'coat', 'shoe', 'bed', 'stop', 'help', 'eye',
];
const urgentAreas = ['wohnung', 'haus', 'wildnis'];
const fold = value => String(value ?? '').toLocaleLowerCase('de')
  .replace(/ae/g, 'ä').replace(/oe/g, 'ö').replace(/ue/g, 'ü')
  .normalize('NFD').replace(/\p{M}/gu, '').replace(/ß/g, 'ss');
const slug = value => fold(value).replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
const files = new Map();

function loadArea(id) {
  if (!files.has(id)) files.set(id, fetch('/handbook/' + id + '.json', { credentials: 'omit' })
    .then(async response => {
      if (!response.ok) throw Error('Handbuch konnte nicht geladen werden.');
      const { cards, sources } = await response.json();
      const section = sections[id][0];
      return cards.map(card => ({
        ...card, area: id, section, source: sources[card.source],
        titleIndex: fold([card.title, card.topic, section].join(' ')),
        fullIndex: fold([card.tip, card.warn, ...card.steps].join(' ')),
      }));
    }).catch(error => { files.delete(id); throw error; }));
  return files.get(id);
}

function loadAll() {
  return Promise.all(Object.keys(sections).map(loadArea)).then(parts => parts.flat());
}

function sourceLink(source) {
  if (!source?.url || !source.name) return '';
  try {
    const url = new URL(source.url);
    if (url.protocol !== 'https:' || url.username || url.password) return '';
    return `<p>Quelle zur Einordnung: <a href="${esc(url.href)}" rel="noreferrer noopener">${esc(source.name)}</a></p>`;
  } catch { return ''; }
}

function stepView(step, motif) {
  const index = art.indexOf(motif);
  const position = index % 9;
  return `<li><div class="handbook-step">
    ${index >= 0 ? `<span class="handbook-art art-row-${Math.floor(position/3)} art-col-${position%3}" data-art-sheet="${Math.floor(index/9)+1}"></span>` : ''}
    <span>${esc(step)}</span>
  </div></li>`;
}

function showArtwork(openCard) {
  for (const tile of openCard.querySelectorAll('[data-art-sheet]:empty')) {
    const image = new Image();
    image.alt = '';
    image.decoding = 'async';
    image.width = image.height = 300;
    image.addEventListener('error', () => tile.remove(), {once:true});
    tile.append(image);
    image.src = '/fieldart/tafel' + tile.dataset.artSheet + '.webp';
  }
}

function cardView(card) {
  return `<details class="handbook-card" data-card="${esc(card.id)}">
    <summary><strong>${esc(card.title)}</strong><small>${esc(card.section)} · ${esc(card.topic)}</small></summary>
    <div><p>${esc(card.tip)}</p><ol>${card.steps.map((step, index) => stepView(step, card.art?.[index])).join('')}</ol>
    ${card.warn ? note(card.warn, 'triangle-alert') : ''}${sourceLink(card.source)}</div>
  </details>`;
}

function link(area = '', topic = '') {
  const values = new URLSearchParams();
  if (area) values.set('area', area);
  if (topic) values.set('topic', topic);
  return '#handbook' + (values.size ? '?' + values : '');
}
function jump(label, area = '', topic = '', css = '') {
  return `<a class="${css}" data-handbook-route href="${esc(link(area, topic))}">${label}</a>`;
}
const home = () => `
  <div class="handbook-alert">
    <span class="handbook-symbol">${icon('triangle-alert', 25)}</span>
    <div><h2>Akute Situationen</h2><p>Schnell zu konkreten Hilfehinweisen, ohne erst eine Sammlung zu durchsuchen.</p>
    ${jump('Akute Situationen öffnen ' + icon('arrow-right', 17), 'urgent', '', 'handbook-urgent-link')}</div>
  </div>
  <h2 class="handbook-section-title">Nach Thema stöbern</h2>
  <div class="handbook-grid">${Object.entries(sections).map(([id,[label, summary, glyph]]) =>
    jump(`<span class="handbook-symbol">${icon(glyph, 24)}</span><strong>${esc(label)}</strong>
      <span>${esc(summary)}</span>`, id, '', 'handbook-tile')).join('')}</div>`;

function topicGroups(cards) {
  const topics = new Map();
  for (const card of cards) {
    const key = slug(card.topic);
    const group = topics.get(key) || {label: card.topic, cards: []};
    group.cards.push(card);
    topics.set(key, group);
  }
  return new Map([...topics.entries()].sort((a,b) => a[1].label.localeCompare(b[1].label, 'de')));
}

function showCards(container, cards, label, openId) {
  container.innerHTML = `<p class="handbook-count" role="status"></p><div class="handbook-results"></div>
    <button class="btn primary handbook-more" type="button" hidden>Weitere Karten anzeigen</button>`;
  const count = $('.handbook-count', container), list = $('.handbook-results', container);
  const more = $('.handbook-more', container);
  list.addEventListener('toggle', event => {
    if (event.target.matches('details.handbook-card[open]')) showArtwork(event.target);
  }, {capture:true});
  if (openId) {
    const position = cards.findIndex(card => card.id === openId);
    if (position > -1) cards = [cards[position], ...cards.slice(0,position), ...cards.slice(position+1)];
  }
  let shown = 0;
  const draw = (focus = false) => {
    const previous = shown;
    const next = cards.slice(shown, shown + PAGE_SIZE);
    list.insertAdjacentHTML('beforeend', next.map(cardView).join(''));
    shown += next.length;
    count.textContent = cards.length ? fmt(shown) + ' von ' + fmt(cards.length) + ' ' + label :
      'Keine passenden Karten. Probiere einen anderen Begriff.';
    more.hidden = shown >= cards.length;
    if (focus) list.children[previous]?.querySelector('summary')?.focus();
  };
  more.addEventListener('click', () => draw(true));
  draw();
  const linkedCard = list.firstElementChild;
  if (openId && linkedCard?.dataset.card === openId) {
    linkedCard.open = true;
    showArtwork(linkedCard);
    requestAnimationFrame(() => { if (linkedCard.isConnected) linkedCard.scrollIntoView({block:'nearest'}); });
  }
}

export async function handbookPage({area, topic, card} = {}) {
  const selected = area === 'urgent' ? ['Akute Situationen'] : Object.hasOwn(sections, area) ? sections[area] : null;
  view(`<section class="handbook" aria-labelledby="handbook-heading">
    <header class="handbook-hero">
      <span class="overline">${icon('book-open', 19)} RESCUE27 Wissen</span>
      <h1 id="handbook-heading">Handbuch</h1>
      <p>Was du vorbereiten kannst. Was dir hilft, wenn es darauf ankommt.</p>
      ${field('Handbuch durchsuchen', input('handbookSearch', '', 'type="search" maxlength="160" autocomplete="off" placeholder="z. B. Stromausfall, Trinkwasser oder Umkehrzeit"'))}
    </header>
    <div class="handbook-note">${note('Zur Orientierung und Vorbereitung. Im Ernstfall gelten die amtlichen Warnungen. Bei akuter Gefahr: 112.')}</div>
    <div class="handbook-main"></div><div class="handbook-search-results" hidden></div>
    </section>`);
  const root = $('.handbook');
  const search = $('[name=handbookSearch]', root), homePane = $('.handbook-main', root);
  const searchPane = $('.handbook-search-results', root);
  root.addEventListener('click', event => {
    const anchor = event.target.closest('a[data-handbook-route]');
    if (!anchor || event.button || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    const [, query] = anchor.hash.split('?');
    void guard(() => actions.navigate('handbook', Object.fromEntries(new URLSearchParams(query))));
  });
  let sequence = 0;
  search.addEventListener('input', async () => {
    const epoch = ++sequence;
    const terms = fold(search.value).trim().split(/\s+/).filter(Boolean);
    const active = terms.length > 0;
    homePane.hidden = active;
    searchPane.hidden = !active;
    if (!active) return;
    searchPane.innerHTML = '<p role="status">Handbuch wird durchsucht …</p>';
    try {
      const cards = await loadAll();
      if (!root.isConnected || epoch !== sequence) return;
      const match = cards.flatMap(card => {
        if (terms.some(term => !card.titleIndex.includes(term) && !card.fullIndex.includes(term))) return [];
        return [{card, score: terms.filter(term => card.titleIndex.includes(term)).length}];
      }).sort((a,b) => b.score-a.score).map(row => row.card);
      showCards(searchPane, match, 'Treffern im ganzen Handbuch');
    } catch {
      if (root.isConnected && epoch === sequence) searchPane.innerHTML =
        '<p role="status">Die Suche konnte nicht geladen werden. Ändere die Eingabe, um es erneut zu versuchen.</p>';
    }
  });
  if (!selected) {
    homePane.innerHTML = home();
    return;
  }
  homePane.innerHTML = `<div class="handbook-trail">${jump('‹ Alle Bereiche')}</div>
    <h2 data-handbook-area>${esc(selected[0])}</h2><div class="handbook-browse"><p role="status">Themen werden geladen …</p></div>`;
  const browse = $('.handbook-browse', homePane);
  try {
    const cards = area === 'urgent' ?
      (await Promise.all(urgentAreas.map(loadArea))).flat().filter(card => card.urgent) : await loadArea(area);
    if (!root.isConnected) return;
    if (area === 'urgent') {
      showCards(browse, cards, 'Karten für akute Situationen', card);
      return;
    }
    const groups = topicGroups(cards);
    if (topic && groups.has(topic)) {
      const group = groups.get(topic);
      $('.handbook-trail', homePane).insertAdjacentHTML('beforeend', jump('‹ ' + esc(selected[0]), area));
      browse.innerHTML = `<h3 data-handbook-focus>${esc(group.label)}</h3><div class="handbook-topic-cards"></div>`;
      showCards($('.handbook-topic-cards', browse), group.cards, 'Karten', card);
    } else {
      browse.innerHTML = `<p>Wähle ein Thema aus diesem Bereich.</p><div class="handbook-grid handbook-topics">${[...groups].map(([key, group]) =>
        jump(`<strong>${esc(group.label)}</strong><span>${fmt(group.cards.length)} Karten</span>`, area, key, 'handbook-tile')).join('')}</div>`;
    }
  } catch {
    if (root.isConnected) browse.innerHTML =
      '<p role="status">Der Bereich konnte nicht geladen werden.</p><button class="btn" type="button" data-action="refresh">Erneut versuchen</button>';
  }
}
