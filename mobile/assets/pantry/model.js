/* All inventory calculations stay independent of the UI and storage. */
(function (root) {
  'use strict';
  const supply = typeof module === 'undefined' ? root.SUPPLIES : require('./supplies.js');
  const bbk = typeof module === 'undefined' ? root.BBK_DATA : require('./bbk-data.js');
  const bbkItems = new Map(bbk.groups.flatMap(group => group.items.map(item => [item.id, item])));
  const products = Object.fromEntries(supply.products.map((p) => [p.id, p]));
  const markets = {
    Netto: 'https://www.netto-online.de/filialfinder',
    NP: 'https://www.edeka.de/marktsuche',
    Kaufland: 'https://filiale.kaufland.de/angebote.html',
  };
  function localDate(d = new Date()) {
    return [d.getFullYear(), d.getMonth() + 1, d.getDate()].map((n) => String(n).padStart(2, '0')).join('-');
  }
  function offset(date, n) {
    const d = new Date(date + 'T12:00:00');
    d.setDate(d.getDate() + n);
    return localDate(d);
  }
  function fresh() {
    return {
      people: 2,
      days: 14,
      start: localDate(),
      market: 'Netto',
      stock: [],
      done: {},
      favorites: [],
      cart: [],
      dinners: {},
      prices: {},
      servings: {},
      cook: null,
    };
  }
  function currentWeek(state, today = localDate()) {
    return [1, 2, 3].find((w) => offset(state.start, w * 7) > today) || 4;
  }
  function expired(row, today = localDate()) {
    if (row.deadline && today === localDate()) return row.deadline <= Date.now();
    return Boolean(row.date && row.date < today);
  }
  function summary(state, today = localDate()) {
    const counts = {};
    let kcal = 0,
      liters = 0,
      ready = 0,
      portions = 0;
    for (const row of state.stock) {
      if (expired(row, today)) continue;
      if (row.recipe) portions += row.qty;
      if (row.place !== 'Regal') continue;
      const p = products[row.product] || row;
      if (row.product) counts[p.id] = (counts[p.id] || 0) + row.qty;
      if (p.category === 'Essen') kcal += p.kcal * row.qty;
      if (p.category === 'Wasser') liters += p.liters * row.qty;
    }
    const goal = supply.targets(state.people, state.days, 4);
    const equipment = supply.products.filter((p) => !p.kcal && !p.liters);
    for (const p of equipment) if ((counts[p.id] || 0) >= goal[p.id]) ready++;
    const foodDays = Math.floor(kcal / (2200 * state.people));
    const waterDays = Math.floor(liters / (2 * state.people));
    return {
      counts,
      kcal,
      liters,
      portions,
      foodDays,
      waterDays,
      days: Math.min(foodDays, waterDays),
      waterGoal: state.days * 2 * state.people,
      energyGoal: state.days * 2200 * state.people,
      ready,
      equipment: equipment.length,
    };
  }
  function plan(state, week, today = localDate()) {
    const goal = supply.targets(state.people, state.days, week);
    const { counts, liters } = summary(state, today);
    const rows = supply.products
      .filter((p) => goal[p.id])
      .map((p) => {
        const want = goal[p.id];
        // Count all bottle sizes, only rounding the remaining volume up at checkout.
        const need = p.liters
          ? Math.max(0, Math.ceil(((state.people * state.days * week) / 2 - liters) / p.liters - 1e-8))
          : Math.max(0, want - (counts[p.id] || 0));
        const have = p.liters ? Math.max(Math.floor(liters / p.liters), want - need) : counts[p.id] || 0;
        const pending = state.cart.filter((row) => row.product === p.id).reduce((n, r) => n + r.qty, 0);
        return { p, have, want, need, buy: Math.max(0, need - pending), pending };
      });
    const tasks = supply.weeks[week - 1].tasks;
    const complete = rows.filter((r) => !r.need).length + tasks.filter((t) => state.done[t.id]).length;
    return { rows, tasks, complete, total: tasks.length + rows.length };
  }
  const uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 10);
  function addPlan(state, week, market, selected = null) {
    let count = 0;
    for (const { p, buy } of plan(state, week).rows) {
      if (!buy || (selected && !selected.includes(p.id))) continue;
      const row = state.cart.find((r) => r.market === market && r.product === p.id && !r.checked);
      if (row) row.qty += buy;
      else
        state.cart.push({
          id: uid(),
          product: p.id,
          name: p.name,
          unit: p.unit,
          pack: p.pack,
          qty: buy,
          market,
          checked: false,
        });
      count++;
    }
    return count;
  }
  function addIngredients(state, recipe, servings, indices, market) {
    for (const i of indices) {
      const { name, unit, amount } = recipe.ingredients[i];
      const row = state.cart.find(
        (r) => !r.product && !r.bbk && !r.checked && r.name === name && r.unit === unit && r.market === market
      );
      if (row) {
        row.qty = Number((row.qty + amount * servings).toFixed(3));
        // A price for a whole ingredient line no longer applies when its quantity changes.
        for (const m of Object.keys(markets)) delete state.prices[m + '|' + row.id];
      } else state.cart.push({ id: uid(), name, unit, qty: amount * servings, market, checked: false });
    }
  }
  // Keep suggestions separate from the mandatory four-week basket. Only an
  // explicit addition writes to stock or cart. Existing household rows stay intact.
  const normalize = value => String(value || '').trim().toLowerCase().replace(/\s+/g, ' ');
  const rounded = value => Number(value.toFixed(3));
  function bbkStatus(state, item) {
    const entry = bbkItems.get(item.id);
    if (!entry) return { have: 0, pending: 0 };
    const today = localDate();
    const have = state.stock.reduce((total, row) => {
      if (row.recipe || expired(row, today)) return total;
      const matches = entry.product ? row.product === entry.product :
        !row.product && entry.category === row.category &&
        normalize(row.name) === normalize(entry.name) && normalize(row.unit) === normalize(entry.unit);
      return matches ? total + row.qty : total;
    }, 0);
    const pending = state.cart.reduce((total, row) => {
      const matches = entry.product ? row.product === entry.product : row.bbk === entry.id;
      return matches ? total + row.qty : total;
    }, 0);
    return { have: rounded(have), pending: rounded(pending) };
  }
  function bbkWater(state, days) {
    if (days !== 3 && days !== 10) throw new RangeError('Als Etappe 3 oder 10 Tage wählen.');
    const goal = 2 * state.people * days;
    const have = rounded(summary(state).liters);
    const perBottle = products.water.liters;
    const pending = rounded(state.cart.reduce((n, r) => n + (r.product === 'water' ? r.qty * perBottle : 0), 0));
    const missing = rounded(Math.max(0, goal - have));
    return { goal, have, pending, missing, buy: Math.max(0, Math.ceil((missing - pending) / perBottle - 1e-8)) };
  }
  function bbkStock(entry, qty, date) {
    const base = { id: uid(), qty, date, place: 'Regal' };
    if (entry.product) return { ...base, product: entry.product };
    // Unknown food must never contribute guessed energy to the emergency plan.
    return { ...base, name: entry.name, unit: entry.unit, category: entry.category,
      place: entry.category === 'Essen' ? 'Kochvorrat' : 'Regal', kcal: 0, liters: 0 };
  }
  function addBbk(state, item, qty, destination, market = state.market, date = '') {
    const entry = bbkItems.get(item?.id);
    if (!entry || !['cart', 'stock'].includes(destination) || state[destination].length >= 5000 ||
        !Object.hasOwn(markets, market) || !Number.isFinite(qty) || qty < 0.001 || qty > 99999 ||
        qty !== rounded(qty) || (entry.product && !Number.isInteger(qty)) ||
        typeof date !== 'string' || (date && (!/^\d{4}-\d\d-\d\d$/.test(date) || offset(date, 0) !== date))) return false;
    if (destination === 'stock') {
      state.stock.push(bbkStock(entry, qty, date));
    } else {
      const product = products[entry.product];
      const link = product ? { product: product.id, pack: product.pack } : { bbk: entry.id };
      state.cart.push({ id: uid(), ...link, name: entry.name, unit: entry.unit, qty, date, market, checked: false });
    }
    return true;
  }
  function checkout(state, filter) {
    let archived = 0,
      ingredients = 0;
    state.cart = state.cart.filter((r) => {
      if (!r.checked || (filter !== 'Alle' && r.market !== filter)) return true;
      if (r.product) {
        state.stock.push({ id: uid(), product: r.product, qty: r.qty, date: r.date || '', place: 'Regal' });
        archived++;
      } else if (r.bbk) {
        const entry = bbkItems.get(r.bbk);
        // A missing or newer catalogue must not turn a planned purchase into
        // an unrelated item or silently erase it during checkout.
        if (!entry || entry.product || entry.unit !== r.unit || entry.name !== r.name) return true;
        state.stock.push(bbkStock(entry, r.qty, r.date || ''));
        archived++;
      } else ingredients++;
      return false;
    });
    return { archived, ingredients };
  }
  const api = {
    products,
    markets,
    localDate,
    offset,
    fresh,
    currentWeek,
    expired,
    summary,
    plan,
    uid,
    addPlan,
    addIngredients,
    bbkStatus,
    bbkWater,
    addBbk,
    checkout,
  };
  if (typeof module !== 'undefined') module.exports = api;
  else root.Model = api;
})(typeof window === 'undefined' ? globalThis : window);
