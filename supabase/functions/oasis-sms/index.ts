// BulkSMSNigeria stays server-to-server. Browser traffic is authenticated by the
// staff-scoped SQL RPC; cron uses an independently generated internal worker token.
const ORIGINS = new Set(["https://www.oowbc.com.ng","https://oowbc.com.ng"]);
const BASE = "https://www.bulksmsnigeria.com";
const PROJECT = Deno.env.get("SUPABASE_URL");
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const PUBLIC = Deno.env.get("SUPABASE_ANON_KEY");
const MODERN = Deno.env.get("BULKSMSNIGERIA_API_TOKEN");
const LEGACY = Deno.env.get("BULKSMSNIGERIA_LEGACY_TOKEN") || MODERN;
type Obj = Record<string,any>;
const json = (status:number,body:Obj,origin="") => new Response(JSON.stringify(body),{status,headers:{
 "Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff",
 ...(ORIGINS.has(origin)?{"Access-Control-Allow-Origin":origin,"Vary":"Origin","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"authorization, apikey, content-type"}:{})
}});
function numeric(x:unknown):number|null {
 if((typeof x!=="number"&&typeof x!=="string")||String(x).trim()==="")return null;
 const n=Number(x);return Number.isFinite(n)&&n>=0&&n<=1e12?n:null;
}
function balanceValue(o:Obj):number|null{
 if(!o||typeof o!=="object"||o.status==="error"||o.success===false||o.data?.status==="error")return null;
 const field=o.balance;
 return numeric(field?.total_balance??o.data?.balance?.total_balance??o.data?.total_balance??o.total_balance??o.data?.balance??field??o.data?.available_balance??o.available_balance);
}
const safeCode=(x:unknown,fallback:string)=>typeof x==="string"&&/^[a-zA-Z0-9_-]{1,70}$/.test(x)?x:fallback;
async function rpc(name:string,payload:Obj,bearer?:string){
 if(!PROJECT||!SERVICE)throw Error("Database unavailable");
 const apikey=bearer?(PUBLIC||SERVICE):SERVICE;
 const token=bearer||SERVICE;
 const r=await fetch(PROJECT+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(payload),signal:AbortSignal.timeout(8000)});
 if(!r.ok)throw Error("Staff or worker authorization failed");
 return await r.json();
}
async function provider(path:string,token:string|undefined,method="GET",payload?:Obj){
 if(!token)return {http:0,body:null as Obj|null};
 try{
  const r=await fetch(BASE+path,{method,redirect:"error",headers:{Authorization:"Bearer "+token,Accept:"application/json","Content-Type":"application/json"},body:payload?JSON.stringify(payload):undefined,signal:AbortSignal.timeout(9000)});
  const type=r.headers.get("content-type")||"";
  if(!type.includes("json"))return {http:r.status,body:null};
  let body:Obj|null=null;try{body=await r.json()}catch{};
  return {http:r.status,body};
 }catch{return {http:0,body:null}}
}
const good=(http:number)=>http>=200&&http<300;
async function probe(){
 // User-confirmed v3 balance path; v2 is documented. Both GET requests are non-billable.
 const [v3,v2,ids]=await Promise.all([provider("/api/v3/sms/balance",MODERN),provider("/api/v2/balance",LEGACY),provider("/api/v2/sender-ids",LEGACY)]);
 const b3=good(v3.http)&&v3.body?balanceValue(v3.body):null;
 const b2=good(v2.http)&&v2.body?balanceValue(v2.body):null;
 const rawSenders=ids.body?.data?.sender_ids??ids.body?.sender_ids;
 const senders=good(ids.http)&&Array.isArray(rawSenders)?rawSenders.filter((x:Obj)=>x&&typeof x.sender_id==="string"&&/^[A-Za-z][A-Za-z0-9]{0,10}$/.test(x.sender_id)).map((x:Obj)=>({id:x.sender_id,status:safeCode(x.status,"unknown")})).slice(0,100):[];
 return {sender_http:ids.http,sender_count:numeric(ids.body?.data?.total),sender_list_recognized:Array.isArray(rawSenders),provider_senders:senders,status:b2!==null?"v2_ready":b3!==null?"v3_balance_only":"unavailable",balance:b2??b3,v3_http:v3.http,v2_http:v2.http,modern_configured:!!MODERN,legacy_configured:!!Deno.env.get("BULKSMSNIGERIA_LEGACY_TOKEN"),v3_shape:v3.body?Object.keys(v3.body).slice(0,20):[],v3_data_shape:v3.body?.data&&typeof v3.body.data==="object"?Object.keys(v3.body.data).slice(0,20):[]};
}
async function work(worker:string){
 const call=(action:string,payload:Obj={})=>rpc("oasis_sms_worker",{worker,action,payload});
 const job=await call("claim");if(!job)return {ok:true,ready:false};
 const finish=(state:string,info:Obj={})=>call("finish",{id:job.id,state,...info});
 // The claim RPC rechecks the current owner-authorized sender and staff roles.
 // The standard direct-refund route accepts a dynamic sender name; provider
 // registration is informational, not a prerequisite for this route. Never
 // bypass provider restrictions or switch to another route automatically.
 if(typeof job.sender_id!=="string"||!/^[A-Za-z][A-Za-z0-9]{0,10}$/.test(job.sender_id)){
  await finish("rejected",{code:"invalid_sender_id"});
  return {ok:true,ready:true,state:"rejected"};
 }
 const bal=await provider("/api/v2/balance",LEGACY);
 const b=good(bal.http)&&bal.body?balanceValue(bal.body):null;
 if(b===null||b<job.estimate){
  await finish("rejected",{code:b===null?"balance_check_failed":"insufficient_balance"});
  return {ok:true,ready:true,state:"rejected"};
 }
 if(!Array.isArray(job.recipients)||job.recipients.length!==job.count||job.recipients.some((n:unknown)=>typeof n!=="string"||!/^234[789]\d{9}$/.test(n))){
  await finish("rejected",{code:"invalid_recipients"});return {ok:true,ready:true,state:"rejected"};
 }
 // Exactly one POST for an explicitly confirmed job. Never retry timeouts or unknown outcomes.
 const sent=await provider("/api/v2/sms",LEGACY,"POST",{from:job.sender_id,to:job.recipients.join(","),body:job.body,gateway:"direct-refund",unicode:job.unicode});
 const o=sent.body,d=o?.data,code=safeCode(o?.code??o?.error?.code,"unverified_response");
 const cost=numeric(d?.cost);
 if(good(sent.http)&&o?.status==="success"&&typeof d?.message_id==="string"&&d.message_id.length>0&&d.message_id.length<=100&&cost!==null&&(d.currency===undefined||d.currency==="NGN")){
  await finish("accepted",{code,provider_id:d.message_id,cost,provider_pages:numeric(d.page_count),provider_recipients:numeric(d.recipients_count)});
  return {ok:true,ready:true,state:"accepted"};
 }
 // These documented deterministic rejections are not charged. All other ambiguous results
 // require an owner reconciliation rather than risk a double-send.
 if([400,401,403,409,422,429].includes(sent.http)&&o?.status==="error"&&["BSNG-2002","BSNG-2012","BSNG-2013"].includes(code)){
  await finish("rejected",{code});return {ok:true,ready:true,state:"rejected"};
 }
 await finish("uncertain",{code:safeCode(code,"unknown_delivery"),provider_id:typeof d?.message_id==="string"?d.message_id:undefined,cost});
 return {ok:true,ready:true,state:"uncertain"};
}
// Use the provider's aggregate counts, plus a bounded histogram of its delivery
// status codes. No recipient numbers, names, or arbitrary provider messages are stored.
function deliverySummary(data:Obj){
 const sm=data?.summary;
 if(!sm)return null;
 const counts={total:numeric(sm.total),delivered:numeric(sm.delivered),pending:numeric(sm.pending),failed:numeric(sm.failed)};
 if(Object.values(counts).some(n=>n===null||!Number.isInteger(n)))return null;
 const statusCounts:Record<string,number>=Object.create(null);
 if(Array.isArray(data.reports)){
  for(const item of data.reports.slice(0,1000)){
   const raw=typeof item?.delivery_status==="string"?item.delivery_status.trim().toLowerCase():"";
   const code=/^[a-z][a-z0-9 _-]{0,39}$/.test(raw)&&!/[0-9]{6,}/.test(raw)?raw:"unknown";
   const key=Object.hasOwn(statusCounts,code)||Object.keys(statusCounts).length<40?code:"other";
   statusCounts[key]=(statusCounts[key]||0)+1;
  }
 }
 return {...counts,status_counts:statusCounts};
}
async function refreshReport(job:Obj){
 const q=new URLSearchParams({message_id:job.provider_id,per_page:"1000"});
 const rep=await provider("/api/v2/delivery-reports?"+q,LEGACY);
 if(!good(rep.http)||rep.body?.status!=="success")return {ok:false,message:"Provider delivery report not yet available"};
 const data=rep.body.data;
 if(data?.message_id&&data.message_id!==job.provider_id)return {ok:false,message:"Provider report reference mismatch"};
 const summary=deliverySummary(data);
 if(!summary)return {ok:false,message:"Unknown provider report format"};
 await rpc("oasis_sms_provider_update",{p_action:"delivery",p_payload:{id:job.id,provider_id:job.provider_id,summary}});
 return {ok:true,summary};
}
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get("origin")||"";
 if(req.method==="OPTIONS")return ORIGINS.has(origin)?new Response(null,{status:204,headers:{"Access-Control-Allow-Origin":origin,"Vary":"Origin","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"authorization, apikey, content-type"}}):json(403,{ok:false});
 if(req.method!=="POST")return json(405,{ok:false},origin);
 if(!PROJECT||!SERVICE)return json(503,{ok:false,message:"SMS backend unavailable"},origin);
 try {
  const body=await req.json();if(!body||typeof body.action!=="string")return json(400,{ok:false},origin);
  const worker=req.headers.get("x-oasis-sms-worker");
  if(worker){
   if(!/^[a-f0-9-]{72}$/.test(worker))return json(403,{ok:false});
   await rpc("oasis_sms_worker",{worker,action:"auth",payload:{}});
   if(body.action==="probe"){
    const p=await probe();await rpc("oasis_sms_worker",{worker,action:"connection",payload:{status:p.status,balance:p.balance}});return json(200,{ok:true,...p});
   }
   if(body.action==="sandbox_check"){
    // Simulated endpoint only, provider documentation explicitly guarantees no actual SMS or charges.
    const sent=await provider("/api/sandbox/v2/sms",LEGACY,"POST",{from:"OasisTest",to:"2347012345678",body:"Oasis integration sandbox test",gateway:"direct-refund",unicode:false});
    const data=sent.body?.data;
    return json(200,{ok:true,sandbox_http:sent.http,sandbox_status:safeCode(sent.body?.status,"unknown"),sandbox_code:safeCode(sent.body?.code,"unknown"),message_ref_present:typeof data?.message_id==="string",cost:numeric(data?.cost),pages:numeric(data?.page_count)});
   }
   if(body.action==="work")return json(200,await work(worker));
   if(body.action==="refresh_report"){
    // Internal maintenance only. Both identifiers come from an existing accepted SMS batch.
    const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    if(typeof body.id!=="string"||!uuid.test(body.id)||typeof body.provider_id!=="string"||!uuid.test(body.provider_id))return json(400,{ok:false});
    const result=await refreshReport({id:body.id,provider_id:body.provider_id});
    return json(result.ok?200:502,result);
   }
   return json(400,{ok:false});
  }
  if(!ORIGINS.has(origin))return json(403,{ok:false},origin);
  const auth=req.headers.get("authorization")||"";
  if(!/^Bearer [A-Za-z0-9._-]{40,4096}$/.test(auth))return json(401,{ok:false,message:"Sign in again"},origin);
  const jwt=auth.slice(7);
  // PostgREST verifies the user JWT; the SQL function independently checks current
  // staff role, verified sign-in, MFA, and owner/actor ownership of a report.
  const config=await rpc("oasis_sms_admin",{action:"config",payload:{}},jwt);
  if(body.action==="probe"){
   if(!config.owner)return json(403,{ok:false,message:"Owner access required"},origin);
   const p=await probe();await rpc("oasis_sms_provider_update",{p_action:"connection",p_payload:{status:p.status,balance:p.balance}});return json(200,{ok:true,...p},origin);
  }
  if(body.action==="report"){
   const job=await rpc("oasis_sms_admin",{action:"report_job",payload:{id:body.id}},jwt);
   if(!job.provider_id||typeof job.provider_id!=="string"||job.provider_id.length>100)return json(409,{ok:false,message:"No provider reference available"},origin);
   const result=await refreshReport(job);
   return json(result.ok?200:502,result,origin);
  }
  return json(400,{ok:false,message:"Unknown SMS action"},origin);
 } catch {return json(403,{ok:false,message:"SMS request failed or access denied"},origin)}
});
