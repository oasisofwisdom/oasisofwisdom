/* Public sermon library and on-demand radio. No audio files are copied to Oasis hosting. */
(function(global){
'use strict';
const $=(s,p=document)=>p.querySelector(s);
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const https=v=>{try{let u=new URL(v);return u.protocol==='https:'?u.href:''}catch{return ''}};
const rssURL='https://anchor.fm/s/b3f408cc/podcast/rss';
const key='oasis-podcast-catalog-v1',rateKey='oasis-sermon-playback-rate',RSS_REFRESH_MS=5*60*1000;
const speeds=[0.75,1,1.25,1.5,1.75,2];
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
 const list=Array.from(channel.children).filter(x=>x.localName==='item').map(item=>{
  const enc=field(item,'enclosure'),audio=https(enc?.getAttribute('url')),type=enc?.getAttribute('type')||'';
  if(!audio||!type.startsWith('audio/'))return null;
  const title=val(item,'title').replace(/\s+/g,' ');if(!title)return null;
  return {id:val(item,'guid')||audio,title,date:dateStr(val(item,'pubDate')),duration:val(item,'duration'),audio,url:https(val(item,'link')),youtubeId:videoIdFromText(val(item,'description')+' '+val(item,'encoded'))};
 }).filter(Boolean);
 if(!list.length)throw Error('No podcast audio available');
 return {podcast:list,artwork:https(field(channel,'image')?.getAttribute('href')||''),channel:val(channel,'title')};
}
function normalizePodcast(arr){return (Array.isArray(arr)?arr:[]).filter(x=>x&&x.title&&https(x.audio)).map(x=>({...x,id:String(x.id||x.audio),audio:https(x.audio),url:https(x.url)}))}
function videoIdFromText(value){const m=String(value||'').match(/(?:https?:\/\/)?(?:www\.|m\.)?(?:youtube\.com\/(?:watch\?v=|live\/|embed\/)|youtu\.be\/)([A-Za-z0-9_-]{11})(?![A-Za-z0-9_-])/i);return m?.[1]||''}
function mergeVideo(dynamic,archive){const rows=new Map(normalizeVideo(archive).map(v=>[v.videoId,v]));for(const v of normalizeVideo(dynamic)){const old=rows.get(v.videoId)||{};rows.set(v.videoId,{...old,...v,thumbnail:v.thumbnail||old.thumbnail||'',audioTitle:v.audioTitle||old.audioTitle||'',date:old.date||v.date||'',sortDate:v.published||old.date||'',streamOrder:undefined})}return [...rows.values()].sort((a,b)=>(b.sortDate||b.date||'').localeCompare(a.sortDate||a.date||'')||(a.streamOrder??1e5)-(b.streamOrder??1e5)).map((v,i)=>({...v,streamOrder:i}))}
function normalizeVideo(arr){return (Array.isArray(arr)?arr:[]).filter(x=>x&&x.source==='youtube-live'&&x.title&&/^[A-Za-z0-9_-]{11}$/.test(x.videoId)).map(x=>({...x,thumbnail:https(x.thumbnail)}))}
// Preserve sermon/series identifiers and preacher names. Match complete titles or an explicit
// archive alias, not loose keywords. Keep alternate video recordings within the same card.
const sermonKey=v=>normal(String(v||'').replace(/\b(?:rev|reverend)\.?\s+/gi,'rev ').replace(/\b(?:bro|brother)\.?\s+/gi,'bro '));
const sermonKeys=x=>new Set([sermonKey(x.title),sermonKey(x.audioTitle)].filter(Boolean));
const intersects=(a,b)=>[...a].some(k=>b.has(k));
function closeRecording(a,b){const da=Date.parse(a.date||a.published||a.sortDate||''),db=Date.parse(b.date||b.published||b.sortDate||'');return !Number.isFinite(da)||!Number.isFinite(db)||Math.abs(da-db)<=21*86400000}
function combine(podcast,video,manual=[]){
 const audioRows=[],audioSeen=new Set(),rows=[],videos=normalizeVideo(video),seen=new Set();
 for(const a of normalizePodcast(podcast)){if(audioSeen.has(a.id)||audioSeen.has(a.audio))continue;audioSeen.add(a.id);audioSeen.add(a.audio);const r={...a,key:'a:'+a.id,recordings:[]};audioRows.push(r);rows.push(r)}
 for(const m of manual||[]){const u=https(m.url),id=videoIdFromText(u);if(id&&m.title)videos.push({...m,videoId:id,source:'youtube-live',external:u,thumbnail:''})}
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
 return rows.sort((a,b)=>(b.date||b.sortDate||b.published||'').localeCompare(a.date||a.sortDate||a.published||''));
}
function savedYouTubeId(value){try{const u=new URL(value);if(u.protocol!=='https:')return '';const host=u.hostname.toLowerCase();let id='';if(['youtube.com','www.youtube.com','m.youtube.com','youtube-nocookie.com','www.youtube-nocookie.com'].includes(host)){id=u.pathname==='/watch'?u.searchParams.get('v'):u.pathname.match(/^\/(?:live|embed|shorts)\/([^/]+)\/?$/)?.[1]}else if(host==='youtu.be')id=u.pathname.slice(1).split('/')[0];return /^[A-Za-z0-9_-]{11}$/.test(id||'')?id:''}catch{return ''}}
function directAudio(value){try{const u=new URL(value);return u.protocol==='https:'&&(/\.(?:mp3|m4a|aac|ogg|opus|wav|flac)$/i.test(u.pathname)||u.hostname==='anchor.fm'&&/\/podcast\/play\//.test(u.pathname))?u.href:''}catch{return ''}}
function resolveSaved(rows,url,title){
 const safe=https(url);if(!safe)return null;const videoId=savedYouTubeId(safe);
 const matched=rows.filter(r=>videoId?(r.videoId===videoId||r.youtubeId===videoId||r.recordings?.some(v=>v.videoId===videoId)):[r.audio,r.url,r.external].some(x=>x&&https(x)===safe));
 if(matched.length===1&&(matched[0].audio||matched[0].videoId))return {...matched[0]};
 if(videoId)return {title:title||'Saved sermon',videoId};
 const audio=directAudio(safe);return audio?{title:title||'Saved sermon',audio}:null;
}
function createSavedPlayer(radio){
 const params=new URLSearchParams(location.hash.slice(1)),url=params.get('saved'),title=(params.get('title')||'Saved sermon').slice(0,300);
 if(!url||!https(url))return null;const main=document.getElementById('main');if(!main)return null;
 const panel=document.createElement('section');panel.className='wrap ops-section';panel.id='saved-sermon-player';
 panel.style.padding='18px 0';main.prepend(panel);let current=null,first=true;
 function paint(rows){current=resolveSaved(rows,url,title);const label=current?.title||title;
 panel.innerHTML='<article class="card"><div class="split"><div><p class="eyebrow">My saved sermon</p><h2>'+esc(label)+'</h2></div><a class="btn outline small" href="/member/">Back to My Oasis</a></div>'+(current?'<p>Choose how to play this message.</p><div class="sermon-buttons">'+(current.videoId?'<button type="button" class="btn" data-saved-watch>▶ Watch video</button>':'')+(current.audio?'<button type="button" class="btn outline" data-saved-listen>♫ Listen to audio</button>':'')+'</div>':'<p>This saved link is not currently available as an in-site audio or video recording. Search the sermon library for the message.</p><a class="btn outline" href="#sermons">Browse sermon library</a>')+'</article>';
 if(first){first=false;panel.scrollIntoView({block:'start'})}
 }
 panel.addEventListener('click',e=>{if(!current)return;const b=e.target.closest('button');if(b?.hasAttribute('data-saved-watch'))openVideo(current,radio,true);else if(b?.hasAttribute('data-saved-listen')){radio.play(current);document.getElementById('radio')?.scrollIntoView({behavior:'smooth',block:'nearest'})}});
 return {set(podcast,video,manual){paint(combine(podcast,video,manual))}};
}
function getCache(){try{const c=JSON.parse(localStorage.getItem(key)||'null');if(c&&Array.isArray(c.podcast)&&Date.now()-c.saved<24*3600*1000)return c}catch{}return null}
function saveCache(c){try{localStorage.setItem(key,JSON.stringify({...c,saved:Date.now()}))}catch{}}
async function snapshot(root=''){const r=await fetch(root+'assets/sermon-catalog.json',{cache:'no-cache'});if(!r.ok)throw Error('Sermon archive unavailable');return r.json()}
async function refreshPodcast(settings){const src=https(settings?.podcast_rss)||rssURL;const r=await fetch(src,{signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(12000):undefined,cache:'no-cache',credentials:'omit'});if(!r.ok)throw Error('Podcast feed unavailable');const c=parseRSS(await r.text());saveCache(c);return c}
const radioMarkup=(art='assets/logo.png')=>'<div class="radio-cover"><img src="'+esc(art)+'" alt="Oasis of Wisdom Bible Church podcast artwork"><div><span class="media-kicker">OASIS SERMON RADIO</span><h3 id="now-title">Ready to listen?</h3><p id="now-meta">Choose a random message from our podcast archive.</p></div></div><audio id="sermon-audio" class="audio sermon-audio" controls preload="none">Your browser does not support audio playback.</audio><div class="radio-playback-settings"><label for="sermon-speed">Playback speed <select id="sermon-speed" aria-label="Playback speed">'+speeds.map(n=>'<option value="'+n+'"'+(n===1?' selected':'')+'>'+n+'×</option>').join('')+'</select></label></div><div class="radio-actions"><button id="shuffle-sermon" class="btn gold" disabled>▶ Play a random sermon</button><button id="next-sermon" class="btn light" disabled>Next message</button></div><label class="radio-autonext"><input id="radio-autonext" type="checkbox" checked> Keep playing random messages</label><p id="radio-status" class="media-status" role="status" aria-live="polite">Loading podcast catalogue…</p>';
function createRadio(el,root){
 el.innerHTML=radioMarkup(root+'assets/logo.png');
 const audio=$('#sermon-audio',el),title=$('#now-title',el),meta=$('#now-meta',el),status=$('#radio-status',el),shuffle=$('#shuffle-sermon',el),next=$('#next-sermon',el),auto=$('#radio-autonext',el),speed=$('#sermon-speed',el);
 let tracks=[],bag=[],current=null,tracked=false,rate=getSavedRate();speed.value=String(rate);applyPlaybackRate(audio,rate);speed.onchange=()=>{rate=applyPlaybackRate(audio,speed.value);try{localStorage.setItem(rateKey,String(rate))}catch{}};audio.addEventListener('loadedmetadata',()=>applyPlaybackRate(audio,rate));
 function setTracks(rows,art){const original=new Set(tracks.map(t=>t.id));tracks=normalizePodcast(rows);if(art&&https(art))$('.radio-cover img',el).src=https(art);if(tracks.some(t=>!original.has(t.id)))bag=[];shuffle.disabled=next.disabled=!tracks.length;if(!current)status.textContent=tracks.length?'Ready to play.':'No audio available right now. Try one of the podcast platforms.'}
 function pick(){if(!tracks.length)return null;if(!bag.length){bag=tracks.filter(t=>tracks.length===1||t.id!==current?.id).slice();for(let i=bag.length-1;i>0;i--){let j=Math.floor(Math.random()*(i+1));[bag[i],bag[j]]=[bag[j],bag[i]]}}return bag.pop()}
 function play(track){if(!track||!https(track.audio))return;current=track;tracked=false;bag=bag.filter(x=>x.id!==track.id);const parts=titleParts(track.title);title.textContent=parts.name;meta.textContent=[parts.speaker,dateLabel(track.date),durationLabel(track.duration)].filter(Boolean).join(' · ')||'Wonders of Wisdom Hour';audio.src=https(track.audio);applyPlaybackRate(audio,rate);status.textContent='Loading audio…';const result=audio.play();if(result?.catch)result.catch(()=>{status.textContent='Press play in the audio controls to listen.'});}
 shuffle.onclick=()=>play(pick());next.onclick=()=>play(pick());
 audio.addEventListener('playing',()=>{status.textContent='Now playing · Podcast audio';if(!tracked&&current){tracked=true;global.OasisAnalytics?.record('podcast_play',String(current.id||'').toLowerCase())}});audio.addEventListener('pause',()=>{if(current&&!audio.ended)status.textContent='Paused'});audio.addEventListener('ended',()=>{if(auto.checked)play(pick());else status.textContent='Message ended. Choose another sermon to continue.'});audio.addEventListener('error',()=>{status.textContent='This message could not be loaded. Try Next message or an external podcast platform.'});
 return {setTracks,play,pause:()=>audio.pause()};
}
function openVideo(row,radio,embeddedOnly=false){if(!/^[A-Za-z0-9_-]{11}$/.test(row.videoId||''))return;global.OasisAnalytics?.record('video_open',row.videoId);radio?.pause();let old=document.getElementById('sermon-video-dialog');old?.remove();
 let d=document.createElement('dialog');d.className='modal video-modal';d.id='sermon-video-dialog';d.innerHTML='<div class="lightbox-bar"><strong>'+esc(row.title)+'</strong><button type="button" class="iconbutton" aria-label="Close video">×</button></div><div class="video-frame"><iframe title="'+esc(row.title)+'" src="https://www.youtube-nocookie.com/embed/'+esc(row.videoId)+'?autoplay=1" allow="accelerometer; encrypted-media; gyroscope; picture-in-picture; web-share; autoplay" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></div>'+(embeddedOnly?'':'<a class="linktext" href="https://www.youtube.com/watch?v='+esc(row.videoId)+'" target="_blank" rel="noopener">Open on YouTube</a>');document.body.append(d);d.querySelector('button').onclick=()=>d.close();d.addEventListener('close',()=>d.remove());d.showModal();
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
 function paint(){let q=normal(search.value),list=rows.filter(r=>matches(r)&&(!q||normal([r.title,r.preacher,r.description,r.date].join(' ')).includes(q)));if(type==='video'||type==='both')list.sort((a,b)=>(a.streamOrder??Infinity)-(b.streamOrder??Infinity));more.hidden=list.length<=shown;
 grid.innerHTML=list.length?list.slice(0,shown).map(r=>{
  const p=titleParts(r.title),thumb=videoThumbnail(r,root);const category=r.audio&&r.videoId?'Video & audio':r.videoId?'Service video':'Audio';return '<article class="sermon-card"><div class="sermon-thumb '+(r.videoId?'is-video':'')+'">'+(thumb?thumb:'<div class="audio-emblem" aria-hidden="true">♫</div><div class="audio-emblem-label">Sermon audio</div>')+'<span>'+esc(category)+'</span></div><div class="sermon-info"><h3>'+esc(p.name===p.name.toUpperCase()?p.name.toLowerCase().replace(/(^|[\s(:])([a-z])/g,(_,prefix,letter)=>prefix+letter.toUpperCase()):p.name)+'</h3><p class="sermon-meta">'+esc([p.speaker||r.preacher,dateLabel(r.date)||r.age,durationLabel(r.duration)].filter(Boolean).join(' · '))+'</p><div class="sermon-buttons">'+(r.videoId?'<button class="btn small" data-watch="'+esc(r.key)+'">▶ Watch</button>':'')+(r.audio?'<button class="btn outline small" data-listen="'+esc(r.key)+'">♫ Listen</button>':'')+(!r.audio&&!r.videoId&&r.external?'<a class="btn outline small" href="'+esc(r.external)+'" target="_blank" rel="noopener">Open sermon</a>':'')+((r.videoId||r.audio||r.external)?'<a class="btn outline small" href="'+root+'member/#save='+encodeURIComponent(r.videoId?'https://www.youtube.com/watch?v='+r.videoId:r.audio||r.external)+'&amp;title='+encodeURIComponent(r.title)+'">Save to My Oasis</a>':'')+'</div>'+'</div></article>';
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
async function mediaStatus(){if(!global.OasisAPI?.configured)throw Error('Media connection unavailable');const rows=await global.OasisAPI.rest('oasis_media_status','select=*&id=eq.true');if(!rows?.[0])throw Error('Media status unavailable');return rows[0]}
async function mount(settings={},opts={}){
 const root=opts.root||'',el=document.getElementById('radio-player-host');if(!el)return;
 const radio=createRadio(el,root),library=createLibrary(radio,opts.manual||[],root),refreshButton=document.getElementById('refresh-episodes'),savedPlayer=createSavedPlayer(radio);
 let data={podcast:[],video:[],artwork:''},cache=getCache(),lastAttempt=cache?.saved||0,inFlight=false;
 try{data=await snapshot(root)}catch{}
 const archive=data.video||[];let remote=null;setRecentStream(archive,null,root);
 if(cache?.podcast?.length)data={...data,...cache,video:data.video||[]};
 function update(fresh){radio.setTracks(data.podcast,data.artwork);library?.set(data.podcast,data.video,data.artwork,fresh);savedPlayer?.set(data.podcast,data.video,opts.manual||[])}
 let mediaFlight=false;async function refreshMedia(){if(mediaFlight)return;mediaFlight=true;try{const current=await mediaStatus(),next=mergeVideo(current.videos,archive);const changed=JSON.stringify(next)!==JSON.stringify(data.video);remote=current;data.video=next;setLiveStream(current,settings,root);setRecentStream(next,current.live?.status==='live'?current.live:null,root);if(changed)update(!!cache)}catch{setLiveStream(remote,settings,root)}finally{mediaFlight=false}}
 update(!!cache&&Date.now()-cache.saved<RSS_REFRESH_MS);
 async function refresh(force=false){
  if(inFlight||(!force&&Date.now()-lastAttempt<RSS_REFRESH_MS))return;
  inFlight=true;lastAttempt=Date.now();if(refreshButton)refreshButton.disabled=true;library?.status('Checking podcast feed…');
  try{const current=await refreshPodcast(settings);data={...data,...current};update(true)}
  catch{library?.status('Saved episodes · feed unavailable');if(!data.podcast.length){const s=document.getElementById('radio-status');if(s)s.textContent='Podcast audio is temporarily unavailable. Open one of the podcast platforms below.'}}
  finally{inFlight=false;if(refreshButton)refreshButton.disabled=false}
 }
 if(refreshButton)refreshButton.onclick=()=>Promise.allSettled([refresh(true),refreshMedia()]);
 // While this page is open and visible, revalidate the original feed approximately every five minutes.
 setInterval(()=>{if(!document.hidden){refresh();refreshMedia()}},60000);
 document.addEventListener('visibilitychange',()=>{if(!document.hidden){refresh();refreshMedia()}});
 global.addEventListener('online',()=>{refresh(true);refreshMedia()});
 global.addEventListener('pageshow',event=>{if(event.persisted){refresh(true);refreshMedia()}});
 await Promise.allSettled([refresh(),refreshMedia()]);
}
global.OasisMedia={mount,combine,parseRSS,normal,durationLabel,radioMarkup,applyPlaybackRate,setRecentStream,videoThumbnail,mergeVideo,setLiveStream,videoIdFromText,resolveSaved};
})(window);

