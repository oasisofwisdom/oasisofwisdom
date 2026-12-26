(function(g){
'use strict';
const roles={
 owner:['Full access administrator','All dashboard sections, private records and owner controls. Only the primary owner can appoint or remove another full-access administrator.'],
 forms:['Form responses (view only)','Read ordinary membership, first-time visitor, event and feedback submissions. No prayer requests, member register, editing, exports or other admin functions.'],
 membership:['Membership & follow-up','Read-only member directory, membership and visitor form review, visitor follow-up and membership statistics. Account linking, record changes, exports, department assignments and targeted messages are full-access only.'],
 usher:['Attendance officer / usher','Check in members and visitors, search limited member names and IDs, and view session attendance totals. No membership files, contact exports, finance, prayer or programme editing.'],
 events:['Programmes & attendance','Create and manage programmes, registrations, event forms, check-in and attendance. Access member names as needed for registration.'],
 bbc:['BBC examiner','Create and manage Bible competition exams, participant access, questions, results and reviews.'],
 editor:['Website content editor','Publish or edit website content, including announcements, sermons, news and ministries. Church-wide settings remain owner-only.'],
 prayer:['Pastoral & prayer care','Manage confidential prayer requests, testimony forms and pastoral care.']
};
const E=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const call=(action,payload={})=>g.OasisAPI.rpc('oasis_staff_access',{action,payload},true);
const label=key=>roles[key]?.[0]||key;
function render(el){
 if(!el)return;
 let primary=false,requireAll=false,staff=[],found=null,busy=false;
 el.innerHTML='<section class="card"><h2>Staff access</h2><p>Choose what each staff account can manage. Your primary owner access cannot be removed here. Staff must use their own verified My Oasis account. Full access and website content editors require an authenticator; limited roles may use email and password unless the all-staff policy is enabled.</p><form data-staff-search><label class="field">Exact email of staff account<input type="email" name="email" required autocomplete="off" placeholder="name@example.com"></label><button class="btn" type="submit">Find account</button></form><div data-staff-found class="ops-section"></div><div data-staff-status class="status" role="status" aria-live="polite"></div></section><section class="card ops-section"><div class="ops-top"><h2>Current administrators</h2><button type="button" class="btn outline small" data-staff-refresh>Refresh</button></div><div data-staff-list>Loading…</div></section><section class="card ops-section"><h2>What each role can do</h2><div class="grid two">'+Object.entries(roles).map(([k,[title,desc]])=>'<article><h3>'+E(title)+'</h3><p>'+E(desc)+'</p></article>').join('')+'</div></section>';
 const q=s=>el.querySelector(s),say=(message,error=false)=>{const n=q('[data-staff-status]');if(!n)return;n.textContent=message;n.className='status'+(error?' error':'')};
 const requiresMfa=role=>requireAll||['owner','editor'].includes(role);
 const roleHelp=role=>(roles[role]?.[1]||'')+' '+(requiresMfa(role)?'Authenticator required.':'Authenticator optional; already enrolled accounts still verify at sign-in.');
 function options(current){return Object.entries(roles).filter(([k])=>k!=='owner'||primary).map(([k,[title]])=>'<option value="'+E(k)+'" '+(current===k?'selected':'')+'>'+E(title)+'</option>').join('')}
 function editable(a){return !a.protected&&!a.self&&(a.role!=='owner'||primary)}
 function editor(a){return '<label class="field">Assign role<select data-staff-role>'+options(a.role||'forms')+'</select></label><p class="ops-note" data-role-description>'+E(roleHelp(a.role||'forms'))+'</p><button type="button" class="btn small" data-staff-save>Save access</button>'+(a.role?' <button type="button" class="btn outline small" data-staff-revoke>Remove admin access</button>':'')}
 function bind(card,a){
  const select=card.querySelector('[data-staff-role]');if(select)select.onchange=()=>{card.querySelector('[data-role-description]').textContent=roleHelp(select.value)};
  const save=card.querySelector('[data-staff-save]');if(save)save.onclick=async()=>{if(busy)return;const role=select.value;if(requiresMfa(role)&&!a.mfa){say('This role requires an authenticator. Ask the account holder to set it up in My Oasis → Account security first.',true);return}if(!confirm('Assign '+label(role)+' to '+a.email+'? This replaces any previous staff role.'))return;busy=true;save.disabled=true;try{await call('assign',{id:a.id,role});found=null;q('[data-staff-found]').innerHTML='';await load();say('Staff access saved for '+a.email+'.')}catch(e){say(e.message,true)}finally{busy=false;save.disabled=false}};
  const revoke=card.querySelector('[data-staff-revoke]');if(revoke)revoke.onclick=async()=>{if(busy||!confirm('Remove admin access for '+a.email+'? Their My Oasis account and church records will be preserved.'))return;busy=true;revoke.disabled=true;try{await call('revoke',{id:a.id});found=null;q('[data-staff-found]').innerHTML='';await load();say('Admin access removed. Their My Oasis account has not been deleted.')}catch(e){say(e.message,true)}finally{busy=false;revoke.disabled=false}};
 }
 async function load(){
  const r=await call('list');if(!el.isConnected)return;primary=!!r.primary_owner;requireAll=!!r.require_all_mfa;staff=r.staff||[];const list=q('[data-staff-list]');
  list.innerHTML=staff.length?'<div class="grid two">'+staff.map(a=>'<article class="card" data-staff-card="'+E(a.id)+'"><strong style="overflow-wrap:anywhere">'+E(a.email)+'</strong><p>'+E(label(a.role))+(a.protected?' · Protected primary owner':a.self?' · Your account':'')+'</p><p class="ops-note">'+(a.mfa?'Authenticator verified':requiresMfa(a.role)?'Authenticator required, not verified':'Authenticator optional, not enrolled')+'</p>'+(editable(a)?editor(a):'<p class="ops-note">Access cannot be changed from this account.</p>')+'</article>').join('')+'</div>':'<p>No staff accounts found.</p>';
  list.querySelectorAll('[data-staff-card]').forEach(card=>{const a=staff.find(x=>x.id===card.dataset.staffCard);if(a)bind(card,a)});
 }
 q('[data-staff-refresh]').onclick=()=>load().catch(e=>say(e.message,true));
 q('[data-staff-search]').onsubmit=async e=>{
  e.preventDefault();if(busy)return;
  busy=true;const button=e.submitter;if(button)button.disabled=true;say('Looking up the account…');q('[data-staff-found]').innerHTML='';
  try{found=await call('lookup',{email:e.target.elements.email.value.trim()});if(!el.isConnected)return;
   const target=q('[data-staff-found]');if(!found){target.innerHTML='<p>No matching account. Ask the person to create a My Oasis account and verify their email first.</p>';say('');return}
   target.innerHTML='<article class="card" data-staff-result><strong style="overflow-wrap:anywhere">'+E(found.email)+'</strong><p>'+(found.role?E(label(found.role)):'No admin access')+'</p>'+(!found.verified?' <p>Verify the email address before assigning access.</p>':editable(found)?editor(found):'<p>This account is protected or cannot be changed by you.</p>')+'</article>';
   bind(target,found);say('');
  }catch(err){say(err.message,true)}finally{busy=false;if(button)button.disabled=false}
 };
 load().catch(e=>say(e.message,true));
}
g.OasisStaffAccess={render,roles,label};
})(window);



