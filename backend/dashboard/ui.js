// State lives in this page only. The session itself is an HttpOnly cookie.
export const $ = (selector, root = document) => root.querySelector(selector);
export const session = { user: null, page: '', revision: 0 };
export const actions = Object.create(null);
export const esc = value => String(value ?? '').replace(/[&<>"']/g, c =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
export const icon = (name, size = 20) =>
  `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor"
    stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${window.ICONS[name] || ''}</svg>`;
export const button = (action, text, glyph = '', variant = '', value = '') =>
  `<button type="button" class="btn ${variant}" data-action="${action}" data-id="${esc(value)}">
    ${glyph ? icon(glyph, 18) : ''}${esc(text)}</button>`;
export const tool = (action, text, glyph, value = '') =>
  `<button type="button" class="icon-btn" data-action="${action}" data-id="${esc(value)}"
    title="${esc(text)}" aria-label="${esc(text)}">${icon(glyph)}</button>`;
export const field = (label, control) => `<label class="field"><span>${esc(label)}</span>${control}</label>`;
export const input = (name, value = '', attrs = '') =>
  `<input name="${name}" value="${esc(value)}" ${attrs}>`;
export const textarea = (name, value, max, required = false) =>
  `<textarea rows="3" name="${name}" maxlength="${max}" ${required ? 'required' : ''}>${esc(value)}</textarea>`;
export const select = (name, options, value) =>
  `<select name="${name}">${(Array.isArray(options) ? options.map(v => [v, v]) : Object.entries(options))
    .map(([k, v]) => `<option value="${esc(k)}" ${String(k) === String(value) ? 'selected' : ''}>${esc(v)}</option>`).join('')}</select>`;
export const avatar = name => `<span class="avatar">${esc(Array.from(name || '?')[0].toLocaleUpperCase('de'))}</span>`;
export const pill = (text, tone = '') => `<span class="pill ${tone}">${esc(text)}</span>`;
export const note = (text, glyph = 'info') => `<p class="hint">${icon(glyph, 18)}<span>${esc(text)}</span></p>`;
export const empty = (title, text, glyph, links = '') =>
  `<div class="empty"><span class="tile">${icon(glyph, 25)}</span><div><h3>${esc(title)}</h3><p>${esc(text)}</p></div>${links}</div>`;
export const row = (symbol, title, caption, links = '', extra = '') =>
  `<div class="row">${symbol}<div class="grow"><h3>${esc(title)}</h3>${caption ? `<p>${esc(caption)}</p>` : ''}${extra}</div>
    ${links ? `<div class="actions">${links}</div>` : ''}</div>`;
export const tile = (glyph, tone = '') => `<span class="tile ${tone}">${icon(glyph, 21)}</span>`;
export const panel = (title, content, links = '') =>
  `<section class="panel"><div class="section-head"><h2>${esc(title)}</h2>${links}</div>${content}</section>`;
export const heading = (title, subtitle, links = '') =>
  `<header class="heading"><div><h1>${esc(title)}</h1><p>${esc(subtitle)}</p></div><div class="actions">${links}</div></header>`;
export const fmt = n => Number(n).toLocaleString('de-DE', {maximumFractionDigits: 2});
export const date = (n, time = true) => n ? new Date(n).toLocaleString('de-DE', {
  dateStyle: 'medium', ...(time ? {timeStyle: 'short'} : {})
}) : '';
export const view = html => { $('#view').innerHTML = html; };
export const reload = () => actions.refresh();

// Only predefined destinations belong in history. Keep IDs, names, codes and queries in memory.
const destinations = {
  pantry: {tab:['stock','week','cart','bbk'], week:['1','2','3','4'],
    filter:['due','equipment','Wasser','Essen','Ausrüstung','Gekocht','Hygiene','Gesundheit']},
  handbook: {area:['urgent','wohnung','haus','wildnis','vorsorge','touren','kueche'], topic:/^[a-z0-9][a-z0-9-]{0,80}$/, card:/^[a-z0-9][a-z0-9-]{0,80}$/},
  family: {section:['overview','kit','custom','cart']},
  devices: {scope:['mine','all']}, loans: {filter:['active','incoming','outgoing']}, friends: {},
  team: {status:['open','mine','late','done','all']},
  energy: {kind:['power','storage','gas','news'],country:/^[A-Z]{2}$/},
};
function parameters(page,options) {
  const values = new URLSearchParams();
  if (Object.hasOwn(destinations,page)) {
    for (const [key,allowed] of Object.entries(destinations[page])) {
      const value=String(options?.[key] ?? '');
      if (Array.isArray(allowed) ? allowed.includes(value) : allowed.test(value)) values.set(key,value);
    }
  }
  return values;
}
export function readRoute() {
  const [page,search] = location.hash.slice(1).split('?');
  const valid = Object.hasOwn(destinations,page) ? page : 'pantry';
  const options=Object.fromEntries(parameters(valid,Object.fromEntries(new URLSearchParams(search))));
  return {page:valid,options};
}
export function rememberView(options={},replace=false) {
  if (!session.user || !Object.hasOwn(destinations,session.page)) return;
  const query=parameters(session.page,options).toString();
  const hash='#'+session.page+(query?'?'+query:'');
  if (hash !== location.hash) history[replace?'replaceState':'pushState'](null,'',hash);
}
export const linkRow = (action,id,symbol,title,caption,extra='',links='') =>
  `<div class="row linked-row"><button type="button" class="row-link" data-action="${action}" data-id="${esc(id)}">
    ${symbol}<span class="grow"><strong>${esc(title)}</strong>${caption ? `<span class="row-caption">${esc(caption)}</span>` : ''}${extra}</span>
    ${icon('chevron-right',18)}</button>${links?`<div class="actions">${links}</div>`:''}</div>`;
let timeout;
export function toast(text) {
  window.clearTimeout(timeout);
  $('#notice').textContent = text;
  timeout = window.setTimeout(() => { $('#notice').textContent = ''; }, 4500);
}

export class ApiError extends Error {
  constructor(message, code) { super(message); this.code = code; }
}
export async function api(endpoint, data) {
  const rev = session.revision;
  let response, body;
  try {
    response = await fetch('/api/' + endpoint, {
      method: data ? 'POST' : 'GET', cache: 'no-store', credentials: 'same-origin',
      headers: data ? {'Content-Type': 'application/json', 'X-Rescue-Client': 'web', ...(session.user ? {'X-Rescue-User':session.user.uid} : {})} : {},
      body: data ? JSON.stringify(data) : undefined,
      signal: AbortSignal.timeout(30000), redirect: 'error',
    });
    body = await response.json();
  } catch {
    throw new ApiError('Server nicht erreichbar. Bitte prüfe die Verbindung und lade den Stand vor einem erneuten Versuch neu.', 'network');
  }
  if (rev !== session.revision) throw new ApiError('', 'outdated');
  if (!response.ok || body?.error) {
    const code = body?.error?.code || String(response.status);
    if ((code === 'unauthenticated' || response.status === 401) && session.user && endpoint !== 'delete') {
      actions.expired();
      throw new ApiError('', 'outdated');
    }
    throw new ApiError(body?.error?.message || 'Die Anfrage ist fehlgeschlagen. Bitte versuche es erneut.', code);
  }
  return body;
}
export const rpc = (action, fields = {}) => api('rescue', {action, ...fields});
export const mutate = (action, fields = {}) => rpc(action, {opId: crypto.randomUUID(), ...fields});

const dialog = $('#sheet');
let submitSheet;
export function close() {
  dialog.close();
  dialog.replaceChildren();
  submitSheet = undefined;
}
dialog.addEventListener('cancel', event => { event.preventDefault(); if (!busy) close(); });
export function sheet(title, content, submit, label = 'Speichern', danger = false) {
  submitSheet = submit;
  dialog.innerHTML = `<form id="sheetForm" method="dialog">
    <header class="section-head"><h2 id="sheetTitle">${esc(title)}</h2>${tool('close','Schließen','x')}</header>
    <div class="sheet-content">${content}</div>
    <p class="error" role="alert"></p>
    ${submit ? `<footer class="actions">${button('close', 'Abbrechen')}<button class="btn ${danger ? 'danger' : 'primary'}" type="submit">${esc(label)}</button></footer>` : ''}
    </form>`;
  if (!dialog.open) dialog.showModal();
  dialog.scrollTop = 0;
  ($('input:not([type=hidden]), textarea, select, button[type=submit]', dialog) || $('button', dialog)).focus({preventScroll: true});
}
export function confirmAction(title, text, label, run, danger = false) {
  sheet(title, `<p>${esc(text)}</p>`, run, label, danger);
}
actions.close = close;
export async function saved(text) {
  close();
  toast(text);
  await reload();
}
export function warn(error) {
  if (error?.code === 'outdated') return;
  const message = error instanceof ApiError ? error.message : 'Das hat nicht geklappt. Bitte lade die Seite erneut.';
  const target = dialog.open ? $('.error',dialog) : $('#pageError');
  if (target) {
    target.textContent = message;
    target.scrollIntoView({block:'nearest'});
  } else toast(message);
}

let busy = false;
export async function guard(fn) {
  if (busy) return;
  busy = true;
  document.body.setAttribute('aria-busy','true');
  for (const el of document.querySelectorAll('.error')) el.textContent = '';
  try { await fn(); }
  catch (err) { warn(err); }
  finally { busy = false; document.body.removeAttribute('aria-busy'); document.dispatchEvent(new Event('rescue-idle')); }
}
document.addEventListener('click', event => {
  const control = event.target.closest('button[data-action]');
  if (!control || !actions[control.dataset.action]) return;
  guard(() => actions[control.dataset.action](control.dataset.id, control));
});
document.addEventListener('submit', event => {
  event.preventDefault();
  const form = event.target;
  const fn = form.id === 'sheetForm' ? submitSheet : actions[form.dataset.form];
  if (!fn) return;
  const fields = Object.fromEntries(new FormData(form));
  for (const key of Object.keys(fields)) if (typeof fields[key] === 'string' && key !== 'password') fields[key] = fields[key].trim();
  guard(() => fn(fields,form));
});
