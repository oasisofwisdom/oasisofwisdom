(function(g){
'use strict';
const base='/resources/devotionals/',A=g.OasisAPI;
const E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const Q=(el,s)=>el.querySelector(s),validDay=v=>/^\d{4}-\d{2}-\d{2}$/.test(String(v||'')),fmt=d=>validDay(d)?new Date(d+'T12:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'long',year:'numeric',timeZone:'Africa/Lagos'}):'';
const href=d=>base+(validDay(d)?'?date='+encodeURIComponent(d):'');
const rpc=(action,data={})=>A.rpc('oasis_devotional',{p_action:action,p_data:data},true);
const catalog=(day=null,before=null,query='')=>A.rpc('oasis_devotional_catalog',{p_day:validDay(day)?day:null,p_before:validDay(before)?before:null,p_query:String(query).slice(0,100)},false);
const button=(label,action,disabled=false)=>'<button type="button" class="btn outline small" data-dv-action="'+action+'" '+(disabled?'disabled':'')+'>'+E(label)+'</button>';
const paragraphs=t=>E(t||'').split(/\n\s*\n/).filter(Boolean).map(p=>'<p>'+p.replace(/\n/g,'<br>')+'</p>').join('');
const notice=(text,error=false)=>'<p class="dv-status'+(error?' error':'')+'" role="status">'+E(text)+'</p>';
const metrics=(values)=>'<div class="dv-metrics">'+values.map(([label,v])=>'<div><strong>'+E(v??0)+'</strong><span>'+E(label)+'</span></div>').join('')+'</div>';
function count(kind,id){
 if(navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true)return;try{if(localStorage.getItem('oasis-basic-analytics')==='no')return}catch{}
 if(kind==='open'){let key='oasis-devotional-open:'+id;try{if(sessionStorage.getItem(key))return;sessionStorage.setItem(key,'1')}catch{}}
 const C=g.OASIS_CONFIG||{};if(!C.supabaseUrl||!C.supabaseAnonKey)return;
 fetch(C.supabaseUrl+'/rest/v1/rpc/oasis_devotional_event',{method:'POST',headers:{apikey:C.supabaseAnonKey,'Content-Type':'application/json',...(C.supabaseAnonKey.startsWith('eyJ')?{Authorization:'Bearer '+C.supabaseAnonKey}:{})},credentials:'omit',referrerPolicy:'no-referrer',body:JSON.stringify({p_id:id,p_kind:kind}),keepalive:true}).catch(()=>{});
}
function teaserMarkup(r){
 return '<article class="dv-teaser card"><div><p class="eyebrow">Daily devotional</p><h2>'+E(r?.title||'Start your day with the Word')+'</h2><p>'+E(r?fmt(r.publish_day)+' · '+r.scripture_ref:'A new daily devotional will appear here when published.')+'</p></div><a class="btn gold" href="'+href(r?.publish_day)+'">'+(r?'Read today’s devotional':'Explore devotionals')+' →</a></article>';
}
async function mountTeaser(el){if(!el)return;el.innerHTML=teaserMarkup(null);try{const data=await catalog();if(el.isConnected)el.innerHTML=teaserMarkup(data.current)}catch{}}
function article(r,{status,member=false,approved=false,current=false}={}){
 if(!r)return '<div class="card dv-empty"><h2>No devotional published yet</h2><p>Approved devotionals will appear here as they are released each morning.</p></div>';
 const signed=approved||(g.OasisAPI?.hasSession?.()&&!member);
 return '<article class="dv-article card"><p class="eyebrow">'+(current?'Today’s devotional · ':'')+E(fmt(r.publish_day))+'</p><h1>'+E(r.title)+'</h1><div class="dv-scripture"><span>Scripture</span><strong>'+E(r.scripture_ref)+'</strong>'+paragraphs(r.scripture_text)+'</div><div class="dv-body">'+paragraphs(r.message)+'</div><section class="dv-prayer"><h2>Prayer point</h2>'+paragraphs(r.prayer)+'</section>'+(r.declaration?'<section class="dv-declaration"><h2>Daily declaration</h2>'+paragraphs(r.declaration)+'</section>':'')+(r.further_reading?'<div class="dv-further"><strong>Further reading:</strong> '+E(r.further_reading)+'</div>':'')+(r.source_book||r.source_author?'<p class="dv-source">Based on '+E(r.source_book||'the original prayer points')+(r.source_author?' by '+E(r.source_author):'')+(r.source_point?' · Prayer point '+E(r.source_point):'')+'</p>':'')+
 '<div class="dv-actions">'+(signed?button(status?.read_at?'Read ✓':'Mark as read','read',!!status?.read_at)+button(status?.saved_at?'Remove from saved':'Save to My Oasis',status?.saved_at?'unsave':'save'):(!member?'<a class="btn outline small" href="/member/#devotional&date='+E(r.publish_day)+'">Sign in to save or mark as read</a>':''))+button('Share devotional','share')+'</div><p data-dv-message class="dv-status" role="status"></p></article>';
}
function archiveRows(rows,member=false,progress=new Map()){
 return rows.length?rows.map(r=>{const state=progress.get(r.id);return '<article class="dv-list-item"><div><small>'+E(fmt(r.publish_day))+'</small><h3>'+E(r.title)+'</h3><p>'+E(r.scripture_ref)+(state?.read_at?' · Read':'')+(state?.saved_at?' · Saved':'')+'</p></div><a class="btn outline small" href="'+href(r.publish_day)+'" '+(member?'data-dv-date="'+E(r.publish_day)+'"':'')+'>Read</a></article>'}).join(''):'<p class="dv-status">No devotionals match this list yet.</p>';
}
function archiveGroups(rows){
 const sorted=[...rows].sort((a,b)=>String(b.publish_day||'').localeCompare(String(a.publish_day||''))),groups=new Map();
 for(const r of sorted.slice(7)){const key=validDay(r.publish_day)?r.publish_day.slice(0,7):'unknown';if(!groups.has(key))groups.set(key,[]);groups.get(key).push(r)}
 return {recent:sorted.slice(0,7),groups:[...groups]};
}
function monthTitle(key){return key==='unknown'?'Date unavailable':new Intl.DateTimeFormat('en-GB',{month:'long',year:'numeric',timeZone:'Africa/Lagos'}).format(new Date(key+'-15T12:00:00Z'))}
function bindArticle(el,r,refresh,approved){if(!r)return;const actionHost=Q(el,'.dv-actions');if(!actionHost)return;actionHost.onclick=async e=>{const b=e.target.closest('[data-dv-action]');if(!b)return;const action=b.dataset.dvAction,msg=Q(el,'[data-dv-message]');b.disabled=true;try{
 if(action==='share'){const url=location.origin+href(r.publish_day);if(navigator.share){try{await navigator.share({title:r.title,url})}catch(e){if(e.name==='AbortError')return;throw e}}else if(navigator.clipboard){await navigator.clipboard.writeText(url);msg.textContent='Link copied.'}else{msg.textContent=url;return}count('share',r.id);return}
 if(!approved&&!A.hasSession()){location.assign('/member/#devotional&date='+r.publish_day);return}await rpc(action,{id:r.id});await refresh();
 }catch(e){msg.textContent=e.message||'Please try again.'}finally{b.disabled=false}}}
async function mount(el,{member=false,approved=false,day=null}={}){
 if(!el)return;let data,personal={enabled:true,items:[]},query='',before=null,rows=[],selected=validDay(day)?day:(!member?new URLSearchParams(location.search).get('date'):null),filter='all',token=0;
 el.innerHTML='<div class="dv-reader"><div data-dv-today></div><div data-dv-reader></div><section class="dv-archive card"><div class="dv-archive-head"><h2>Devotional archive</h2><label>Search by title or scripture<input type="search" data-dv-search maxlength="100" placeholder="Search devotionals"></label></div>'+(member&&approved?'<div class="dv-actions"><button type="button" class="btn small" data-dv-filter="all">All</button><button type="button" class="btn outline small" data-dv-filter="saved">Saved</button><button type="button" class="btn outline small" data-dv-filter="read">Read</button></div>':'')+'<h3>Latest devotionals</h3><div data-dv-list></div><details class="dv-older" data-dv-older hidden><summary><strong>Earlier devotionals</strong> <span data-dv-older-count></span></summary><div data-dv-months></div><button type="button" class="btn outline small" data-dv-more hidden>Load older devotionals</button></details></section>'+(member&&approved?'<div class="card dv-prefs" data-dv-preferences></div>':'')+'</div>';
 const reader=Q(el,'[data-dv-reader]'),list=Q(el,'[data-dv-list]'),more=Q(el,'[data-dv-more]'),search=Q(el,'[data-dv-search]'),summary=Q(el,'[data-dv-today]'),older=Q(el,'[data-dv-older]'),months=Q(el,'[data-dv-months]'),olderCount=Q(el,'[data-dv-older-count]');
 function progress(){return new Map(personal.items.map(x=>[x.id,x]))}
 function paintList(){
  const map=progress(),shown=filter==='all'?rows:personal.items.filter(x=>!!x[filter==='saved'?'saved_at':'read_at']&&(!query||[x.title,x.scripture_ref].join(' ').toLowerCase().includes(query.toLowerCase())));
  const openMonths=new Set([...months.querySelectorAll('details[open]')].map(x=>x.dataset.dvMonth));
  const grouped=archiveGroups(shown),remaining=shown.length-grouped.recent.length;
  list.innerHTML=archiveRows(grouped.recent,member,map);more.hidden=filter!=='all'||!data?.more;
  older.hidden=!remaining&&more.hidden;olderCount.textContent=remaining?'('+remaining+(more.hidden?' loaded':' loaded; more available')+')':'(more available)';
  months.innerHTML=grouped.groups.map(([key,items])=>'<details class="dv-month" data-dv-month="'+E(key)+'" '+(openMonths.has(key)?'open':'')+'><summary>'+E(monthTitle(key))+' ('+items.length+')</summary>'+archiveRows(items,member,map)+'</details>').join('');
  el.querySelectorAll('[data-dv-filter]').forEach(b=>b.classList.toggle('outline',b.dataset.dvFilter!==filter));
 }
 async function refreshPersonal(){if(approved||(!member&&A.hasSession?.())){try{personal=await rpc('member')}catch{personal={enabled:true,items:[]}}}}
 async function renderReader(){const r=data.selected;const pr=progress();summary.innerHTML=(r&&r.publish_day!==data.today?'<p class="dv-status">'+(data.current?'<a href="'+href(data.today)+'" '+(member?'data-dv-date="'+data.today+'"':'')+'>Read today’s devotional →</a>':'Showing the latest available devotional.')+'</p>':'')+(member&&approved?metrics([['Devotionals read',personal.items.filter(x=>x.read_at).length],['Saved',personal.items.filter(x=>x.saved_at).length]]):'');
 reader.innerHTML=article(r,{member,approved,status:r&&pr.get(r.id),current:r?.publish_day===data.today});if(r)count('open',r.id);
 bindArticle(reader,r,async()=>{await refreshPersonal();renderReader();paintList()},approved);
 if(member&&approved){const prefs=Q(el,'[data-dv-preferences]');prefs.innerHTML='<h3>Daily devotional notifications</h3><p>Receive a My Oasis notification at 5:00 am Nigerian time on days with a devotional. Phone alerts require device notifications to be enabled.</p><label class="dv-check"><input type="checkbox" data-dv-opt '+(personal.enabled?'checked':'')+'> Send me daily devotional reminders</label><p data-dv-pref-msg role="status"></p>';Q(prefs,'input').onchange=async e=>{const b=e.target;b.disabled=true;try{await rpc('preferences',{enabled:b.checked});personal.enabled=b.checked;Q(prefs,'[data-dv-pref-msg]').textContent='Preference saved.'}catch(err){b.checked=!b.checked;Q(prefs,'[data-dv-pref-msg]').textContent=err.message}finally{b.disabled=false}}}
 }
 async function load(reset=true){const generation=++token;if(reset){before=null;rows=[];older.open=!!query;reader.innerHTML=notice('Loading devotional…')}try{const next=await catalog(selected,before,query);if(token!==generation||!el.isConnected)return;data=next;rows=[...rows,...next.archive];before=rows.at(-1)?.publish_day||null;if(reset){await refreshPersonal();if(token!==generation||!el.isConnected)return;await renderReader()}paintList()}catch(e){if(token===generation&&el.isConnected)reader.innerHTML=notice('Could not load devotionals. Please refresh to try again.',true)}}
 let timer;search.oninput=()=>{clearTimeout(timer);timer=setTimeout(()=>{query=search.value;filter='all';load()},250)};more.onclick=async()=>{more.disabled=true;try{await load(false)}finally{more.disabled=false}};
 el.addEventListener('click',e=>{const a=e.target.closest('[data-dv-date]'),b=e.target.closest('[data-dv-filter]');if(a&&validDay(a.dataset.dvDate)){e.preventDefault();selected=a.dataset.dvDate;load();reader.scrollIntoView({block:'start'})}else if(b){filter=b.dataset.dvFilter;paintList()}});
 await load();
}
function reportMarkup(r){return metrics([['Devotional opens',r.opens],['Marked as read',r.reads],['Saved',r.saves],['Shares / copied links',r.shares],['Active readers',r.active_readers],['Repeat readers',r.repeat_readers]])+'<h3>Most read devotionals</h3><div class="dv-table"><table><thead><tr><th>Devotional</th><th>Opens</th><th>Reads</th><th>Saves</th><th>Shares</th></tr></thead><tbody>'+((r.top||[]).map(x=>'<tr><td>'+E(x.title)+'<br><small>'+E(fmt(x.publish_day))+'</small></td><td>'+E(x.opens)+'</td><td>'+E(x.reads)+'</td><td>'+E(x.saves)+'</td><td>'+E(x.shares)+'</td></tr>').join('')||'<tr><td colspan="5">No devotional activity yet.</td></tr>')+'</tbody></table></div><details><summary>Daily reading trend</summary><div class="dv-table"><table><thead><tr><th>Date</th><th>Opens</th><th>Reads</th></tr></thead><tbody>'+((r.daily||[]).slice().reverse().map(x=>'<tr><td>'+E(fmt(x.day))+'</td><td>'+E(x.opens)+'</td><td>'+E(x.reads)+'</td></tr>').join(''))+'</tbody></table></div></details><p class="dv-status">Opens and sharing actions are aggregate counts; marked-as-read and saved entries are based on member actions, not estimated reading time. Repeat readers marked devotionals read on more than one day.</p>'}
g.OasisDevotional={base,href,fmt,E,rpc,catalog,mountTeaser,mount,article,reportMarkup,metrics,archiveGroups};
})(window);
