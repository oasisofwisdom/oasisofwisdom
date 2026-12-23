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
