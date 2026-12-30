// Fixed, public church podcast feed only. XML fields are treated as untrusted text.
const entities={amp:'&',lt:'<',gt:'>',quot:'"',apos:"'"};
function plain(s){return s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g,'$1').replace(/<[^>]*>/g,' ').replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi,(m,v)=>{if(v[0]==='#'){const n=v[1].toLowerCase()==='x'?parseInt(v.slice(2),16):Number(v.slice(1));return Number.isInteger(n)&&n>0&&n<=0x10ffff?String.fromCodePoint(n):''}return entities[v.toLowerCase()]??m}).replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g,' ').replace(/\s+/g,' ').trim()}
const field=(s,name)=>s.match(new RegExp('<'+name+'(?:\\s[^>]*)?>([\\s\\S]*?)<\\/'+name+'\\s*>','i'))?.[1]||'';
export async function parseEpisodes(xml){
 if(!/<rss[\s>]/i.test(xml)||!/<channel[\s>]/i.test(xml))throw Error('Invalid RSS feed');
 const matches=[...xml.matchAll(/<item(?:\s[^>]*)?>([\s\S]*?)<\/item\s*>/gi)].slice(0,50),out=[];
 for(const [,item] of matches){
  const title=plain(field(item,'title')).slice(0,160),guid=plain(field(item,'guid'))||plain(field(item,'link')),date=Date.parse(plain(field(item,'pubDate')));
  if(!title||!guid||!Number.isFinite(date))continue;
  const hash=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(guid));
  out.push({id:Array.from(new Uint8Array(hash),b=>b.toString(16).padStart(2,'0')).join(''),title,published:new Date(date).toISOString()});
 }
 if(!out.length)throw Error('No valid RSS items');return out;
}

const https=s=>{try{const u=new URL(s);return u.protocol==='https:'&&!u.username&&!u.password?u.href:''}catch{return ''}};
const attr=(tag,key)=>plain(tag.match(new RegExp('(?:^|\\s)'+key+'\\s*=\\s*(["\'])([\\s\\S]*?)\\1','i'))?.[2]||'');
export function parsePodcastCatalogue(xml){
 if(!/<rss[\s>]/i.test(xml)||!/<channel[\s>]/i.test(xml))throw Error('Invalid RSS feed');
 const out=[],seen=new Set();
 for(const [,item] of xml.matchAll(/<item(?:\s[^>]*)?>([\s\S]*?)<\/item\s*>/gi)){
  const tag=item.match(/<enclosure\b[^>]*>/i)?.[0]||'',audio=https(attr(tag,'url')),type=attr(tag,'type');
  const title=plain(field(item,'title')).slice(0,500),id=plain(field(item,'guid'))||audio,published=Date.parse(plain(field(item,'pubDate')));
  if(!audio||!type.startsWith('audio/')||!title||!id||!Number.isFinite(published)||seen.has(id)||audio.length>3000)continue;
  seen.add(id);const date=new Date(published).toISOString();
  const notes=plain(field(item,'description')+' '+field(item,'content:encoded'));
  const youtubeId=notes.match(/(?:https?:\/\/)?(?:www\.|m\.)?(?:youtube\.com\/(?:watch\?v=|live\/|embed\/)|youtu\.be\/)([A-Za-z0-9_-]{11})(?![A-Za-z0-9_-])/i)?.[1]||'';
  out.push({id:id.slice(0,500),title,date:date.slice(0,10),published:date,duration:plain(field(item,'itunes:duration')).slice(0,30),audio,url:https(plain(field(item,'link'))),youtubeId});
 }
 if(!out.length)throw Error('No playable podcast items');
 const header=xml.split(/<item(?:\s|>)/i)[0],image=header.match(/<itunes:image\b[^>]*>/i)?.[0]||'';
 return {podcast:out.sort((a,b)=>b.published.localeCompare(a.published)).slice(0,50),artwork:https(attr(image,'href'))};
}
