'use strict';
const $ = (selector) => document.querySelector(selector);
const app = $('#main'),
  nav = $('#nav'),
  sheet = $('#sheet');
const M = window.Model,
  S = window.SUPPLIES,
  R = window.RECIPES;
const key = 'rescue27.v1';
// Embedded in Flutter, the native app owns storage and profile selection.
const embedded = typeof window.RescueStore?.postMessage === 'function';
let state = M.fresh(),
  readError = false;
try {
  const data = embedded ? null : localStorage.getItem(key);
  if (data) Object.assign(state, JSON.parse(data));
} catch {
  readError = true;
}
function save() {
  try {
    if (embedded) {
      window.RescueStore.postMessage(JSON.stringify(state));
    } else {
      localStorage.setItem(key, JSON.stringify(state));
    }
  } catch {
    toast('Speicher nicht verfügbar. Änderungen gelten nur bis zum Schließen.');
  }
}
let view = { page: 'home' },
  historyStack = [],
  filter = 'Alle',
  query = '',
  marketFilter = 'Alle',
  noticeTimeout;
const F = new Intl.NumberFormat('de-DE', { maximumFractionDigits: 2 });
const money = new Intl.NumberFormat('de-DE', { style: 'currency', currency: 'EUR' });
const fmt = (n) => F.format(n);
const esc = (s) =>
  String(s ?? '').replace(
    /[<>"'&]/g,
    (c) => ({ '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;', '&': '&amp;' })[c]
  );
const dateText = (d) =>
  new Date(d + 'T12:00:00').toLocaleDateString('de-DE', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  });
const shortDate = (d) =>
  new Date(d + 'T12:00:00').toLocaleDateString('de-DE', { day: 'numeric', month: 'short' });
const people = () => state.people + ' ' + (state.people === 1 ? 'Person' : 'Personen');
const recipe = (id) => R.find((r) => r.id === id);
const portions = (n) => n + ' ' + (n === 1 ? 'Portion' : 'Portionen');
const days = (n) => n + ' ' + (n === 1 ? 'Tag' : 'Tage');
const icon = (name, size = 21, extra = '') =>
  `<svg class="icon ${extra}" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[name] || ''}</svg>`;
const logo = `<div class="brand" role="img" aria-label="rescue27"><svg width="35" height="38" viewBox="0 0 36 40" aria-hidden="true"><rect x="5" y="2" width="26" height="5" rx="2.5" fill="#204839"/><path fill="#204839" d="M7 9h22c0 3 4 3 4 8v14q0 7-7 7H10q-7 0-7-7V17c0-5 4-5 4-8Z"/><path fill="#ff9b59" d="M18 30C15 27 9.5 24 9.5 19.7a4.7 4.7 0 0 1 8.5-2.8 4.7 4.7 0 0 1 8.5 2.8c0 4.3-5.5 7.3-8.5 10.3"/></svg><span>rescue<b>27</b></span></div>`;
const btn = (action, body, cls = '', id = '', attrs = '') =>
  `<button type="button" class="${cls}" data-action="${action}" data-id="${esc(id)}" ${attrs}>${body}</button>`;
const ib = (action, i, title, id = '', cls = 'round') =>
  btn(action, icon(i), cls, id, `aria-label="${esc(title)}"`);
const linkRow = (action, i, title, sub = '', id = '') =>
  btn(
    action,
    `${icon(i, 23)}<span class="grow"><strong>${title}</strong>${sub ? `<small>${sub}</small>` : ''}</span>${icon('chevron-right', 18)}`,
    'line linkrow',
    id
  );
const heading = (name, action, label) =>
  `<div class="between sectionhead"><h2>${name}</h2>${action ? btn(action, label + icon('chevron-right', 16), 'link') : ''}</div>`;
const pageTitle = (title, extra = '', back = historyStack.length > 0) =>
  `<header class="between page-title">${back ? ib('back', 'arrow-left', 'Zurück') : ''}<h1 class="grow">${title}</h1>${extra}</header>`;
const block = (title, body, i = 'info', cls = '') =>
  `<section class="advice ${cls}">${icon(i, 20)}<div><strong>${title}</strong><p>${body}</p></div></section>`;
const searchBox = (placeholder) =>
  `<label class="search">${icon('search', 20)}<input type="search" value="${esc(query)}" placeholder="${placeholder}" aria-label="${placeholder}" id="query"></label>`;
const chips = (values, current = filter, act = 'filter') =>
  `<div class="chips">${values.map((v) => btn(act, v, 'chip ' + (v === current ? 'on' : ''), v, `aria-pressed="${v === current}"`)).join('')}</div>`;
const choose = (name, options, value, cls = '') =>
  `<select name="${name}" class="${cls}">${Object.entries(options)
    .map(([v, t]) => `<option value="${esc(v)}" ${v === String(value) ? 'selected' : ''}>${esc(t)}</option>`)
    .join('')}</select>`;
const arrOptions = (a) => Object.fromEntries(a.map((v) => [v, v]));
const pickMarket = (m) => choose('market', arrOptions(Object.keys(M.markets)), m);
const field = (label, content) => `<label class="field"><span>${label}</span>${content}</label>`;
const input = (name, value = '', attrs = '') => `<input name="${name}" value="${esc(value)}" ${attrs}>`;
const numeric = (name, value, opts = '') =>
  input(name, value, 'type="number" inputmode="numeric" required min="1" max="99999" step="1" ' + opts);
const submit = (label, i = 'check') =>
  `<button class="primary wide" type="submit">${icon(i, 19)}${label}</button>`;
const empty = (title, text, i = 'package-open', action = null) =>
  `<section class="empty"><span class="bubble">${icon(i, 30)}</span><h3>${title}</h3><p>${text}</p>${action || ''}</section>`;
const percentage = (value, max) => Math.min(100, (100 * value) / max);
const meter = (value, max) =>
  `<div class="meter" role="progressbar" aria-valuenow="${Math.floor(percentage(value, max))}" aria-valuemin="0" aria-valuemax="100" aria-label="Fortschritt"><span style="width:${percentage(value, max)}%"></span></div>`;
const catIcons = {
  Essen: 'utensils',
  Wasser: 'droplet',
  Ausrüstung: 'backpack',
  Hygiene: 'hand-heart',
  Gesundheit: 'briefcase-medical',
  Gekocht: 'cooking-pot',
};
function bubble(category) {
  return `<span class="bubble c-${category}">${icon(catIcons[category] || 'box', 21)}</span>`;
}
function toast(message) {
  const n = $('#notice');
  n.textContent = message;
  n.classList.add('visible');
  clearTimeout(noticeTimeout);
  noticeTimeout = setTimeout(() => n.classList.remove('visible'), 3500);
}
const sheetTrail = [];
function modal(title, content, form = '', id = '') {
  if (sheet.open && sheet.firstElementChild) {
    sheetTrail.push({ node: sheet.firstElementChild, scroll: sheet.scrollTop });
  }
  sheet.innerHTML = `<div class="sheet-body"><div class="between sheet-top"><h2 id="sheetTitle">${title}</h2>${ib('close', 'x', 'Schließen')}</div>${form ? `<form data-form="${form}" data-id="${esc(id)}">${content}</form>` : content}</div>`;
  if (sheetTrail.length) sheet.querySelector('.sheet-top').insertAdjacentHTML('afterbegin',
    ib('sheetBack', 'arrow-left', 'Zurück', '', 'plain'));
  if (!sheet.open) sheet.showModal();
  document.body.classList.add('locked');
  sheet.scrollTop = 0;
}
function closeSheet() {
  sheetTrail.length = 0;
  if (sheet.open) sheet.close();
  document.body.classList.remove('locked');
}
function dismissSheet() {
  const prev = sheetTrail.pop();
  if (!prev) return closeSheet();
  sheet.replaceChildren(prev.node);
  sheet.scrollTop = prev.scroll;
}
sheet.addEventListener('cancel', (e) => {
  e.preventDefault();
  dismissSheet();
});
sheet.addEventListener('click', (e) => {
  if (e.target === sheet && e.clientY < sheet.getBoundingClientRect().top) closeSheet();
});
function go(page, props = {}, topLevel = false) {
  closeSheet();
  if (topLevel) historyStack = [];
  else historyStack.push({
    view, filter, query, marketFilter, scroll: window.scrollY,
    open: Array.from(app.querySelectorAll?.('details:not(.bbk-group)') || [], el => el.open),
    rails: Array.from(app.querySelectorAll?.('.rail,.chips') || [], el => el.scrollLeft),
  });
  view = { page, ...props };
  filter = props.filter || 'Alle';
  query = props.query || '';
  if (props.market) marketFilter = props.market;
  render(0);
}
function back() {
  if (sheet.open) {
    dismissSheet();
    return true;
  }
  if (historyStack.length) {
    const prev = historyStack.pop();
    view = prev.view;
    filter = prev.filter;
    query = prev.query;
    marketFilter = prev.marketFilter;
    render(prev.scroll);
    app.querySelectorAll?.('details:not(.bbk-group)').forEach((el,i) => {if (prev.open[i]) el.open = true;});
    app.querySelectorAll?.('.rail,.chips').forEach((el,i) => {el.scrollLeft = prev.rails[i] || 0;});
    window.scrollTo(0, prev.scroll);
    return true;
  }
  if (view.page !== 'home') {
    go('home', {}, true);
    return true;
  }
  return false;
}
window.rescueBack = back;
const actions = {
  close: closeSheet,
  sheetBack: dismissSheet,
  back,
  tab: (id) => go(id, {}, true),
  filter: (id) => {
    filter = id;
    if (view.page === 'stock') delete view.bbkItem;
    render();
  },
  guide: () => go('guide'),
  settings: () => go('settings'),
  calculations: () => go('calcs'),
  home: () => go('home', {}, true),
};
const forms = {};
document.addEventListener('click', (event) => {
  const b = event.target.closest('button[data-action]');
  if (b) {
    const fn = actions[b.dataset.action];
    if (fn) fn(b.dataset.id, b);
  }
});
document.addEventListener('submit', (event) => {
  event.preventDefault();
  const el = event.target,
    data = new FormData(el);
  forms[el.dataset.form](Object.fromEntries(data), el.dataset.id, data);
});
document.addEventListener('input', (event) => {
  if (event.target.id === 'query') {
    query = event.target.value;
    $('#results').innerHTML = view.page === 'recipes' ? recipeResults() : stockResults();
  }
});
