// Default identifier-free public-page counts; optional browser estimates use separate consent.
(function(g){
'use strict';
const A=g.OasisAPI, key='oasis-analytics', basicKey='oasis-basic-analytics', browserKey='oasis-analytics-browser-v1';
const pages=new Set(['home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','bible-plan','bible','connect','giving','search','radio','programs','prayer','updates','article']);
const path=location.pathname||'', route=path.match(/^\/(programs|prayer|updates)(?:\/|\.html|$)/)?.[1],page=/^\/radio-player(?:\/|\.html|$)/.test(path)?'radio':route||document.body.dataset.page;
const memberMedia=/^\/member\/media(?:\/index\.html|\/|$)$/.test(path);
const eligible=memberMedia||pages.has(page)&&!/^\/(?:member|admin|bbc(?:-quiz)?|first-timer|member-update|youth-update|form|reset-password)(?:\/|\.html|$)/.test(path);
const sensitive=location.search&&/[?&](?:code|token|token_hash|access_token|refresh_token|error|error_code)=/i.test(location.search)||location.hash&&/(?:access_token|refresh_token|token_hash|error_code)=/i.test(location.hash);
function privacySignal(){return navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true}
function basicEnabled(){if(privacySignal())return false;try{const basic=localStorage.getItem(basicKey);if(basic!==null)return basic==='yes';return localStorage.getItem(key)!=='no'}catch{return true}}
function consent(){if(!basicEnabled())return false;try{return localStorage.getItem(key)==='yes'}catch{return false}}
function browser(){try{let saved=JSON.parse(localStorage.getItem(browserKey)||'null');if(!saved||!/^[a-f0-9-]{36}$/i.test(saved.id)||!Number.isFinite(saved.at)||Date.now()-saved.at>30*86400000){saved={id:crypto.randomUUID(),at:Date.now()};localStorage.setItem(browserKey,JSON.stringify(saved))}return saved.id}catch{return null}}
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
let seenPage=false;
function record(kind,item=''){
 if(!eligible||sensitive||!basicEnabled()||!A?.configured)return;
 if(memberMedia&&!['podcast_play','video_open','live_open'].includes(kind))return;
 if(kind==='page_view'){if(seenPage)return;seenPage=true}
 if(kind==='podcast_play'&&!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(item))return;
 if(['video_open','live_open'].includes(kind)&&!/^[A-Za-z0-9_-]{11}$/.test(item))return;
 const payload={p_kind:kind,p_page:memberMedia?'media':page,p_item:item,p_device:device(),p_source:memberMedia?'direct':source()};
 // Default counters contain no browser ID. Optional consent enables unique-browser estimation instead.
 const id=!memberMedia&&consent()?browser():null;
 const request=id?A.rpc('oasis_analytics_record',{...payload,p_browser:id}):A.rpc('oasis_analytics_count',payload);
 request.catch(()=>{});
}
function changeOptional(){try{if(!basicEnabled())return;localStorage.setItem(basicKey,'yes');const enabled=consent();localStorage.setItem(key,enabled?'no':'yes');if(enabled)localStorage.removeItem(browserKey);location.reload()}catch{}}
function changeBasic(){try{if(privacySignal())return;const enabled=basicEnabled();localStorage.setItem(basicKey,enabled?'no':'yes');if(enabled){localStorage.setItem(key,'no');localStorage.removeItem(browserKey)}location.reload()}catch{}}
function bind(button){if(!button)return;button.hidden=!basicEnabled();button.textContent=consent()?'Disable optional analytics':'Allow optional analytics';button.onclick=changeOptional}
function bindBasic(button){if(!button)return;button.hidden=false;button.disabled=privacySignal();button.textContent=privacySignal()?'Analytics blocked by browser privacy setting':basicEnabled()?'Disable all analytics':'Enable anonymous counts';button.onclick=changeBasic}
g.OasisAnalytics={record,bind,bindBasic,consent,basicEnabled};
if(page==='radio'){bind(document.querySelector('[data-analytics-radio-consent]'));bindBasic(document.querySelector('[data-analytics-basic]'))}
if(eligible&&!memberMedia&&!sensitive){
 if(document.visibilityState==='prerender')document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible')record('page_view')},{once:true});
 else record('page_view');
}
})(window);
