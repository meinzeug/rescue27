'use strict';
// Run with node tests/dashboard_navigation.cjs and playwright-core. Set CHROME_BIN
// if Chromium is not in the Playwright cache or a standard Linux location.
// The dashboard assets are unmodified. All HTTP requests stay inside Playwright.
const fs=require('node:fs');
const {join,resolve}=require('node:path');
const assert=require('node:assert/strict');
const {chromium}=require('playwright-core');
const M=require('../mobile/assets/pantry/model');
const base='https://dashboard.test';
const root=resolve(__dirname,'..');

function fixtures() {
  const now=Date.now();
  const user={uid:'me',username:'demo',name:'Testhaushalt'};
  const friend={id:'two',uid:'two',name:'Haushalt B'};
  const device={id:'lamp',name:'Testlampe',category:'Licht',ownerId:'me',ownerName:user.name,
    number:'1',version:1,share:1,note:'',place:'',loaned:false};
  const source=(id,kind,rows)=>({id,kind,rows,lastSuccess:now,stale:false,
    name:'Testquelle '+id,url:base+'/test-source',coverage:'Lokale Testdaten'});
  const de={code:'DE',country:'Deutschland',date:M.localDate(),detail:'Testwert',url:base+'/test-source'};
  const pantry=M.fresh();
  pantry.stock.push({id:'water1',product:'water',qty:4,place:'Regal',date:''},
    {id:'torch1',product:'torch',qty:1,place:'Regal',date:''});
  return {
    pantry,user,version:1,
    familyGet:{groups:[{me:'home',id:'local-group',owner:true,name:'Testverbund',members:[
      {id:'home',label:'Daheim',categories:[],customIds:[]},
      {id:'private',label:'Privat',categories:[]},
      {id:'other',label:'Zweiter Haushalt',categories:['Wasser'],summary:{
        liters:5,people:1,days:10,counts:{water:3},pending:{water:2},updatedAt:now}}
    ]}]},
    profile:{id:user.uid,name:user.name,depth:2,share:1,friends:[friend],blocked:[]},
    friends:{friends:[friend]},detail:device,search:{items:[device],cursor:null,incomplete:false},
    loans:{items:[{...device,id:'loan',name:'Testgerät',loaned:true,borrowerId:friend.id,borrowerName:friend.name}],
      requests:[{...friend,id:device.id,deviceId:device.id,deviceName:device.name,ownerId:user.uid,version:1,message:'Testanfrage'}],incomplete:false},
    teamGet:{uid:user.uid,invites:[],friends:[friend],team:{id:'local-team',role:'Leitung',name:'Testgruppe',
      members:[{uid:user.uid,name:user.name,role:'Leitung'},{...friend,role:'Lage'}],pending:[],
      tasks:[{id:'one',title:'Vorräte prüfen',uid:user.uid,status:'Offen',due:now+86400000,note:'Testaufgabe',version:1}],
      notes:[{id:'entry',at:now,name:user.name,text:'Testeintrag'}]}},
    energy:{checkedAt:now,intervalSeconds:120,sources:[
      source('grid','power',[{...de,title:'Testausfall',count:1}]),
      source('storage','storage',[{...de,title:'Speichertest',percent:45},
        {...de,code:'EU',country:'Europäische Union',title:'EU-Test',percent:50}]),
      source('gas','gas',[{...de,title:'Testbericht'}]),source('bnetza','news',[{...de,title:'Testmeldung'}])]}
  };
}

async function navigationTest() {
  const executablePath=process.env.CHROME_BIN || ['/usr/bin/google-chrome','/usr/bin/chromium',
    '/usr/bin/chromium-browser',chromium.executablePath()].find(f=>fs.existsSync(f));
  const browser=await chromium.launch({executablePath,args:['--disable-background-networking','--disable-sync']});
  try {
    const page=await browser.newPage({viewport:{width:360,height:800},serviceWorkers:'block'});
    page.setDefaultTimeout(10000);
    const errors=[], data=fixtures();
    let signedIn=true, manualCount=0, refreshResponse='performed';
    page.on('pageerror',e=>errors.push(e.message));
    await page.route('**/*',async route=>{
      const request=route.request(), url=new URL(request.url()), path=url.pathname;
      if(url.origin!==base) return route.abort();
      if(path.startsWith('/api/')){
        if(path==='/api/session')return route.fulfill(signedIn ? {json:{user:data.user}} :
          {status:401,json:{error:{code:'unauthenticated'}}});
        if(path==='/api/auth/google/config')return route.fulfill({json:{clientId:null}});
        if(path==='/api/logout'){signedIn=false;return route.fulfill({json:{ok:true}});}
        if(path==='/api/login'){signedIn=true;return route.fulfill({json:{user:data.user}});}
        if(path==='/api/energy')return route.fulfill({json:data.energy});
        if(path==='/api/energy/refresh'){
          manualCount++;
          assert.equal(request.method(),'POST');
          assert.equal(request.headers()['x-rescue-client'],'web');
          assert.deepEqual(request.postDataJSON(),{});
          if(refreshResponse==='failed')return route.fulfill({status:503,json:{error:{code:'unavailable'}}});
          const sources=data.energy.sources.map(s=>({...s,stale:s.kind==='news',
            rows:s.rows.map(r=>({...r,title:s.kind==='power'?'Frischer Testausfall':r.title}))}));
          return route.fulfill({json:{...data.energy,checkedAt:Date.now(),sources,refreshStatus:refreshResponse}});
        }
        const body=request.postDataJSON() || {};
        if(path==='/api/rescue' && ['pantryGet','pantryPut'].includes(body.action)){
          if(body.action==='pantryPut'){
            if(body.baseVersion!==data.version) return route.fulfill({status:409,json:{error:{code:'aborted'}}});
            data.pantry=body.state;
            data.version++;
          }
          return route.fulfill({json:{version:data.version,state:data.pantry,updatedAt:Date.now()}});
        }
        if(path==='/api/rescue' && Object.hasOwn(data,body.action)) return route.fulfill({json:data[body.action]});
        errors.push('Unexpected request '+path+' '+body.action);
        return route.abort();
      }
      const filename=(path.startsWith('/pantry/') || path.startsWith('/handbook/') || path.startsWith('/fieldart/'))?join(root,'mobile/assets',path):
        join(root,'backend/dashboard',path==='/'?'index.html':path);
      return fs.existsSync(filename) ? route.fulfill({path:filename}) : route.abort();
    });
    const ready=()=>page.waitForFunction(()=>!document.body.hasAttribute('aria-busy'));
    const click=async selector=>{await page.locator(selector).first().click();await ready();};
    const act=(name,id)=>click(`[data-action="${name}"]${id===undefined?'':`[data-id="${id}"]`}`);
    const fit=async()=>{
      assert.deepEqual(errors,[]);
      assert.equal(await page.locator('#pageError').textContent(),'');
      assert.ok(await page.evaluate(()=>{
        const sheet=document.querySelector('#sheet[open]');
        return document.documentElement.scrollWidth<=innerWidth+1 && (!sheet || sheet.scrollWidth<=sheet.clientWidth+1);
      }),'Horizontal overflow at '+page.url());
    };
    const back=async selector=>{await page.goBack();await page.locator(selector).first().waitFor();await ready();};
    await page.goto(base+'/');
    const requestedHandbookFiles=[], requestedArt=[];
    page.on('request',req=>{
      const path=new URL(req.url()).pathname;
      if(path.startsWith('/handbook/')) requestedHandbookFiles.push(path);
      if(path.startsWith('/fieldart/')) requestedArt.push(path);
    });
    await act('navigate','handbook');
    await page.getByRole('heading',{name:'Nach Thema stöbern'}).waitFor();
    assert.equal(await page.locator('.handbook-tile').count(),6);
    assert.equal(await page.locator('.handbook-card').count(),0);
    assert.deepEqual(requestedHandbookFiles,[]);
    assert.deepEqual(requestedArt,[]);
    await page.getByRole('link',{name:/Wohnung & Alltag/}).click();
    await page.getByRole('link',{name:/Stromausfall.*10 Karten/}).waitFor();
    assert.deepEqual(requestedHandbookFiles,['/handbook/wohnung.json']);
    assert.equal(await page.locator('.handbook-topics .handbook-tile').count(),13);
    assert.equal(await page.locator('.handbook-card').count(),0);
    await page.getByRole('link',{name:/Stromausfall.*10 Karten/}).click();
    await page.locator('.handbook-card').first().waitFor();
    assert.equal(await page.locator('.handbook-card').count(),10);
    assert.equal(page.url(),base+'/#handbook?area=wohnung&topic=stromausfall');
    assert.equal(await page.evaluate(()=>document.activeElement?.textContent),'Stromausfall');
    assert.deepEqual(requestedArt,[]);
    const pictured=page.locator('[data-card=w44]');
    await pictured.locator('summary').click();
    await page.waitForFunction(()=>[...document.querySelectorAll('[data-card=w44] img')].length===3 &&
      [...document.querySelectorAll('[data-card=w44] img')].every(i=>i.complete&&i.naturalWidth>0));
    const images = await pictured.locator('.handbook-art img').evaluateAll(nodes=>nodes.map(img=>({
      sheet:new URL(img.src).pathname, fit:getComputedStyle(img).objectFit, alt:img.alt,
      row:[...img.parentElement.classList].find(name=>name.startsWith('art-row-')),
      col:[...img.parentElement.classList].find(name=>name.startsWith('art-col-')),
    })));
    assert.deepEqual(images,[
      {sheet:'/fieldart/tafel6.webp',fit:'contain',alt:'',row:'art-row-0',col:'art-col-2'},
      {sheet:'/fieldart/tafel3.webp',fit:'contain',alt:'',row:'art-row-0',col:'art-col-2'},
      {sheet:'/fieldart/tafel6.webp',fit:'contain',alt:'',row:'art-row-2',col:'art-col-2'},
    ]);
    assert.deepEqual([...new Set(requestedArt)].sort(),['/fieldart/tafel3.webp','/fieldart/tafel6.webp']);
    await pictured.locator('summary').click();
    const card=page.locator('.handbook-card').first();
    await card.locator('summary').click();
    assert.equal(await card.locator('ol li').count(),3);
    assert.match(await card.locator('a').getAttribute('href'),/^https:/);
    await page.goBack();
    await page.locator('.handbook-topics .handbook-tile').first().waitFor();
    assert.equal(page.url(),base+'/#handbook?area=wohnung');
    await page.getByRole('link',{name:/Alle Bereiche/}).click();
    await page.getByRole('link',{name:'Akute Situationen öffnen'}).click();
    await page.locator('.handbook-card').first().waitFor();
    assert.equal(await page.locator('.handbook-card').count(),22);
    assert.deepEqual([...requestedHandbookFiles].sort(),['/handbook/haus.json','/handbook/wildnis.json','/handbook/wohnung.json']);
    await page.getByRole('link',{name:/Alle Bereiche/}).click();
    await page.fill('[name=handbookSearch]','Stromausfall');
    await page.locator('.handbook-search-results .handbook-card').first().waitFor();
    assert.equal(page.url(),base+'/#handbook');
    await click('.handbook-search-results .handbook-more');
    assert.equal(await page.locator('.handbook-search-results .handbook-card').count(),48);
    assert.equal(await page.evaluate(()=>document.activeElement?.tagName),'SUMMARY');
    await page.fill('[name=handbookSearch]','keintreffer-r27-test');
    assert.match(await page.textContent('.handbook-count'),/Keine passenden Karten/);
    await fit();
    for(const width of [320,1280]){
      await page.setViewportSize({width,height:800});
      await page.goto(base+'/#handbook?area=wohnung&topic=stromausfall&card=w44');
      await page.locator('[data-card=w44][open] img').last().waitFor();
      assert.equal(await page.locator('[data-card=w44] img').count(),3);
      await fit();
      await page.goto(base+'/#handbook?area=kueche&topic=suppen-und-eintopfe');
      await page.getByRole('heading',{name:'Suppen und Eintöpfe'}).waitFor();
      await page.locator('.handbook-card summary').first().click();
      await fit();
      await act('quick');
      await page.fill('[name=destination]','Handbuch');
      await page.getByRole('button',{name:'Handbuch Handbuch',exact:true}).click();
      await page.getByRole('heading',{name:'Nach Thema stöbern'}).waitFor();
      assert.equal(page.url(),base+'/#handbook');
      await fit();
    }
    await page.setViewportSize({width:360,height:800});
    await act('navigate','pantry');
    await act('stockFocus','Wasser');
    assert.equal(await page.inputValue('[name=category]'),'Wasser');
    await fit();
    await act('refresh');
    assert.equal(await page.inputValue('[name=category]'),'Wasser');
    await act('stockEdit','water1');
    await fit();
    await click('#sheet [data-action=planEntry]');
    await fit();
    await click('#sheet [data-action=planAdd]');
    await click('#sheet [type=submit]');
    assert.equal(data.pantry.cart.length,1);
    await act('cartEdit');
    await page.fill('#sheet [name=qty]','3');
    await page.selectOption('#sheet [name=market]','NP');
    await page.fill('#sheet [name=price]','0.49');
    await click('#sheet [type=submit]');
    assert.equal(data.pantry.cart[0].market,'NP');
    assert.equal(data.pantry.cart[0].qty,3);
    assert.equal(data.pantry.prices['NP|water'],0.49);
    await fit();
    await act('pantryTab','bbk');
    await fit();
    await act('bbkGoal');
    await fit();
    await act('close');
    await click('.bbk-levels [data-action=cartMatch]');
    await fit();
    assert.equal(await page.inputValue('[name=cartSearch]'),'Trinkwasser');
    assert.ok(!page.url().includes('Trinkwasser'));
    await back('#bbk-water');
    await click('.bbk-levels [data-action=cartMatch]');
    await act('cartCheck');
    await act('cartFinish');
    await click('#sheet [type=submit]');
    assert.equal(data.pantry.cart.length,0);
    assert.equal(data.pantry.stock.length,3);
    await act('pantryTab','week');
    await act('week','3');
    await act('planFilter','all');
    await fit();
    await act('navigate','family');
    await fit();
    await back('.weeks .active[data-id="3"]');
    await act('navigate','family');
    await act('familyBreakdown','Wasser');
    await fit();
    await click('#sheet [data-action=familyHouse]');
    await fit();
    await click('#sheet [data-action=familyProduct]');
    await fit();
    await act('close');
    await act('familyTab','kit');
    await fit();
    await act('familyTab','cart');
    await fit();
    await act('familyProduct');
    await click('#sheet [data-action=familyPurchase]');
    await fit();
    await act('close');
    await act('familyShare');
    assert.equal(await page.locator('#sheet input:checked').count(),0);
    await fit();
    await act('close');
    await page.setViewportSize({width:1280,height:800});
    await act('familyTab','overview');
    await fit();
    await act('familyAll');
    await fit();
    await act('familyScenario');
    await fit();
    await act('close');
    assert.equal(data.version,5,'Navigation must not change stored data');
    assert.ok(!page.url().includes('local-group'));
    await act('familyTab','cart');
    await act('familyCart');
    await fit();
    await back('.family-tabs .active[data-id="cart"]');
    await act('quick');
    await page.fill('[name=destination]','Prüftermine');
    await click('#destinations [data-action=shortcut]');
    assert.equal(await page.inputValue('[name=category]'),'due');
    assert.equal(await page.locator('#items .empty').count(),1);
    await fit();
    const capture=async name=>{
      if(process.env.RESCUE_SHOTS) await page.screenshot({path:join(process.env.RESCUE_SHOTS,name+'.png')});
    };
    await page.reload();
    await page.locator('#items').waitFor();
    assert.equal(await page.inputValue('[name=category]'),'due');
    for (const width of [1280,360,320]) {
      await page.setViewportSize({width,height:800});
      await act('navigate','pantry');
      await fit();
      assert.ok(await page.locator('aside nav').evaluate(nav=>Array.from(nav.children).every(item=>{
        const rect=item.getBoundingClientRect();
        return rect.left>=0 && rect.right<=innerWidth && item.scrollWidth<=item.clientWidth+1;
      })),'All top-level destinations must be visible at '+width+'px');
      await capture('stock-'+width);
      await page.keyboard.press('Control+k');
      await page.fill('[name=destination]','Gasspeicher');
      await page.press('[name=destination]','Enter');
      await page.waitForSelector('[data-action=readingDetails]');
      await click('[data-action=readingDetails][data-id="1-1"] .energy-reading');
      assert.match(await page.textContent('#sheet'),/50.*%/);
      assert.equal(await page.getAttribute('#sheet a','href'),base+'/test-source');
      await fit();
      await act('energyArea','EU');
      assert.equal(await page.locator('.energy-row').count(),1);
      assert.match(page.url(),/country=EU/);
      assert.equal(await page.getByRole('button',{name:'Alle Daten aktualisieren',exact:true}).isVisible(),true);
      if (width===320) {
        const refresh=page.getByRole('button',{name:'Alle Daten aktualisieren',exact:true});
        await refresh.click();
        await page.waitForFunction(()=>document.querySelector('#energy-manual-status')?.textContent.includes('Nicht aktuell: 1'));
        assert.equal(await page.inputValue('#energy-country'),'EU');
        assert.equal(await page.locator('.energy-row').count(),1);
        assert.equal(manualCount,1);
        await act('energyKind','power');
        assert.match(await page.locator('#energy-results').textContent(),/Frischer Testausfall/);
        await act('energyKind','news');
        assert.match(await page.locator('#energy-results').textContent(),/Älterer Stand/);
        refreshResponse='recent';
        await refresh.click();
        await page.waitForFunction(()=>document.querySelector('#energy-manual-status')?.textContent.includes('Letzte Prüfung übernommen'));
        refreshResponse='failed';
        await refresh.click();
        await page.waitForFunction(()=>document.querySelector('#energy-manual-status')?.textContent.includes('fehlgeschlagen'));
        assert.equal(manualCount,3);
        assert.match(await page.locator('#energy-results').textContent(),/Testmeldung/);
        await act('energyKind','storage');
        await page.selectOption('#energy-country','EU');
      }
      await capture('energy-'+width);
      await act('readingDetails');
      await click('#sheet [data-action=preparedness]');
      await back('.energy-row');
      assert.equal(await page.inputValue('#energy-country'),'EU');
      await fit();
      await act('navigate','team');
      await act('taskFilter','mine');
      await act('taskDetails','one');
      await click('#sheet [data-action=teamPerson]');
      await click('#sheet [data-action=taskDetails]');
      assert.equal(await page.locator('#sheet [data-action=editTeamTask]').count(),1);
      await act('close');
      await act('taskFilter','late');
      assert.equal(await page.locator('[data-action=taskDetails]').count(),0);
      await back('[data-action=taskDetails]');
      await page.goForward();
      await page.waitForSelector('[data-action=taskFilter][data-id=late][aria-pressed=true]');
      await ready();
      await act('taskFilter','all');
      await capture('team-'+width);
      await fit();
      await act('journalEntry');
      assert.match(await page.textContent('#sheet'),/Testeintrag/);
      await act('close');
      await act('navigate','friends');
      await act('manageFriend','two');
      await act('friendLoans','two');
      assert.ok(!page.url().includes('two'));
      await act('loanFilter','active');
      await act('detail','loan');
      await fit();
      await act('close');
      await act('loanFilter','incoming');
      await act('reviewLoan');
      await fit();
      await act('close');
      await act('navigate','devices');
      await act('deviceScope','mine');
      await act('detail','lamp');
      await fit();
      await act('close');
    }
    const team=data.teamGet.team;
    team.role=team.members[0].role='Lage';
    team.tasks[0].uid='two';
    await act('navigate','team');
    await act('taskDetails','one');
    assert.equal(await page.locator('[data-action=editTeamTask],[data-action=memberRole]').count(),0);
    await act('close');
    await page.goto(base+'/#pantry?tab=stock&filter=Wasser&ownerId=private&action=deleteAccount');
    await page.waitForFunction(()=>document.querySelector('[name=category]')?.value==='Wasser');
    assert.equal(page.url(),base+'/#pantry?tab=stock&filter=Wasser');
    assert.equal(data.version,5);
    await fit();
    // An unauthenticated direct link must survive the login form without displaying private data first.
    await page.setViewportSize({width:1280,height:800});
    await act('logout');
    await page.goto(base+'/#loans?filter=active');
    await page.reload();
    await page.waitForSelector('[data-form=login]');
    assert.equal(await page.locator('#view').count(),0);
    await page.fill('input[name=username]','demo');
    await page.fill('input[name=password]','local-fixture');
    await click('[data-form=login] button[type=submit]');
    await page.waitForSelector('[data-action=loanFilter][data-id=active][aria-pressed=true]');
    assert.equal(await page.locator('[data-action=detail][data-id=loan]').count(),1);
    assert.equal(await page.locator('[data-action=reviewLoan]').count(),0);
    await fit();
    console.log('Dashboard navigation and sign-in return passed at 320, 360 and 1280 px.');
  }finally{await browser.close();}
}
navigationTest().catch(error=>{console.error(error);process.exitCode=1;});
