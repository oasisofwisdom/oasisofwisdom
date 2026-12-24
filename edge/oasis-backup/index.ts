// Owner-supplied public key encrypts every weekly snapshot; no private recovery key leaves the owner's browser.
const enc=new TextEncoder();
function b64(b:Uint8Array){let s="";for(let i=0;i<b.length;i+=8192)s+=String.fromCharCode(...b.subarray(i,i+8192));return btoa(s)}
const bytes=(s:string)=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
const response=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return response(405,{ok:false});
 const worker=req.headers.get("x-oasis-worker");if(!worker||!/^[a-f0-9-]{72}$/.test(worker))return response(403,{ok:false});
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return response(503,{ok:false});
 async function rpc(action:string,payload:Record<string,unknown>={}){
  const res=await fetch(base+"/rest/v1/rpc/oasis_backup_worker",{method:"POST",headers:{apikey:key!,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({worker,action,payload}),signal:AbortSignal.timeout(15000)});
  if(!res.ok)throw Error("Backup worker denied");return await res.json();
 }
 let job;
 try{job=await rpc("claim")}catch{return response(403,{ok:false})}
 if(!job)return response(200,{ok:true,ready:false});
 try{
  const pub=await crypto.subtle.importKey("spki",bytes(job.public_spki),{name:"RSA-OAEP",hash:"SHA-256"},false,["encrypt"]);
  if((pub.algorithm as RsaHashedKeyAlgorithm).modulusLength<3072)throw Error("Invalid public key");
  const aes=await crypto.subtle.generateKey({name:"AES-GCM",length:256},true,["encrypt"]);
  const raw=await crypto.subtle.exportKey("raw",aes),iv=crypto.getRandomValues(new Uint8Array(12)),aad=enc.encode("Oasis automatic backup v1:"+job.id+":"+job.key_id);
  const plaintext=enc.encode(JSON.stringify(job.data));if(plaintext.length>14000000)throw Error("Backup too large");
  const wrapped=new Uint8Array(await crypto.subtle.encrypt({name:"RSA-OAEP"},pub,raw));
  const cipher=new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv,additionalData:aad},aes,plaintext));
  const envelope=JSON.stringify({format:"oasis-automatic-backup-v1",algorithm:"RSA-OAEP-3072-SHA256+Aes256GCM",id:job.id,key_id:job.key_id,encrypted_key:b64(wrapped),iv:b64(iv),data:b64(cipher)});
  await rpc("commit",{id:job.id,envelope});return response(200,{ok:true,ready:true});
 }catch{try{await rpc("fail",{id:job.id})}catch{}return response(500,{ok:false})}
});
