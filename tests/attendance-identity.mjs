import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
class Element {
 constructor(id){this.id=id;this.value='';this.hidden=false;this.disabled=false;this.checked=false;this.textContent='';this.dataset={};this.attrs={};this.options=[]}
 setAttribute(k,v){this.attrs[k]=v}
 getAttribute(k){return this.attrs[k]??this[k]}
 addEventListener(){}
 focus(){}
 replaceChildren(...items){this.options=[...items];this.value=items[0]?.value||''}
 add(item){this.options.push(item);if(!this.value)this.value=item.value}
}
const names=[...read('attendance/index.html').matchAll(/id="([^"]+)"/g)].map(x=>x[1]),elements=Object.fromEntries(names.map(x=>[x,new Element(x)]));
const modes=['member','guest','visitor-code'].map(x=>Object.assign(new Element(x),{dataset:{mode:x}}));
let kind='Visitor';
elements['attendance-form'].querySelector=()=>({value:kind});
elements['attendance-form'].querySelectorAll=()=>[];
elements['attendance-form'].reset=()=>{};
let calls=[],scenario='match';
const rpc=async(_,{action,payload})=>{
 calls.push({action,payload});
 if(action==='sessions')return [{id:'a',title:'A',starts_at:'2027-01-01T07:00:00Z'},{id:'b',title:'B',starts_at:'2027-01-01T09:00:00Z'}];
 if(action==='visitor_checkin')return {ok:true,already:true,visitor_code:'OWBC-V-123'};
 if(payload.identity_response==='review')return {ok:true,review_pending:true};
 if(scenario==='new')return {ok:true,visitor_code:'OWBC-V-456'};
 if(payload.identity_response==='yes')return {ok:true,visitor_code:'OWBC-V-123',...(payload.kind==='Member without number'?{already:true,linked_member:true}:{})};
 return {identity_confirmation:'match',match_key:'test-key',registered_name:'Fictional Registered Guest',phone_hint:'070••••001',email_hint:scenario==='no-email'?null:'g•••@e•••.invalid',email_registered:scenario!=='no-email'};
};
const d={getElementById:id=>elements[id],querySelectorAll:()=>modes,addEventListener(){},hidden:false},stored={};
const ctx=vm.createContext({document:d,window:{OasisAPI:{rpc}},sessionStorage:{setItem(k,v){stored[k]=v}},location:{search:'?service=b'},URLSearchParams,Intl,Date,Option:function(text,value){this.text=text;this.value=value},setInterval(){},navigator:{clipboard:{writeText:async()=>{}}}});
vm.runInContext(read('assets/public-attendance.js'),ctx);
const settle=()=>new Promise(r=>setImmediate(r));
await settle();
assert.equal(elements.service.value,'b');
const startGuest=async()=>{modes[1].onclick();elements['guest-name'].value='Fictional Guest';elements['guest-phone'].value='07000000001';elements['guest-email'].value='guest@example.invalid';elements['guest-consent'].checked=true;await elements['attendance-form'].onsubmit({preventDefault(){}});assert.equal(elements['identity-title'].textContent,'Is this you?');assert.equal(elements['identity-name'].textContent,'Fictional Registered Guest');assert.equal(elements['identity-contact'].textContent,'Registered phone: 070••••001');assert.equal(elements['identity-email'].textContent,'Registered email: g•••@e•••.invalid');assert.equal(calls.at(-1).payload.confirmation_version,2);assert.equal(calls.at(-1).payload.identity_response,undefined)};
await startGuest();
elements['identity-yes'].onclick();await settle();
assert.equal(calls.at(-1).payload.identity_response,'yes');
assert.equal(calls.at(-1).payload.match_key,'test-key');
assert.equal(elements['visitor-reference-code'].textContent,'OWBC-V-123');
assert.equal(elements['complete-profile'].hidden,true);
elements['another-checkin'].onclick();await settle();
await startGuest();elements['identity-no'].onclick();assert.equal(elements['identity-review'].hidden,false);assert.equal(elements['identity-name'].textContent,'Fictional Guest');assert.equal(elements['identity-email'].hidden,true);
elements['identity-review'].onclick();await settle();
assert.equal(calls.at(-1).payload.identity_response,'review');
assert.equal(elements['visitor-reference'].hidden,true);
assert.match(elements['confirmation-message'].textContent,/review your identity/);
elements['another-checkin'].onclick();await settle();
kind='Member without number';await startGuest();elements['identity-yes'].onclick();await settle();
assert.equal(elements['visitor-reference'].hidden,true);
assert.equal(elements['visitor-reference-code'].textContent,'');
assert.equal(elements['confirmation-title'].textContent,'Already checked in');
assert.match(elements['confirmation-message'].textContent,/existing member record/);
assert.equal(elements['complete-profile'].href,'/member/');
elements['another-checkin'].onclick();await settle();
kind='First-timer';await startGuest();elements['identity-yes'].onclick();await settle();
assert.equal(elements['complete-profile'].href,'/first-timer/');elements['complete-profile'].onclick();
assert.equal(JSON.parse(stored['oasis-attendance-prefill']).slug,'first-timer');
elements['another-checkin'].onclick();await settle();
modes[2].onclick();elements['visitor-number'].value='123';elements['visitor-phone'].value='07000000001';
await elements['attendance-form'].onsubmit({preventDefault(){}});
assert.equal(elements['confirmation-title'].textContent,'Already checked in');
assert.equal(elements['visitor-reference-code'].textContent,'OWBC-V-123');
elements['another-checkin'].onclick();await settle();scenario='new';kind='Visitor';modes[1].onclick();elements['guest-name'].value='Fictional New Guest';elements['guest-phone'].value='07000000002';elements['guest-consent'].checked=true;await elements['attendance-form'].onsubmit({preventDefault(){}});
assert.match(elements['confirmation-message'].textContent,/did not find a matching registration/);assert.equal(elements['visitor-reference-code'].textContent,'OWBC-V-456');
elements['another-checkin'].onclick();await settle();scenario='no-email';modes[1].onclick();elements['guest-name'].value='Fictional Guest';elements['guest-phone'].value='07000000001';elements['guest-email'].value='';elements['guest-consent'].checked=true;await elements['attendance-form'].onsubmit({preventDefault(){}});
assert.equal(elements['identity-email'].hidden,false);assert.equal(elements['identity-email'].textContent,'No email registered.');
elements['identity-review'].onclick();await settle();elements['another-checkin'].onclick();await settle();
scenario='match';modes[1].onclick();elements['guest-name'].value='Fictional Guest';elements['guest-phone'].value='07000000001';elements['guest-email'].value='';elements['guest-consent'].checked=true;await elements['attendance-form'].onsubmit({preventDefault(){}});
assert.equal(elements['identity-email'].hidden,false);assert.equal(elements['identity-email'].textContent,'Registered email: g•••@e•••.invalid');
assert.ok(read('assets/site.js').includes('oasis_submit_registration_identity'));
assert.ok(read('assets/attendance.js').includes('staff_identity_resolve'));
console.log('Attendance identity UI: selected programme, confirm, deny, review, first-timer handoff, returning visitor code passed.');
