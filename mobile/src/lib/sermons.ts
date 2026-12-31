import {Item,https,validVideo} from './api';
import {SITE} from './config';
import {audioFor} from './media-match';
export function artworkFor(item:Item|undefined,media:Item,kind:'audio'|'video') {
 if(!item)return undefined;
 if(kind==='audio'){
  const linked=(media.videos||[]).find((v:Item)=>audioFor(v,[item])?.id===item.id);
  const own=[item.thumbnail,item.image,item.artwork,item.imageUrl].find(v=>https(v)&&v!==media.podcast_artwork);
  if(own)return own;
  const id=validVideo(item.youtubeId)?item.youtubeId:linked?.videoId;
  return validVideo(id)?'https://i.ytimg.com/vi/'+id+'/hqdefault.jpg':undefined;
 }
 return validVideo(item.videoId)?'https://i.ytimg.com/vi/'+item.videoId+'/hqdefault.jpg':undefined;
}
export function sermonLink(kind:'audio'|'video',item:Item){
 if(kind==='video'&&validVideo(item.videoId))return SITE+'/media/#video='+item.videoId;
 if(kind==='audio'&&https(item.audio))return SITE+'/media/#saved='+encodeURIComponent(item.audio)+'&title='+encodeURIComponent(item.title||'Oasis sermon');
 return SITE+'/media/';
}
export function devotionalLink(date:string){return SITE+'/resources/devotionals/?date='+encodeURIComponent(date)}
export function noticeDay(value:unknown){const d=new Date(String(value||''));if(!Number.isFinite(d.valueOf()))return '';const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d);return ['year','month','day'].map(k=>parts.find(p=>p.type===k)?.value).join('-')}
