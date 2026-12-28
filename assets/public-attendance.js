(function(){
'use strict';
const $=id=>document.getElementById(id),service=$('service'),submit=$('attendance-submit'),refresh=$('attendance-refresh'),status=$('attendance-status'),form=$('attendance-form'),confirmBox=$('attendance-confirmation'),number=$('membership-number'),visitorNumber=$('visitor-number');
let loading=false,submitting=false,mode='member',hasOpen=false,confirmed=false,prefill=null,pending=null;
const call=(action,payload={})=>window.OasisAPI.rpc('oasis_public_attendance',{action,payload},false);
const fmt=t=>new Intl.DateTimeFormat('en-NG',{dateStyle:'medium',timeStyle:'short',timeZone:'Africa/Lagos'}).format(new Date(t));
const pathFor=kind=>kind==='First-timer'?'/first-timer/':kind==='Member without number'?'/member-update/':'';
const titleFor=kind=>kind==='First-timer'?'Complete first-timer form':'Complete membership update';
const currentKind=()=>form.querySelector('[name=kind]:checked')?.value||'Member without number';
const guestValues=()=>({full_name:$('guest-name').value.trim(),phone:$('guest-phone').value.trim(),email:$('guest-email').value.trim(),kind:currentKind()});
function savePrefill(values){if(!values?.full_name)return;const path=pathFor(values.kind);if(!path)return;try{sessionStorage.setItem('oasis-attendance-prefill',JSON.stringify({slug:values.kind==='First-timer'?'first-timer':'member-update',expires:Date.now()+10*60*1000,full_name:values.full_name,phone:values.phone,email:values.email}))}catch{}}
function say(message,error=false){status.textContent=message;status.dataset.error=String(error)}
function updateButton(){submit.disabled=loading||submitting||!hasOpen;refresh.disabled=loading||submitting;service.disabled=loading||submitting||!hasOpen;}
function updateRegistration(){const k=currentKind(),path=mode==='guest'?pathFor(k):'';$('attendance-registration').hidden=!path;const a=$('registered-form-link');if(path){a.href=path;a.textContent=titleFor(k)}}
function setMode(next){if(submitting||confirmed||pending)return;mode=next;for(const [name,id] of [['member','member-fields'],['guest','guest-fields'],['visitor-code','visitor-fields']]){const field=$(id);field.hidden=name!==mode;field.disabled=name!==mode;}document.querySelectorAll('.attendance-method [data-mode]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.mode===(mode==='guest'?'guest':'member'))));updateRegistration();if(hasOpen)say('')}
async function load(quiet=false){
 if(loading||submitting||confirmed||pending)return;loading=true;updateButton();const previous=service.value||new URLSearchParams(location.search).get('service');
 if(!quiet)say('Checking open services…');
 try{
  const rows=await call('sessions');if(!Array.isArray(rows))throw new Error('Unable to load services.');
  service.replaceChildren();hasOpen=rows.length>0;
  if(!hasOpen){service.add(new Option('No services open right now',''));say('Attendance is not open at the moment. Please check again when your service is due.');return}
  if(rows.length>1)service.add(new Option('Choose your service or meeting',''));
  for(const x of rows)service.add(new Option(x.title+' · '+fmt(x.starts_at),x.id));
  if(rows.some(x=>x.id===previous))service.value=previous;
  if(!quiet||status.textContent.startsWith('Attendance is not open'))say('');
 }catch{hasOpen=false;service.replaceChildren(new Option('Unable to load services',''));say('Could not connect. Check your internet and refresh services.',true)}finally{loading=false;updateButton()}
}
const numericInput=(el,prefix)=>el.addEventListener('input',()=>{el.value=el.value.trim().replace(prefix,'').replace(/[^0-9]/g,'').slice(0,18)});
numericInput(number,/^OWBC-/i);numericInput(visitorNumber,/^OWBC-V-/i);
document.querySelectorAll('[data-mode]').forEach(b=>b.onclick=()=>setMode(b.dataset.mode));form.querySelectorAll('[name=kind]').forEach(r=>r.onchange=updateRegistration);
$('registered-form-link').onclick=()=>savePrefill(guestValues());
function showConfirmation(r,values,response){
 confirmed=true;pending=null;$('identity-confirmation').hidden=true;prefill=values;form.hidden=true;$('regular-controls').hidden=true;say('');confirmBox.hidden=false;
 $('confirmation-title').textContent=r.already?'Already checked in':'Attendance recorded';
 $('confirmation-message').textContent=r.review_pending?'Your attendance is recorded. The church team will review your identity before linking it or issuing a visitor number.':r.linked_member?(r.already?'Your attendance is already recorded under your existing member record.':'Your attendance has been recorded under your existing member record.'):r.already?'Your attendance has already been recorded for this service.':(mode==='guest'&&!response&&r.visitor_code)?'We did not find a matching registration. Your attendance is recorded, and your new visitor number is below.':'Thank you for worshipping with us!';
 const code=r.linked_member?'':(r.visitor_code||(mode==='visitor-code'?'OWBC-V-'+visitorNumber.value:''));$('visitor-reference').hidden=!code;$('visitor-reference-code').textContent=code;
 const path=r.linked_member?'/member/':values?pathFor(values.kind):'';const link=$('complete-profile');link.hidden=!path;$('profile-help').hidden=!path;$('profile-help').textContent=r.linked_member?'Your attendance is connected to your member record. Sign in to My Oasis using your own account.':'Complete your form when convenient, then continue to My Oasis.';if(path){link.href=path;link.textContent=r.linked_member?'Open My Oasis':titleFor(values.kind)}
 $('confirmation-title').setAttribute('tabindex','-1');$('confirmation-title').focus();
}
$('complete-profile').onclick=()=>{if($('complete-profile').getAttribute('href')!=='/member/')savePrefill(prefill)};
$('copy-reference').onclick=async()=>{try{await navigator.clipboard.writeText($('visitor-reference-code').textContent);$('copy-reference').textContent='Copied'}catch{$('copy-reference').textContent='Select and copy the number above'}};
$('another-checkin').onclick=()=>{confirmed=false;prefill=null;form.reset();confirmBox.hidden=true;form.hidden=false;$('regular-controls').hidden=false;$('copy-reference').textContent='Copy number';setMode('member');load()};
function maskPhone(value){const digits=String(value||'').replace(/\D/g,'');return digits.length>=7?digits.slice(0,3)+'••••'+digits.slice(-3):'Phone number entered'}
function closeIdentity(){pending=null;$('identity-confirmation').hidden=true;form.hidden=false;$('regular-controls').hidden=false;say('');$('guest-name').focus();load(true)}
function showIdentity(r,request){pending={...request,matchKey:r.match_key};form.hidden=true;$('regular-controls').hidden=true;$('identity-confirmation').hidden=false;
 const match=r.identity_confirmation==='match',hasRegistered=match&&Boolean(r.registered_name);$('identity-title').textContent=match?'Is this you?':'Your details need a quick review';
 $('identity-message').textContent=match?'We found your registered details. Please confirm that this is your record.':'We found possible or conflicting details but could not identify one record safely. Check the registered name and contact details, or ask an usher to review your attendance.';
 $('identity-name').textContent=hasRegistered?r.registered_name:request.values.full_name;
 $('identity-contact').textContent=hasRegistered?(r.phone_hint?'Registered phone: '+r.phone_hint:'The phone entered was not matched to this record.'):maskPhone(request.values.phone);
 const emailLine=$('identity-email');emailLine.hidden=!(hasRegistered&&(r.email_hint||r.email_registered===false));emailLine.textContent=hasRegistered?(r.email_hint?'Registered email: '+r.email_hint:(r.email_registered===false?'No email registered.':'')):'';
 $('identity-yes').hidden=!match;$('identity-no').hidden=!match;$('identity-review').hidden=match;say('');$('identity-title').focus()
}
async function sendRequest(request,response=''){
 if(submitting)return;submitting=true;updateButton();for(const id of ['identity-yes','identity-no','identity-edit','identity-review'])$(id).disabled=true;
 say(response?'Recording attendance…':'Checking your details…');
 try{const p={...request.payload};if(response){p.identity_response=response;p.match_key=request.matchKey}
  const r=await call(request.action,p);if(r?.identity_confirmation&&r.match_key){showIdentity(r,request);return}
  if(!r?.ok){say(r?.message||'Unable to record attendance. Please ask an usher.',true);return}
  showConfirmation(r,request.values,response)
 }catch{say('Unable to confirm your check-in. Please retry; duplicates are not counted.',true)}
 finally{submitting=false;updateButton();for(const id of ['identity-yes','identity-no','identity-edit','identity-review'])$(id).disabled=false}
}
$('identity-yes').onclick=()=>{if(pending)sendRequest(pending,'yes')};
$('identity-no').onclick=()=>{if(!pending)return;$('identity-name').textContent=pending.values.full_name;$('identity-contact').textContent=maskPhone(pending.values.phone);$('identity-email').hidden=true;$('identity-email').textContent='';$('identity-title').textContent='Let us check your details';$('identity-message').textContent='You can edit your details, or record your attendance separately for church staff to review. We will not link this to the matched profile.';$('identity-yes').hidden=true;$('identity-no').hidden=true;$('identity-review').hidden=false};
$('identity-edit').onclick=closeIdentity;
$('identity-review').onclick=()=>{if(pending)sendRequest(pending,'review')};
form.onsubmit=async e=>{
 e.preventDefault();if(submitting||loading||confirmed||pending||!hasOpen)return;if(!service.value){say('Please choose your service or meeting.',true);return}
 let action='checkin',payload={programme_id:service.value},values=null;
 if(mode==='member'){if(!/^\d{1,18}$/.test(number.value)||/^0+$/.test(number.value)){say('Enter your membership number.',true);return}payload.membership_number=number.value}
 else if(mode==='visitor-code'){if(!/^\d{1,18}$/.test(visitorNumber.value)||/^0+$/.test(visitorNumber.value)){say('Enter your visitor number.',true);return}action='visitor_checkin';payload.visitor_code='OWBC-V-'+visitorNumber.value;payload.phone=$('visitor-phone').value.trim()}
 else{action='guest_checkin';values=guestValues();if(!values.full_name||!values.phone||!$('guest-consent').checked){say('Enter your name and phone number and confirm the attendance notice.',true);return}Object.assign(payload,values,{consent:true,website:$('guest-website').value,confirmation_version:2})}
 await sendRequest({action,payload,values})
};
refresh.onclick=()=>load();document.addEventListener('visibilitychange',()=>{if(!document.hidden)load(true)});setInterval(()=>{if(!document.hidden)load(true)},60000);setMode('member');load();
})();
