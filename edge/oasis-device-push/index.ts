// RFC 8291 encrypted preview payloads; fallback is a generic alert for private notices.
import { encryptPush } from "./encrypt.mjs";
import { parseEpisodes, parsePodcastCatalogue } from "./rss.mjs";
import { parseYouTubePage, parseLivePage, resolveLiveStatus, parsePodcastPlaylist, PODCAST_PLAYLIST } from "./video.mjs";
// VAPID keypair is generated server-side, and private JWK is never returned to browsers.
const enc=new TextEncoder();
const b64url=(bytes:Uint8Array)=>btoa(String.fromCharCode(...bytes)).replace(/=/g,"").replace(/\+/g,"-").replace(/\//g,"_");
const js64=(data:unknown)=>b64url(enc.encode(JSON.stringify(data)));
const reply=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers:{"content-type":"application/json","cache-control":"no-store"}});
function valid(raw:string){try{const u=new URL(raw);return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&!u.hash&&(u.hostname==="fcm.googleapis.com"||/(^|\.)push\.services\.mozilla\.com$|(^|\.)push\.apple\.com$|(^|\.)notify\.windows\.com$|(^|\.)wns\.windows\.com$/.test(u.hostname))}catch{return false}}
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply(405,{ok:false});
 const worker=req.headers.get("x-oasis-worker");
 if(!worker||!/^[a-f0-9-]{72}$/.test(worker))return reply(403,{ok:false});
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!base||!key)return reply(503,{ok:false});
 async function rpc(action:string,payload:Record<string,unknown>={}){
  const r=await fetch(base+"/rest/v1/rpc/oasis_push_worker",{method:"POST",headers:{apikey:key!,Authorization:"Bearer "+key,"content-type":"application/json"},body:JSON.stringify({worker,action,payload}),signal:AbortSignal.timeout(10000)});if(!r.ok)throw Error("Worker denied");return await r.json();
 }
 let keys;
 try{keys=await rpc("keys");if(!keys){
  const pair=await crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]) as CryptoKeyPair;
  const raw=new Uint8Array(await crypto.subtle.exportKey("raw",pair.publicKey)),private_jwk=await crypto.subtle.exportKey("jwk",pair.privateKey);
  keys=await rpc("keys",{public_key:b64url(raw),private_jwk});
 }}catch{return reply(403,{ok:false})}
 // Check both independent public sources; errors are recorded rather than reported as a successful refresh.
 try{const poll=await rpc("sermon_poll");if(poll.poll){
  const get=async(url:string)=>{const u=new URL(url);u.searchParams.set("oasis_refresh",String(Math.floor(Date.now()/60000)));const options={signal:AbortSignal.timeout(12000),redirect:"follow" as const,cache:"no-store" as const,headers:{"Cache-Control":"no-cache","Accept-Language":"en-US,en;q=0.9","User-Agent":"Mozilla/5.0 (compatible; OasisMediaCatalog/1.0)"}};let r=await fetch(u,options);if(!r.ok)r=await fetch(url,{...options,signal:AbortSignal.timeout(12000)});if(!r.ok)throw Error("Feed unavailable");const t=await r.text();if(t.length>8000000)throw Error("Feed too large");return t};
  await Promise.allSettled([
   (async()=>{try{const xml=await get("https://anchor.fm/s/b3f408cc/podcast/rss");const catalogue=parsePodcastCatalogue(xml);await rpc("sermon_ingest",{episodes:await parseEpisodes(xml)});await rpc("media_podcast_status",{ok:true,catalogue:catalogue.podcast,artwork:catalogue.artwork})}catch{await rpc("media_podcast_status",{ok:false})}})(),
   (async()=>{
    const [streams,uploads,livePage,podcastPlaylist]=await Promise.allSettled([
     get("https://www.youtube.com/@oasisofwisdom/streams?hl=en").then(t=>parseYouTubePage(t,"streams")),
     get("https://www.youtube.com/@oasisofwisdom/videos?hl=en").then(t=>parseYouTubePage(t,"videos")),
     get("https://www.youtube.com/@oasisofwisdom/live?hl=en").then(parseLivePage),
     get("https://www.youtube.com/playlist?list="+PODCAST_PLAYLIST+"&hl=en").then(parsePodcastPlaylist)
    ]);
    const videos=new Map<string,any>();
    const podcastIds=podcastPlaylist.status==="fulfilled"?podcastPlaylist.value:[];
    const excluded=new Set(podcastIds);
    // If classification fails, preserve the existing uploads and retry on the next poll.
    for(const result of [streams,podcastPlaylist.status==="fulfilled"?uploads:null])if(result?.status==="fulfilled")for(const v of result.value)if(!excluded.has(v.id))videos.set(v.id,v);
    const active=streams.status==="fulfilled"?streams.value.find(v=>v.live):null;
    const handle=livePage.status==="fulfilled"?livePage.value:null;
    let watch:any=null;
    if(active&&!(handle?.status==="live"&&handle.id===active.id)){
     try{watch=parseLivePage(await get("https://www.youtube.com/watch?v="+active.id+"&hl=en"))}catch{/* The verified channel's current LIVE badge is a positive signal. */}
    }
    const live:any=resolveLiveStatus(handle,active,watch)??(handle?.status==="channel"&&streams.status==="fulfilled"?{status:"offline"}:null);
    if(live?.status==="live")videos.set(live.id,{id:live.id,title:live.title,published:live.published||new Date().toISOString(),source:"streams",live:true});
    await rpc("media_ingest",{videos:[...videos.values()].slice(0,100),live,streams_ok:streams.status==="fulfilled",uploads_ok:uploads.status==="fulfilled"&&podcastPlaylist.status==="fulfilled",podcast_ids:podcastIds,podcast_playlist_ok:podcastPlaylist.status==="fulfilled"});
   })()
  ]);
 }}catch{/* Feed outages must not interrupt ordinary push delivery. */}
 let privateKey:CryptoKey,rows:Array<{id:string;tries:number;endpoint:string;p256dh?:string;auth_secret?:string;title?:string;body?:string;destination?:string;is_live?:boolean;expires_at?:string}>;
 try{privateKey=await crypto.subtle.importKey("jwk",keys.private_jwk,{name:"ECDSA",namedCurve:"P-256"},false,["sign"]);rows=await rpc("claim")}catch{return reply(503,{ok:false})}
 let sent=0;
 for(const row of rows){
  let state="failed",mode=row.title&&row.body?"missing_keys":"private";
  const ttl=row.is_live?Math.min(90,Math.floor((Date.parse(row.expires_at||"")-Date.now())/1000)):3600;
  if(row.is_live&&(!Number.isFinite(ttl)||ttl<=0)){try{await rpc("finish",{id:row.id,attempt:row.tries,state:"failed",mode})}catch{}continue}
  if(valid(row.endpoint)){try{
   const audience=new URL(row.endpoint).origin,claims=js64({aud:audience,exp:Math.floor(Date.now()/1000)+3600,sub:"mailto:info@oowbc.com.ng"});
   const unsigned=js64({typ:"JWT",alg:"ES256"})+"."+claims;
   const signature=new Uint8Array(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},privateKey,enc.encode(unsigned)));
   const jwt=unsigned+"."+b64url(signature);
   const headers:Record<string,string>={Authorization:"vapid t="+jwt+", k="+keys.public_key,TTL:String(ttl),Urgency:(row.destination==="media"||row.title==="Device notification test")?"high":"normal"};
   let body:Uint8Array|undefined;
   if(row.p256dh&&row.auth_secret&&row.title&&row.body){
    try{body=await encryptPush(row.p256dh,row.auth_secret,{v:1,title:row.title.slice(0,220),body:row.body.slice(0,450),destination:row.destination==="media"?"media":"notifications",id:row.id});headers["Content-Encoding"]="aes128gcm";headers["Content-Type"]="application/octet-stream";mode="preview"}catch{mode="encryption_failed";/* Never plaintext. */}
   }
   const r=await fetch(row.endpoint,{method:"POST",headers,body,redirect:"error",signal:AbortSignal.timeout(8000)});
   state=r.ok?"sent":r.status===404||r.status===410?"gone":r.status===429||r.status>=500?"retry":"failed";if(r.ok)sent++;
  }catch{state="retry"}}
  try{await rpc("finish",{id:row.id,attempt:row.tries,state,mode})}catch{/* lease will recover */}
 }
 return reply(200,{ok:true,sent});
});


