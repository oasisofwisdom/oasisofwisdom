import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=name=>fs.readFileSync(new URL('../assets/'+name+'.js',import.meta.url),'utf8');
const sample={display_name:'Ada Example',phone:'08012345678'};
const sent=[];
const apiContext=vm.createContext({location:{origin:'https://example.invalid',pathname:'/member/'},OASIS_CONFIG:{siteUrl:'https://example.invalid',supabaseUrl:'https://test.supabase.co',supabaseAnonKey:'sb_publishable_fictional'},sessionStorage:{getItem:()=>null,setItem(){},removeItem(){}},AbortSignal,fetch:async(url,opts)=>{sent.push({url,body:JSON.parse(opts.body)});return {ok:true,text:async()=>JSON.stringify({user:{id:'fictional'}})}}});
apiContext.window=apiContext;
vm.runInContext(read('api'),apiContext);
assert.equal((await apiContext.OasisAPI.signUp('fictional@example.invalid','fictional-password',sample)).signedIn,false);
assert.deepEqual(sent[0].body.data,{oasis_signup_name:sample.display_name,oasis_signup_phone:sample.phone});
assert.equal(sent[0].body.phone,undefined,'Phone must not switch sign-up to SMS authentication');
assert.match(sent[0].url,/signup\?redirect_to=.*member/);

function node(){const children=new Map();return {innerHTML:'',textContent:'',type:'password',hidden:false,isConnected:true,dataset:{},classList:{add(){},toggle(){}},querySelector(s){if(!children.has(s))children.set(s,node());return children.get(s)},querySelectorAll(){return[]},contains(){return true},setAttribute(){},append(){},remove(){},addEventListener(){},showModal(){},close(){},focus(){},scrollIntoView(){}}}
const doc=node();doc.body=node();doc.createElement=()=>node();let active=false,registered=null,requested=null;
let portalAccount=null;
class FakeFormData{constructor(form){this.values=form.values||{}}[Symbol.iterator](){return Object.entries(this.values)[Symbol.iterator]()}get(k){return this.values[k]}}
const api={configured:true,hasSession:()=>active,needsMfa:async()=>false,authUser:async()=>({user_metadata:{oasis_signup_name:sample.display_name,oasis_signup_phone:sample.phone,role:'owner'}}),signUp:async(...args)=>{registered=args;return {signedIn:false}},signIn:async()=>{active=true},loadContent:async()=>({items:[]}),rpc:async(_,args)=>{if(args.action==='account')return {account:portalAccount};if(args.action==='request_account'){requested=args.payload;portalAccount={display_name:requested.display_name,state:'pending',contact_opt_in:false};return {ok:true}};if(args.action==='portal_home')return {registrations:[],reading:[],changes:[],saved:[],care:[],units:[],leader_units:[],bbc:[]};if(args.action==='portal_programmes')return [];if(args.action==='inbox')return {unread:0,items:[],preferences:{}};return []}};
const ctx=vm.createContext({document:doc,location:{origin:'https://example.invalid',hash:'',pathname:'/member/',search:''},history:{replaceState(){}},URL,URLSearchParams,Date,Intl,console,JSON,Math,TextEncoder,TextDecoder,btoa,atob,Uint8Array,FormData:FakeFormData,OasisAPI:api,OASIS_CONFIG:{siteUrl:'https://example.invalid'},OASIS_SEED:[],localStorage:{getItem(){return null},setItem(){}},setTimeout(){},navigator:{}});ctx.window=ctx;
for(const name of ['birthday','bible-data','bible','operations-ui','connect-tools','member-portal','member-picker'])vm.runInContext(read(name),ctx);
const settle=()=>new Promise(r=>setImmediate(r));await settle();
const root=doc.querySelector('#portal'),press=async op=>{await root.onclick({target:{closest:()=>({dataset:{op},disabled:false})}});await settle()};
const submit=async values=>{const form=root.querySelector('form');form.values=values;await form.onsubmit({target:form,submitter:{disabled:false},preventDefault(){}});await settle()};
await press('signup');assert.match(root.innerHTML,/name="display_name"[^>]+required/);assert.match(root.innerHTML,/name="phone"[^>]+required/);
await submit({...sample,email:'fictional@example.invalid',password:'fake-password',consent:'on',phone:'123'});assert.equal(registered,null);
await submit({...sample,email:'fictional@example.invalid',password:'fake-password',consent:'on'});assert.equal(registered[2].display_name,sample.display_name);assert.equal(registered[2].phone,sample.phone);assert.equal(requested,null);assert.match(root.innerHTML,/Email verification/);await press('login');
await submit({email:'fictional@example.invalid',password:'fake-password'});assert.match(root.innerHTML,/value="Ada Example"/);assert.match(root.innerHTML,/value="08012345678"/);assert.match(root.innerHTML,/Confirm and submit account request/);
await submit(sample);assert.equal(requested.display_name,sample.display_name);assert.equal(requested.phone,sample.phone);assert.equal(requested.contact_opt_in,false);assert.equal(requested.member_id,undefined);assert.equal(portalAccount.state,'pending');
const P=ctx.OasisMemberPicker;
const roster=[{id:'1',full_name:'Example Áda',email:'fictional@example.invalid',phone:'+2348012345678'},{id:'2',full_name:'Other Person',details:{whatsapp_phone:'08012345678'}},{id:'3',full_name:'Ada Example Junior',phone:'08012345679'},{id:'4',full_name:'Ada Example'},{id:'5',full_name:'No Contact',phone:''}];
const found=P.suggest(roster,{display_name:sample.display_name,email:'FICTIONAL@EXAMPLE.INVALID',call_phone:sample.phone});
assert.deepEqual(Array.from(found,x=>x.member.id),['1','2','4']);
assert.deepEqual(Array.from(found[0].reasons),['Same email','Same phone number','Same full name']);
assert.equal(P.suggest(roster,{display_name:'',email:'',call_phone:''}).length,0);
assert.equal(P.suggest(roster,{display_name:'',call_phone:'123'}).length,0);
console.log('Signup metadata, validation, carried-forward details, explicit pending request and exact member-match suggestions passed.');

