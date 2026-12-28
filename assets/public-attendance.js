(function(){
'use strict';
const $=id=>document.getElementById(id),service=$('service'),number=$('membership-number'),submit=$('attendance-submit'),refresh=$('attendance-refresh'),status=$('attendance-status'),form=$('attendance-form');
let loading=false,submitting=false;
const call=(action,payload={})=>window.OasisAPI.rpc('oasis_public_attendance',{action,payload},false);
const fmt=t=>new Intl.DateTimeFormat('en-NG',{dateStyle:'medium',timeStyle:'short',timeZone:'Africa/Lagos'}).format(new Date(t));
function say(message,error=false){status.textContent=message;status.dataset.error=String(error)}
async function load(quiet=false){
 if(loading||submitting)return;loading=true;refresh.disabled=true;const previous=service.value;
 if(!quiet){service.disabled=true;submit.disabled=true;say('Checking open services…')}
 try{
  const rows=await call('sessions');if(!Array.isArray(rows))throw new Error('Unable to load services.');
  service.replaceChildren();if(!rows.length){service.add(new Option('No services open right now',''));service.disabled=true;submit.disabled=true;say('Attendance is not open at the moment. Please check again when your service is due.');return}
  if(rows.length>1)service.add(new Option('Choose your service or meeting',''));
  for(const x of rows)service.add(new Option(x.title+' · '+fmt(x.starts_at),x.id));
  if(rows.some(x=>x.id===previous))service.value=previous;
  service.disabled=false;submit.disabled=false;if(!quiet||status.textContent.startsWith('Attendance is not open'))say('');
 }catch(e){service.replaceChildren(new Option('Unable to load services',''));service.disabled=true;submit.disabled=true;say('Could not connect. Check your internet and refresh services.',true)}finally{loading=false;refresh.disabled=false}
}
number.addEventListener('input',()=>{number.value=number.value.trim().replace(/^OWBC-/i,'').replace(/[^0-9]/g,'').slice(0,18)});
form.onsubmit=async e=>{e.preventDefault();if(submitting||loading)return;if(!service.value||!/^\d{1,18}$/.test(number.value)||/^0+$/.test(number.value)){say('Select a service and enter your membership number.',true);return}
 submitting=true;submit.disabled=true;refresh.disabled=true;service.disabled=true;number.disabled=true;say('Recording attendance…');
 try{const r=await call('checkin',{programme_id:service.value,membership_number:number.value});if(!r?.ok){say(r?.message||'Unable to record attendance. Please ask an usher.',true);return}say(r.message||'Attendance recorded. Thank you!');number.value=''}
 catch{say('Unable to confirm your check-in. Please retry; duplicates are not counted.',true)}
 finally{submitting=false;submit.disabled=false;refresh.disabled=false;service.disabled=false;number.disabled=false;number.focus()}
};
refresh.onclick=()=>load();document.addEventListener('visibilitychange',()=>{if(!document.hidden)load(true)});setInterval(()=>{if(!document.hidden)load(true)},60000);load();
})();
