(function(g){
'use strict';
const A=g.OasisAPI,base='/resources/library/',categories=['Sermon notes','Teaching series','Books and publications','Bible study','Devotionals','Programme resources'];
const E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const validId=v=>/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(v||''));
const fileId=v=>/^[A-Za-z0-9_-]{10,150}$/.test(String(v||''));
const https=v=>{try{const u=new URL(v);return u.protocol==='https:'?u.href:''}catch{return ''}};
const safeDate=v=>{try{return new Date(v+'T12:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'Africa/Lagos'})}catch{return String(v||'')}};
const fmtSize=n=>n?((n/1048576).toFixed(n>=1048576?1:2)+' MB'):'PDF';
const path=id=>base+'?publication='+encodeURIComponent(id);
const memberLink=(id,save=false)=>'/member/#library&'+(save?'save_publication':'publication')+'='+encodeURIComponent(id);
const api=(a,p={})=>A.rpc('oasis_library',{p_action:a,p_data:p},true);
let cache,cacheAt=0,inflight;
async function catalog(refresh=false){
 if(!refresh&&cache&&Date.now()-cacheAt<120000)return cache;
 if(inflight)return inflight;
 inflight=A.rpc('oasis_library_catalog',{},false).then(rows=>{if(!Array.isArray(rows))throw Error('The library could not be loaded.');cache=rows.filter(x=>validId(x.id)&&fileId(x.drive_id));cacheAt=Date.now();return cache}).finally(()=>{inflight=null});return inflight;
}
function driveURL(row,kind){
 if(!fileId(row.drive_id))return '';
 const u=kind==='download'?new URL('https://drive.google.com/uc'):new URL('https://drive.google.com/file/d/'+row.drive_id+(kind==='preview'?'/preview':'/view'));
 if(kind==='download'){u.searchParams.set('export','download');u.searchParams.set('id',row.drive_id)}
 if(row.resource_key&&/^[A-Za-z0-9_-]{1,160}$/.test(row.resource_key))u.searchParams.set('resourcekey',row.resource_key);
 return u.toString();
}
function cover(row){const img=https(row.cover_url);return img?'<div class="dl-cover dl-cover-image"><img src="'+E(img)+'" alt="" loading="lazy" referrerpolicy="no-referrer"></div>':'<div class="dl-cover" aria-hidden="true"><span class="dl-cover-category">'+E(row.category)+'</span><div class="dl-cover-mark">OASIS</div><strong>'+E(row.title)+'</strong><small>'+E(row.author)+'</small></div>'}
function basic(row,{saved=false,reading=false}={}){
 return '<article class="dl-card card">'+cover(row)+'<div class="dl-card-body"><p class="dl-meta">'+E(row.category)+' · '+E(safeDate(row.publication_date))+'</p><h3><a href="'+E(path(row.id))+'">'+E(row.title)+'</a></h3><p class="dl-author">'+E(row.author)+(row.series?' · '+E(row.series):'')+'</p>'+(row.description?'<p class="dl-description">'+E(row.description)+'</p>':'')+'<p class="dl-meta">'+E(row.page_count?row.page_count+' pages · ':'')+E(fmtSize(row.file_bytes))+'</p><div class="dl-actions"><a class="btn small" href="'+E(path(row.id))+'">'+(reading?'Continue reading':'Read now')+'</a><a class="btn outline small" href="'+E(driveURL(row,'download'))+'" target="_blank" rel="noopener noreferrer">Download PDF</a>'+(!reading?'<button type="button" class="btn outline small" data-dl-save="'+E(row.id)+'" '+(saved?'disabled':'')+'>'+(saved?'Saved to My Oasis':'Save to My Oasis')+'</button>':'')+'</div></div></article>';
}
function textStatus(el,msg,error=false){if(el){el.textContent=msg;el.classList.toggle('error',error)}}
function mountPublic(host){
 if(!host)return;
 let rows=[],saved=new Set(),query='',cat='',author='',year='',series='',shown=18,detailId=new URLSearchParams(location.search).get('publication')||'';
 const qp=new URLSearchParams(location.search);query=qp.get('q')||'';
 host.innerHTML='<div data-dl-public><div class="dl-toolbar"><label>Search publications<input type="search" data-dl-search placeholder="Search topics, titles or ministers" value="'+E(query)+'"></label><label>Category<select data-dl-category><option value="">All categories</option>'+categories.map(c=>'<option>'+E(c)+'</option>').join('')+'</select></label><label>Minister / author<select data-dl-author><option value="">All authors</option></select></label><label>Series<select data-dl-series><option value="">All series</option></select></label><label>Year<select data-dl-year><option value="">All years</option></select></label></div><p data-dl-status class="dl-status" aria-live="polite">Loading library…</p><section data-dl-results></section><div class="dl-more"><button class="btn outline" type="button" data-dl-more hidden>Show more publications</button></div></div>';
 const status=host.querySelector('[data-dl-status]'),result=host.querySelector('[data-dl-results]'),toolbar=host.querySelector('.dl-toolbar'),more=host.querySelector('[data-dl-more]');
 function filters(){
  const set=(key,vals,label)=>{const el=host.querySelector('[data-dl-'+key+']');el.innerHTML='<option value="">'+label+'</option>'+[...new Set(vals.filter(Boolean))].sort().map(v=>'<option>'+E(v)+'</option>').join('')};
  set('author',rows.map(x=>x.author),'All authors');set('year',rows.map(x=>String(x.publication_date||'').slice(0,4)),'All years');set('series',rows.map(x=>x.series),'All series');
 }
 function paint(){
  if(!host.isConnected)return;
  if(detailId){
   toolbar.hidden=true;more.hidden=true;const item=rows.find(x=>x.id===detailId);
   if(!item){result.innerHTML='<div class="card"><h2>Publication unavailable</h2><p>It may have been unpublished.</p><a class="btn" href="'+base+'">Browse the library</a></div>';textStatus(status,'');return}
   const links=[['Listen to related sermon',item.audio_url],['Watch related sermon',item.video_url]].filter(x=>https(x[1]));
   result.innerHTML='<p><a class="dl-back" href="'+base+'">← Back to library</a></p><article class="card dl-reader-head"><div>'+cover(item)+'</div><div><p class="dl-meta">'+E(item.category)+' · '+E(safeDate(item.publication_date))+'</p><h2>'+E(item.title)+'</h2><p class="dl-author">'+E(item.author)+(item.series?' · '+E(item.series):'')+'</p><p>'+E(item.description||'')+'</p><div class="dl-actions"><a class="btn" target="_blank" rel="noopener noreferrer" href="'+E(driveURL(item,'download'))+'">Download PDF</a><button type="button" class="btn outline" data-dl-save="'+E(item.id)+'" '+(saved.has(item.id)?'disabled':'')+'>'+(saved.has(item.id)?'Saved to My Oasis':'Save to My Oasis')+'</button>'+links.map(([label,url])=>'<a class="btn outline" href="'+E(https(url))+'" target="_blank" rel="noopener noreferrer">'+E(label)+'</a>').join('')+'</div><p class="dl-meta">'+E(item.page_count?item.page_count+' pages · ':'')+E(fmtSize(item.file_bytes))+'</p>'+(A.hasSession()?'<a href="'+E(memberLink(item.id))+'">Manage your reading progress in My Library</a>':'')+'</div></article><section class="card dl-reader"><h3>Read publication</h3><iframe src="'+E(driveURL(item,'preview'))+'" title="'+E(item.title)+' PDF preview" loading="lazy" referrerpolicy="no-referrer" allowfullscreen></iframe><p class="dl-meta">Can’t see the PDF? <a href="'+E(driveURL(item,'view'))+'" target="_blank" rel="noopener noreferrer">Open in Google Drive</a> or use Download PDF.</p></section>';
   textStatus(status,'');return;
  }
  toolbar.hidden=false;
  const q=query.toLowerCase().trim(),matches=rows.filter(x=>(!cat||x.category===cat)&&(!author||x.author===author)&&(!series||x.series===series)&&(!year||String(x.publication_date||'').startsWith(year))&&(!q||[x.title,x.author,x.series,x.description,x.category].join(' ').toLowerCase().includes(q)));
  result.innerHTML=matches.length?'<div class="dl-grid">'+matches.slice(0,shown).map(x=>basic(x,{saved:saved.has(x.id)})).join('')+'</div>':'<div class="card dl-empty"><h2>'+(rows.length?'No matching publications':'The library is ready')+'</h2><p>'+(rows.length?'Try another title, series or filter.':'Approved sermon notes and publications will appear here as they are published.')+'</p></div>';
  more.hidden=matches.length<=shown;textStatus(status,matches.length+' publication'+(matches.length===1?'':'s')+(matches.length!==rows.length?' found':''));
 }
 for(const [key,fn] of [['search',v=>query=v],['category',v=>cat=v],['author',v=>author=v],['series',v=>series=v],['year',v=>year=v]]){
  const el=host.querySelector('[data-dl-'+key+']');el.addEventListener(key==='search'?'input':'change',e=>{fn(e.target.value);shown=18;paint()});
 }
 more.onclick=()=>{shown+=18;paint()};
 host.onclick=async e=>{const b=e.target.closest('[data-dl-save]');if(!b)return;const id=b.dataset.dlSave;if(!validId(id))return;if(!A.hasSession()){location.assign(memberLink(id,true));return}
  b.disabled=true;try{await api('save',{id});saved.add(id);b.textContent='Saved to My Oasis';textStatus(status,'Saved to your My Library.')}catch(err){b.disabled=false;textStatus(status,err.message,true)}
 };
 (async()=>{try{rows=await catalog(true);if(!host.isConnected)return;
   if(A.hasSession())try{const list=await api('saved');saved=new Set(list.map(x=>x.id));if(detailId&&rows.some(x=>x.id===detailId)){await api('opened',{id:detailId});saved.add(detailId)}}catch{/* Public reading must remain available without an approved account. */}
   if(!host.isConnected)return;filters();paint();
 }catch(err){if(!host.isConnected)return;textStatus(status,'Could not load the Digital Library. Please refresh and try again.',true);result.innerHTML='<button type="button" class="btn outline" data-dl-retry>Try again</button>';result.querySelector('[data-dl-retry]').onclick=()=>mountPublic(host)}})();
}
function mountMember(host,{approved=false,saveId='',publicationId=''}={}){
 if(!host)return;let rows=[],filter='all',query='';
 if(!approved){host.innerHTML='<div class="card"><h2>My Library</h2><p>Once your My Oasis account is approved, you can save publications and track your reading. You can already browse the public library.</p><a class="btn" href="'+base+'">Browse Digital Library</a></div>';return}
 host.innerHTML='<div class="dl-member-heading"><div><h2>My Library</h2><p>Keep your sermon notes, books and teaching series together. Opening a publication records it in your library. Save the last page you read and mark it complete when finished.</p></div><a class="btn" href="'+base+'">Browse Digital Library</a></div><p class="dl-status" data-dl-member-status aria-live="polite">Loading your library…</p><div class="dl-toolbar"><label>Find a saved publication<input type="search" data-dlm-search placeholder="Search your library"></label><label>Reading status<select data-dlm-filter><option value="all">All publications</option><option value="saved">Saved</option><option value="reading">In progress</option><option value="completed">Completed</option></select></label></div><div data-dlm-results></div>';
 const status=host.querySelector('[data-dl-member-status]'),results=host.querySelector('[data-dlm-results]');
 function paint(){
  if(!host.isConnected)return;const matches=rows.filter(x=>(filter==='all'||x.reading_state===filter)&&(!query||[x.title,x.series,x.author].join(' ').toLowerCase().includes(query.toLowerCase())));
  textStatus(status,rows.length+' saved · '+rows.filter(x=>x.reading_state==='reading').length+' in progress · '+rows.filter(x=>x.reading_state==='completed').length+' completed');
  results.innerHTML=matches.length?'<div class="dl-grid dl-member-grid">'+matches.map(x=>'<article class="card dl-card'+(x.id===publicationId?' dl-selected':'')+'">'+cover(x)+'<div class="dl-card-body"><p class="dl-meta">'+E(x.category)+' · '+E(x.reading_state==='reading'?'In progress':x.reading_state==='completed'?'Completed':'Saved')+'</p><h3>'+E(x.title)+'</h3><p class="dl-author">'+E(x.author)+'</p>'+(x.last_opened_at?'<p class="dl-meta">Last opened '+E(new Date(x.last_opened_at).toLocaleDateString('en-GB'))+'</p>':'')+'<div class="dl-actions"><a class="btn small" href="'+E(path(x.id))+'">'+(x.reading_state==='reading'?'Continue reading':'Read now')+'</a><a class="btn outline small" href="'+E(driveURL(x,'download'))+'" target="_blank" rel="noopener noreferrer">Download</a></div><form data-dlm-progress="'+E(x.id)+'" class="dl-progress"><label>Last page read'+(x.page_count?' (of '+E(x.page_count)+')':'')+'<input type="number" min="1" max="'+E(x.page_count||10000)+'" name="page" value="'+E(x.last_page||'')+'" placeholder="Page"></label><label>Status<select name="state">'+['saved','reading','completed'].map(y=>'<option value="'+y+'" '+(x.reading_state===y?'selected':'')+'>'+(y==='saved'?'Saved':y==='reading'?'In progress':'Completed')+'</option>').join('')+'</select></label><button class="btn outline small" type="submit">Save progress</button></form><button class="dl-remove" type="button" data-dlm-remove="'+E(x.id)+'">Remove from My Library</button></div></article>').join('')+'</div>':'<div class="card dl-empty"><h3>'+(rows.length?'No publications match this view':'Your library is empty')+'</h3><p>Browse the Digital Library and save a publication to start reading.</p><a class="btn outline" href="'+base+'">Explore library</a></div>';
 }
 async function refresh(){rows=await api('saved');if(host.isConnected)paint()}
 host.querySelector('[data-dlm-search]').oninput=e=>{query=e.target.value;paint()};
 host.querySelector('[data-dlm-filter]').onchange=e=>{filter=e.target.value;paint()};
 host.onsubmit=async e=>{const f=e.target.closest('[data-dlm-progress]');if(!f)return;e.preventDefault();const b=e.submitter;b.disabled=true;try{await api('progress',{id:f.dataset.dlmProgress,page:f.elements.page.value,state:f.elements.state.value});await refresh();textStatus(status,'Reading progress saved.')}catch(err){textStatus(status,err.message,true);b.disabled=false}};
 host.onclick=async e=>{const b=e.target.closest('[data-dlm-remove]');if(!b)return;b.disabled=true;try{await api('remove',{id:b.dataset.dlmRemove});await refresh();textStatus(status,'Removed from your library.')}catch(err){textStatus(status,err.message,true);b.disabled=false}};
 (async()=>{try{if(validId(saveId))await api('save',{id:saveId});await refresh();if(validId(saveId))textStatus(status,'Publication saved to your library.')}catch(err){textStatus(status,err.message,true)}})();
}
const norm=x=>String(x||'').normalize('NFKC').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
const youId=x=>{try{const u=new URL(x);return u.hostname==='youtu.be'?u.pathname.slice(1):/^(www\.|m\.)?youtube\.com$/.test(u.hostname)?u.searchParams.get('v')||u.pathname.split('/').pop():''}catch{return ''}};
function related(host,row){
 if(!host)return;const key=row?String(row.audio||'')+'|'+String(row.videoId||'')+'|'+String(row.title||''):'';
 if(host.dataset.dlKey===key)return;host.dataset.dlKey=key;host.innerHTML='';if(!row)return;
 catalog().then(items=>{if(!host.isConnected||host.dataset.dlKey!==key)return;const matches=items.filter(x=>(x.audio_url&&row.audio&&https(x.audio_url)===https(row.audio))||(x.video_url&&row.videoId&&youId(x.video_url)===row.videoId)||(x.media_title&&norm(x.media_title)===norm(row.title)));
 host.innerHTML=matches.length?matches.slice(0,3).map(x=>'<a class="btn outline small dl-related" href="'+E(path(x.id))+'" title="'+E(x.title)+'">Read sermon notes'+(matches.length>1?' · '+E(x.title):'')+'</a>').join(' '):''}).catch(()=>{if(host.isConnected&&host.dataset.dlKey===key)host.dataset.dlKey=''});
}
g.OasisDigitalLibrary={mountPublic,mountMember,related,catalog,driveURL,validId,categories,base};
})(window);
