import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const handlers={},stored=new Map(),scope='https://www.oowbc.com.ng/',old='oasis-public-previous',current='oasis-public-20261226auth1';let networkOnline=true,storageBroken=false,networkCalls=0,serverStatus=200;
const key=x=>typeof x==='string'?x:x.url;
function cache(name){if(!stored.has(name))stored.set(name,new Map());const m=stored.get(name);return {match:async k=>m.get(key(k))?.clone(),put:async(k,v)=>{if(storageBroken)throw Error('quota');m.set(key(k),v.clone())}}}
const c=vm.createContext({self:{registration:{scope},addEventListener:(type,fn)=>handlers[type]=fn},caches:{open:async name=>cache(name),keys:async()=>[...stored.keys()]},fetch:async()=>{networkCalls++;if(!networkOnline)throw Error('network');return new Response('Network response',{status:serverStatus})},URL,Response,Promise,console});
vm.runInContext(fs.readFileSync(new URL('../sw.js',import.meta.url),'utf8'),c);
async function request(path,mode='navigate',method='GET'){let promise;handlers.fetch({request:{url:new URL(path,scope).href,mode,method},respondWith:p=>promise=p});return promise?await promise:null}
await cache(old).put(scope+'media.html',new Response('Old cached media page'));
storageBroken=true;assert.equal(await (await request('/media/')).text(),'Network response');storageBroken=false;
assert.equal(await (await request('/media/')).text(),'Network response');
networkOnline=false;assert.equal(await (await request('/media/')).text(),'Network response');
assert.equal(await (await request('/media/index.html')).text(),'Network response');
await cache(old).put(scope+'assets/media.js?v=20261226media1',new Response('Previous version'));
assert.equal(await (await request('/assets/media.js?v=20261226media1','cors')).text(),'Previous version');
const fallback=await request('/gallery/');assert.equal(fallback.status,503);assert.match(await fallback.text(),/Reconnect to Oasis/);
for(const p of ['/member/','/admin/','/reset-password/','/form/','/bbc-quiz/','/?code=fictional','/?token_hash=fictional'])assert.equal(await request(p),null,p);
assert.equal(await request('/media/','navigate','POST'),null);
assert.equal(await request('https://example.invalid/','navigate'),null);
networkOnline=true;assert.equal(await (await request('/gallery/')).text(),'Network response');
const releasePath='/assets/site.js?v=20261229maint1';await request(releasePath,'cors');const before=networkCalls;assert.equal(await (await request(releasePath,'cors')).text(),'Network response');assert.equal(networkCalls,before,'matching immutable public assets must reuse their cache');
serverStatus=404;assert.equal((await request('/gallery/')).status,404);
serverStatus=503;assert.equal(await (await request('/gallery/')).text(),'Network response');
console.log('Offline recovery passes: online response wins even if cache write fails, aliases and old assets work offline, retry screen is available, recovery is online again, and private/auth/POST routes are excluded.');
