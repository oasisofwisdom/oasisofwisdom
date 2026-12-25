// Public metadata only. No video/audio data is requested.
const clean=s=>String(s||'').replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g,' ').trim().slice(0,160);
const valid=v=>/^[A-Za-z0-9_-]{11}$/.test(v.id)&&v.title;
export function parseVideoCatalog(text){
 const catalog=JSON.parse(text);
 if(!Array.isArray(catalog.video))throw Error('Invalid catalog');
 return catalog.video.slice(0,35).map(v=>({id:v.videoId,title:clean(v.title)})).filter(valid);
}
export function parseYouTubePage(html){
 const match=html.match(/(?:var\s+ytInitialData\s*=|window\["ytInitialData"\]\s*=)\s*(\{[\s\S]*?\});?\s*<\/script>/);
 if(!match)throw Error('YouTube metadata unavailable');
 const data=JSON.parse(match[1]),out=new Map();
 const label=x=>x?.simpleText||x?.runs?.map(r=>r.text).join('')||'';
 function walk(x){
  if(!x||typeof x!=='object')return;
  for(const key of ['videoRenderer','gridVideoRenderer']){
   const v=x[key];if(!v)continue;
   const t=label(v.title),age=label(v.publishedTimeText),styles=(v.thumbnailOverlays||[]).map(o=>o.thumbnailOverlayTimeStatusRenderer?.style);
   const live=styles.includes('LIVE')||(v.badges||[]).some(b=>b.metadataBadgeRenderer?.style==='BADGE_STYLE_TYPE_LIVE_NOW');
   const recent=/\b(?:second|minute|hour)s? ago\b/i.test(age)||/\b(?:1 day|yesterday)\b/i.test(age);
   if((live||recent)&&!styles.includes('UPCOMING')&&!v.upcomingEventData){const item={id:v.videoId,title:clean(t)};if(valid(item))out.set(item.id,item)}
  }
  for(const v of Object.values(x))walk(v);
 }
 walk(data);return [...out.values()].slice(0,15);
}
