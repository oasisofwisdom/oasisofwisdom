import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const source=readFileSync(new URL('../assets/site.js',import.meta.url),'utf8');
const render=source.slice(source.indexOf('async function render(){'),source.indexOf("document.addEventListener('click',async e=>",source.indexOf('async function render(){')));
assert.ok(render.startsWith('async function render(){'));
for(const page of ['account-deletion','privacy']){
  let privacyBinds=0,scrolls=0;
  const main={get innerHTML(){return 'static legal content'},set innerHTML(value){throw Error('Static legal content was overwritten')}};
  const ctx={page,main,header(){},footer(){},window:{OasisAnalytics:{bindBasic(){privacyBinds++}}},$:()=>null,location:{hash:page==='privacy'?'#my-oasis-app':''},setTimeout(fn){fn()},document:{getElementById(id){assert.equal(id,'my-oasis-app');return {scrollIntoView(){scrolls++}}}}};
  await vm.runInNewContext(render+'\nrender()',ctx);
  assert.equal(main.innerHTML,'static legal content');
  assert.equal(privacyBinds,page==='privacy'?1:0);
  assert.equal(scrolls,page==='privacy'?1:0);
}
const routes=source.slice(source.indexOf('const listeningRoutes='),source.indexOf('const listeningTitles='));
const listening=source.slice(source.indexOf('function listeningRoute(u){'),source.indexOf('function loadListeningScript'));
const context={URL,location:{origin:'https://www.oowbc.com.ng'}};
assert.equal(vm.runInNewContext(routes+listening+"\nlisteningRoute(new URL('https://www.oowbc.com.ng/privacy/'))",context),null);
assert.equal(vm.runInNewContext(routes+listening+"\nlisteningRoute(new URL('https://www.oowbc.com.ng/account-deletion/'))",{URL,location:context.location}),null);
for(const path of ['privacy/index.html','privacy.html']) {
  const html=readFileSync(new URL('../'+path,import.meta.url),'utf8');
  assert.match(html,/id="my-oasis-app"/);
  assert.match(html,/href="\/account-deletion\/"/);
  assert.match(html,/assets\/site.js\?v=20270101legal2/);
}
const html=readFileSync(new URL('../account-deletion/index.html',import.meta.url),'utf8');
assert.match(html,/data-page="account-deletion"/);
assert.match(html,/Request deletion of your My Oasis account/);
assert.match(html,/mailto:info@oowbc.com.ng\?subject=/);
assert.match(html,/assets\/site.js\?v=20270101legal2/);
console.log('Legal pages regression: static page content, privacy anchor, email deletion request and normal navigation passed');
