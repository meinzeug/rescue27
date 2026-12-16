const { test } = require('node:test');
const assert = require('node:assert/strict');
const M = require('../mobile/assets/pantry/model');
const { sources, groups } = require('../mobile/assets/pantry/bbk-data');
const { checkPantry } = require('../backend/standalone/stock');
const items = groups.flatMap(group => group.items);
const water = items.find(row => row.product === 'water');
const free = items.find(row => !row.product && row.category === 'Hygiene');
const assertValid = state => checkPantry(state, condition => assert.ok(condition));

test('every suggestion has a BBK source, a stable key and a stock-compatible unit', () => {
  const links = new Map(sources.map(s => [s.id, s.url]));
  assert.equal(links.size, sources.length);
  assert.equal(new Set(groups.map(g => g.id)).size, groups.length);
  assert.equal(new Set(items.map(i => i.id)).size, items.length);
  assert.ok(water && free && items.length >= 30);
  for (const group of groups) {
    const link = new URL(links.get(group.source));
    assert.equal(link.protocol, 'https:');
    assert.equal(link.hostname, 'www.bbk.bund.de');
    assert.ok(group.tips.length && group.items.length);
    for (const item of group.items) {
      assert.match(item.id, /^[a-z0-9_]{1,30}$/);
      assert.ok(item.name.length <= 80 && item.unit.length <= 40);
      if (item.product) {
        const product = M.products[item.product];
        for (const k of ['name','unit','category']) assert.equal(item[k], product[k], item.id);
      }
    }
  }
});

test('nothing is booked on opening and 3/10 day orientation does not change the main goal', () => {
  const state = M.fresh(), snapshot = structuredClone(state);
  for (const entry of items) assert.deepEqual(M.bbkStatus(state, entry), { have: 0, pending: 0 });
  assert.deepEqual(M.bbkWater(state, 3), {goal:12, have:0, pending:0, missing:12, buy:8});
  assert.equal(M.bbkWater(state, 10).goal, 40);
  assert.throws(() => M.bbkWater(state, 0), RangeError);
  assert.deepEqual(state, snapshot);
});

test('all suggestions survive JSON, explicit checkout and server validation without free notes becoming stock', () => {
  const state = M.fresh();
  for (const entry of items) {
    assert.ok(M.addBbk(state, entry, 2, 'cart', 'NP'));
    assert.equal(M.bbkStatus(state, entry).have, 0);
  }
  assertValid(state);
  assert.equal(state.stock.length, 0);
  const resumed = JSON.parse(JSON.stringify(state));
  resumed.cart.push({ id: M.uid(), name:free.name, unit:free.unit, qty:3, market:'NP', checked:false });
  for (const row of resumed.cart) row.checked = true;
  assert.equal(M.checkout(resumed, 'Kaufland').archived, 0);
  assert.deepEqual(M.checkout(resumed, 'NP'), { archived:items.length, ingredients:1 });
  for (const entry of items) assert.deepEqual(M.bbkStatus(resumed,entry), {have:2,pending:0}, entry.id);
  assert.equal(resumed.cart.length, 0);
  assertValid(resumed);
  assert.equal(M.checkout(resumed, 'Alle').archived, 0);
});

test('actual water, other pack sizes, previous purchases and open commitments stay separate', () => {
  const state = M.fresh();
  state.stock.push({ id:M.uid(), name:'Quellwasser', unit:'Kanister', qty:1, liters:5,
    category:'Wasser', place:'Regal', kcal:0, date:'' });
  assert.ok(M.addBbk(state, water, 10, 'stock', 'NP', '2002-01-01'));
  assert.ok(M.addBbk(state, water, 1, 'stock'));
  assert.ok(M.addBbk(state, water, 2, 'cart', 'Kaufland'));
  state.cart[0].checked = true;
  assert.deepEqual(M.bbkWater(state,3), {goal:12,have:6.5,pending:3,missing:5.5,buy:2});
  assert.deepEqual(M.bbkStatus(state,water), {have:1,pending:2});
  M.addPlan(state, 1, 'Netto');
  assert.equal(M.bbkWater(state,3).buy, 0);
  M.checkout(state, 'Kaufland');
  assert.equal(M.bbkWater(state,3).have, 9.5);
  assertValid(state);
});

test('own stock stays editable and an ingredient with the same name stays separate', () => {
  const state = M.fresh();
  assert.ok(M.addBbk(state, free, 1.5, 'stock'));
  assert.ok(M.addBbk(state, free, 2, 'cart'));
  M.addIngredients(state,{ ingredients:[{name:free.name,unit:free.unit,amount:1}] },3,[0],state.market);
  assert.equal(state.cart.length,2);
  assert.deepEqual(M.bbkStatus(state,free), {have:1.5,pending:2});
  state.stock[0].name = 'Umbenannt';
  assert.equal(M.bbkStatus(state,free).have, 0);
  assertValid(state);
  state.cart[0].unit = 'Anders';
  assert.throws(() => assertValid(state));
  state.cart[0].checked = true;
  assert.equal(M.checkout(state,'Alle').archived,0);
  assert.equal(state.cart.length,2);
});

test('reject invalid amounts, identifiers, destination, market and calendar dates without mutation', () => {
  const state = M.fresh();
  for (const n of [0, -1, NaN, Infinity, '2', 0.0001, 100000]) assert.equal(M.addBbk(state,free,n,'cart'),false);
  assert.equal(M.addBbk(state,water,0.5,'cart'), false);
  assert.equal(M.addBbk(state,{id:'constructor'},1,'stock'), false);
  assert.equal(M.addBbk(state,free,1,'other'), false);
  assert.equal(M.addBbk(state,free,1,'cart','Unbekannt'), false);
  assert.equal(M.addBbk(state,free,1,'stock','NP','2027-02-29'), false);
  assert.deepEqual(state,M.fresh());
});
