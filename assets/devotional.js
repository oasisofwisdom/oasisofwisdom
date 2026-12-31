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
// Match the devotional's explicit Scripture references to the on-site Bible.
// Unrecognised references never become a guessed passage.
function scriptureReferences(reference,books){
 const aliases={
  GEN:['Gen'],EXO:['Ex','Exod'],LEV:['Lev'],NUM:['Num'],DEU:['Deut','Dt'],JOS:['Josh'],JDG:['Judg'],RUT:['Ruth'],
  '1SA':['1 Sam','I Samuel'],'2SA':['2 Sam','II Samuel'],'1KI':['1 Kgs','1 King','I Kings'],'2KI':['2 Kgs','2 King','II Kings'],
  '1CH':['1 Chron','I Chronicles'],'2CH':['2 Chron','II Chronicles'],EZR:['Ezra'],NEH:['Neh'],EST:['Esth'],JOB:['Job'],
  PSA:['Psalm','Ps','Psa'],PRO:['Prov','Pr'],ECC:['Eccl','Eccles'],SOL:['Song of Songs','Song','Canticles'],
  ISA:['Isa'],JER:['Jer'],LAM:['Lam'],EZE:['Ezek'],DAN:['Dan'],HOS:['Hos'],JOE:['Jl'],AMO:['Amos'],OBA:['Obad'],JON:['Jonah'],MIC:['Mic'],NAH:['Nah'],HAB:['Hab'],ZEP:['Zeph'],HAG:['Hag'],ZEC:['Zech'],MAL:['Mal'],
  MAT:['Matt','Mt'],MAR:['Mk','Mrk'],LUK:['Lk'],JOH:['Jn','Jhn'],ACT:['Acts'],ROM:['Rom'],
  '1CO':['1 Cor','I Corinthians'],'2CO':['2 Cor','II Corinthians'],GAL:['Gal'],EPH:['Eph'],PHI:['Phil','Php'],COL:['Col'],
  '1TH':['1 Thess','I Thessalonians'],'2TH':['2 Thess','II Thessalonians'],'1TI':['1 Tim','I Timothy'],'2TI':['2 Tim','II Timothy'],
  TIT:['Tit'],PHM:['Philem'],HEB:['Heb'],JAM:['Jas','Jam'], '1PE':['1 Pet','I Peter'],'2PE':['2 Pet','II Peter'],
  '1JO':['1 Jn','1 Jhn','I John'],'2JO':['2 Jn','2 Jhn','II John'],'3JO':['3 Jn','3 Jhn','III John'],JUD:['Jude'],REV:['Rev','Revelations']
 };
 const key=s=>s.toLowerCase().replace(/[\s.]+/g,'');
 const names=new Map();for(const b of books)for(const n of [b.name,b.code,...(aliases[b.code]||[])])names.set(key(n),b);
 const escape=s=>s.replace(/[.*+?^$${}()|[\]\\]/g,'\\$&');
 const pattern=[...names.keys()].sort((a,b)=>b.length-a.length).map(n=>[...n].map(escape).join('\\s*')).join('|');
 if(!pattern)return [];
 const re=new RegExp('(?:^|[^a-z0-9])('+pattern+')\\.?\\s*(\\d{1,3})(?:\\s*:\\s*(\\d{1,3})(?:\\s*[-–—]\\s*(\\d{1,3})(?!\\s*:))?)?','gi');
 const output=[],seen=new Set();
 for(const m of String(reference||'').matchAll(re)){
  const b=names.get(key(m[1]));if(!b)continue;let chapter=Number(m[2]),start=m[3]?Number(m[3]):null,end=m[4]?Number(m[4]):start;
  if(b.chapters===1&&chapter>1&&start===null){start=end=chapter;chapter=1}
  if(chapter<1||chapter>b.chapters||start===0)continue;
  if(end!==null&&end<start)end=start;
  const id=[b.code,chapter,start,end].join(':');if(seen.has(id))continue;seen.add(id);
  output.push({book:b.code,chapter,start,end,label:b.name+' '+chapter+(start!==null?':'+start+(end!==start?'–'+end:''):'')});
 }
 return output;
}
let bibleFlight=null;
function bibleLibrary(){
 if(g.OasisBible?.books?.length)return Promise.resolve(g.OasisBible);
 const script=src=>new Promise((resolve,reject)=>{const s=document.createElement('script');s.src=src;s.onload=resolve;s.onerror=()=>{s.remove();reject(Error('Bible reader could not load'))};document.head.append(s)});
 if(!bibleFlight)bibleFlight=(async()=>{
  if(!g.OASIS_BIBLE_BOOKS?.length)await script('/assets/bible-data.js?v=20261229maint1');
  if(!g.OasisBible?.books?.length)await script('/assets/bible.js?v=20261229maint1');
  if(!g.OasisBible?.books?.length)throw Error('Bible reader could not load');
  return g.OasisBible;
 })().finally(()=>{bibleFlight=null});
 return bibleFlight;
}
function adjacentChapter(books,book,chapter,step){
 const index=books.findIndex(b=>b.code===book);if(index<0)return null;
 const next=chapter+step;if(next>=1&&next<=books[index].chapters)return {book,chapter:next};
 const other=books[index+step];return other?{book:other.code,chapter:step>0?1:other.chapters}:null;
}
function bibleTextMarkup(verses,bible,ref){
 return verses.map((v,i)=>{const verse=bible.verseParts(v,i),n=Number(verse.number),highlight=ref?.start!=null&&n>=ref.start&&n<=ref.end;return '<p class="dv-bible-verse'+(highlight?' dv-bible-highlight':'')+'"'+(highlight?' title="Referenced verse '+E(verse.number)+'"':'')+'><sup>'+E(verse.number)+'</sup> '+E(verse.text)+'</p>'}).join('');
}
function mountBible(host,r){
 if(!host)return;
 if(!r){host.hidden=true;host.replaceChildren();delete host.dataset.dvBibleId;return}
 host.hidden=false;if(host.dataset.dvBibleId===String(r.id||r.publish_day))return;
 host.dataset.dvBibleId=String(r.id||r.publish_day);
 host.innerHTML='<details class="dv-bible-panel"><summary><strong>Read the Bible</strong><span>'+E(r.scripture_ref||'Choose a book and chapter')+'</span></summary><div data-dv-bible-inner><p class="dv-status">Open to read Scripture without leaving this page.</p></div></details>';
 const details=Q(host,'details'),inner=Q(host,'[data-dv-bible-inner]');let initialized=false,initializing=false;
 async function init(){
  if(initialized||initializing||!details.open)return;initializing=true;inner.innerHTML=notice('Loading the Bible reader…');
  try{
   const b=await bibleLibrary();if(!details.isConnected)return;
   const refs=scriptureReferences(r.scripture_ref,b.books),first=refs[0]||{book:'GEN',chapter:1};let book=first.book,chapter=first.chapter,selectedRef=refs[0]||null,version=b.preferredVersion(),font=18,serial=0;
   inner.innerHTML=(refs.length?'<div class="dv-bible-refs"><span>Today’s Scripture</span><div>'+refs.map((ref,i)=>'<button class="btn outline small" type="button" data-dv-bible-ref="'+i+'">'+E(ref.label)+'</button>').join('')+'</div></div>':'')+
   '<div class="dv-bible-tools"><label>Translation<select data-dv-version>'+Object.entries(b.translations).map(([key,v])=>'<option value="'+E(key)+'"'+(key===version?' selected':'')+'>'+E(v.abbr+' · '+v.name)+'</option>').join('')+'</select></label><label>Book<select data-dv-book>'+b.books.map(x=>'<option value="'+E(x.code)+'"'+(x.code===book?' selected':'')+'>'+E(x.name)+'</option>').join('')+'</select></label><label>Chapter<select data-dv-chapter></select></label><button type="button" class="btn small" data-dv-read>Read chapter</button></div>'+
   '<div class="dv-bible-nav"><button type="button" class="btn outline small" data-dv-prev>Previous chapter</button><button type="button" class="btn outline small" data-dv-next>Next chapter</button><div class="dv-bible-font"><button type="button" class="btn outline small" data-dv-size="-1" aria-label="Decrease Bible text size">A−</button><button type="button" class="btn outline small" data-dv-size="1" aria-label="Increase Bible text size">A+</button></div></div>'+
   '<h3 data-dv-passage></h3><div data-dv-bible-text class="dv-bible-text" aria-busy="true"><p role="status">Loading chapter…</p></div><p class="dv-bible-credit" data-dv-credit></p><div class="dv-actions"><a class="linktext" data-dv-full href="/bible/">Open full Bible reader</a><button type="button" class="btn outline small" data-dv-bible-close>Close Bible reader</button></div>';
   const bk=Q(inner,'[data-dv-book]'),ch=Q(inner,'[data-dv-chapter]'),ver=Q(inner,'[data-dv-version]'),body=Q(inner,'[data-dv-bible-text]'),title=Q(inner,'[data-dv-passage]'),prev=Q(inner,'[data-dv-prev]'),next=Q(inner,'[data-dv-next]'),credit=Q(inner,'[data-dv-credit]'),full=Q(inner,'[data-dv-full]');
   function syncChapters(){const max=b.books.find(x=>x.code===book).chapters;bk.value=book;ch.innerHTML=Array.from({length:max},(_,i)=>'<option value="'+(i+1)+'">'+(i+1)+'</option>').join('');ch.value=String(chapter)}
   function setRef(ref){book=ref.book;chapter=ref.chapter;selectedRef=ref;syncChapters();load()}
   async function load(){
    const request=++serial,code=book,num=chapter,v=version,ref=selectedRef,name=b.books.find(x=>x.code===code).name;
    title.textContent=name+' '+num+' · '+b.translations[v].abbr;body.setAttribute('aria-busy','true');body.innerHTML=notice('Loading '+name+' '+num+'…');
    prev.disabled=!adjacentChapter(b.books,code,num,-1);next.disabled=!adjacentChapter(b.books,code,num,1);
    credit.textContent=b.translations[v].credit;full.href='/bible/?book='+encodeURIComponent(code)+'&chapter='+num+'&version='+encodeURIComponent(v);
    inner.querySelectorAll('[data-dv-bible-ref]').forEach(button=>{const x=refs[Number(button.dataset.dvBibleRef)];button.setAttribute('aria-pressed',String(!!ref&&x.book===ref.book&&x.chapter===ref.chapter&&x.start===ref.start&&x.end===ref.end))});
    try{const verses=await b.loadChapter(code,num,'/',v);if(request!==serial||!body.isConnected)return;body.innerHTML=bibleTextMarkup(verses,b,ref)}
    catch{if(request===serial&&body.isConnected)body.innerHTML=notice('This chapter could not load. Please check your connection and select Read chapter to retry.',true)}
    finally{if(request===serial&&body.isConnected)body.setAttribute('aria-busy','false')}
   }
   function go(step){const x=adjacentChapter(b.books,book,chapter,step);if(!x)return;book=x.book;chapter=x.chapter;selectedRef=null;syncChapters();load()}
   bk.onchange=()=>{book=bk.value;chapter=1;selectedRef=null;syncChapters();load()};
   ch.onchange=()=>{chapter=Number(ch.value);selectedRef=null;load()};
   ver.onchange=()=>{version=ver.value;load()};
   Q(inner,'[data-dv-read]').onclick=load;prev.onclick=()=>go(-1);next.onclick=()=>go(1);
   inner.querySelectorAll('[data-dv-bible-ref]').forEach(btn=>btn.onclick=()=>setRef(refs[Number(btn.dataset.dvBibleRef)]));
   inner.querySelectorAll('[data-dv-size]').forEach(btn=>btn.onclick=()=>{font=Math.max(16,Math.min(28,font+Number(btn.dataset.dvSize)));body.style.setProperty('--dv-bible-size',font+'px')});
   Q(inner,'[data-dv-bible-close]').onclick=()=>{details.open=false;Q(details,'summary').scrollIntoView({block:'start'});Q(details,'summary').focus({preventScroll:true})};
   syncChapters();initialized=true;load();
  }catch{if(inner.isConnected){inner.innerHTML=notice('The Bible reader could not load. You can try again or open the full Bible reader.',true)+'<button type="button" class="btn outline small" data-dv-bible-retry>Try again</button> <a class="linktext" href="/bible/">Open Bible reader</a>';Q(inner,'[data-dv-bible-retry]').onclick=init}}
  finally{initializing=false}
 }
 details.addEventListener('toggle',init);
}
async function mount(el,{member=false,approved=false,day=null}={}){
 if(!el)return;let data,personal={enabled:true,items:[]},query='',before=null,rows=[],selected=validDay(day)?day:(!member?new URLSearchParams(location.search).get('date'):null),filter='all',token=0;
 el.innerHTML='<div class="dv-reader"><div data-dv-today></div><div data-dv-reader></div><section class="dv-bible card" data-dv-bible hidden></section><section class="dv-archive card"><div class="dv-archive-head"><h2>Devotional archive</h2><label>Search by title or scripture<input type="search" data-dv-search maxlength="100" placeholder="Search devotionals"></label></div>'+(member&&approved?'<div class="dv-actions"><button type="button" class="btn small" data-dv-filter="all">All</button><button type="button" class="btn outline small" data-dv-filter="saved">Saved</button><button type="button" class="btn outline small" data-dv-filter="read">Read</button></div>':'')+'<h3>Latest devotionals</h3><div data-dv-list></div><details class="dv-older" data-dv-older hidden><summary><strong>Earlier devotionals</strong> <span data-dv-older-count></span></summary><div data-dv-months></div><button type="button" class="btn outline small" data-dv-more hidden>Load older devotionals</button></details></section>'+(member&&approved?'<div class="card dv-prefs" data-dv-preferences></div>':'')+'</div>';
 const reader=Q(el,'[data-dv-reader]'),list=Q(el,'[data-dv-list]'),more=Q(el,'[data-dv-more]'),search=Q(el,'[data-dv-search]'),summary=Q(el,'[data-dv-today]'),older=Q(el,'[data-dv-older]'),months=Q(el,'[data-dv-months]'),olderCount=Q(el,'[data-dv-older-count]'),bibleHost=Q(el,'[data-dv-bible]');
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
 reader.innerHTML=article(r,{member,approved,status:r&&pr.get(r.id),current:r?.publish_day===data.today});if(r){count('open',r.id);window.OasisScripture.linkWithin(reader,'.dv-scripture,.dv-body,.dv-prayer,.dv-declaration,.dv-further')}mountBible(bibleHost,r);
 bindArticle(reader,r,async()=>{await refreshPersonal();renderReader();paintList()},approved);
 if(member&&approved){const prefs=Q(el,'[data-dv-preferences]');prefs.innerHTML='<h3>Daily devotional notifications</h3><p>Receive a My Oasis notification at 5:00 am Nigerian time on days with a devotional. Phone alerts require device notifications to be enabled.</p><label class="dv-check"><input type="checkbox" data-dv-opt '+(personal.enabled?'checked':'')+'> Send me daily devotional reminders</label><p data-dv-pref-msg role="status"></p>';Q(prefs,'input').onchange=async e=>{const b=e.target;b.disabled=true;try{await rpc('preferences',{enabled:b.checked});personal.enabled=b.checked;Q(prefs,'[data-dv-pref-msg]').textContent='Preference saved.'}catch(err){b.checked=!b.checked;Q(prefs,'[data-dv-pref-msg]').textContent=err.message}finally{b.disabled=false}}}
 }
 async function load(reset=true){const generation=++token;if(reset){before=null;rows=[];older.open=!!query;bibleHost.hidden=true;reader.innerHTML=notice('Loading devotional…')}try{const next=await catalog(selected,before,query);if(token!==generation||!el.isConnected)return;data=next;rows=[...rows,...next.archive];before=rows.at(-1)?.publish_day||null;if(reset){await refreshPersonal();if(token!==generation||!el.isConnected)return;await renderReader()}paintList()}catch(e){if(token===generation&&el.isConnected)reader.innerHTML=notice('Could not load devotionals. Please refresh to try again.',true)}}
 let timer;search.oninput=()=>{clearTimeout(timer);timer=setTimeout(()=>{query=search.value;filter='all';load()},250)};more.onclick=async()=>{more.disabled=true;try{await load(false)}finally{more.disabled=false}};
 el.addEventListener('click',e=>{const a=e.target.closest('[data-dv-date]'),b=e.target.closest('[data-dv-filter]');if(a&&validDay(a.dataset.dvDate)){e.preventDefault();selected=a.dataset.dvDate;load();reader.scrollIntoView({block:'start'})}else if(b){filter=b.dataset.dvFilter;paintList()}});
 await load();
}
function reportMarkup(r){return metrics([['Devotional opens',r.opens],['Marked as read',r.reads],['Saved',r.saves],['Shares / copied links',r.shares],['Active readers',r.active_readers],['Repeat readers',r.repeat_readers]])+'<h3>Most read devotionals</h3><div class="dv-table"><table><thead><tr><th>Devotional</th><th>Opens</th><th>Reads</th><th>Saves</th><th>Shares</th></tr></thead><tbody>'+((r.top||[]).map(x=>'<tr><td>'+E(x.title)+'<br><small>'+E(fmt(x.publish_day))+'</small></td><td>'+E(x.opens)+'</td><td>'+E(x.reads)+'</td><td>'+E(x.saves)+'</td><td>'+E(x.shares)+'</td></tr>').join('')||'<tr><td colspan="5">No devotional activity yet.</td></tr>')+'</tbody></table></div><details><summary>Daily reading trend</summary><div class="dv-table"><table><thead><tr><th>Date</th><th>Opens</th><th>Reads</th></tr></thead><tbody>'+((r.daily||[]).slice().reverse().map(x=>'<tr><td>'+E(fmt(x.day))+'</td><td>'+E(x.opens)+'</td><td>'+E(x.reads)+'</td></tr>').join(''))+'</tbody></table></div></details><p class="dv-status">Opens and sharing actions are aggregate counts; marked-as-read and saved entries are based on member actions, not estimated reading time. Repeat readers marked devotionals read on more than one day.</p>'}
g.OasisDevotional={base,href,fmt,E,rpc,catalog,mountTeaser,mount,article,reportMarkup,metrics,archiveGroups,scriptureReferences,adjacentChapter,bibleTextMarkup,mountBible};
})(window);

