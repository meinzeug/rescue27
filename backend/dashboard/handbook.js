import { $, esc, field, fmt, heading, input, note, select, view } from './ui.js';

const sections = {
  wohnung: 'Wohnung', haus: 'Haus', wildnis: 'Wildnis',
  vorsorge: 'Vorsorge zu Hause', touren: 'Unterwegs', kueche: 'Vorratsküche',
};
const PAGE_SIZE = 24;
const fold = value => String(value ?? '').toLocaleLowerCase('de')
  .replace(/ae/g, 'ä').replace(/oe/g, 'ö').replace(/ue/g, 'ü')
  .normalize('NFD').replace(/\p{M}/gu, '').replace(/ß/g, 'ss');
let loading;

function handbookData() {
  if (!loading) loading = Promise.all(Object.entries(sections).map(async ([id, section]) => {
    const response = await fetch('/handbook/' + id + '.json', { credentials: 'omit' });
    if (!response.ok) throw Error('Handbuch konnte nicht geladen werden.');
    const { cards, sources } = await response.json();
    return cards.map(card => ({
      ...card, area: id, section, source: sources[card.source],
      titleIndex: fold([card.title, card.topic, section].join(' ')),
      fullIndex: fold([card.tip, card.warn, ...card.steps].join(' ')),
    }));
  })).then(pages => pages.flat()).catch(error => {
    loading = undefined;
    throw error;
  });
  return loading;
}

function sourceLink(source) {
  if (!source?.url || !source.name) return '';
  try {
    const url = new URL(source.url);
    if (url.protocol !== 'https:' || url.username || url.password) return '';
    return `<p>Quelle zur Einordnung: <a href="${esc(url.href)}" rel="noreferrer noopener">${esc(source.name)}</a></p>`;
  } catch { return ''; }
}

function cardView(card) {
  return `<details class="handbook-card">
    <summary><strong>${esc(card.title)}</strong><small>${esc(card.section)} · ${esc(card.topic)}</small></summary>
    <div><p>${esc(card.tip)}</p><ol>${card.steps.map(step => `<li>${esc(step)}</li>`).join('')}</ol>
    ${card.warn ? note(card.warn, 'triangle-alert') : ''}${sourceLink(card.source)}</div>
  </details>`;
}

export async function handbookPage() {
  view(heading('Handbuch', 'Krisenvorsorge, Übungen und Vorratsküche') +
    `<section class="panel handbook" aria-label="Wissenskarten">
    ${note('Die Karten dienen der Vorbereitung und ersetzen keine amtlichen Anweisungen. Befolge im Ernstfall die offiziellen Warnungen. Bei akuter Gefahr: 112.')}
    <div class="handbook-filters">
      ${field('Handbuch durchsuchen', input('handbookSearch', '', 'type="search" maxlength="160" autocomplete="off" placeholder="z. B. Stromausfall"'))}
      ${field('Bereich', select('handbookSection', {all: 'Alle Bereiche', urgent: 'Akute Situationen', ...sections}, 'all'))}
    </div>
    <p class="handbook-count" role="status">Handbuch wird geladen …</p>
    <div class="handbook-results"></div>
    <button class="btn primary handbook-more" type="button" hidden>Weitere Karten anzeigen</button>
    </section>`);
  const root = $('.handbook');
  const search = $('[name=handbookSearch]', root), section = $('[name=handbookSection]', root);
  const count = $('.handbook-count', root), list = $('.handbook-results', root), more = $('.handbook-more', root);
  let cards;
  try { cards = await handbookData(); }
  catch {
    if (root.isConnected) {
      count.textContent = 'Das Handbuch konnte nicht geladen werden.';
      list.innerHTML = '<button class="btn" type="button" data-action="refresh">Erneut versuchen</button>';
    }
    return;
  }
  if (!root.isConnected) return;
  let found, shown;
  const draw = (append = false) => {
    if (!append) {
      const terms = fold(search.value).trim().split(/\s+/).filter(Boolean);
      const target = section.value;
      found = cards.flatMap(card => {
        if (target === 'urgent' ? !card.urgent : target !== 'all' && card.area !== target) return [];
        const first = terms.filter(term => card.titleIndex.includes(term)).length;
        if (terms.some(term => !card.titleIndex.includes(term) && !card.fullIndex.includes(term))) return [];
        return [{card, first}];
      }).sort((a,b) => b.first-a.first).map(row => row.card);
      list.replaceChildren();
      shown = 0;
    }
    const next = found.slice(shown, shown + PAGE_SIZE);
    list.insertAdjacentHTML('beforeend', next.map(cardView).join(''));
    shown += next.length;
    count.textContent = found.length ? fmt(shown) + ' von ' + fmt(found.length) + ' Karten' :
      'Keine passenden Karten. Probiere einen anderen Begriff oder Bereich.';
    more.hidden = shown >= found.length;
    if (append) list.children[shown-next.length]?.querySelector('summary')?.focus();
  };
  search.addEventListener('input', () => draw());
  section.addEventListener('change', () => draw());
  more.addEventListener('click', () => draw(true));
  draw();
}
