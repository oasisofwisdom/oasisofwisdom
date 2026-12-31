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

function chapterSeconds(t){const parts=String(t||'').trim().split(':');if(parts.length<2||parts.length>3||!parts.every(x=>/^\d+(?:\.\d+)?$/.test(x)))return NaN;const n=parts.map(Number);if(n.slice(1).some(x=>x>=60))return NaN;return n.reduce((a,b)=>a*60+b,0)}
function episodeChapters(item,duration){
 const max=chapterSeconds(duration),rows=[];const push=(start,title)=>{const t=chapterSeconds(start),name=plain(title).slice(0,180);if(Number.isFinite(t)&&t>=0&&(!Number.isFinite(max)||t<max)&&name)rows.push({start:t,title:name})};
 for(const [tag] of item.matchAll(/<psc:chapter\b[^>]*>/gi))push(attr(tag,'start'),attr(tag,'title'));
 if(!rows.length){
  for(const source of [field(item,'description'),field(item,'content:encoded')]){
   const lines=source.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g,'$1').replace(/<\s*br\s*\/?>|<\/\s*(?:p|div|li|tr|h[1-6])\s*>|&#(?:10|13);/gi,'\n').split(/\r?\n/);
   const manual=[];
   for(const line of lines){const clean=plain(line).replace(/&nbsp;/g,' ');const m=clean.match(/^\s*[\[(]?(\d{1,2}:\d{2}(?::\d{2})?)[\])]?\s*(?:[-–—:]\s*)?(.+)$/);if(m){const start=chapterSeconds(m[1]);if(Number.isFinite(start)&&m[2].trim())manual.push([m[1],m[2]])}}
   // Require real chapter-like time series rather than treating a Scripture reference as a timestamp.
   if(manual.length>=2&&chapterSeconds(manual[0][0])<=5&&manual.every((v,i)=>i===0||chapterSeconds(v[0])>chapterSeconds(manual[i-1][0]))){for(const [start,title] of manual)push(start,title);break}
  }
 }
 const seen=new Set();return rows.sort((a,b)=>a.start-b.start).filter(x=>{if(seen.has(x.start))return false;seen.add(x.start);return true}).slice(0,100);
}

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
  const episodeImage=item.match(/<itunes:image\b[^>]*>/i)?.[0]||'',mediaThumb=item.match(/<media:thumbnail\b[^>]*>/i)?.[0]||'';
  const artwork=https(attr(episodeImage,'href'))||https(attr(mediaThumb,'url'))||https(plain(field(field(item,'image'),'url')));
  const duration=plain(field(item,'itunes:duration')).slice(0,30),chapters=episodeChapters(item,duration);
  out.push({id:id.slice(0,500),title,date:date.slice(0,10),published:date,duration,...(chapters.length?{chapters}:{}),audio,url:https(plain(field(item,'link'))),youtubeId,...(artwork&&artwork.length<=2000?{artwork}:{})});
 }
 if(!out.length)throw Error('No playable podcast items');
 const header=xml.split(/<item(?:\s|>)/i)[0],image=header.match(/<itunes:image\b[^>]*>/i)?.[0]||'';
 return {podcast:out.sort((a,b)=>b.published.localeCompare(a.published)).slice(0,50),artwork:https(attr(image,'href'))};
}
