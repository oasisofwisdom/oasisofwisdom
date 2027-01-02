// Public content only. Never intercept form, admin, API, third-party or exam traffic.
const VERSION='20270102install1',CACHE='oasis-public-'+VERSION;
const assetVersion=p=>p==='assets/site.js'?'20270102install1':['assets/site.js','assets/prayer-room.js'].includes(p)?'20270101assigned2':['assets/site.js','assets/api.js','assets/style.css','assets/prayer-room.js','assets/bible.js','assets/media.js'].includes(p)?'20270101managed':p==='assets/bible.js'?'20261231app193':p==='assets/bible-data.js'?'20261231verse18':p==='assets/site.js'?'20270101managed':['assets/media.js','assets/sermon-player.css'].includes(p)?'20261231notes1':p==='assets/data.js'?'20261231card1':p==='assets/api.js'?'20261230graphics2':['assets/devotional.js','assets/devotional.css'].includes(p)?'20261230reading1':'20261229maint1';
const LEGACY_HTML=['index.html','about.html','ministries.html','calendar.html','programs.html','media.html','watch-live.html','gallery.html','news.html','updates.html','prophecy.html','prayer.html','resources.html','bible-plan.html','bible.html','connect.html','giving.html','privacy.html','search.html','radio-player.html'];
const HTML=['help/','help/index.html','resources/library/prayers/','resources/library/prayers/index.html','resources/devotionals/','resources/devotionals/index.html','resources/library/','resources/library/index.html',...LEGACY_HTML,...LEGACY_HTML.filter(p=>p!=='index.html').flatMap(p=>[p.replace(/\.html$/,'/'),p.replace(/\.html$/,'/index.html')])];
const ASSETS=['assets/prayer-room.js','assets/prayer-room.css','assets/prayer-room.json','assets/style.css','assets/config.js','assets/data.js','assets/api.js','assets/site.js','assets/birthday.js','assets/media.js','assets/media-presentation.css','assets/sermon-player.css','assets/analytics-tracker.js','assets/sermon-catalog.json','assets/qr.js','assets/digital-library.js','assets/digital-library.css','assets/devotional.js','assets/devotional.css','assets/bible-data.js','assets/bible.js','assets/logo.png','assets/logo-small.webp','assets/gallery/church-39-640.webp','assets/rev-fawenu.jpg','assets/favicon.png','assets/icon-192.png','assets/icon-512.png','manifest.webmanifest'];
const critical=['index.html','gallery/','media/','watch-live/','radio-player/','assets/style.css','assets/config.js','assets/data.js','assets/api.js','assets/site.js','assets/birthday.js','assets/media.js','assets/media-presentation.css','assets/sermon-player.css','assets/analytics-tracker.js','assets/qr.js','assets/logo-small.webp','assets/favicon.png','manifest.webmanifest'];
const assetUrl=p=>new URL(p+(/\.(?:js|css)$/.test(p)?'?v='+assetVersion(p):''),self.registration.scope).href;
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const cache=await caches.open(CACHE).catch(()=>null);
 // Use the new release URLs and don't fail the entire update if a noncritical request is unavailable.
 await Promise.allSettled(critical.map(async p=>{const u=assetUrl(p);const r=await fetch(u,{cache:'reload'});if(r.ok&&cache)await cache.put(u,r)}));
 await self.skipWaiting();
})()));
self.addEventListener('activate',event=>event.waitUntil((async()=>{
 // Retain older public caches as recovery sources; never block activation on cache storage.
 await self.clients.claim();
})()));
// Canonical aliases are equivalent public documents. Never look up private or authentication pages.
function pageKeys(path,base){
 const stem=path==='index.html'?'':path.replace(/\/index\.html$/,'').replace(/\.html$/,'').replace(/\/$/,'');
 return [...new Set([path,stem?stem+'/':'',stem?stem+'/index.html':'index.html',stem?stem+'.html':'index.html'])].filter(p=>p===''||HTML.includes(p)).map(p=>new URL(p,base).href);
}
function unavailablePage(){
 // No private data and no external resources: the retry UI also works before anything is cached.
 return new Response('<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#123d2b"><meta name="robots" content="noindex"><title>Reconnect to Oasis</title><style>body{margin:0;background:#f4f2ed;color:#163c2c;font:17px/1.6 system-ui,sans-serif;display:grid;min-height:100vh;place-items:center}main{box-sizing:border-box;width:min(92%,460px);padding:28px;background:white;border:1px solid #d9ded6;border-radius:16px}h1{font-size:1.6rem;line-height:1.2}button,a{font:inherit;border:0;border-radius:9px;padding:12px 18px;background:#123d2b;color:white;display:inline-block;text-decoration:none;cursor:pointer}small{display:block;margin-top:14px;color:#425548}</style></head><body><main><h1>Reconnect to Oasis</h1><p>We could not reach this page. It may be a temporary network or website issue.</p><button id="retry" type="button">Try again</button> <a href="/">Go to homepage</a><small>If you are offline, previously saved public pages may still be available. Sign-in and forms require internet access.</small></main><script>document.getElementById("retry").addEventListener("click",()=>location.reload());window.addEventListener("online",()=>location.reload());</script></body></html>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store','Referrer-Policy':'no-referrer'}});
}
async function cachedPublic(cache,keys){
 for(const key of keys){const saved=cache?await cache.match(key).catch(()=>null):null;if(saved)return saved}
 const names=await caches.keys().catch(()=>[]);
 for(const name of names.reverse()){if(!name.startsWith('oasis-public-')||name===CACHE)continue;const old=await caches.open(name).catch(()=>null);if(!old)continue;for(const key of keys){const saved=await old.match(key).catch(()=>null);if(saved)return saved}}
 return null;
}
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url),base=new URL(self.registration.scope);
 if(r.method!=='GET'||u.origin!==base.origin||!u.pathname.startsWith(base.pathname))return;
 // Never handle verification, password recovery, OAuth callbacks or arbitrary query payloads.
 if(['code','token','token_hash','access_token','refresh_token','error','error_code'].some(k=>u.searchParams.has(k)))return;
 const path=u.pathname.slice(base.pathname.length)||'index.html';
 const isPage=HTML.includes(path)&&r.mode==='navigate';
 const publicAsset=ASSETS.includes(path)||/^assets\/sermon-thumbs\/sheet-\d{2}\.webp$/.test(path)||/^assets\/bible\/(?:kjv|bsb|web)-\d{2}\.json\.gz$/.test(path);
 const version=u.searchParams.get('v'),versioned=!!version&&/^[A-Za-z0-9_-]{1,40}$/.test(version)&&[...u.searchParams].length===1;
 const isAsset=publicAsset&&(!u.search||versioned);
 if(!isPage&&!isAsset)return;
 const cacheable=!u.search||(isAsset&&version===assetVersion(path));
 event.respondWith((async()=>{
  const cache=await caches.open(CACHE).catch(()=>null),keys=isPage?pageKeys(path,base):[r];
  // Public HTML, unversioned assets and old release URLs remain online-first.
  // An exact current-release immutable asset can reuse its verified cached response.
  if(isAsset&&versioned&&version===assetVersion(path)&&cache){const hit=await cache.match(r).catch(()=>null);if(hit)return hit;}
  // A working network response always wins. Storage failures are not network failures.
  let response;
  try{response=await fetch(r,{cache:isPage?'no-store':'no-cache'})}catch{try{response=await fetch(r)}catch{}}
  if(response){
   if(response.ok){if(cache&&cacheable)try{await cache.put(isPage?new URL(path,base).href:r,response.clone())}catch{}return response}
   // Preserve valid HTTP errors; recover from transient server outages using an already-saved public page.
   if(response.status<500)return response;
  }
  const saved=await cachedPublic(cache,keys);if(saved)return saved;
  if(response)return response;
  if(isPage)return unavailablePage();
  throw Error('Public asset unavailable');
 })());
});
// Notification payloads contain only server-allowlisted, opt-in preview text.
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 event.waitUntil((async()=>{const url=new URL(event.notification.data?.destination==='media'?'media/':/^prophecy:facebook-[0-9]{5,30}$/.test(event.notification.data?.destination||'')?'prophecy/?prayer='+encodeURIComponent(event.notification.data.destination.split(':')[1])+'#today-prayer':'member/#notifications',self.registration.scope).href;const all=await self.clients.matchAll({type:'window',includeUncontrolled:true});const existing=all.find(c=>c.url.startsWith(new URL('member/',self.registration.scope).href)||c.url.startsWith(new URL('media/',self.registration.scope).href));if(existing){await existing.navigate(url);await existing.focus()}else await self.clients.openWindow(url)})());
});
self.addEventListener('push',event=>{
 let title='My Oasis',body='You have a new notice. Sign in to My Oasis to review it.',destination='notifications',tag='oasis-portal-notice';
 try{const p=event.data?.json();if(p?.v===1&&typeof p.title==='string'&&typeof p.body==='string'&&p.title.trim()&&p.body.trim()){title=p.title.slice(0,220);body=p.body.slice(0,450);destination=p.destination==='media'?'media':/^prophecy:facebook-[0-9]{5,30}$/.test(p.destination||'')?p.destination:'notifications';if(typeof p.id==='string'&&/^[a-f0-9-]{36}$/.test(p.id))tag='oasis-'+p.id}}catch{/* Legacy or malformed payload: safe generic notice. */}
 event.waitUntil(self.registration.showNotification(title,{body,icon:new URL('assets/icon-192.png',self.registration.scope).href,badge:new URL('assets/icon-192.png',self.registration.scope).href,tag,data:{destination}}));
});





