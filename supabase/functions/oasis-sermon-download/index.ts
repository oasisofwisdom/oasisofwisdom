// Public, catalogue-only speech download relay. No member identity or credentials
// are accepted. A service-only RPC reserves a bounded daily/monthly byte budget.
const PROJECT = Deno.env.get("SUPABASE_URL") || "";
const SECRET = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const ORIGINS = new Set(["https://www.oowbc.com.ng","https://oowbc.com.ng"]);
const RSS = "https://anchor.fm/s/b3f408cc/podcast/rss";
const ARCHIVE = "https://www.oowbc.com.ng/assets/sermon-catalog.json";
const HOST = "d3ctxlq1ktw2nl.cloudfront.net";
const MAX = 100_000_000;
const ID = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
function direct(raw:string):URL|null {
 try{
  let u=new URL(raw);
  if(u.protocol!=="https:"||u.username||u.password||u.port)return null;
  if(u.hostname==="anchor.fm"){
   const encoded=u.pathname.match(/^\/s\/b3f408cc\/podcast\/play\/\d+\/(.+)$/)?.[1];
   if(!encoded)return null;u=new URL(decodeURIComponent(encoded));
  }
  return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&u.hostname===HOST&&/\.(mp3|m4a|aac|ogg|opus|wav|flac)$/i.test(u.pathname)?u:null;
 }catch{return null}
}
const decode=(s:string)=>s.replace(/&amp;/g,"&").replace(/&quot;/g,'"').replace(/&apos;/g,"'").replace(/&lt;/g,"<").replace(/&gt;/g,">");
let entries=new Map<string,string>(),expires=0,inFlight:Promise<void>|null=null;
async function loadCatalogue() {
 if(Date.now()<expires)return;if(inFlight)return inFlight;
 inFlight=(async()=>{
  const next=new Map<string,string>();
  try{
   const r=await fetch(RSS,{signal:AbortSignal.timeout(12000),redirect:"error"});if(!r.ok)throw Error("feed");
   const xml=await r.text();if(xml.length>6_000_000)throw Error("feed too large");
   for(const match of xml.matchAll(/<item(?:\s[^>]*)?>([\s\S]*?)<\/item>/gi)){
    const item=match[1],guid=item.match(/<guid(?:\s[^>]*)?>([\s\S]*?)<\/guid>/i)?.[1]?.trim(),enc=item.match(/<enclosure\b[^>]*>/i)?.[0],url=enc?.match(/\burl\s*=\s*["']([^"']+)["']/i)?.[1];
    if(guid&&ID.test(guid)&&url&&direct(decode(url)))next.set(guid.toLowerCase(),decode(url));
   }
  }catch{/* A published archive remains a verified fallback. */}
  try{
   const r=await fetch(ARCHIVE,{signal:AbortSignal.timeout(10000),redirect:"error"});if(r.ok){const data=await r.json();for(const p of data.podcast||[])if(ID.test(p.id||"")&&!next.has(p.id.toLowerCase())&&direct(p.audio))next.set(p.id.toLowerCase(),p.audio)}
  }catch{}
  if(next.size){entries=next;expires=Date.now()+60_000}
 })().finally(()=>{inFlight=null});return inFlight;
}
async function reserve(bytes:number){
 if(!PROJECT||!SECRET)return false;
 const r=await fetch(PROJECT+"/rest/v1/rpc/oasis_reserve_sermon_download",{method:"POST",headers:{apikey:SECRET,Authorization:"Bearer "+SECRET,"Content-Type":"application/json"},body:JSON.stringify({p_bytes:bytes}),signal:AbortSignal.timeout(8000)});
 return r.ok&&await r.json()===true;
}
Deno.serve(async(req)=>{
 const origin=req.headers.get("origin")||"",headers=new Headers({"Vary":"Origin","Cache-Control":"no-store","X-Content-Type-Options":"nosniff","Access-Control-Allow-Methods":"GET, OPTIONS","Access-Control-Allow-Headers":"apikey","Access-Control-Expose-Headers":"Content-Length, Content-Type"});
 const fail=(status:number,error:string)=>new Response(JSON.stringify({error}),{status,headers:new Headers({...Object.fromEntries(headers),"Content-Type":"application/json"})});
 if(!ORIGINS.has(origin))return fail(403,"Origin not allowed");
 headers.set("Access-Control-Allow-Origin",origin);
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="GET")return fail(405,"Method not allowed");
 // The existing public publishable key is required; no logged-in token is used.
 // This is not a user access-control boundary: only published catalogue IDs work.
 if(req.headers.get("apikey")!=="sb_publishable_8B67Py1G9TZIyIXbKSbdtg_J64hHB1M")return fail(401,"Invalid public site key");
 const url=new URL(req.url),id=url.searchParams.get("id")||"";
 if(!ID.test(id)||[...url.searchParams].length!==1)return fail(400,"Invalid sermon");
 try{
  await loadCatalogue();const raw=entries.get(id.toLowerCase()),source=raw&&direct(raw);
  if(!source)return fail(404,"Episode not available");
  const upstream=await fetch(source.href,{redirect:"error",signal:AbortSignal.timeout(125000),headers:{"Accept-Encoding":"identity"}});
  if(!upstream.ok||!upstream.body)return fail(502,"Podcast host unavailable");
  const bytes=Number(upstream.headers.get("content-length")),type=upstream.headers.get("content-type")||"";
  if(!Number.isSafeInteger(bytes)||bytes<=0||bytes>MAX||!(/^(audio\/|application\/octet-stream|binary\/octet-stream)/i.test(type))){await upstream.body.cancel();return fail(413,"File unavailable for named download")}
  if(!await reserve(bytes)){await upstream.body.cancel();return fail(429,"Download allowance reached")}
  headers.set("Content-Type",type);headers.set("Content-Length",String(bytes));
  // Enforce declared size and cancel upstream on client disconnect.
  let sent=0;
  const body=upstream.body.pipeThrough(new TransformStream<Uint8Array,Uint8Array>({transform(chunk,ctl){sent+=chunk.byteLength;if(sent>bytes){ctl.error(Error("Audio size exceeded"));return}ctl.enqueue(chunk)}}));
  return new Response(body,{headers});
 }catch{return fail(502,"Download unavailable")}
});
