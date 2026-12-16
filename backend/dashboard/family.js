import { $, session, actions, rpc, esc, icon, button, tool, avatar, input, field,
  select, note, pill, row, tile, heading, panel, empty, date, fmt, view, sheet,
  confirmAction, close, toast, guard, rememberView, ApiError } from './ui.js';
import {categories, days, canSee, reported, amount, localHousehold, planFor,
  customKey, customTotals, eligibleCustom} from './family-model.js';

const M = window.Model;
const products = window.SUPPLIES.products.filter(p=>categories.includes(p.category));
const icons = {Wasser:'droplet', Essen:'utensils', Ausrüstung:'backpack', Hygiene:'hand-heart'};
const modes = {bring:'Kommt mit Vorrat',empty:'Kommt ohne Vorrat',away:'Nicht dabei'};
const peopleText = n=>fmt(n)+(n===1?' Person':' Personen');
const times = t=>t ? date(t)+' Uhr' : 'Noch kein gespeicherter Stand';
const count = (n,unit)=>Number(n).toLocaleString('de-DE',{maximumFractionDigits:3})+' '+unit;
const targetOptions = Object.fromEntries(days.map(n=>[n,n+' Tage']));
const textInput = (key,value='',length=40)=>input(key,value,'required maxlength="'+length+'" autocomplete="off" pattern=".*\\S.*"');
const nameField = value=>field('Name deines Haushalts im Verbund',textInput('label',value));
const byId = id=>members.find(m=>m.id===id);
const own = ()=>byId(group.me);
const isOwner = ()=>group?.owner===true;
const stored = ()=>(pantry.state?.stock || []).filter(r=>eligibleCustom(r,M));
const fresh = summary=>summary?.updatedAt && Date.now()-summary.updatedAt>7*86400000;
const unshared = (m,category)=>canSee(m,category)?'Noch kein Stand':'Nicht geteilt';
const choices = new Map();
let groups=[], group=null, members=[], pantry=null, activeId, lastRead, timer, section='overview', plan, custom;

export function clearFamily() {
  clearInterval(timer);
  choices.clear();
  groups=[]; members=[]; group=pantry=plan=custom=activeId=null;
  section='overview';
}
function failClosed() {
  clearFamily();
  close();
  if (session.page==='family') view(empty('Verbund nicht verfügbar',
    'Bitte prüfe die Verbindung und lade die Freigaben neu.','shield-check',button('refresh','Erneut laden','refresh-cw')));
}
function use(groupsPacket, privatePantry, selectId = activeId) {
  if (!Array.isArray(groupsPacket.groups) || groupsPacket.groups.some(g=>
    !g.me || !Array.isArray(g.members) || !g.members.some(m=>m.id===g.me))) {
    throw new ApiError('Die Mitgliedschaft konnte nicht geprüft werden.','permission-denied');
  }
  groups=groupsPacket.groups;
  pantry=privatePantry;
  lastRead=Date.now();
  group=groups.find(g=>g.id===selectId) || groups[0] || null;
  if (activeId!==group?.id) { choices.clear(); section='overview'; }
  activeId=group?.id;
  if (group) {
    const mine=localHousehold(group.members.find(m=>m.id===group.me),pantry,M);
    if (mine.summary) mine.summary.custom=stored().map(({name,unit,qty})=>({name,unit,qty}));
    members=[mine,...group.members.filter(m=>m.id!==group.me)];
    if (!choices.has(group.id)) choices.set(group.id,{days:mine.summary?.days || 14,rows:new Map(),goals:new Map()});
    const config=current();
    for (const key of config.rows.keys()) if (!byId(key)) config.rows.delete(key);
    for (const m of members) if (!config.rows.has(m.id)) config.rows.set(m.id,{mode:m.mine?'bring':'away'});
    calculate();
  } else {
    members=[]; plan=custom=null;
  }
}
function current() {return choices.get(group.id);}
function calculate() {
  const c=current();
  plan=planFor(members,c.rows,c.days,products);
  custom=customTotals(members,plan.bringing,c.goals);
}
async function load(review=false,options={}) {
  try {
    const [remote, privatePantry] = await Promise.all([rpc('familyGet'),rpc('pantryGet')]);
    if (review && JSON.stringify(groups)===JSON.stringify(remote.groups) && pantry?.version===privatePantry.version) {
      lastRead=Date.now();
      if ($('#familyTime')) $('#familyTime').textContent=times(lastRead);
      return;
    }
    const previous=activeId;
    if (review && $('#sheet').open) close();
    use(remote,privatePantry,options.group || activeId);
    if (['overview','kit','custom','cart'].includes(options.section)) section=options.section;
    render();
    if (review) toast(previous!==activeId?'Mitgliedschaft geändert.':'Aktuelle Familienfreigaben geladen.');
  } catch(e) {
    if (e.code!=='outdated') failClosed();
    throw e;
  }
}
export async function familyPage(options = {}) {
  clearInterval(timer);
  await load(false,options);
  timer=setInterval(()=>{
    if (session.page==='family' && !document.hidden && !document.body.hasAttribute('aria-busy')) guard(()=>load(true));
  },45000);
}
document.addEventListener('visibilitychange',()=>{
  if (!document.hidden && session.page==='family' && !document.body.hasAttribute('aria-busy')) guard(()=>load(true));
});
async function update(action,values={},message) {
  let result;
  try {
    result=await rpc(action,{...(['familyCreate','familyJoin'].includes(action)?{}:{id:group.id}),...values});
    close();
    use(result,pantry,result.id || activeId);
    render();
    if (message) toast(message);
    return result;
  } catch(e) {
    if (e.code==='network') {
      close();
      await load();
      throw new ApiError('Der Serverstand wurde neu geladen. Prüfe, ob deine Änderung übernommen wurde.');
    }
    if (['permission-denied','failed-precondition'].includes(e.code)) failClosed();
    throw e;
  }
}

function render() {
  const topLinks=groups.length<8 ? button('familyCode','Beitreten','tag')+button('familyCreate','Verbund gründen','plus',groups.length?'':'primary') : '';
  const intro=heading('Familienverbund',group?'Wählt, was ihr teilt. Plant gemeinsam, was noch fehlt.':'Jeder Haushalt behält seinen eigenen Vorrat.',topLinks);
  if (!group) {
    view(intro+`<section class="family-intro"><div><span class="overline">Gemeinsam vorsorgen</span>
      <h2>Wer bringt was mit?</h2><p>Prüft, ob Wasser und Essen für alle reichen. Seht, wer noch eine Taschenlampe braucht und wer bereits Batterien eingeplant hat.</p></div>
      <div class="art"><img src="/pantry.webp" alt="" width="840" height="560"></div></section>`+
      panel('So startet ihr',button('familyStock','Meinen Vorrat prüfen','boxes','soft')+row(tile('house'),'Ein Haushalt pro Konto','Gebt jedem Haushalt im Verbund einen eigenen Namen. So zählt ihr niemanden doppelt.')+
        row(tile('shield-check'),'Einzeln freigeben','Beim Beitritt ist euer Bestand privat. Jeder entscheidet selbst, welche Kategorien und eigenen Artikel sichtbar werden.')+
        row(tile('users-round'),'Für verschiedene Treffen planen','Probiert aus, wer kommt und welcher Vorrat mitkommt. Die Auswahl bleibt in diesem Fenster.')));
    return;
  }
  const who=own();
  const consent=who.categories.length || who.customIds?.length;
  const tabs={overview:'Haushalte',kit:'Ausstattung',custom:'Eigene Artikel',cart:'Einkäufe'};
  const selectGroup = groups.length>1 ? `<label class="choose-group"><span>Verbund wechseln</span>${select('groupId',Object.fromEntries(groups.map(g=>[g.id,g.name])),group.id)}</label>` : '';
  view(intro+selectGroup+`
    <section class="family-banner"><div><span class="overline">${members.length===1?'Ein Haushalt':members.length+' Haushalte'}</span>
    <h2>${esc(group.name)}</h2><button class="stock-privacy" type="button" data-action="familyShare">${esc(who.label)} · ${consent?'Freigaben aktiv':'Vorräte privat'} ${icon('chevron-right',16)}</button></div>
    <div class="actions">${button('familyShare','Meine Freigabe','shield-check','family-accent')}
    ${isOwner()?button('familyInvite','Einladen','plus'):''}${tool('familyManage','Verbund verwalten','settings')}</div></section>
    <div class="family-meta"><span>Online geprüft am <time id="familyTime">${esc(times(lastRead))}</time></span>
       ${button('familyManage','Verbund verwalten','settings-2','link')}</div>
    <div id="familyStats"></div>
    <div class="tabs family-tabs">${Object.entries(tabs).map(([id,label])=>button('familyTab',label,'',section===id?'active':'',id)).join('')}</div>
    <div id="familyContent" tabindex="-1"></div>`);
  $('.family-tabs .active')?.setAttribute('aria-current','page');
  const picker=$('[name=groupId]');
  if (picker) picker.addEventListener('change',()=>guard(()=>{
    use({groups},pantry,picker.value); rememberView({section},true); render();
  }));
  drawPlan();
}
function drawPlan() {
  calculate();
  const c=current(), active=plan.present.map(m=>m.label).join(', ');
  const info=!plan.present.length?'Wähle mindestens einen Haushalt aus.':
    plan.unknown.length?'Personenzahl fehlt bei '+plan.unknown.map(m=>m.label).join(', ')+'. Ergänze sie in der Auswahl.':
    peopleText(plan.people)+' · '+plan.days+' Tage';
  const missing = plan.kit.filter(line=>line.gap>0);
  const known = plan.kit.filter(line=>line.gap!=null);
  const reached=known.length-missing.length;
  const noPlan=!plan.present.length || plan.unknown.length;
  const lines = noPlan ? note(info,'circle-alert')+button('familyScenario','Personenzahl prüfen','users-round','link') : `
    <div class="family-metrics">${meter(plan.water,'Trinkwasser','droplet','l','blue')}${meter(plan.food,'Essen','utensils','kcal','orange')}
      <button type="button" class="family-stat" data-action="familyTab" data-id="kit">
      <span class="inline">${tile('backpack')}<b>Ausstattung</b></span>
      <strong>${known.length?reached+' von '+plan.kit.length+' Zielen':'Unbekannt'}</strong>
      <progress aria-label="Erreichte Ausstattungsziele" value="${reached}" max="${plan.kit.length}"></progress>
      <span class="shortage">${missing.length?missing.length+' Lücken':known.length===plan.kit.length?'Ziele erreicht':'Angaben fehlen'} ${icon('chevron-right',16)}</span></button>
    </div>`;
  const withStatus=plan.bringing.map(m=>m.label);
  $('#familyStats').innerHTML=panel('Wer kommt zusammen?',`
    <div class="scenario-control">
      <div class="grow"><h3>${esc(noPlan?'Auswahl prüfen':info)}</h3><p>${esc(active||'Keine Haushalte ausgewählt')}</p></div>
      <div class="actions">${button('familyOnly','Nur wir','','',group.me)}${button('familyAll','Alle mit Vorrat')}${button('familyScenario','Auswahl ändern','sliders-horizontal','primary')}</div>
    </div>
    ${lines}
    ${!noPlan && plan.incomplete.length ? note('Für '+plan.incomplete.join(', ')+' fehlen Freigaben oder aktuelle Angaben. Die Rechnung nutzt die bekannten Mengen und zeigt, was noch zu klären ist.','circle-alert'):''}
    ${!noPlan && plan.bringing.some(m=>fresh(m.summary)) ? note('Einige Vorräte wurden seit mehr als sieben Tagen nicht gespeichert. Prüft diese Mengen vor dem Treffen.','clock'):''}
    <details class="family-help"><summary>Was zählt mit?</summary>
      <p>${withStatus.length?'Bestand von '+esc(withStatus.join(', '))+'.':'Niemand bringt Vorräte mit.'}
      Nur Haushalte mit Vorrat steuern ihren hier sichtbaren Bestand bei. Die Auswahl und persönliche Ziele bleiben bis zum Verlassen der Ansicht in diesem Fenster.</p>
      <p>Wir rechnen je Person und Tag mit 2 l Trinkwasser und 2.200 kcal direkt essbaren Lebensmitteln. Das sind Richtwerte für Erwachsene. Prüft euren persönlichen Bedarf. Die eigene Ansicht enthält auch private Bestände. Andere Haushalte sehen nur deine Freigaben.</p>
      <p>Geplante Einkäufe zählen erst nach dem Einlagern. In der Ausstattung zählen Katalogartikel für Ausrüstung und Hygiene. Private Leihgeräte und Medikamente gehören nicht zur Familienfreigabe.</p>
    </details>`,`<label class="family-days"><span>Vorratsziel</span>${select('days',targetOptions,c.days)}</label>`);
  $('#familyStats [name=days]').addEventListener('change',e=>{c.days=Number(e.target.value); drawPlan();});
  $('#familyContent').innerHTML=({overview:overview,kit:equipment,custom:personal,cart:purchases})[section]();
}
function meter(line,title,glyph,unit,tone) {
  const value = line.total==null?'Unbekannt':count(line.total,unit);
  const status = line.gap==null?'Keine Mengen geteilt':line.gap>0?
    (line.incomplete?'Zu klären · ':'Es fehlen ')+count(line.gap,unit):'Ziel erreicht';
  return `<button type="button" class="family-stat" data-action="familyBreakdown" data-id="${line.category}"><span class="inline">${tile(glyph,tone)}<b>${title}</b></span>
    <div><strong>${esc(value)}</strong> <small>von ${esc(count(line.target,unit))}</small></div>
    <progress aria-label="${title}" max="${line.target}" value="${Math.min(line.total || 0,line.target)}"></progress>
    <span class="shortage ${line.gap || line.total==null?'lacking':''}">${esc(status)} ${icon('chevron-right',16)}</span></button>`;
}
actions.familyTab = tab=>{
  if ($('#sheet').open) close();
  section=tab;rememberView({section});render();
  $('#familyContent').focus({preventScroll:true});
  $('.family-tabs').scrollIntoView({block:'start'});
};
actions.familyBreakdown = category=>{
  const water=category==='Wasser', line=water?plan.water:plan.food;
  const unit=water?'l':'kcal', per=water?2:2200;
  const rows=plan.present.map(m=>{
    const contributes=plan.bringing.includes(m);
    const value=!contributes?'Ohne Vorrat dabei':!reported(m,category)?unshared(m,category):count(water?m.summary.liters:m.summary.kcal,unit);
    return `<button type="button" class="pick stock-pick" data-action="familyHouse" data-id="${esc(m.id)}" data-category="${esc(category)}">
      ${avatar(m.label)}<span class="grow"><b>${esc(m.label)}${m.mine?' · Du':''}</b>
      <small>${esc(value)}${contributes && fresh(m.summary)?' · Stand prüfen':''}</small></span>${icon('chevron-right',17)}</button>`;
  }).join('');
  sheet(water?'Gemeinsames Trinkwasser':'Gemeinsamer Essensvorrat',
    `<div class="box"><h3>${esc(peopleText(plan.people))} × ${plan.days} Tage × ${count(per,unit)}</h3>
      <p>Ziel · ${esc(count(line.target,unit))} · ${line.total==null?'Bestand unbekannt':esc(count(line.total,unit))+' bekannt'}</p></div>
    <div>${rows}</div>
    ${line.incomplete?note('Die Summe enthält nur sichtbare Mengen. Klärt fehlende Angaben direkt mit den Haushalten.','shield-check'):''}
    ${line.gap>0?button('familyPurchase','Einkauf planen · '+count(line.gap,unit)+' offen','list-plus','primary',water?'water':'Essen'):''}
    <div class="actions">${button('familyScenario','Teilnahme ändern','users-round')}${button('familyTab','Zusagen prüfen','shopping-basket','link','cart')}</div>`);
};
actions.familyOnly = () => {
  for (const m of members) current().rows.set(m.id,{mode:m.mine?'bring':'away'});
  drawPlan();
};
actions.familyAll = () => {
  for (const m of members) current().rows.set(m.id,{mode:'bring'});
  drawPlan();
};
actions.familyScenario = () => {
  sheet('Wer kommt zusammen?',`<p>„Mit Vorrat“ zählt den gesamten sichtbaren Bestand des Haushalts. Wer ohne Vorrat kommt, erhöht nur den Bedarf.</p>`+
    members.map((m,i)=>{
      const choice=current().rows.get(m.id);
      return `<div class="house-choice"><h3>${esc(m.label)}${m.mine?' · Du':''}</h3>
        <div>${field('Teilnahme',select('mode'+i,modes,choice.mode))}
        ${field('Personen',input('people'+i,choice.people ?? m.summary?.people ?? '','type="number" min="1" max="12" required'))}</div></div>`;
    }).join('')+note('Diese Auswahl teilst du mit niemandem. Wenn nur ein Teil eines Haushalts kommt, klärt vorher, welche Vorräte wirklich mitkommen.'),
    data=>{
      if (members.every((_,i)=>data['mode'+i]==='away')) throw new ApiError('Wähle wenigstens einen teilnehmenden Haushalt aus.');
      members.forEach((m,i)=>{
        const mode=data['mode'+i], n=Number(data['people'+i]);
        current().rows.set(m.id,{mode,people:mode!=='away' && n!==m.summary?.people?n:null});
      });
      close();drawPlan();
    },'Auswahl übernehmen');
  members.forEach((m,i)=>{
    const choice=$('#sheet [name=mode'+i+']'), number=$('#sheet [name=people'+i+']');
    const sync=()=>{number.disabled=choice.value==='away';};
    choice.addEventListener('change',sync);sync();
  });
};

function personalPlan(m) {
  return planFor([m],new Map([[m.id,{mode:'bring'}]]),m.summary?.days || 14,products);
}
function fact(m,line,unit,interactive=true) {
  const unknown=line.total==null;
  const val=unknown?unshared(m,line.category):count(line.total,unit);
  const gap=unknown?'':line.gap==null?'Ziel unbekannt':line.gap?'Es fehlen '+count(line.gap,unit):'Ziel erreicht';
  const content=`<small>${esc(line.category)} ${interactive?icon('chevron-right',14):''}</small><b>${esc(val)}</b>
    ${gap?'<small class="'+(line.gap?'lacking':'')+'">'+esc(gap)+'</small>':''}`;
  if (!interactive) return '<div>'+content+'</div>';
  return `<button class="stock-figure" type="button" data-action="familyHouse" data-id="${esc(m.id)}" data-category="${line.category}">${content}</button>`;
}
function overview() {
  const households=members.map(m=>{
    const report=personalPlan(m), choice=current().rows.get(m.id);
    const sub=m.summary?peopleText(m.summary.people)+' · Ziel '+m.summary.days+' Tage':
      m.mine?'Vorrat noch nicht eingerichtet':m.categories.length?'Noch kein Stand':'Keine Vorräte geteilt';
    const details=choice.mode==='away'?modes.away:modes[choice.mode]+(choice.people?' · '+peopleText(choice.people):'');
    const visible=m.categories.join(', ')+(m.customIds?.length?' · '+m.customIds.length+' eigene Einträge':'');
    return `<article class="house-card">
      <div class="inline">${avatar(m.label)}<div class="grow"><h3>${esc(m.label)}${m.mine?' · Du':''}</h3><small>${esc(sub)}</small></div>
        ${tool('familyHouse','Bestand von '+m.label+' ansehen','chevron-right',m.id)}</div>
      <div class="house-facts">${fact(m,report.water,'l')}${fact(m,report.food,'kcal')}</div>
      <div class="house-foot"><button type="button" data-action="familyScenario" class="stock-inline">${pill(details,choice.mode==='away'?'neutral':choice.mode==='empty'?'warn':'')}${icon('pencil',14)}</button>
        ${m.summary?'<small>'+esc(times(m.summary.updatedAt))+(fresh(m.summary)?' · Bitte prüfen':'')+'</small>':''}</div>
      ${m.mine?button('familyShare','Sichtbar · '+(visible || 'Nur der Haushaltsname'),'shield-check','link stock-visibility'):''}
      <div class="actions">${button('familyHouse','Bestand ansehen','boxes','link',m.id)}
      ${m.mine?button('familyStock','Vorrat bearbeiten','pencil','link'):''}</div></article>`;
  }).join('');
  return `<section class="family-section"><div class="section-head"><h2>Jeder Haushalt für sich</h2>
    ${button('familyScenario','Teilnahme ändern','users-round','link')}</div>
    <p>Hier gilt das persönliche Vorratsziel, auch für Haushalte, die nicht mitkommen.</p>
    <div class="house-grid">${households}</div></section>` +
    (members.length===1 && isOwner() ? note('Lade einen weiteren Haushalt ein. Erst wenn er etwas freigibt, siehst du seinen Vorrat.','users-round'):'');
}
function productLine(m,p) {
  const qty=amount(m,p);
  const bought=amount(m,p,'pending');
  if (!qty && !bought) return '';
  return row(tile(icons[p.category]),p.name,[p.pack,bought?fmt(bought)+' geplant':''].filter(Boolean).join(' · '),
    button('familyProduct',count(qty,p.unit),'chevron-right','link',p.id));
}
actions.familyProduct = id=>{
  const p=M.products[id];
  const parts=members.map(m=>{
    const qty=amount(m,p), pending=amount(m,p,'pending');
    const text=qty==null?unshared(m,p.category):count(qty,p.unit)+(pending?' · '+count(pending,p.unit)+' geplant':'');
    return `<button type="button" class="stock-pick pick" data-action="familyHouse" data-id="${esc(m.id)}" data-category="${esc(p.category)}">
      ${avatar(m.label)}<span class="grow"><b>${esc(m.label)}</b><small>${esc(text)} · ${esc(modes[current().rows.get(m.id).mode])}</small></span>${icon('chevron-right',17)}</button>`;
  }).join('');
  sheet(p.name,`<small>${esc(p.pack)}</small><div>${parts}</div>${p.hint?note(p.hint):''}
    ${button('familyPurchase','Auf meine Einkaufsliste','list-plus','primary',p.id)}
    ${button('familyStock','Eigenen Bestand ansehen','boxes','link',p.category)}`);
};
actions.familyHouse = (id,control)=>{
  const focus=control?.dataset.category;
  const m=byId(id), stats=personalPlan(m);
  const sections=categories.map(category=>{
    if (!reported(m,category)) return `<p>${esc(category)} · ${esc(unshared(m,category))}</p>`;
    const list=products.filter(p=>p.category===category).map(p=>productLine(m,p)).join('');
    const gaps=stats.kit.filter(line=>line.category===category && line.gap>0).map(line=>fmt(line.gap)+' × '+line.p.name);
    return `<details class="family-help" ${focus===category?'open':''}><summary>${esc(category)} · ${list?'Bestand und Zusagen':'Keine Katalogartikel'}</summary>${list||'<p>Keine Katalogartikel eingetragen.</p>'}
      ${gaps.length ? note('Es fehlen '+gaps.join(', ')) : ''}</details>`;
  }).join('');
  sheet(m.label+(m.mine?' · Du':''),`
    ${m.summary?`<p>${esc(peopleText(m.summary.people))} · Ziel ${m.summary.days} Tage<br>Zuletzt gespeichert am ${esc(times(m.summary.updatedAt))}</p>`:''}
    <div class="house-facts">${fact(m,stats.water,'l',false)}${fact(m,stats.food,'kcal',false)}</div>
    ${sections}
    ${m.summary?.custom?.length?'<div><h3>Eigene Artikel</h3>'+m.summary.custom.map(item=>row(tile('package'),item.name,'','<b>'+esc(count(item.qty,item.unit))+'</b>')).join('')+'</div>':''}
    ${note('Geplante Mengen sind Einkaufszusagen. Sie können sich noch ändern und zählen nicht als Bestand.')}
    ${m.mine?button('familyStock','Eigenen Vorrat öffnen','boxes','soft',focus||'')+button('familyShare','Freigabe ändern','shield-check'):''}
    ${button('familyTab','Einkaufszusagen ansehen','shopping-basket','link','cart')}
    ${isOwner() && !m.mine?button('familyRemove','Haushalt entfernen','','link destructive',m.id):''}`);
};
function equipment() {
  const details=plan.kit.map(line=>{
    const {p}=line;
    const sources=plan.bringing.filter(m=>amount(m,p)>0).map(m=>button('familyHouse',m.label+' × '+fmt(amount(m,p)),'','link',m.id));
    const desc=line.total==null?'Keine Mengen bekannt':line.target==null?count(line.total,p.unit)+' bekannt':
      fmt(line.total)+' von '+count(line.target,p.unit);
    const gap=line.gap>0?pill((line.incomplete?'Zu klären · ':'Fehlen · ')+fmt(line.gap),'warn'):line.gap===0?pill('Erreicht'):'';
    return row(tile(icons[p.category]),p.name,'',gap+(line.gap>0?tool('familyPurchase','Einkauf planen · '+p.name,'list-plus',p.id):''),
      button('familyProduct',desc,'chevron-right','link',p.id)+(sources.length?'<div class="stock-sources">'+sources.join('')+'</div>':''));
  }).join('');
  return panel('Ausrüstung und Hygiene',`<p>Was die ausgewählten Haushalte mit Vorrat beisteuern können. Prüft Batterietypen und Geräte vor Ort.</p>`+details,
    button('familyPurchase','Einkauf planen','plus'));
}
function personal() {
  const items = custom.map((item,i)=>{
    const goal=item.goal?count(item.total,item.unit)+' von '+count(item.goal,item.unit):count(item.total,item.unit)+' dabei';
    const sources=item.sources.map(s=>button('familyHouse',s.member.label+' · '+count(s.qty,item.unit)+(s.included?'':' (nicht dabei)'),'chevron-right','link',s.member.id)).join('');
    const gap=item.gap>0?pill('Fehlen · '+count(item.gap,item.unit),'warn'):item.gap===0?pill('Erreicht'):'';
    return row(tile('package'),item.name,'',gap+tool('familyTarget','Ziel ändern · '+item.name,'goal',i)+
      tool('familyCustomPurchase','Auf meine Einkaufsliste · '+item.name,'list-plus',i),
      button('familyTarget',goal,'goal','link',i)+(sources?'<div class="stock-sources">'+sources+'</div>':''));
  }).join('');
  return panel('Eigene Artikel',`<p>Mengen mit gleichem Namen und gleicher Einheit werden addiert. Das Ziel gilt für eure aktuelle Gruppe und bleibt in dieser Ansicht.</p>`+
    (items||empty('Noch keine eigenen Artikel','Lege einen Vorrat an oder plane zunächst ein persönliches Ziel.','package-open'))+
    note('Private Artikel siehst nur du. Wähle zum Teilen jeden Eintrag unter „Meine Freigabe“ einzeln aus. Freie Einkaufszeilen bleiben privat.','shield-check'),
    '<div class="actions">'+button('familyNewCustom','Artikel anlegen','plus')+button('familyTarget','Ziel setzen','goal','primary')+'</div>');
}
actions.familyTarget = index=>{
  const selected=index!==''?custom[+index]:null;
  sheet('Persönliches Mengenziel',`
    ${field('Artikel',textInput('name',selected?.name,80))}${field('Einheit',textInput('unit',selected?.unit,40))}
    ${field('Gesamtmenge für die Gruppe',input('qty',selected?.goal,'type="number" min="0.001" step="0.001" max="999999" required'))}
    ${note('Leerzeichen und Großschreibung werden beim Vergleichen vereinheitlicht. Unterschiedliche Einheiten rechnen wir nicht um.')}
    ${selected?.goal?button('familyDropTarget','Ziel entfernen','','link destructive',index):''}`,data=>{
      if (selected?.goal) current().goals.delete(selected.key);
      current().goals.set(customKey(data.name,data.unit),{name:data.name,unit:data.unit,qty:+data.qty});
      close();drawPlan();
    },'Ziel übernehmen');
};
actions.familyDropTarget = i=>{current().goals.delete(custom[i].key);close();drawPlan();};
actions.familyStock = async(filter='')=>{
  close();
  await actions.navigate('pantry',{tab:'stock',filter});
};
actions.familyNewCustom = async()=>{
  await actions.familyStock();
  if ($('#tab')) actions.stockCustom();
};
actions.familyCart = async()=>{
  close();
  await actions.navigate('pantry',{tab:'cart'});
};
function purchases() {
  const rows=members.map(m=>{
    const entries=plan.promises.filter(order=>order.member===m);
    const states=entries.map(({p,qty})=>button('familyProduct',p.name+' × '+fmt(qty),'chevron-right','link',p.id)).join('');
    const noInfo=!m.mine && (!m.summary || !m.categories.length);
    return row(avatar(m.label),m.label+(m.mine?' · Du':''),states?'':(noInfo?'Keine Einkaufsmengen geteilt':'Keine sichtbaren Zusagen'),
      plan.bringing.includes(m)?pill('Mit Vorrat'):pill('Nicht eingeplant','neutral'),'<div class="stock-sources">'+(states||button('familyHouse','Haushalt ansehen','chevron-right','link',m.id))+'</div>');
  }).join('');
  const missingWater=plan.water.gap>0?row(tile('droplet','blue'),'Trinkwasser',count(plan.water.gap,'l')+' fehlen im bekannten Bestand',
    button('familyPurchase','Einplanen','plus','','water')):'';
  const missingFood=plan.food.gap>0?row(tile('utensils','orange'),'Essen',count(plan.food.gap,'kcal')+' fehlen im bekannten Bestand',
    button('familyPurchase','Einplanen','plus','','Essen')):'';
  return panel('Wer besorgt was?',note('Auf der Einkaufsliste heißt zugesagt, noch nicht eingelagert. Sprecht euch ab, bevor ihr dieselbe Menge doppelt einkauft.','shopping-basket')+rows,
    button('familyPurchase','Ich besorge etwas','list-plus','primary'))+
    panel('Noch zu decken',missingWater+missingFood+
      (plan.kit.some(k=>k.gap>0)?button('familyTab','Fehlende Ausstattung ansehen','arrow-right','link','kit'):'')+
      (!missingWater && !missingFood && !plan.kit.some(k=>k.gap>0)?'<p>Für die gewählte Gruppe sind keine weiteren Fehlmengen berechenbar. Prüft die Freigaben und eigene Artikel.</p>':''),
      button('familyCart','Meine Einkaufsliste','shopping-cart','link'));
}
function shoppingForm(selected,free) {
  const available=selected==='Essen'?products.filter(p=>p.category==='Essen'):products;
  const p=available.find(p=>p.id===selected) || available[0];
  const suggested = product=>{
    const n=product.liters ? (plan.water.gap||0)/product.liters :
      plan.kit.find(v=>v.p.id===product.id)?.gap || 1;
    const promised=plan.promises.filter(order=>order.bringing && order.p.id===product.id)
      .reduce((sum,order)=>sum+order.qty,0);
    return Math.max(1,Math.min(99999,Math.ceil(n-promised)));
  };
  const existing=product=>plan.promises.filter(r=>r.p.id===product.id)
      .map(r=>r.member.label+' × '+fmt(r.qty)).join(' · ');
  function help(product) {
    const shares=groups.filter(g=>g.members.find(m=>m.id===g.me)?.categories.includes(product.category)).map(g=>g.name);
    const list=existing(product);
    return (list?note('Schon geplant · '+list,'shopping-basket'):'')+
      note(shares.length?'Als Zusage sichtbar in diesen Verbünden · '+shares.join(', '):'Nur auf deiner privaten Einkaufsliste. Für andere ist diese Kategorie nicht freigegeben.','shield-check');
  }
  const names=Object.fromEntries(available.map(item=>[item.id,item.name+' · '+item.pack]));
  sheet('Auf meine Einkaufsliste',`
    ${free?'<h3>'+esc(free.name)+' · '+esc(free.unit)+'</h3>':field('Katalogartikel',select('product',names,p.id))}
    ${field(free?'Menge in '+free.unit:'Anzahl Packungen oder Stück',input('qty',free?free.gap || 1:suggested(p),
      free?'required type="number" min="0.001" step="0.001" max="999999"':'required type="number" min="1" max="99999"'))}
    ${field('Markt',select('market',Object.keys(M.markets),pantry.state?.market || 'Netto'))}
    <div class="stack" id="purchaseHint">${free?note('Eigene Einkaufsartikel bleiben privat. Nach dem Einkauf musst du den Artikel selbst im Vorrat erfassen.'):help(p)}</div>
    <small>Der Einkauf ändert die aktuelle Reichweite erst, wenn du ihn im Vorrat erfasst hast.</small>`,
    async data=>{
      const product=free || M.products[data.product];
      const next=structuredClone(pantry.state || M.fresh());
      next.cart.push({id:M.uid(),name:product.name,unit:product.unit,qty:+data.qty,
        market:data.market,checked:false,...(free?{}:{product:product.id,pack:product.pack})});
      try {
        await rpc('pantryPut',{state:next,baseVersion:pantry.version,operationId:crypto.randomUUID()});
      } catch(e) {
        if (!['aborted','network'].includes(e.code)) throw e;
        close(); await load();
        throw new ApiError('Die Einkaufsliste wurde neu geladen. Prüfe den aktuellen Stand, bevor du den Eintrag erneut hinzufügst.');
      }
      close(); await load(); toast('Auf deine Einkaufsliste gesetzt.');
    },'Auf die Liste setzen');
  if (!free) $('#sheet [name=product]').addEventListener('change',e=>{
    const next=M.products[e.target.value];
    $('#sheet [name=qty]').value=suggested(next);
    $('#purchaseHint').innerHTML=help(next);
  });
}
actions.familyPurchase = id=>shoppingForm(id);
actions.familyCustomPurchase = index=>shoppingForm('',custom[Number(index)]);

const membershipHint = 'Beim Beitritt ist nur dein Haushaltsname sichtbar. Vorräte gibst du anschließend einzeln frei. Vermeide Adressen und persönliche Details.';
actions.familyCreate = ()=>sheet('Verbund gründen',
  field('Name des Verbunds',textInput('name'))+nameField('')+note(membershipHint,'shield-check'),
  data=>update('familyCreate',data,'Verbund gegründet.'),'Verbund gründen');
actions.familyCode = ()=>sheet('Einladung prüfen',field('Persönlicher Einladungscode',
  input('code','','required minlength="16" maxlength="64" spellcheck="false" autocapitalize="characters" autocomplete="off"'))+
  note('Der Code besteht aus 16 Zeichen. Vor dem Beitritt siehst du, von welchem Haushalt die Einladung stammt.'),
  async ({code})=>{
    code=code.replace(/[\s-]/g,'').toUpperCase();
    if (!/^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{16}$/.test(code)) throw new ApiError('Bitte prüfe die 16 Zeichen des Einladungscodes.');
    const result=await rpc('familyPreview',{code});
    sheet('Verbund beitreten?',`<div class="box"><h3>${esc(result.name)}</h3><p>Eingeladen von ${esc(result.ownerLabel)}<br>Gültig bis ${esc(times(result.expires))}</p></div>`+
      nameField('')+note(membershipHint,'shield-check'),({label})=>update('familyJoin',{code,label},'Du bist beigetreten.'),'Beitreten');
  },'Einladung prüfen');
actions.familyInvite = ()=>confirmAction('Einen Haushalt einladen?',
  'Jeder, der diesen einmaligen Code kennt, kann dem Verbund beitreten und alle freigegebenen Mengen sehen. Gib ihn nur persönlich oder über einen privaten Kanal weiter.',
  'Code erstellen',async()=>{
    const result=await update('familyInvite');
    sheet('Dein Einladungscode',`<p>Für genau einen Haushalt in „${esc(group.name)}“. Der Code wird nur hier einmal angezeigt.</p>
      <div class="code family-code">${esc(result.code.match(/.{4}/g).join(' '))}</div>
      ${button('copyFamilyCode','Code kopieren','clipboard-list')}<p id="familyCopyInfo" role="status"></p>
      <small>Gültig bis ${esc(times(result.expires))} · Einladung ${esc(result.inviteId.slice(-6))}</small>
      ${button('familyRevoke','Einladung zurückziehen','','link destructive',result.inviteId)}`);
  });
actions.copyFamilyCode=async()=>{
  try {
    await navigator.clipboard.writeText($('.family-code').textContent.replaceAll(' ',''));
    $('#familyCopyInfo').textContent='Code kopiert.';
  } catch {$('#familyCopyInfo').textContent='Zum Kopieren den Code gedrückt halten oder markieren.';}
};
actions.familyRevoke=inviteId=>confirmAction('Einladung zurückziehen?',
  'Der persönliche Code wird ungültig. Ein bereits beigetretener Haushalt kann separat entfernt werden.',
  'Zurückziehen',()=>update('familyRevoke',{inviteId},'Einladung zurückgezogen.'),true);
actions.familyManage=()=>{
  const rows=members.map(m=>row(avatar(m.label),m.label,m.owner?'Gründungshaushalt':m.mine?'Dein Haushalt':'Mitglied',
    m.mine?tool('familyRename','Haushaltsnamen ändern','pencil'):
    isOwner()?tool('familyRemove','Haushalt entfernen · '+m.label,'trash-2',m.id):'')).join('');
  const pending=(group.invites||[]).map(inv=>row(tile('clock'),'Einladung '+inv.id.slice(-6),
    'Gültig bis '+times(inv.expires),tool('familyRevoke','Einladung zurückziehen','x',inv.id))).join('');
  sheet('Verbund verwalten',`<div><h3>${esc(group.name)}</h3>${rows}</div>
    ${pending?'<div><h3>Offene Einladungen</h3>'+pending+'</div>':''}
    ${isOwner() ? button('familyInvite','Haushalt einladen','plus'):''}
    ${button('familyShare','Meine Freigabe prüfen','shield-check')}
    ${button('familyLeave',isOwner()?'Verbund auflösen':'Verbund verlassen','','link destructive')}`);
};
actions.familyRename=()=>sheet('Haushalt umbenennen',nameField(own().label)+note('Der neue Name ist für alle Mitglieder dieses Verbunds sichtbar.'),
  data=>update('familyLabel',data,'Haushaltsname geändert.'));
actions.familyRemove=memberId=>confirmAction('Haushalt entfernen?',
  '„'+byId(memberId).label+'“ verliert den Zugriff auf „'+group.name+'“. Alle Freigaben dieses Haushalts im Verbund enden. Private Vorräte bleiben erhalten.',
  'Haushalt entfernen',()=>update('familyRemove',{memberId},'Haushalt entfernt.'),true);
actions.familyLeave=()=>{
  const owner=isOwner();
  confirmAction(owner?'Verbund auflösen?':'Verbund verlassen?',
    (owner?'„'+group.name+'“ wird für alle aufgelöst. Die Einladungen verfallen.':'Deine Teilnahme und deine Freigaben in „'+group.name+'“ enden.')+
    ' Private Vorräte bleiben erhalten. Bereits gesehene oder kopierte Angaben lassen sich nicht zurückholen.',
    owner?'Auflösen':'Verlassen',()=>update(owner?'familyDelete':'familyLeave',{},owner?'Verbund aufgelöst.':'Verbund verlassen.'),true);
};
async function setSharing(next,ids,version) {
  try {
    await update('familyShare',{categories:next,customIds:ids,...(ids.length?{pantryVersion:version}:{})},
      next.length || ids.length?'Freigabe aktualisiert.':'Alle Vorratsfreigaben für diesen Verbund beendet.');
  } catch(e) {
    if (e.code!=='aborted') throw e;
    close(); await load();
    throw new ApiError('Dein Vorrat hat sich geändert. Prüfe die Einzelfreigaben anhand des neuen Stands.');
  }
}
actions.familyShare=()=>{
  const mine=own(), rows=stored(), version=pantry.version;
  const selected=new Set(mine.customIds || []);
  const checks=categories.map(category=>`<label class="share-choice">
      ${tile(icons[category])}<span class="grow">${esc(category)}</span>
      <input type="checkbox" name="category" value="${esc(category)}" ${mine.categories.includes(category)?'checked':''}></label>`).join('');
  const customRows=rows.map(item=>`<label class="share-choice"><span class="grow">${esc(item.name)}
      <small>${esc(count(item.qty,item.unit))} · ${esc(item.category)}${item.date?' · '+esc(date(item.date+'T12:00',false)):''}</small></span>
      <input type="checkbox" name="customId" value="${esc(item.id)}" ${selected.has(item.id)?'checked':''}></label>`).join('');
  sheet('Meine Freigabe',`
    <p>Für alle heutigen und künftigen Mitglieder von <strong>${esc(group.name)}</strong>. Sobald du etwas freigibst, sehen sie auch Haushaltsgröße, persönliches Tagesziel und Speicherzeitpunkt.</p>
    <div><h3>Katalog und Einkaufszusagen</h3><p class="fine">Geteilte Bereiche zeigen den laufenden Regalbestand und die geplanten Katalogeinkäufe. Gesundheitsartikel bleiben privat.</p>
      <div class="share-grid">${checks}</div></div>
    <div><h3>Eigene Artikel einzeln teilen</h3><p class="fine">Bis zu 32 Einträge. Nur angekreuzte Namen, Einheiten und Mengen werden sichtbar. Für Liter oder kcal musst du auch Wasser oder Essen freigeben. Änderungen der Bezeichnung oder Einheit erfordern eine neue Auswahl.</p>
      ${customRows?'<div class="share-items">'+customRows+'</div>':'<p class="fine">Keine geeigneten eigenen Artikel im Regal.</p>'}</div>
    ${note('Keine gekühlten, gekochten oder abgelaufenen Einträge. Prüfe die Namen auf vertrauliche Angaben. Bereits gesehene Daten können bei anderen verbleiben.','shield-check')}
    ${mine.categories.length || selected.size?button('familyPrivate','Alles in diesem Verbund widerrufen','','link destructive'):''}`,
    async (_,form)=>{
      const fields=new FormData(form), ids=fields.getAll('customId');
      if (ids.length>32) throw new ApiError('Wähle höchstens 32 eigene Artikel aus.');
      await setSharing(fields.getAll('category'),ids,version);
    },'Freigabe speichern');
};
actions.familyPrivate = ()=>confirmAction('Vorratsfreigaben widerrufen?',
  'In „'+group.name+'“ bleibt nur dein Haushaltsname sichtbar. Deine privaten Vorräte und die Freigaben in anderen Verbünden bleiben erhalten.',
  'Alle widerrufen',()=>setSharing([],[],pantry.version),true);
