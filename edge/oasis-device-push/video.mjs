// Public metadata only; never request or download audio/video streams.
export const CHANNEL='UCjETY5Z7TKhZI6Ac4_D9xDQ';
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
 if(/^(?:just now|moments ago|premiered just now)$/i.test(String(age).trim()))return new Date(now).toISOString();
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

// YouTube's independent channel Atom feed supplies exact publication times even
// when the channel's HTML Videos tab is cached. Metadata only, no media files.
function xmlField(xml,name){return xml.match(new RegExp('<'+name+'(?:\\s[^>]*)?>([\\s\\S]*?)<\\/'+name+'\\s*>','i'))?.[1]||''}
function xmlText(x){return clean(x.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g,'$1').replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi,(m,v)=>{if(v[0]==='#'){const n=v[1].toLowerCase()==='x'?parseInt(v.slice(2),16):Number(v.slice(1));return Number.isInteger(n)&&n>0&&n<=0x10ffff?String.fromCodePoint(n):''}return {amp:'&',lt:'<',gt:'>',quot:'"',apos:"'"}[v.toLowerCase()]??m}))}
export function parseYouTubeFeed(xml,now=Date.now()){
 if(!/<feed[\s>]/i.test(xml)||xmlText(xmlField(xml.split(/<entry[\s>]/i)[0],'yt:channelId'))!==CHANNEL)throw Error('Channel Atom identity unavailable');
 const out=new Map();
 for(const [,entry] of xml.matchAll(/<entry(?:\s[^>]*)?>([\s\S]*?)<\/entry\s*>/gi)){
  const id=xmlText(xmlField(entry,'yt:videoId')),title=xmlText(xmlField(entry,'title')),published=Date.parse(xmlField(entry,'published'));
  if(xmlText(xmlField(entry,'yt:channelId'))!==CHANNEL||!valid({id,title})||!Number.isFinite(published)||published>now+5*60000)continue;
  out.set(id,{id,title,published:new Date(published).toISOString(),source:'videos',live:false});
 }
 if(!out.size)throw Error('No verified channel entries');return [...out.values()].sort((a,b)=>b.published.localeCompare(a.published)).slice(0,15);
}
export function verifyPublicUpload(html,entry,now=Date.now()){
 const p=object(html,'ytInitialPlayerResponse'),v=p?.videoDetails,m=p?.microformat?.playerMicroformatRenderer;
 if(v?.channelId!==CHANNEL||v?.videoId!==entry.id||!valid({id:v.videoId,title:v.title}))return null;
 // Feed entries may be upcoming/live broadcasts, unlisted content or premieres.
 // Do not treat those as ordinary uploads; the Streams tab owns live discovery.
 if(p?.playabilityStatus?.status!=='OK'||v.isLiveContent||v.isLive||v.isUpcoming||v.isPrivate||m?.isUnlisted||m?.liveBroadcastDetails||v.isPodcast===true||v.isPodcastEpisode===true||m?.isPodcast===true||m?.isPodcastEpisode===true)return null;
 const d=object(html,'ytInitialData'),playlist=d?.contents?.twoColumnWatchNextResults?.playlist?.playlist?.playlistId;
 if(playlist===PODCAST_PLAYLIST)return null;
 if(!m||m.isUnlisted!==false)return null;
 const published=Date.parse(entry.published||m.publishDate||m.uploadDate||'');
 if(!Number.isFinite(published)||published>now+5*60000||published<now-48*3600000)return null;
 return {...entry,title:clean(v.title),published:new Date(published).toISOString(),source:'videos',live:false};
}

// Independent uploads playlist (channel ID UC -> uploads UU); playlist-only
// discoveries still need the channel-owned, public, non-live watch verification.
export const UPLOADS_PLAYLIST='UU'+CHANNEL.slice(2);
export function parseUploadsPlaylist(html){
 const d=object(html,'ytInitialData'),title=d?.metadata?.playlistMetadataRenderer?.title||'';
 if(!/^Uploads from Oasis of Wisdom Bible Church$/i.test(title.trim())||!JSON.stringify(d).includes(UPLOADS_PLAYLIST))throw Error('Uploads playlist identity unavailable');
 const out=new Map();
 const add=(id,title)=>{const v={id,title:clean(title),published:null,source:'videos',live:false};if(valid(v))out.set(id,v)};
 function walk(x){if(!x||typeof x!=='object')return;
  if(x.lockupViewModel){const v=x.lockupViewModel;if(v.contentType==='LOCKUP_CONTENT_TYPE_VIDEO'||v.contentType===undefined)add(v.contentId,label(v.metadata?.lockupMetadataViewModel?.title));return}
  if(x.playlistVideoRenderer){add(x.playlistVideoRenderer.videoId,label(x.playlistVideoRenderer.title));return}
  for(const v of Object.values(x))walk(v);
 }
 walk(d.contents);if(!out.size)throw Error('Uploads playlist empty');return [...out.values()].slice(0,20);
}

// All discovery routes pass through the same fail-closed admission gate.
// An ordinary upload with the same normalized title as an RSS episode is
// ambiguous until it can be independently identified as a genuine recording.
export function podcastTitle(value){
 return String(value||'').normalize('NFKD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^\p{L}\p{N}]+/gu,' ').trim();
}
export function planUploadCandidates({tabs=[],independent=[],existing=[],streamIds=[],excludedIds=[],rssEpisodes=[],classificationReady=false,now=Date.now()}){
 const excluded=new Set(excludedIds),streams=new Set(streamIds),known=new Map(existing.map(v=>[v.videoId,v])),titles=new Set(rssEpisodes.map(v=>podcastTitle(v.title)).filter(Boolean));
 const retained=[],pending=[],pool=new Map(),seen=new Set();
 // The direct tab can refresh only already admitted ordinary videos if the
 // RSS or playlist isn't available. Never populate a new id in that case.
 for(const v of tabs){
  if(!valid(v)||excluded.has(v.id)||streams.has(v.id)||v.live||seen.has(v.id))continue;
  seen.add(v.id);
  if(known.has(v.id)){retained.push({...v,published:known.get(v.id).published||v.published});continue}
  pool.set(v.id,v);
 }
 for(const v of independent){
  if(!valid(v)||excluded.has(v.id)||streams.has(v.id)||known.has(v.id)||v.live)continue;
  const prior=pool.get(v.id);pool.set(v.id,{...prior,...v,published:v.published||prior?.published||null});
 }
 if(classificationReady)for(const v of pool.values()){
  if(titles.has(podcastTitle(v.title)))continue;
  if(v.published&&(Date.parse(v.published)<now-48*3600000||Date.parse(v.published)>now+5*60000))continue;
  pending.push(v);
 }
 return {retained,pending:pending.slice(0,6),ambiguous:[...pool.values()].filter(v=>titles.has(podcastTitle(v.title))).length};
}

// Verify direct watch metadata for candidates from independent channel sources.
// Upcoming events and ambiguous/blocked pages are not live, public or deleted.
export function inspectWatch(html,id,now=Date.now()){
 const p=object(html,'ytInitialPlayerResponse'),v=p?.videoDetails,m=p?.microformat?.playerMicroformatRenderer,l=m?.liveBroadcastDetails,play=p?.playabilityStatus;
 if(v?.videoId===id&&v.channelId===CHANNEL){
  if(v.isPrivate===true||m?.isUnlisted===true)return {id,state:'unavailable'};
  if(l?.isLiveNow===true||v.isLive===true){
   if(valid({id,title:v.title})&&m?.isUnlisted===false&&play?.status==='OK')return {id,state:'public',video:{id,title:clean(v.title),published:l?.startTimestamp||new Date(now).toISOString(),source:'streams',live:true},live:{status:'live',id,title:clean(v.title),published:l?.startTimestamp||new Date(now).toISOString(),embeddable:play?.playableInEmbed!==false}};
  }
  if(v.isUpcoming||l&&!l.endTimestamp)return {id,state:'unknown'};
  if(play?.status==='OK'&&m?.isUnlisted===false){
   const date=Date.parse(l?.startTimestamp||m.publishDate||m.uploadDate||'');
   const video=valid({id,title:v.title})&&Number.isFinite(date)&&date<=now+5*60000?{id,title:clean(v.title),published:new Date(date).toISOString(),source:l?'streams':'videos',live:false}:null;
   return {id,state:'public',video};
  }
 }
 // A valid watch-page player response explicitly saying removed/private/unavailable.
 // Authentication gates, embed restrictions, consent pages and arbitrary HTTP failures are unknown.
 if(['ERROR','UNPLAYABLE','LOGIN_REQUIRED'].includes(play?.status)&&/^(?:this video is unavailable\.?|this video (?:has been|was) (?:removed|deleted).*$|video (?:unavailable|removed|deleted)\.?|this is a private video\.?|this video is private\.?|private video\.?)$/i.test(String(play.reason||'').trim()))return {id,state:'unavailable'};
 return {id,state:'unknown'};
}
export function auditPlan(existing,archive,excluded,hidden,cursor,batch=6){
 const denied=new Set(excluded),ids=[...new Set([...existing,...archive,...hidden])].filter(id=>/^[\w-]{11}$/.test(id)&&!denied.has(id));
 if(!ids.length)return {ids:[],next:0};
 const start=Math.max(0,Number(cursor)||0)%ids.length;
 return {ids:Array.from({length:Math.min(batch,ids.length)},(_,i)=>ids[(start+i)%ids.length]),next:(start+batch)%ids.length};
}
// API responses are authoritative only for a successful videos.list response.
// Missing IDs from a successful explicitly requested batch are unavailable.
export function inspectApiVideo(id,items,now=Date.now()){
 const v=items.find(x=>x.id===id);
 if(!v||v.snippet?.channelId!==CHANNEL||v.status?.privacyStatus!=='public')return {id,state:'unavailable'};
 const s=v.snippet,l=v.liveStreamingDetails,title=clean(s.title);
 if(!title||s.liveBroadcastContent==='upcoming'||l?.scheduledStartTime&&!l.actualStartTime)return {id,state:'unknown'};
 const live=s.liveBroadcastContent==='live'||!!(l?.actualStartTime&&!l?.actualEndTime);
 const published=l?.actualStartTime||s.publishedAt;
 if(!Number.isFinite(Date.parse(published))||Date.parse(published)>now+5*60000)return {id,state:'unknown'};
 const video={id,title,published,source:l||live?'streams':'videos',live};
 return {id,state:'public',video,...(live?{live:{status:'live',id,title,published,embeddable:v.status?.embeddable!==false}}:{})};
}
