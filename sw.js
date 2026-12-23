// Public content only. Never intercept form, admin, API, third-party or exam traffic.
const VERSION='20261223r18',CACHE='oasis-public-'+VERSION;
const HTML=['index.html','about.html','ministries.html','calendar.html','programs.html','media.html','watch-live.html','gallery.html','news.html','updates.html','prophecy.html','prayer.html','resources.html','bible-plan.html','bible.html','connect.html','giving.html','privacy.html','search.html','radio-player.html'];
const ASSETS=['assets/style.css','assets/config.js','assets/data.js','assets/api.js','assets/site.js','assets/birthday.js','assets/media.js','assets/sermon-catalog.json','assets/qr.js','assets/bible-data.js','assets/bible.js','assets/logo.png','assets/rev-fawenu.jpg','assets/favicon.png','assets/icon-192.png','assets/icon-512.png','manifest.webmanifest'];
const critical=['index.html','gallery.html','media.html','watch-live.html','radio-player.html',...ASSETS];
const assetUrl=p=>new URL(p+(/\.(?:js|css)$/.test(p)?'?v='+VERSION:''),self.registration.scope).href;
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const cache=await caches.open(CACHE);
 // Use the new release URLs and don't fail the entire update if a noncritical request is unavailable.
 await Promise.allSettled(critical.map(async p=>{const u=assetUrl(p);const r=await fetch(u,{cache:'reload'});if(r.ok)await cache.put(u,r)}));
 await self.skipWaiting();
})()));
self.addEventListener('activate',event=>event.waitUntil((async()=>{
 const keys=await caches.keys();await Promise.all(keys.filter(k=>k.startsWith('oasis-public-')&&k!==CACHE).map(k=>caches.delete(k)));
 await self.clients.claim();
})()));
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url),base=new URL(self.registration.scope);
 if(r.method!=='GET'||u.origin!==base.origin||!u.pathname.startsWith(base.pathname))return;
 const path=u.pathname.slice(base.pathname.length)||'index.html';
 const isPage=HTML.includes(path)&&r.mode==='navigate';
 const isAsset=(ASSETS.includes(path)||/^assets\/sermon-thumbs\/sheet-\d{2}\.webp$/.test(path)||/^assets\/bible\/(?:kjv|bsb|web)-\d{2}\.json\.gz$/.test(path))&&(!u.search||u.searchParams.get('v')===VERSION);
 if(!isPage&&!isAsset)return;
 // Online visits always refresh. Versioned CSS/JS prevents stale mobile assets mixing with new HTML.
 event.respondWith((async()=>{
  const cache=await caches.open(CACHE);
  try{
   const res=await fetch(r,{cache:isPage?'no-store':'no-cache'});
   if(res.ok&&!u.searchParams.has('f')){const key=isPage?new URL(path,base).href:r;await cache.put(key,res.clone());}
   return res;
  }catch(error){
   const saved=await cache.match(isPage?new URL(path,base).href:r);
   if(saved)return saved;
   if(isPage)return new Response('Oasis is currently offline. Check your internet connection and reload.',{status:503,headers:{'Content-Type':'text/plain; charset=utf-8'}});
   throw error;
  }
 })());
});
// A device alert opens the secure portal; no member identity or notice body is in the notification.
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 event.waitUntil((async()=>{const url=new URL('member/#notifications',self.registration.scope).href;const all=await self.clients.matchAll({type:'window',includeUncontrolled:true});const existing=all.find(c=>c.url.startsWith(new URL('member/',self.registration.scope).href));if(existing){await existing.navigate(url);await existing.focus()}else await self.clients.openWindow(url)})());
});
// Payload-free push; always show a generic alert, never private member details.
self.addEventListener('push',event=>{
 event.waitUntil(self.registration.showNotification('My Oasis',{body:'You have a new notice. Sign in to My Oasis to review it.',icon:new URL('assets/icon-192.png',self.registration.scope).href,tag:'oasis-portal-notice',data:{url:'/member/#notifications'}}));
});
