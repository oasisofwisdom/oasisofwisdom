// Payload-free Web Push per RFC 8030/8292. A generic alert reveals no private event or identity.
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
 let privateKey:CryptoKey,rows:Array<{id:string;tries:number;endpoint:string}>;
 try{privateKey=await crypto.subtle.importKey("jwk",keys.private_jwk,{name:"ECDSA",namedCurve:"P-256"},false,["sign"]);rows=await rpc("claim")}catch{return reply(503,{ok:false})}
 let sent=0;
 for(const row of rows){
  let state="failed";
  if(valid(row.endpoint)){try{
   const audience=new URL(row.endpoint).origin,claims=js64({aud:audience,exp:Math.floor(Date.now()/1000)+3600,sub:"mailto:oasisofwisdomchurch1@gmail.com"});
   const unsigned=js64({typ:"JWT",alg:"ES256"})+"."+claims;
   const signature=new Uint8Array(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},privateKey,enc.encode(unsigned)));
   const jwt=unsigned+"."+b64url(signature);
   const r=await fetch(row.endpoint,{method:"POST",headers:{Authorization:"vapid t="+jwt+", k="+keys.public_key,TTL:"3600",Urgency:"normal"},redirect:"error",signal:AbortSignal.timeout(8000)});
   state=r.ok?"sent":r.status===404||r.status===410?"gone":r.status===429||r.status>=500?"retry":"failed";if(r.ok)sent++;
  }catch{state="retry"}}
  try{await rpc("finish",{id:row.id,attempt:row.tries,state})}catch{/* lease will recover */}
 }
 return reply(200,{ok:true,sent});
});
