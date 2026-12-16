import { $, session, actions, rpc, mutate, esc, icon, button, tool, avatar, input, field,
  select, textarea, note, pill, row, tile, heading, panel, empty, date, view,
  sheet, confirmAction, saved, ApiError } from './ui.js';

export const levels = {0:'Nur ich',1:'Direkte Freunde',2:'Bis zum 2. Kontaktgrad',3:'Bis zum 3. Kontaktgrad',4:'Bis zum 4. Kontaktgrad'};
let profile, query, mine, cursor, results, incomplete, selected, requests, previewCode;
export function clearLending() {
  profile = cursor = selected = previewCode = null;
  results = []; requests = []; incomplete = false;
  query = ''; mine = false;
}
const own = d => d.ownerId === session.user.uid;
const detail = id => results.find(d=>d.id===id);
const idOf = who => who.uid || who.id;
const ref = d => ({id:d.id,version:d.version});
const warnPage = () => incomplete ? note('Die Ergebnisse sind begrenzt. Suche gezielt nach einem Namen oder schränke den Freundeskreis in deinem Konto ein.','circle-alert') : '';
const deviceList = items => items.map(d=>row(tile('package',own(d)?'':'orange'),d.name,
  [d.category,own(d)?'Mein Gerät':d.ownerName, d.number ? 'Nr. '+d.number : ''].filter(Boolean).join(' · '),
  status(d) + button('detail','Details','chevron-right','',d.id))).join('');
function status(d) {
  if (d.conflict?.length) return pill('Übergabe prüfen','warn');
  if (d.reported) return pill('Rückgabe gemeldet','warn');
  if (d.loaned) return pill('Verliehen','neutral');
  return d.requested ? pill('Angefragt','warn') : pill('Verfügbar');
}
async function loadProfile() {
  profile = await rpc('profile');
  if (profile.id !== session.user.uid) { actions.expired(); throw new ApiError('','outdated'); }
}
export async function devicePage() {
  await loadProfile();
  await search();
}
async function search(more=false) {
  const page = await rpc('search',{query,mine,...(more ? {cursor} : {})});
  results = more ? [...new Map([...results,...page.items].map(d=>[d.id,d])).values()] : page.items;
  cursor = page.cursor;
  incomplete = page.incomplete;
  view(heading('Geräte','Finde verfügbare Geräte oder biete eigene zum Verleih an.',button('newDevice','Gerät anlegen','plus','primary')) +
    `<form class="filters" data-form="deviceSearch">
      <label class="search">${icon('search')}${input('query',query,'type="search" aria-label="Geräte suchen" placeholder="Geräte suchen" maxlength="120"')}</label>
      <label class="filter"><span class="sr">Suchbereich</span>${select('scope',{all:'Mein Netzwerk',mine:'Meine Geräte'},mine?'mine':'all')}</label>
      <button type="submit" class="btn primary">Suchen</button></form>` +
    panel(mine?'Meine Geräte':'In meinem Netzwerk',deviceList(results) +
      (cursor ? '<div class="more">'+button('moreDevices','Weitere Geräte laden','chevron-down')+'</div>' :
        !results.length ? empty('Keine Geräte gefunden',query?'Versuche es mit einem anderen Suchbegriff.':'Hier erscheinen deine Geräte und Freigaben aus deinem Freundeskreis.','package-open') : '') +
      warnPage(),pill(mine?'Eigener Bestand':levels[profile.depth],'neutral')));
}
actions.deviceSearch = data => { query=data.query; mine=data.scope==='mine'; return search(); };
actions.moreDevices = () => search(true);
actions.newDevice = () => deviceForm();
actions.editDevice = () => deviceForm(selected);
const sharingHint = 'Name, Beschreibung, Ablagehinweis und Foto sind für den gewählten Kreis sichtbar. Keine Privatadressen, Zugangscodes oder erkennbaren Personen eintragen.';
function deviceForm(d) {
  sheet(d?'Gerät bearbeiten':'Gerät anlegen',`
    ${field('Gerätename',input('name',d?.name,'required maxlength="100" pattern=".*\\S.*"'))}
    ${field('Kategorie (optional)',input('category',d?.category,'maxlength="60"'))}
    ${field('Beschreibung (optional)',textarea('note',d?.note,500))}
    ${field('Ablagehinweis (optional)',input('place',d?.place,'maxlength="100"'))}
    ${field(d?.hasPhoto?'Foto ersetzen':'Foto (optional)',input('photo','','type="file" accept="image/jpeg,image/png"'))}
    <small>JPG oder PNG, bis zu 2 MB und 16 Megapixel.</small>
    ${d?.hasPhoto ? '<label class="check"><input name="removePhoto" type="checkbox">Vorhandenes Foto entfernen</label>' : ''}
    ${field('Sichtbarkeit',select('share',levels,d?.share ?? profile.share))}
    ${note(sharingHint,'shield-check')}`, async data => {
      const fields = {name:data.name,note:data.note,place:data.place,category:data.category,share:+data.share};
      if (d) Object.assign(fields,ref(d));
      if (data.photo?.size) {
        if (data.removePhoto) throw new ApiError('Wähle entweder ein neues Foto oder das Entfernen des bisherigen Fotos.');
        fields.photo = await encode(data.photo);
      } else if (data.removePhoto) fields.photo = '';
      await mutate('save',fields);
      if (!d) {query='';mine=true;}
      await saved('Gerät gespeichert.');
    });
}
async function encode(file) {
  if (!['image/jpeg','image/png'].includes(file.type) || file.size > 2*1024*1024)
    throw new ApiError('Bitte wähle ein JPG- oder PNG-Bild bis 2 MB.');
  return new Promise((resolve,reject) => {
    const reader = new FileReader();
    reader.addEventListener('load',()=>resolve(reader.result.split(',')[1]));
    reader.addEventListener('error',()=>reject(new ApiError('Das Foto konnte nicht gelesen werden.')));
    reader.readAsDataURL(file);
  });
}
actions.detail = async id => {
  const d = session.page === 'loans' ? detail(id) : await rpc('detail',{id});
  selected = d;
  const owner = own(d);
  const links = [];
  if (d.loaned) {
    if (owner && d.conflict?.length) links.push(button('resolveLoan','Übergabe klären','users-round','primary'));
    else if (owner) links.push(button('finishLoan','Rückgabe bestätigen','package-check','primary'));
    else if (d.borrowerId===session.user.uid && !d.reported) links.push(button('reportLoan','Rückgabe melden','check','primary'));
  } else if (owner && !d.restricted) {
    links.push(button('assignLoan','Direkt verleihen','users-round','primary'));
  } else if (!owner && !d.restricted) {
    links.push(d.requested ? button('withdrawDevice','Anfrage zurückziehen') : button('askLoan','Ausleihe anfragen','arrow-right','primary'));
  }
  if (owner && !d.restricted) links.push(button('editDevice','Bearbeiten','pencil'),button('removeDevice','Löschen','trash-2','link destructive'));
  sheet(d.name,`<div class="inline">${status(d)}<small>${esc(d.category)} · Nr. ${esc(d.number)}</small></div>
    ${d.hasPhoto && !d.restricted ? '<div id="devicePhoto">'+button('showPhoto','Foto ansehen','package')+'</div>' : ''}
    <div><h3>${owner?'Mein Gerät':'Von '+esc(d.ownerName)}</h3>
      ${owner && !d.restricted ? '<p>Freigabe · '+esc(levels[d.share])+'</p>' : ''}
      ${owner && d.borrowerName ? '<p>Verliehen an '+esc(d.borrowerName)+'</p>' : ''}</div>
    ${d.restricted ? note('Die Freigabe wurde beendet. Die laufende Ausleihe kann noch abgeschlossen werden.') : ''}
    ${d.note ? '<p class="preserve">'+esc(d.note)+'</p>' : ''}
    ${d.place && !d.restricted ? '<p>Ablagehinweis · '+esc(d.place)+'</p>' : ''}
    ${d.reported ? note('Die Rückgabe wurde gemeldet. Die Person, der das Gerät gehört, bestätigt den Empfang.') : ''}
    <div class="actions">${links.join('')}</div>`);
};
actions.showPhoto = async () => {
  const {photo} = await rpc('photo',{id:selected.id});
  if (!photo || !/^[A-Za-z0-9+/]+=*$/.test(photo)) throw new ApiError('Kein lesbares Foto hinterlegt.');
  const img = new Image();
  img.className='device-photo'; img.alt='Gerätefoto'; img.src='data:image/jpeg;base64,'+photo;
  $('#devicePhoto').replaceChildren(img);
};
async function deviceChange(action, item, fields, message) {
  await mutate(action,{...ref(item), ...fields});
  await saved(message);
}
actions.removeDevice = () => confirmAction('Gerät löschen?',
  selected.name + ' aus dem Katalog entfernen? Offene Anfragen entfallen. Eine laufende Ausleihe bleibt bis zur Rückgabe sichtbar.',
  'Löschen',()=>deviceChange('remove',selected,{},'Gerät entfernt.'),true);
actions.askLoan = () => sheet('Ausleihe anfragen',
  `<p>${esc(selected.name)} von ${esc(selected.ownerName)}</p>`+field('Nachricht (optional)',textarea('message','',500)) +
  note('Nur die Person, der das Gerät gehört, erhält diese Nachricht.'),
  ({message})=>deviceChange('request',selected,{message},'Anfrage gesendet.'),'Anfrage senden');
actions.withdrawDevice = () => cancelRequest(selected);
function loanTo(conflict) {
  const list = conflict ? selected.conflict : profile.friends;
  if (!list?.length) return sheet('Direkt verleihen',note('Verbinde dich zuerst unter „Freunde“ mit der Person, der du das Gerät übergeben hast.'));
  sheet(conflict?'Übergabe klären':'Direkt verleihen',
    `<p>Wer hat „${esc(selected.name)}“ tatsächlich übernommen?</p>`+
    field('Person',select('uid',Object.fromEntries(list.map(p=>[idOf(p),p.name]))))+
    note('Offene Anfragen zu diesem Gerät werden beendet. Bestätige erst nach der Übergabe.'),
    ({uid})=>deviceChange(conflict?'resolve':'assign',selected,{uid},'Übergabe bestätigt.'),'Übergabe bestätigen');
}
actions.assignLoan = () => loanTo(false);
actions.resolveLoan = () => loanTo(true);
actions.finishLoan = () => confirmAction('Rückgabe bestätigen?','Hast du „'+selected.name+'“ wieder erhalten? Erst dann wird es erneut verfügbar.',
  'Erhalten',()=>deviceChange('return',selected,{},'Ausleihe abgeschlossen.'));
actions.reportLoan = () => confirmAction('Rückgabe melden?','Hast du „'+selected.name+'“ zurückgegeben? Die Ausleihe endet nach der Empfangsbestätigung.',
  'Zurückgegeben',()=>deviceChange('report',selected,{},'Rückgabe gemeldet.'));

export async function loansPage() {
  const data = await rpc('loans');
  results=data.items; requests=data.requests; incomplete=data.incomplete;
  view(heading('Ausleihen','Von der ersten Anfrage bis zur bestätigten Rückgabe.')+
    panel('Offene Anfragen',requests.map((r,index)=>row(avatar(own(r)?r.name:r.ownerName),r.deviceName,
      own(r)?r.name+' möchte ausleihen':'An '+r.ownerName,
      own(r)?button('reviewLoan','Prüfen','arrow-right','',index):button('withdrawLoan','Zurückziehen','','',index),
      r.message ? '<p class="preserve">'+esc(r.message)+'</p>' : '')).join('') ||
      empty('Keine offenen Anfragen','Hier siehst du erhaltene und gesendete Anfragen.','circle-check'),pill(requests.length))+
    panel('Laufende Ausleihen',deviceList(results) || empty('Keine laufenden Ausleihen','Im Gerätekatalog kannst du nach verfügbaren Geräten suchen.','package-open',button('navigate','Zu den Geräten','arrow-right','','devices')),pill(results.length))+
    warnPage());
}
actions.reviewLoan = index => {
  const r = requests[index];
  sheet('Anfrage prüfen',`<p>${esc(r.name)} möchte „${esc(r.deviceName)}“ ausleihen.</p>
    ${r.message ? '<p class="box preserve">'+esc(r.message)+'</p>' : ''}
    ${note('Wenn du zusagst, wird das Gerät als verliehen markiert. Alle übrigen Anfragen zu diesem Gerät enden.')}
    ${button('declineLoan','Anfrage ablehnen','x','link destructive',index)}`,
    ()=>deviceChange('approve',r,{uid:r.uid},'Ausleihe bestätigt.'),'Ausleihe bestätigen');
};
actions.declineLoan = index => {
  const r = requests[index];
  return deviceChange('decline',r,{uid:r.uid},'Anfrage abgelehnt.');
};
const cancelRequest = r => confirmAction('Anfrage zurückziehen?', 'Die Anfrage für „'+(r.deviceName || r.name)+'“ wird entfernt.',
  'Zurückziehen',()=>deviceChange('withdraw',r,{},'Anfrage zurückgezogen.'));
actions.withdrawLoan = index => cancelRequest(requests[index]);

export async function friendsPage() {
  await loadProfile();
  view(heading('Freunde','Verbinde dich nur mit Menschen, die du persönlich kennst.',
    button('enterCode','Code einlösen','tag')+button('inviteFriend','Einladen','plus','primary'))+
    panel('Direkte Freunde',profile.friends.map(p=>row(avatar(p.name),p.name,'Direkt verbunden',
      button('manageFriend','Verwalten','settings-2','',idOf(p)))).join('') ||
      empty('Noch keine Verbindungen','Erstelle einen persönlichen Einladungscode oder löse einen erhaltenen Code ein.','users-round'),pill(profile.friends.length))+
    (profile.blocked.length ? panel('Blockiert',profile.blocked.map(p=>row(avatar(p.name),p.name,'',
      button('unblockFriend','Freigeben','','',idOf(p)))).join('')) : '') +
    note('Eine Freundschaft macht die Geräte sichtbar, die ihr in eurem jeweiligen Freundeskreis freigebt. Eine Freundschaft allein gibt keine Vorräte frei.','shield-check'));
}
actions.inviteFriend = async () => {
  const result = await rpc('invite');
  previewCode = result.code;
  sheet('Einladungscode',`<p>Gib diesen einmaligen Code nur persönlich oder über einen privaten Kanal weiter.</p>
    <div class="code">${esc(result.code)}</div>${button('copyInvite','Code kopieren','clipboard-list')}
    <small>Gültig bis ${esc(date(result.expires))} Uhr.</small><p id="copyStatus" role="status"></p>`);
};
actions.copyInvite = async () => {
  try {await navigator.clipboard.writeText(previewCode);$('#copyStatus').textContent='Code kopiert.';}
  catch {$('#copyStatus').textContent='Bitte markiere und kopiere den Code manuell.';}
};
actions.enterCode = () => sheet('Einladung prüfen',field('Einladungscode',
  input('code','','required maxlength="16" spellcheck="false" autocapitalize="characters" autocomplete="off"')) +
  note('Vor dem Verbinden siehst du, von wem die Einladung stammt.'), async ({code}) => {
    code = code.toUpperCase().replace(/^R27:I:/,'');
    const peer=await rpc('preview',{code});
    confirmAction('Freundschaft bestätigen?', 'Kennst du '+peer.name+' persönlich? Ihr seht anschließend gegenseitig eure freigegebenen Geräte.',
      'Verbinden',async()=>{await rpc('accept',{code});await saved('Freundschaft bestätigt.');});
  },'Einladung prüfen');
actions.manageFriend = uid => {
  const p = profile.friends.find(p=>idOf(p)===uid);
  sheet(p.name, note('Wenn ihr die Verbindung beendet, entfallen gemeinsame Freigaben. Auch die Mitgliedschaft in einem von euch geleiteten Team kann enden.')+
    button('removeFriend','Freundschaft beenden','','',uid)+button('blockFriend','Person blockieren','','destructive',uid));
};
for (const [command,action,label] of [['removeFriend','removeFriend','Freundschaft beenden'],['blockFriend','block','Blockieren'],['unblockFriend','unblock','Freigeben']]) {
  actions[command] = uid => {
    const unblock=action==='unblock';
    const p=(unblock?profile.blocked:profile.friends).find(p=>idOf(p)===uid);
    confirmAction(label+'?',unblock?'Eine neue Verbindung mit '+p.name+' wird möglich. Ihr seid anschließend noch nicht befreundet.':
      'Die Verbindung mit '+p.name+' endet. Prüfe vorher noch laufende Ausleihen und gemeinsame Teamaufgaben.',
      label,async()=>{await rpc(action,{uid});await saved('Freundesliste aktualisiert.');},!unblock);
  };
}
