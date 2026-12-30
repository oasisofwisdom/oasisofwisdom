// Private staff celebration workspace; dates come from the Lagos-time database calendar.
(function(g){
'use strict';
const A=g.OasisAPI,E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])),q=(el,s)=>el.querySelector(s);
const roles=['owner','graphics','membership','records','communications'];
const can=r=>roles.includes(r);
const date=v=>new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'long',timeZone:'UTC'}).format(new Date(v+'T12:00:00Z'));
const names=x=>x.people.map(p=>p.name).join(' & ');
const label=x=>x.kind==='birthday'?'Birthday':'Wedding anniversary';
const days=x=>x.days===0?'Today':x.days===1?'Tomorrow':'In '+x.days+' days';
const initials=n=>n.trim().split(/\s+/).slice(0,2).map(y=>y[0]).join('').toUpperCase();
const partition=items=>({today:items.filter(x=>x.days===0),week:items.filter(x=>x.days>0&&x.days<=7),month:items.filter(x=>x.days>7)});
const phone=v=>{const n=String(v||'').replace(/[^+0-9]/g,'');return /^\+?\d{7,15}$/.test(n)?n:''};
const whatsapp=v=>{const p=phone(v).replace(/^\+/,'');const n=p.startsWith('0')?'234'+p.slice(1):p;return /^[1-9]\d{7,14}$/.test(n)?n:''};
function greeting(x){const title=x.kind==='birthday'?'Happy birthday!':'Happy wedding anniversary!';return {title,body:(x.kind==='birthday'?'Happy birthday, '+names(x)+'! May God bless you with joy, favour and boundless advantages in this new year.':'Happy wedding anniversary, '+names(x)+'! May God continue to bless your home, strengthen your love and fill your family with joy.')+' From Oasis of Wisdom Bible Church.'}}
function canGreet(x,access){return (access.contact&&x.people.some(p=>phone(p.phone)||whatsapp(p.whatsapp)))||(access.notice&&x.people.some(p=>p.notice_user))}
function compose(x,access,channel=null){
 const preset=greeting(x), recipients=x.people.filter(p=>p.notice_user);
 const d=g.OasisOpsUI.modal('Celebration greeting','<p><strong>'+E(names(x))+'</strong> · '+E(label(x))+' · '+E(date(x.due))+'</p><label class="field">Subject<input data-cel-title maxlength="160" value="'+E(preset.title)+'"></label><label class="field">Message<textarea data-cel-body maxlength="1400" rows="5">'+E(preset.body)+'</textarea></label><div data-cel-actions class="celebration-greeting-actions"></div><p data-cel-feedback role="status"></p>');
 const actions=q(d,'[data-cel-actions]'),feedback=q(d,'[data-cel-feedback]'),body=q(d,'[data-cel-body]'),title=q(d,'[data-cel-title]');
 const direct=x.people.map((p,i)=>'<div class="celebration-contact"><strong>'+E(p.name)+'</strong><div class="flex">'+(phone(p.phone)&&channel!=='whatsapp'?'<button type="button" class="btn outline small" data-sms="'+i+'">Open SMS draft</button>':'')+(whatsapp(p.whatsapp)&&channel!=='sms'?'<button type="button" class="btn outline small" data-wa="'+i+'">Open WhatsApp</button>':'')+'</div></div>').join('');
 actions.innerHTML=(access.contact&&channel!=='notice'?direct:'')+(access.notice&&recipients.length&&(!channel||channel==='notice')?'<div class="celebration-contact"><h3>My Oasis notice</h3>'+recipients.map(p=>'<label class="checkbox-row"><input type="checkbox" data-notice value="'+E(p.notice_user)+'" checked> '+E(p.name)+'</label>').join('')+'<button class="btn" type="button" data-preview-notice>Review notice</button><div data-notice-preview></div></div>':'');
 if(access.contact&&(!channel||channel==='sms'||channel==='whatsapp')){
  const msg=()=>{if(!body.value.trim())throw Error('Enter a greeting first.');return body.value.trim()};
  d.querySelectorAll('[data-sms]').forEach(b=>b.onclick=()=>{try{const n=phone(x.people[+b.dataset.sms].phone),apple=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);location.href='sms:'+n+(apple?'&':'?')+'body='+encodeURIComponent(msg());feedback.textContent='SMS draft opened if your device supports SMS links. Send it from your messaging app.'}catch(e){feedback.textContent=e.message}});
  d.querySelectorAll('[data-wa]').forEach(b=>b.onclick=()=>{try{const n=whatsapp(x.people[+b.dataset.wa].whatsapp);window.open('https://wa.me/'+n+'?text='+encodeURIComponent(msg()),'_blank','noopener,noreferrer');feedback.textContent='WhatsApp draft opened. Review and send it there.'}catch(e){feedback.textContent=e.message}});
 }
 const preview=q(d,'[data-preview-notice]');if(!preview)return;
 const slot=q(d,'[data-notice-preview]'),call=(action,payload)=>A.rpc('oasis_manual_message',{action,payload},true);
 let revision=0;const invalidate=()=>{revision++;slot.replaceChildren()};title.oninput=body.oninput=invalidate;d.querySelectorAll('[data-notice]').forEach(c=>c.onchange=invalidate);
 preview.onclick=async()=>{const token=++revision;slot.replaceChildren();preview.disabled=true;feedback.textContent='';try{
  const ids=[...new Set([...d.querySelectorAll('[data-notice]:checked')].map(c=>c.value))],payload={recipients:ids,title:title.value.trim(),body:body.value.trim(),notify:true,email:false,batch:crypto.randomUUID()};
  if(!ids.length||!payload.title||!payload.body)throw Error('Select a recipient and enter a subject and message.');
  const result=await call('preview',payload);if(!d.isConnected||token!==revision)return;
  slot.innerHTML='<p>'+E(result.eligible)+' eligible account(s), '+E(result.skipped)+' unavailable. Phone alerts depend on enabled devices.</p>'+(result.eligible?'<button class="btn" type="button" data-confirm-notice>Confirm &amp; send My Oasis notice</button>':'');
  const send=q(slot,'[data-confirm-notice]');if(send)send.onclick=async()=>{send.disabled=true;preview.disabled=true;try{const sent=await call('send',payload);if(!d.isConnected)return;feedback.textContent=sent.already_created?'This notice was already queued.':(sent.eligible||result.eligible)+' My Oasis notice(s) queued.';slot.replaceChildren();preview.disabled=true;title.disabled=body.disabled=true;d.querySelectorAll('[data-notice]').forEach(c=>c.disabled=true)}catch(e){if(d.isConnected){feedback.textContent=e.message;send.disabled=false;preview.disabled=false}}};
 }catch(e){if(d.isConnected)feedback.textContent=e.message}finally{if(d.isConnected)preview.disabled=false}};
}
function mount(el,{compact=false,onOpen=()=>{}}={}){
 if(!el)return;el.innerHTML='<section class="card celebration-centre"><h2>Celebration Centre</h2><p role="status">Checking today’s celebrations…</p></section>';
 const token=Symbol();el._celebration=token;
 const current=()=>el.isConnected&&el._celebration===token;
 (async()=>{try{
  const data=await A.rpc('oasis_celebration_overview',{},true);if(!current())return;
  const access=data.roles,items=data.items||[],all=partition(items),header='<div class="celebration-heading"><div><h2>Celebration Centre</h2><p>'+E(date(data.date))+' · Lagos time</p></div>'+(compact?'<button type="button" data-cel-open class="btn outline small">View all celebrations</button>':'<button type="button" data-refresh class="btn outline small">Refresh</button>')+'</div>';
  const stats='<div class="celebration-stats">'+[['Today',all.today.length],['Next 7 days',all.week.length],['Later this month',all.month.length]].map(([l,n])=>'<div><strong>'+n+'</strong><span>'+E(l)+'</span></div>').join('')+'</div>';
  el.innerHTML='<section class="card celebration-centre">'+header+stats+(!compact?'<div class="celebration-filter"><label class="field">Search celebrations<input data-cel-search type="search" placeholder="Search names"></label><label class="field">Celebration type<select data-cel-kind><option value="">All celebrations</option><option value="birthday">Birthdays</option><option value="anniversary">Wedding anniversaries</option></select></label></div>':'')+'<div data-cel-list></div><p class="celebration-note">Based on saved membership dates. Greetings require an admin to review and send them.'+(access.graphics&&!access.contact&&!access.notice?' Communications actions require an authorised communications or records role.':'')+'</p></section>';
  q(el,'[data-cel-open]')?.addEventListener('click',onOpen);q(el,'[data-refresh]')?.addEventListener('click',()=>mount(el,{compact,onOpen}));
  const wrap=q(el,'[data-cel-list]');let observer=null;
  const avatar=(p,i)=>'<span class="celebration-avatar" '+(p.has_photo?'data-portrait="'+E(p.id)+'"':'')+' aria-hidden="true">'+E(initials(p.name))+'</span>';
  const row=x=>{const id=items.indexOf(x);return '<article class="celebration-row"><div class="celebration-avatars">'+x.people.map(avatar).join('')+'</div><div class="celebration-person"><strong>'+E(names(x))+'</strong><small>'+E(label(x))+' · '+E(date(x.due))+' · '+E(days(x))+(x.kind==='anniversary'&&x.people.length===1?' · single confirmed record':'')+'</small></div><div class="celebration-row-actions">'+(access.graphics?'<button type="button" class="btn outline small" data-create="'+id+'">Create graphic</button>':'')+(access.contact&&x.people.some(p=>phone(p.phone))?'<button type="button" class="btn outline small" data-greet="'+id+'" data-channel="sms">SMS draft</button>':'')+((access.contact||access.notice)&&g.OasisSMS?'<button type="button" class="btn outline small" data-sms-centre="'+id+'">Send SMS</button>':'')+(access.contact&&x.people.some(p=>whatsapp(p.whatsapp))?'<button type="button" class="btn outline small" data-greet="'+id+'" data-channel="whatsapp">WhatsApp</button>':'')+(access.notice&&x.people.some(p=>p.notice_user)?'<button type="button" class="btn outline small" data-greet="'+id+'" data-channel="notice">My Oasis notice</button>':'')+'</div></article>'};
  const group=(title,list,limit,collapsed=false)=>{const rows=list.slice(0,limit).map(row).join(''),extra=list.length>limit?'<details class="celebration-more"><summary>Show '+(list.length-limit)+' more</summary>'+list.slice(limit).map(row).join('')+'</details>':'',content=rows+extra||'<p class="celebration-empty">None recorded.</p>';return collapsed?'<details class="celebration-month"><summary>'+E(title)+' ('+list.length+')</summary>'+content+'</details>':'<section class="celebration-group"><h3>'+E(title)+'</h3>'+content+'</section>'};
  async function loadPortrait(node){if(node.dataset.loaded)return;node.dataset.loaded='1';try{const img=await g.OasisGraphics.readPortrait(node.dataset.portrait);if(!current()||!node.isConnected||!img)return;const c=document.createElement('canvas');c.width=c.height=96;const ctx=c.getContext('2d'),n=Math.min(img.width,img.height);ctx.drawImage(img,(img.width-n)/2,(img.height-n)/2,n,n,0,0,96,96);node.replaceChildren(c)}catch{}}
  function paint(){observer?.disconnect();const term=(q(el,'[data-cel-search]')?.value||'').trim().toLowerCase(),kind=q(el,'[data-cel-kind]')?.value||'',parts=partition(items.filter(x=>(!kind||x.kind===kind)&&(!term||names(x).toLowerCase().includes(term))));
   wrap.innerHTML=group('Today',parts.today,compact?3:7)+group('Next seven days',parts.week,compact?4:7)+group('Later this month',parts.month,7,true);
   wrap.querySelectorAll('[data-create]').forEach(b=>b.onclick=()=>g.OasisGraphics.openCelebration(items[+b.dataset.create]));
   wrap.querySelectorAll('[data-sms-centre]').forEach(b=>b.onclick=()=>{const x=items[+b.dataset.smsCentre];g.OasisSMS.open({source:'members',ids:x.people.map(p=>p.id),title:label(x)+' SMS',message:greeting(x).body})});
   wrap.querySelectorAll('[data-greet]').forEach(b=>b.onclick=()=>{const x=items[+b.dataset.greet];if(canGreet(x,access))compose(x,access,b.dataset.channel)});
   if(typeof IntersectionObserver==='function'){observer=new IntersectionObserver(entries=>entries.forEach(e=>{if(e.isIntersecting){observer.unobserve(e.target);loadPortrait(e.target)}}),{rootMargin:'100px'});wrap.querySelectorAll('[data-portrait]').forEach(n=>observer.observe(n))}
   else{const lazy=()=>wrap.querySelectorAll('[data-portrait]').forEach(n=>{if(n.getClientRects().length)loadPortrait(n)});lazy();wrap.querySelectorAll('details').forEach(d=>d.addEventListener('toggle',lazy))}
  }
  q(el,'[data-cel-search]')?.addEventListener('input',paint);q(el,'[data-cel-kind]')?.addEventListener('change',paint);paint();
 }catch(e){if(current())el.innerHTML='<section class="card celebration-centre"><h2>Celebration Centre</h2><p role="status">'+E(e.message||'Could not load celebrations.')+'</p><button type="button" class="btn outline small" data-retry>Try again</button></section>';q(el,'[data-retry]')?.addEventListener('click',()=>mount(el,{compact,onOpen}))}})()
}
g.OasisCelebrations={can,mount,partition,greeting,phone,whatsapp,canGreet};
})(window);
