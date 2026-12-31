// Public metadata only; never request or download audio/video streams.
const CHANNEL='UCjETY5Z7TKhZI6Ac4_D9xDQ';
const clean=s=>String(s||'').replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g,' ').trim().slice(0,220);
const valid=v=>/^[A-Za-z0-9_-]{11}$/.test(v.id)&&v.title;
function object(html,name){
 const prefix=new RegExp('(?:var\\s+'+name+'|window\\["'+name+'"\\]|'+name+')\\s*=\\s*').exec(html);
 if(!prefix)return null;
 const start=prefix.index+prefix[0].length;
 if(html[start]!=='{')return null;
 let depth=0,quoted=false,escape=false;
 for(let i=start;i<html.length;i++){const c=html[i];if(quoted){if(escape)escape=false;else if(c==='\\')escape=true;else if(c==='"')quoted=false;continue}if(c==='"')quoted=true;else if(c==='{')depth++;else if(c==='}'&&--depth===0)return JSON.parse(html.slice(start,i+1))}
 return null;
}
const label=x=>x?.content||x?.simpleText||x?.runs?.map(r=>r.text).join('')||'';
function ageDate(age,now){
 const a=String(age).match(/\b(\d+)\s*(second|minute|hour|day|week|month|year|s|m|h|d|w|mo|y)s?\s+ago\b/i);
 if(!a)return null;
 const units={second:1,s:1,minute:60,m:60,hour:3600,h:3600,day:86400,d:86400,week:604800,w:604800,month:2629800,mo:2629800,year:31557600,y:31557600};
 return new Date(now-Number(a[1])*units[a[2].toLowerCase()]*1000).toISOString();
}
export function parseVideoCatalog(text){const catalog=JSON.parse(text);return (catalog.video||[]).slice(0,50).map(v=>({id:v.videoId,title:clean(v.title)})).filter(valid)}
export function parseYouTubePage(html,source='stream',now=Date.now()){
 const data=object(html,'ytInitialData');if(data?.metadata?.channelMetadataRenderer?.externalId!==CHANNEL)throw Error('Channel metadata unavailable');
 const out=new Map();
 function add(id,title,age,live,upcoming){
  if(upcoming)return;
  const date=live?new Date(now).toISOString():ageDate(age,now),item={id,title:clean(title),published:date,age:clean(age),source,live:!!live};
  if(valid(item)&&(date||live))out.set(id,item);
 }
 function walk(x){
  if(!x||typeof x!=='object')return;
  if(x.lockupViewModel){const v=x.lockupViewModel,m=v.metadata?.lockupMetadataViewModel;
   const rows=m?.metadata?.contentMetadataViewModel?.metadataRows||[];
   const texts=rows.flatMap(r=>(r.metadataParts||[]).map(p=>label(p.text)));
   const badges=(v.contentImage?.thumbnailViewModel?.overlays||[]).flatMap(o=>(o.thumbnailBottomOverlayViewModel?.badges||[]).map(b=>b.thumbnailBadgeViewModel||{}));
   const live=badges.some(b=>/LIVE/.test(b.badgeStyle||'')||/^LIVE(?: NOW)?$/i.test(b.text||''))||texts.some(t=>/^LIVE(?: NOW)?$/i.test(t));
   const upcoming=badges.some(b=>/UPCOMING/.test(b.badgeStyle||''))||texts.some(t=>/upcoming|scheduled|premieres/i.test(t));
   add(v.contentId,label(m?.title),texts.find(t=>/\bago\b/i.test(t))||'',live,upcoming);return;
  }
  for(const k of ['videoRenderer','gridVideoRenderer'])if(x[k]){
   const v=x[k],styles=(v.thumbnailOverlays||[]).map(o=>o.thumbnailOverlayTimeStatusRenderer?.style);
   add(v.videoId,label(v.title),label(v.publishedTimeText),styles.includes('LIVE')||(v.badges||[]).some(b=>b.metadataBadgeRenderer?.style==='BADGE_STYLE_TYPE_LIVE_NOW'),styles.includes('UPCOMING')||v.upcomingEventData);return;
  }
  for(const v of Object.values(x))walk(v);
 }
 walk(data);if(!out.size)throw Error('Channel video list unavailable');return [...out.values()].slice(0,50);
}
export function parseLivePage(html){
 const p=object(html,'ytInitialPlayerResponse'),v=p?.videoDetails,m=p?.microformat?.playerMicroformatRenderer,live=m?.liveBroadcastDetails;
 if(v?.channelId===CHANNEL&&live?.isLiveNow===true&&valid({id:v.videoId,title:v.title}))return {status:'live',id:v.videoId,title:clean(v.title),embeddable:p.playabilityStatus?.playableInEmbed!==false,published:live.startTimestamp};
 if(v?.channelId===CHANNEL&&live?.endTimestamp&&live.isLiveNow!==true)return {status:'offline',id:v.videoId};
 const data=object(html,'ytInitialData');
 if(data?.metadata?.channelMetadataRenderer?.externalId===CHANNEL)return {status:'channel'}; // corroborate with verified streams tab before offline
 throw Error('Live status unavailable');
}

// The church's RSS-generated YouTube podcast collection, not the video sermon library.
export const PODCAST_PLAYLIST='PL41j9bWXbj79VoQe0ULtn0zo-Ao253FCC';
export function parsePodcastPlaylist(html){
 const d=object(html,'ytInitialData');
 if(d?.metadata?.playlistMetadataRenderer?.title!=='Oasis of Wisdom Bible Church Podcast'||!JSON.stringify(d).includes(PODCAST_PLAYLIST))throw Error('Podcast playlist identity unavailable');
 const ids=new Set();
 const add=id=>{if(typeof id==='string'&&/^[A-Za-z0-9_-]{11}$/.test(id))ids.add(id)};
 function walk(x){if(!x||typeof x!=='object')return;
  if(x.lockupViewModel){const v=x.lockupViewModel;if(v.contentType==='LOCKUP_CONTENT_TYPE_VIDEO'||v.contentType===undefined)add(v.contentId);return}
  if(x.playlistVideoRenderer){add(x.playlistVideoRenderer.videoId);return}
  for(const v of Object.values(x))walk(v);
 }
 walk(d.contents);
 if(!ids.size||ids.size>1000)throw Error('Podcast playlist contents unavailable');
 return [...ids];
}

// A fresh channel-owned Streams listing explicitly marked LIVE is a positive signal.
// A matching watch page can confirm that the event has ended; an unavailable player
// response must not suppress a verified channel's current broadcast.
export function resolveLiveStatus(handle,active,watch){
 if(watch?.status==='live')return watch;
 if(active){
  if(watch?.status==='offline'&&watch.id===active.id)return {status:'offline'};
  if(handle?.status==='live'&&handle.id===active.id)return handle;
  if(handle?.status==='offline'&&handle.id===active.id)return {status:'offline'};
  return {status:'live',id:active.id,title:active.title,published:active.published,embeddable:true};
 }
 if(handle?.status==='live')return handle;
 if(handle?.status==='offline')return {status:'offline'};
 return null;
}
