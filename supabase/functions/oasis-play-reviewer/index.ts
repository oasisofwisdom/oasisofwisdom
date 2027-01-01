import {createClient} from "npm:@supabase/supabase-js@2";
const addr="play-review@oowbc.com.ng";
const allowed=new Set(["https://www.oowbc.com.ng","https://oowbc.com.ng"]);
Deno.serve(async req=>{
 const origin=req.headers.get("Origin")||"";
 const headers={"Content-Type":"application/json","Cache-Control":"no-store","Access-Control-Allow-Origin":allowed.has(origin)?origin:"https://www.oowbc.com.ng","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Vary":"Origin"};
 const respond=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST"||!allowed.has(origin))return respond({error:"Forbidden"},403);
 const auth=req.headers.get("Authorization")||"";
 if(!auth.startsWith("Bearer "))return respond({error:"Sign in with Full Access."},401);
 const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
 const caller=createClient(url,anon,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
 const {data:user,error:who}=await caller.auth.getUser(auth.slice(7));
 if(who||!user.user)return respond({error:"Verify your sign-in."},401);
 const {data:ok,error:check}=await caller.rpc("oasis_play_reviewer_authorize",{p_email:addr});
 if(check||!ok)return respond({error:"Full Access with authenticator required, or the dedicated address is already in use. No account has been overwritten."},403);
 const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const bytes=crypto.getRandomValues(new Uint8Array(24));
 const password="Aa7!"+Array.from(bytes,b=>b.toString(16).padStart(2,"0")).join("");
 const {data:created,error}=await admin.auth.admin.createUser({email:addr,password,email_confirm:true,app_metadata:{oasis_play_review:true},user_metadata:{oasis_signup_name:"Google Play Review"}});
 if(error||!created.user)return respond({error:"Could not create a new isolated review account. No existing account was changed."},409);
 const {data:profile,error:profileError}=await admin.rpc("oasis_play_reviewer_profile",{p_user:created.user.id});
 if(profileError||!profile){
  // Only the newly created synthetic identity may be removed on failed provisioning.
  const {error:cleanup}=await admin.auth.admin.deleteUser(created.user.id);
  return respond({error:cleanup?"Review account setup failed; contact the Supabase administrator to inspect the incomplete synthetic account.":"Review account setup failed and was rolled back."},500);
 }
 return respond({ok:true,email:addr,password,role:"guest"});
});