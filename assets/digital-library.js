(function(){const ROWS=[["Song of Solomon","SOL",8],["1 Thessalonians","1TH",5],["2 Thessalonians","2TH",3],["1 Corinthians","1CO",16],["2 Corinthians","2CO",13],["1 Chronicles","1CH",29],["2 Chronicles","2CH",36],["Ecclesiastes","ECC",12],["Lamentations","LAM",5],["Deuteronomy","DEU",34],["Philippians","PHI",4],["Colossians","COL",4],["Revelation","REV",22],["Leviticus","LEV",27],["Zephaniah","ZEP",3],["Zechariah","ZEC",14],["Galatians","GAL",6],["Ephesians","EPH",6],["1 Timothy","1TI",6],["2 Timothy","2TI",4],["1 Samuel","1SA",31],["2 Samuel","2SA",24],["Nehemiah","NEH",13],["Proverbs","PRO",31],["Jeremiah","JER",52],["Habakkuk","HAB",3],["Philemon","PHM",1],["Genesis","GEN",50],["Numbers","NUM",36],["1 Kings","1KI",22],["2 Kings","2KI",25],["Ezekiel","EZE",48],["Obadiah","OBA",1],["Malachi","MAL",4],["Matthew","MAT",28],["1 Thess","1TH",5],["2 Thess","2TH",3],["Hebrews","HEB",13],["1 Peter","1PE",5],["2 Peter","2PE",3],["Exodus","EXO",40],["Joshua","JOS",24],["Judges","JDG",21],["Esther","EST",10],["Psalms","PSA",150],["Isaiah","ISA",66],["Daniel","DAN",12],["Haggai","HAG",2],["Romans","ROM",16],["Philem","PHM",1],["1 John","1JO",5],["2 John","2JO",1],["3 John","3JO",1],["1 Sam","1SA",31],["2 Sam","2SA",24],["1 Kgs","1KI",22],["2 Kgs","2KI",25],["1 Chr","1CH",29],["2 Chr","2CH",36],["Psalm","PSA",150],["Hosea","HOS",14],["Jonah","JON",4],["Micah","MIC",7],["Nahum","NAH",3],["1 Cor","1CO",16],["2 Cor","2CO",13],["1 Tim","1TI",6],["2 Tim","2TI",4],["Titus","TIT",3],["James","JAM",5],["1 Pet","1PE",5],["2 Pet","2PE",3],["Exod","EXO",40],["Deut","DEU",34],["Josh","JOS",24],["Judg","JDG",21],["Ruth","RUT",4],["Ezra","EZR",10],["Prov","PRO",31],["Eccl","ECC",12],["Joel","JOE",3],["Amos","AMO",9],["Obad","OBA",1],["Zeph","ZEP",3],["Zech","ZEC",14],["Matt","MAT",28],["Mark","MAR",16],["Luke","LUK",24],["John","JOH",21],["Acts","ACT",28],["1 Jn","1JO",5],["2 Jn","2JO",1],["3 Jn","3JO",1],["Jude","JUD",1],["Gen","GEN",50],["GEN","GEN",50],["EXO","EXO",40],["Lev","LEV",27],["LEV","LEV",27],["Num","NUM",36],["NUM","NUM",36],["DEU","DEU",34],["JOS","JOS",24],["JDG","JDG",21],["RUT","RUT",4],["1SA","1SA",31],["2SA","2SA",24],["1KI","1KI",22],["2KI","2KI",25],["1CH","1CH",29],["2CH","2CH",36],["EZR","EZR",10],["NEH","NEH",13],["Neh","NEH",13],["Est","EST",10],["EST","EST",10],["JOB","JOB",42],["Job","JOB",42],["Psa","PSA",150],["PSA","PSA",150],["PRO","PRO",31],["ECC","ECC",12],["SOL","SOL",8],["Isa","ISA",66],["ISA","ISA",66],["Jer","JER",52],["JER","JER",52],["Lam","LAM",5],["LAM","LAM",5],["EZE","EZE",48],["Dan","DAN",12],["DAN","DAN",12],["Hos","HOS",14],["HOS","HOS",14],["JOE","JOE",3],["AMO","AMO",9],["OBA","OBA",1],["JON","JON",4],["MIC","MIC",7],["Mic","MIC",7],["NAH","NAH",3],["Nah","NAH",3],["HAB","HAB",3],["Hab","HAB",3],["ZEP","ZEP",3],["HAG","HAG",2],["Hag","HAG",2],["ZEC","ZEC",14],["Mal","MAL",4],["MAL","MAL",4],["MAT","MAT",28],["MAR","MAR",16],["LUK","LUK",24],["JOH","JOH",21],["ACT","ACT",28],["ROM","ROM",16],["Rom","ROM",16],["1CO","1CO",16],["2CO","2CO",13],["GAL","GAL",6],["Gal","GAL",6],["EPH","EPH",6],["Eph","EPH",6],["PHI","PHI",4],["COL","COL",4],["Col","COL",4],["1TH","1TH",5],["2TH","2TH",3],["1TI","1TI",6],["2TI","2TI",4],["TIT","TIT",3],["Tit","TIT",3],["PHM","PHM",1],["HEB","HEB",13],["Heb","HEB",13],["JAM","JAM",5],["1PE","1PE",5],["2PE","2PE",3],["1JO","1JO",5],["2JO","2JO",1],["3JO","3JO",1],["JUD","JUD",1],["REV","REV",22],["Rev","REV",22],["Ex","EXO",40],["Ps","PSA",150],["Pr","PRO",31],["Mt","MAT",28],["Lk","LUK",24]];
const escapeName=s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&').replace(/\s+/g,'\\s+');
const names=Object.fromEntries(ROWS.map(([name,book,chapters])=>[name.toLowerCase().replace(/\s+/g,' '),{book,chapters}]));
const pattern=new RegExp('(^|[^\\p{L}\\p{N}])('+ROWS.map(x=>escapeName(x[0])).join('|')+')\\.?\\s+(\\d{1,3})(?::(\\d{1,3})(?:[–—-](\\d{1,3}))?)?(?![\\p{L}\\p{N}:])','giu');
function scriptureRefs(text){const out=[];for(const m of String(text||'').matchAll(pattern)){const b=names[m[2].toLowerCase().replace(/\s+/g,' ')],chapter=Number(m[3]);if(!b||chapter<1||chapter>b.chapters||m[4]==='0')continue;out.push({start:m.index+m[1].length,end:m.index+m[0].length,label:m[0].slice(m[1].length),book:b.book,chapter,verse:m[4]||'',last:m[5]||''})}return out}
function linkText(value,open){const text=String(value||''),frag=document.createDocumentFragment();let at=0;for(const r of scriptureRefs(text)){frag.append(document.createTextNode(text.slice(at,r.start)));const a=document.createElement('a');a.textContent=r.label;a.className='scripture-link';a.href='/bible/?book='+encodeURIComponent(r.book)+'&chapter='+r.chapter+(r.verse?'#'+r.book+'-'+r.chapter+'-'+r.verse:'');if(open)a.addEventListener('click',e=>{e.preventDefault();open(r)});frag.append(a);at=r.end}frag.append(document.createTextNode(text.slice(at)));return frag}
function linkWithin(root,selector){root.querySelectorAll(selector).forEach(el=>{const walker=document.createTreeWalker(el,NodeFilter.SHOW_TEXT);const nodes=[];while(walker.nextNode())if(!walker.currentNode.parentElement.closest('a,button,textarea,input,script,style'))nodes.push(walker.currentNode);for(const n of nodes)if(scriptureRefs(n.nodeValue).length)n.replaceWith(linkText(n.nodeValue))})}
window.OasisScripture={refs:scriptureRefs,linkText,linkWithin};})();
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
const shareButton=row=>'<button type="button" class="btn outline small" data-dl-share="'+E(row.id)+'">Share reading link</button>';
async function sharePublication(id,title){
 if(!validId(id))return;
 const url=new URL(path(id),location.origin).href;
 try{if(navigator.share){await navigator.share({title:title||'Oasis Digital Library',url});return}await navigator.clipboard.writeText(url);return 'Reading link copied.'}catch(e){if(e?.name==='AbortError')return;window.prompt('Copy this reading link:',url)}
}
const memberLink=(id,save=false)=>'/member/#library&'+(save?'save_publication':'publication')+'='+encodeURIComponent(id);
const api=(a,p={})=>A.rpc('oasis_library',{p_action:a,p_data:p},true);
let cache,cacheAt=0,inflight;
async function catalog(refresh=false){
 if(!refresh&&cache&&Date.now()-cacheAt<120000)return cache;
 if(inflight)return inflight;
 inflight=A.rpc('oasis_library_catalog',{},false).then(rows=>{if(!Array.isArray(rows))throw Error('The library could not be loaded.');cache=rows.filter(x=>validId(x.id)&&fileId(x.drive_id));cacheAt=Date.now();return cache}).finally(()=>{inflight=null});return inflight;
}
const bundledPDF=row=>row.drive_id==='1AevoFh28GBa5VRWdwWfPw1YVa9g4h4ij'?'/assets/publications/510-prophetic-prayer-points.pdf':'';
function driveURL(row,kind){
 if(bundledPDF(row))return bundledPDF(row);
 if(!fileId(row.drive_id))return '';
 const u=kind==='download'?new URL('https://drive.google.com/uc'):new URL('https://drive.google.com/file/d/'+row.drive_id+(kind==='preview'?'/preview':'/view'));
 if(kind==='download'){u.searchParams.set('export','download');u.searchParams.set('id',row.drive_id)}
 if(row.resource_key&&/^[A-Za-z0-9_-]{1,160}$/.test(row.resource_key))u.searchParams.set('resourcekey',row.resource_key);
 return u.toString();
}
function cover(row){const img=https(row.cover_url);return img?'<div class="dl-cover dl-cover-image"><img src="'+E(img)+'" alt="" loading="lazy" referrerpolicy="no-referrer"></div>':'<div class="dl-cover" aria-hidden="true"><span class="dl-cover-category">'+E(row.category)+'</span><div class="dl-cover-mark">OASIS</div><strong>'+E(row.title)+'</strong><small>'+E(row.author)+'</small></div>'}
function basic(row,{saved=false,reading=false}={}){
 return '<article class="dl-card card">'+cover(row)+'<div class="dl-card-body"><p class="dl-meta">'+E(row.category)+' · '+E(safeDate(row.publication_date))+'</p><h3><a href="'+E(path(row.id))+'">'+E(row.title)+'</a></h3><p class="dl-author">'+E(row.author)+(row.series?' · '+E(row.series):'')+'</p>'+(row.description?'<p class="dl-description">'+E(row.description)+'</p>':'')+'<p class="dl-meta">'+E(row.page_count?row.page_count+' pages · ':'')+E(fmtSize(row.file_bytes))+'</p><div class="dl-actions"><a class="btn small" href="'+E(path(row.id))+'">'+(reading?'Continue reading':'Read now')+'</a>'+shareButton(row)+'<a class="btn outline small" data-dl-download="'+E(row.id)+'" href="'+E(driveURL(row,'download'))+'" target="_blank" rel="noopener noreferrer">Download PDF</a>'+(!reading?'<button type="button" class="btn outline small" data-dl-save="'+E(row.id)+'" '+(saved?'disabled':'')+'>'+(saved?'Saved to My Oasis':'Save to My Oasis')+'</button>':'')+'</div></div></article>';
}
function textStatus(el,msg,error=false){if(el){el.textContent=msg;el.classList.toggle('error',error)}}

/* Direct, anonymous counts. No account token, personal details or identifiers are sent. */
function libraryCount(kind,id=''){
 if(!['catalog','open','engaged','download','save','complete','page_turn'].includes(kind)||kind!=='catalog'&&!validId(id))return Promise.resolve(false);
 try{if(typeof navigator!=='undefined'&&(navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true)||typeof localStorage!=='undefined'&&localStorage.getItem('oasis-basic-analytics')==='no')return Promise.resolve(false)}catch{}
 const C=g.OASIS_CONFIG||{},url=String(C.supabaseUrl||'').replace(/\/$/,'');if(!/^https:\/\/[a-z0-9-]+\.supabase\.co$/i.test(url)||!C.supabaseAnonKey||typeof fetch!=='function')return Promise.resolve(false);
 const headers={apikey:C.supabaseAnonKey,'Content-Type':'application/json'};if(C.supabaseAnonKey.startsWith('eyJ'))headers.Authorization='Bearer '+C.supabaseAnonKey;
 return fetch(url+'/rest/v1/rpc/oasis_library_count',{method:'POST',headers,body:JSON.stringify({p_kind:kind,p_id:id}),keepalive:true,credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'}).then(r=>r.ok).catch(()=>false);
}
let lastLibraryVisit='',lastLibraryVisitAt=0;
function libraryVisit(kind,id=''){const key=kind+'|'+id,now=Date.now();if(key===lastLibraryVisit&&now-lastLibraryVisitAt<3000)return;lastLibraryVisit=key;lastLibraryVisitAt=now;libraryCount(kind,id)}
let readerConfigPromise;
function readerConfig(){if(!readerConfigPromise)readerConfigPromise=A.rpc('oasis_library_reader_config',{},false).then(v=>typeof v==='string'?v:'').catch(()=> '');return readerConfigPromise}
function readerMarkup(item,saved,reading){
 const links=[['Listen to sermon',item.audio_url],['Watch sermon',item.video_url]].filter(x=>https(x[1]));
 const download=E(driveURL(item,'download')),original=E(driveURL(item,'view'));
 return '<article class="dl-reading-shell dl-book-reader" data-dl-reading><div class="dl-book-top"><a href="'+base+'">← Library</a><span>Oasis Digital Library</span><a class="dl-book-download" data-dl-download="'+E(item.id)+'" href="'+download+'" target="_blank" rel="noopener noreferrer">Download PDF</a></div><header class="dl-reading-header"><p class="dl-meta">'+E(item.category)+(item.series?' · '+E(item.series):'')+'</p><h1>'+E(item.title)+'</h1><div class="dl-book-meta"><p class="dl-reading-byline">'+E(item.author)+'</p>'+shareButton(item)+'<button type="button" class="btn outline small" data-dl-save="'+E(item.id)+'" '+(saved?'disabled':'')+'>'+(saved?'Saved to My Oasis':'Save to My Oasis')+'</button></div></header>'+
 '<section class="dl-reading-view" aria-label="Publication reader"><div class="dl-book-toolbar"><div class="dl-native-controls" data-dl-native-controls hidden><div class="dl-page-navigation"><button class="dl-control" type="button" data-dl-prev>← Previous</button><label class="dl-page-number">Page <input data-dl-page type="number" min="1" inputmode="numeric" value="1" aria-label="Page number"><span data-dl-page-total></span></label><button class="dl-control" type="button" data-dl-next>Next →</button></div><label class="dl-book-zoom">Zoom <select class="dl-control" data-dl-zoom><option value="1">Fit width</option><option value="1.25">125%</option><option value="1.5">150%</option><option value="2">200%</option></select></label></div><a class="dl-original" href="'+original+'" target="_blank" rel="noopener noreferrer">Open original PDF ↗</a><p data-dl-reader-message role="status">Preparing your book…</p></div><div class="dl-reading-paper" data-dl-paper><iframe data-src="'+E(driveURL(item,'preview'))+'" title="'+E(item.title)+' PDF document" hidden referrerpolicy="no-referrer" allowfullscreen></iframe><div class="dl-native-page" data-dl-native hidden aria-label="PDF page"><div class="dl-canvas-sheet" data-dl-sheet><canvas data-dl-canvas aria-hidden="true"></canvas><div data-dl-text class="dl-text-layer" aria-hidden="true"></div></div><div class="dl-screen-reader" data-dl-accessible></div></div></div><div class="dl-book-bottom" data-dl-bottom hidden><button class="dl-control" type="button" data-dl-bottom-prev>← Previous page</button><span data-dl-bottom-page></span><button class="dl-control" type="button" data-dl-bottom-next>Next page →</button></div></section>'+
 '<section class="dl-reading-info"><details'+(item.description?'':' hidden')+'><summary>About this publication</summary><p>'+E(item.description||'')+'</p></details><div class="dl-reading-actions">'+links.map(([label,url])=>'<a class="btn outline" href="'+E(https(url))+'" target="_blank" rel="noopener noreferrer">'+E(label)+'</a>').join('')+(reading?'<button type="button" class="btn outline" data-dl-complete>Mark as completed</button><a class="btn outline" href="'+E(memberLink(item.id))+'">My reading progress</a>':'')+'</div></section></article>';
}
function bindReader(result,item,reading){
 const shell=result.querySelector('[data-dl-reading]');if(!shell||!shell.querySelector)return;
 const q=s=>shell.querySelector(s),view=q('.dl-reading-view'),paper=q('[data-dl-paper]'),native=q('[data-dl-native]'),controls=q('[data-dl-native-controls]'),msg=q('[data-dl-reader-message]'),frame=paper.querySelector('iframe'),bottom=q('[data-dl-bottom]');
 let pdf=null,loadingTask=null,renderTask=null,textTask=null,renderEpoch=0,zoom=1,page=Math.max(1,Number(new URLSearchParams((location.hash||'').slice(1)).get('page'))||Number(reading?.last_page)||1),shownPage=0,ready=false,completed=reading?.reading_state==='completed',disposed=false,progressTimer,resizeTimer,elapsed=0,engaged=false,visibilityTick=Date.now(),observer,lastWidth=0;
 const signal=new AbortController(),opts={signal:signal.signal};
 const say=t=>{msg.textContent=t};
 document.addEventListener('keydown',e=>{if(!ready||e.target.tagName==='INPUT'||e.target.tagName==='BUTTON'||e.target.tagName==='A'||e.target.tagName==='SELECT'||e.target.isContentEditable)return;if(e.key==='ArrowLeft'&&page>1){e.preventDefault();go(page-1)}if(e.key==='ArrowRight'&&page<pdf.numPages){e.preventDefault();go(page+1)}},opts);
 function updateControls(){
  q('[data-dl-page]').value=page;q('[data-dl-page]').max=pdf.numPages;q('[data-dl-page-total]').textContent='of '+pdf.numPages;q('[data-dl-prev]').disabled=page===1;q('[data-dl-next]').disabled=page===pdf.numPages;q('[data-dl-bottom-prev]').disabled=page===1;q('[data-dl-bottom-next]').disabled=page===pdf.numPages;q('[data-dl-bottom-page]').textContent=page+' / '+pdf.numPages;
 }
 function savePage(){
  if(!reading||completed)return;
  clearTimeout(progressTimer);const n=page;progressTimer=setTimeout(()=>{api('progress',{id:item.id,page:n,state:'reading'}).then(()=>{if(ready&&page===n&&!completed)say('Page '+n+' of '+pdf.numPages+' · Reading progress saved.')}).catch(()=>{if(ready&&page===n)say('Page '+n+' of '+pdf.numPages+' · Save your page in My Oasis.')})},700)
 }
 async function draw(pageChanged=false){
  if(!pdf||disposed)return;const epoch=++renderEpoch;if(renderTask)try{renderTask.cancel()}catch{}if(textTask)try{textTask.cancel()}catch{}updateControls();say('Loading page '+page+'…');const current=page;
  try{
   const docPage=await pdf.getPage(current);if(disposed||epoch!==renderEpoch)return;
   const natural=docPage.getViewport({scale:1}),width=Math.min(850,Math.max(180,native.clientWidth-20)),fit=width/natural.width;
   const vp=docPage.getViewport({scale:Math.max(.2,fit*zoom)}),pixel=Math.min(window.devicePixelRatio||1,2,Math.sqrt(9000000/Math.max(1,vp.width*vp.height)));
   const canvas=q('[data-dl-canvas]'),sheet=q('[data-dl-sheet]'),textLayer=q('[data-dl-text]');
   const next=document.createElement('canvas');next.setAttribute('aria-hidden','true');next.dataset.dlCanvas='';next.width=Math.ceil(vp.width*pixel);next.height=Math.ceil(vp.height*pixel);next.style.width=vp.width+'px';next.style.height=vp.height+'px';
   renderTask=docPage.render({canvas:next,canvasContext:next.getContext('2d'),viewport:vp,transform:pixel===1?null:[pixel,0,0,pixel,0,0]});
   await renderTask.promise;if(disposed||epoch!==renderEpoch)return;
   sheet.style.width=vp.width+'px';sheet.style.height=vp.height+'px';canvas.replaceWith(next);textLayer.innerHTML='';textLayer.style.setProperty('--scale-factor',vp.scale);textLayer.style.setProperty('--total-scale-factor',vp.scale);textLayer.style.width=vp.width+'px';textLayer.style.height=vp.height+'px';
   try{const contents=await docPage.getTextContent();if(disposed||epoch!==renderEpoch)return;const text=contents.items.filter(x=>typeof x.str==='string').map(x=>x.str+(x.hasEOL?'\n':' ')).join('');q('[data-dl-accessible]').textContent='Page '+current+' of '+pdf.numPages+'. '+text; const existing=view.querySelector('[data-oasis-pdf-refs]');existing?.remove();const refs=[...new Map(window.OasisScripture.refs(text).map(x=>[x.book+':'+x.chapter+':'+x.verse,x])).values()];if(refs.length){const panel=document.createElement('div');panel.dataset.oasisPdfRefs='';panel.className='card';panel.style.cssText='margin:14px 0;padding:16px';const title=document.createElement('strong');title.textContent='Scripture references on this page';panel.append(title);for(const ref of refs){const a=document.createElement('a');a.className='btn outline small';a.href='/bible/?book='+encodeURIComponent(ref.book)+'&chapter='+ref.chapter+(ref.verse?'#'+ref.book+'-'+ref.chapter+'-'+ref.verse:'');a.textContent=ref.label;a.style.margin='8px 8px 0 0';panel.append(a)}native.after(panel)} if(g.OasisPdfModule?.TextLayer){textTask=new g.OasisPdfModule.TextLayer({textContentSource:contents,container:textLayer,viewport:vp});await textTask.render()}}catch{}
   if(disposed||epoch!==renderEpoch)return;
   if(shownPage!==current){if(shownPage!==0||pageChanged)libraryCount('page_turn',item.id);shownPage=current;try{history.replaceState(null,'',location.pathname+location.search+'#page='+current)}catch{}savePage();native.scrollLeft=0;if(pageChanged)view.scrollIntoView({block:'start',behavior:'instant'})}
   say('Page '+current+' of '+pdf.numPages);
  }catch(e){if(disposed||epoch!==renderEpoch||e?.name==='RenderingCancelledException')return;useFallback('This page could not be displayed. You can still read it in the Google preview.')}
 }
 function queueResize(){clearTimeout(resizeTimer);resizeTimer=setTimeout(()=>draw(),150)}
 function go(n){if(!ready||!Number.isFinite(n))return;page=Math.min(pdf.numPages,Math.max(1,Math.round(n)));draw(true)}
 function useFallback(message){
  ready=false;renderEpoch++;if(renderTask)try{renderTask.cancel()}catch{}if(textTask)try{textTask.cancel()}catch{}if(loadingTask)try{loadingTask.destroy().catch(()=>{})}catch{}pdf=null;loadingTask=null;
  controls.hidden=native.hidden=bottom.hidden=true;frame.src=frame.dataset.src;frame.hidden=false;paper.classList.add('dl-preview-fallback');say(message||'The original PDF is available. Open it separately for a full-page view.'); 
 }
 q('[data-dl-prev]').onclick=()=>go(page-1);q('[data-dl-next]').onclick=()=>go(page+1);q('[data-dl-page]').onchange=e=>go(Number(e.target.value));
 q('[data-dl-bottom-prev]').onclick=()=>go(page-1);q('[data-dl-bottom-next]').onclick=()=>go(page+1);q('[data-dl-zoom]').onchange=e=>{zoom=Number(e.target.value)||1;draw()};
 const complete=q('[data-dl-complete]');if(complete){if(completed){complete.textContent='Completed';complete.disabled=true}complete.onclick=async()=>{try{complete.disabled=true;await api('progress',{id:item.id,page:ready?page:'',state:'completed'});completed=true;complete.textContent='Completed';libraryCount('complete',item.id);say('Marked as completed in My Oasis.')}catch(e){complete.disabled=false;say(e.message)}}}
 const timer=setInterval(()=>{const now=Date.now();if(!shell.isConnected){dispose();return}if(document.visibilityState==='visible'&&(!document.hasFocus||document.hasFocus())&&(view.getBoundingClientRect().bottom>0&&view.getBoundingClientRect().top<window.innerHeight)){elapsed+=Math.min(1500,now-visibilityTick);if(!engaged&&elapsed>=30000){engaged=true;libraryCount('engaged',item.id)}}visibilityTick=now},1000);
 function dispose(){if(disposed)return;disposed=true;signal.abort();clearInterval(timer);clearTimeout(progressTimer);clearTimeout(resizeTimer);observer?.disconnect();if(loadingTask)try{loadingTask.destroy().catch(()=>{})}catch{}}
 if(typeof ResizeObserver!=='undefined'){observer=new ResizeObserver(()=>{const width=paper.clientWidth;if(ready&&Math.abs(width-lastWidth)>2){lastWidth=width;queueResize()}});observer.observe(paper)}
 g.addEventListener('pagehide',dispose,{once:true,signal:signal.signal});
 (async()=>{try{
  const local=bundledPDF(item),key=local?'':await readerConfig();if(disposed||!shell.isConnected)return;
  const mod=await import('/assets/vendor/pdfjs-5.6.205/pdf.min.mjs');g.OasisPdfModule=mod;mod.GlobalWorkerOptions.workerSrc='/assets/vendor/pdfjs-5.6.205/pdf.worker.min.mjs';
  const settings={withCredentials:false,isEvalSupported:false,useSystemFonts:true,useWasm:false,disableAutoFetch:true,disableStream:true,maxImageSize:16000000,canvasMaxAreaInBytes:36000000};
  async function open(source){loadingTask=mod.getDocument({...settings,...source});let t;try{return await Promise.race([loadingTask.promise,new Promise((_,reject)=>{t=setTimeout(()=>reject(Error('PDF loading timed out')),20000)})])}finally{clearTimeout(t)}}
  if(local){pdf=await open({url:local})}else if(key){try{
   const url=new URL('https://www.googleapis.com/drive/v3/files/'+item.drive_id);url.searchParams.set('alt','media');url.searchParams.set('key',key);
   const headers=item.resource_key?{'X-Goog-Drive-Resource-Keys':item.drive_id+'/'+item.resource_key}:{};
   pdf=await open({url:url.toString(),httpHeaders:headers});
  }catch{try{await loadingTask?.destroy()}catch{}loadingTask=null}}
  if(!pdf){
   if(disposed)return;
   const C=g.OASIS_CONFIG||{},url=new URL(C.supabaseUrl+'/functions/v1/oasis-library-pdf');url.searchParams.set('id',item.id);
   const r=await fetch(url.toString(),{headers:{apikey:C.supabaseAnonKey},credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer',signal:AbortSignal.timeout(24000)});
   if(!r.ok)throw Error('PDF unavailable');
   const bytes=new Uint8Array(await r.arrayBuffer());if(disposed)return;pdf=await open({data:bytes});
  }
  if(disposed||!shell.isConnected){try{await loadingTask?.destroy()}catch{}return}page=Math.min(pdf.numPages,page);native.hidden=false;controls.hidden=false;bottom.hidden=false;ready=true;lastWidth=paper.clientWidth;updateControls();await draw();
 }catch{if(!disposed)useFallback('The original PDF is available below. For a larger view, select Open original PDF.')}})();
}

function mountPublic(host){
 if(!host)return;
 let rows=[],saved=new Set(),readingRows=new Map(),query='',cat='',author='',year='',series='',shown=18,detailId=new URLSearchParams(location.search).get('publication')||'';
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
   result.innerHTML=readerMarkup(item,saved.has(item.id),readingRows.get(item.id)||null);try{bindReader(result,item,readingRows.get(item.id)||null)}catch{const frame=result.querySelector?.('iframe[data-src]');if(frame){frame.src=frame.dataset.src;frame.hidden=false;frame.parentElement?.classList.add('dl-preview-fallback')}const msg=result.querySelector?.('[data-dl-reader-message]');if(msg)msg.textContent='Open the original PDF to read.'}libraryVisit('open',item.id);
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
 host.onclick=async e=>{const share=e.target.closest('[data-dl-share]');if(share){const id=share.dataset.dlShare,item=rows.find(x=>x.id===id);const result=await sharePublication(id,item?.title);if(result)textStatus(status,result);return}const download=e.target.closest('[data-dl-download]');if(download){libraryCount('download',download.dataset.dlDownload);return}const b=e.target.closest('[data-dl-save]');if(!b)return;const id=b.dataset.dlSave;if(!validId(id))return;if(!A.hasSession()){location.assign(memberLink(id,true));return}
  b.disabled=true;try{await api('save',{id});libraryCount('save',id);saved.add(id);b.textContent='Saved to My Oasis';textStatus(status,'Saved to your My Library.')}catch(err){b.disabled=false;textStatus(status,err.message,true)}
 };
 (async()=>{try{rows=await catalog(true);if(!host.isConnected)return;
   if(A.hasSession())try{const list=await api('saved');saved=new Set(list.map(x=>x.id));readingRows=new Map(list.map(x=>[x.id,x]));if(detailId&&rows.some(x=>x.id===detailId)){await api('opened',{id:detailId});saved.add(detailId);if(!readingRows.has(detailId))readingRows.set(detailId,{id:detailId,reading_state:'reading'})}}catch{/* Public reading must remain available without an approved account. */}
   if(!host.isConnected)return;if(!detailId)libraryVisit('catalog');filters();paint();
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
  results.innerHTML=matches.length?'<div class="dl-grid dl-member-grid">'+matches.map(x=>'<article class="card dl-card'+(x.id===publicationId?' dl-selected':'')+'">'+cover(x)+'<div class="dl-card-body"><p class="dl-meta">'+E(x.category)+' · '+E(x.reading_state==='reading'?'In progress':x.reading_state==='completed'?'Completed':'Saved')+'</p><h3>'+E(x.title)+'</h3><p class="dl-author">'+E(x.author)+'</p>'+(x.last_opened_at?'<p class="dl-meta">Last opened '+E(new Date(x.last_opened_at).toLocaleDateString('en-GB'))+'</p>':'')+'<div class="dl-actions"><a class="btn small" href="'+E(path(x.id))+'">'+(x.reading_state==='reading'?'Continue reading':'Read now')+'</a>'+shareButton(x)+'<a class="btn outline small" data-dl-download="'+E(x.id)+'" href="'+E(driveURL(x,'download'))+'" target="_blank" rel="noopener noreferrer">Download</a></div><form data-dlm-progress="'+E(x.id)+'" class="dl-progress"><label>Last page read'+(x.page_count?' (of '+E(x.page_count)+')':'')+'<input type="number" min="1" max="'+E(x.page_count||10000)+'" name="page" value="'+E(x.last_page||'')+'" placeholder="Page"></label><label>Status<select name="state">'+['saved','reading','completed'].map(y=>'<option value="'+y+'" '+(x.reading_state===y?'selected':'')+'>'+(y==='saved'?'Saved':y==='reading'?'In progress':'Completed')+'</option>').join('')+'</select></label><button class="btn outline small" type="submit">Save progress</button></form><button class="dl-remove" type="button" data-dlm-remove="'+E(x.id)+'">Remove from My Library</button></div></article>').join('')+'</div>':'<div class="card dl-empty"><h3>'+(rows.length?'No publications match this view':'Your library is empty')+'</h3><p>Browse the Digital Library and save a publication to start reading.</p><a class="btn outline" href="'+base+'">Explore library</a></div>';
 }
 async function refresh(){rows=await api('saved');if(host.isConnected)paint()}
 host.querySelector('[data-dlm-search]').oninput=e=>{query=e.target.value;paint()};
 host.querySelector('[data-dlm-filter]').onchange=e=>{filter=e.target.value;paint()};
 host.onsubmit=async e=>{const f=e.target.closest('[data-dlm-progress]');if(!f)return;e.preventDefault();const b=e.submitter;b.disabled=true;try{const old=rows.find(x=>x.id===f.dataset.dlmProgress);await api('progress',{id:f.dataset.dlmProgress,page:f.elements.page.value,state:f.elements.state.value});if(f.elements.state.value==='completed'&&old?.reading_state!=='completed')libraryCount('complete',f.dataset.dlmProgress);await refresh();textStatus(status,'Reading progress saved.')}catch(err){textStatus(status,err.message,true);b.disabled=false}};
 host.onclick=async e=>{const share=e.target.closest('[data-dl-share]');if(share){const id=share.dataset.dlShare,item=rows.find(x=>x.id===id);const result=await sharePublication(id,item?.title);if(result)textStatus(status,result);return}const download=e.target.closest('[data-dl-download]');if(download){libraryCount('download',download.dataset.dlDownload);return}const b=e.target.closest('[data-dlm-remove]');if(!b)return;b.disabled=true;try{await api('remove',{id:b.dataset.dlmRemove});await refresh();textStatus(status,'Removed from your library.')}catch(err){textStatus(status,err.message,true);b.disabled=false}};
 (async()=>{try{if(validId(saveId)){await api('save',{id:saveId});libraryCount('save',saveId)}await refresh();if(validId(saveId))textStatus(status,'Publication saved to your library.')}catch(err){textStatus(status,err.message,true)}})();
}
const norm=x=>String(x||'').normalize('NFKC').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
const youId=x=>{try{const u=new URL(x);return u.hostname==='youtu.be'?u.pathname.slice(1):/^(www\.|m\.)?youtube\.com$/.test(u.hostname)?u.searchParams.get('v')||u.pathname.split('/').pop():''}catch{return ''}};
function related(host,row){
 if(!host)return;const key=row?String(row.audio||'')+'|'+String(row.videoId||'')+'|'+String(row.title||''):'';
 if(host.dataset.dlKey===key)return;host.dataset.dlKey=key;host.innerHTML='';if(!row)return;
 catalog().then(items=>{if(!host.isConnected||host.dataset.dlKey!==key)return;const matches=items.filter(x=>(x.audio_url&&row.audio&&https(x.audio_url)===https(row.audio))||(x.video_url&&row.videoId&&youId(x.video_url)===row.videoId)||(x.media_title&&norm(x.media_title)===norm(row.title)));
 host.innerHTML=matches.length?matches.slice(0,3).map(x=>'<a class="btn outline small dl-related" href="'+E(path(x.id))+'" title="'+E(x.title)+'">Read sermon notes'+(matches.length>1?' · '+E(x.title):'')+'</a>').join(' '):''}).catch(()=>{if(host.isConnected&&host.dataset.dlKey===key)host.dataset.dlKey=''});
}
g.OasisDigitalLibrary={mountPublic,mountMember,related,catalog,driveURL,validId,categories,base,libraryCount,readerMarkup};
})(window);

