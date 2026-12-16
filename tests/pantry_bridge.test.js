const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const model = require('../mobile/assets/pantry/model.js');

const assets = path.resolve(__dirname, '../mobile/assets/pantry');
const html = fs.readFileSync(path.join(assets, 'index.html'), 'utf8');
// Run the actual deferred scripts in document order, in a fresh WebView per profile.
const scripts = Array.from(html.matchAll(/<script\b[^>]*\bsrc="([^"]+)"/g), ([, name]) =>
  new vm.Script(fs.readFileSync(path.join(assets, name), 'utf8'), { filename: name })
);
const storageKey = 'rescue27.v1';

function browserStorage(initial) {
  const entries = new Map(initial === undefined ? [] : [[storageKey, initial]]);
  const accesses = [];
  return {
    entries,
    accesses,
    api: {
      getItem(key) {
        accesses.push(['read', key]);
        return entries.get(key) ?? null;
      },
      setItem(key, value) {
        accesses.push(['write', key]);
        entries.set(key, String(value));
      },
    },
  };
}

function element() {
  return {
    innerHTML: '',
    textContent: '',
    get children() { return /<[a-z]/i.test(this.innerHTML) ? [{}] : []; },
    addEventListener() {},
    querySelector() { return null; },
    querySelectorAll() { return []; },
    classList: { add() {}, remove() {} },
    showModal() { this.open = true; },
    close() { this.open = false; },
  };
}

function load({ storage, embedded = true, failSave = false }) {
  const nodes = { main: element(), nav: element(), sheet: element(), notice: element() };
  const handlers = {};
  const messages = [];
  const document = {
    body: element(),
    querySelector: (selector) => nodes[selector.slice(1)] ?? null,
    getElementById: (id) => nodes[id] ?? null,
    addEventListener(type, handler) { (handlers[type] ??= []).push(handler); },
  };
  const context = vm.createContext({
    document,
    scrollY: 0,
    scrollTo() {},
    setInterval() {},
    setTimeout() {},
    clearTimeout() {},
  });
  context.window = context;
  // Count even a property lookup: the app catches storage exceptions internally.
  Object.defineProperty(context, 'localStorage', {
    get() {
      storage.accesses.push(['lookup']);
      return storage.api;
    },
  });
  if (embedded) {
    context.RescueStore = {
      postMessage(raw) {
        if (failSave) throw new Error('native storage unavailable');
        messages.push(raw);
      },
    };
  }
  for (const script of scripts) script.runInContext(context);
  return {
    ...nodes, messages, context,
    start(snapshot, page) {
      // Flutter injects a JSON literal, never a reference to the host's data.
      const call = 'window.startPantry(' + JSON.stringify(snapshot) + ',' + JSON.stringify(page) + ')';
      assert.equal(vm.runInContext(call, context), true);
      assert.equal(context.startPantry, undefined, 'a loaded WebView cannot accept another profile');
    },
    click(action, id = '') {
      const source = nodes.sheet.open ? nodes.sheet.innerHTML : nodes.main.innerHTML + nodes.nav.innerHTML;
      assert.ok(source.includes('data-action="' + action + '" data-id="' + id + '"'), action + ' ' + id);
      const button = { dataset: { action, id } };
      for (const handler of handlers.click) handler({ target: { closest: () => button } });
    },
  };
}

function household(name, people, qty) {
  return {
    ...model.fresh(), people, days: 7, market: 'NP',
    stock: [{ id: 'batch', name, category: 'Essen', place: 'Regal', unit: 'Dosen', qty, kcal: 400 }],
    cart: [{ id: 'item', market: 'NP', name, unit: 'kg', qty: 1, checked: false }],
    favorites: ['paprika'], servings: { paprika: 6 }, prices: { 'NP|item': 3.45 },
  };
}

test('embedded pantry waits for the profile and saves a fresh household only on the first edit', () => {
  const storage = browserStorage(JSON.stringify(household('Browserbestand', 8, 24)));
  const ui = load({ storage });
  assert.equal(ui.main.innerHTML, '');
  assert.equal(ui.nav.innerHTML, '');
  assert.deepEqual(ui.messages, []);
  ui.start(null, 'home');
  assert.match(ui.main.innerHTML, /Mein Haushalt/);
  assert.match(ui.main.innerHTML, /2 Personen/);
  assert.match(ui.main.innerHTML, /0 \/ 56 l/);
  assert.deepEqual(ui.messages, []);
  ui.click('plan');
  const task = ui.context.SUPPLIES.weeks[0].tasks[0].id;
  ui.click('task', task);
  assert.equal(ui.messages.length, 1);
  assert.equal(typeof ui.messages[0], 'string');
  const saved = JSON.parse(ui.messages[0]);
  assert.deepEqual(saved, { ...model.fresh(), start: saved.start, done: { [task]: true } });
  assert.match(saved.start, /^\d{4}-\d{2}-\d{2}$/);
  assert.deepEqual(storage.accesses, []);
});

test('native snapshots round-trip independently across two profiles sharing a browser origin', () => {
  const legacy = JSON.stringify(household('Browserbestand', 8, 24));
  const storage = browserStorage(legacy);
  const alice = household('Äpfel & Birnen', 3, 5);
  const ben = household('Bohneneintopf', 1, 2);
  const a = load({ storage });
  a.start(alice, 'stock');
  assert.match(a.main.innerHTML, /Äpfel &amp; Birnen/);
  assert.match(a.main.innerHTML, /5 Dosen/);
  assert.deepEqual(a.messages, []);
  a.click('editStock', 'batch');
  a.click('consume', 'batch');
  const savedA = JSON.parse(a.messages[0]);
  assert.deepEqual(savedA, { ...alice, stock: [{ ...alice.stock[0], qty: 4 }] });

  const b = load({ storage });
  b.start(ben, 'shop');
  assert.match(b.main.innerHTML, /Bohneneintopf/);
  assert.doesNotMatch(b.main.innerHTML, /Äpfel|Browserbestand/);
  assert.deepEqual(b.messages, []);
  b.click('checkBuy', 'item');
  const savedB = JSON.parse(b.messages[0]);
  assert.deepEqual(savedB, { ...ben, cart: [{ ...ben.cart[0], checked: true }] });
  assert.equal(a.messages.length, 1);
  assert.equal(b.messages.length, 1);

  const again = load({ storage });
  again.start(savedA, 'stock');
  assert.match(again.main.innerHTML, /4 Dosen/);
  assert.doesNotMatch(again.main.innerHTML, /Bohneneintopf|Browserbestand/);
  again.click('tab', 'shop');
  assert.match(again.main.innerHTML, /0 von 1 abgehakt/);
  assert.deepEqual(again.messages, []);
  assert.deepEqual(storage.accesses, []);
  assert.equal(storage.entries.get(storageKey), legacy);
});

test('embedded deep links render supported pages and fall back safely for unknown pages', () => {
  const storage = browserStorage();
  for (const [page, heading] of [
    ['plan', /4-Wochen-Plan/], ['recipes', />Rezepte<\/h1>/], ['guide', />Sicher aufbewahren<\/h1>/],
    ['constructor', /Mein Haushalt/],
  ]) {
    const ui = load({ storage });
    ui.start(null, page);
    assert.match(ui.main.innerHTML, heading);
    assert.equal(ui.context.rescueBack(), page !== 'constructor');
    assert.match(ui.main.innerHTML, /Mein Haushalt/);
    assert.deepEqual(ui.messages, []);
  }
  assert.deepEqual(storage.accesses, []);
});

test('a failed native save never falls back to browser storage', () => {
  const storage = browserStorage();
  const ui = load({ storage, failSave: true });
  ui.start(null, 'plan');
  ui.click('task', ui.context.SUPPLIES.weeks[0].tasks[0].id);
  assert.match(ui.notice.textContent, /Speicher nicht verfügbar/);
  assert.deepEqual(storage.accesses, []);
});

test('all native pantry keys resolve offline, without saving or reinjecting household data', () => {
  const storage = browserStorage();
  const ui = load({storage});
  assert.equal(ui.context.jumpPantry, undefined);
  ui.start(household('Eigene Nudeln', 3, 5), 'home');
  const targets = vm.runInContext('[...pantryTargets.keys(),"calendar","cook"]',ui.context);
  assert.ok(targets.length >= 70);
  for (const key of targets) {
    assert.equal(ui.context.jumpPantry(key),true,key);
    assert.ok(ui.main.children.length,key);
    if (ui.sheet.open) assert.equal(ui.context.rescueBack(),true,key);
    assert.equal(ui.context.rescueBack(),key!=='home',key);
    assert.match(ui.main.innerHTML,/Mein Haushalt/,key);
  }
  for (const key of ['constructor','__proto__','confirmCheckout','newCook','recipe:bad','calendar5']) {
    assert.equal(ui.context.jumpPantry(key),false,key);
  }
  assert.deepEqual(ui.messages,[]);
  assert.deepEqual(storage.accesses,[]);
});

test('cold starts and in-place jumps preserve the right step, drafts and filters', () => {
  const ui=load({storage:browserStorage()});
  const data=household('Nudeln',3,5);
  data.cook = {id:'paprika',qty:6,index:2};
  ui.start(data,'cook');
  assert.match(ui.main.innerHTML,/Schritt 3 von/);
  assert.equal(ui.context.jumpPantry('week4'),true);
  assert.match(ui.main.innerHTML,/class="on" data-action="week" data-id="4"/);
  ui.context.jumpPantry('own');
  assert.match(ui.main.innerHTML,/Eigene Artikel/);
  assert.match(ui.main.innerHTML,/Nudeln/);
  ui.context.jumpPantry('custom');
  assert.equal(ui.context.pantryHasDraft(),true);
  const form=ui.sheet.innerHTML;
  assert.equal(ui.context.jumpPantry('food'),false);
  assert.equal(ui.sheet.innerHTML,form);
  assert.equal(ui.context.rescueBack(),true);
  assert.equal(ui.context.pantryHasDraft(),false);
  ui.context.rescueBack();
  assert.match(ui.main.innerHTML,/Eigene Artikel/);
  ui.context.rescueBack();
  assert.match(ui.main.innerHTML,/class="on" data-action="week" data-id="4"/);
  ui.context.rescueBack();
  assert.match(ui.main.innerHTML,/Schritt 3 von/);
  assert.deepEqual(ui.messages,[]);
});

test('standalone mode loads the original browser key, persists edits and restores them on reload', () => {
  const legacy = household('Kartoffelsuppe', 4, 3);
  const storage = browserStorage(JSON.stringify(legacy));
  const ui = load({ storage, embedded: false });
  assert.equal(ui.context.startPantry, undefined);
  assert.match(ui.main.innerHTML, /4 Personen/);
  assert.match(ui.main.innerHTML, /aria-label="rescue27"/);
  ui.click('tab', 'stock');
  ui.click('editStock', 'batch');
  ui.click('consume', 'batch');
  assert.deepEqual(JSON.parse(storage.entries.get(storageKey)), {
    ...legacy, stock: [{ ...legacy.stock[0], qty: 2 }],
  });
  const again = load({ storage, embedded: false });
  again.click('tab', 'stock');
  assert.match(again.main.innerHTML, /Kartoffelsuppe/);
  assert.match(again.main.innerHTML, /2 Dosen/);
  assert.ok(storage.accesses.some(([op, key]) => op === 'read' && key === storageKey));
  assert.ok(storage.accesses.some(([op, key]) => op === 'write' && key === storageKey));
  assert.deepEqual([...storage.entries.keys()], [storageKey]);
});

test('unreadable standalone storage is reported without replacing the original data', () => {
  const storage = browserStorage('{incomplete');
  const ui = load({ storage, embedded: false });
  assert.match(ui.notice.textContent, /nicht lesbar/);
  assert.equal(storage.entries.get(storageKey), '{incomplete');
  assert.ok(!storage.accesses.some(([op]) => op === 'write'));
});

test('Barcode opens a private draft, escapes the response and persists only after confirmation', () => {
  const ui=load({storage:browserStorage()});
  ui.context.rescueCanScan=true;
  ui.start(null,'stock');
  assert.equal(ui.context.rescueProduct({barcode:'xyz'}),false);
  assert.equal(ui.context.rescueProduct({barcode:'3017624010701',found:true,source:'Open Food Facts · ODbL',
    name:'Aufstrich <img>',brand:'Beispiel',quantity:400,unit:'g',kcal100:539}),true);
  assert.equal(ui.messages.length,0);
  assert.match(ui.sheet.innerHTML,/2156/);
  assert.match(ui.sheet.innerHTML,/400 g/);
  assert.match(ui.sheet.innerHTML,/Kochvorrat" selected/);
  assert.match(ui.sheet.innerHTML,/Kochvorrat oder ungeprüft/);
  assert.doesNotMatch(ui.sheet.innerHTML,/Muss gekocht werden/);
  assert.doesNotMatch(ui.sheet.innerHTML,/<img>/);
  vm.runInContext("forms.stock({barcode:'3017624010701',name:'Aufstrich',category:'Essen',qty:'1.5',unit:'400 g',place:'Regal',kcal:'2156'},'')",ui.context);
  const saved=JSON.parse(ui.messages.at(-1));
  assert.equal(saved.stock[0].barcode,'3017624010701');
  assert.equal(saved.stock[0].qty,1.5);
  assert.equal(saved.stock[0].unit,'400 g');
  const again=load({storage:browserStorage()});
  again.start(saved,'stock');
  assert.equal(again.context.rescueProduct({found:false,barcode:'3017624010701'}),true);
  assert.match(again.sheet.innerHTML,/Aufstrich/);
  assert.match(again.sheet.innerHTML,/400 g/);
  assert.equal(again.messages.length,0);
});

test('BBK selection in the embedded pantry survives a restart and checkout only books the chosen rows', () => {
  const ui = load({storage: browserStorage()});
  ui.start(null, 'stock');
  ui.click('bbk');
  assert.match(ui.main.innerHTML, /BBK-Empfehlungen/);
  const items = ui.context.BBK_DATA.groups.flatMap(g => g.items);
  const water = items.find(row => row.product === 'water');
  const hygiene = items.find(row => row.category === 'Hygiene' && !row.product);
  assert.equal(ui.messages.length, 0);
  ui.context.ids = [water.id, hygiene.id];
  vm.runInContext(`
    view.chosen = new Set(ids);
    actions.bbkAdd('cart')
  `, ui.context);
  assert.equal(ui.messages.length,0);
  assert.equal(ui.sheet.open,true);
  vm.runInContext(`
    forms.bbk({market:'NP'}, 'cart', {getAll(key){return key==='items'? ids : ['4','2'];}})
  `, ui.context);
  const first = JSON.parse(ui.messages.at(-1));
  assert.equal(first.stock.length, 0);
  assert.equal(first.cart.length, 2);
  assert.equal(first.cart[1].bbk, hygiene.id);
  const resumed = load({storage:browserStorage()});
  resumed.start(first, 'shop');
  resumed.click('checkBuy', first.cart[1].id);
  resumed.click('checkout');
  resumed.click('confirmCheckout');
  const saved = JSON.parse(resumed.messages.at(-1));
  assert.equal(saved.cart.length, 1);
  assert.equal(saved.cart[0].product, 'water');
  assert.equal(saved.stock.length, 1);
  assert.equal(saved.stock[0].name, hygiene.name);
  assert.equal(saved.stock[0].qty, 2);
  assert.equal(saved.stock[0].category, 'Hygiene');
  assert.equal(model.summary(saved).liters, 0);
});
