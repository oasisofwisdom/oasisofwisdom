/* Oasis Bible in a Year — public-domain KJV, original 365-day schedule. */
(function(global){
'use strict';
const books=global.OASIS_BIBLE_BOOKS||[],byCode=new Map(books.map(b=>[b.code,b]));
const $=s=>document.querySelector(s),E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const dayMS=86400000,planKey='oasis-bible-plan-v1',fontKey='oasis-bible-font-v1',versionKey='oasis-bible-translation-v1';
const translations={
 kjv:{name:'King James Version',abbr:'KJV',source:'https://ebible.org/details.php?id=engkjv',credit:'KJV (1769), courtesy of eBible.org and CrossWire Bible Society',gateway:'KJV'},
 bsb:{name:'Berean Standard Bible',abbr:'BSB',source:'https://ebible.org/details.php?id=engbsb',credit:'Berean Standard Bible, courtesy of Berean Bible and eBible.org',gateway:'BSB'},
 web:{name:'World English Bible',abbr:'WEB',source:'https://ebible.org/details.php?id=engwebp',credit:'World English Bible Protestant Edition, courtesy of eBible.org',gateway:'WEB'}
};
Object.assign(translations,{"amp":{"name":"Amplified Bible (2001)","abbr":"AMP","credit":"Amplified Bible, 2001 edition","gateway":"AMP"},"msg":{"name":"The Message","abbr":"MSG","credit":"The Message","gateway":"MSG"},"nasb":{"name":"New American Standard Bible (1995)","abbr":"NASB","credit":"New American Standard Bible, 1995 edition","gateway":"NASB"},"nirv":{"name":"New International Reader’s Version","abbr":"NIRV","credit":"Copyright © 1995, 1996, 1998, 2014 by Biblica, Inc.®. Used by permission. All rights reserved worldwide.","gateway":"NIRV"},"nkjv":{"name":"New King James Version","abbr":"NKJV","credit":"New King James Version®. Copyright © 1982 by Thomas Nelson.","gateway":"NKJV"},"nlt":{"name":"New Living Translation","abbr":"NLT","credit":"Holy Bible, New Living Translation","gateway":"NLT"},"niv":{"name":"New International Version","abbr":"NIV","credit":"The Holy Bible, New International Version®","gateway":"NIV"},"yb":{"name":"Yoruba Bible (Bibeli Mimọ)","abbr":"YOR","credit":"Yoruba Bible Crowther Version © The Bible Society of Nigeria, 2012","gateway":""},"esv":{"name":"English Standard Version","abbr":"ESV","credit":"English Standard Version","gateway":"ESV"}});
const installedTranslations={...translations};function setAvailability(rows=[]){Object.assign(translations,installedTranslations);for(const row of rows)if(row.kind==='bible-translation'&&row.published!==false&&row.disabled===true&&row.code!=='kjv')delete translations[row.code]}
function preferredVersion(){try{const v=localStorage.getItem(versionKey);if(Object.hasOwn(translations,v))return v}catch{}return 'kjv'}
const validVersion=v=>Object.hasOwn(translations,v)?v:preferredVersion();
function setPreferredVersion(v){try{localStorage.setItem(versionKey,validVersion(v))}catch{}}
const gatewayURL=(passage,v)=>'https://www.biblegateway.com/passage/?search='+encodeURIComponent(passage.replace(/–/g,'-'))+'&version='+encodeURIComponent(v);

const flat=(a,b)=>books.slice(a,b).flatMap(book=>Array.from({length:book.chapters},(_,i)=>({book:book.code,chapter:i+1})));
const old=flat(0,39),modern=flat(39,66),canon=[...old,...modern];
function schedule(){
 const days=Array.from({length:365},(_,i)=>({day:i+1,old:old.slice(Math.ceil(i*old.length/365),Math.ceil((i+1)*old.length/365)),next:[]}));
 // Evenly distribute all 260 NT chapters, including the first and last days.
 modern.forEach((chapter,i)=>days[Math.round(i*364/(modern.length-1))].next.push(chapter));
 return days;
}
const plan=schedule();
function isoToday(now=new Date()){
 const p=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
 return ['year','month','day'].map(k=>p.find(x=>x.type===k).value).join('-');
}
function isDate(v){return typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v+'T00:00:00Z'))&&new Date(v+'T00:00:00Z').toISOString().slice(0,10)===v}
const addDays=(date,n)=>new Date(Date.parse(date+'T00:00:00Z')+n*dayMS).toISOString().slice(0,10);
const defaultStart=now=>Math.max(2027,Number(now.slice(0,4)))+'-01-01';
const clampDay=n=>Math.max(1,Math.min(365,Number.isFinite(Number(n))?Math.floor(Number(n)):1));
const dayAt=(start,now=isoToday())=>clampDay(Math.floor((Date.parse(now+'T00:00:00Z')-Date.parse(start+'T00:00:00Z'))/dayMS)+1);
const dateLabel=(date,full=false)=>new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',...(full?{weekday:'long'}:{}),day:'numeric',month:full?'long':'short',year:'numeric'}).format(new Date(date+'T00:00:00Z'));
const monthLabel=date=>new Intl.DateTimeFormat('en-GB',{month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(date+'-01T00:00:00Z'));
function readState(now=isoToday()){
 let s={};try{s=JSON.parse(localStorage.getItem(planKey)||'{}')||{}}catch{}
 return {start:isDate(s.start)?s.start:defaultStart(now),done:[...new Set((Array.isArray(s.done)?s.done:[]).filter(n=>Number.isInteger(n)&&n>=1&&n<=365))].sort((a,b)=>a-b)};
}
function saveState(s){try{localStorage.setItem(planKey,JSON.stringify(s));return true}catch{return false}}
function setDone(s,n,done=!s.done.includes(n)){return {...s,done:done?[...new Set([...s.done,n])].sort((a,b)=>a-b):s.done.filter(i=>i!==n)}}
function refs(chapters){
 const groups=[];for(const c of chapters){const last=groups.at(-1);if(last&&last.book===c.book&&last.end+1===c.chapter)last.end=c.chapter;else groups.push({book:c.book,start:c.chapter,end:c.chapter})}
 return groups.map(g=>({label:byCode.get(g.book).name+' '+g.start+(g.start!==g.end?'–'+g.end:''),anchor:g.book+'-'+g.start}));
}
const label=chapters=>refs(chapters).map(x=>x.label).join('; ');
const chaptersFor=n=>[...plan[clampDay(n)-1].old,...plan[clampDay(n)-1].next];
function readerURL(n,anchor='',version=''){return '/bible/?day='+clampDay(n)+(version?'&version='+validVersion(version):'')+(anchor?'#'+encodeURIComponent(anchor):'')}
const dayLink=(n,anchor)=>readerURL(n,anchor);
function monthGroups(start){const groups=new Map();for(let d=1;d<=365;d++){const date=addDays(start,d-1),k=date.slice(0,7);if(!groups.has(k))groups.set(k,[]);groups.get(k).push(d)}return groups}
function planMarkup(){return '<section class="bible-plan-hero"><div class="wrap bible-hero-layout"><div><p class="bible-eyebrow">OASIS BIBLE READING PLAN</p><h1>The Bible in a year.</h1><p>Journey through every book of the Bible in 365 days. Read the scheduled chapters in your preferred translation, and build a daily habit of spending time in the Word.</p><a class="btn gold" href="#daily-plan">Start reading</a> <a class="btn light" href="/bible/">Open the Bible</a></div><div class="bible-hero-metrics"><div><strong>365</strong><span>Days</span></div><div><strong>66</strong><span>Books</span></div><div><strong>1,189</strong><span>Chapters</span></div></div></div></section><section class="section bible-plan-section" id="daily-plan"><div class="wrap" id="plan-body">'+planContent(readState(),dayAt(readState().start),null)+'</div></section>'}
function planContent(s,n,selectedMonth){
 const current=dayAt(s.start),day=plan[n-1],date=addDays(s.start,n-1),groups=monthGroups(s.start),month=groups.has(selectedMonth)?selectedMonth:date.slice(0,7),count=s.done.length,percent=Math.round(count*100/365),completed=s.done.includes(n),until=addDays(s.start,364);
 let status=completed?'Completed':n===current&&isoToday()>=s.start&&isoToday()<=until?'Today':n===1&&isoToday()<s.start?'Starts '+dateLabel(s.start):'';
 const passage=(title,arr)=>arr.length?'<div class="bible-passage"><div><small>'+title+'</small><strong>'+E(label(arr))+'</strong></div><a class="btn outline small" href="'+dayLink(n,refs(arr)[0].anchor)+'">Read ↗</a></div>':'<div class="bible-passage"><div><small>'+title+'</small><strong>Rest & reflect</strong></div></div>';
 return '<div class="bible-plan-grid"><aside class="card bible-progress-card"><div class="bible-progress-top"><div><h2>Your progress</h2><p>Every day in the Word counts.</p></div><strong class="bible-progress-number">'+percent+'%</strong></div><progress class="bible-progress" value="'+count+'" max="365" aria-label="Bible reading progress"></progress><p><strong>'+count+' of 365 days</strong> completed</p><div class="bible-date-settings"><label for="plan-start">Start date</label><input id="plan-start" type="date" min="1900-01-01" max="9998-12-31" value="'+E(s.start)+'"><small>Finish: '+E(dateLabel(until))+'</small><label for="plan-version">Preferred translation</label><select id="plan-version">'+Object.entries(translations).map(([k,v])=>'<option value="'+k+'"'+(k===preferredVersion()?' selected':'')+'>'+E(v.abbr+' · '+v.name)+'</option>').join('')+'</select><button class="btn outline small" data-plan-action="start-today">Start from today</button></div><p class="bible-small">Progress is saved in this browser. You do not need an account.</p><p id="plan-save-status" class="bible-small" role="status"></p></aside><article class="card bible-daily-card"><div class="bible-day-header"><div><div class="eyebrow">DAY '+n+' / 365</div><h2>'+E(dateLabel(date,true))+'</h2></div>'+(status?'<span class="bible-day-status">'+E(status)+'</span>':'')+'</div>'+passage('Old Testament',day.old)+passage('New Testament',day.next)+'<div class="bible-day-actions"><a class="btn" href="'+readerURL(n)+'">Read all passages</a><button class="btn outline" data-plan-action="toggle">'+(completed?'Mark as unread':'Mark day complete')+'</button></div><div class="bible-day-nav"><button class="btn outline small" data-plan-action="prev" '+(n===1?'disabled':'')+'>← Previous</button><label class="bible-day-jump">Day <input id="plan-jump" type="number" min="1" max="365" value="'+n+'" aria-label="Go to day"></label><button class="btn outline small" data-plan-action="next" '+(n===365?'disabled':'')+'>Next →</button></div><div class="bible-plan-shortcuts"><button type="button" class="linktext" data-plan-action="today">Go to today</button><button type="button" class="linktext" data-plan-action="continue">Continue unread</button></div></article></div><div class="bible-schedule-head"><div><h2>Full reading schedule</h2><p>Choose a month, then select a day to read its passages.</p></div><div class="bible-schedule-controls"><label for="plan-month">Month</label><select id="plan-month">'+[...groups.keys()].map(k=>'<option value="'+k+'"'+(k===month?' selected':'')+'>'+E(monthLabel(k))+'</option>').join('')+'</select><button type="button" class="btn outline small" data-plan-action="csv">Download plan (CSV)</button></div></div><div class="bible-schedule-table" role="list">'+groups.get(month).map(i=>{const d=plan[i-1],done=s.done.includes(i);return '<div class="bible-schedule-row '+(i===n?'current':'')+'" role="listitem"><button class="bible-row-date" data-plan-day="'+i+'"'+(i===n?' aria-current="true"':'')+'><strong>'+E(dateLabel(addDays(s.start,i-1)).split(' ').slice(0,2).join(' '))+'</strong><small>Day '+i+'</small></button><div class="bible-row-passage"><strong>'+E(label(d.old))+'</strong>'+(d.next.length?'<span>'+E(label(d.next))+'</span>':'')+'</div><div class="bible-row-actions"><a href="'+readerURL(i)+'" class="btn outline small">Read</a><button class="bible-check '+(done?'done':'')+'" data-plan-check="'+i+'" aria-pressed="'+done+'" aria-label="'+(done?'Mark day '+i+' unread':'Mark day '+i+' complete')+'" title="'+(done?'Completed':'Mark complete')+'">'+(done?'✓':'○')+'</button></div></div>'}).join('')+'</div>';
}
function csvPlan(start){
 const quote=v=>'"'+String(v).replace(/"/g,'""')+'"';
 return ['Day,Date,Old Testament,New Testament',...plan.map(d=>[d.day,addDays(start,d.day-1),quote(label(d.old)),quote(label(d.next))].join(','))].join('\r\n');
}
function bindPlan(){
 const host=$('#plan-body');if(!host)return;let s=readState(),query=new URLSearchParams(location.search),n=query.has('day')?clampDay(query.get('day')):dayAt(s.start),month=null,persist=true;
 const paint=()=>{host.innerHTML=planContent(s,n,month);if(!persist){const x=$('#plan-save-status');if(x)x.textContent='Your browser cannot save progress. Changes will only last until you leave this page.'}};
 const selectDay=(d,scroll=false)=>{n=clampDay(d);month=null;paint();if(scroll)$('#daily-plan')?.scrollIntoView({behavior:'smooth',block:'start'})};
 const save=()=>{persist=saveState(s);paint()};paint();
 host.addEventListener('change',e=>{const t=e.target;if(t.id==='plan-start'&&isDate(t.value)){s={...s,start:t.value};n=dayAt(s.start);month=null;save()}else if(t.id==='plan-version'){setPreferredVersion(t.value);paint()}else if(t.id==='plan-month'){month=t.value;paint()}else if(t.id==='plan-jump')selectDay(t.value)});
 host.addEventListener('click',e=>{const b=e.target.closest('button');if(!b)return;
  if(b.dataset.planDay){selectDay(b.dataset.planDay,true);return}
  if(b.dataset.planCheck){s=setDone(s,Number(b.dataset.planCheck));save();return}
  switch(b.dataset.planAction){
   case 'prev': selectDay(n-1);break;case 'next':selectDay(n+1);break;case 'today':selectDay(dayAt(s.start));break;
   case 'continue':selectDay(plan.find(d=>!s.done.includes(d.day))?.day||365);break;
   case 'toggle':s=setDone(s,n);save();break;
   case 'start-today':s={...s,start:isoToday()};n=1;month=null;save();break;
   case 'csv':{const a=document.createElement('a'),u=URL.createObjectURL(new Blob(['\ufeff'+csvPlan(s.start)],{type:'text/csv;charset=utf-8'}));a.href=u;a.download='oasis-bible-reading-plan-'+s.start+'.csv';a.click();setTimeout(()=>URL.revokeObjectURL(u),1500);break}
  }
 });
}
const chunks=new Map();
async function loadChunk(file,root=''){
 if(chunks.has(file))return chunks.get(file);
 const pending=(async()=>{const response=await fetch(root+'assets/bible/'+file,{cache:'force-cache'});if(!response.ok)throw Error('Bible text unavailable');const buf=await response.arrayBuffer(),bytes=new Uint8Array(buf);let json;
  if(bytes[0]===31&&bytes[1]===139){if(typeof DecompressionStream!=='function')throw Error('Compressed reader not supported');json=await new Response(new Blob([buf]).stream().pipeThrough(new DecompressionStream('gzip'))).text()}
  else json=new TextDecoder().decode(buf);
  return JSON.parse(json)})();
 chunks.set(file,pending);pending.catch(()=>chunks.delete(file));return pending;
}
async function loadChapter(book,chapter,root='',version='kjv'){
 const b=byCode.get(book);if(!b||!Number.isInteger(chapter)||chapter<1||chapter>b.chapters)throw Error('Invalid chapter');
 version=validVersion(version);
 try{const data=await loadChunk(b.files?.[version]||(version==='kjv'?b.file:''),root),verses=data[book]?.[chapter-1];if(!Array.isArray(verses)||!verses.length)throw Error('Chapter missing');return verses}
 catch(error){ // Only the KJV fallback is the same edition. Never silently replace a chosen translation.
  if(version!=='kjv')throw error;
  const r=await fetch('https://bible-api.com/'+encodeURIComponent(b.name+' '+chapter)+'?translation=kjv',{cache:'no-cache',credentials:'omit'});if(!r.ok)throw Error('Bible text could not load');
  const json=await r.json();if(json.translation_id!=='kjv'||!Array.isArray(json.verses)||!json.verses.length)throw Error('Bible text unavailable');return json.verses.map(v=>String(v.text||'').trim());
 }
}
function readQuery(search=''){
 const params=new URLSearchParams(search),version=validVersion(params.get('version'));
 if(params.has('day')){const day=clampDay(params.get('day')),list=chaptersFor(day);return {day,list,book:list[0].book,chapter:list[0].chapter,version}}
 const book=byCode.has(params.get('book'))?params.get('book'):'GEN',b=byCode.get(book),raw=Number(params.get('chapter')||1),chapter=Math.max(1,Math.min(b.chapters,Number.isFinite(raw)?Math.floor(raw):1));return {day:null,list:[{book,chapter}],book,chapter,version};
}
const browseURL=(c,version=c.version||'')=>'/bible/?book='+encodeURIComponent(c.book)+'&chapter='+c.chapter+(version?'&version='+validVersion(version):'');
function verseParts(v,i){return Array.isArray(v)?{number:v[0],text:v[1]}:{number:i+1,text:v}}
function readerMarkup(){
 const q=readQuery(location.search),s=readState(),book=byCode.get(q.book),translation=translations[q.version],title=q.day?'Day '+q.day+' — Bible reading':book.name+' '+q.chapter;
 const prev=q.day?(q.day>1?readerURL(q.day-1,'',q.version):''):(canon.findIndex(c=>c.book===q.book&&c.chapter===q.chapter)>0?browseURL(canon[canon.findIndex(c=>c.book===q.book&&c.chapter===q.chapter)-1],q.version):'');
 const index=canon.findIndex(c=>c.book===q.book&&c.chapter===q.chapter);
 const next=q.day?(q.day<365?readerURL(q.day+1,'',q.version):''):(index<canon.length-1?browseURL(canon[index+1],q.version):'');
 return '<section class="bible-reader-hero"><div class="wrap"><div class="bible-reader-top"><div><p class="bible-eyebrow">'+E(translation.name)+' ('+E(translation.abbr)+')</p><h1>'+E(title)+'</h1><p>'+E(q.day?dateLabel(addDays(s.start,q.day-1),true)+' · '+label(q.list):'Read the Holy Bible, chapter by chapter.')+'</p></div><a class="btn light" href="/bible-plan/'+(q.day?'?day='+q.day:'')+'">365-day reading plan ↗</a></div></div></section><section class="section bible-reader-section"><div class="wrap bible-reader-wrap"><div class="card bible-reader-tools"><form id="bible-chapter-form"><label for="bible-version">Version</label><select id="bible-version">'+Object.entries(translations).map(([key,v])=>'<option value="'+key+'"'+(key===q.version?' selected':'')+'>'+E(v.abbr+' · '+v.name)+'</option>').join('')+'</select><label for="bible-book">Book</label><select id="bible-book">'+books.map(b=>'<option value="'+b.code+'"'+(q.book===b.code?' selected':'')+'>'+E(b.name)+'</option>').join('')+'</select><label for="bible-chapter">Chapter</label><select id="bible-chapter">'+Array.from({length:book.chapters},(_,i)=>'<option value="'+(i+1)+'"'+(i+1===q.chapter?' selected':'')+'>'+(i+1)+'</option>').join('')+'</select><label for="bible-verse">Verse</label><select id="bible-verse"><option value="">Start of chapter</option></select><button class="btn small" type="submit">Go to passage</button></form><button type="button" id="bible-share-verse" class="btn outline small" disabled>Share selected verse</button><div class="bible-font-controls" aria-label="Text size"><span>Text size</span><button type="button" class="btn outline small" data-bible-font="-1" aria-label="Decrease text size">A−</button><button type="button" class="btn outline small" data-bible-font="1" aria-label="Increase text size">A+</button></div></div>'+(q.day?'<div class="bible-reading-nav"><strong>Today’s passages</strong><div>'+q.list.map(c=>'<a href="#'+c.book+'-'+c.chapter+'">'+E(byCode.get(c.book).name+' '+c.chapter)+'</a>').join('')+'</div></div>':'')+'<article class="card bible-text-article" id="bible-text" aria-busy="true"><p role="status">Loading '+E(translation.abbr)+' Bible…</p></article><div class="bible-reader-bottom"><div class="bible-reader-pagination">'+(prev?'<a class="btn outline" href="'+prev+'">← Previous '+(q.day?'day':'chapter')+'</a>':'')+(next?'<a class="btn outline" href="'+next+'">Next '+(q.day?'day':'chapter')+' →</a>':'')+'</div>'+(q.day?'<button class="btn" id="bible-day-complete" disabled>'+(s.done.includes(q.day)?'Completed — back to plan':'Mark day complete & return')+'</button><a class="linktext" href="/bible-plan/?day='+q.day+'">Back to reading plan</a>':'<a class="btn" href="/bible-plan/">Start the 365-day plan</a>')+'</div><p class="bible-source">'+E(translation.credit)+(translation.source?' · <a href="'+E(translation.source)+'" target="_blank" rel="noopener">Source</a>':' · Provided with church distribution permission')+'. Verse numbering follows the published edition.</p></div></section>';
}
async function bindReader(root=''){
 const q=readQuery(location.search),form=$('#bible-chapter-form'),select=$('#bible-book'),chapter=$('#bible-chapter'),version=$('#bible-version'),text=$('#bible-text');if(!form||!text)return;

 setPreferredVersion(q.version);
 const verse=$('#bible-verse'),share=$('#bible-share-verse');let verseGeneration=0,currentAnchor='';
 const positionKey='oasis-bible-selected-verse-v1';
 function mark(anchor,scroll=true){
  const target=document.getElementById(anchor);if(!target||!text.contains(target))return false;
  text.querySelectorAll('[data-verse-selected]').forEach(el=>{el.removeAttribute('data-verse-selected');el.style.outline='';});
  target.setAttribute('data-verse-selected','true');target.style.outline='2px solid #648957';target.style.borderRadius='6px';target.style.scrollMarginTop='110px';currentAnchor=anchor;if(share)share.disabled=false;
  if(scroll)target.scrollIntoView({block:'start',behavior:'smooth'});try{localStorage.setItem(positionKey,JSON.stringify({book:select.value,chapter:Number(chapter.value),version:q.version,anchor}));history.replaceState(null,'',location.pathname+location.search+'#'+encodeURIComponent(anchor))}catch{}return true;
 }
 async function fillVerses(){if(!verse)return;const generation=++verseGeneration,b=select.value,c=Number(chapter.value),v=validVersion(version.value);verse.disabled=true;verse.innerHTML='<option value="">Loading verses…</option>';try{const rows=await loadChapter(b,c,root,v);if(generation!==verseGeneration)return;verse.innerHTML='<option value="">Start of chapter</option>'+rows.map((x,i)=>{const n=verseParts(x,i).number;return '<option value="'+E(n)+'">'+E(n)+'</option>'}).join('');const prefix=b+'-'+c+'-';const anchor=decodeURIComponent(location.hash.slice(1));if(anchor.startsWith(prefix))verse.value=anchor.slice(prefix.length);else try{const saved=JSON.parse(localStorage.getItem(positionKey)||'null');if(saved?.book===b&&saved.chapter===c&&saved.version===v)verse.value=saved.anchor.slice(prefix.length)}catch{};verse.disabled=false}catch{if(generation===verseGeneration){verse.innerHTML='<option value="">Verse list unavailable</option>';verse.disabled=false}}}
 version?.addEventListener('change',()=>{const v=validVersion(version.value);setPreferredVersion(v);const anchor=location.hash.slice(1);location.href=(q.day?readerURL(q.day,anchor,v):browseURL({book:select.value,chapter:Number(chapter.value)},v)+(anchor?'#'+anchor:''))});
 select.addEventListener('change',()=>{const b=byCode.get(select.value);if(b)chapter.innerHTML=Array.from({length:b.chapters},(_,i)=>'<option value="'+(i+1)+'">'+(i+1)+'</option>').join('');void fillVerses()});
 chapter.addEventListener('change',()=>void fillVerses());
 function goPassage(){const b=byCode.get(select.value);if(!b)return;const c=Math.max(1,Math.min(b.chapters,Number(chapter.value)||1)),anchor=b.code+'-'+c+(verse?.value?'-'+verse.value:'');if(select.value===q.book&&c===q.chapter&&verse?.value&&mark(anchor))return;location.href=browseURL({book:b.code,chapter:c},validVersion(version.value))+(verse?.value?'#'+encodeURIComponent(anchor):'')}
 verse?.addEventListener('change',()=>{if(verse.value)goPassage()});
 share?.addEventListener('click',async()=>{const target=document.getElementById(currentAnchor);if(!target)return;const url=location.origin+browseURL({book:select.value,chapter:Number(chapter.value)},q.version)+'#'+encodeURIComponent(currentAnchor);try{if(navigator.share)await navigator.share({title:byCode.get(select.value).name+' '+chapter.value+':'+verse.value,text:target.textContent.trim(),url});else if(navigator.clipboard){await navigator.clipboard.writeText(url);share.textContent='Verse link copied'}else window.prompt('Copy this verse link',url)}catch{}});
 form.addEventListener('submit',e=>{e.preventDefault();goPassage()});
 void fillVerses();
 let font=19;try{font=Math.max(16,Math.min(28,Number(localStorage.getItem(fontKey))||19))}catch{}
 const setFont=()=>{if(text.style)text.style.setProperty('--bible-text-size',font+'px')};setFont();
 document.querySelectorAll('[data-bible-font]').forEach(b=>b.addEventListener('click',()=>{font=Math.max(16,Math.min(28,font+Number(b.dataset.bibleFont)));setFont();try{localStorage.setItem(fontKey,String(font))}catch{}}));
 try{const results=await Promise.all(q.list.map(async c=>({...c,verses:await loadChapter(c.book,c.chapter,root,q.version)})));
  text.innerHTML=results.map(c=>'<section class="bible-chapter-text" id="'+c.book+'-'+c.chapter+'"><h2>'+E(byCode.get(c.book).name+' '+c.chapter)+'</h2>'+c.verses.map((v,i)=>{const verse=verseParts(v,i);return '<p class="bible-verse" id="'+c.book+'-'+c.chapter+'-'+E(verse.number)+'"><sup>'+E(verse.number)+'</sup> '+E(verse.text)+'</p>'}).join('')+'</section>').join('');
  bindVerseStudy(text,q.version,mark);
  const complete=$('#bible-day-complete');if(q.day&&complete){complete.disabled=false;complete.onclick=()=>{const state=setDone(readState(),q.day,true);if(saveState(state))location.href='/bible-plan/?day='+q.day;else{complete.textContent='Unable to save progress on this device';complete.disabled=true}}}
  let anchor='';try{anchor=decodeURIComponent(location.hash.slice(1));if(!anchor){const saved=JSON.parse(localStorage.getItem(positionKey)||'null');if(saved?.book===q.book&&saved.chapter===q.chapter&&saved.version===q.version)anchor=saved.anchor}}catch{}if(anchor){if(!mark(anchor))document.getElementById(anchor)?.scrollIntoView({block:'start'})}
 }catch{const b=byCode.get(q.book);text.innerHTML='<div class="empty"><h2>Unable to load this passage</h2><p>Please check your connection and try again.</p><a class="btn outline small" href="'+E(q.day?readerURL(q.day,'',q.version):browseURL(q))+'">Retry</a></div>'}
 finally{text.setAttribute('aria-busy','false')}
}
function bindVerseStudy(text,version,mark){
 const A=global.OasisAPI;if(!A)return;
 const rpc=(action,payload={})=>A.rpc('oasis_personal_journal',{action,payload},true),saved=new Map();
 const palettes={gold:'#f4dfa5',green:'#c6e8c2',blue:'#cbdfef',rose:'#f4cedd'},colors=[['','None','#a8aba5'],['gold','Gold','#d1a54b'],['green','Green','#70a779'],['blue','Blue','#77a9d5'],['rose','Rose','#d78aa6']];
 const el=(tag,content)=>{const x=document.createElement(tag);if(content!==undefined)x.textContent=content;return x},btn=(label,fn)=>{const b=el('button',label);b.type='button';b.className='btn outline small';b.onclick=async()=>{try{await fn()}catch(e){const st=text.querySelector('.bible-study-status');if(st)st.textContent=e?.message||'Unable to save. Try again.'}};return b};
 const refFor=v=>version+':'+v.id.replace(/-/g,':');
 function paint(v){const j=saved.get(refFor(v));v.style.backgroundColor=palettes[j?.color]||'';v.style.color=j?.color?'#18382b':'';v.dataset.bookmarked=j?.bookmarked?'true':'false';v.style.borderRadius=j?.color?'6px':''}
 if(!document.getElementById('bible-inline-study-style')){const s=el('style');s.id='bible-inline-study-style';s.textContent='.bible-verse{cursor:pointer;padding:5px 8px}.bible-verse[data-bookmarked=true] sup:after{content:" ◆";color:#967028}.bible-inline-study{display:grid;gap:10px;margin:8px 0 16px;padding:15px;border:1px solid #c0cdbd;border-radius:10px;background:#f5f8f0;color:#18382b;font-size:14px;line-height:1.5}.bible-inline-study .bible-study-actions{display:flex;flex-wrap:wrap;gap:8px}.bible-inline-study button[aria-pressed=true]{box-shadow:0 0 0 2px #42744f inset}.bible-inline-study textarea{display:block;width:100%;min-height:90px;margin:6px 0}.bible-inline-study [hidden]{display:none!important}.bible-study-status{color:#305f40}';document.head.append(s)}
 const verseEls=[...text.querySelectorAll('.bible-verse')];for(const v of verseEls){v.tabIndex=0;v.setAttribute('role','button');v.setAttribute('aria-label',v.textContent.trim()+' — verse actions');v.setAttribute('aria-expanded','false')}
 let loading;
 function load(){if(!A.hasSession())return Promise.resolve();if(!loading)loading=rpc('list').then(rows=>{if(!text.isConnected)return;for(const j of rows||[])if(j.kind==='verse')saved.set(j.ref,j);verseEls.forEach(paint)}).catch(()=>{loading=null});return loading}
 void load();
 function open(v){const old=text.querySelector('.bible-inline-study');if(old){const previous=old.previousElementSibling;previous?.setAttribute('aria-expanded','false');old.remove();if(previous===v)return}
 mark(v.id,false);v.setAttribute('aria-expanded','true');const panel=el('section');panel.className='bible-inline-study';v.after(panel);const ref=refFor(v),[book,chapter,label]=v.id.split('-'),title=(byCode.get(book)?.name||book)+' '+chapter+':'+label+' ('+translations[version].abbr+')',status=el('small','');status.className='bible-study-status';status.setAttribute('role','status');panel.append(el('strong',title));
 const close=btn('Close',()=>{panel.remove();v.setAttribute('aria-expanded','false');v.focus({preventScroll:true})});
 if(!A.hasSession()){const login=el('a','Sign in to My Oasis to save verses');login.className='btn small';login.href='/member/';panel.append(login,close);return}
 const sw=el('div'),actions=el('div'),noteBox=el('div'),note=el('textarea');sw.className=actions.className='bible-study-actions';note.placeholder='Write a Bible note';note.maxLength=20000;noteBox.hidden=true;let busy=false;
 async function save(patch){if(busy||!panel.isConnected)return;busy=true;try{await load();const j=saved.get(ref),next=await rpc('save',{kind:'verse',ref,title,body:j?.body||'',color:j?.color||'',bookmarked:!!j?.bookmarked,...patch,...(j?{id:j.id,expected_updated_at:j.updated_at}:{})});saved.set(ref,next);paint(v);if(panel.isConnected){render();status.textContent='Saved to your account.'}}finally{busy=false}}
 const bookmark=btn('Bookmark verse',()=>save({bookmarked:!saved.get(ref)?.bookmarked})),noteButton=btn('Add note',()=>{noteBox.hidden=!noteBox.hidden;if(!noteBox.hidden){note.value=saved.get(ref)?.body||'';note.focus()}});
 function render(){const j=saved.get(ref);sw.replaceChildren();for(const [color,label,hex] of colors){const b=btn(label,()=>{if(color||saved.has(ref))return save({color})});b.style.borderColor=hex;b.setAttribute('aria-pressed',String((j?.color||'')===color));sw.append(b)}bookmark.textContent=j?.bookmarked?'Remove bookmark':'Bookmark verse';bookmark.setAttribute('aria-pressed',String(!!j?.bookmarked));noteButton.textContent=j?.body?'Edit note':'Add note'}
 actions.append(bookmark,noteButton,close);noteBox.append(note,btn('Save note',async()=>{await save({body:note.value});noteBox.hidden=true}));panel.append(el('small','Highlight colour'),sw,actions,noteBox,status);render();void load().then(()=>{if(panel.isConnected)render()})
 }
 for(const v of verseEls){v.onclick=()=>open(v);v.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();open(v)}}}
}

global.OasisBible={books,translations,setAvailability,verseParts,preferredVersion,gatewayURL,plan,chaptersFor,refs,label,readState,setDone,dayAt,isoToday,addDays,monthGroups,csvPlan,readQuery,loadChapter,planMarkup,readerMarkup,bindPlan,bindReader};
})(window);

