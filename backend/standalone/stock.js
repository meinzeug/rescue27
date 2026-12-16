'use strict';
const model = require('../../mobile/assets/pantry/model');
const suggestions = new Map(require('../../mobile/assets/pantry/bbk-data').groups
  .flatMap(group => group.items.filter(item => !item.product).map(item => [item.id,item])));
const recipes = new Map(require('../../mobile/assets/pantry/recipes').map(r => [r.id, r.steps.length]));
const tasks = new Set(require('../../mobile/assets/pantry/supplies').weeks.flatMap(w => w.tasks.map(t => t.id)));
const fields = Object.keys(model.fresh());
const text = v => typeof v === 'string' && v.length <= 240 && !/[\u0000-\u001f<>]/.test(v);
const id = v => typeof v === 'string' && /^[a-zA-Z0-9_-]{1,96}$/.test(v) && !Object.hasOwn(Object.prototype, v) && v !== 'prototype';
const number = v => Number.isFinite(v) && v >= 0 && v <= 1e9;
const count = (v, max) => Number.isInteger(v) && v >= 1 && v <= max;
const date = v => typeof v === 'string' && /^\d{4}-\d\d-\d\d$/.test(v) && Number.isFinite(Date.parse(v)) &&
    new Date(v).toISOString().slice(0, 10) === v;
const record = v => v && typeof v === 'object' && !Array.isArray(v);
const only = (v, keys) => record(v) && Object.keys(v).every(key => keys.includes(key));
const market = v => typeof v === 'string' && Object.hasOwn(model.markets,v);
const rowFields = ['id','product','name','qty','date','unit','pack'];
const stockFields = rowFields.concat('category','place','recipe','created','kcal','liters','deadline','checkTime','barcode');
const cartFields = rowFields.concat('market','checked','bbk');
const places = ['Regal','Kochvorrat','Kühlschrank','Gefrierfach'];
const categories = ['Essen','Wasser','Ausrüstung','Hygiene','Gesundheit','Gekocht'];

function checkPantry(s, ensure) {
  ensure(only(s, fields) && fields.every(k=>Object.hasOwn(s,k)) && count(s.people,12) &&
    [7,10,14,30,60,90].includes(s.days) && date(s.start) && market(s.market));
  function entries(obj, valid) {
    ensure(record(obj) && Object.keys(obj).length<=5000 && Object.entries(obj).every(([k,v])=>valid(k,v)));
  }
  entries(s.done,(k,v)=>tasks.has(k) && typeof v==='boolean');
  entries(s.prices,(k,v)=>/^(Netto|NP|Kaufland)\|[a-zA-Z0-9_-]{1,96}$/.test(k) && number(v));
  entries(s.servings,(k,v)=>recipes.has(k) && count(v,60));
  entries(s.dinners,(k,v)=>/^(?:[0-9]|1[0-9]|2[0-7])$/.test(k) && only(v,['id','extra']) &&
    (v.id==='' || recipes.has(v.id)) && Number.isInteger(v.extra) && v.extra>=0 && v.extra<=60);
  ensure(Array.isArray(s.favorites) && s.favorites.length<=recipes.size && s.favorites.every(k=>recipes.has(k)));
  const c=s.cook;
  if(c!==null)ensure(only(c,['id','index','qty','end','left']) && recipes.has(c.id) && count(c.qty,72) &&
    count(c.index+1,recipes.get(c.id)) && (c.left==null || number(c.left)) && (c.end==null || Number.isSafeInteger(c.end)));
  const ids=new Set();
  for(const rows of [s.cart,s.stock]){
    const cart=rows===s.cart;
    ensure(Array.isArray(rows) && rows.length<=5000);
    for(const r of rows){
      ensure(only(r,cart?cartFields:stockFields) && id(r.id) && !ids.has(r.id) && number(r.qty) && r.qty>0);
      ids.add(r.id);
      for(const field of ['name','unit','pack','checkTime']) if(field in r)ensure(text(r[field]));
      if('date' in r)ensure(r.date==='' || date(r.date));
      if('product' in r)ensure(id(r.product) && Object.hasOwn(model.products,r.product));
      if(!r.product || cart)ensure(text(r.name) && text(r.unit));
      if(cart){
        ensure(market(r.market) && typeof r.checked==='boolean');
        if('bbk' in r){
          const entry=suggestions.get(r.bbk);
          ensure(!r.product && entry && entry.name===r.name && entry.unit===r.unit);
        }
        continue;
      }
      ensure(places.includes(r.place));
      if('barcode' in r)ensure(typeof r.barcode==='string' && /^(?:[0-9]{8}|[0-9]{12,14})$/.test(r.barcode));
      if('category' in r)ensure(categories.includes(r.category));
      if('created' in r)ensure(date(r.created));
      if('deadline' in r)ensure(r.deadline===null || Number.isSafeInteger(r.deadline));
      if('kcal' in r)ensure(number(r.kcal));
      if('liters' in r)ensure(number(r.liters));
      if('recipe' in r){
        ensure(!r.product && recipes.has(r.recipe) && r.category==='Gekocht' &&
          ['Kühlschrank','Gefrierfach'].includes(r.place) && date(r.created) && date(r.date));
      }else if(!r.product){
        ensure(categories.includes(r.category) && r.category!=='Gekocht' && number(r.kcal) && number(r.liters));
      }
    }
  }
}

module.exports={checkPantry};
