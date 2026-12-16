// The simulation is local to one dashboard view. Membership alone never means
// a household can arrive, and buying plans are not part of today's stock.
export const categories = ['Wasser','Essen','Ausrüstung','Hygiene'];
export const days = [7,10,14,30,60,90];
export const canSee = (m, category) => m.mine || m.categories.includes(category);
export const reported = (m, category) => canSee(m,category) && Boolean(m.summary) &&
  (category !== 'Wasser' || Number.isFinite(m.summary.liters)) &&
  (category !== 'Essen' || Number.isFinite(m.summary.kcal));
export const amount = (m, p, field='counts') => reported(m,p.category)
  ? m.summary[field]?.[p.id] || 0 : null;

export function localHousehold(member, pantry, model) {
  const mine = {...member,mine:true,summary:null};
  if (!pantry.state) return mine;
  const {people,days,cart} = pantry.state;
  const {liters,kcal,counts} = model.summary(pantry.state);
  const pending = {};
  for (const r of cart) {
    if (model.products[r.product]) pending[r.product] = (pending[r.product] || 0)+r.qty;
  }
  mine.summary = {people,days,liters,kcal,counts,pending,updatedAt:pantry.updatedAt};
  return mine;
}

// These are the same end-of-plan equipment targets as SUPPLIES.targets,
// including for combined groups larger than the app's single-household limit.
export function kitTargets(people,days) {
  if (!people) return {};
  const personDays = people*days;
  return {opener:1, torch:Math.ceil(people/2), radio:1, batteries:Math.ceil(people/2)+1,
    powerbank:Math.ceil(people/3), soap:Math.ceil(personDays/45),
    paper:Math.ceil(personDays/32), bags:Math.ceil(personDays/40)};
}

export function planFor(members, choices, days, products) {
  const present = members.filter(m=>choices.get(m.id)?.mode && choices.get(m.id).mode!=='away');
  const bringing = present.filter(m=>choices.get(m.id).mode==='bring');
  const count = m=>choices.get(m.id).people ?? m.summary?.people;
  const unknown = present.filter(m=>!count(m));
  const people = present.reduce((n,m)=>n+(count(m)||0),0);
  const targetKnown = people>0 && !unknown.length;
  const incomplete = categories.filter(c=>bringing.some(m=>!reported(m,c)));
  function line(category, value, target) {
    const visible = bringing.filter(m=>reported(m,category));
    const sum = visible.reduce((n,m)=>n+value(m),0);
    // If all participants explicitly arrive without supplies, we know the
    // usable balance is zero. Hidden reports on the other hand are unknown.
    const known = visible.length > 0 || !bringing.length;
    return {category, total: known ? sum : null, incomplete:incomplete.includes(category),
      target:targetKnown ? target : null,
      gap:targetKnown && known ? Math.max(0,target-sum) : null};
  }
  const water = line('Wasser',m=>m.summary.liters,2*people*days);
  const food = line('Essen',m=>m.summary.kcal,2200*people*days);
  const needs = kitTargets(people,days);
  const kit = products.filter(p=>p.category==='Ausrüstung' || p.category==='Hygiene')
    .map(p=>({...line(p.category,m=>amount(m,p),needs[p.id]),p}));
  const promises = [];
  for (const m of members) {
    for (const p of products) {
      const qty = amount(m,p,'pending');
      if (qty>0) promises.push({member:m,p,qty,bringing:bringing.includes(m)});
    }
  }
  return {present,bringing,people,unknown,days,water,food,kit,incomplete,promises};
}

export function customKey(name,unit) {
  const clean = s=>s.normalize('NFKC').trim().replace(/\s+/gu,' ').toLocaleLowerCase('de-DE');
  return JSON.stringify([clean(name),clean(unit)]);
}
export function eligibleCustom(r,model) {
  return !r.product && !r.recipe && r.place==='Regal' && !model.expired(r) &&
    (!r.deadline || r.deadline>Date.now()) && categories.includes(r.category) &&
    r.name?.trim() && r.unit?.trim() && r.qty>0;
}
export function customTotals(members, bringing, goals) {
  const items = new Map();
  function find(name,unit) {
    const key = customKey(name,unit);
    if (!items.has(key)) items.set(key,{name,unit,key,total:0,sources:[],goal:goals.get(key)?.qty});
    return items.get(key);
  }
  for (const m of members) {
    for (const item of m.summary?.custom || []) {
      const row = find(item.name,item.unit);
      const included = bringing.includes(m);
      if (included) row.total += item.qty;
      const previous = row.sources.find(s=>s.member===m);
      if (previous) previous.qty += item.qty;
      else row.sources.push({member:m,qty:item.qty,included});
    }
  }
  for (const item of goals.values()) find(item.name,item.unit);
  return [...items.values()].map(item=>({...item,gap:item.goal==null?null:Math.max(0,item.goal-item.total)}));
}
