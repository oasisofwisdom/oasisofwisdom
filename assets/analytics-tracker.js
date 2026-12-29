// First-party anonymous counters. No consent gate, random browser identifier, analytics cookie or third-party script.
(function(g){
'use strict';
const C=g.OASIS_CONFIG||{}, A=g.OasisAPI, basicKey='oasis-basic-analytics';
const pages=new Set(['home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','library','bible-plan','bible','connect','giving','search','radio','programs','prayer','updates','article']);
let page,memberMedia,eligible,sensitive,internalNavigation=false;
function readRoute(){
 const path=location.pathname||'',route=path.match(/^\/(programs|prayer|updates)(?:\/|\.html|$)/)?.[1];
 page=/^\/radio-player(?:\/|\.html|$)/.test(path)?'radio':route||document.body.dataset.page;
 memberMedia=/^\/member\/media(?:\/index\.html|\/|$)$/.test(path);
 eligible=memberMedia||pages.has(page)&&!/^\/(?:member|admin|bbc(?:-quiz)?|first-timer|member-update|youth-update|form|reset-password)(?:\/|\.html|$)/.test(path);
 sensitive=location.search&&/[?&](?:code|token|token_hash|access_token|refresh_token|error|error_code)=/i.test(location.search)||location.hash&&/(?:access_token|refresh_token|token_hash|error_code)=/i.test(location.hash);
}
readRoute();
function privacySignal(){return navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true}
// The retired preference was for OPTIONAL analytics only. It must not gate identifier-free counts.
// Respect an explicit disable-all choice and browser privacy signals; discard the old browser identifier.
function basicEnabled(){if(privacySignal())return false;try{return localStorage.getItem(basicKey)!=='no'}catch{return true}}
try{localStorage.removeItem('oasis-analytics-browser-v1')}catch{}
function source(){
 try{
  const host=new URL(document.referrer).hostname.toLowerCase();
  if(host===location.hostname||host==='oowbc.com.ng'||host==='www.oowbc.com.ng')return 'internal';
  if(/(^|\.)google\.[a-z.]+$/.test(host))return 'google';
  for(const [domain,label] of [['facebook.com','facebook'],['fb.com','facebook'],['instagram.com','instagram'],['whatsapp.com','whatsapp'],['wa.me','whatsapp'],['youtube.com','youtube'],['youtu.be','youtube'],['bing.com','other_search'],['duckduckgo.com','other_search'],['search.yahoo.com','other_search']])if(host===domain||host.endsWith('.'+domain))return label;
  return 'other_referral';
 }catch{return 'direct'}
}
function device(){const ua=navigator.userAgent||'';if(!ua)return 'unknown';if(/iPad|Tablet|Android(?!.*Mobile)/i.test(ua)||/Macintosh/.test(ua)&&navigator.maxTouchPoints>1)return 'tablet';return /Mobile|iPhone|Android/i.test(ua)?'mobile':'desktop'}
let seenPage=false,lastDelivery='not-sent';
function deliver(payload){
 // Use an anonymous request even when a member or staff session exists. keepalive lets a normal
 // navigation finish delivering the event; it never sends a session, URL, form value or browser ID.
 const base=String(C.supabaseUrl||'').replace(/\/$/,'');
 if(/^https:\/\/[a-z0-9-]+\.supabase\.co$/i.test(base)&&C.supabaseAnonKey&&typeof fetch==='function'){
  const headers={apikey:C.supabaseAnonKey,'Content-Type':'application/json'};
  if(C.supabaseAnonKey.startsWith('eyJ'))headers.Authorization='Bearer '+C.supabaseAnonKey;
  return fetch(base+'/rest/v1/rpc/oasis_analytics_count',{method:'POST',headers,body:JSON.stringify(payload),keepalive:true,credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'}).then(async r=>{if(!r.ok)throw Error('Analytics delivery failed ('+r.status+')');return await r.json()});
 }
 // Compatibility with the existing anonymous API abstraction for older browsers and tests.
 if(A?.configured)return A.rpc('oasis_analytics_count',payload);
 return Promise.reject(Error('Analytics connection is unavailable.'));
}
function record(kind,item='',mediaContext=''){
 readRoute();
 if(!eligible||sensitive||!basicEnabled())return Promise.resolve(false);
 if(memberMedia&&!['podcast_play','video_open','live_open','video_play','live_play'].includes(kind))return Promise.resolve(false);
 if(!['page_view','podcast_play','video_open','live_open','video_play','live_play'].includes(kind))return Promise.resolve(false);
 if(kind==='page_view'){if(seenPage)return Promise.resolve(false);seenPage=true;item=''}
 if(kind==='podcast_play'&&!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(item))return Promise.resolve(false);
 if(['video_open','live_open','video_play','live_play'].includes(kind)&&!/^[A-Za-z0-9_-]{11}$/.test(item))return Promise.resolve(false);
 const payload={p_kind:kind,p_page:memberMedia||mediaContext==='media'&&(kind==='podcast_play'||kind!=='page_view'&&!['home','media','live'].includes(page))?'media':page,p_item:item,p_device:device(),p_source:memberMedia?'direct':internalNavigation?'internal':source()};
 const send=()=>{if(!basicEnabled())return Promise.resolve(false);lastDelivery='pending';return deliver(payload).then(saved=>{lastDelivery=saved===true?'recorded':'not-recorded';return saved===true}).catch(()=>{lastDelivery='failed';return false})};
 // If the browser is definitely offline, defer until it reconnects while this page is open.
 // Do not retry an ambiguous network failure, which could double count an already stored event.
 if(navigator.onLine===false&&typeof g.addEventListener==='function'){lastDelivery='offline';g.addEventListener('online',()=>{send()},{once:true});return Promise.resolve(false)}
 return send();
}
function restoreBasic(){try{if(privacySignal()||basicEnabled())return;localStorage.removeItem(basicKey);location.reload()}catch{}}
function status(){return {enabled:basicEnabled(),reason:privacySignal()?'browser-privacy':basicEnabled()?'active':'disabled-here',delivery:lastDelivery}}
// No site-level switch for ordinary visitors. Only show restoration to browsers with an existing explicit off preference.
function bindBasic(button){if(!button)return;let restore=false;try{restore=!privacySignal()&&localStorage.getItem(basicKey)==='no'}catch{}button.hidden=!restore;button.disabled=!restore;button.textContent='Restore anonymous measurement on this browser';button.onclick=restore?restoreBasic:null}
function onNavigate(){internalNavigation=true;seenPage=false;readRoute();return record('page_view')}
g.OasisAnalytics={record,bindBasic,basicEnabled,status,onNavigate};
if(page==='privacy')bindBasic(document.querySelector('#analytics-basic-control'));
if(eligible&&!memberMedia&&!sensitive){
 if(document.visibilityState==='prerender')document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible')record('page_view')},{once:true});
 else record('page_view');
 // Restoring a page from the back/forward cache is another real visit.
 if(typeof g.addEventListener==='function')g.addEventListener('pageshow',e=>{if(e.persisted){seenPage=false;record('page_view')}});
}
})(window);
