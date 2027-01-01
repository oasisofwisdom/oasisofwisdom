(function(){
'use strict';const A=window.OasisAPI,status=document.getElementById('status'),tools=document.getElementById('tools'),queue=document.getElementById('queue'),form=document.getElementById('record');
const el=(tag,val)=>{const n=document.createElement(tag);if(val!=null)n.textContent=val;return n};
const rpc=(action,more={})=>A.rpc('oasis_account_deletion_admin',{p_action:action,...more},true);
const val={requested:'Requested',reviewing:'Under review',ready:'Ready for permanent removal',completed:'Completed',cancelled:'Cancelled'};
let busy=false;
function error(e){status.textContent=e?.message||'Unable to process the request.'}
function button(r,action,label,confirmText){const b=el('button',label);b.className='btn outline';b.type='button';b.onclick=async()=>{if(busy)return;if(confirmText&&!confirm(confirmText))return;const note=prompt('Enter a concise, non-sensitive review note (at least 8 characters).');if(!note||note.trim().length<8)return;busy=true;b.disabled=true;try{await rpc(action,{p_id:r.id,p_note:note.trim()});await refresh()}catch(e){error(e)}finally{busy=false;b.disabled=false}};return b}
function render(rows){queue.replaceChildren();if(!rows.length){queue.append(el('p','No account deletion requests.'));return}for(const r of rows){const card=el('article');card.className='card';card.style.margin='1rem 0';card.append(el('h3',val[r.status]||r.status),el('p','Request: '+r.id+' · '+new Date(r.requested_at).toLocaleString()),el('p','Account: '+(r.email||'Removed or unavailable')),el('p','User UUID: '+r.user_id),el('p','Source: '+(r.source==='signed_in'?'Verified signed-in account':'Verified email request')),el('p','Account exists: '+(r.account_exists?'Yes':'No')+' · Linked member: '+(r.linked_member?'Yes':'No')+' · Owned storage files: '+r.owned_files));
if(r.review_note)card.append(el('p','Review note: '+r.review_note));
const actions=el('div');actions.className='flex';
if(r.status==='requested')actions.append(button(r,'review','Start review'));
if(r.status==='reviewing')actions.append(button(r,'ready','Mark ready','Have you verified ownership, reviewed all associated information and storage, determined legitimate exceptions, and informed the requester?'));
if(r.status==='ready')actions.append(button(r,'complete','Confirm completed','Confirm only after the exact Auth user has been permanently removed, residual data reviewed, and the requester notified.'));
if(['requested','reviewing'].includes(r.status))actions.append(button(r,'cancel','Close without deletion','Close this case without deleting? Document the reason and notify the requester.'));
card.append(actions);queue.append(card)}}
async function refresh(){try{const rows=await rpc('list');render(rows);tools.hidden=false;status.textContent='Authorised · '+rows.filter(r=>['requested','reviewing','ready'].includes(r.status)).length+' open request(s)'}catch(e){tools.hidden=true;queue.replaceChildren();error(e)}}
form.onsubmit=async e=>{e.preventDefault();if(busy)return;const d=new FormData(form);if(!confirm('Have you independently verified this registered account owner and their request?'))return;busy=true;try{await rpc('record_email',{p_email:String(d.get('email')).trim(),p_note:String(d.get('note')).trim()});form.reset();await refresh()}catch(err){error(err)}finally{busy=false}};
document.getElementById('refresh').onclick=refresh;
if(!A.hasSession()){status.textContent='Sign into Full Access on the admin dashboard and verify your authenticator.';return}refresh();
})();