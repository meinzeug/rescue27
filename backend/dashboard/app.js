import { $, session, actions, api, rpc, icon, esc, button, tool, avatar, input, field,
  readRoute, rememberView, linkRow, tile, select, note, sheet, close, toast, warn, guard, view, ApiError } from './ui.js';
import { pantryPage, clearPantry } from './pantry.js';
import { devicePage, loansPage, friendsPage, clearLending, levels } from './lending.js';
import { teamPage, clearTeam } from './team.js';
import { familyPage, clearFamily } from './family.js';
import { handbookPage } from './handbook.js';
import { energyPage, clearEnergy } from './energy.js';
import { downloadLinks, offerGoogle, beginGoogle, deletionWarning } from './access.js';

const pages = {
  pantry: ['Mein Vorrat', 'boxes', pantryPage],
  handbook: ['Handbuch', 'book-open', handbookPage],
  family: ['Familie', 'house', familyPage],
  devices: ['Geräte', 'package', devicePage],
  loans: ['Ausleihen', 'refresh-cw', loansPage],
  friends: ['Freunde', 'users-round', friendsPage],
  team: ['Lagezentrum', 'clipboard-list', teamPage],
  energy: ['Energielage', 'activity', energyPage],
};
const brand = '<span class="brand"><img src="/icon.svg" width="48" height="48" alt="">RESCUE<span>27</span></span>';
const privacy = '<a href="/datenschutz.html">Datenschutz</a>';
const username = field('Benutzername',input('username','','required minlength="3" maxlength="40" autocapitalize="none" spellcheck="false" autocomplete="username" pattern="[a-z0-9][a-z0-9._\\-]{2,39}" title="3 bis 40 Kleinbuchstaben, Zahlen, Punkte, Binde- oder Unterstriche. Beginne mit einem Buchstaben oder einer Zahl."'));
const fullname = value => field('Vorname oder Spitzname',input('name',value,'required maxlength="50" autocomplete="nickname" pattern=".*\\S.*"'));
const password = create => field('Passwort',input('password','','type="password" required minlength="12" maxlength="128" autocomplete="' + (create ? 'new' : 'current') + '-password"'));

function clearData() {
  clearPantry(); clearLending(); clearTeam(); clearFamily(); clearEnergy(); close(); toast('');
  session.revision++;
}
function welcome(content) {
  $('#app').innerHTML = `<main class="auth">
    <section class="story">
      ${brand}
      <div class="intro">
        <h1>Gut vorbereitet.<br><em>Gemeinsam.</em></h1>
        <p>Plane deine Vorräte, verleihe Geräte und organisiere Hilfe im Freundeskreis.</p>
        ${downloadLinks}
      </div>
      <div class="art"><img src="/pantry.webp" alt="" width="840" height="560"></div>
    </section>
    <section class="welcome">
      <div class="auth-box">${content}
        <div class="legal">${privacy}</div>
      </div>
    </section></main>`;
}
function auth(create = false, message = '') {
  pendingRoute=null;
  clearData();
  session.user = null;
  session.page = '';
  document.title = 'RESCUE27 · ' + (create ? 'Konto erstellen' : 'Anmelden');
  welcome(`<span class="overline">${icon('shield-check',17)} Persönlicher Bereich</span>
        <h2>${create ? 'Konto erstellen' : 'Willkommen zurück'}</h2>
        <p>${create ? 'Für ein Passwortkonto brauchst du keine E-Mail-Adresse.' : 'Melde dich bei RESCUE27 an.'}</p>
        <form data-form="${create ? 'register' : 'login'}" method="post">
          ${create ? fullname('') : ''}${username}
          ${create ? '<small>3–40 Zeichen. Kleinbuchstaben, Ziffern, Punkt, Binde- und Unterstrich. Mit Buchstabe oder Ziffer beginnen.</small>' : ''}
          ${password(create)}
          ${create ? '<small>12–128 Zeichen. Bewahre deine Zugangsdaten sicher auf.</small>' : ''}
          <p class="error" id="pageError" role="alert">${esc(message)}</p>
          <button type="submit" class="btn primary big">${create ? 'Konto erstellen' : 'Anmelden'} ${icon('arrow-right')}</button>
        </form>
        <div id="google-option" aria-live="polite"></div>
        <div class="switch">${create ? 'Bereits registriert?' : 'Noch kein Konto?'}
          ${button(create ? 'loginMode' : 'registerMode',create ? 'Anmelden' : 'Konto erstellen','','link')}</div>`);
  void offerGoogle($('#google-option'));
}
function googleFlow(deleting) {
  if (deleting ? session.user?.authProvider !== 'google' : session.user) return;
  clearData();
  session.page = '';
  document.title = 'RESCUE27 · Google-Anmeldung';
  welcome(`<div id="google-view"></div>`);
  return beginGoogle($('#google-view'),deleting);
}
actions.googleLogin = () => googleFlow(false);
actions.googleDelete = () => googleFlow(true);
actions.download = () => sheet('RESCUE27 für Android', downloadLinks +
  note('Dies ist eine Testversion. Prüfe vor der Installation die SHA-256-Prüfsumme der heruntergeladenen Datei.'));
actions.loginMode = () => auth();
actions.registerMode = () => auth(true);
actions.expired = () => auth(false,'Die Sitzung ist abgelaufen. Bitte melde dich erneut an.');
actions.login = async values => enter((await api('login',values)).user);
actions.register = async values => enter((await api('register',values)).user);
actions.logout = async () => { await api('logout',{}); auth(); };
async function enter(user, first) {
  if (!user?.uid) return auth();
  clearData();
  session.user = user;
  $('#app').innerHTML = `<div class="layout">
    <aside><button type="button" class="home-link" data-action="navigate" data-id="pantry" aria-label="RESCUE27 – zum Vorrat">${brand}</button><nav aria-label="Bereiche">${Object.entries(pages).map(([k,[name,glyph]]) =>
      button('navigate',name,glyph,'nav-item',k)).join('')}</nav>
      <div class="account">
        ${button('download','Android-App','monitor-smartphone','sidebar-apk')}
        <button class="identity" type="button" data-action="profile">${avatar(user.name)}
          <span class="grow"><b>${esc(user.name)}</b><small>Mein Konto</small></span>${icon('settings',18)}</button>
        <div class="bottom">${privacy}${button('logout','Abmelden','','link')}</div>
      </div>
    </aside>
    <main class="desk">
      <div class="topline"><button class="quick-open" type="button" data-action="quick" aria-keyshortcuts="Control+k Meta+k">${icon('search',17)} Schnellzugriff <kbd>Strg K</kbd></button>
        <div class="actions">${tool('download','Android-App herunterladen','monitor-smartphone')}${button('refresh','Aktualisieren','refresh-cw','link')}${tool('profile','Mein Konto','settings')}</div></div>
      <p class="error" id="pageError" role="alert"></p><div id="view"></div>
    </main></div>`;
  const route=readRoute();
  await actions.navigate(first || route.page,first && first!==route.page ? {} : route.options,'replace');
}
actions.refresh = () => actions.navigate(session.page,{},'refresh');
actions.navigate = async (page,options={},mode='push') => {
  if (!Object.hasOwn(pages,page) || !session.user) return;
  if (options instanceof Element || !options) options={};
  if (page !== session.page) clearData();
  else if ($('#sheet').open) close();
  session.page = page;
  if (mode!=='refresh') {
    window.scrollTo(0,0);
    if (page==='pantry') options={tab:'stock',...options};
    if (page==='family') options={section:'overview',...options};
    rememberView(options,mode==='replace');
  }
  document.title = pages[page][0] + ' · RESCUE27';
  for (const n of document.querySelectorAll('nav button')) {
    if (n.dataset.id === page) {
      n.setAttribute('aria-current','page');
      if (n.parentElement.scrollWidth>n.parentElement.clientWidth) {
        n.parentElement.scrollLeft=n.offsetLeft-(n.parentElement.clientWidth-n.offsetWidth)/2;
      }
    }
    else n.removeAttribute('aria-current');
  }
  if (page !== 'energy' || !$('#energy-page')) {
    view('<div class="loading" role="status">Aktueller Stand wird geladen …</div>');
  }
  try {
    await pages[page][2](mode==='refresh' ? (page==='handbook' ? readRoute().options : undefined) : options);
    if (mode!=='refresh') {
      const tabs=page==='pantry' && (options.filter || options.tab!=='stock') ? $('.pantry-tabs') :
        page==='family' && options.section!=='overview' ? $('.family-tabs') : null;
      const focus=tabs?.querySelector('.active') || $('#view [data-handbook-focus]') || $('#view [data-handbook-area]') || $('#view h1');
      if (focus && mode==='push') {
        if (focus.matches('h1,[data-handbook-focus],[data-handbook-area]')) focus.tabIndex=-1;
        focus.focus({preventScroll:true});
      }
      if (tabs && tabs.getBoundingClientRect().top>window.innerHeight*0.5) tabs.scrollIntoView({block:'start'});
    }
  }
  catch (error) {
    if (error.code === 'outdated') return;
    if (session.user) view(button('refresh','Erneut laden','refresh-cw'));
    warn(error);
  }
};
// Browser navigation restores the view, never an editor or a mutating action.
let pendingRoute;
function restoreRoute() {
  if (!pendingRoute || !session.user || !$('#view') || document.body.hasAttribute('aria-busy')) return;
  const {page,options}=pendingRoute;
  pendingRoute=null;
  guard(()=>actions.navigate(page,options,'replace'));
}
window.addEventListener('popstate',()=>{
  if (!session.user || !$('#view')) return;
  pendingRoute=readRoute();
  restoreRoute();
});
document.addEventListener('rescue-idle',restoreRoute);
const shortcuts = [
  ['Bestand','pantry',{tab:'stock'},'boxes','Vorräte Lebensmittel'],
  ['Wasser','pantry',{tab:'stock',filter:'Wasser'},'droplet','Getränke'],
  ['Lebensmittel','pantry',{tab:'stock',filter:'Essen'},'utensils','Essen'],
  ['Prüftermine','pantry',{tab:'stock',filter:'due'},'calendar-clock','Fällig Haltbarkeit MHD'],
  ['Ausstattung','pantry',{tab:'stock',filter:'equipment'},'backpack','Ausrüstung Hygiene Gesundheit'],
  ['Gekochte Portionen','pantry',{tab:'stock',filter:'Gekocht'},'cooking-pot','Vorgekocht'],
  ['Hygiene','pantry',{tab:'stock',filter:'Hygiene'},'hand-heart'],
  ['Gesundheit','pantry',{tab:'stock',filter:'Gesundheit'},'briefcase-medical','Medikamente'],
  ['Vier-Wochen-Plan','pantry',{tab:'week'},'calendar-days','Einkauf planen'],
  ['Einkaufsliste','pantry',{tab:'cart'},'shopping-cart','Einkaufen'],
  ['Handbuch','handbook',{},'book-open','Survival Krisenvorsorge Notfall Wissen Anleitungen'],
  ['BBK-Checkliste','pantry',{tab:'bbk'},'list-checks','Vorsorge Notvorrat Stromausfall'],
  ['Haushalte','family',{section:'overview'},'house','Familienverbund'],
  ['Gemeinsame Ausstattung','family',{section:'kit'},'backpack','Ausrüstung'],
  ['Eigene Artikel','family',{section:'custom'},'package-plus'],
  ['Gemeinsame Einkäufe','family',{section:'cart'},'shopping-basket','Einkaufsliste'],
  ['Geräte finden','devices',{scope:'all'},'package','Ausleihen'],
  ['Meine Geräte','devices',{scope:'mine'},'box'],
  ['Ausleihen und Anfragen','loans',{},'refresh-cw','Rückgabe'],
  ['Freundeskreis','friends',{},'users-round','Einladung Kontakte'],
  ['Aufgaben und Teamjournal','team',{},'clipboard-list','Krisenstab Lagezentrum'],
  ['Meine Aufgaben','team',{status:'mine'},'list-checks'],
  ['Überfällige Aufgaben','team',{status:'late'},'calendar-clock','Fristen Termine'],
  ['Stromausfälle','energy',{kind:'power'},'zap-off','Blackout'],
  ['Gasspeicher','energy',{kind:'storage'},'flame','Füllstand'],
  ['Gasversorgung','energy',{kind:'gas'},'activity','Gasmangel'],
  ['Meldungen','energy',{kind:'news'},'notebook-tabs','Bundesnetzagentur'],
];
actions.quick = () => {
  sheet('Schnellzugriff',field('Bereich oder Funktion',input('destination','','placeholder="z. B. Wasser, Einkauf, Strom" autocomplete="off"'))+
    '<div id="destinations"></div>',undefined);
  const search=$('[name=destination]');
  const draw=()=>{
    const terms=search.value.toLocaleLowerCase('de').trim().split(/\s+/);
    $('#destinations').innerHTML=shortcuts.map(([title,page,,glyph,keywords],i)=>{
      const label=pages[page][0];
      const haystack=[title,label,keywords].join(' ').toLocaleLowerCase('de');
      return terms.every(t=>haystack.includes(t)) ? linkRow('shortcut',i,tile(glyph),title,label) : '';
    }).join('') || '<p role="status">Kein Ziel gefunden. Probiere einen anderen Begriff.</p>';
  };
  search.addEventListener('input',draw);
  search.addEventListener('keydown',e=>{
    if (e.key==='Enter' || e.key==='ArrowDown') {
      e.preventDefault();
      const first=$('#destinations button');
      if (e.key==='Enter') first?.click(); else first?.focus();
    }
  });
  draw();
};
actions.shortcut = id => {
  const [,page,options]=shortcuts[+id];
  return actions.navigate(page,options);
};
document.addEventListener('keydown',event=>{
  if (!(event.ctrlKey || event.metaKey) || event.key.toLowerCase()!=='k' || !session.user || !$('#view') || $('#sheet').open) return;
  event.preventDefault();
  guard(actions.quick);
});
actions.profile = async () => {
  const profile = await rpc('profile');
  if (profile.id !== session.user.uid) return actions.expired();
  sheet('Mein Konto', `<div class="inline">${avatar(profile.name)}<div><b>${esc(session.user.username)}</b>
    <small>${session.user.authProvider === 'google' ? 'Anmeldung über Google' : 'Anmeldung mit Passwort'}</small></div></div>
    ${fullname(profile.name)}${field('Gerätesuche im Freundeskreis',select('depth',Object.fromEntries(Object.entries(levels).filter(([id]) => id !== '0')),profile.depth))}
    ${field('Voreinstellung für neue Geräte',select('share',levels,profile.share))}
    ${note('Ein weiterer Kontaktgrad erweitert den Kreis jeweils um die Freunde der bisherigen Kontakte. Bestehende Geräte behalten ihre eigene Freigabe.')}
    ${downloadLinks}
    <div class="actions">${button('logout','Abmelden')}${button('deleteAccount','Konto löschen','trash-2','link destructive')}</div>
    <div class="legal">${privacy}</div>`, async data => {
      const updated = await rpc('profile',{name:data.name,depth:+data.depth,share:+data.share});
      session.user.name = updated.name;
      const previous = session.page;
      await enter(session.user,previous);
      toast('Profil gespeichert.');
    });
};
actions.deleteAccount = () => {
  if (session.user.authProvider === 'google') {
    return sheet('Konto löschen?',`<p>${deletionWarning}</p>
      ${note('Bestätige zunächst dein bisheriges Google-Konto. Beim Laden verbindet sich dein Browser mit Google. Danach entscheidest du endgültig über die Löschung.')}
      ${button('googleDelete','Google-Anmeldung laden','external-link','primary')}
      ${button('close','Abbrechen')}`);
  }
  sheet('Konto endgültig löschen?', `<p>${deletionWarning}</p>
    ${password(false)}<label class="check"><input type="checkbox" required>Ich möchte mein Konto endgültig löschen.</label>`,
    async ({password}) => { await api('delete',{password}); auth(); toast('Konto gelöscht.'); },'Endgültig löschen',true);
};

async function start() {
  try { await enter((await api('session')).user); }
  catch (error) {
    if (error.code === 'outdated') return;
    const loggedOut = ['unauthenticated','401'].includes(error.code);
    auth(false,loggedOut ? '' : error instanceof ApiError ? error.message : 'Bitte lade die Seite erneut.');
  }
}
window.addEventListener('pageshow', event => { if (event.persisted) window.location.reload(); });
window.addEventListener('pagehide', () => { clearData(); $('#app').replaceChildren(); });
guard(start);
