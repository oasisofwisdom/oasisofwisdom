import {deliverNativePush} from "./native-push.ts";
// RFC 8291 encrypted preview payloads; fallback is a generic alert for private notices.
import { encryptPush } from "./encrypt.mjs";
import { parseEpisodes, parsePodcastCatalogue } from "./rss.mjs";
import { parseYouTubePage, parseLivePage, resolveLiveStatus, parsePodcastPlaylist, parseYouTubeFeed, verifyPublicUpload, parseUploadsPlaylist, planUploadCandidates, podcastTitle, inspectWatch, auditPlan, inspectApiVideo, UPLOADS_PLAYLIST, CHANNEL, PODCAST_PLAYLIST } from "./video.mjs";
import { ARCHIVE_IDS } from "./archive-ids.mjs";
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
  const get=async(url:string)=>{const u=new URL(url);u.searchParams.set("oasis_refresh",String(Math.floor(Date.now()/60000)));const options={signal:AbortSignal.timeout(12000),redirect:"follow" as const,cache:"no-store" as const,headers:{"Cache-Control":"no-cache","Accept-Language":"en-US,en;q=0.9","User-Agent":"Mozilla/5.0 (compatible; OasisMediaCatalog/1.0)"}};let r=await fetch(u,options);if(!r.ok)r=await fetch(url,{...options,signal:AbortSignal.timeout(12000)});if(!r.ok)throw Error("Feed HTTP "+r.status);const t=await r.text();if(t.length>8000000)throw Error("Feed too large");return t};
  const podcastSnapshot=get("https://anchor.fm/s/b3f408cc/podcast/rss").then(async xml=>({catalogue:parsePodcastCatalogue(xml),episodes:await parseEpisodes(xml)}));
  await Promise.allSettled([
   (async()=>{try{const {catalogue,episodes}=await podcastSnapshot;await rpc("sermon_ingest",{episodes});await rpc("media_podcast_status",{ok:true,catalogue:catalogue.podcast,artwork:catalogue.artwork})}catch{await rpc("media_podcast_status",{ok:false})}})(),
   (async()=>{
    const [streams,uploads,livePage,podcastPlaylist,atom,uploadPlaylist,canonical,stored,rss,canonicalStreams,canonicalLive]=await Promise.allSettled([
     get("https://www.youtube.com/@oasisofwisdom/streams?hl=en").then(t=>parseYouTubePage(t,"streams")),
     get("https://www.youtube.com/@oasisofwisdom/videos?hl=en").then(t=>parseYouTubePage(t,"videos")),
     get("https://www.youtube.com/@oasisofwisdom/live?hl=en").then(parseLivePage),
     get("https://www.youtube.com/playlist?list="+PODCAST_PLAYLIST+"&hl=en").then(parsePodcastPlaylist),
     get("https://www.youtube.com/feeds/videos.xml?channel_id="+CHANNEL).then(parseYouTubeFeed),
     get("https://www.youtube.com/playlist?list="+UPLOADS_PLAYLIST+"&hl=en").then(parseUploadsPlaylist),
     get("https://www.youtube.com/channel/"+CHANNEL+"/videos?hl=en").then(t=>parseYouTubePage(t,"videos")),
     fetch(base+"/rest/v1/oasis_media_status?id=eq.true&select=videos,podcast_video_ids,podcast_playlist_checked_at,podcast_episodes,unavailable_video_ids,availability_cursor,live",{headers:{apikey:key!,Authorization:"Bearer "+key},signal:AbortSignal.timeout(5000)}).then(async r=>{if(!r.ok)throw Error("Catalogue unavailable");return (await r.json())[0]}),
     podcastSnapshot,
     get("https://www.youtube.com/channel/"+CHANNEL+"/streams?hl=en").then(t=>parseYouTubePage(t,"streams")),
     get("https://www.youtube.com/channel/"+CHANNEL+"/live?hl=en").then(parseLivePage)
    ]);
    const videos=new Map<string,any>();
    const cached=stored.status==="fulfilled"?stored.value:null;
    const podcastIds=podcastPlaylist.status==="fulfilled"?podcastPlaylist.value:[];
    const cachedIds=Array.isArray(cached?.podcast_video_ids)?cached.podcast_video_ids:[];
    // Fresh playlist and RSS metadata are required to admit any new
    // ordinary upload. Existing verified streams are independent of that gate.
    const exclusionReady=podcastPlaylist.status==="fulfilled"&&rss.status==="fulfilled"&&!!cached;
    const excluded=new Set<string>([...cachedIds,...podcastIds]);
    const exact=new Map<string,string>(atom.status==="fulfilled"?atom.value.map(v=>[v.id,v.published] as [string,string]):[]);
    const previous=new Map<string,string>((Array.isArray(cached?.videos)?cached.videos:[]).map((v:any)=>[v.videoId,v.published]));
    for(const v of [...(streams.status==="fulfilled"?streams.value:[]),...(canonicalStreams.status==="fulfilled"?canonicalStreams.value:[])])if(!excluded.has(v.id))videos.set(v.id,{...v,published:v.live?v.published:exact.get(v.id)||previous.get(v.id)||v.published});
    const audioRows=[...(Array.isArray(cached?.podcast_episodes)?cached.podcast_episodes:[]),...(rss.status==="fulfilled"?rss.value.catalogue.podcast:[])];
    const plan=planUploadCandidates({
     tabs:[...(uploads.status==="fulfilled"?uploads.value:[]),...(canonical.status==="fulfilled"?canonical.value:[])],
     independent:[...(uploadPlaylist.status==="fulfilled"?uploadPlaylist.value:[]),...(atom.status==="fulfilled"?atom.value:[])],
     existing:Array.isArray(cached?.videos)?cached.videos:[],streamIds:[...videos.keys()],
     excludedIds:[...excluded],rssEpisodes:audioRows,classificationReady:exclusionReady
    });
    for(const v of plan.retained)videos.set(v.id,{...v,published:exact.get(v.id)||v.published});
    const rssTitles=new Set(audioRows.map((v:any)=>podcastTitle(v.title)));
    const checked=await Promise.allSettled(plan.pending.map(async (v:any)=>verifyPublicUpload(await get("https://www.youtube.com/watch?v="+v.id+"&hl=en"),v)));
    for(const r of checked)if(r.status==="fulfilled"&&r.value&&!excluded.has(r.value.id)&&!rssTitles.has(podcastTitle(r.value.title)))videos.set(r.value.id,r.value);
    const active=[...(streams.status==="fulfilled"?streams.value:[]),...(canonicalStreams.status==="fulfilled"?canonicalStreams.value:[])].find(v=>v.live&&!excluded.has(v.id));
    const handle=[livePage,canonicalLive].map(r=>r.status==="fulfilled"?r.value:null).find(v=>v?.status==="live")??(livePage.status==="fulfilled"?livePage.value:canonicalLive.status==="fulfilled"?canonicalLive.value:null);
    let watch:any=null;
    if(active&&!(handle?.status==="live"&&handle.id===active.id)){
     try{watch=parseLivePage(await get("https://www.youtube.com/watch?v="+active.id+"&hl=en"))}catch{/* The verified channel's current LIVE badge is a positive signal. */}
    }
    let live:any=resolveLiveStatus(handle,active,watch)??(handle?.status==="channel"&&streams.status==="fulfilled"?{status:"offline"}:null);
    // Independently check recent feed/playlist candidates for ongoing or recently ended streams.
    // An API key is optional; keep it server-side. Without it, explicit watch metadata is used.
    const priorIds=Array.isArray(cached?.videos)?cached.videos.map((v:any)=>v.videoId):[];
    const hidden=Array.isArray(cached?.unavailable_video_ids)?cached.unavailable_video_ids:[];
    const audit=auditPlan(priorIds,ARCHIVE_IDS,[...excluded],hidden,cached?.availability_cursor,12);
    const recent=[cached?.live?.videoId,...(atom.status==="fulfilled"?atom.value.slice(0,4).map(v=>v.id):[]),...(uploadPlaylist.status==="fulfilled"?uploadPlaylist.value.slice(0,6).map(v=>v.id):[]),...priorIds.slice(0,2)].filter(id=>typeof id==="string"&&/^[\w-]{11}$/.test(id)&&!excluded.has(id));
    const discover=[...new Set<string>(recent)].slice(0,9);
    let checks:any[]=[];
    const keyYT=Deno.env.get("YOUTUBE_DATA_API_KEY");
    if(keyYT){try{
      const api=async(resource:string,params:Record<string,string>)=>{const u=new URL("https://www.googleapis.com/youtube/v3/"+resource);for(const [k,v] of Object.entries({...params,key:keyYT}))u.searchParams.set(k,v);const response=await fetch(u,{signal:AbortSignal.timeout(10000),cache:"no-store"});if(!response.ok)throw Error("YouTube API "+response.status);const data=await response.json();if(!Array.isArray(data.items))throw Error("Invalid YouTube API response");return data.items};
      const uploadsAPI=await api("playlistItems",{part:"contentDetails",playlistId:UPLOADS_PLAYLIST,maxResults:"20"});
      const apiIds=uploadsAPI.map((v:any)=>v.contentDetails?.videoId).filter((id:string)=>/^[\w-]{11}$/.test(id)&&!excluded.has(id));
      const ids=[...new Set<string>([...apiIds,...discover,...audit.ids])].slice(0,50);
      if(ids.length){const items=await api("videos",{part:"snippet,status,liveStreamingDetails",id:ids.join(",")});checks=ids.map(id=>inspectApiVideo(id,items));}
     }catch{console.warn("oasis-youtube-api unavailable; falling back to public metadata")}}
    if(!checks.length){
     const ids=[...new Set<string>([...discover,...audit.ids])];
     checks=(await Promise.allSettled(ids.map(async id=>inspectWatch(await get("https://www.youtube.com/watch?v="+id+"&hl=en"),id)))).flatMap(r=>r.status==="fulfilled"?[r.value]:[]);
    }
    for(const c of checks){
     if(c.state!=="public"||excluded.has(c.id))continue;
     if(c.live)live=c.live;
     if(c.video?.source==="streams"&&(c.video.live||Date.parse(c.video.published)>Date.now()-48*3600000||priorIds.includes(c.id)||hidden.includes(c.id)||ARCHIVE_IDS.includes(c.id)))videos.set(c.id,c.video);
     if(c.video?.source==="videos"&&exclusionReady&&!rssTitles.has(podcastTitle(c.video.title))&&(priorIds.includes(c.id)||hidden.includes(c.id)||ARCHIVE_IDS.includes(c.id)||Date.parse(c.video.published)>Date.now()-48*3600000))videos.set(c.id,c.video);
    }
    if(live?.status==="live"&&excluded.has(live.id))live=null;
    if(live?.status==="live")videos.set(live.id,{id:live.id,title:live.title,published:live.published||new Date().toISOString(),source:"streams",live:true});
    console.log("oasis-media-sources",JSON.stringify({streams:streams.status,uploads:uploads.status,atom:atom.status,atomCount:atom.status==="fulfilled"?atom.value.length:0,atomError:atom.status==="rejected"?String(atom.reason).slice(0,100):undefined,uploadPlaylist:uploadPlaylist.status,uploadPlaylistCount:uploadPlaylist.status==="fulfilled"?uploadPlaylist.value.length:0,canonical:canonical.status,playlist:podcastPlaylist.status,classified:videos.size,cachedExclusions:cachedIds.length,rss:rss.status,admissionReady:exclusionReady,ambiguousUploads:plan.ambiguous,pendingOrdinaryUploads:plan.pending.length,apiConfigured:!!keyYT,verifiedWatchCount:checks.filter(c=>c.state==="public").length,availabilityChecks:checks.filter(c=>c.state!=="unknown").length,detectedLive:live?.status==="live"}));
    try{const allowed=new Set([...priorIds,...ARCHIVE_IDS,...hidden]);const audited=checks.filter(c=>allowed.has(c.id)&&["public","unavailable"].includes(c.state)).map(c=>({id:c.id,state:c.state}));const result=await fetch(base+"/rest/v1/rpc/oasis_media_reconcile",{method:"POST",headers:{apikey:key!,Authorization:"Bearer "+key,"content-type":"application/json"},body:JSON.stringify({worker,checks:audited,next_cursor:audit.next}),signal:AbortSignal.timeout(10000)});if(!result.ok)console.warn("oasis-media-reconcile HTTP "+result.status)}catch{console.warn("oasis-media-reconcile unavailable")}
    await rpc("media_ingest",{videos:[...videos.values()].sort((a,b)=>Date.parse(b.published)-Date.parse(a.published)).slice(0,100),live,streams_ok:streams.status==="fulfilled",uploads_ok:exclusionReady&&(uploads.status==="fulfilled"||canonical.status==="fulfilled"||atom.status==="fulfilled"||uploadPlaylist.status==="fulfilled"),podcast_ids:podcastIds,podcast_playlist_ok:podcastPlaylist.status==="fulfilled"});
   })()
  ]);
 }}catch{/* Feed outages must not interrupt ordinary push delivery. */}
 const nativeDelivery=deliverNativePush(base,key,worker).catch(()=>0);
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
    try{body=await encryptPush(row.p256dh,row.auth_secret,{v:1,title:row.title.slice(0,220),body:row.body.slice(0,450),destination:row.destination==="media"?"media":/^daily-verse:\d{4}-\d{2}-\d{2}$/.test(row.destination||"")?row.destination:/^prophecy:facebook-[0-9]{5,30}$/.test(row.destination||"")?row.destination:"notifications",id:row.id});headers["Content-Encoding"]="aes128gcm";headers["Content-Type"]="application/octet-stream";mode="preview"}catch{mode="encryption_failed";/* Never plaintext. */}
   }
   const r=await fetch(row.endpoint,{method:"POST",headers,body,redirect:"error",signal:AbortSignal.timeout(8000)});
   state=r.ok?"sent":r.status===404||r.status===410?"gone":r.status===429||r.status>=500?"retry":"failed";if(r.ok)sent++;
  }catch{state="retry"}}
  try{await rpc("finish",{id:row.id,attempt:row.tries,state,mode})}catch{/* lease will recover */}
 }
 return reply(200,{ok:true,sent,native_sent:await nativeDelivery});
});



