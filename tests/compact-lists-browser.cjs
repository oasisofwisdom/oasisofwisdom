const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const {chromium}=require('playwright');
const file=p=>path.resolve(__dirname,'../'+p);
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage();const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.setContent('<main id="admin"><div class="table-scroll"><table><thead><tr><th>Name</th></tr></thead><tbody>'+Array.from({length:31},(_,i)=>'<tr><td>Record '+(i+1)+' <button type="button" data-id="'+(i+1)+'">Open</button></td></tr>').join('')+'</tbody></table></div><div class="ops-grid">'+Array.from({length:13},(_,i)=>'<article class="card"><h3>Programme '+(i+1)+'</h3></article>').join('')+'</div></main>');
  await page.addStyleTag({path:file('assets/list-controls.css')});await page.evaluate(()=>{window.clicked=0;document.querySelectorAll('[data-id]').forEach(x=>x.onclick=()=>window.clicked=Number(x.dataset.id))});await page.addScriptTag({path:file('assets/list-controls.js')});await page.waitForSelector('.oasis-list-controls');
  assert.equal(await page.locator('tbody tr:visible').count(),12);
  assert.equal(await page.locator('.ops-grid>article:visible').count(),9);
  await page.getByRole('button',{name:/Show 12 more/}).click();assert.equal(await page.locator('tbody tr:visible').count(),24);
  await page.getByRole('button',{name:'Show fewer'}).click();assert.equal(await page.locator('tbody tr:visible').count(),12);
  await page.getByRole('searchbox',{name:'Search this list'}).first().fill('Record 31');assert.equal(await page.locator('tbody tr:visible').count(),1);await page.locator('[data-id="31"]').click();assert.equal(await page.evaluate(()=>window.clicked),31);
  await page.getByRole('searchbox',{name:'Search this list'}).first().fill('');assert.equal(await page.locator('tbody tr:visible').count(),12);
  await page.evaluate(()=>document.querySelector('tbody').innerHTML='<tr><td>New record</td></tr>');await page.waitForTimeout(100);assert.equal(await page.locator('tbody tr:visible').count(),1);assert.equal(await page.locator('.oasis-list-controls').first().isVisible(),false);
  assert.deepEqual(errors,[]);
  const dev=await browser.newPage();await dev.setContent('<main id="dev"></main>');await dev.addStyleTag({path:file('assets/devotional.css')});await dev.evaluate(()=>{
   const rows=Array.from({length:25},(_,i)=>({id:'qa-'+i,publish_day:new Date(Date.UTC(2027,0,15-i)).toISOString().slice(0,10),title:'Devotional '+i,scripture_ref:'John 1:1',message:'Study',prayer:'Pray'}));
   window.OasisAPI={hasSession:()=>false,rpc:async(name,p)=>{const all=rows.filter(r=>(!p.p_before||r.publish_day<p.p_before)&&(!p.p_query||r.title.toLowerCase().includes(p.p_query.toLowerCase())));return {today:rows[0].publish_day,archive:all.slice(0,18),more:all.length>18,current:rows[0],selected:rows[0]}}};
  });await dev.addScriptTag({path:file('assets/devotional.js')});await dev.evaluate(()=>OasisDevotional.mount(document.querySelector('#dev')));assert.equal(await dev.locator('[data-dv-list]>.dv-list-item').count(),7);
  assert.equal(await dev.locator('[data-dv-older]').evaluate(x=>x.open),false);
  await dev.locator('[data-dv-older]>summary').click();assert.equal(await dev.locator('[data-dv-month]').count(),2);assert.equal(await dev.locator('[data-dv-month][open]').count(),0);
  await dev.locator('[data-dv-month]>summary').first().click();await dev.locator('[data-dv-more]').click();await dev.waitForFunction(()=>document.querySelector('[data-dv-more]').hidden);
  assert.equal(await dev.locator('[data-dv-list]>.dv-list-item').count(),7);assert.equal(await dev.locator('[data-dv-month] .dv-list-item').count(),18);assert.equal(await dev.locator('[data-dv-month][open]').count(),1);
  await dev.locator('[data-dv-search]').fill('Devotional 24');await dev.waitForFunction(()=>document.querySelector('[data-dv-list]').textContent.includes('Devotional 24'));assert.equal(await dev.locator('[data-dv-list]>.dv-list-item').count(),1);assert.equal(await dev.locator('[data-dv-older]').isVisible(),false);
  console.log('Browser test passed: recent records, search, reveal/collapse, retained handlers, list refresh, devotional archive and older-page retrieval.');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exit(1)})
