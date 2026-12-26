// Public content only. Never intercept form, admin, API, third-party or exam traffic.
const VERSION='20261226media2',CACHE='oasis-public-'+VERSION;
const assetVersion=p=>['assets/media.js','assets/media-presentation.css'].includes(p)?'20261226media2':['assets/site.js','assets/style.css'].includes(p)?'20261225bbc2':p==='assets/api.js'?'20261225mobile1':['assets/bible.js','assets/data.js'].includes(p)?'20261225urls1':'20261223r18';
const LEGACY_HTML=['index.html','about.html','ministries.html','calendar.html','programs.html','media.html','watch-live.html','gallery.html','news.html','updates.html','prophecy.html','prayer.html','resources.html','bible-plan.html','bible.html','connect.html','giving.html','privacy.html','search.html','radio-player.html'];
const HTML=[...LEGACY_HTML,...LEGACY_HTML.filter(p=>p!=='index.html').flatMap(p=>[p.replace(/\.html$/,'/'),p.replace(/\.html$/,'/index.html')])];
const ASSETS=['assets/style.css','assets/config.js','assets/data.js','assets/api.js','assets/site.js','assets/birthday.js','assets/media.js','assets/media-presentation.css','assets/sermon-catalog.json','assets/qr.js','assets/bible-data.js','assets/bible.js','assets/logo.png','assets/logo-small.webp','assets/gallery/church-39-640.webp','assets/rev-fawenu.jpg','assets/favicon.png','assets/icon-192.png','assets/icon-512.png','manifest.webmanifest'];
const critical=['index.html','gallery/','media/','watch-live/','radio-player/','assets/style.css','assets/config.js','assets/data.js','assets/api.js','assets/site.js','assets/birthday.js','assets/media.js','assets/media-presentation.css','assets/qr.js','assets/logo-small.webp','assets/favicon.png','manifest.webmanifest'];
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
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url),base=new URL(self.registration.scope);
 if(r.method!=='GET'||u.origin!==base.origin||!u.pathname.startsWith(base.pathname))return;
 const path=u.pathname.slice(base.pathname.length)||'index.html';
 const isPage=HTML.includes(path)&&r.mode==='navigate';
 const isAsset=(ASSETS.includes(path)||/^assets\/sermon-thumbs\/sheet-\d{2}\.webp$/.test(path)||/^assets\/bible\/(?:kjv|bsb|web)-\d{2}\.json\.gz$/.test(path))&&(!u.search||u.searchParams.get('v')===assetVersion(path));
 if(!isPage&&!isAsset)return;
 // Online visits always refresh. Versioned CSS/JS prevents stale mobile assets mixing with new HTML.
 event.respondWith((async()=>{
  const cache=await caches.open(CACHE).catch(()=>null);
  try{
   const res=await fetch(r,{cache:isPage?'no-store':'no-cache'});
   if(res.ok&&(!isPage||!u.search)){const key=isPage?new URL(path,base).href:r;if(cache)await cache.put(key,res.clone()).catch(()=>{});}
   return res;
  }catch(error){
   try{const retry=await fetch(r);return retry;}catch{}
   const key=isPage?new URL(path,base).href:r;
   const saved=cache?await cache.match(key).catch(()=>null):null;
   if(saved)return saved;
   const keys=await caches.keys().catch(()=>[]);
   for(const name of keys.reverse()){if(!name.startsWith('oasis-public-')||name===CACHE)continue;const old=await caches.open(name).then(c=>c.match(key)).catch(()=>null);if(old)return old;}
   if(isPage)return new Response('Oasis is currently offline. Check your internet connection and reload.',{status:503,headers:{'Content-Type':'text/plain; charset=utf-8'}});
   throw error;
  }
 })());
});
// Notification payloads contain only server-allowlisted, opt-in preview text.
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 event.waitUntil((async()=>{const url=new URL(event.notification.data?.destination==='media'?'media/':'member/#notifications',self.registration.scope).href;const all=await self.clients.matchAll({type:'window',includeUncontrolled:true});const existing=all.find(c=>c.url.startsWith(new URL('member/',self.registration.scope).href)||c.url.startsWith(new URL('media/',self.registration.scope).href));if(existing){await existing.navigate(url);await existing.focus()}else await self.clients.openWindow(url)})());
});
self.addEventListener('push',event=>{
 let title='My Oasis',body='You have a new notice. Sign in to My Oasis to review it.',destination='notifications',tag='oasis-portal-notice';
 try{const p=event.data?.json();if(p?.v===1&&typeof p.title==='string'&&typeof p.body==='string'&&p.title.trim()&&p.body.trim()){title=p.title.slice(0,220);body=p.body.slice(0,450);destination=p.destination==='media'?'media':'notifications';if(typeof p.id==='string'&&/^[a-f0-9-]{36}$/.test(p.id))tag='oasis-'+p.id}}catch{/* Legacy or malformed payload: safe generic notice. */}
 event.waitUntil(self.registration.showNotification(title,{body,icon:new URL('assets/icon-192.png',self.registration.scope).href,badge:new URL('assets/icon-192.png',self.registration.scope).href,tag,data:{destination}}));
});

