import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=n=>fs.readFileSync(new URL('../assets/'+n+'.js',import.meta.url),'utf8');
function node(){const kids=new Map();return {innerHTML:'',textContent:'',checked:false,hidden:false,isConnected:true,dataset:{},classList:{add(){},toggle(){}},querySelector(s){if(!kids.has(s))kids.set(s,node());return kids.get(s)},querySelectorAll(){return[]},contains(){return true},setAttribute(){},append(){},remove(){},addEventListener(){},showModal(){},close(){}}}
const account={user_id:'11111111-1111-4111-8111-111111111111',state:'pending',display_name:'Synthetic Member',contact_opt_in:false};
const home={registrations:[],reading:[],changes:[],saved:[],care:[],units:[],leader_units:[],bbc:[]};
const settle=()=>new Promise(r=>setImmediate(r));
async function setup(permission='default',already=false){
 const doc=node(),calls=[],storage=new Map();let sub=null,enabled=already,permissionCalls=0;
 doc.createElement=()=>node();doc.body=node();
 const Notification={permission,requestPermission(){permissionCalls++;this.permission='granted';return Promise.resolve('granted')}};
 const subscription={endpoint:'https://fcm.googleapis.com/fcm/send/synthetic-onboarding',getKey(n){return new Uint8Array(n==='p256dh'?65:16).buffer}};
 if(already)sub=subscription;
 const reg={pushManager:{async getSubscription(){return sub},async subscribe(){sub=subscription;return sub}}};
 const outputs={account:{account:{...account}},portal_home:home,portal_programmes:[],inbox:{unread:0,items:[],preferences:{}}};
 const api={configured:true,hasSession:()=>true,needsMfa:async()=>false,recoveryContext:async()=>({needs_enrollment:false,protected:false,factors:0}),loadContent:async()=>({items:[]}),rpc:async(name,args)=>{if(name==='oasis_member_activity')return null;if(name==='oasis_profile_context')return {has_family:false,extras:{}};if(name==='oasis_bbc_rounds')return [];calls.push({name,...args});if(name==='oasis_push'&&args.action==='config')return {public_key:'B'+'A'.repeat(86),enabled,previews:false,sermons:false,reminders:false};if(name==='oasis_push'&&args.action==='subscribe')enabled=true;return outputs[args.action]??{ok:true}}};
 const ctx=vm.createContext({document:doc,location:{origin:'https://example.invalid',hash:'',pathname:'/member/',search:''},history:{replaceState(){}},URL,URLSearchParams,Date,Intl,console,JSON,Math,TextEncoder,TextDecoder,btoa,atob,Uint8Array,Notification,PushManager:function(){},OasisAPI:api,OasisAttendance:{membershipCard:()=>''},OASIS_CONFIG:{siteUrl:'https://example.invalid'},OASIS_SEED:[],localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)},setTimeout(){},setInterval(){},addEventListener(){},navigator:{serviceWorker:{ready:Promise.resolve(reg)}}});ctx.window=ctx;ctx.OasisRecovery={mountSecurity(e){e.innerHTML="<h2>Account security</h2>";}};
 for(const name of ['birthday','bible-data','bible','operations-ui','connect-tools','member-portal'])vm.runInContext(read(name),ctx);
 await settle();await settle();
 const root=doc.querySelector('#portal'),invite=root.querySelector('[data-notification-invite]'),press=op=>root.onclick({target:{closest(){return {dataset:{op},disabled:false}}}});
 return {root,invite,press,calls,storage,get permissionCalls(){return permissionCalls}};
}
const first=await setup();assert(first.invite.innerHTML.includes('Turn on phone notifications'));assert.equal(first.permissionCalls,0,'No permission request before user opt-in');
first.invite.querySelector('[name=onboard_previews]').checked=true;
await first.press('notification-onboard');assert.equal(first.permissionCalls,1);
const prefs=first.calls.find(x=>x.name==='oasis_push'&&x.action==='preferences');assert(prefs.payload.previews&&prefs.payload.sermons&&prefs.payload.reminders);
assert(!first.calls.some(x=>x.action==='contact_preference'),'Phone-only consent must not turn on email');
assert.equal(first.invite.innerHTML,'');assert.equal([...first.storage.values()][0],'enabled','Remember successful setup without treating a future missing subscription as dismissed');
const both=await setup();both.invite.querySelector('[name=onboard_email]').checked=true;await both.press('notification-onboard');
assert(both.calls.some(x=>x.action==='contact_preference'&&x.payload.enabled));assert(both.calls.some(x=>x.name==='oasis_connect'&&x.action==='preferences'&&x.payload.birthdays));
const existing=await setup('granted',true);assert.equal(existing.invite.innerHTML,'','An enabled device must not be prompted again just because optional previews or reminders are off');assert.equal(existing.permissionCalls,0);
const skip=await setup();await skip.press('notification-later');assert.equal(skip.permissionCalls,0);assert.equal(skip.invite.innerHTML,'');assert.equal(skip.storage.size,1);assert(!skip.calls.some(x=>x.action==='subscribe'));
const blocked=await setup('denied');assert(blocked.invite.innerHTML.includes('Phone notifications are blocked'));assert(!blocked.invite.innerHTML.includes('Turn on phone notifications'));await blocked.press('notification-email-only');assert.equal(blocked.permissionCalls,0);assert(blocked.calls.some(x=>x.action==='contact_preference'));
console.log('Notification onboarding: explicit permission, previews, phone-only opt-in, optional email, skip and blocked fallback passed.');

