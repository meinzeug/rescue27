import { $, session, actions, rpc, mutate, esc, button, tool, avatar, input, field,
  select, textarea, note, pill, row, tile, heading, panel, empty, date, view,
  linkRow, rememberView, sheet, confirmAction, saved, close, guard, ApiError } from './ui.js';

let team, invites, friends, timer, statusFilter='all';
const filters = {all:'Alle',open:'Offen',mine:'Meine',late:'Überfällig',done:'Erledigt'};
const late = t => t.status!=='Erledigt' && t.due && t.due<Date.now();
const matches = (t,key) => ({
  all:true,open:t.status!=='Erledigt',mine:t.uid===session.user.uid,late:late(t),done:t.status==='Erledigt',
})[key];
const roles = ['Koordination','Lage'];
const states = ['Offen','In Arbeit','Erledigt'];
const member = uid => team.members.find(person=>person.uid===uid);
const leader = () => team?.role === 'Leitung';
const canPlan = () => leader() || team?.role === 'Koordination';
const safety = 'Texte sind im Team sichtbar und auf dem Server lesbar. Keine Standorte, Zugangscodes oder vertraulichen Angaben eintragen.';
const scope = 'Private Zusammenarbeit ohne amtliche Befugnisse. Standorte werden hier nicht angezeigt.';
const memberOptions = list => Object.fromEntries(list.map(user=>[user.uid || user.id,user.name]));
export function clearTeam() {
  clearInterval(timer);
  team = invites = friends = null;
}
function reset() {
  clearTeam();
  close();
  if (session.page === 'team') view(empty('Teamansicht geschlossen','Lade die Daten erneut, um deine Berechtigung zu prüfen.','shield-check',button('refresh','Neu laden','refresh-cw')));
}
async function loadTeam(review=false) {
  try {
    const data = await rpc('teamGet');
    if (data.uid !== session.user.uid) { actions.expired(); return; }
    const current = data.team;
    if (current && (!['Leitung',...roles].includes(current.role) ||
      !current.members.some(person=>person.uid===data.uid && person.role===current.role))) {
      throw new ApiError('Deine Teamrolle konnte nicht bestätigt werden.','permission-denied');
    }
    const changed = team?.id !== current?.id || team?.role !== current?.role;
    if (review && $('#sheet').open && !changed) return;
    if (changed) close();
    ({team,invites,friends} = data);
    render();
  } catch (error) {
    if (error.code !== 'outdated') reset();
    throw error;
  }
}
export async function teamPage(options) {
  if (options) statusFilter=Object.hasOwn(filters,options.status) ? options.status : 'all';
  clearTeam();
  await loadTeam();
  if (session.page === 'team') timer = setInterval(()=>{
    if (!document.hidden && !document.body.hasAttribute('aria-busy')) guard(()=>loadTeam(true));
  },45000);
}
document.addEventListener('visibilitychange',()=>{
  if (!document.hidden && session.page==='team' && !document.body.hasAttribute('aria-busy')) guard(()=>loadTeam(true));
});
async function update(action, fields, message) {
  const scoped = !['teamCreate','teamJoin'].includes(action);
  try {
    await mutate(action,{...(scoped ? {expectedTeam:team.id} : {}), ...fields});
  } catch (error) {
    if (['permission-denied','failed-precondition','not-found','network'].includes(error.code)) reset();
    throw error;
  }
  await saved(message);
}
function render() {
  const offers = invites.length ? panel('Einladungen',invites.map(inv=>row(avatar(inv.ownerName),inv.name,
    'Von '+inv.ownerName+' · '+inv.role+' · gültig bis '+date(inv.expires),
    (!team ? button('joinTeam','Annehmen','check','',inv.id) : '')+button('rejectTeam','Ablehnen','','link',inv.id))).join('')+
    (team?note('Du kannst nur einem Team angehören.'):'')) : '';
  if (!team) return view(heading('Lagezentrum',scope) + offers +
    panel('Dein privates Team',empty('Gemeinsam organisieren','Eine Leitung kann dich über eure Freundschaft einladen. Du kannst auch selbst ein Team gründen.','users-round',
      '<div class="actions">'+button('newTeam','Team gründen','plus','primary')+button('navigate','Freunde','users-round','','friends')+'</div>')) +
    panel('Rollen im Überblick',row(tile('shield-check'),'Leitung','Verwaltet die Mitglieder, verteilt Aufgaben und kann das Team auflösen.')+
      row(tile('list-checks'),'Koordination','Erstellt Aufgaben, benennt Zuständige und setzt Fristen.')+
      row(tile('notebook-pen'),'Lage','Aktualisiert den Stand eigener Aufgaben. Alle Mitglieder können im Journal berichten.')));
  const available = friends.filter(p=>!member(p.uid || p.id) && !team.pending.some(e=>e.uid===(p.uid || p.id)));
  const plan = canPlan();
  const people = team.members.map(p=>linkRow('teamPerson',p.uid,avatar(p.name),p.name+(p.uid===session.user.uid?' · Du':''),p.role+' · '+team.tasks.filter(t=>t.uid===p.uid && t.status!=='Erledigt').length+' offen','',
    leader() && p.uid!==session.user.uid ? tool('memberRole','Rolle von '+p.name+' bearbeiten','settings-2',p.uid) : '')).join('');
  const pending = leader() ? team.pending.map(p=>row(avatar(p.name),p.name,p.role+' · eingeladen',
    button('revokeOffer','Zurückziehen','','link',p.uid))).join('') : '';
  const toolbar = '<div class="view-filters" role="group" aria-label="Aufgaben filtern">'+
    Object.entries(filters).map(([id,label])=>`<button class="btn" type="button" aria-pressed="${id===statusFilter}" data-action="taskFilter" data-id="${id}">${label} · ${team.tasks.filter(t=>matches(t,id)).length}</button>`).join('')+'</div>';
  const tasks = states.map(status=>{
    const group = team.tasks.filter(t=>t.status===status && matches(t,statusFilter));
    if (!group.length) return '';
    return `<h3 class="group">${esc(status)} · ${group.length}</h3>` + group.map(t=>{
      const overdue = late(t);
      const link = plan || t.uid===session.user.uid ? tool('editTeamTask',plan?'Aufgabe bearbeiten':'Status ändern','pencil',t.id) : '';
      return linkRow('taskDetails',t.id,tile(status==='Erledigt'?'circle-check':status==='In Arbeit'?'clock':'circle-dashed',overdue?'orange':''),t.title,
        member(t.uid)?.name || 'Noch nicht zugewiesen',
        (t.due ? pill((overdue?'Überfällig · ':'Bis ')+date(t.due),overdue?'warn':'neutral') : '') +
        (t.note ? '<span class="row-caption">'+esc(t.note)+'</span>' : ''),link);
    }).join('');
  }).join('');
  const journal = team.notes.map((n,i)=>({n,i})).sort((a,b)=>b.n.at-a.n.at)
    .map(({n,i})=>linkRow('journalEntry',i,avatar(n.name),n.name,date(n.at),'<span class="row-caption">'+esc(n.text)+'</span>')).join('');
  const missing=team.tasks.length ? empty('Keine Treffer','In diesem Filter gibt es keine Aufgaben.','list-filter',button('taskFilter','Alle Aufgaben','rotate-ccw','','all')) :
    empty('Keine Aufgaben','Leitung und Koordination können Aufgaben verteilen.','clipboard-list');
  view(heading('Lagezentrum',scope) +
    `<div class="team-title"><div><span class="overline">Privates Team</span><h2>${esc(team.name)}</h2></div>${button('teamPerson','Deine Rolle · '+team.role,'chevron-right','',session.user.uid)}</div>
    <div class="columns"><div>${panel('Aufgaben',toolbar + (tasks || missing),
      plan ? button('newTeamTask','Aufgabe','plus','primary') : '')}
      ${panel('Schichtjournal',journal || empty('Noch keine Einträge','Halte bei der Übergabe fest, was erledigt ist und was offen bleibt.','notebook-pen'),
        button('teamNote','Eintrag','plus'))}
    </div><div>${panel('Mitglieder',people + pending +
      (leader() && !available.length ? note('Für weitere Einladungen brauchst du direkte Freunde, die noch nicht im Team oder eingeladen sind.')+button('navigate','Zum Freundeskreis','users-round','link','friends') : '') +
      '<div class="more">'+button('leaveTeam',leader()?'Team auflösen':'Team verlassen','','link destructive')+'</div>',
      leader() && available.length ? button('offerTeam','Einladen','plus') : pill(team.members.length))}
      ${offers}</div></div>`);
}
actions.taskFilter = status => {
  if (!Object.hasOwn(filters,status)) return;
  statusFilter=status;
  rememberView({status});
  render();
  $('.view-filters [aria-pressed=true]').focus({preventScroll:true});
};
actions.teamPerson = uid => {
  const who=member(uid);
  if (!who) return;
  const assigned=team.tasks.filter(t=>t.uid===uid);
  sheet(who.name, pill(who.role)+
    '<h3 class="group">Zugewiesene Aufgaben · '+assigned.length+'</h3>'+
    (assigned.map(t=>linkRow('taskDetails',t.id,tile('clipboard-list'),t.title,
      t.status+(t.due?' · '+date(t.due):''),late(t)?pill('Überfällig','warn'):'')).join('') || '<p>Keine Aufgaben zugewiesen.</p>')+
    (leader() && uid!==session.user.uid ? button('memberRole','Rolle verwalten','settings-2','',uid) : ''));
};
actions.taskDetails = id => {
  const t=team.tasks.find(task=>task.id===id);
  if (!t) return;
  const who=member(t.uid);
  sheet(t.title, pill(t.status)+(t.due ? ' '+pill((late(t)?'Überfällig · ':'Bis ')+date(t.due),late(t)?'warn':'neutral') : '')+
    (t.note ? '<p class="preserve">'+esc(t.note)+'</p>' : '')+
    (who ? linkRow('teamPerson',who.uid,avatar(who.name),who.name,who.role) : note('Noch nicht zugewiesen'))+
    (canPlan() || t.uid===session.user.uid ? button('editTeamTask',canPlan()?'Aufgabe bearbeiten':'Status ändern','pencil','primary',id) : ''));
};
actions.journalEntry = index => {
  const n=team.notes[index];
  if (!n) return;
  sheet('Schichtjournal',row(avatar(n.name),n.name,date(n.at))+'<p class="preserve">'+esc(n.text)+'</p>'+
    button('teamNote','Neuer Eintrag','plus'));
};
actions.newTeam = () => sheet('Privates Team gründen',field('Teamname',input('name','','maxlength="60" required pattern=".*\\S.*"'))+
  note('Du übernimmst die Leitung. Andere Mitglieder sehen deinen Anzeigenamen. Eine Einladung gilt 48 Stunden.'),
  data=>update('teamCreate',data,'Team gegründet.'),'Team gründen');
actions.joinTeam = id => {
  const invite=invites.find(i=>i.id===id);
  confirmAction('Team beitreten?', 'Du trittst „'+invite.name+'“ als '+invite.role+' bei. Alle Teammitglieder sehen deinen Anzeigenamen.',
    'Beitreten',()=>update('teamJoin',{id},'Einladung angenommen.'));
};
actions.rejectTeam = id => confirmAction('Einladung ablehnen?',invites.find(i=>i.id===id).name+' nicht beitreten?',
  'Ablehnen',()=>update('teamJoin',{id,decline:true},'Einladung abgelehnt.'));
actions.offerTeam = () => {
  const available=friends.filter(p=>!member(p.uid || p.id) && !team.pending.some(e=>e.uid===(p.uid || p.id)));
  sheet('Ins Team einladen', field('Direkte Freunde',select('uid',memberOptions(available)))+
    field('Rolle',select('role',roles,'Lage'))+
    note('Koordination darf Aufgaben für alle bearbeiten. Lage darf nur den Status eigener Aufgaben ändern. Beide Rollen können das Teamjournal lesen und ergänzen.'),
    data=>update('teamInvite',data,'Einladung ist 48 Stunden gültig.'),'Einladen');
};
actions.revokeOffer = uid => confirmAction('Einladung zurückziehen?',team.pending.find(p=>p.uid===uid).name+' kann der Einladung danach nicht mehr folgen.',
  'Zurückziehen',()=>update('teamMember',{uid,role:'remove'},'Einladung zurückgezogen.'));
actions.memberRole = uid => {
  const p=member(uid);
  sheet('Rolle verwalten',field(p.name,select('role',roles,p.role)) +
    note('Die Koordination verwaltet alle Aufgaben. Mit der Rolle Lage darf die Person den Status ihrer eigenen Aufgaben aktualisieren.')+
    button('dropMember','Aus dem Team entfernen','trash-2','link destructive',uid),
    ({role})=>update('teamMember',{uid,role},'Rolle gespeichert.'));
};
actions.dropMember = uid => confirmAction('Mitglied entfernen?',member(uid).name+' verliert den Teamzugang. Zugewiesene Aufgaben bleiben unbesetzt.',
  'Entfernen',()=>update('teamMember',{uid,role:'remove'},'Mitglied entfernt.'),true);
actions.leaveTeam = () => confirmAction(leader()?'Team endgültig auflösen?':'Team verlassen?',leader()?
  'Alle Mitglieder verlieren den Zugang. Aufgaben, Journal und Einladungen des Teams werden gelöscht. Dieser Schritt lässt sich nicht rückgängig machen.' :
  'Du verlierst den Zugang. Deine Aufgaben bleiben unbesetzt. Deine Journaleinträge bleiben ohne Profilverknüpfung erhalten.',
  leader()?'Team auflösen':'Team verlassen',()=>update('teamLeave',{},'Teamzugang beendet.'),true);
actions.teamNote = () => sheet('Schichtübergabe',field('Eintrag ins Teamjournal',textarea('text','',1000,true))+note(safety),
  data=>update('teamNote',data,'Eintrag geteilt.'),'Im Team teilen');
const local = ms => ms ? new Date(ms-new Date(ms).getTimezoneOffset()*60000).toISOString().slice(0,16) : '';
actions.newTeamTask = () => editTask();
actions.editTeamTask = id => {
  const task=team.tasks.find(t=>t.id===id);
  if (task && (canPlan() || task.uid===session.user.uid)) editTask(task);
};
function editTask(task) {
  const status=field('Status',select('status',states,task?.status));
  const ref = task ? {id:task.id,version:task.version} : {};
  if (!canPlan()) {
    if (task?.uid!==session.user.uid) return;
    return sheet(task.title,status,({status})=>update('teamTask',{...ref,status},'Status gespeichert.'));
  }
  sheet(task?'Aufgabe bearbeiten':'Aufgabe erstellen',
    field('Aufgabe',input('title',task?.title,'maxlength="100" required pattern=".*\\S.*"'))+
    field('Zuständig',select('uid',{'':'Noch nicht zugewiesen',...memberOptions(team.members)},task?.uid || '')) +
    status + field('Frist in Ortszeit (optional)',input('due',local(task?.due),'type="datetime-local" min="1970-01-02T00:00" max="9999-12-30T23:59"'))+
    field('Notiz (optional)',textarea('note',task?.note,500))+note(safety)+
    (task ? button('deleteTeamTask','Aufgabe löschen','trash-2','link destructive',task.id) : ''),
    data=>update('teamTask',{...ref,...data,due:data.due?new Date(data.due).getTime():0},'Aufgabe gespeichert.'));
}
actions.deleteTeamTask = id => {
  const task=team.tasks.find(t=>t.id===id);
  confirmAction('Aufgabe löschen?','„'+task.title+'“ für das ganze Team löschen?','Löschen',
    ()=>update('teamTask',{id,status:'Entfernt',version:task.version},'Aufgabe gelöscht.'),true);
};
