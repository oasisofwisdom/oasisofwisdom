(function(){
'use strict';const C=window.OASIS_CONFIG||{},sessionKey='oasis-admin-session';
const configured=typeof C.supabaseUrl==='string'&&/^https:\/\/[a-z0-9-]+\.supabase\.co\/?$/i.test(C.supabaseUrl)&&!!C.supabaseAnonKey;
let session=null;try{session=JSON.parse(sessionStorage.getItem(sessionKey)||'null')}catch{}
const base=(C.supabaseUrl||'').replace(/\/$/,'');
function saveSession(s){session=s;try{if(s)sessionStorage.setItem(sessionKey,JSON.stringify(s));else sessionStorage.removeItem(sessionKey)}catch{}}
async function request(path,{method='GET',body,auth=false,headers={}}={}){
 if(!configured)throw Error('The church database is not connected yet.');
 if(auth&&!session)throw Error('Please sign in.');
 if(auth&&session.expires_at&&Date.now()/1000>session.expires_at-60&&session.refresh_token){
  const r=await request('/auth/v1/token?grant_type=refresh_token',{method:'POST',body:{refresh_token:session.refresh_token}});saveSession(r);
 }
 const h={apikey:C.supabaseAnonKey,'Content-Type':'application/json',...headers};if(auth)h.Authorization='Bearer '+session.access_token;
 // Legacy anon keys are JWTs; modern publishable keys use apikey only.
 else if(C.supabaseAnonKey.startsWith('eyJ'))h.Authorization='Bearer '+C.supabaseAnonKey;
 const r=await fetch(base+path,{method,headers:h,body:body===undefined?undefined:JSON.stringify(body),cache:'no-store',signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(12000):undefined});
 const s=await r.text();let result;try{result=s?JSON.parse(s):null}catch{result=s}
 if(!r.ok){if(r.status===401&&auth)saveSession(null);throw Error(result?.message||result?.error_description||result?.error||'Request failed ('+r.status+').')}return result;
}
const rest=(table,q='',opt={})=>request('/rest/v1/'+table+(q?'?'+q:''),opt);
const rpc=(name,body={},auth=false)=>request('/rest/v1/rpc/'+name,{method:'POST',body,auth});
const match=(key,val)=>key+'=eq.'+encodeURIComponent(val);
function contentRow(x){const {kind,slug,title,description='',published=true,...payload}=x;return {kind,slug,title,description,published,payload}}
function flatten(x){return {...x.payload,kind:x.kind,slug:x.slug,title:x.title,description:x.description,published:x.published}}
async function loadContent(){if(!configured)return {items:window.OASIS_SEED,offline:true};try{const r=await rest('content','select=*&published=eq.true&order=kind.asc,slug.asc&limit=1000');if(!r?.length)throw Error('No published content');return {items:r.map(flatten),offline:false}}catch(e){return {items:window.OASIS_SEED,offline:true,error:e.message}}}
async function getForm(slug){if(!configured)return {...(window.OASIS_FORMS.find(x=>x.slug===slug)||{}),preview:true};const rows=await rest('forms','select=slug,title,description,category,fields,version,active&active=eq.true&'+match('slug',slug));return rows[0]||null}
async function login(email,password){const r=await request('/auth/v1/token?grant_type=password',{method:'POST',body:{email,password}});saveSession(r);return role()}
async function role(){if(!session)return null;const r=await rpc('my_role',{},true);if(!r){saveSession(null);return null}return r}
async function logout(){try{if(session)await request('/auth/v1/logout',{method:'POST',auth:true})}finally{saveSession(null)}}
async function uploadFile(file,pdf=false){if(!configured||!session)throw Error('Please sign in.');const bucket=pdf?'resources':'gallery';if(pdf?(file.type!=='application/pdf'||file.size>6*1024*1024):(!['image/jpeg','image/png','image/webp','image/gif'].includes(file.type)||file.size>3*1024*1024))throw Error(pdf?'Only public PDF documents under 6 MB are accepted.':'Only JPG, PNG, GIF or WebP images under 3 MB are accepted.');const ext=file.type.split('/')[1].replace('jpeg','jpg'),path=crypto.randomUUID()+'.'+ext,r=await fetch(base+'/storage/v1/object/'+bucket+'/'+path,{method:'POST',headers:{apikey:C.supabaseAnonKey,Authorization:'Bearer '+session.access_token,'Content-Type':file.type,'x-upsert':'false'},body:file});if(!r.ok)throw Error('Image upload failed. Check storage policies and file size.');return base+'/storage/v1/object/public/'+bucket+'/'+path}
window.OasisAPI={configured,rest,rpc,match,contentRow,flatten,loadContent,getForm,login,role,logout,uploadFile,hasSession:()=>!!session,submit:(form,body,trap)=>rpc('submit_form',{p_slug:form.slug,p_version:form.version,p_data:body,p_honeypot:trap||'',p_consent:true})};
})();
