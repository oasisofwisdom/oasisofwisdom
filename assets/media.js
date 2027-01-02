/* Public sermon library and on-demand radio. No audio files are copied to Oasis hosting. */
(function(global){
'use strict';
const $=(s,p=document)=>p.querySelector(s);
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const https=v=>{try{let u=new URL(v);return u.protocol==='https:'?u.href:''}catch{return ''}};
const podcastVideoIds=new Set(),unavailableVideoIds=new Set();
function rememberUnavailableIds(ids){if(!Array.isArray(ids))return;unavailableVideoIds.clear();for(const id of ids)if(/^[A-Za-z0-9_-]{11}$/.test(id))unavailableVideoIds.add(id)}
function rememberPodcastIds(ids){for(const id of Array.isArray(ids)?ids:[])if(/^[A-Za-z0-9_-]{11}$/.test(id))podcastVideoIds.add(id)}
const rssURL='https://anchor.fm/s/b3f408cc/podcast/rss';
const key='oasis-podcast-catalog-v1',rateKey='oasis-sermon-playback-rate',RSS_REFRESH_MS=60*1000;
const speeds=[0.75,1,1.25,1.5,1.75,2];
const speedOptions=()=>speeds.map(n=>'<option value="'+n+'"'+(n===1?' selected':'')+'>'+n+'×</option>').join('');
const icons={
 play:'<path d="M8 5v14l12-7z" fill="currentColor" stroke="none"/>',
 pause:'<path d="M8 5v14M16 5v14" stroke-width="3"/>',
 back:'<path d="M3 11a9 9 0 1 1 2 7M3 5v6h6"/><text x="12" y="15.5" font-size="8" font-weight="700" fill="currentColor" stroke="none" text-anchor="middle">15</text>',
 forward:'<path d="M21 11a9 9 0 1 0-2 7M21 5v6h-6"/><text x="12" y="15.5" font-size="8" font-weight="700" fill="currentColor" stroke="none" text-anchor="middle">15</text>',
 download:'<path d="M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4"/>',
 next:'<path d="m6 5 10 7-10 7z" fill="currentColor" stroke="none"/><path d="M19 5v14"/>',
 save:'<path d="M6 4h12v16l-6-4-6 4z"/>',
 saved:'<path d="M6 4h12v16l-6-4-6 4z" fill="currentColor" stroke="none"/>',
 video:'<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m10 9 5 3-5 3z" fill="currentColor" stroke="none"/>',
 close:'<path d="m6 6 12 12M18 6 6 18"/>'
};
const icon=name=>'<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round" aria-hidden="true" focusable="false">'+icons[name]+'</svg>';
const control=(id,name,label,cls='',text='')=>'<button type="button" id="'+id+'" class="podcast-control '+cls+'" aria-label="'+label+'" title="'+label+'" disabled>'+icon(name)+(text?'<span>'+text+'</span>':'')+'</button>';
const timeline=prefix=>'<div class="podcast-progress"><input id="'+prefix+'-progress" type="range" min="0" max="1" step="1" value="0" aria-label="Sermon playback position" disabled><div class="podcast-time"><span id="'+prefix+'-elapsed">0:00</span><span id="'+prefix+'-duration">—</span></div></div>';
const skipButton=(id,direction)=>control(id,direction,direction==='back'?'Back 15 seconds':'Forward 15 seconds','podcast-skip');
const watchButton=id=>'<button type="button" id="'+id+'" class="podcast-watch" hidden disabled title="Video recording available">'+icon('video')+'<span>Watch video</span></button>';
function clockLabel(value){if(!Number.isFinite(value)||value<0)return '—';const n=Math.floor(value),h=Math.floor(n/3600),m=Math.floor(n/60)%60,sec=String(n%60).padStart(2,'0');return (h?h+':'+String(m).padStart(2,'0'):m)+':'+sec}
function clampedPosition(position,duration){const n=Math.max(0,Number(position)||0);return Number.isFinite(duration)&&duration>=0?Math.min(n,duration):n}
function applyPlaybackRate(audio,value){const rate=speeds.includes(Number(value))?Number(value):1;audio.defaultPlaybackRate=rate;audio.playbackRate=rate;return rate}
function getSavedRate(){try{const rate=Number(localStorage.getItem(rateKey));return speeds.includes(rate)?rate:1}catch{return 1}}
const normal=v=>String(v||'').normalize('NFKC').toLowerCase().replace(/[’']/g,'').replace(/&/g,' and ').replace(/[^a-z0-9]+/g,' ').trim();
function dateStr(v){const d=new Date(v);return Number.isFinite(d.valueOf())?d.toISOString().slice(0,10):''}
function dateLabel(v){if(!v)return '';const d=new Date(v+'T00:00:00Z');return Number.isFinite(d.valueOf())?new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}).format(d):''}
function durationLabel(v){if(!v)return '';const parts=String(v).split(':').map(Number);if(parts.some(n=>!Number.isFinite(n)||n<0))return '';let sec=parts.reduce((s,n)=>s*60+n,0);return sec>0?(sec>=3600?Math.floor(sec/3600)+'h ':'')+Math.floor(sec%3600/60)+'m':''}
const titleParts=t=>{let [name,...rest]=String(t||'').split('|');return {name:name.trim(),speaker:rest.join('|').trim()}};
function parseRSS(xml){
 const doc=new DOMParser().parseFromString(xml,'application/xml');
 if(doc.querySelector('parsererror'))throw Error('Invalid podcast feed');
 const channel=doc.querySelector('channel');if(!channel)throw Error('Podcast channel missing');
 const field=(n,k)=>Array.from(n.children).find(x=>x.localName===k);
 const val=(n,k)=>field(n,k)?.textContent?.trim()||'';
 const rssArtwork=n=>{const images=Array.from(n.children).filter(x=>x.localName==='image'||x.localName==='thumbnail');return images.map(x=>https(x.getAttribute('href')||x.getAttribute('url')||val(x,'url'))).find(Boolean)||''};
 const list=Array.from(channel.children).filter(x=>x.localName==='item').map(item=>{
  const enc=field(item,'enclosure'),audio=https(enc?.getAttribute('url')),type=enc?.getAttribute('type')||'';
  if(!audio||!type.startsWith('audio/'))return null;
  const title=val(item,'title').replace(/\s+/g,' ');if(!title)return null;
  return {id:val(item,'guid')||audio,title,date:dateStr(val(item,'pubDate')),published:dateStr(val(item,'pubDate'))?new Date(val(item,'pubDate')).toISOString():'',duration:val(item,'duration'),audio,url:https(val(item,'link')),artwork:rssArtwork(item),youtubeId:videoIdFromText(val(item,'description')+' '+val(item,'encoded'))};
 }).filter(Boolean);
 if(!list.length)throw Error('No podcast audio available');
 return {podcast:list,artwork:rssArtwork(channel),channel:val(channel,'title')};
}
function podcastCover(track,showArtwork){const valid=v=>https(v)&&!/^https:\/\/(?:[^/]*\.)?(?:ytimg\.com|youtube\.com|youtube-nocookie\.com)(?:\/|$)/i.test(v);return [track?.artwork,showArtwork].find(valid)||''}
function normalizePodcast(arr){return (Array.isArray(arr)?arr:[]).filter(x=>x&&x.title&&https(x.audio)).map(x=>({...x,id:String(x.id||x.audio),audio:https(x.audio),url:https(x.url),...(podcastVideoIds.has(x.youtubeId)?{youtubePodcastId:x.youtubeId,youtubeId:''}:{})}))}
function mergePodcast(...lists){
 const rows=[],seen=new Set(),audioSeen=new Set();
 for(const list of lists)for(const row of normalizePodcast(list)){if(seen.has(row.id)||audioSeen.has(row.audio))continue;seen.add(row.id);audioSeen.add(row.audio);rows.push(row)}
 return rows.sort((a,b)=>(b.published||b.date||'').localeCompare(a.published||a.date||''));
}
// A full origin response is authoritative; only supplement it with newer server entries
// when the browser has received an older cached copy of the feed.
function supplementPodcast(origin,server){
 const rows=normalizePodcast(origin),latest=Math.max(0,...rows.map(r=>Date.parse(r.published||r.date)||0));
 return mergePodcast(rows,normalizePodcast(server).filter(r=>(Date.parse(r.published||r.date)||0)>latest));
}
function videoIdFromText(value){const m=String(value||'').match(/(?:https?:\/\/)?(?:www\.|m\.)?(?:youtube\.com\/(?:watch\?v=|live\/|embed\/)|youtu\.be\/)([A-Za-z0-9_-]{11})(?![A-Za-z0-9_-])/i);return m?.[1]||''}
function mergeVideo(dynamic,archive){const rows=new Map(normalizeVideo(archive).map(v=>[v.videoId,v]));for(const v of normalizeVideo(dynamic)){const old=rows.get(v.videoId)||{};rows.set(v.videoId,{...old,...v,thumbnail:v.thumbnail||old.thumbnail||'',audioTitle:v.audioTitle||old.audioTitle||'',date:old.date||v.date||'',sortDate:v.published||old.date||'',streamOrder:undefined})}return [...rows.values()].sort((a,b)=>(b.sortDate||b.date||'').localeCompare(a.sortDate||a.date||'')||(a.streamOrder??1e5)-(b.streamOrder??1e5)).map((v,i)=>({...v,streamOrder:i}))}
function normalizeVideo(arr){return (Array.isArray(arr)?arr:[]).filter(x=>x&&x.source==='youtube-live'&&x.title&&!podcastVideoIds.has(x.videoId)&&!unavailableVideoIds.has(x.videoId)&&/^[A-Za-z0-9_-]{11}$/.test(x.videoId)).map(x=>({...x,thumbnail:https(x.thumbnail)}))}
// Preserve sermon/series identifiers and preacher names. Match complete titles or an explicit
// archive alias, not loose keywords. Keep alternate video recordings within the same card.
const sermonKey=v=>normal(String(v||'').replace(/\b(?:rev|reverend)\.?\s+/gi,'rev ').replace(/\b(?:bro|brother)\.?\s+/gi,'bro '));
const sermonKeys=x=>new Set([sermonKey(x.title),sermonKey(x.audioTitle)].filter(Boolean));
const intersects=(a,b)=>[...a].some(k=>b.has(k));
function closeRecording(a,b){const da=Date.parse(a.date||a.published||a.sortDate||''),db=Date.parse(b.date||b.published||b.sortDate||'');return !Number.isFinite(da)||!Number.isFinite(db)||Math.abs(da-db)<=21*86400000}
function combine(podcast,video,manual=[]){
 const audioRows=[],audioSeen=new Set(),rows=[],videos=normalizeVideo(video),seen=new Set();
 for(const a of normalizePodcast(podcast)){if(audioSeen.has(a.id)||audioSeen.has(a.audio))continue;audioSeen.add(a.id);audioSeen.add(a.audio);const r={...a,key:'a:'+a.id,recordings:[]};audioRows.push(r);rows.push(r)}
 for(const m of manual||[]){const u=https(m.url),id=videoIdFromText(u);if(id&&!podcastVideoIds.has(id)&&!unavailableVideoIds.has(id)&&m.title)videos.push({...m,videoId:id,source:'youtube-live',external:u,thumbnail:''})}
 // Prefer explicit podcast links or curated archive matches, then the newest channel recordings.
 videos.sort((a,b)=>Number(audioRows.some(r=>r.youtubeId===b.videoId))-Number(audioRows.some(r=>r.youtubeId===a.videoId))||Number(!!b.audioTitle)-Number(!!a.audioTitle)||(a.streamOrder??1e9)-(b.streamOrder??1e9));
 for(const v of videos){
  if(seen.has(v.videoId))continue;seen.add(v.videoId);
  const keys=sermonKeys(v);
  const linked=audioRows.filter(a=>a.youtubeId===v.videoId);
  const candidates=audioRows.filter(a=>(!a.youtubeId||a.youtubeId===v.videoId||a.recordings.some(x=>intersects(sermonKeys(x),keys)&&closeRecording(x,v)))&&intersects(sermonKeys(a),keys)&&closeRecording(a,v));
  let row=linked.length===1?linked[0]:candidates.length===1?candidates[0]:null;
  // Multiple uploads of the same sermon stay on one card, but distant dates or ambiguous episodes remain separate.
  if(!row){const groups=rows.filter(r=>r.recordings?.some(x=>intersects(sermonKeys(x),keys)&&closeRecording(x,v)));if(groups.length===1)row=groups[0]}
  if(!row){row={...v,key:'v:'+v.videoId,recordings:[]};rows.push(row)}
  row.recordings.push(v);
  if(row.recordings.length===1){Object.assign(row,{videoId:v.videoId,thumbnail:v.thumbnail,thumbSheet:v.thumbSheet,thumbCol:v.thumbCol,thumbRow:v.thumbRow,streamOrder:v.streamOrder,videoTitle:v.title,sortDate:v.published||v.sortDate||v.date||''})}
  else {row.streamOrder=Math.min(row.streamOrder??Infinity,v.streamOrder??Infinity);const date=v.published||v.sortDate||v.date||'';if(date>(row.sortDate||''))row.sortDate=date}
 }
 for(const m of manual||[]){const u=https(m.url);if(!u||videoIdFromText(u)||rows.some(r=>sermonKey(r.title)===sermonKey(m.title)))continue;
  rows.push({key:'m:'+m.slug,title:m.title,date:m.date||'',preacher:m.preacher,description:m.description,external:u,recordings:[]});
 }
 return rows.sort((a,b)=>(b.published||b.date||b.sortDate||'').localeCompare(a.published||a.date||a.sortDate||''));
}
function savedYouTubeId(value){try{const u=new URL(value);if(u.protocol!=='https:')return '';const host=u.hostname.toLowerCase();let id='';if(['youtube.com','www.youtube.com','m.youtube.com','youtube-nocookie.com','www.youtube-nocookie.com'].includes(host)){id=u.pathname==='/watch'?u.searchParams.get('v'):u.pathname.match(/^\/(?:live|embed|shorts)\/([^/]+)\/?$/)?.[1]}else if(host==='youtu.be')id=u.pathname.slice(1).split('/')[0];return /^[A-Za-z0-9_-]{11}$/.test(id||'')?id:''}catch{return ''}}
function directAudio(value){try{const u=new URL(value);return u.protocol==='https:'&&(/\.(?:mp3|m4a|aac|ogg|opus|wav|flac)$/i.test(u.pathname)||u.hostname==='anchor.fm'&&/\/podcast\/play\//.test(u.pathname))?u.href:''}catch{return ''}}
function resolveSaved(rows,url,title){
 const safe=https(url);if(!safe)return null;const videoId=savedYouTubeId(safe);
 const matched=rows.filter(r=>videoId?(r.videoId===videoId||r.youtubeId===videoId||r.youtubePodcastId===videoId||r.recordings?.some(v=>v.videoId===videoId)):[r.audio,r.url,r.external].some(x=>x&&https(x)===safe));
 if(matched.length===1&&(matched[0].audio||matched[0].videoId))return {...matched[0]};
 if(videoId&&unavailableVideoIds.has(videoId))return null;
 if(videoId)return podcastVideoIds.has(videoId)?{title:title||'Saved sermon',external:safe}:{title:title||'Saved sermon',videoId};
 const audio=directAudio(safe);return audio?{title:title||'Saved sermon',audio}:null;
}
function createSavedPlayer(radio,opts={}){
 const params=new URLSearchParams(location.hash.slice(1)),url=opts.portal?opts.saved?.url:params.get('saved'),title=String(opts.portal?opts.saved?.title||'Saved sermon':params.get('title')||'Saved sermon').slice(0,300);
 if(!url||!https(url))return null;const main=document.getElementById(opts.portal?'portal-pane':'main');if(!main)return null;
 const panel=document.createElement('section');panel.className='wrap ops-section';panel.id='saved-sermon-player';
 panel.style.padding='18px 0';main.prepend(panel);let current=null,first=true;
 function paint(rows){current=resolveSaved(rows,url,title);const label=current?.title||title;
 panel.innerHTML='<article class="card"><div class="split"><div><p class="eyebrow">My saved sermon</p><h2>'+esc(label)+'</h2></div>'+(opts.portal?'<button type="button" class="btn outline small" data-pane="word">Back to saved sermons</button>':'<a class="btn outline small" href="/member/">Back to My Oasis</a>')+'</div>'+(current?'<p>Choose how to play this message.</p><div class="sermon-buttons">'+(current.videoId?'<button type="button" class="btn" data-saved-watch>▶ Watch video</button>':'')+(current.audio?'<button type="button" class="btn outline" data-saved-listen>♫ Listen to audio</button>':'')+(current.external&&!current.videoId&&!current.audio?'<a class="btn outline" target="_blank" rel="noopener" href="'+esc(current.external)+'">Open YouTube podcast</a>':'')+'</div>':'<p>This saved link is not currently available as an in-site audio or video recording. Search the sermon library for the message.</p><a class="btn outline" href="#sermons">Browse sermon library</a>')+'</article>';
 if(first){first=false;panel.scrollIntoView({block:'start'})}
 }
 panel.addEventListener('click',e=>{if(!current)return;const b=e.target.closest('button');if(b?.hasAttribute('data-saved-watch'))openVideo(current,radio,true);else if(b?.hasAttribute('data-saved-listen')){radio.play(current);document.getElementById('radio')?.scrollIntoView({behavior:'smooth',block:'nearest'})}});
 return {set(podcast,video,manual){paint(combine(podcast,video,manual))}};
}
function getCache(){try{const c=JSON.parse(localStorage.getItem(key)||'null');if(c&&Array.isArray(c.podcast)&&Date.now()-c.saved<24*3600*1000)return c}catch{}return null}
function saveCache(c){try{localStorage.setItem(key,JSON.stringify({...c,saved:Date.now()}))}catch{}}
async function snapshot(root=''){const r=await fetch(root+'assets/sermon-catalog.json',{cache:'no-cache'});if(!r.ok)throw Error('Sermon archive unavailable');const data=await r.json();rememberPodcastIds(data.podcast_video_ids);return data}
// Revalidate the origin rather than the local/browser cache. The minute key also
// prevents a previously cached CDN response from surviving successive checks.
const podcastFlights=new Map();
async function refreshPodcast(settings){
 const src=https(settings?.podcast_rss)||rssURL;if(podcastFlights.has(src))return podcastFlights.get(src);
 const flight=(async()=>{
  const url=new URL(src);url.searchParams.set('oasis_refresh',String(Math.floor(Date.now()/RSS_REFRESH_MS)));
  const options={signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(12000):undefined,cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer'};
  let c;try{const r=await fetch(url.href,options);if(!r.ok)throw Error('Podcast feed unavailable');c=parseRSS(await r.text())}
  catch{const r=await fetch(src,{...options,signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(12000):undefined});if(!r.ok)throw Error('Podcast feed unavailable');c=parseRSS(await r.text())}
  saveCache(c);return c;
 })().finally(()=>podcastFlights.delete(src));podcastFlights.set(src,flight);return flight;
}
// The official feed wraps the underlying audio CDN URL. Download directly from
// that CDN where possible, with no member credentials or identifiers attached.
function downloadSources(track){
 const raw=https(track?.audio);if(!raw)return [];const u=new URL(raw);
 if(u.hostname==='d3ctxlq1ktw2nl.cloudfront.net'&&/\.(mp3|m4a|aac|ogg|opus|wav|flac)$/i.test(u.pathname))return [raw];
 if(u.hostname!=='anchor.fm'||!u.pathname.startsWith('/s/b3f408cc/podcast/play/'))return [];
 const embedded=u.pathname.match(/^\/s\/b3f408cc\/podcast\/play\/\d+\/(.+)$/)?.[1];
 if(embedded){try{const direct=https(decodeURIComponent(embedded)),d=new URL(direct);if(d.hostname==='d3ctxlq1ktw2nl.cloudfront.net'&&/\.(mp3|m4a|aac|ogg|opus|wav|flac)$/i.test(d.pathname))return [direct,raw]}catch{}}
 return [raw];
}
function downloadFilename(track,source,type=''){
 const u=new URL(source);const ext=u.pathname.match(/\.(mp3|m4a|aac|ogg|opus|wav|flac)$/i)?.[1]?.toLowerCase()||({'audio/mp4':'m4a','audio/x-m4a':'m4a','audio/aac':'aac','audio/ogg':'ogg','audio/wav':'wav','audio/flac':'flac'}[type.split(';')[0]]||'mp3');
 const parts=titleParts(track.title);
 const base=[parts.name,parts.speaker||track.preacher].filter(Boolean).join(' - ').normalize('NFKC').replace(/[<>:"/\\|?*\u0000-\u001f\u007f]/g,' ').replace(/\s+/g,' ').trim().replace(/[. ]+$/,'');
 return ((base||'Oasis sermon').slice(0,160).trim().replace(/[. ]+$/,'')||'Oasis sermon')+'.'+ext;
}
async function downloadEpisode(track){
 const sources=downloadSources(track);if(!sources.length)throw Error('Download unavailable');
 const save=async(response,source)=>{
  if(!response.ok)throw Error('Download unavailable');
  const type=response.headers.get('content-type')||'';if(type&&!/^(audio\/|application\/octet-stream|binary\/octet-stream)/i.test(type))throw Error('Not audio');
  const blob=await response.blob();if(!blob.size)throw Error('Empty audio');
  const href=URL.createObjectURL(blob),a=document.createElement('a');
  a.href=href;a.download=downloadFilename(track,source,type);document.body.append(a);a.click();a.remove();
  setTimeout(()=>URL.revokeObjectURL(href),60000);
 };
 const options={credentials:'omit',referrerPolicy:'no-referrer'};
 for(const source of sources){try{await save(await fetch(source,options),source);return}catch{}}
 // Some podcast CDNs play audio but do not permit cross-origin file reads.
 // The bounded catalogue-only relay uses the public episode ID, never a supplied URL.
 const config=global.OASIS_CONFIG||{},base=https(config.supabaseUrl);
 if(publicEpisodeId.test(track.id||'')&&base&&config.supabaseAnonKey){
  const u=new URL('functions/v1/oasis-sermon-download',base.endsWith('/')?base:base+'/');u.searchParams.set('id',track.id);
  await save(await fetch(u.href,{...options,headers:{apikey:config.supabaseAnonKey}}),sources[0]);return;
 }
 throw Error('Download unavailable');
}
const radioMarkup=(art='assets/logo.png')=>'<div class="radio-now"><div class="radio-cover"><img src="'+esc(art)+'" alt="Oasis podcast artwork"><div><h3 id="now-title">Ready to listen?</h3><p id="now-meta">Choose a recent or random message.</p>'+watchButton('radio-watch')+'<div data-library-radio></div></div></div>'+timeline('radio')+'<div class="radio-transport">'+skipButton('radio-back','back')+control('radio-toggle','play','Play','podcast-play')+skipButton('radio-forward','forward')+'</div><div class="radio-playback-settings"><label for="sermon-speed">Speed <select id="sermon-speed" aria-label="Playback speed">'+speedOptions()+'</select></label>'+'<div class="radio-secondary-actions">'+control('radio-save','save','Save to My Oasis','podcast-save','Save to My Oasis')+control('radio-download','download','Download sermon','podcast-download','Download')+'</div></div><p id="radio-status" class="media-status podcast-status" role="status" aria-live="polite">Loading podcast catalogue…</p></div><div class="radio-actions"><button id="shuffle-sermon" class="btn gold" disabled>Play a random sermon</button><button id="next-sermon" class="btn light" disabled>Next message</button></div><label class="radio-autonext"><input id="radio-autonext" type="checkbox" checked> Keep playing random messages</label><section class="radio-discover"><h3>Latest audio sermons</h3><div id="latest-audio-list" class="radio-results"><p>Loading episodes…</p></div><label for="radio-search">Find a sermon</label><input type="search" id="radio-search" placeholder="Search titles, speakers or topics" autocomplete="off"><div id="radio-search-results" class="radio-results" aria-live="polite" hidden></div><button class="btn light small" id="radio-search-more" hidden>Show more results</button></section>';
function latestAudio(rows){const seen=new Set();return normalizePodcast(rows).sort((a,b)=>(Date.parse(b.published||b.date)||0)-(Date.parse(a.published||a.date)||0)).filter(x=>{if(seen.has(x.id)||seen.has(x.audio))return false;seen.add(x.id);seen.add(x.audio);return true}).slice(0,3)}
function sermonMatches(row,query){const terms=normal(query).split(' ').filter(Boolean),hay=normal([row.title,row.preacher,row.description,row.date,row.audioTitle,...(row.recordings||[]).map(v=>v.title)].join(' '));return terms.every(t=>hay.includes(t))}
let player=null,disposeMount=()=>{},portalMode=false,portalMediaAction=null,portalSaveAction=null,portalIsSaved=null;
const handoffKey='oasis-podcast-handoff-v1',publicEpisodeId=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function readHandoff(){try{const x=JSON.parse(sessionStorage.getItem(handoffKey)||'null');if(x&&publicEpisodeId.test(x.id||'')&&Number.isFinite(x.position)&&x.position>=0&&x.position<=86400&&Number.isFinite(x.saved)&&Date.now()-x.saved>=0&&Date.now()-x.saved<2*3600000)return x;sessionStorage.removeItem(handoffKey)}catch{}return null}
function clearHandoff(){try{sessionStorage.removeItem(handoffKey)}catch{}}
function recordMedia(kind,id){
 if(global.OasisAnalytics?.record)return global.OasisAnalytics.record(kind,id,'media');
 // My Oasis remains untracked apart from explicit public sermon actions. No member identity,
 // portal path, referrer, saved link or authenticated credentials are sent.
 if(!portalMode||navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true)return;
 if(kind==='podcast_play'&&!publicEpisodeId.test(id)||kind==='video_open'&&!/^[A-Za-z0-9_-]{11}$/.test(id)||!['podcast_play','video_open'].includes(kind))return;
 try{if(localStorage.getItem('oasis-basic-analytics')==='no')return}catch{}
 const ua=navigator.userAgent||'',device=!ua?'unknown':/iPad|Tablet|Android(?!.*Mobile)/i.test(ua)||/Macintosh/.test(ua)&&navigator.maxTouchPoints>1?'tablet':/Mobile|iPhone|Android/i.test(ua)?'mobile':'desktop';
 try{global.OasisAPI?.rpc('oasis_analytics_count',{p_kind:kind,p_page:'media',p_item:id,p_device:device,p_source:'direct'},false)?.catch(()=>{})}catch{}
}
// These additional anonymous aggregates use a separate, bounded write RPC. No account,
// playback session ID, saved URL, title, browser ID or referrer is transmitted.
function recordExtra(kind,id,seconds=0){
 const audioKind=['audio_download','audio_save','audio_duration'].includes(kind),videoKind=['video_save','video_duration','live_duration'].includes(kind);
 if(!audioKind&&!videoKind||audioKind&&!publicEpisodeId.test(id||'')||videoKind&&!/^[A-Za-z0-9_-]{11}$/.test(id||''))return;
 if(navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true)return;
 try{if(localStorage.getItem('oasis-basic-analytics')==='no')return}catch{}
 if(/[?&#](?:code|token|token_hash|access_token|refresh_token|error|error_code)=/i.test(location.search+location.hash))return;
 const duration=kind.endsWith('_duration');if(duration&&(!Number.isFinite(seconds)||seconds<1))return;
 const config=global.OASIS_CONFIG||{},base=String(config.supabaseUrl||'').replace(/\/$/,'');
 if(!/^https:\/\/[a-z0-9-]+\.supabase\.co$/i.test(base)||!config.supabaseAnonKey||typeof fetch!=='function')return;
 const headers={apikey:config.supabaseAnonKey,'Content-Type':'application/json'};if(config.supabaseAnonKey.startsWith('eyJ'))headers.Authorization='Bearer '+config.supabaseAnonKey;
 try{fetch(base+'/rest/v1/rpc/oasis_media_activity',{method:'POST',headers,body:JSON.stringify({p_kind:kind,p_item:audioKind?String(id).toLowerCase():id,p_seconds:duration?Math.min(14400,Math.floor(seconds)):0}),credentials:'omit',keepalive:true,cache:'no-store',referrerPolicy:'no-referrer'}).catch(()=>{})}catch{}
}
function recordSave(id){if(publicEpisodeId.test(id||''))recordExtra('audio_save',id);else if(/^[A-Za-z0-9_-]{11}$/.test(id||''))recordExtra('video_save',id)}
// Track actual advancing media time, excluding seeks and buffering. Submit one measured
// segment at pause/end/exit; no identifier is required. Time is adjusted for playback rate.
function playbackMeter(send,clock=()=>Date.now()){
 let baseline=null,seconds=0;
 return {sample(position,rate=1){const now=clock();if(!Number.isFinite(position)||!Number.isFinite(rate)||rate<=0){baseline=null;return}if(baseline){const elapsed=Math.max(0,(now-baseline.at)/1000),delta=position-baseline.position;if(delta>0&&elapsed>0&&delta<=elapsed*rate+1.2)seconds+=Math.min(elapsed,delta/rate)}baseline={position,at:now}},
 reset(){baseline=null},flush(){baseline=null;const value=Math.min(14400,Math.floor(seconds));seconds=0;if(value>=1)send(value)}};
}
function sermonNoteLink(row,kind){
 const id=kind==='video'?row?.videoId:row?.id;
 if(!id)return '';
 return '/app/?view='+kind+'&id='+encodeURIComponent(String(id));
}
function attachSermonNote(parent,row,kind='audio'){
 if(!parent||!row)return;
 const stable=kind==='audio'&&publicEpisodeId.test(row.id||'')?'sermon:audio:'+String(row.id).slice(0,100):kind==='video'&&videoIdOK(row.videoId)?'sermon:video:'+row.videoId:'';
 if(!stable)return;if(parent.dataset.noteRef===stable)return;parent.dataset.noteRef=stable;parent.textContent='';
 // The public media document must not read a member session. Route to the dedicated
 // PWA for private video notes; the portal's audio composer uses its own authenticated RPC.
 if(!portalMode||kind==='video'){
  const a=document.createElement('a');a.className='video-action';a.href=sermonNoteLink(row,kind);a.textContent='Take sermon notes in My Oasis';parent.append(a);return;
 }
 const toggle=document.createElement('button');toggle.type='button';toggle.className='video-action';toggle.textContent='Take sermon notes';parent.append(toggle);
 let editor;
 toggle.onclick=()=>{
  if(editor){editor.hidden=!editor.hidden;toggle.textContent=editor.hidden?'Take sermon notes':'Hide sermon notes';return}
  editor=document.createElement('div');editor.className='website-sermon-note';const text=document.createElement('textarea'),status=document.createElement('p'),save=document.createElement('button');text.placeholder='Write down what stands out to you…';text.setAttribute('aria-label','Sermon notes');text.maxLength=20000;text.disabled=true;save.type='button';save.className='btn';save.textContent='Save note';save.disabled=true;status.setAttribute('role','status');status.textContent='Loading your note…';editor.append(text,save,status);parent.append(editor);toggle.textContent='Hide sermon notes';let prior;
  const reveal=()=>{if(document.activeElement===text){const d=editor.closest('.oasis-mini-player'),v=global.visualViewport;if(d&&v){d.style.setProperty('--oasis-note-viewport',v.height+'px');d.style.setProperty('--oasis-note-top',v.offsetTop+'px')}}if(document.activeElement===text)setTimeout(()=>{if(document.activeElement===text)text.scrollIntoView({block:'center',inline:'nearest'})},120)};
  text.addEventListener('focus',reveal);const viewport=global.visualViewport;
  const resize=()=>{if(!editor.isConnected){viewport?.removeEventListener('resize',resize);return}reveal()};viewport?.addEventListener('resize',resize);
  global.OasisAPI.rpc('oasis_personal_journal',{action:'list',payload:{}},true).then(rows=>{if(!editor.isConnected)return;prior=rows.find(x=>x.kind==='note'&&x.ref===stable);text.value=prior?.body||'';text.disabled=false;save.disabled=false;status.textContent='Your notes sync to your My Oasis account.';editor.scrollIntoView({block:'nearest'})}).catch(e=>{status.textContent=e.message||'Could not load your note.'});
  save.onclick=async()=>{if(!text.value.trim())return;save.disabled=true;try{prior=await global.OasisAPI.rpc('oasis_personal_journal',{action:'save',payload:{kind:'note',ref:stable,title:String(row.title||'Sermon').slice(0,180),body:text.value,color:'',bookmarked:false,...(prior?{id:prior.id,expected_updated_at:prior.updated_at}:{})}},true);status.textContent=prior._pending?'Saved offline · syncs when connected.':'Saved to your My Oasis account.'}catch(e){status.textContent=e.message||'Could not save.'}finally{save.disabled=false}};
 };
}
function createRadio(el,root){el.innerHTML=radioMarkup(root+'assets/logo.png');const radio=ensurePlayer();radio.bind(el);return radio}
function ensurePlayer(){
 if(!player){
  const dock=document.createElement('aside');dock.id='oasis-mini-player';dock.className='oasis-mini-player';dock.hidden=true;dock.setAttribute('aria-label','Podcast mini-player');
  dock.innerHTML='<div class="mini-player-top"><img id="mini-art" src="/assets/logo.png" alt=""><div class="mini-player-text"><strong id="mini-title"></strong><small id="mini-meta"></small></div>'+control('mini-save','save','Save to My Oasis','mini-save')+'<button type="button" class="podcast-control mini-close" id="mini-close" aria-label="Close podcast player" title="Close player">'+icon('close')+'</button></div><audio id="sermon-audio" class="sermon-audio" preload="none" playsinline aria-label="Podcast audio"></audio>'+timeline('mini')+'<div class="mini-player-tools"><select id="mini-speed" aria-label="Mini-player playback speed" title="Playback speed">'+speedOptions()+'</select>'+skipButton('mini-back','back')+control('mini-toggle','play','Play','podcast-play')+skipButton('mini-forward','forward')+control('mini-next','next','Next random sermon')+control('mini-download','download','Download sermon','podcast-download')+'</div><div class="mini-player-bottom"><span id="mini-status" role="status"></span>'+watchButton('mini-watch')+'<a id="mini-media-link" href="/media/#radio">Media Centre</a></div>';
  document.body.append(dock);const noteHost=document.createElement('div');noteHost.className='website-sermon-note-host';dock.append(noteHost);const audio=$('#sermon-audio',dock);
  let tracks=[],linkedRows=[],bag=[],current=null,tracked=false,rate=getSavedRate(),auto=true,host=null,artwork='',message='Loading podcast catalogue…',generation=0,pending=readHandoff(),pendingSeek=null,lastSaved=0,suspended=false,lastSessionPosition=0,downloading=false,downloadMessage='',downloadFailed=false,saving=false,saveNotice='';
  const meter=playbackMeter(seconds=>{if(current&&tracks.some(t=>t.id===current.id&&t.audio===current.audio))recordExtra('audio_duration',current.id,seconds)});
  const miniTitle=$('#mini-title',dock),miniMeta=$('#mini-meta',dock),miniStatus=$('#mini-status',dock),mediaLink=$('#mini-media-link',dock);
  mediaLink.onclick=e=>{if(portalMode&&portalMediaAction){e.preventDefault();portalMediaAction()}};
  const detail=t=>{const parts=titleParts(t.title);return [parts.speaker||t.preacher,dateLabel(t.date),durationLabel(t.duration)].filter(Boolean).join(' · ')||'Wonders of Wisdom Hour'};
  function paintProgress(){
   const duration=Number(audio.duration),position=clampedPosition(pendingSeek??audio.currentTime,duration);
   for(const [parent,prefix] of [[dock,'mini'],[host,'radio']]){
    if(!parent?.isConnected)continue;
    const range=$('#'+prefix+'-progress',parent);range.disabled=!current||!Number.isFinite(duration)||duration<=0;
    range.max=String(!range.disabled?duration:1);
    if(range.dataset.scrubbing!=='1'){range.value=String(current?position:0);$('#'+prefix+'-elapsed',parent).textContent=clockLabel(current?position:0)}
    range.style?.setProperty('--played',(Number.isFinite(duration)&&duration>0?Math.min(100,100*Number(range.value)/duration):0)+'%');
    $('#'+prefix+'-duration',parent).textContent=current?clockLabel(duration):'—';
   }
  }
  function paintToggle(button){
   const playing=!!current&&!audio.paused&&!audio.ended,label=playing?'Pause':'Play';
   button.disabled=!current;button.innerHTML=icon(playing?'pause':'play');button.setAttribute('aria-label',label);button.title=label;
  }
  function paintDownload(button){
   button.disabled=downloading||!downloadSources(current).length;button.setAttribute('aria-busy',String(downloading));
   button.title=downloading?'Preparing download':button.disabled?'Select an official podcast episode to download':'Download sermon';
  }
  async function download(){
   if(downloading||!downloadSources(current).length)return;
   const track=current;downloading=true;downloadFailed=false;downloadMessage='Preparing download…';paint();
   try{await downloadEpisode(track);recordExtra('audio_download',track.id);downloadMessage='Download started.'}catch{downloadFailed=true;downloadMessage='Named download temporarily unavailable.'}
   finally{downloading=false;paint();const feedback=downloadMessage;setTimeout(()=>{if(!downloading&&!downloadFailed&&downloadMessage===feedback){downloadMessage='';paint()}},10000)}
  }
  // The native audio element owns playback, including when the page is hidden.
  // Media Session exposes reliable playback/rate/seek state to supported Android controls.
  function syncMediaSession(force=false){
   try{
    const ms=navigator.mediaSession;if(!ms)return;
    const state=!current?'none':audio.paused||audio.ended?'paused':'playing';
    if(ms.playbackState!==state)ms.playbackState=state;
    if(!current){ms.setPositionState?.();return}
    const duration=Number(audio.duration),position=clampedPosition(pendingSeek??audio.currentTime,duration),playbackRate=Number(audio.playbackRate)||rate;
    if(Number.isFinite(duration)&&duration>0&&(force||Date.now()-lastSessionPosition>=4000)){
     ms.setPositionState?.({duration,position,playbackRate});lastSessionPosition=Date.now();
    }
   }catch{}
  }
  function seekTo(value){
   meter.reset();if(!current||!Number.isFinite(Number(value)))return;
   const target=clampedPosition(Number(value),Number(audio.duration));
   if(audio.readyState===0)pendingSeek=target;else pendingSeek=null;
   try{audio.currentTime=target}catch{pendingSeek=target}
   persist(true);paintProgress();syncMediaSession(true);
  }
  function skip(seconds){if(current)seekTo((Number(pendingSeek??audio.currentTime)||0)+seconds)}
  function paintSave(button,compact=false){
   const saved=!!current&&portalMode&&!!portalIsSaved?.(current.audio);
   button.disabled=!current||saving||saved;button.setAttribute('aria-pressed',String(saved));button.setAttribute('aria-label',saved?'Saved to My Oasis':'Save to My Oasis');button.title=saved?'Saved to My Oasis':'Save to My Oasis';
   button.innerHTML=icon(saved?'saved':'save')+(compact?'':'<span>'+(saved?'Saved':'Save to My Oasis')+'</span>');
  }
  async function saveCurrent(){
   if(!current||saving||!https(current.audio))return;
   const track=current;saving=true;saveNotice='';paint();
   try{if(portalMode&&portalSaveAction){await portalSaveAction({url:track.audio,title:track.title,id:track.id});if(current===track)saveNotice='Saved to My Oasis.'}else{persist(true);global.location.assign(saveLink(track.audio,track.title,track.id))}}
   catch{if(current===track)saveNotice='Could not save the sermon. Please try again.'}
   finally{saving=false;paint();const notice=saveNotice;global.setTimeout?.(()=>{if(saveNotice===notice){saveNotice='';paint()}},7000)}
  }
  function paintStatus(el){
   el.textContent=downloadMessage||saveNotice||message;
   const source=downloadFailed&&downloadSources(current)[0];
   if(source)el.innerHTML=esc(downloadMessage)+' <a class="podcast-original" href="'+esc(source)+'" target="_blank" rel="noopener noreferrer">Open original audio</a>';
  }
  function paintWatch(button,row){button.hidden=!row;button.disabled=!row}
  function watchCurrent(){const row=matchedTrackVideo(current,linkedRows);if(row)openVideo(row,player)}
  function paint(){
   dock.hidden=!current;mediaLink.href=portalMode?'/member/#media':'/media/#radio';document.body.classList.toggle('oasis-listening',!!current);
   if(current){attachSermonNote(noteHost,current,'audio');miniTitle.textContent=titleParts(current.title).name;miniMeta.textContent=detail(current);paintStatus(miniStatus);const cover=podcastCover(current,artwork);if(cover)$('#mini-art',dock).src=cover}
   const video=matchedTrackVideo(current,linkedRows);paintWatch($('#mini-watch',dock),video);
   $('#mini-next',dock).disabled=!tracks.length;$('#mini-back',dock).disabled=$('#mini-forward',dock).disabled=!current;$('#mini-speed',dock).value=String(rate);paintToggle($('#mini-toggle',dock));paintDownload($('#mini-download',dock));paintSave($('#mini-save',dock),true);paintProgress();syncMediaSession(true);
   if(!host?.isConnected)return;
   $('#now-title',host).textContent=current?titleParts(current.title).name:'Ready to listen?';$('#now-meta',host).textContent=current?detail(current):'Choose a recent or random message from our podcast archive.';
   paintWatch($('#radio-watch',host),video);global.OasisDigitalLibrary?.related($('[data-library-radio]',host),current);paintStatus($('#radio-status',host));paintToggle($('#radio-toggle',host));paintDownload($('#radio-download',host));paintSave($('#radio-save',host));$('#shuffle-sermon',host).disabled=$('#next-sermon',host).disabled=!tracks.length;
   $('#sermon-speed',host).value=String(rate);$('#radio-back',host).disabled=$('#radio-forward',host).disabled=!current;$('#radio-autonext',host).checked=auto;const cover=podcastCover(current,artwork);if(cover)$('.radio-cover img',host).src=cover;paintProgress();
  }
  function persist(force=false){
   if(suspended)return;if(!force&&Date.now()-lastSaved<4000)return;
   // Handoff contains only an official public catalogue ID and playback state, never a saved URL,
   // account, member ID, title, authentication token or profile information.
   if(!current||!publicEpisodeId.test(current.id||'')||!tracks.some(t=>t.id===current.id&&t.audio===current.audio)){if(force&&!pending)clearHandoff();return}
   const position=Math.max(0,Number(pendingSeek??audio.currentTime)||0);
   try{sessionStorage.setItem(handoffKey,JSON.stringify({id:current.id,position,playing:!audio.paused&&!audio.ended,rate,auto,tracked,saved:Date.now()}));lastSaved=Date.now()}catch{}
  }
  function setRate(value){rate=applyPlaybackRate(audio,value);try{localStorage.setItem(rateKey,String(rate))}catch{}persist(true);paint()}
  function setTracks(rows,art,matches){const original=new Set(tracks.map(t=>t.id));tracks=normalizePodcast(rows);if(Array.isArray(matches))linkedRows=matches;if(art&&https(art))artwork=https(art);if(tracks.some(t=>!original.has(t.id))||bag.some(t=>!tracks.some(x=>x.id===t.id)))bag=[];if(!current)message=tracks.length?'Ready to play.':'No audio available right now. Try one of the podcast platforms.';if(pending&&!current){const t=tracks.find(t=>t.id.toLowerCase()===pending.id.toLowerCase());if(t){const resume=pending;pending=null;play(t,resume)}}paint()}
  // A page without the full radio can still offer a recording after restoring the audio.
  function setRestoredVideos(archive){if(!host?.isConnected){linkedRows=combine(tracks,archive);paint()}}
  function pick(){if(!tracks.length)return null;if(!bag.length){bag=tracks.filter(t=>tracks.length===1||t.id!==current?.id).slice();for(let i=bag.length-1;i>0;i--){let j=Math.floor(Math.random()*(i+1));[bag[i],bag[j]]=[bag[j],bag[i]]}}return bag.pop()}
  function requestPlay(){stopInlineVideo();closeVideo();const id=generation;const result=audio.play();if(result?.catch)result.catch(()=>{if(id===generation&&current){message='Press play to continue listening.';persist(true);paint()}})}
  function play(track,resume=null){if(!track||!https(track.audio))return;if(!resume&&current&&https(current.audio)===https(track.audio)&&!audio.ended){requestPlay();return}
   meter.flush();generation++;pending=null;saveNotice='';if(!downloading){downloadMessage='';downloadFailed=false}current=track;tracked=resume?.tracked===true;pendingSeek=resume?Math.max(0,Number(resume.position)||0):null;bag=bag.filter(x=>x.id!==track.id);
   if(resume){rate=speeds.includes(Number(resume.rate))?Number(resume.rate):getSavedRate();auto=resume.auto!==false}
   audio.preload='auto';audio.src=https(track.audio);applyPlaybackRate(audio,rate);
   if(resume&&pendingSeek!==null)try{audio.currentTime=pendingSeek}catch{}
   message=resume?'Continue listening from your saved position.':'Loading audio…';paint();if(!resume||resume.playing)requestPlay();else audio.load?.();
   if(!resume)persist(true);
   try{if('mediaSession'in navigator&&typeof MediaMetadata==='function'){const p=titleParts(track.title);navigator.mediaSession.metadata=new MediaMetadata({title:p.name,artist:p.speaker||track.preacher||'Oasis of Wisdom Bible Church',album:'Oasis Sermon Radio',artwork:podcastCover(track,artwork)?[{src:podcastCover(track,artwork)}]:[]})}}catch{}
  }
  function toggle(){if(!current)return;if(audio.paused)requestPlay();else audio.pause()}
  function close(){meter.flush();generation++;saveNotice='';if(!downloading){downloadMessage='';downloadFailed=false}current=null;pending=null;pendingSeek=null;tracked=false;clearHandoff();audio.pause();audio.removeAttribute('src');audio.preload='none';audio.load();message=tracks.length?'Ready to play.':'Loading podcast catalogue…';try{if(navigator.mediaSession)navigator.mediaSession.metadata=null}catch{}paint()}
  function bindProgress(parent,prefix){
   const range=$('#'+prefix+'-progress',parent);
   range.oninput=()=>{range.dataset.scrubbing='1';range.style?.setProperty('--played',100*Number(range.value)/Number(range.max)+'%');$('#'+prefix+'-elapsed',parent).textContent=clockLabel(Number(range.value))};
   range.onchange=()=>{delete range.dataset.scrubbing;seekTo(Number(range.value))};range.onblur=()=>{delete range.dataset.scrubbing;paintProgress()};
  }
  function bind(nextHost){
   host=nextHost;$('#shuffle-sermon',host).onclick=()=>play(pick());$('#next-sermon',host).onclick=()=>play(pick());$('#radio-toggle',host).onclick=toggle;
   $('#radio-back',host).onclick=()=>skip(-15);$('#radio-forward',host).onclick=()=>skip(15);
   $('#sermon-speed',host).onchange=e=>setRate(e.target.value);$('#radio-autonext',host).onchange=e=>{auto=e.target.checked;persist(true)};
   $('#radio-download',host).onclick=download;$('#radio-save',host).onclick=saveCurrent;$('#radio-watch',host).onclick=watchCurrent;bindProgress(host,'radio');paint();
  }
  $('#mini-next',dock).onclick=()=>play(pick());$('#mini-close',dock).onclick=close;$('#mini-back',dock).onclick=()=>skip(-15);$('#mini-forward',dock).onclick=()=>skip(15);$('#mini-speed',dock).onchange=e=>setRate(e.target.value);$('#mini-toggle',dock).onclick=toggle;$('#mini-download',dock).onclick=download;$('#mini-save',dock).onclick=saveCurrent;$('#mini-watch',dock).onclick=watchCurrent;bindProgress(dock,'mini');
  applyPlaybackRate(audio,rate);audio.addEventListener('loadedmetadata',()=>{applyPlaybackRate(audio,rate);if(pendingSeek!==null){try{audio.currentTime=clampedPosition(pendingSeek,audio.duration)}catch{}pendingSeek=null;persist(true)}paintProgress();syncMediaSession(true)});audio.addEventListener('durationchange',()=>{paintProgress();syncMediaSession(true)});audio.addEventListener('timeupdate',()=>{if(!audio.paused&&!audio.seeking)meter.sample(audio.currentTime,audio.playbackRate);persist();paintProgress();syncMediaSession()});audio.addEventListener('seeking',()=>meter.reset());audio.addEventListener('seeked',()=>{meter.reset();persist(true);paintProgress();syncMediaSession(true)});audio.addEventListener('ratechange',()=>{if(speeds.includes(audio.playbackRate)&&audio.playbackRate!==rate){rate=audio.playbackRate;try{localStorage.setItem(rateKey,String(rate))}catch{}persist(true);paint()}});
  audio.addEventListener('play',()=>{if(current)paint()});
  audio.addEventListener('playing',()=>{if(!current)return;stopInlineVideo();closeVideo();meter.reset();meter.sample(audio.currentTime,audio.playbackRate);message='Now playing';paint();if(!tracked){tracked=true;recordMedia('podcast_play',String(current.id||'').toLowerCase())}persist(true)});
  audio.addEventListener('pause',()=>{meter.flush();if(current&&!audio.ended){message='Paused';persist(true);paint()}});
  audio.addEventListener('ended',()=>{meter.flush();if(!current)return;if(auto&&tracks.length)play(pick());else{message='Message ended';persist(true);paint()}});
  audio.addEventListener('waiting',()=>{meter.reset();if(current&&!audio.paused){message='Buffering audio…';paint()}});
  audio.addEventListener('error',()=>{meter.flush();if(current){message='Unable to load audio. Try another message.';paint()}});
  try{if(navigator.mediaSession){for(const [action,handler] of [['play',()=>current&&requestPlay()],['pause',()=>audio.pause()],['nexttrack',()=>play(pick())],['seekbackward',d=>skip(-(d?.seekOffset||15))],['seekforward',d=>skip(d?.seekOffset||15)],['seekto',d=>{if(Number.isFinite(d?.seekTime))seekTo(d.seekTime)}],['stop',close]])try{navigator.mediaSession.setActionHandler(action,handler)}catch{}}}catch{}
  // Preserve position before switching between separate, security-isolated documents.
  // A minimize, tab switch or OS background event is not a request to stop the sermon.
  // Only a real back-forward-cache transition needs to pause the outgoing document.
  document.addEventListener('visibilitychange',()=>{persist(true);syncMediaSession(true)});
  document.addEventListener('freeze',()=>{persist(true);syncMediaSession(true)});
  document.addEventListener('resume',()=>{syncMediaSession(true);paintProgress()});
  global.addEventListener?.('pagehide',event=>{meter.flush();persist(true);if(event?.persisted){suspended=true;audio.pause()}});
  global.addEventListener?.('pageshow',event=>{if(!event.persisted)return;suspended=false;const x=readHandoff();if(!x){close();return}const t=tracks.find(t=>t.id.toLowerCase()===x.id.toLowerCase());if(t){play(t,x)}else{current=null;pending=x;paint()}});
  player={setTracks,setRestoredVideos,play,pause:()=>audio.pause(),bind,active:()=>!!current,close,persist,paint,hasPending:()=>!!pending,hasTracks:()=>!!tracks.length};
 }
 return player;
}
function createRadioDiscovery(el,radio,manual){
 const latest=$('#latest-audio-list',el),search=$('#radio-search',el),results=$('#radio-search-results',el),more=$('#radio-search-more',el);
 let rows=[],recent=[],shown=6;
 function rowHTML(r,i,group){const p=titleParts(r.title);return '<article class="radio-result"><div><strong>'+esc(p.name)+'</strong><small>'+esc([p.speaker||r.preacher,dateLabel(r.date),durationLabel(r.duration)].filter(Boolean).join(' · '))+'</small></div><div class="radio-result-actions">'+(r.audio?'<button type="button" data-radio-group="'+group+'" data-radio-index="'+i+'" data-radio-action="listen">Listen</button>':'')+(r.videoId?'<button type="button" data-radio-group="'+group+'" data-radio-index="'+i+'" data-radio-action="watch">Watch</button>':'')+(!r.audio&&!r.videoId&&r.external?'<a href="'+esc(r.external)+'" target="_blank" rel="noopener">Open</a>':'')+'</div></article>'}
 let matches=[];
 function paint(){const q=search.value.trim();results.hidden=!q;matches=q?rows.filter(r=>sermonMatches(r,q)):[];results.innerHTML=q?(matches.length?matches.slice(0,shown).map((r,i)=>rowHTML(r,i,'search')).join(''):'<p>No sermons match. Try another title or speaker.</p>'):'';more.hidden=!q||matches.length<=shown}
 search.addEventListener('input',()=>{shown=6;paint()});more.onclick=()=>{shown+=6;paint()};
 el.addEventListener('click',e=>{const b=e.target.closest('[data-radio-action]');if(!b)return;const row=(b.dataset.radioGroup==='latest'?recent:matches)[Number(b.dataset.radioIndex)];if(!row)return;if(b.dataset.radioAction==='watch')openVideo(row,radio);else radio.play(row)});
 return {set(podcast,video){rows=combine(podcast,video,manual);recent=latestAudio(podcast).map(a=>rows.find(r=>r.audio===a.audio)||a);latest.innerHTML=recent.length?recent.map((r,i)=>rowHTML(r,i,'latest')).join(''):'<p>No podcast episodes available yet.</p>';paint()}};
}
const videoIdOK=id=>/^[A-Za-z0-9_-]{11}$/.test(id||'');
// Only use the library's established audio/video association, never a loose title search.
function matchedTrackVideo(track,rows){const audio=https(track?.audio);if(!audio)return null;const matches=rows.filter(row=>https(row.audio)===audio);return matches.length===1&&videoIdOK(matches[0].videoId)&&!podcastVideoIds.has(matches[0].videoId)?matches[0]:null}
function saveLink(url,title,id=''){return '/member/#save='+encodeURIComponent(url)+'&title='+encodeURIComponent(String(title||'Saved sermon').slice(0,300))+(publicEpisodeId.test(id)||videoIdOK(id)?'&media_id='+encodeURIComponent(id):'')}
let ytAPI=null,activeVideo=null,inlineVideo=null,videoRows=[];
function youtubeAPI(){
 if(global.YT?.Player)return Promise.resolve(global.YT);
 if(ytAPI)return ytAPI;
 ytAPI=new Promise((resolve,reject)=>{
  const old=global.onYouTubeIframeAPIReady;
  const timer=setTimeout(()=>{ytAPI=null;reject(Error('Video analytics unavailable'))},12000);
  global.onYouTubeIframeAPIReady=()=>{try{old?.()}catch{}clearTimeout(timer);if(global.YT?.Player)resolve(global.YT);else{ytAPI=null;reject(Error('Video API unavailable'))}};
  const script=document.createElement('script');script.src='https://www.youtube.com/iframe_api';script.async=true;
  script.onerror=()=>{clearTimeout(timer);ytAPI=null;script.remove();reject(Error('Video API unavailable'))};document.head.append(script);
 });return ytAPI;
}
document.addEventListener?.('visibilitychange',()=>{if(document.hidden&&activeVideo){try{if(activeVideo.instance?.pauseVideo)activeVideo.instance.pauseVideo();else closeVideo()}catch{}}});
function trackVideoPlayback(id,live,eligible=true){
 let counted=false;
 return state=>{if(state!==1||counted)return false;counted=true;if(eligible)recordMedia(live?'live_play':'video_play',id);return true};
}
function closeVideo(){
 const v=activeVideo;if(!v)return;activeVideo=null;
 try{v.finish?.();v.releaseAnchor?.();v.instance?.destroy()}catch{}v.dialog.remove();document.body.classList.remove('oasis-video-active');
}
function openVideo(row,radio=player,embeddedOnly=false,anchor=null){
 if(!videoIdOK(row.videoId))return;const id=row.videoId,live=!!row.live;if(activeVideo?.id===id){activeVideo.dialog.classList.remove('video-minimized','video-anchored');activeVideo.forceMini=true;const b=activeVideo.dialog.querySelector('.video-minimize');if(b)b.textContent='Minimize';return}
 stopInlineVideo();radio?.pause();
 if(portalMode){global.open('/media/#video='+encodeURIComponent(id),'_blank','noopener,noreferrer');return}
 closeVideo();
 const eligible=row.analytics!==false;
 if(eligible)recordMedia(live?'live_open':'video_open',id);
 const p=titleParts(row.title||'Oasis sermon'),meta=[p.speaker||row.preacher,dateLabel(row.date),row.audio?durationLabel(row.duration):''].filter(Boolean).join(' · ');
 const d=document.createElement('dialog');d.className='modal video-modal oasis-video-theatre';d.id='sermon-video-dialog';d.setAttribute('aria-labelledby','sermon-video-title');
 const src=new URL('https://www.youtube-nocookie.com/embed/'+id);for(const [k,v] of Object.entries({autoplay:'1',playsinline:'1',enablejsapi:'1',origin:location.origin,rel:'0',controls:'1',fs:'1'}))src.searchParams.set(k,v);
 const url='https://www.youtube.com/watch?v='+id;
 d.innerHTML='<div class="oasis-video-header"><div><h2 id="sermon-video-title">'+esc(p.name)+'</h2>'+ (meta?'<p>'+esc(meta)+'</p>':'')+'</div><button type="button" class="podcast-control video-close" aria-label="Close video" title="Close video">'+icon('close')+'</button></div><div class="video-frame"><iframe title="'+esc(p.name)+'" src="'+esc(src.href)+'" allow="accelerometer; encrypted-media; gyroscope; picture-in-picture; web-share; autoplay; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></div><p class="oasis-video-status" role="status"></p><div class="oasis-video-actions">'+(row.audio?'<button type="button" class="video-action" data-video-listen>Listen to audio</button>':'')+'<a class="video-action" href="'+esc(saveLink(url,row.title,eligible?id:''))+'">'+icon('save')+'Save to My Oasis</a><a class="video-source-link" href="'+esc(url)+'" target="_blank" rel="noopener">Open on YouTube ↗</a></div>';
 document.body.append(d);const session={dialog:d,instance:null};activeVideo=session;const notes=document.createElement('div');d.querySelector('.oasis-video-actions')?.append(notes);global.OasisDigitalLibrary?.related(notes,row);const noteHost=document.createElement('div');d.querySelector('.oasis-video-actions')?.append(noteHost);attachSermonNote(noteHost,row,'video');
 const minimize=document.createElement('button');minimize.type='button';minimize.className='video-action video-minimize';minimize.textContent='Minimize';d.querySelector('.oasis-video-header').append(minimize);
 const sessionLayout=()=>{if(activeVideo!==session||!anchor?.isConnected||session.forceMini)return;const r=anchor.getBoundingClientRect();if(r.width>=200&&r.height>=200&&r.top>=65&&r.bottom<=global.innerHeight-8){d.classList.remove('video-minimized');d.classList.add('video-anchored');d.style.setProperty('--anchor-x',r.left+'px');d.style.setProperty('--anchor-y',r.top+'px');d.style.setProperty('--anchor-w',r.width+'px');d.style.setProperty('--anchor-h',r.height+'px')}else{d.classList.remove('video-anchored');d.classList.add('video-minimized')}};
 session.minimize=()=>{session.forceMini=true;d.classList.remove('video-anchored');d.classList.add('video-minimized');minimize.textContent='Expand';document.body.classList.add('oasis-video-active')};
 minimize.onclick=()=>{if(d.classList.contains('video-minimized')){session.forceMini=true;d.classList.remove('video-minimized','video-anchored');minimize.textContent='Minimize'}else session.minimize()};
 session.anchor=anchor;
 const layout=()=>{sessionLayout();if(!session.forceMini)minimize.textContent=d.classList.contains('video-minimized')?'Expand':'Minimize'};
 if(anchor){global.addEventListener('scroll',layout,{passive:true,capture:true});global.addEventListener('resize',layout);session.releaseAnchor=()=>{global.removeEventListener('scroll',layout,true);global.removeEventListener('resize',layout)}}
 document.body.classList.add('oasis-video-active');
 session.id=id;
 const measure=playbackMeter(seconds=>{if(eligible)recordExtra(live?'live_duration':'video_duration',id,seconds)});let sampleTimer=null;
 const sample=()=>{try{if(session.instance?.getPlayerState()===1)measure.sample(session.instance.getCurrentTime(),session.instance.getPlaybackRate()||1);else measure.reset()}catch{measure.reset()}};
 const stop=()=>{if(sampleTimer!==null){global.clearInterval?.(sampleTimer);sampleTimer=null}measure.flush()};
 session.finish=()=>{stop();global.removeEventListener?.('pagehide',stop)};global.addEventListener?.('pagehide',stop);
 const start=()=>{if(sampleTimer!==null)return;measure.reset();sample();sampleTimer=global.setInterval?.(sample,3000)??null};
 d.querySelector('.video-close').onclick=()=>d.close();d.querySelector('[data-video-listen]')?.addEventListener('click',()=>{d.close();radio?.play(row)});
 d.addEventListener('close',()=>{if(activeVideo===session)closeVideo()});d.show();if(anchor)layout();
 const count=trackVideoPlayback(id,live,eligible);
 youtubeAPI().then(YT=>{
  if(activeVideo!==session||!d.isConnected)return;
  try{session.instance=new YT.Player(d.querySelector('iframe'),{events:{
   onReady:e=>{if(activeVideo===session){try{const state=e.target.getPlayerState();count(state);if(state===1)start()}catch{}}},
   onStateChange:e=>{if(activeVideo===session){if(e.data===1){if(document.hidden){e.target.pauseVideo?.();return}radio?.pause();start()}else if(e.data===0||e.data===2){stop()}else measure.reset();count(e.data)}},
   onError:()=>{if(activeVideo===session)d.querySelector('.oasis-video-status').textContent='This recording cannot play here. Use Open on YouTube.'}
  }})}catch{}
 }).catch(()=>{}); // Even without the optional API, YouTube's native player remains usable.
}
// A recording-focused playlist, using the already classified and associated catalogue.
// Multiple distinct recordings of one sermon remain selectable; RSS artwork videos never enter it.
function videoPlaylistRows(rows){
 const unique=new Map();
 for(const row of rows||[]){
  for(const recording of row.recordings?.length?row.recordings:[row]){
   const id=recording.videoId;if(!videoIdOK(id)||podcastVideoIds.has(id)||unique.has(id))continue;
   unique.set(id,{...row,...recording,title:recording.title||row.title,videoId:id,audio:row.audio||'',audioDuration:row.audio?row.duration:'',duration:recording.duration||'',date:recording.date||row.date||'',audioTitle:row.audio?row.title:row.audioTitle,recordings:undefined});
  }
 }
 return [...unique.values()].sort((a,b)=>(a.streamOrder??Infinity)-(b.streamOrder??Infinity)||(b.published||b.date||'').localeCompare(a.published||a.date||''));
}
function stopInlineVideo(){
 const session=inlineVideo;if(!session)return;inlineVideo=null;
 try{session.finish?.();session.instance?.destroy()}catch{}
 session.restore?.();
}
function createVideoChannel(host,radio,root=''){
 if(!host)return null;
 host.innerHTML='<div class="sermon-video-layout"><div class="sermon-video-main"><div id="sermon-video-stage" class="sermon-video-stage"></div><div class="sermon-video-details"><h3 id="sermon-video-now">Ready to watch?</h3><p id="sermon-video-meta">Select a recording from the list.</p><p id="sermon-video-notice" class="oasis-video-status" role="status"></p><div class="sermon-video-controls"><button class="btn gold" type="button" id="sermon-video-random" disabled>Play random video</button><button class="btn light" type="button" id="sermon-video-next" disabled>Next video</button></div><div class="sermon-video-actions" id="sermon-video-actions"></div></div></div><div class="sermon-video-queue"><div class="sermon-video-queue-heading"><h3>Browse sermon videos</h3><label class="sr-only" for="sermon-video-search">Search videos</label><input id="sermon-video-search" type="search" placeholder="Search titles or ministers" aria-label="Search videos" autocomplete="off"><p id="sermon-video-count" role="status">Loading videos…</p></div><div class="sermon-video-list" id="sermon-video-list" aria-label="Available sermon videos" tabindex="0"></div></div></div>';
 const stage=$('#sermon-video-stage',host),title=$('#sermon-video-now',host),meta=$('#sermon-video-meta',host),notice=$('#sermon-video-notice',host),actions=$('#sermon-video-actions',host),search=$('#sermon-video-search',host),list=$('#sermon-video-list',host),count=$('#sermon-video-count',host),random=$('#sermon-video-random',host),next=$('#sermon-video-next',host);
 let rows=[],matches=[],current=null,signature='',disposed=false;
 const detail=r=>{const p=titleParts(r.title);return [p.speaker||r.preacher,dateLabel(r.date)||r.age,durationLabel(r.duration)].filter(Boolean).join(' · ')};
 const thumb=r=>https(r?.thumbnail)||(r?.videoId?'https://i.ytimg.com/vi/'+r.videoId+'/mqdefault.jpg':root+'assets/gallery/go-4.webp');
 function poster(){
  if(disposed)return;
  stage.innerHTML='<img src="'+esc(thumb(current))+'" alt="" decoding="async" loading="lazy">'+(current?'<button class="sermon-video-play" type="button" aria-label="Play '+esc(titleParts(current.title).name)+'">'+icon('play')+'</button>':'<div class="sermon-video-placeholder">Choose a sermon to watch</div>');
 }
 function paintDetails(){
  title.textContent=current?titleParts(current.title).name:'Ready to watch?';meta.textContent=current?detail(current):'Select a recording from the list.';
  const url=current?'https://www.youtube.com/watch?v='+current.videoId:'';
  actions.innerHTML=current?(current.audio?'<button class="video-action" type="button" data-inline-listen>Listen to audio</button>':'')+'<a class="video-action" href="'+esc(saveLink(url,current.title,current.videoId))+'">'+icon('save')+'Save to My Oasis</a><a class="video-source-link" href="'+esc(url)+'" target="_blank" rel="noopener noreferrer">Open on YouTube ↗</a><div data-library-video></div><div data-personal-sermon-note></div>':'';if(current){global.OasisDigitalLibrary?.related(actions.querySelector('[data-library-video]'),current);attachSermonNote(actions.querySelector('[data-personal-sermon-note]'),current,'video')}
 }
 function paintList(reset=false){
  const previous=list.scrollTop;
  matches=rows.filter(r=>!search.value.trim()||sermonMatches(r,search.value));
  count.textContent=matches.length+' '+(matches.length===1?'video':'videos')+(search.value.trim()?' found':'');
  random.disabled=next.disabled=!matches.length;
  list.innerHTML=matches.length?matches.map(r=>{
   const p=titleParts(r.title),selected=current?.videoId===r.videoId;
   return '<button class="sermon-video-item" type="button" data-inline-video="'+esc(r.videoId)+'" aria-current="'+selected+'"><span class="sermon-video-thumb"><img src="'+esc(thumb(r))+'" alt="" loading="lazy" decoding="async" width="160" height="90"><span aria-hidden="true">▶</span></span><span class="sermon-video-item-copy"><strong>'+esc(p.name)+'</strong><small>'+esc(detail(r))+'</small>'+(r.audio?'<small class="sermon-video-audio-label">Audio also available</small>':'')+'</span></button>';
  }).join(''):'<p class="sermon-video-empty">'+(rows.length?'No videos match your search. Try another title or minister.':'No sermon videos are available right now.')+'</p>';
  list.scrollTop=reset?0:previous;
 }
 function markCurrent(){
  list.querySelectorAll('[data-inline-video]').forEach(b=>b.setAttribute('aria-current',String(b.dataset.inlineVideo===current?.videoId)));
 }
 function start(row,fromList=false){
  if(disposed||!row||!videoIdOK(row.videoId)||podcastVideoIds.has(row.videoId))return;
  if(activeVideo?.id===row.videoId){if(fromList)stage.scrollIntoView?.({behavior:'smooth',block:'nearest'});return}
  stopInlineVideo();closeVideo();radio?.pause();current=row;paintDetails();markCurrent();notice.textContent='';poster();
  openVideo(row,radio,true,stage);
  if(fromList&&global.matchMedia?.('(max-width: 800px)').matches)stage.scrollIntoView?.({behavior:'smooth',block:'start'});
 }
 stage.addEventListener('click',e=>{if(e.target.closest('.sermon-video-play'))start(current)});
 list.addEventListener('click',e=>{const b=e.target.closest('[data-inline-video]');if(b)start(rows.find(r=>r.videoId===b.dataset.inlineVideo),true)});
 actions.addEventListener('click',e=>{if(e.target.closest('[data-inline-listen]')&&current?.audio){const row=current;stopInlineVideo();closeVideo();radio?.play({...row,title:row.audioTitle||row.title,duration:row.audioDuration||''});document.getElementById('radio')?.scrollIntoView({behavior:'smooth',block:'nearest'})}});
 search.addEventListener('input',()=>paintList(true));
 random.onclick=()=>{const choices=matches.filter(r=>matches.length===1||r.videoId!==current?.videoId);if(choices.length)start(choices[Math.floor(Math.random()*choices.length)])};
 next.onclick=()=>{if(matches.length)start(matches[(matches.findIndex(r=>r.videoId===current?.videoId)+1)%matches.length])};
 poster();
 return {set(combined){
  const updated=videoPlaylistRows(combined),oldId=current?.videoId;
  const newSignature=JSON.stringify(updated.map(r=>[r.videoId,r.title,r.date,r.age,r.duration,r.audio,r.thumbnail,r.preacher]));
  rows=updated;current=rows.find(r=>r.videoId===oldId)||rows[0]||null;
  if(oldId!==current?.videoId){stopInlineVideo();poster();notice.textContent=''}
  paintDetails();if(signature!==newSignature){signature=newSignature;paintList()}else markCurrent();
 },destroy(){disposed=true;stopInlineVideo();stage.innerHTML=''}};
}

function watchTile(id,title,live=false){
 const row=videoRows.find(r=>r.videoId===id||r.recordings?.some(v=>v.videoId===id));
 openVideo({...row,videoId:id,title:row?.title||title||'Oasis sermon',live},player);
}

function videoThumbnail(row,root=''){
 if(!row.videoId)return '';
 const remote=https(row.thumbnail)||'https://i.ytimg.com/vi/'+row.videoId+'/mqdefault.jpg';
 // Fixed 5x3 contact sheets contain the actual YouTube thumbnails at their native 16:9 aspect.
 if(/^sheet-\d{2}\.webp$/.test(row.thumbSheet||'')&&Number.isInteger(row.thumbCol)&&row.thumbCol>=0&&row.thumbCol<5&&Number.isInteger(row.thumbRow)&&row.thumbRow>=0&&row.thumbRow<3){
  return '<img class="sermon-video-sprite" loading="lazy" decoding="async" alt="" src="'+esc(root+'assets/sermon-thumbs/'+row.thumbSheet)+'" data-thumb-fallback="'+esc(remote)+'" style="--thumb-x:'+(-row.thumbCol*100)+'%;--thumb-y:'+(-row.thumbRow*100)+'%">';
 }
 return '<img class="sermon-video-image" loading="lazy" decoding="async" alt="" src="'+esc(remote)+'">';
}
function createLibrary(radio,manual,root=''){
 const grid=$('#sermon-list'),search=$('#sermon-search'),filters=$('#sermon-filters'),more=$('#sermon-more'),status=$('#catalog-status');if(!grid||!search||!filters||!more)return null;
 let rows=[],shown=12,type='all',art='';
 const matches=r=>type==='all'||type==='both'&&r.audio&&r.videoId||type==='audio'&&r.audio||type==='video'&&r.videoId;
 function paint(){let q=normal(search.value),list=rows.filter(r=>matches(r)&&(!q||sermonMatches(r,q)));if(type==='video'||type==='both')list.sort((a,b)=>(a.streamOrder??Infinity)-(b.streamOrder??Infinity));more.hidden=list.length<=shown;
 grid.innerHTML=list.length?list.slice(0,shown).map(r=>{
  const p=titleParts(r.title),audioOnly=!!r.audio&&(type==='audio'||!r.videoId),cover=audioOnly?podcastCover(r,art):'',thumb=audioOnly?(cover?'<img class="sermon-audio-image" src="'+esc(cover)+'" alt="" loading="lazy" decoding="async">':''):videoThumbnail(r,root);const category=r.audio&&r.videoId?'Video & audio':r.videoId?'Service video':'Audio';return '<article class="sermon-card"><div class="sermon-thumb '+(audioOnly?'is-audio':r.videoId?'is-video':'')+'">'+(thumb?thumb:'<div class="audio-emblem" aria-hidden="true">♫</div><div class="audio-emblem-label">Sermon audio</div>')+'<span>'+esc(category)+'</span></div><div class="sermon-info"><h3>'+esc(p.name===p.name.toUpperCase()?p.name.toLowerCase().replace(/(^|[\s(:])([a-z])/g,(_,prefix,letter)=>prefix+letter.toUpperCase()):p.name)+'</h3><p class="sermon-meta">'+esc([p.speaker||r.preacher,dateLabel(r.date)||r.age,durationLabel(r.duration)].filter(Boolean).join(' · '))+'</p><div class="sermon-buttons">'+(r.videoId?'<button class="btn small" data-watch="'+esc(r.key)+'">▶ Watch</button>':'')+(r.audio?'<button class="btn outline small" data-listen="'+esc(r.key)+'">♫ Listen</button>':'')+(!r.audio&&!r.videoId&&r.external?'<a class="btn outline small" href="'+esc(r.external)+'" target="_blank" rel="noopener">Open sermon</a>':'')+((r.videoId||r.audio||r.external)?'<a class="btn outline small" href="'+esc(saveLink(r.videoId?'https://www.youtube.com/watch?v='+r.videoId:r.audio||r.external,r.title,r.videoId||r.id))+'">Save to My Oasis</a>':'')+'</div>'+'</div></article>';
 }).join(''):'<div class="empty">No messages match your search. Try another title or filter.</div>';
 }
 grid.addEventListener('error',e=>{const img=e.target;if(img?.dataset?.thumbFallback){const fallback=img.dataset.thumbFallback;delete img.dataset.thumbFallback;img.className='sermon-video-image';img.removeAttribute('style');img.src=fallback}},true);
 search.addEventListener('input',()=>{shown=12;paint()});filters.addEventListener('click',e=>{const b=e.target.closest('[data-sermon-filter]');if(!b)return;type=b.dataset.sermonFilter;shown=12;filters.querySelectorAll('button').forEach(x=>x.setAttribute('aria-pressed',String(x===b)));paint()});more.onclick=()=>{shown+=12;paint()};
 grid.addEventListener('click',e=>{const b=e.target.closest('[data-watch],[data-listen]');if(!b)return;const r=rows.find(x=>x.key===(b.dataset.watch||b.dataset.listen));if(!r)return;if(b.dataset.watch)openVideo(r,radio);else{radio?.play(r);document.getElementById('radio')?.scrollIntoView({behavior:'smooth',block:'nearest'})}});
 return {set(podcast,video,artwork,updated){rows=combine(podcast,video,manual);art=artwork;paint();if(status)status.textContent=updated?'Podcast feed refreshed':'Saved message catalogue'},status(message){if(status)status.textContent=message}};
}
function playTile(host,video,title){
 const id=video.videoId;if(!/^[A-Za-z0-9_-]{11}$/.test(id)||host.dataset.oasisVideo===id)return;
 host.dataset.oasisVideo=id;host.dataset.video='https://www.youtube-nocookie.com/embed/'+id;
 host.innerHTML='<img class="live-cover-photo" src="https://i.ytimg.com/vi/'+id+'/hqdefault.jpg" alt="" loading="lazy"><button type="button" class="watch-play play-video" aria-label="'+esc(title)+'"><span aria-hidden="true">▶</span></button>';
}
function setRecentStream(video,live,root='/'){
 const host=document.getElementById('recent-stream-player'),label=document.getElementById('recent-stream-title'),latest=normalizeVideo(video).find(v=>v.videoId!==live?.videoId);
 if(!host||!latest)return;
 const id=latest.videoId,playing=host.dataset.oasisVideo===id&&host.querySelector('iframe');
 // Keep the original three-pastor cover while the latest playable recording changes.
 if(!playing){
  if(!host.querySelector('.leadership-mosaic')){
   host.innerHTML='<div class="leadership-mosaic"><img src="'+esc(root+'assets/gallery/go-2.webp')+'" alt="Rev. COS Fawenu" loading="lazy"><img src="'+esc(root+'assets/gallery/mrs-cos-2.webp')+'" alt="Rev. Mrs. COS Fawenu" loading="lazy"><img src="'+esc(root+'assets/gallery/bob-1.webp')+'" alt="Rev. Dr. BOB Fawenu" loading="lazy"></div>';
  }
  let button=host.querySelector('.watch-play');
  if(!button||button.tagName!=='BUTTON'){
   const old=button;button=document.createElement('button');button.type='button';button.className='watch-play play-video';button.innerHTML='<span aria-hidden="true">▶</span>';if(old)old.replaceWith(button);else host.append(button);
  }
  button.setAttribute('aria-label','Watch '+latest.title);
 }
 host.dataset.oasisVideo=id;host.dataset.video='https://www.youtube-nocookie.com/embed/'+id;
 if(label)label.textContent='Latest recording: '+latest.title;
 const link=host.closest('.watch-card')?.querySelector('.watch-source');if(link){link.href='https://www.youtube.com/watch?v='+id;link.textContent='Open recording on YouTube ↗'}
}
function setLiveStream(state,settings,root){
 const card=document.querySelector('.watch-grid .watch-card'),host=card?.querySelector('.watch-visual'),h=card?.querySelector('h3'),p=card?.querySelector('.watch-details p'),link=card?.querySelector('.watch-source');if(!host||!h||!p||!link)return;
 const live=state?.live,checked=Date.parse(live?.checked_at||''),fresh=Number.isFinite(checked)&&Date.now()-checked<10*60*1000;
 const id=live?.videoId,active=fresh&&live.status==='live'&&/^[A-Za-z0-9_-]{11}$/.test(id||'');
 if(active){
  if(live.embeddable!==false)playTile(host,live,'Watch '+live.title);
  else if(host.dataset.oasisVideo!==id){host.dataset.oasisVideo=id;delete host.dataset.video;host.innerHTML='<img class="live-cover-photo" src="https://i.ytimg.com/vi/'+id+'/hqdefault.jpg" alt=""><a class="watch-play" target="_blank" rel="noopener" href="https://www.youtube.com/watch?v='+id+'" aria-label="Watch live on YouTube">▶</a>'}
  if(!host.querySelector('.oasis-live-badge')){const badge=document.createElement('span');badge.className='oasis-live-badge';badge.textContent='● LIVE';badge.style.cssText='position:absolute;top:12px;left:12px;background:#b42318;color:#fff;border-radius:6px;padding:6px 10px;font-weight:700;z-index:2';host.append(badge)}
  h.textContent='Live now';p.textContent=live.title;link.href='https://www.youtube.com/watch?v='+id;link.textContent='Open on YouTube ↗';return;
 }
 // Only confirmed live gets a badge. Lost feed checks must not keep showing yesterday's stream.
 if(host.dataset.oasisVideo||host.dataset.video||!host.querySelector('.live-cover-photo')){delete host.dataset.oasisVideo;delete host.dataset.video;host.innerHTML='<img class="live-cover-photo" src="'+esc(root+'assets/gallery/go-4.webp')+'" alt="Rev. COS Fawenu preaching" loading="lazy"><a class="watch-play" href="https://www.youtube.com/@oasisofwisdom/live" target="_blank" rel="noopener" aria-label="Open Oasis live channel"><span aria-hidden="true">▶</span></a>'}
 h.textContent='Watch live';p.textContent=fresh&&live.status==='offline'?'Watch our church services here in real time. We are not live right now.':'Watch our church services live here. Checking whether a broadcast is on air.';link.href='https://www.youtube.com/@oasisofwisdom/live';link.textContent='Open live channel ↗';
}
async function mediaStatus(){if(!global.OasisAPI?.configured)throw Error('Media connection unavailable');const rows=await global.OasisAPI.rest('oasis_media_status','select=*&id=eq.true');if(!rows?.[0])throw Error('Media status unavailable');rememberPodcastIds(rows[0].podcast_video_ids);rememberUnavailableIds(rows[0].unavailable_video_ids);try{localStorage.setItem("oasis-unavailable-videos",JSON.stringify(rows[0].unavailable_video_ids||[]))}catch{}return rows[0]}
async function mount(settings={},opts={}){
 disposeMount();const root=opts.root||'',el=document.getElementById('radio-player-host');if(!el)return;
 try{rememberUnavailableIds(JSON.parse(localStorage.getItem("oasis-unavailable-videos")||"[]"))}catch{}
 let disposed=false;const cleanups=[];disposeMount=()=>{disposed=true;cleanups.forEach(fn=>fn());activeVideo?.minimize?.()};
 const radio=createRadio(el,root),library=createLibrary(radio,opts.manual||[],root),discovery=createRadioDiscovery(el,radio,opts.manual||[]),refreshButton=document.getElementById('refresh-episodes'),savedPlayer=createSavedPlayer(radio,opts),videoChannel=!opts.portal?createVideoChannel(document.getElementById('oasis-video-player-host'),radio,root):null;
 if(videoChannel)cleanups.push(()=>videoChannel.destroy());
 let data={podcast:[],video:[],artwork:''},cache=getCache(),lastAttempt=0,inFlight=false,fresh=false,archive=[],remote=null,directCatalogue=null;
 if(cache?.podcast?.length)data={...data,...cache};
 const requested=!opts.portal?new URLSearchParams(location.hash.slice(1)).get('video'):null;let openedRequested=false;
 function openRequested(allowUnknown=false){
  if(disposed||openedRequested||!videoIdOK(requested)||(podcastVideoIds.has(requested)||unavailableVideoIds.has(requested)))return;
  const row=videoRows.find(r=>r.videoId===requested||r.recordings?.some(v=>v.videoId===requested));
  if(!row&&!allowUnknown)return;openedRequested=true;
  openVideo(row?{...row,videoId:requested,live:remote?.live?.status==='live'&&remote.live.videoId===requested}:{videoId:requested,title:'Saved sermon video',analytics:false},radio);
  try{history.replaceState(null,'',location.pathname+location.search+'#sermons')}catch{}
 }
 function update(){if(disposed)return;const overrides=opts.overrides||[],apply=(rows,type)=>rows.map(x=>{const r=overrides.find(z=>z.source_type===type&&String(z.source_id)===String(type==='video'?x.videoId:x.id));return r?{...x,title:r.display_title||x.title,artwork:type==='audio'&&https(r.image)?r.image:x.artwork,thumbnail:type==='video'&&https(r.image)?r.image:x.thumbnail,managed_hidden:r.hidden===true,managed_featured:r.featured===true,category:r.category||x.category}:x}).filter(x=>!x.managed_hidden).sort((a,b)=>Number(!!b.managed_featured)-Number(!!a.managed_featured));const podcast=apply(data.podcast,'audio'),video=apply(data.video,'video').map((x,i)=>({...x,streamOrder:i})),manual=(opts.manual||[]).filter(x=>!overrides.some(r=>r.hidden===true&&r.source_type==='video'&&r.source_id===videoIdFromText(x.url)));videoRows=combine(podcast,video,manual);videoChannel?.set(videoRows);radio.setTracks(podcast,data.artwork,videoRows);discovery.set(podcast,video);library?.set(podcast,video,data.artwork,fresh);savedPlayer?.set(podcast,video,manual);openRequested()}
 if(data.podcast.length)update();
 let mediaFlight=false;
 async function refreshMedia(){if(disposed||mediaFlight)return;mediaFlight=true;try{const before=podcastVideoIds.size;const current=await mediaStatus();if(disposed)return;const next=mergeVideo(current.videos,archive);const podcast=directCatalogue?supplementPodcast(directCatalogue,current.podcast_episodes):mergePodcast(current.podcast_episodes,data.podcast);const changed=JSON.stringify(next)!==JSON.stringify(data.video)||JSON.stringify(podcast)!==JSON.stringify(data.podcast);remote=current;data.video=next;data.podcast=podcast;if(current.podcast_artwork)data.artwork=current.podcast_artwork;if(current.podcast_ok&&current.podcast_episodes?.length){fresh=true;saveCache({podcast,artwork:data.artwork});}setLiveStream(current,settings,root);setRecentStream(next,current.live?.status==='live'?current.live:null,root);if(changed||before!==podcastVideoIds.size)update()}catch{if(!disposed)setLiveStream(remote,settings,root)}finally{mediaFlight=false}}
 async function refresh(force=false){
  if(disposed||inFlight||(!force&&Date.now()-lastAttempt<RSS_REFRESH_MS))return;
  inFlight=true;lastAttempt=Date.now();if(refreshButton)refreshButton.disabled=true;
  if(!data.podcast.length||force)library?.status('Checking podcast feed…');
  try{
   const current=await refreshPodcast(opts.portal?{podcast_rss:rssURL}:settings);if(disposed)return;
   directCatalogue=current.podcast;const podcast=supplementPodcast(directCatalogue,remote?.podcast_episodes);
   const changed=JSON.stringify(podcast)!==JSON.stringify(data.podcast)||current.artwork!==data.artwork;
   data={...data,...current,podcast};saveCache({podcast,artwork:data.artwork});fresh=true;if(changed)update();else library?.status('Podcast feed refreshed');
  }catch{if(disposed)return;library?.status(remote?.podcast_ok&&remote?.podcast_episodes?.length?'Podcast feed refreshed by Oasis':'Saved episodes · feed unavailable');if(!data.podcast.length){const s=document.getElementById('radio-status');if(s)s.textContent='Podcast audio is temporarily unavailable. Try again when connected.'}}
  finally{inFlight=false;if(refreshButton)refreshButton.disabled=false}
 }
 if(refreshButton)refreshButton.onclick=()=>Promise.allSettled([refresh(true),refreshMedia()]);
 // Display saved episodes immediately; always check the live feed on entry.
 // Only the visible Media Centre polls. Returning to it checks immediately.
 const timer=setInterval(()=>{if(!document.hidden){refresh();refreshMedia()}},RSS_REFRESH_MS);cleanups.push(()=>clearInterval(timer));
 const listen=(target,type,fn)=>{target.addEventListener(type,fn);cleanups.push(()=>target.removeEventListener(type,fn))};
 listen(document,'visibilitychange',()=>{if(!document.hidden){refresh(true);refreshMedia()}});
 listen(global,'online',()=>{refresh(true);refreshMedia()});
 listen(global,'pageshow',event=>{if(event.persisted){refresh(true);refreshMedia()}});
 const snapshotLoad=(async()=>{try{
   const saved=await snapshot(root);if(disposed)return;archive=saved.video||[];
   data={...saved,...data,podcast:directCatalogue?data.podcast:mergePodcast(data.podcast,saved.podcast),artwork:data.artwork||saved.artwork||'',video:mergeVideo(remote?.videos||[],archive)};
   setRecentStream(data.video,remote?.live?.status==='live'?remote.live:null,root);update();
  }catch{}})();
 await Promise.allSettled([snapshotLoad,refresh(),refreshMedia()]);
 openRequested(true);
}
let restoreFlight=null;
function configurePortal(action,saveAction,isSaved){portalMode=true;portalMediaAction=action;portalSaveAction=saveAction;portalIsSaved=isSaved;player?.paint()}
function restore(settings={},root='/'){
 if(!readHandoff()||player?.active())return Promise.resolve(false);if(restoreFlight)return restoreFlight;
 const radio=ensurePlayer();
 restoreFlight=(async()=>{
   const cache=getCache();if(cache?.podcast?.length)radio.setTracks(cache.podcast,cache.artwork,combine(cache.podcast,cache.video||[]));
   let archive=[];
   // Load the public archive even if audio resumed immediately from the RSS cache.
   try{const data=await snapshot(root);archive=data.video||[];if(!radio.active())radio.setTracks(data.podcast,data.artwork,combine(data.podcast,archive));else radio.setRestoredVideos(archive)}catch{}
   if(!radio.active()&&radio.hasPending()){try{const [origin,server]=await Promise.allSettled([refreshPodcast(portalMode?{podcast_rss:rssURL}:settings),mediaStatus()]);const data=origin.status==='fulfilled'?origin.value:{podcast:[],artwork:''};const fallback=server.status==='fulfilled'?server.value:null;const podcast=origin.status==='fulfilled'?supplementPodcast(data.podcast,fallback?.podcast_episodes):mergePodcast(fallback?.podcast_episodes);if(!radio.active())radio.setTracks(podcast,data.artwork||fallback?.podcast_artwork,combine(podcast,archive))}catch{}}
  return radio.active();
 })().finally(()=>{restoreFlight=null});return restoreFlight;
}
global.OasisMedia={minimizeVideo:()=>activeVideo?.minimize?.(),mount,clockLabel,clampedPosition,configurePortal,restore,hasHandoff:()=>!!readHandoff(),close:()=>{closeVideo();if(player)player.close();else clearHandoff()},savePosition:()=>player?.persist(true),unmount:()=>disposeMount(),active:()=>!!player?.active()||!!activeVideo,pause:()=>player?.pause(),latestAudio,mergePodcast,supplementPodcast,sermonMatches,combine,parseRSS,normal,durationLabel,radioMarkup,applyPlaybackRate,setRecentStream,videoThumbnail,mergeVideo,setLiveStream,videoIdFromText,resolveSaved,downloadFilename,downloadSources,watchTile,openVideo,trackVideoPlayback,saveLink,recordSave,playbackMeter,matchedTrackVideo,rememberPodcastIds,rememberUnavailableIds,videoPlaylistRows,createVideoChannel};
})(window);


