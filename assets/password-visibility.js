/* Password fields remain masked until their own local visibility control is pressed.
   This script never reads, copies, saves, transmits or logs the entered password. */
(function(){
 'use strict';
 const states=new WeakMap(),visible=new Set();let serial=0;
 const svgNS='http://www.w3.org/2000/svg';
 function icon(open){
  const svg=document.createElementNS(svgNS,'svg');
  for(const [key,val] of Object.entries({width:'22',height:'22',viewBox:'0 0 24 24',fill:'none',stroke:'currentColor','stroke-width':'1.8','stroke-linecap':'round','stroke-linejoin':'round','aria-hidden':'true',focusable:'false'}))svg.setAttribute(key,val);
  const path=document.createElementNS(svgNS,'path');path.setAttribute('d','M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z');svg.append(path);
  const pupil=document.createElementNS(svgNS,'circle');pupil.setAttribute('cx','12');pupil.setAttribute('cy','12');pupil.setAttribute('r','3');svg.append(pupil);
  if(open){const line=document.createElementNS(svgNS,'path');line.setAttribute('d','M3 3l18 18');svg.append(line)}
  return svg;
 }
 function setVisible(state,show){
  const {input,button,label}=state;
  // Only the presentation type changes. The original field, value and form association stay intact.
  const focused=document.activeElement===input;
  let start,end;if(focused){try{start=input.selectionStart;end=input.selectionEnd}catch{}}
  input.type=show?'text':'password';
  state.shown=show;if(show)visible.add(state);else visible.delete(state);
  button.replaceChildren(icon(show));
  const name=(show?'Hide ':'Show ')+label;
  button.setAttribute('aria-label',name);button.setAttribute('title',name);button.setAttribute('aria-pressed',String(show));
  if(focused&&typeof start==='number'&&typeof end==='number'){try{input.setSelectionRange(start,end)}catch{}}
 }
 function enhance(input){
  if(!input||input.tagName!=='INPUT')return;
  if(states.has(input)){states.get(input).button.disabled=input.disabled;return}
  if(input.type!=='password'||!input.isConnected)return;
  const containingLabel=input.parentElement?.tagName==='LABEL'?input.parentElement:null;
  const legacy=containingLabel?.nextElementSibling;
  const labelText=(input.getAttribute('aria-label')||containingLabel?.textContent||input.labels?.[0]?.textContent||input.placeholder||'Password').trim().replace(/\s*\*\s*$/,'').toLowerCase()||'password';
  if(!input.id){let id;do{id='oasis-password-'+(++serial)}while(document.getElementById(id));input.id=id}
  const box=document.createElement('span');box.className='oasis-password-box';
  const button=document.createElement('button');button.type='button';button.className='oasis-password-eye';button.setAttribute('aria-controls',input.id);button.disabled=input.disabled;
  const state={input,button,label:labelText,shown:false};states.set(input,state);
  // Keep an implicit label accessible without placing a second interactive control inside it.
  if(containingLabel){
   const field=document.createElement('div');field.className=containingLabel.className;field.classList.add('oasis-password-labelled');
   containingLabel.before(field);containingLabel.classList.remove('field');containingLabel.htmlFor=input.id;
   field.append(containingLabel,box);
  }else input.before(box);
  box.append(input,button);
  input.classList.add('oasis-password-input');
  input.setAttribute('autocapitalize','none');input.setAttribute('autocorrect','off');input.setAttribute('spellcheck','false');
  // Replace the old My Oasis text-only toggle only after the new eye is attached.
  if(legacy?.matches('.portal-password-toggle[data-op="toggle-password"]'))legacy.remove();
  button.addEventListener('pointerdown',e=>{if(document.activeElement===input)e.preventDefault()});
  button.addEventListener('click',e=>{e.preventDefault();e.stopPropagation();setVisible(state,!state.shown)});
  setVisible(state,false);
 }
 function scan(root){
  if(root.nodeType===1&&root.matches('input[type="password"]'))enhance(root);
  root.querySelectorAll?.('input[type="password"]').forEach(enhance);
 }
 function hideAll(){for(const state of [...visible])setVisible(state,false)}
 function init(){
  scan(document);
  const observer=new MutationObserver(records=>{
   for(const record of records){
    if(record.type==='attributes'){enhance(record.target);continue}
    for(const added of record.addedNodes)scan(added);
   }
   for(const state of [...visible])if(!state.input.isConnected)setVisible(state,false);
  });
  observer.observe(document.documentElement,{subtree:true,childList:true,attributes:true,attributeFilter:['type','disabled']});
  document.addEventListener('visibilitychange',()=>{if(document.hidden)hideAll()});
  window.addEventListener('pagehide',hideAll);
  document.addEventListener('reset',event=>{for(const state of [...visible])if(state.input.form===event.target)setVisible(state,false)},true);
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
})();
