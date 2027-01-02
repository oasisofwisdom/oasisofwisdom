(function(){
'use strict';const C=window.OASIS_CONFIG||{},sessionKey=typeof location!=='undefined'&&/^\/(?:member\/|account-deletion\/|bbc(?:-quiz)?(?:\/|\.html$))/.test(location.pathname||'')?'oasis-member-session':'oasis-admin-session';
const configured=typeof C.supabaseUrl==='string'&&/^https:\/\/[a-z0-9-]+\.supabase\.co\/?$/i.test(C.supabaseUrl)&&!!C.supabaseAnonKey;
let session=null,refreshInFlight=null;try{session=JSON.parse(sessionStorage.getItem(sessionKey)||'null')}catch{}
const base=(C.supabaseUrl||'').replace(/\/$/,'');
function saveSession(s){if(s?.access_token&&!s.expires_at&&s.expires_in)s.expires_at=Math.floor(Date.now()/1000)+s.expires_in;session=s;try{if(s)sessionStorage.setItem(sessionKey,JSON.stringify(s));else sessionStorage.removeItem(sessionKey)}catch{}}
async function request(path,{method='GET',body,auth=false,headers={},transientToken='',timeout=12000}={}){
 if(!configured)throw Error('The church database is not connected yet.');
 if(auth&&!session)throw Error('Please sign in.');
 if(auth&&session.expires_at&&Date.now()/1000>session.expires_at-60&&session.refresh_token){
  if(!refreshInFlight)refreshInFlight=request('/auth/v1/token?grant_type=refresh_token',{method:'POST',body:{refresh_token:session.refresh_token}}).then(saveSession).catch(e=>{saveSession(null);throw e}).finally(()=>{refreshInFlight=null});await refreshInFlight;
 }
 const h={apikey:C.supabaseAnonKey,'Content-Type':'application/json',...headers};if(transientToken)h.Authorization='Bearer '+transientToken;else if(auth)h.Authorization='Bearer '+session.access_token;
 // Legacy anon keys are JWTs; modern publishable keys use apikey only.
 else if(C.supabaseAnonKey.startsWith('eyJ'))h.Authorization='Bearer '+C.supabaseAnonKey;
 const r=await fetch(base+path,{method,headers:h,body:body===undefined?undefined:JSON.stringify(body),cache:'no-store',signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(timeout):undefined});
 const s=await r.text();let result;try{result=s?JSON.parse(s):null}catch{result=s}
 if(!r.ok){if(r.status===401&&auth)saveSession(null);const error=Error(result?.message||result?.msg||result?.error_description||result?.error||'Request failed ('+r.status+').');error.code=result?.error_code||result?.code||'';error.status=r.status;throw error}return result;
}
const rest=(table,q='',opt={})=>request('/rest/v1/'+table+(q?'?'+q:''),opt);
const rpc=(name,body={},auth=false)=>{
 if(name==='oasis_personal_journal'&&auth&&sessionKey==='oasis-member-session'&&window.OasisJournal&&session?.user?.id){const uid=session.user.id;return window.OasisJournal.access({uid,online:navigator.onLine,action:body.action,payload:body.payload||{},remote:async(action,payload)=>{if(session?.user?.id!==uid)throw Error('Account changed.');const token=session.access_token;return request('/rest/v1/rpc/'+name,{method:'POST',body:{action,payload},transientToken:token})}})}
 return request('/rest/v1/rpc/'+name,{method:'POST',body,auth});
};
window.addEventListener?.('online',()=>{if(sessionKey==='oasis-member-session'&&session?.user?.id&&window.OasisJournal)void rpc('oasis_personal_journal',{action:'list',payload:{}},true).catch(()=>{})});
const match=(key,val)=>key+'=eq.'+encodeURIComponent(val);
function contentRow(x){const {kind,slug,title,description='',published=true,...payload}=x;return {kind,slug,title,description,published,payload}}
function flatten(x){return {...x.payload,kind:x.kind,slug:x.slug,title:x.title,description:x.description,published:x.published}}
async function loadContent(){if(!configured)return {items:window.OASIS_SEED,offline:true};try{const r=[];for(let offset=0;;offset+=500){const page=await rest('content','select=*&published=eq.true&order=kind.asc,slug.asc&limit=500&offset='+offset);r.push(...page);if(page.length<500)break}if(!r.length)throw Error('No published content');return {items:r.map(flatten),offline:false}}catch(e){return {items:window.OASIS_SEED,offline:true,error:e.message}}}
async function getForm(slug){if(!configured)return {...(window.OASIS_FORMS.find(x=>x.slug===slug)||{}),preview:true};const rows=await rest('forms','select=slug,title,description,category,fields,version,active&active=eq.true&'+match('slug',slug));return rows[0]||null}
async function signIn(email,password){const r=await request('/auth/v1/token?grant_type=password',{method:'POST',body:{email,password}});saveSession(r);return r.user}
const memberRedirect=()=>(C.siteUrl||location.origin).replace(/\/$/,'')+'/member/';
async function signUp(email,password,profile={}){const redirect=memberRedirect();const data={oasis_signup_name:String(profile.display_name||'').trim(),oasis_signup_phone:String(profile.phone||'').trim(),oasis_signup_departments:String(profile.department_choices||'').slice(0,500),oasis_registration_receipt:String(profile.registration_receipt||'').slice(0,36)};const r=await request('/auth/v1/signup?redirect_to='+encodeURIComponent(redirect),{method:'POST',body:{email,password,data}});if(r?.access_token)saveSession(r);return {signedIn:!!r?.access_token}}
// Auth provider creates and verifies the tokens; these confirmation-only responses are never persisted.
async function resendSignup(email){return request('/auth/v1/resend?redirect_to='+encodeURIComponent(memberRedirect()),{method:'POST',body:{type:'signup',email:String(email).trim()}})}
async function completeEmailVerification(body){const r=await request('/auth/v1/verify',{method:'POST',body});if(!r?.access_token||!r?.user?.email_confirmed_at)throw Error('Email verification could not be confirmed. Please request a fresh email.');return {email:r.user.email||''}}
async function verifySignupCode(email,token){const code=String(token||'').trim();if(!/^(?:\d{6}|\d{8})$/.test(code))throw Error('Enter the 6- or 8-digit verification code from your email.');return completeEmailVerification({email:String(email).trim(),token:code,type:'email'})}
async function verifySignupHash(token_hash){if(!/^[A-Za-z0-9_-]{20,200}$/.test(String(token_hash)))throw Error('This confirmation link is invalid. Request a new email.');return completeEmailVerification({token_hash:String(token_hash),type:'email'})}
async function checkSignupLink(token){if(typeof token!=='string'||token.length>10000)throw Error('Invalid verification link');const user=await request('/auth/v1/user',{transientToken:token});if(!user?.email_confirmed_at)throw Error('Email verification could not be confirmed.');return {email:user.email||''}}
const authUser=()=>request('/auth/v1/user',{auth:true});
function assurance(){try{return JSON.parse(atob(session.access_token.split('.')[1].replace(/-/g,'+').replace(/_/g,'/'))).aal||'aal1'}catch{return 'aal1'}}
async function verifiedFactors(){const user=await authUser();return (user?.factors||[]).filter(f=>f.status==='verified')}
async function needsMfa(){return assurance()!=='aal2'&&(await verifiedFactors()).length>0}
async function enrollMfa(name='Oasis authenticator'){return request('/auth/v1/factors',{method:'POST',auth:true,body:{factor_type:'totp',friendly_name:String(name).slice(0,60)}})}
const recoveryContext=()=>rpc('oasis_mfa_recovery_context',{},true);
async function recoveryAction(body){const r=await request('/functions/v1/oasis-auth-recovery',{method:'POST',auth:true,body,timeout:60000});if(!r?.ok)throw Error(r?.message||'Recovery is unavailable.');return r}
async function removeAuthenticator(id){if(!/^[a-f0-9-]{36}$/i.test(id))throw Error('Invalid device.');const factors=await verifiedFactors();if(factors.length<2||!factors.some(f=>f.id===id)||assurance()!=='aal2')throw Error('Keep at least one verified authenticator and verify your current device first.');return request('/auth/v1/factors/'+id,{method:'DELETE',auth:true})}
async function verifyMfa(id,code){if(!/^[0-9a-f-]{36}$/i.test(id)||!/^\d{6}$/.test(code))throw Error('Enter the six-digit authenticator code.');const c=await request('/auth/v1/factors/'+id+'/challenge',{method:'POST',auth:true,body:{}});const result=await request('/auth/v1/factors/'+id+'/verify',{method:'POST',auth:true,body:{challenge_id:c.id,code}});if(!result?.access_token)throw Error('Verification did not return a session');saveSession(result)}
async function login(email,password){await signIn(email,password);if(await needsMfa())return 'mfa_required';const c=await recoveryContext();if(c.needs_enrollment||(c.protected&&!c.factors))return 'mfa_setup_required';return role()}
async function role(){if(!session)return null;const r=await rpc('my_role',{},true);if(!r){saveSession(null);return null}return r}
async function logout(){try{if(session)await request('/auth/v1/logout?scope=local',{method:'POST',auth:true})}finally{saveSession(null)}}
async function uploadFile(file,pdf=false){if(!configured||!session)throw Error('Please sign in.');const bucket=pdf?'resources':'gallery';if(pdf?(file.type!=='application/pdf'||file.size>6*1024*1024):(!['image/jpeg','image/png','image/webp','image/gif'].includes(file.type)||file.size>3*1024*1024))throw Error(pdf?'Only public PDF documents under 6 MB are accepted.':'Only JPG, PNG, GIF or WebP images under 3 MB are accepted.');const ext=file.type.split('/')[1].replace('jpeg','jpg'),path=crypto.randomUUID()+'.'+ext,r=await fetch(base+'/storage/v1/object/'+bucket+'/'+path,{method:'POST',headers:{apikey:C.supabaseAnonKey,Authorization:'Bearer '+session.access_token,'Content-Type':file.type,'x-upsert':'false'},body:file});if(!r.ok)throw Error('Image upload failed. Check storage policies and file size.');return base+'/storage/v1/object/public/'+bucket+'/'+path}
async function leadershipFile(id,file){
 if(!/^[a-f0-9-]{36}$/i.test(id))throw Error('Invalid document reference.');
 const state=await rpc('oasis_leadership_resources',{p_action:'availability'},true);
 if(!state.secure)throw Error('Verify your authenticator before accessing private files.');
 const path=base+'/storage/v1/object/'+(file?'':'authenticated/')+'leadership-documents/'+encodeURIComponent(id);
 const headers={apikey:C.supabaseAnonKey,Authorization:'Bearer '+session.access_token};
 if(file){headers['Content-Type']=file.type;headers['x-upsert']='false'}
 const r=await fetch(path,{method:file?'POST':'GET',headers,body:file||undefined,cache:'no-store',signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(45000):undefined});
 if(!r.ok)throw Error(file?'Private upload failed. Check the file and try again.':'Document access is unavailable or has been revoked.');
 return file?true:r.blob();
}
async function graphicsPhoto(id,file,remove=false){
 if(!/^[a-f0-9-]{36}$/i.test(id)||!session)throw Error('Verified sign-in required.');
 await authUser(); // refresh and verify the session before private storage access
 const path=id+'/portrait.jpg',root=base+'/storage/v1/object/',headers={apikey:C.supabaseAnonKey,Authorization:'Bearer '+session.access_token};
 if(file){headers['Content-Type']='image/jpeg';headers['x-upsert']='true'}
 if(remove)headers['Content-Type']='application/json';
 const r=await fetch(remove?root+'member-portraits':root+(file?'':'authenticated/')+'member-portraits/'+path,{method:remove?'DELETE':file?'POST':'GET',headers,body:remove?JSON.stringify({prefixes:[path]}):file||undefined,cache:'no-store',signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(30000):undefined});
 if(!r.ok)throw Error(file?'Unable to save your profile picture.':remove?'Unable to remove your profile picture.':'No accessible profile picture.');
 return file||remove?true:r.blob();
}
window.OasisAPI={createPlayReviewer:()=>request('/functions/v1/oasis-play-reviewer',{method:'POST',body:{},auth:true,timeout:30000}),smsEdge:body=>request('/functions/v1/oasis-sms',{method:'POST',body,auth:true,timeout:30000}),graphicsPhoto,leadershipFile,configured,assurance,recoveryContext,recoveryAction,removeAuthenticator,rest,rpc,match,contentRow,flatten,loadContent,getForm,login,signIn,signUp,resendSignup,verifySignupCode,verifySignupHash,checkSignupLink,authUser,verifiedFactors,needsMfa,enrollMfa,verifyMfa,role,logout,uploadFile,hasSession:()=>!!session,submit:(form,body,trap)=>rpc('submit_form',{p_slug:form.slug,p_version:form.version,p_data:body,p_honeypot:trap||'',p_consent:true})};
})();


