/* Progressive disclosure for long, already-authorised record lists.
   This is a presentation layer: it never fetches, deletes, reorders or alters records. */
(function(g){
'use strict';
const d=g.document, states=new Map();
const hiddenClass='oasis-list-hidden';
let queued=false,serial=0;
const normalize=v=>String(v??'').normalize('NFKD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim();
function plan(items,query,visible,getText=x=>x.textContent){const terms=normalize(query).split(/\s+/).filter(Boolean);const matching=items.filter(x=>terms.every(term=>normalize(getText(x)).includes(term)));return {matching,shown:new Set(matching.slice(0,visible))}}
function node(tag,cls,text){const e=d.createElement(tag);if(cls)e.className=cls;if(text)e.textContent=text;return e}
function getRows(el){
 if(el.tagName==='TABLE'){
  if(el.tBodies.length!==1||el.querySelector('input,select,textarea,[contenteditable]'))return [];
  return Array.from(el.tBodies[0].rows).filter(row=>!row.hidden);
 }
 const kids=Array.from(el.children).filter(row=>!row.hidden);
 return kids.length&&kids.every(x=>x.matches('article.card,.card.dl-admin-row,article.connect-announcement'))?kids:[];
}
function make(el,items,limit){
 const bar=node('section','oasis-list-controls'),toggle=node('button','btn outline small','Expand list'),top=node('div','oasis-list-top'),label=node('label','oasis-list-label','Find a record'),input=node('input','oasis-list-search');
 input.type='search';input.placeholder='Search this list';input.autocomplete='off';input.setAttribute('aria-label','Search this list');
 label.append(input);const count=node('span','oasis-list-count');count.setAttribute('role','status');top.append(label,count);
 const buttons=node('div','oasis-list-actions'),more=node('button','btn outline small'),less=node('button','btn outline small','Show fewer');
 more.type=less.type='button';buttons.append(more,less);toggle.type='button';bar.append(toggle,top);
 const anchor=el.tagName==='TABLE'&&el.parentElement?.classList.contains('table-scroll')?el.parentElement:el;
 // Keep the original row/card nodes and their event listeners intact.
 anchor.before(bar);anchor.after(buttons);
 if(!el.id)el.id='oasis-record-list-'+(++serial);
 more.setAttribute('aria-controls',el.id);less.setAttribute('aria-controls',el.id);
 const s={el,bar,buttons,input,count,more,less,items,limit,visible:limit,expanded:false};toggle.setAttribute('aria-controls',el.id);
 const paint=()=>{
  if(s.items.length<=s.limit&&!input.value){bar.hidden=true;buttons.hidden=true;s.items.forEach(x=>x.classList.remove(hiddenClass));return}
  bar.hidden=false;toggle.textContent=s.expanded?'Collapse list':'Expand '+s.items.length+' records';toggle.setAttribute('aria-expanded',String(s.expanded));top.hidden=!s.expanded;
  const {matching,shown}=plan(s.items,s.expanded?input.value:'',s.expanded?s.visible:Math.min(3,s.limit));
  for(const item of s.items)item.classList.toggle(hiddenClass,!shown.has(item));
  count.textContent=matching.length?'Showing '+shown.size+' of '+matching.length+(input.value?' matching':'')+' records':'No matching records';
  const remaining=matching.length-shown.size;
  more.hidden=remaining<=0;more.textContent='Show '+Math.min(s.limit,remaining)+' more ('+Math.max(0,remaining)+' remaining)';more.setAttribute('aria-expanded',String(s.visible>s.limit));
  less.hidden=s.visible<=s.limit;buttons.hidden=!s.expanded||more.hidden&&less.hidden;less.setAttribute('aria-expanded',String(s.visible>s.limit));
 };
 s.paint=paint;toggle.onclick=()=>{s.expanded=!s.expanded;s.visible=s.limit;input.value='';paint()};
 input.addEventListener('input',()=>{s.visible=s.limit;paint()});
 more.addEventListener('click',()=>{s.visible+=s.limit;paint();if(more.hidden&&!less.hidden)less.focus()});
 less.addEventListener('click',()=>{s.visible=s.limit;paint();if(!more.hidden)more.focus()});
 paint();return s;
}
function scan(){
 queued=false;
 for(const [el,s] of states)if(!el.isConnected||!s.bar.isConnected||!s.buttons.isConnected){s.bar.remove();s.buttons.remove();states.delete(el)}
 const scopes=d.querySelectorAll('#admin,#portal,#library-admin');
 for(const scope of scopes)for(const el of scope.querySelectorAll('table,.ops-grid,.grid,.dl-admin-list,[data-connect-inbox],[data-la-list],[data-oasis-record-list]')){
  if(el.closest('form,[data-oasis-no-list-controls],.oasis-list-controls')||el.closest('[data-dv-admin-list],[data-dv-list]'))continue;
  const rows=getRows(el),limit=Number(el.dataset.oasisListLimit)|| (el.tagName==='TABLE'?10:el.matches('[data-connect-inbox]')?7:6),prior=states.get(el);
  if(prior){
   if(rows.length!==prior.items.length||rows.some((r,i)=>r!==prior.items[i])){prior.items=rows;prior.visible=limit;prior.paint()}
  }else if(rows.length>limit){states.set(el,make(el,rows,limit))}
 }
}
function schedule(){if(!queued){queued=true;g.requestAnimationFrame(scan)}}
g.OasisListControls={plan,scan};
if(d?.body&&g.MutationObserver){new MutationObserver(schedule).observe(d.body,{childList:true,subtree:true});schedule()}
})(window);
