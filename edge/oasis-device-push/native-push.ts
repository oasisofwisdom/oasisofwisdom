// Android FCM HTTP v1. Credentials remain in Supabase Edge Function Secrets.
const encoder=new TextEncoder();
const base64url=(b:Uint8Array)=>btoa(String.fromCharCode(...b)).replace(/=/g,'').replace(/\+/g,'-').replace(/\//g,'_');
const encode=(x:unknown)=>base64url(encoder.encode(JSON.stringify(x)));
export async function deliverNativePush(base:string,key:string,worker:string){
 const raw=Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
 if(!raw)return 0;
 let service;try{service=JSON.parse(raw)}catch{return 0}
 if(service.project_id!=='my-oasis-1d228'||typeof service.client_email!=='string'||typeof service.private_key!=='string')return 0;
 const rpc=async(action:string,payload:Record<string,unknown>={})=>{const r=await fetch(base+'/rest/v1/rpc/oasis_native_push_worker',{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify({worker,action,payload}),signal:AbortSignal.timeout(8000)});if(!r.ok)throw Error('Native worker unavailable');return r.json()};
 const pem=service.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s+/g,'');
 const pk=await crypto.subtle.importKey('pkcs8',Uint8Array.from(atob(pem),c=>c.charCodeAt(0)),{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['sign']);
 const now=Math.floor(Date.now()/1000);
 const unsigned=encode({alg:'RS256',typ:'JWT'})+'.'+encode({iss:service.client_email,scope:'https://www.googleapis.com/auth/firebase.messaging',aud:'https://oauth2.googleapis.com/token',iat:now,exp:now+3600});
 const jwt=unsigned+'.'+base64url(new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5',pk,encoder.encode(unsigned))));
 const auth=await fetch('https://oauth2.googleapis.com/token',{method:'POST',body:new URLSearchParams({grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion:jwt}),signal:AbortSignal.timeout(8000)});
 if(!auth.ok)return 0;const token=(await auth.json()).access_token;if(typeof token!=='string')return 0;
 const rows=await rpc('claim');let sent=0;let authorizationFailure=false;
 // Send small batches concurrently without delaying website push or exposing tokens to logs.
 for(let offset=0;offset<rows.length;offset+=8){await Promise.all(rows.slice(offset,offset+8).map(async(row:any)=>{
  let state='retry';
  try{
   const ttl=row.live?Math.max(0,Math.min(90,Math.floor((Date.parse(row.due_at)+300000-Date.now())/1000))):3600;
   if(ttl<=0)state='failed';
   else{
    const d=new Date(row.due_at);const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d);const day=['year','month','day'].map(k=>parts.find(p=>p.type===k)?.value).join('-');
    const r=await fetch('https://fcm.googleapis.com/v1/projects/my-oasis-1d228/messages:send',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({message:{token:row.token,notification:{title:row.title,body:row.body},data:{oasisInbox:'true',noticeId:row.notice_id,kind:row.kind,day,prayerSlug:row.kind==="prophetic-prayer"&&/^facebook-[0-9]{5,30}$/.test(row.prayer_slug||"")?row.prayer_slug:""},android:{priority:'HIGH',ttl:ttl+'s',notification:{channel_id:'church-alerts',tag:row.notice_id}}}}),signal:AbortSignal.timeout(8000)});
    if(r.ok){state='sent';sent++}else{const e=await r.json().catch(()=>({}));const code=e?.error?.details?.find((x:any)=>x.errorCode)?.errorCode;state=code==='UNREGISTERED'?'gone':r.status===429||r.status>=500||r.status===401||r.status===403?'retry':'failed';if(r.status===401||r.status===403)authorizationFailure=true}
   }
  }catch{/* retry */}try{await rpc('finish',{id:row.id,attempt:row.tries,state})}catch{}
 }))}if(!authorizationFailure)await rpc('ready');return sent;
}

