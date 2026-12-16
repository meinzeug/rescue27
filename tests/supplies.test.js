const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { products, weeks, targets } = require('../mobile/assets/pantry/supplies.js');

test('browser and Node expose the same plan without external dependencies', () => {
  const context = { window: {} };
  const source = fs.readFileSync(require.resolve('../mobile/assets/pantry/supplies.js'), 'utf8');
  vm.runInNewContext(source, context);
  assert.deepEqual({ ...context.window.SUPPLIES.targets(2, 14, 4) }, targets(2, 14, 4));
});

test('all products and tasks have stable, unique ids and complete descriptions', () => {
  assert.equal(weeks.length, 4);
  const tasks = weeks.flatMap((w) => w.tasks);
  const ids = [...products, ...tasks].map((item) => item.id);
  assert.equal(new Set(ids).size, ids.length);
  for (const w of weeks) {
    assert.ok(w.title && w.description && w.tasks.length >= 2 && w.tasks.length <= 3);
    for (const t of w.tasks) assert.ok(t.id && t.title && t.detail);
  }
  for (const p of products) {
    assert.ok(p.id && p.name && p.pack && p.unit && p.hint);
    assert.ok(['Essen', 'Wasser', 'Ausrüstung', 'Hygiene', 'Gesundheit'].includes(p.category));
    assert.ok(p.category === 'Essen' ? p.kcal > 0 : p.kcal === 0);
    assert.ok(p.category === 'Wasser' ? p.liters > 0 : p.liters === 0);
  }
});

test('every stage covers its share and never undoes earlier purchases', () => {
  const largestPack = Math.max(...products.map((p) => p.kcal));
  for (let people = 1; people <= 12; people++) {
    for (const days of [7, 10, 14, 30, 60, 90]) {
      let previous = {};
      for (let week = 1; week <= 4; week++) {
        const plan = targets(people, days, week);
        const personDays = (people * days * week) / 4;
        let kcal = 0;
        let liters = 0;
        assert.equal(Object.keys(plan).length, products.length);
        for (const p of products) {
          const count = plan[p.id];
          assert.ok(Number.isInteger(count) && count >= (previous[p.id] ?? 0));
          if (week === 4) assert.ok(count > 0);
          kcal += p.kcal * count;
          liters += p.liters * count;
        }
        assert.ok(kcal >= personDays * 2200 && kcal < personDays * 2200 + largestPack);
        assert.ok(liters >= personDays * 2 && liters < personDays * 2 + 1.5);
        previous = plan;
      }
    }
  }
});

test('reusable items stay household-sized even for a 90-day supply', () => {
  const plan = targets(2, 90, 4);
  assert.equal(plan.opener, 1);
  assert.equal(plan.radio, 1);
  assert.equal(plan.firstaid, 1);
  assert.equal(plan.batteries, plan.torch + plan.radio);
  assert.equal(plan.water, 240);
  assert.equal(targets(2, 14, 1).powerbank, 0);
});

test('invalid inputs cannot create unbounded or fractional purchases', () => {
  for (const args of [
    [0, 7, 1],
    [1.5, 7, 1],
    [13, 7, 1],
    [1, Infinity, 4],
    [1, 0, 2],
    [1, 91, 4],
    [1, 10, 0],
    [1, 10, 5],
    [1, 7, NaN],
  ]) {
    assert.throws(() => targets(...args), RangeError);
  }
});
