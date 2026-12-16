// Run with playwright-core and Chromium. Uses the Flutter bridge in an offline context.
const {chromium}=require('playwright-core');
const assert=require('node:assert/strict');
const {resolve}=require('node:path');
const {pathToFileURL}=require('node:url');
const M=require('../mobile/assets/pantry/model.js');
async function navigationTest(){
  const browser=await chromium.launch();
  try {
    const errors=[];
    const page=await browser.newPage({viewport:{width:320,height:780},isMobile:true,hasTouch:true,offline:true});
    page.setDefaultTimeout(4000);
    page.on('pageerror',err=>errors.push(err.message));
    await page.addInitScript(()=>{
      window.saved=[];
      window.RescueStore={postMessage:s=>window.saved.push(s)};
    });
    const data=M.fresh();
    data.stock.push({id:'mine',product:'water',qty:3,date:'',place:'Regal'});
    data.cart.push({id:'bottle',product:'water',name:'Trinkwasser',qty:4,unit:'Flaschen',pack:'1,5 l',market:'NP',checked:true});
    const start=async pageId=>{
      await page.goto(pathToFileURL(resolve(__dirname,'../mobile/assets/pantry/index.html')).href);
      await page.evaluate(([state,id])=>window.startPantry(state,id),[data,pageId]);
    };
    const tap=(name,id)=>page.locator(`[data-action="${name}"]${id==null?'':`[data-id="${id}"]`}`).first().tap();
    const back=()=>page.evaluate(()=>window.rescueBack());
    const verify=async()=>{
      assert.deepEqual(errors,[]);
      assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),320);
      assert.equal(await page.evaluate(()=>window.saved.length),0);
    };
    await start('home');
    await tap('stat','water');
    assert.equal(await page.locator('.chip.on').innerText(),'Wasser');
    await page.fill('#query','Trink');
    await tap('calculations');
    await back();
    assert.equal(await page.inputValue('#query'),'Trink');
    await verify();
    await back();
    await tap('addStock');
    await tap('product','water');
    await back();
    assert.equal(await page.locator('#sheetTitle').innerText(),'Vorrat hinzufügen');
    await back();
    await tap('calendar');
    await tap('cookingSummary');
    await tap('showWeek','2');
    await tap('openDinner','7');
    await tap('ingredientInfo','0');
    await tap('singleIngredient');
    assert.equal(await page.locator('#sheet [name=items]:checked').count(),1);
    await back();
    await tap('findStock');
    assert.ok(await page.inputValue('#query'));
    await back();
    await verify();
    await tap('portionDialog');
    await back();
    await back();
    assert.match(await page.locator('.sectionhead').innerText(),/Woche 2/);
    await start('bbk');
    await page.fill('#bbk-query','Trinkwasser');
    await page.locator('[name=bbkSelect][value=water]').check();
    await tap('bbkStock','water');
    assert.equal(await page.locator('[data-action=editStock]').count(),1);
    await back();
    assert.equal(await page.locator('[value=water][name=bbkSelect]').isChecked(),true);
    await tap('bbkCart','water');
    assert.equal(await page.locator('[data-action=checkout]').count(),0);
    await tap('cartDetails');
    await tap('showCart','missing');
    await verify();
    await back();await back();
    assert.equal(await page.inputValue('#bbk-query'),'Trinkwasser');
    await start('gear');
    await tap('stockCategory','Hygiene');
    assert.equal(await page.locator('.chip.on').innerText(),'Hygiene');
    await tap('guide');
    await tap('guideJump','2');
    assert.match(await page.locator('.prose details[open] summary').innerText(),/Botulismus/);
    await verify();
    console.log('OK · Verlinkte Ansichten, Filter, BBK-Auswahl, Zurück und unveränderter Haushalt');
  } finally { await browser.close(); }
}
navigationTest().catch(error=>{console.error(error);process.exitCode=1;});
