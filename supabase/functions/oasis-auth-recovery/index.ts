// Authenticator recovery. All caller identity/assurance comes from a JWT-validated DB RPC.
const base=Deno.env.get("SUPABASE_URL")||"", service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"", anon=Deno.env.get("SUPABASE_ANON_KEY")||"", resend=Deno.env.get("OASIS_RESEND_API_KEY")||"";
const sites=new Set(["https://www.oowbc.com.ng","https://oowbc.com.ng"]);
const uuid=(s:unknown)=>typeof s==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(s);
const randomHex=(n:number)=>Array.from(crypto.getRandomValues(new Uint8Array(n)),b=>b.toString(16).padStart(2,"0")).join("").toUpperCase();
const clean=(s:unknown)=>typeof s==="string"?s.replace(/[\s-]/g,"").toUpperCase():"";
async function hash(s:string){const b=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s));return Array.from(new Uint8Array(b),v=>v.toString(16).padStart(2,"0")).join("");}
async function rpc(name:string,body:Record<string,unknown>,token:string,key:string){
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:key,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(9000)});
 if(!r.ok)throw new Error("Request unavailable");return await r.json();
}
async function send(email:string,subject:string,body:string,key:string){
 if(!resend)throw new Error("Email delivery is not configured");
 const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+resend,"Content-Type":"application/json","Idempotency-Key":key},body:JSON.stringify({from:"My Oasis <no-reply@notifications.oowbc.com.ng>",to:[email],subject,text:body}),signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw new Error("Email could not be sent");
}
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get("origin")||"";
 const headers={"Content-Type":"application/json","Cache-Control":"no-store","Vary":"Origin","Access-Control-Allow-Origin":sites.has(origin)?origin:"https://www.oowbc.com.ng","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info"};
 const reply=(status:number,data:unknown)=>new Response(JSON.stringify(data),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST"||(origin&&!sites.has(origin)))return reply(403,{ok:false,message:"Request denied."});
 const token=(req.headers.get("authorization")||"").replace(/^Bearer /i,"");
 if(!token||token.length>10000||!base||!service||!anon)return reply(401,{ok:false,message:"Sign in first."});
 let ctx;
 try{ctx=await rpc("oasis_mfa_recovery_context",{},token,anon);}catch{return reply(401,{ok:false,message:"Sign in with your verified account."});}
 if(!uuid(ctx.uid)||!uuid(ctx.session))return reply(401,{ok:false,message:"Sign in first."});
 const call=(action:string,data:Record<string,unknown>={})=>rpc("oasis_mfa_recovery_service",{p_action:action,p_data:{...data,uid:ctx.uid,session:ctx.session}},service,service);
 try{
  const raw=await req.text();if(raw.length>4000)return reply(400,{ok:false,message:"Invalid request."});
  const body=JSON.parse(raw),a=body.action;
  if(a==="generate"){
   if(!ctx.fresh_mfa)return reply(200,{ok:false,message:"Verify your authenticator again first."});
   const codes=Array.from({length:8},()=>randomHex(16)),result=await call("generate",{hashes:await Promise.all(codes.map(hash))});
   return reply(200,result.ok?{ok:true,codes:codes.map(c=>c.match(/.{4}/g)!.join("-"))}:result);
  }
  if(a==="start"){
   if(!ctx.fresh_password)return reply(200,{ok:false,message:"Sign out and sign in with your password again."});
   if(!["code","assisted"].includes(body.mode))return reply(400,{ok:false,message:"Choose a recovery method."});
   if(!resend)return reply(200,{ok:false,message:"Recovery email delivery is unavailable. Contact the authorised church administrator."});
   const otp=randomHex(6),result=await call("start",{mode:body.mode,hash:await hash(otp)});
   if(!result.ok)return reply(200,result);
   try{await send(result.email,"My Oasis authenticator recovery verification","Your one-time verification code is "+otp+". It expires in 15 minutes. Enter it only on www.oowbc.com.ng. Do not share it. If you did not request recovery, ignore this message and contact the church office.","mfa-challenge-"+result.id);}
   catch{return reply(200,{ok:false,message:"The recovery email could not be sent. Wait one minute, then retry or contact the church office."});}
   return reply(200,{ok:true,id:result.id});
  }
  if(a==="list"||a==="approve"||a==="deny"){
   if(!ctx.owner||!ctx.fresh_mfa)return reply(200,{ok:false,message:"An authorised owner must verify their current authenticator."});
   if(a==="list")return reply(200,await call("list"));
   if(!uuid(body.id))return reply(400,{ok:false,message:"Invalid request."});
  }
  if(a==="confirm"){
   if(!ctx.fresh_password)return reply(200,{ok:false,message:"Sign out and sign in with your password again."});
   if(!uuid(body.id))return reply(400,{ok:false,message:"Invalid request."});
  }
  if(!["confirm","approve","deny"].includes(a))return reply(400,{ok:false,message:"Invalid request."});
  let result= await call(a,a==="confirm"?{id:body.id,hash:await hash(clean(body.email_code)),code_hash:await hash(clean(body.recovery_code))}:{id:body.id,note:String(body.note||"").slice(0,500),identity_confirmed:body.identity_confirmed===true});
  if(!result.ok||result.status!=="resetting")return reply(200,result);
  if(!uuid(result.target)||!uuid(result.id)||!Array.isArray(result.factors)||!result.factors.every(uuid))throw new Error("Invalid reset reservation");
  // Only IDs supplied by the atomic DB reservation may be deleted; never accept an arbitrary target/factor from the client.
  let success=true;
  try{
   for(const f of result.factors){
    const r=await fetch(base+"/auth/v1/admin/users/"+result.target+"/factors/"+f,{method:"DELETE",headers:{apikey:service,Authorization:"Bearer "+service},signal:AbortSignal.timeout(7000)});
    if(!r.ok&&r.status!==404){success=false;break;}
   }
  }catch{success=false;}
  const done=await call("finish",{id:result.id,success});
  if(!done.ok)return reply(200,{ok:false,message:"The reset could not be confirmed. Your account remains protected. Contact the authorised Supabase administrator; do not share your codes."});
  if(a==="confirm"){
   // Revoke old refresh sessions when the provider accepts this authenticated sign-out.
   try{await fetch(base+"/auth/v1/logout?scope=global",{method:"POST",headers:{apikey:anon,Authorization:"Bearer "+token},signal:AbortSignal.timeout(3000)});}catch{}
  }
  return reply(200,{ok:true,status:"completed"});
 }catch{return reply(200,{ok:false,message:"Recovery could not be completed safely. Please retry or contact the church office."});}
});
