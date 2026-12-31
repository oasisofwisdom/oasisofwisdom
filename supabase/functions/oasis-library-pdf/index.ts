// Intentionally public service, but only approved library publications may be fetched.
// Public key authentication and published-only reservation; native clients do not send a browser Origin. SQL enforces global bandwidth limits.
const origins = new Set(["https://www.oowbc.com.ng","https://oowbc.com.ng"]);
const currentPublicKey = "sb_publishable_8B67Py1G9TZIyIXbKSbdtg_J64hHB1M"; // Same browser-safe publishable key as public site.
function values(name) {
 try { const v=JSON.parse(Deno.env.get(name)||"{}"); return Object.values(v).filter(x=>typeof x==="string"); } catch { return []; }
}
const publicKeys = new Set([currentPublicKey,Deno.env.get("SUPABASE_ANON_KEY"),...values("SUPABASE_PUBLISHABLE_KEYS")].filter(Boolean));
const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||values("SUPABASE_SECRET_KEYS")[0];
const project = Deno.env.get("SUPABASE_URL");
function cors(origin) { return {...(origins.has(origin)?{"Access-Control-Allow-Origin":origin}:{}),"Vary":"Origin","Access-Control-Allow-Methods":"GET, OPTIONS","Access-Control-Allow-Headers":"apikey, authorization, content-type","Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}; }
function error(origin,status,reason) { return new Response(JSON.stringify({reason}),{status,headers:{...cors(origin),"Content-Type":"application/json"}}); }
function allowed(u) { return u.protocol==="https:"&&!u.port&&!u.username&&!u.password&&(u.hostname==="drive.google.com"||u.hostname==="drive.usercontent.google.com"||u.hostname.endsWith(".googleusercontent.com")); }
Deno.serve(async req=>{
 const origin=req.headers.get("Origin")||"";
 if(origin&&!origins.has(origin))return new Response("Forbidden",{status:403});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors(origin)});
 if(req.method!=="GET")return error(origin,405,"method");
 if(!publicKeys.has(req.headers.get("apikey")))return error(origin,401,"key");
 const id=new URL(req.url).searchParams.get("id")||"";
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))return error(origin,400,"id");
 if(!secret||!project)return error(origin,503,"unavailable");
 try {
  const headers={apikey:secret,"Content-Type":"application/json",...(secret.startsWith("eyJ")?{Authorization:"Bearer "+secret}:{})};
  const reserve=await fetch(project+"/rest/v1/rpc/oasis_library_pdf_reserve",{method:"POST",headers,body:JSON.stringify({p_id:id}),signal:AbortSignal.timeout(7000)});
  if(!reserve.ok)return error(origin,503,"unavailable");
  const info=await reserve.json();
  if(!info.ok)return error(origin,info.reason==="unavailable"?404:info.reason==="quota"?429:413,info.reason);
  if(!/^[A-Za-z0-9_-]{10,150}$/.test(info.drive_id)||!Number.isSafeInteger(info.limit)||info.limit<1||info.limit>20971520)return error(origin,503,"unavailable");
  let url=new URL("https://drive.google.com/uc"); url.searchParams.set("export","download");url.searchParams.set("id",info.drive_id);
  if(info.resource_key&&/^[A-Za-z0-9_-]{1,160}$/.test(info.resource_key))url.searchParams.set("resourcekey",info.resource_key);
  const deadline=AbortSignal.timeout(16000);let response;
  // The church has its own published, exact copy of this particular book. Use it only after the same publication/size reservation above.
  if(id==="ce3a03cd-bee2-4957-81c9-808e2550da29"&&info.drive_id==="1AevoFh28GBa5VRWdwWfPw1YVa9g4h4ij"){
   try { const local=await fetch("https://www.oowbc.com.ng/assets/publications/510-prophetic-prayer-points.pdf",{redirect:"error",signal:AbortSignal.timeout(9000),headers:{Accept:"application/pdf"}});if(local.ok&&local.body&&/application\/pdf|application\/octet-stream/i.test(local.headers.get("content-type")||""))response=local;else await local.body?.cancel(); } catch { /* Fall back to the approved Drive source. */ }
  }
  for(let i=0;!response&&i<5;i++){
   if(!allowed(url))return error(origin,502,"source");
   response=await fetch(url,{redirect:"manual",signal:deadline,headers:{Accept:"application/pdf, application/octet-stream"}});
   if([301,302,303,307,308].includes(response.status)){
    const loc=response.headers.get("location");await response.body?.cancel();if(!loc)return error(origin,502,"source");url=new URL(loc,url);response=null;continue;
   }break;
  }
  if(!response?.ok||!response.body)return error(origin,502,"source");
  const type=response.headers.get("content-type")||"";
  if(/text\/html|application\/json/i.test(type)||Number(response.headers.get("content-length"))>info.limit){await response.body.cancel();return error(origin,413,"source");}
  const reader=response.body.getReader();let total=0;const chunks=[];
  while(true){const {done,value}=await reader.read();if(done)break;total+=value.length;if(total>info.limit){await reader.cancel();return error(origin,413,"size");}chunks.push(value);}
  const bytes=new Uint8Array(total);let position=0;for(const chunk of chunks){bytes.set(chunk,position);position+=chunk.length;}
  if(!new TextDecoder().decode(bytes.subarray(0,1024)).includes("%PDF-"))return error(origin,502,"format");
  return new Response(bytes,{headers:{...cors(origin),"Content-Type":"application/pdf","Content-Disposition":"inline"}});
 }catch{ return error(origin,502,"source"); }
});