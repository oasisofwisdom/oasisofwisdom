// Server-only worker; no keys or personal data in repository or responses.
type Notice={id:string;title:string;body:string;tries:number;recipient:string};
const esc=(s:string)=>s.replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]??c));
const reply=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async (req:Request)=>{
 if(req.method!=="POST")return reply(405,{ok:false});
 const token=req.headers.get("x-oasis-worker");
 if(!token||!/^[a-f0-9-]{72}$/.test(token))return reply(403,{ok:false});
 const resend=Deno.env.get("OASIS_RESEND_API_KEY");
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!resend||!base||!key)return reply(503,{ok:false});
 async function rpc(name:string,payload:Record<string,unknown>){
  const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:key!,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(payload),signal:AbortSignal.timeout(10000)});
  if(!r.ok)throw Error("Worker request rejected");
  const text=await r.text();return text?JSON.parse(text):null;
 }
 let rows:Notice[];
 try{rows=await rpc("oasis_connect_claim",{worker:token});if(!Array.isArray(rows))throw Error("Invalid response");}catch{return reply(403,{ok:false})}
 let sent=0,failed=0;
 for(const n of rows){
  let success=false,retry=true;
  try{
   const approved=n.title==="Your My Oasis account is approved", leadership=n.title==="Private leadership update", link="https://www.oowbc.com.ng/member/"+(approved?"#profile":leadership?"#private-leadership":""), buttonLabel=approved?"Review My Profile":leadership?"Open Private Leadership Inbox":"Open My Oasis";
   const html='<div style="background:#f4f6f3;padding:24px;font-family:Arial,sans-serif;color:#20352b"><div style="max-width:560px;background:#fff;margin:auto;border:1px solid #dfe7de;border-radius:12px;overflow:hidden"><div style="background:#164332;color:#fff;text-align:center;padding:24px"><img src="https://www.oowbc.com.ng/assets/logo.png" width="78" alt="Oasis logo" style="background:white;border-radius:50%;padding:5px"><h2 style="margin:12px 0 0">MY OASIS</h2><p>Oasis of Wisdom Bible Church</p></div><div style="padding:26px"><h2 style="color:#164332">'+esc(n.title)+'</h2><p style="line-height:1.7;white-space:pre-line">'+esc(n.body)+'</p><p style="margin:26px 0"><a href="'+link+'" style="background:#164332;color:white;text-decoration:none;padding:12px 20px;border-radius:7px;display:inline-block">'+buttonLabel+'</a></p><p style="font-size:13px;color:#58675d">Manage optional notifications in My Oasis. For assistance, contact the church through its official website.</p></div></div></div>';
   const resp=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+resend,"Content-Type":"application/json","Idempotency-Key":"oasis-notice-"+n.id},body:JSON.stringify({from:"My Oasis <no-reply@notifications.oowbc.com.ng>",to:[n.recipient],subject:n.title,html,text:n.body+"\n\n"+link}),signal:AbortSignal.timeout(10000)});
   success=resp.ok;retry=resp.status===429||resp.status>=500;
  }catch{retry=true}
  try{await rpc("oasis_connect_delivery",{worker:token,notice:n.id,attempt:n.tries,success,retry});}catch{/* Lease + idempotency key prevent duplicate delivery on later retry. */}
  if(success)sent++;else failed++;
 }
 return reply(200,{ok:true,sent,failed});
});

