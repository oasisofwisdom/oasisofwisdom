import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {webcrypto,createHash} from 'node:crypto';
const source=fs.readFileSync(new URL('../assets/password-recovery.js',import.meta.url),'utf8'),html=fs.readFileSync(new URL('../reset-password.html',import.meta.url),'utf8'),key='oasis-password-recovery-pkce-v1';
const settle=()=>new Promise(r=>setImmediate(r));
async function create({search='',hash='',saved=null,totp=false,exchangeFails=false,origin='https://www.oowbc.com.ng',storageDisabled=false}={}){
 const records=new Map(saved?[[key,JSON.stringify(saved)]]:[]),sessions=new Map(),calls=[],replacements=[];
 const form={onsubmit:null},button={disabled:false},screen={innerHTML:'',textContent:'',querySelector:s=>s==='form'?form:button},status={textContent:''};
 const config={supabaseUrl:'https://tltsqzyrznlbeblruxno.supabase.co',supabaseAnonKey:'synthetic-public-key'};
 const mockFetch=async(url,opt)=>{const u=new URL(url),body=opt.body?JSON.parse(opt.body):null;calls.push({path:u.pathname+u.search,method:opt.method,body,token:opt.headers.Authorization});let data={};
 if(u.pathname.endsWith('/token')){if(exchangeFails)return {ok:false,status:400,json:async()=>({})};data={access_token:'synthetic-recovery-token'}}
 else if(u.pathname.endsWith('/user')&&opt.method==='GET')data={factors:totp?[{id:'11111111-1111-4111-8111-111111111111',status:'verified',factor_type:'totp'}]:[]};
 else if(u.pathname.endsWith('/challenge'))data={id:'synthetic-challenge'};
 else if(u.pathname.endsWith('/verify'))data={access_token:'synthetic-aal2'};
 return {ok:true,status:200,json:async()=>data}};
 const storage=m=>({getItem:k=>m.get(k)??null,setItem(k,v){if(storageDisabled)throw Error('blocked');m.set(k,v)},removeItem:k=>m.delete(k)});
 const c=vm.createContext({window:{OASIS_CONFIG:config},document:{querySelector:s=>s==='#recovery-screen'?screen:status},location:{origin,pathname:'/reset-password.html',search,hash},history:{replaceState:(...args)=>replacements.push(args)},URL,URLSearchParams,Date,JSON,Math,TextEncoder,btoa,Uint8Array,crypto:webcrypto,localStorage:storage(records),sessionStorage:storage(sessions),AbortSignal,fetch:mockFetch});
 vm.runInContext(source,c);await settle();await settle();
 const submit=async(values)=>{assert(form.onsubmit);await form.onsubmit({preventDefault(){},target:{elements:Object.fromEntries(Object.entries(values).map(([k,value])=>[k,{value}])),reset(){}}})};
 return {screen,status,records,sessions,calls,replacements,submit};
}
const a=await create();assert(a.screen.innerHTML.includes('Send reset link'));await a.submit({email:'fictional@example.invalid'});
const v=JSON.parse(a.records.get(key));assert.equal(v.verifier.length,43);assert.equal(a.calls[0].body.code_challenge,createHash('sha256').update(v.verifier).digest('base64url'));assert.equal(a.calls[0].body.code_challenge_method,'s256');assert(a.calls[0].path.includes('reset-password.html'));assert(!a.calls[0].token);
const b=await create({search:'?code=synthetic-callback',saved:v});assert(b.screen.innerHTML.includes('Change password'));assert.equal(b.replacements[0][2],'/reset-password.html');assert.equal(b.records.size,0);assert.equal(b.calls[0].body.code_verifier,v.verifier);
await b.submit({password:'test12345',confirm:'different'});assert.equal(b.calls.length,2);
await b.submit({password:'test12345',confirm:'test12345'});assert(b.screen.innerHTML.includes('Password changed'));assert.equal(b.calls[2].method,'PUT');assert.equal(b.calls[2].token,'Bearer synthetic-recovery-token');assert(b.calls[3].path.endsWith('scope=global'));assert.equal(b.sessions.size,0);
const c=await create({search:'?code=synthetic-callback',saved:v,totp:true});assert(c.screen.innerHTML.includes('authenticator code'));
await c.submit({password:'test12345',confirm:'test12345',otp:'123456'});assert(c.calls[2].path.endsWith('/challenge'));assert(c.calls[3].path.endsWith('/verify'));assert.equal(c.calls[4].token,'Bearer synthetic-aal2');
for(const opts of [{search:'?code=missing-verifier'},{search:'?code=expired',saved:{...v,created:Date.now()-7200000}},{hash:'#access_token=fake'},{origin:'https://wrong.example'},{storageDisabled:true}]){
 const x=await create(opts);if(opts.storageDisabled)await x.submit({email:'fictional@example.invalid'});assert.equal(x.calls.length,0);
}
const d=await create({search:'?code=synthetic-callback',saved:v,exchangeFails:true});assert(d.screen.innerHTML.includes('Send reset link'));assert.equal(d.records.size,0);
assert(html.includes('noindex,nofollow')&&html.includes('no-referrer')&&html.includes("form-action 'none'")&&!html.includes('gtag'));
console.log('Password recovery: PKCE challenge, one-use callback, expired/missing verifier, MFA, validation, sign-out and no token persistence passed with fictional data.');
