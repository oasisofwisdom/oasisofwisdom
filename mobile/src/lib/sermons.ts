import {Item,https,validVideo} from './api';
import {SITE} from './config';
import {appLink} from './app-links';
import {audioFor} from './media-match';
const videoMatches=new WeakMap<Item[],WeakMap<Item,Item|null>>();
export function videoFor(item:Item|undefined,media:Item){if(!item)return null;if(validVideo(item.youtubeId))return {videoId:item.youtubeId,title:item.title};const videos:Item[]=media.videos||[];let matches=videoMatches.get(videos);if(!matches){matches=new WeakMap();videoMatches.set(videos,matches)}if(matches.has(item))return matches.get(item)||null;const single=[item];const linked=videos.filter((v:Item)=>validVideo(v.videoId)&&audioFor(v,single)?.id===item.id);const result=linked.length===1?linked[0]:null;matches.set(item,result);return result}
export function videoArtwork(id:string,quality:'maxresdefault'|'sddefault'|'hqdefault'|'mqdefault'='maxresdefault'){return 'https://i.ytimg.com/vi/'+id+'/'+quality+'.jpg'}
function videoCandidates(id:string,compact:boolean){return (compact?['sddefault','hqdefault','mqdefault']:['maxresdefault','sddefault','hqdefault','mqdefault']).map(q=>videoArtwork(id,q as Parameters<typeof videoArtwork>[1]))}
/** Full-size RSS artwork first, then verified recording art, then the show cover. */
export function artworkCandidates(item:Item|undefined,media:Item,kind:'audio'|'video',compact=false):string[]{
 if(!item)return [];
 const candidates:string[]=[];
 const add=(v:unknown)=>{if(https(v)&&!candidates.includes(v as string))candidates.push(v as string)};
 if(kind==='audio'){
  const own=[item.artwork,item.image,item.imageUrl,item.thumbnail].find(v=>https(v)&&v!==media.podcast_artwork);
  add(own);
  // An RSS youtubeId can be an auto-generated podcast copy, not a recording.
  const recording=(media.videos||[]).find((v:Item)=>validVideo(v.videoId)&&v.videoId===item.youtubeId)||(!validVideo(item.youtubeId)?videoFor(item,media):null);
  if(validVideo(recording?.videoId))videoCandidates(recording.videoId,compact).forEach(add);
  add(media.podcast_artwork);
  [item.artwork,item.image,item.imageUrl,item.thumbnail].forEach(add);
 }else if(validVideo(item.videoId)){
  videoCandidates(item.videoId,compact).forEach(add);
  add(item.thumbnail);
 }
 return candidates;
}
export function artworkFor(item:Item|undefined,media:Item,kind:'audio'|'video'){return artworkCandidates(item,media,kind)[0]}
export function sermonLink(kind:'audio'|'video',item:Item){
 if(kind==='video'&&validVideo(item.videoId))return appLink('video',{id:item.videoId});
 if(kind==='audio'&&https(item.audio))return appLink('audio',{id:String(item.id)});
 return SITE+'/media/';
}
export function devotionalLink(date:string){return appLink('devotional',{day:date})}
export function noticeDay(value:unknown){const d=new Date(String(value||''));if(!Number.isFinite(d.valueOf()))return '';const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d);return ['year','month','day'].map(k=>parts.find(p=>p.type===k)?.value).join('-')}
