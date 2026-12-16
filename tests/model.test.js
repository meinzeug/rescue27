const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const M = require('../mobile/assets/pantry/model.js');
const S = require('../mobile/assets/pantry/supplies.js');

const context = { window: {} };
vm.runInNewContext(fs.readFileSync(require.resolve('../mobile/assets/pantry/recipes.js'), 'utf8'), context);
const peppers = context.window.RECIPES.find((r) => r.id === 'paprika');
const shelf = (product, qty, date = '') => ({ product, qty, date, place: 'Regal' });
const waterRow = (state, week = 1) => M.plan(state, week).rows.find((r) => r.p.id === 'water');

test('new households start empty with independent shopping lists and settings', () => {
  const first = M.fresh();
  first.done.example = true;
  M.addPlan(first, 1, 'Netto');
  const next = M.fresh();
  assert.deepEqual(next.cart, []);
  assert.deepEqual(next.done, {});
  assert.deepEqual(next.stock, []);
  assert.equal(M.summary(next).days, 0);
  assert.equal(M.plan(next, 1).complete, 0);
  assert.deepEqual(Object.keys(M.markets).sort(), ['Kaufland', 'NP', 'Netto']);
});

test('week boundaries use local calendar days through leap days, DST and New Year', () => {
  assert.equal(M.localDate(new Date(2026, 0, 3, 0, 0)), '2026-01-03');
  assert.equal(M.offset('2024-02-28', 1), '2024-02-29');
  assert.equal(M.offset('2026-01-01', -1), '2025-12-31');
  const state = { ...M.fresh(), start: '2026-03-23' };
  for (const [date, week] of [
    ['2026-03-22', 1],
    ['2026-03-29', 1],
    ['2026-03-30', 2],
    ['2026-04-06', 3],
    ['2026-04-13', 4],
    ['2027-01-01', 4],
  ]) {
    assert.equal(M.currentWeek(state, date), week, date);
  }
});

test('expired batches are excluded independently, including cooked portions', () => {
  const state = M.fresh();
  state.stock.push(
    shelf('water', 3),
    shelf('water', 2, '2026-12-15'),
    shelf('water', 9, '2026-12-14'),
    shelf('oats', 3, '2026-12-16'),
    shelf('opener', 1, '2026-12-14'),
    { recipe: 'paprika', qty: 6, place: 'Kühlschrank', date: '2026-12-14' },
    { recipe: 'gulasch', qty: 4, place: 'Gefrierfach', date: '2027-01-10' }
  );
  const today = M.summary(state, '2026-12-15');
  assert.equal(today.liters, 7.5);
  assert.equal(today.kcal, 3 * M.products.oats.kcal);
  assert.equal(today.portions, 4);
  assert.equal(today.ready, 0);
  assert.equal(M.summary(state, '2026-12-16').liters, 4.5);
  assert.equal(M.summary(state, '2026-12-17').kcal, 0);
  assert.equal(M.plan(state, 1, '2026-12-16').rows.find((r) => r.p.id === 'water').have, 3);
  assert.equal(state.stock.length, 7);
});

test('power-independent reach uses the scarcer resource and only complete household days', () => {
  const state = { ...M.fresh(), people: 2, days: 10 };
  state.stock.push(
    shelf('water', 8),
    { category: 'Essen', place: 'Regal', qty: 2, kcal: 4399 },
    { recipe: 'paprika', category: 'Essen', place: 'Kühlschrank', kcal: 610, qty: 12 },
    { recipe: 'gulasch', category: 'Essen', place: 'Gefrierfach', kcal: 550, qty: 14 }
  );
  const report = M.summary(state);
  assert.equal(report.portions, 26);
  assert.equal(report.energyGoal, 44000);
  assert.equal(report.waterGoal, 40);
  assert.equal(report.kcal, 8798);
  assert.equal(report.foodDays, 1);
  assert.equal(report.waterDays, 3);
  assert.equal(report.days, 1);
  state.stock.push(shelf('oats', 5));
  assert.equal(M.summary(state).days, 3);
  state.people = 4;
  assert.equal(M.summary(state).days, 1);
  assert.equal(M.summary(state).energyGoal, 88000);
});

test('the shopping list subtracts existing stock and pending packs across all three markets', () => {
  const state = M.fresh();
  const want = waterRow(state).want;
  state.stock.push(shelf('water', 2));
  M.addPlan(state, 1, 'NP');
  const np = state.cart.find((r) => r.product === 'water');
  assert.equal(np.qty, want - 2);
  assert.equal(M.addPlan(state, 1, 'Netto'), 0);
  np.qty = 1;
  np.checked = true;
  assert.equal(M.addPlan(state, 1, 'Kaufland'), 1);
  const kaufland = state.cart.find((r) => r.market === 'Kaufland');
  assert.equal(kaufland.qty, want - 3);
  assert.equal(waterRow(state).need, want - 2);
  assert.equal(waterRow(state).buy, 0);
  assert.equal(M.plan(state, 1).complete, 0);
  M.addPlan(state, 2, 'Kaufland');
  assert.equal(np.qty, 1);
  assert.equal(kaufland.qty, waterRow(state, 2).want - 3);
  assert.equal(M.addPlan(state, 2, 'Netto'), 0);
});

test('after saving and reloading, consumption reopens a previously filled requirement', () => {
  const state = M.fresh();
  const want = waterRow(state).want;
  state.stock.push(shelf('water', want + 1));
  state.done[S.weeks[0].tasks[0].id] = true;
  M.addPlan(state, 1, 'Netto');
  assert.ok(!state.cart.some((r) => r.product === 'water'));
  const restored = JSON.parse(JSON.stringify(state));
  assert.equal(M.plan(restored, 1).complete, 2);
  restored.stock[0].qty -= 3;
  assert.equal(waterRow(restored).buy, 2);
  assert.equal(M.plan(restored, 1).complete, 1);
  assert.equal(M.addPlan(restored, 1, 'NP'), 1);
  assert.equal(restored.cart.find((r) => r.market === 'NP').qty, 2);
});

test('checkout books only the marked quantity at the selected market and preserves the date', () => {
  const state = M.fresh();
  M.addPlan(state, 1, 'Netto');
  const water = state.cart.find((r) => r.product === 'water');
  const oats = state.cart.find((r) => r.product === 'oats');
  const requested = water.qty;
  Object.assign(water, { checked: true, qty: 2, date: '2099-12-31' });
  Object.assign(oats, { checked: true, market: 'NP' });
  const untouched = state.cart.filter((r) => !r.checked);
  assert.deepEqual(M.checkout(state, 'Kaufland'), { archived: 0, ingredients: 0 });
  assert.deepEqual(M.checkout(state, 'Netto'), { archived: 1, ingredients: 0 });
  assert.equal(state.stock.length, 1);
  assert.deepEqual(state.stock[0], { ...shelf('water', 2, '2099-12-31'), id: state.stock[0].id });
  assert.ok(state.stock[0].id && state.stock[0].id !== water.id);
  assert.equal(waterRow(state).buy, requested - 2);
  assert.ok(state.cart.includes(oats));
  assert.deepEqual(M.checkout(state, 'Alle'), { archived: 1, ingredients: 0 });
  assert.deepEqual(M.checkout(state, 'Alle'), { archived: 0, ingredients: 0 });
  assert.deepEqual(state.cart, untouched);
  assert.equal(state.stock.length, 2);
});

test('recipe selection scales quantities, merges compatible rows and keeps markets separate', () => {
  const state = M.fresh();
  const rice = peppers.ingredients.findIndex((i) => i.name === 'Langkornreis');
  const oregano = peppers.ingredients.findIndex((i) => i.name === 'Oregano');
  M.addIngredients(state, peppers, 4, [rice, oregano], 'Netto');
  M.addIngredients(state, peppers, 2, [rice], 'Netto');
  M.addIngredients(state, peppers, 3, [rice], 'NP');
  assert.deepEqual(
    state.cart.map((r) => [r.name, r.qty, r.unit, r.market]),
    [
      ['Langkornreis', 240, 'g', 'Netto'],
      ['Oregano', 1, 'TL', 'Netto'],
      ['Langkornreis', 120, 'g', 'NP'],
    ]
  );
  state.cart[0].checked = true;
  M.addIngredients(state, peppers, 1, [rice], 'Netto');
  assert.equal(state.cart[0].qty, 240);
  assert.equal(state.cart.at(-1).qty, 40);
  assert.deepEqual(M.checkout(state, 'Netto'), { archived: 0, ingredients: 1 });
  assert.equal(state.cart.length, 3);
  assert.deepEqual(state.stock, []);
  assert.equal(M.summary(state).kcal, 0);
});

test('different measurement units and packaged reserves are never merged with ingredients', () => {
  const state = M.fresh();
  M.addPlan(state, 1, 'NP');
  const oats = state.cart.find((r) => r.product === 'oats');
  const recipe = {
    ingredients: [
      { name: oats.name, amount: 10, unit: 'g' },
      { name: oats.name, amount: 1, unit: 'EL' },
      { name: oats.name, amount: 1, unit: oats.unit },
    ],
  };
  const qty = oats.qty;
  M.addIngredients(state, recipe, 2, [0, 1, 2], 'NP');
  assert.equal(oats.qty, qty);
  assert.equal(state.cart.filter((r) => r.name === oats.name).length, 4);
  for (const r of state.cart) r.checked = r.name === oats.name;
  assert.deepEqual(M.checkout(state, 'Alle'), { archived: 1, ingredients: 3 });
  assert.equal(M.summary(state).counts.oats, qty);
});

test('the complete four-week workflow reaches the household target, including tasks and equipment', () => {
  for (const [people, days] of [
    [1, 7],
    [2, 14],
    [12, 90],
  ]) {
    const state = { ...M.fresh(), people, days };
    for (let week = 1; week <= 4; week++) {
      M.addPlan(state, week, 'Kaufland');
      for (const r of state.cart) r.checked = true;
      M.checkout(state, 'Alle');
      const progress = M.plan(state, week);
      assert.equal(progress.complete, progress.rows.length);
      assert.equal(progress.total, progress.rows.length + progress.tasks.length);
      for (const task of progress.tasks) state.done[task.id] = true;
      assert.equal(M.plan(state, week).complete, progress.total);
      assert.equal(M.addPlan(state, week, 'NP'), 0);
    }
    const result = M.summary(state);
    assert.deepEqual(result.counts, S.targets(people, days, 4));
    assert.ok(result.days >= days);
    assert.equal(result.ready, result.equipment);
    assert.equal(state.cart.length, 0);
  }
});

test('water in containers of any size reduces remaining purchases in whole bottles', () => {
  const state = M.fresh();
  state.stock.push({ category: 'Wasser', place: 'Regal', liters: 10, qty: 1 });
  assert.equal(waterRow(state).buy, 3);
  assert.equal(waterRow(state, 4).buy, 31);
  state.stock.push({ category: 'Wasser', place: 'Regal', liters: 46, qty: 1 });
  assert.equal(waterRow(state, 4).buy, 0);
});

test('a cooked batch stops counting at its precise fridge check time', () => {
  const state = M.fresh();
  const row = {
    qty: 2,
    recipe: 'paprika',
    place: 'Kühlschrank',
    date: M.localDate(),
    deadline: Date.now() - 1,
  };
  state.stock.push(row);
  assert.equal(M.summary(state).portions, 0);
  row.deadline = Date.now() + 60000;
  assert.equal(M.summary(state).portions, 2);
});

test('split the plan across shops by selecting catalog rows, without duplicates', () => {
  const state = M.fresh();
  assert.equal(M.addPlan(state, 1, 'Netto', ['water']), 1);
  assert.equal(state.cart[0].product, 'water');
  M.addPlan(state, 1, 'NP');
  assert.equal(state.cart.filter((r) => r.product === 'water').length, 1);
  assert.ok(state.cart.some((r) => r.market === 'NP'));
});
