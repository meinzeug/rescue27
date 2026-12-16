// Run from the project root with `node tests/ui.cjs`. Requires playwright-core
// and its Chromium binary. No server, network, existing profile or seeded data.
const { chromium } = require('playwright-core');
const assert = require('node:assert/strict');
const { resolve } = require('node:path');
const { pathToFileURL } = require('node:url');

const startURL = pathToFileURL(resolve(__dirname, '../mobile/assets/pantry/index.html')).href;
const clean = (text) => text.replace(/\s+/g, ' ').trim();

async function exercise(context) {
  const errors = [];
  let page;
  const find = (css) => page.locator(css);
  const action = (name, id) => find(`[data-action="${name}"]${id == null ? '' : `[data-id="${id}"]`}`);
  const hit = (name, id) => action(name, id).tap();
  const tab = (id) => hit('tab', id);
  const field = (name) => find(`dialog[open] [name="${name}"]`);
  const submit = () => find('dialog[open] [type=submit]').tap();
  const stock = (name) => action('editStock').filter({ hasText: name });
  const buy = (name) => action('editBuy').filter({ hasText: name });
  const check = (name) => page.getByRole('button', { name: name + ' abhaken', exact: true });
  const see = async (target, pattern) => assert.match(clean(await target.innerText()), pattern);
  const reopen = async () => {
    if (page) await page.close();
    page = await context.newPage();
    page.setDefaultTimeout(25000);
    page.on('pageerror', (e) => errors.push(e.message));
    page.on('console', (m) => {
      if (m.type() === 'error') errors.push(m.text());
    });
    await page.goto(startURL);
    await find('#main h1').first().waitFor();
    assert.deepEqual(errors, []);
  };
  await reopen();
  await see(find('.count'), /0\s*von 14 Tagen/);
  await page.getByRole('button', { name: 'Einstellungen', exact: true }).tap();
  await find('[name=people]').selectOption('3');
  await find('[name=market]').selectOption('Netto');
  await find('[data-form=settings] [type=submit]').tap();
  await see(action('stat', 'water'), /0 \/ 84 l/);

  // Register one dated batch, edit it and consume one bottle.
  await hit('addStock');
  await hit('product', 'water');
  await field('qty').fill('3');
  await field('date').fill('2099-12-31');
  await submit();
  await see(action('stat', 'water'), /4,5 \/ 84 l/);
  await tab('stock');
  await see(stock('Trinkwasser'), /3 Flaschen.*31\.12\.2099/);
  await stock('Trinkwasser').tap();
  await field('qty').fill('5');
  await submit();
  await see(stock('Trinkwasser'), /5 Flaschen/);
  await stock('Trinkwasser').tap();
  await hit('consume');
  await see(stock('Trinkwasser'), /4 Flaschen/);
  await action('addStock').first().tap();
  await hit('product', 'oats');
  await field('qty').fill('4');
  await submit();
  await see(find('.stockbanner'), /1 Tag\s*ohne Strom/);
  console.log('OK · Haushalt, Vorrat, Änderung, Entnahme und Reichweite');

  // Three people need 14 bottles by week one and 28 by week two.
  // Four are on the shelf. Split the remaining purchases between two markets.
  await tab('plan');
  await hit('task', 'space');
  await see(action('product', 'water'), /4 \/ 14/);
  await hit('planCart', 1);
  assert.equal(await field('market').inputValue(), 'Netto');
  await field('market').selectOption('NP');
  await submit();
  await see(buy('Trinkwasser'), /10 Flaschen.*NP/);
  assert.equal(await buy('Haferflocken').count(), 0);
  await tab('plan');
  assert.equal(await action('planCart').count(), 0);
  await find('.segments [data-id="2"]').tap();
  await hit('planCart', 2);
  await field('market').selectOption('Kaufland');
  await submit();
  await see(buy('Trinkwasser'), /14 Flaschen.*Kaufland/);
  await check('Trinkwasser').tap();
  await hit('market', 'NP');
  await buy('Trinkwasser').tap();
  await field('qty').fill('2');
  await field('price').fill('0.39');
  await field('date').fill('2098-10-19');
  await submit();
  await see(find('.shopstats'), /0,78 €/);
  await check('Trinkwasser').tap();
  await hit('checkout');
  await hit('confirmCheckout');
  assert.equal(await buy('Trinkwasser').count(), 0);
  assert.ok((await action('editBuy').count()) > 0);
  await hit('market', 'Kaufland');
  assert.equal(await check('Trinkwasser').getAttribute('aria-pressed'), 'true');
  await buy('Trinkwasser').tap();
  assert.equal(await field('price').inputValue(), '');
  await see(find('#priceInputs'), /NP 0,39 €/);
  await hit('close');
  await tab('stock');
  assert.equal(await stock('Trinkwasser').count(), 2);
  await see(stock('Trinkwasser').first(), /2 Flaschen.*19\.10\.2098/);
  await tab('home');
  await see(action('stat', 'water'), /9 \/ 84 l/);
  console.log('OK · Zwei Planwochen, Marktwechsel, Preisvergleich und Teilkauf');

  // Scale a real recipe and omit an ingredient already at home.
  await tab('recipes');
  await hit('fav', 'paprika');
  await hit('recipe', 'paprika');
  await hit('servings', 1);
  await hit('servings', 1);
  await see(find('.batch'), /3 für heute · 5 extra/);
  await see(find('.ingredients'), /Langkornreis\s*320 g/);
  await hit('ingredients');
  await field('market').selectOption('Netto');
  await page.getByRole('checkbox', { name: /Salz/ }).uncheck();
  await submit();
  await see(buy('Langkornreis'), /320 g.*Netto/);
  assert.equal(await buy('Salz').count(), 0);
  const count = await action('checkBuy').count();
  assert.ok(count > 1);
  for (let i = 0; i < count; i++) await action('checkBuy').nth(i).tap();
  await hit('checkout');
  await hit('confirmCheckout');
  assert.equal(await action('editBuy').count(), 0);
  await tab('stock');
  assert.equal(await action('editStock').count(), 3);
  console.log('OK · Acht Portionen, ausgewählte Rezeptzutaten und Alltagseinkauf');

  // Close the entire page mid-cook. Only the app can persist and recover progress.
  await tab('recipes');
  await hit('filter', 'Favoriten');
  await hit('recipe', 'paprika');
  await hit('startCook', 'paprika');
  await see(find('.mini-recipe'), /8 Portionen/);
  await hit('nextStep');
  await hit('timer');
  await see(action('timer'), /Stoppen/);
  await hit('resetTimer');
  await see(find('#timerLabel'), /8:00/);
  await reopen();
  await see(action('resume'), /Gefüllte Paprika.*Schritt 2/);
  await hit('resume');
  for (let step = 2; step <= 5; step++) {
    await see(find('.overline'), new RegExp('Schritt ' + step + ' von 5', 'i'));
    await hit('nextStep');
  }
  assert.equal(await field('qty').inputValue(), '5');
  assert.deepEqual(await field('place').locator('option').allTextContents(), ['Gefrierfach', 'Kühlschrank']);
  await field('place').selectOption('Gefrierfach');
  await submit();
  await see(stock('Gefüllte Paprika'), /5 Portionen.*Gefrierfach.*Prüfen/);
  await see(find('.stockbanner'), /1 Tag\s*ohne Strom.*5 Portionen/);
  await reopen();
  assert.equal(await action('resume').count(), 0);
  await see(action('cooked'), /5 Portionen/);
  await see(action('stat', 'water'), /9 \/ 84 l/);
  await hit('cooked');
  assert.equal(await action('editStock').count(), 1);
  await see(stock('Gefüllte Paprika'), /5 Portionen.*Gefrierfach/);
  await tab('plan');
  assert.equal(await action('task', 'space').getAttribute('aria-pressed'), 'true');
  await tab('shop');
  await hit('market', 'Kaufland');
  assert.equal(await check('Trinkwasser').getAttribute('aria-pressed'), 'true');
  assert.deepEqual(errors, []);
  console.log('OK · Timer, Neustart im Kochmodus, Gefrierfach und dauerhaft gespeicherte Daten');

  await tab('plan');
  await action('calendar').first().tap();
  await see(find('.banner'), /84 Extraportionen/);
  await hit('setExtras');
  await field('extra').fill('4');
  await submit();
  await see(find('.banner'), /112 Extraportionen/);
  await hit('editDinner', 1);
  await field('dish').selectOption('');
  await submit();
  await see(find('.banner'), /108 Extraportionen/);
  await see(find('.sectionhead'), /24 extra/);
  await hit('openDinner', 0);
  await see(find('.batch'), /3 für heute · 4 extra/);
  await hit('servings', 1);
  await hit('back');
  await see(find('.banner'), /109 Extraportionen/);
  await hit('weeklyCart', 1);
  await field('market').selectOption('Netto');
  await submit();
  await see(buy('Langkornreis'), /320 g.*Netto/);
  assert.equal(await buy('Berglinsen').count(), 0);
  await reopen();
  await tab('plan');
  await action('calendar').first().tap();
  await see(find('.banner'), /109 Extraportionen/);
  await hit('menuWeek', 4);
  await see(find('.sectionhead'), /28 extra/);
  console.log('OK · Vier Wochen Kochkalender, freier Abend, Portionen und Wochenzutaten');
  for (const width of [320, 360, 412, 640]) {
    await page.setViewportSize({ width, height: 760 });
    for (const nav of ['home', 'recipes', 'plan', 'stock', 'shop']) {
      await tab(nav);
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
      const overlaps = await page
        .locator('.chip')
        .evaluateAll((nodes) => nodes.some((n) => n.scrollWidth > n.clientWidth + 1));
      assert.ok(!overlaps, nav + ' overlaps on ' + width);
    }
  }
  assert.deepEqual(errors, []);
  console.log('OK · 20 mobile Layouts, keine Seitenüberbreite oder überlappenden Filter');
}

(async () => {
  const browser = await chromium.launch();
  try {
    const context = await browser.newContext({
      viewport: { width: 393, height: 851 },
      isMobile: true,
      hasTouch: true,
      locale: 'de-DE',
      timezoneId: 'Europe/Berlin',
      offline: true,
    });
    await exercise(context);
  } finally {
    await browser.close();
  }
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
