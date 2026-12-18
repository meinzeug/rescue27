import { $, session, actions, rpc, mutate, esc, icon, button, avatar, input, field,
  select, textarea, note, pill, linkRow, rememberView, tile, heading, panel, empty, date, view,
  sheet, confirmAction, saved, ApiError } from './ui.js';

export const levels = {0:'Nur ich',1:'Direkte Freunde',2:'Bis zum 2. Kontaktgrad',3:'Bis zum 3. Kontaktgrad',4:'Bis zum 4. Kontaktgrad'};
let profile, query, mine, cursor, results, incomplete, selected, requests, previewCode;
let ownerId, loanFilter, loanFriend, loanDevice;
export function clearLending() {
  ownerId = loanFriend = loanDevice = '';
  loanFilter = 'all';
  profile = cursor = selected = previewCode = null;
  results = []; requests = []; incomplete = false;
  query = ''; mine = false;
}
const own = d => d.ownerId === session.user.uid;
const detail = id => results.find(d=>d.id===id);
const idOf = who => who.uid || who.id;
const ref = d => ({id:d.id,version:d.version});
const warnPage = () => incomplete ? note('Die Ergebnisse sind begrenzt. Suche gezielt nach einem Namen oder schränke den Freundeskreis in deinem Konto ein.','circle-alert') : '';
function filters(action, label, options, current) {
  return `<div class="view-filters" role="group" aria-label="${esc(label)}">${options.map(([id,text])=>
    `<button type="button" class="btn" aria-pressed="${id===current}" data-action="${action}" data-id="${esc(id)}">${esc(text)}</button>`).join('')}</div>`;
}
const friend = id => profile.friends.find(p=>idOf(p)===id);
const friendLink = (id,label) => friend(id) ? button('manageFriend',label || 'Kontakt ansehen','users-round','',id) : '';
const openFriends = () => button('navigate','Freunde öffnen','users-round','','friends');
const openDevices = (mine=false) => button('openCatalog',mine?'Meine Geräte':'Geräte suchen','package','',mine?'mine':'all');
actions.openCatalog = scope => actions.navigate('devices',{scope});
const deviceList = items => items.map(d=>linkRow('detail',d.id,tile('package',own(d)?'':'orange'),d.name,
  [d.category,own(d) ? (d.borrowerName ? 'Verliehen an '+d.borrowerName : 'Mein Gerät') : 'Von '+d.ownerName,
    d.number ? 'Nr. '+d.number : ''].filter(Boolean).join(' · '),status(d))).join('');
function status(d) {
  if (d.conflict?.length) return pill('Übergabe prüfen','warn');
  if (d.reported) return pill('Rückgabe gemeldet','warn');
  if (d.loaned) return pill(d.borrowerId===session.user.uid?'Von mir ausgeliehen':'Verliehen','neutral');
  return d.requested ? pill('Angefragt','warn') : pill('Verfügbar');
}
async function loadProfile() {
  profile = await rpc('profile');
  if (profile.id !== session.user.uid) { actions.expired(); throw new ApiError('','outdated'); }
}
export async function devicePage(options) {
  if (options !== undefined) {
    query='';
    mine=options.scope==='mine';
    ownerId=mine ? '' : options.ownerId || '';
  }
  await loadProfile();
  await search();
}
async function search(more=false) {
  const owner=ownerId && friend(ownerId);
  let page, next=more ? cursor : null, attempts=0;
  const items=[];
  if (!ownerId || owner) {
    // The catalog is paginated across the permitted network. A contact may first appear in a later page.
    do {
      page=await rpc('search',{query,mine,...(next ? {cursor:next} : {})});
      items.push(...page.items.filter(d=>!ownerId || d.ownerId===ownerId));
      next=page.cursor;
    } while (ownerId && !items.length && next && ++attempts<4);
  }
  results = more ? [...new Map([...results,...items].map(d=>[d.id,d])).values()] : items;
  cursor = next;
  incomplete = page?.incomplete;
  const scope=mine?'mine':ownerId?'friend':'all';
  const ranges=[['all','Mein Netzwerk'],['mine','Meine Geräte']];
  if (ownerId) ranges.push(['friend',owner?.name || 'Kontakt']);
  const noItems = query ? empty('Keine Treffer','Suche in diesem Bereich mit einem anderen Begriff.','search',button('clearDeviceSearch','Suche löschen','x')) :
    mine ? empty('Noch keine eigenen Geräte','Erfasse ein Gerät und bestimme selbst, wer es sehen darf.','package-open',button('newDevice','Gerät anlegen','plus')) :
    ownerId ? empty(owner?'Keine sichtbaren Geräte':'Verbindung beendet',owner?'Im aktuellen Suchkreis sind keine Geräte dieses Kontakts sichtbar.':'Du kannst deine Verbindungen unter „Freunde“ prüfen.','users-round',openFriends()) :
    empty('Keine Geräte gefunden','Hier erscheinen eigene Geräte und die Freigaben aus deinem Freundeskreis.','package-open',openFriends());
  view(heading('Geräte','Finde verfügbare Geräte oder biete eigene zum Verleih an.',
    button('navigate','Ausleihen','refresh-cw','','loans')+button('newDevice','Gerät anlegen','plus','primary')) +
    filters('deviceScope','Suchbereich',ranges,scope)+
    `<form class="filters" data-form="deviceSearch">
      <label class="search">${icon('search')}${input('query',query,'type="search" aria-label="Geräte suchen" placeholder="Geräte suchen" maxlength="120"')}</label>
      <button type="submit" class="btn primary">Suchen</button></form>` +
    panel(mine?'Meine Geräte':owner?'Geräte von '+owner.name:ownerId?'Kontakt':'In meinem Netzwerk',deviceList(results) +
      (cursor ? '<div class="more">'+button('moreDevices','Weitere Geräte laden','chevron-down')+'</div>' :
        !results.length ? noItems : '') +
      warnPage(),owner ? friendLink(ownerId,'Kontakt') : mine ? pill('Eigener Bestand','neutral') :
        button('profile',levels[profile.depth],'settings-2')));
}
actions.deviceScope = scope => {
  if (scope==='friend') return;
  ownerId=''; mine=scope==='mine';
  rememberView({scope});
  return search();
};
actions.deviceSearch = data => { query=data.query.trim(); return search(); };
actions.clearDeviceSearch = () => { query=''; return search(); };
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
      if (!d) {query='';mine=true;ownerId='';rememberView({scope:'mine'});}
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
actions.detail = id => openDevice(id);
async function openDevice(id,requestIndex) {
  const d = session.page === 'loans' && detail(id) ? detail(id) : await rpc('detail',{id});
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
  if (requestIndex!==undefined) {
    links.push(button(own(requests[requestIndex])?'reviewLoan':'outgoingLoan','Zurück zur Anfrage','clipboard-list','',requestIndex));
  } else if (session.page!=='loans') {
    if (d.loaned && (owner || d.borrowerId===session.user.uid)) links.push(button('deviceLoans','Aktive Ausleihe','refresh-cw','','active'));
    else if (!d.loaned && owner) links.push(button('deviceLoans','Anfragen zum Gerät','clipboard-list','','incoming'));
    else if (d.requested) links.push(button('deviceLoans','Gesendete Anfrage','clipboard-list','','outgoing'));
  }
  if (!d.restricted) {
    const peer=owner ? d.borrowerId : d.ownerId;
    if (peer && friend(peer)) {
      links.push(friendLink(peer));
      if (peer!==ownerId) links.push(button('friendDevices','Geräte des Kontakts','package','',peer));
    }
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
}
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
  if (!list?.length) return sheet('Direkt verleihen',note('Verbinde dich zuerst unter „Freunde“ mit der Person, der du das Gerät übergeben hast.')+openFriends());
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

const validFilters=['active','incoming','outgoing'];
export async function loansPage(options) {
  if (options !== undefined) {
    loanFilter=validFilters.includes(options.filter) ? options.filter : 'all';
    loanFriend=options.ownerId || '';
    loanDevice=options.deviceId || '';
  }
  const [,data] = await Promise.all([loadProfile(),rpc('loans')]);
  results=data.items; requests=data.requests; incomplete=data.incomplete;
  showLoans();
}
function showLoans() {
  const who=loanFriend && friend(loanFriend);
  const included = (id,peer) => (!loanDevice || id===loanDevice) && (!loanFriend || (who && loanFriend===peer));
  const active = results.filter(d=>included(d.id,own(d)?d.borrowerId:d.ownerId));
  // Retain original positions, including when multiple people request the same device.
  const relevant = requests.map((r,index)=>({r,index})).filter(({r})=>included(r.deviceId,own(r)?r.uid:r.ownerId));
  const incoming = relevant.filter(({r})=>own(r));
  const outgoing = relevant.filter(({r})=>!own(r));
  const scoped=loanFriend || loanDevice;
  const label = loanFriend ? (who ? 'Mit '+who.name : 'Verbindung beendet') :
    loanDevice ? 'Gerät · '+(active[0]?.name || relevant[0]?.r.deviceName || 'Auswahl') : '';
  const choices=[['all','Alle'],['incoming',`Erhalten (${incoming.length})`],
    ['outgoing',`Gesendet (${outgoing.length})`],['active',`Aktiv (${active.length})`]];
  const shown=loanFilter==='incoming'?incoming:loanFilter==='outgoing'?outgoing:relevant;
  const requestTitle=loanFilter==='incoming'?'Erhaltene Anfragen':loanFilter==='outgoing'?'Gesendete Anfragen':'Offene Anfragen';
  const reset = button('navigate','Alle Ausleihen','x','','loans');
  view(heading('Ausleihen','Von der ersten Anfrage bis zur bestätigten Rückgabe.',openDevices())+
    (scoped ? `<div class="view-filters"><strong>${esc(label)}</strong>${reset}</div>` : '')+
    filters('loanFilter','Ausleihen filtern',choices,loanFilter)+
    (loanFilter==='active'?'':panel(requestTitle,shown.map(({r,index})=>linkRow(own(r)?'reviewLoan':'outgoingLoan',index,
      avatar(own(r)?r.name:r.ownerName),r.deviceName,own(r)?r.name+' möchte ausleihen':'An '+r.ownerName,
      (r.message ? '<span class="row-caption preserve">'+esc(r.message)+'</span>' : '')+
      pill(own(r)?'Anfrage prüfen':'Antwort ausstehend',own(r)?'warn':'neutral'))).join('') ||
      empty('Keine offenen Anfragen',loanFilter==='incoming'?'Hier erscheinen Anfragen für deine freigegebenen Geräte.':
        'Du kannst ein verfügbares Gerät direkt im Katalog anfragen.','circle-check',openDevices(loanFilter==='incoming')),pill(shown.length)))+
    (['active','all'].includes(loanFilter)?panel('Laufende Ausleihen',deviceList(active) ||
      empty('Keine laufenden Ausleihen','Nach der Bestätigung kannst du hier die Rückgabe verwalten.','package-open',
        who ? button('friendDevices','Freigegebene Geräte','package','',loanFriend) : openDevices(true)),pill(active.length)):'')+
    (incomplete ? note('Es werden nur die ersten 100 Geräte mit Anfragen oder Ausleihen berücksichtigt.','circle-alert'):''));
}
actions.loanFilter = filter => {
  loanFilter=validFilters.includes(filter)?filter:'all';
  rememberView({filter:loanFilter});
  showLoans();
  $('#view [aria-pressed=true]')?.focus({preventScroll:true});
};
actions.deviceLoans = filter => actions.navigate('loans',{filter,deviceId:selected.id});
actions.requestDevice = index => openDevice(requests[index].deviceId,index);
function requestLinks(r,index) {
  return `<div class="actions">${button('requestDevice','Gerät ansehen','package','',index)}${friendLink(own(r)?r.uid:r.ownerId)}</div>`;
}
actions.outgoingLoan = index => {
  const r=requests[index];
  sheet('Gesendete Anfrage',`<p>Du hast „${esc(r.deviceName)}“ bei ${esc(r.ownerName)} angefragt.</p>
    ${r.message ? '<p class="box preserve">'+esc(r.message)+'</p>' : ''}
    ${requestLinks(r,index)}
    ${note('Die Antwort steht noch aus. Nach der Zusage findest du das Gerät unter „Aktiv“.')}
    ${button('withdrawLoan','Anfrage zurückziehen','x','link destructive',index)}`);
};
actions.reviewLoan = index => {
  const r = requests[index];
  sheet('Anfrage prüfen',`<p>${esc(r.name)} möchte „${esc(r.deviceName)}“ ausleihen.</p>
    ${r.message ? '<p class="box preserve">'+esc(r.message)+'</p>' : ''}
    ${requestLinks(r,index)}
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
    button('enterCode','Code einlösen','tag')+button('inviteFriend','Freund einladen','plus','primary'))+
    panel('Direkte Freunde',profile.friends.map(p=>linkRow('manageFriend',idOf(p),avatar(p.name),p.name,
      'Geräte, Ausleihen und Verbindung', '',button('friendDevices','Geräte','package','',idOf(p)))).join('') ||
      empty('Noch keine Verbindungen','Erstelle einen persönlichen Einladungscode oder löse einen erhaltenen Code ein.','users-round',
        button('enterCode','Code einlösen','tag')),pill(profile.friends.length))+
    (profile.blocked.length ? panel('Blockiert',profile.blocked.map(p=>linkRow('blockedFriend',idOf(p),avatar(p.name),p.name,
      'Blockierung verwalten')).join('')) : '') +
    note('Eine Freundschaft macht die Geräte sichtbar, die ihr in eurem jeweiligen Freundeskreis freigebt. Eine Freundschaft allein gibt keine Vorräte frei.','shield-check')+
    `<div class="actions">${openDevices(true)}${button('navigate','Ausleihen','refresh-cw','','loans')}</div>`);
}
const friendInviteMessage = code =>
  'Mein RESCUE27-Freundescode ist '+code+'. Öffne Freunde und gib den Code ein.';
const inviteHomepage = 'https://rescue.dorfspy.de/';

actions.friendDevices = uid => actions.navigate('devices',{scope:'all',ownerId:uid});
actions.friendLoans = uid => actions.navigate('loans',{ownerId:uid});
actions.blockedFriend = uid => {
  const p=profile.blocked.find(p=>idOf(p)===uid);
  sheet(p.name,note('Wenn du die Blockierung aufhebst, könnt ihr euch erneut persönlich verbinden.')+
    button('unblockFriend','Blockierung aufheben','users-round','',uid));
};
actions.inviteFriend = async () => {
  const result = await rpc('invite');
  previewCode = result.code;
  const text = friendInviteMessage(result.code);
  const message = text+'\n\n'+inviteHomepage;
  const mailto = 'mailto:?subject='+encodeURIComponent('Einladung zu RESCUE27')+'&body='+encodeURIComponent(message);
  const whatsapp = 'https://wa.me/?text='+encodeURIComponent(message);
  const telegram = 'https://t.me/share/url?url='+encodeURIComponent(inviteHomepage)+'&text='+encodeURIComponent(text);
  sheet('Einladungscode',`<p>Gib diesen einmaligen Code nur persönlich oder über einen privaten Kanal weiter.</p>
    <div class="code">${esc(result.code)}</div>
    <div class="actions">
      <a class="btn" href="${esc(mailto)}">E-Mail</a>
      <a class="btn" href="${esc(whatsapp)}" target="_blank" rel="noopener noreferrer">WhatsApp</a>
      <a class="btn" href="${esc(telegram)}" target="_blank" rel="noopener noreferrer">Telegram</a>
      ${typeof navigator.share==='function' ? button('shareInvite','Weitere Apps','') : ''}
      ${button('copyInvite','Code kopieren','clipboard-list')}
    </div>
    <p>Wähle die Person im jeweiligen Dienst und sende die Einladung selbst.</p>
    <small>Gültig bis ${esc(date(result.expires))} Uhr.</small><p id="copyStatus" role="status"></p>`);
};
actions.shareInvite = async () => {
  if (!previewCode || typeof navigator.share!=='function') return;
  try {await navigator.share({title:'Einladung zu RESCUE27',text:friendInviteMessage(previewCode),url:inviteHomepage});}
  catch(error) {
    const status=$('#copyStatus');
    if (error?.name!=='AbortError' && status) status.textContent='Teilen nicht möglich. Du kannst den Code kopieren.';
  }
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
  sheet(p.name, '<div class="actions">'+button('friendDevices','Freigegebene Geräte','package','primary',uid)+
    button('friendLoans','Gemeinsame Ausleihen','refresh-cw','',uid)+'</div>'+note('Wenn ihr die Verbindung beendet, entfallen gemeinsame Freigaben. Auch die Mitgliedschaft in einem von euch geleiteten Team kann enden.')+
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
