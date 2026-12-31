import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source=fs.readFileSync(new URL('../assets/password-visibility.js',import.meta.url),'utf8');
class Element{
 constructor(tag){this.tagName=tag.toUpperCase();this.nodeType=1;this.children=[];this.attrs={};this.listeners={};this.className='';this.type='text';this.disabled=false;this.id='';this.placeholder='';this._text='';this.value='';this.selectionStart=0;this.selectionEnd=0;this.classList={add:c=>{if(!this.className.split(' ').includes(c))this.className=(this.className+' '+c).trim()},remove:c=>{this.className=this.className.split(' ').filter(x=>x!==c).join(' ')}}}
 get textContent(){return this._text+this.children.map(c=>c.textContent).join('')}
 set textContent(s){this._text=s}
 get parentElement(){return this.parent||null}
 get nextElementSibling(){return this.parent?.children[this.parent.children.indexOf(this)+1]||null}
 get isConnected(){return this===document.documentElement||!!this.parent?.isConnected}
 get form(){return this.tagName==='FORM'?this:this.parent?.form}
 get labels(){return []}
 append(...children){for(const c of children){c.remove();c.parent=this;this.children.push(c)}}
 before(node){if(!this.parent)throw Error('Detached');const parent=this.parent;node.remove();node.parent=parent;parent.children.splice(parent.children.indexOf(this),0,node)}
 remove(){if(this.parent){this.parent.children.splice(this.parent.children.indexOf(this),1);this.parent=null}}
 replaceChildren(...children){for(const c of [...this.children])c.remove();this.append(...children)}
 setAttribute(k,v){this.attrs[k]=String(v)}
 getAttribute(k){return this.attrs[k]||null}
 matches(selector){if(selector==='input[type="password"]')return this.tagName==='INPUT'&&this.type==='password';if(selector==='.portal-password-toggle[data-op="toggle-password"]')return this.className.includes('portal-password-toggle')&&this.attrs['data-op']==='toggle-password';return false}
 querySelectorAll(selector){const list=[];for(const c of this.children){if(c.matches(selector))list.push(c);list.push(...c.querySelectorAll(selector))}return list}
 addEventListener(k,fn){(this.listeners[k]??=[]).push(fn)}
 emit(k,event={}){for(const cb of this.listeners[k]||[])cb({preventDefault(){},stopPropagation(){},...event})}
 setSelectionRange(a,b){this.selectionStart=a;this.selectionEnd=b}
}
const html=new Element('html'),body=new Element('body');html.append(body);
const document={documentElement:html,readyState:'complete',hidden:false,activeElement:null,events:{},createElement:t=>new Element(t),createElementNS:(_ns,t)=>new Element(t),querySelectorAll:s=>html.querySelectorAll(s),getElementById(id){const q=[html];while(q.length){const el=q.shift();if(el.id===id)return el;q.push(...el.children)}return null},addEventListener(k,fn){(this.events[k]??=[]).push(fn)},emit(k,e={}){for(const fn of this.events[k]||[])fn(e)}};
const window={addEventListener(){}};
let observer;class MutationObserver{constructor(cb){observer=cb}observe(){}}
const form=new Element('form'),label=new Element('label');label.className='field';label.textContent='Password *';
const pw=new Element('input');pw.type='password';pw.value='synthetic-test-value';pw.name='password';pw.setAttribute('autocomplete','current-password');label.append(pw);
const legacy=new Element('button');legacy.className='portal-password-toggle';legacy.setAttribute('data-op','toggle-password');const plain=new Element('input');plain.type='email';form.append(label,legacy,plain);body.append(form);
document.activeElement=pw;pw.setSelectionRange(3,7);
vm.runInNewContext(source,{document,window,MutationObserver,WeakMap,Set,Object});
const eye=pw.parent.children[1];
assert.equal(pw.type,'password');assert.equal(eye.type,'button');assert.equal(eye.getAttribute('aria-label'),'Show password');assert.equal(label.htmlFor,pw.id);assert.equal(pw.form,form);assert.equal(legacy.isConnected,false);assert.equal(plain.parent,form);
eye.emit('click');assert.equal(pw.type,'text');assert.equal(pw.value,'synthetic-test-value');assert.equal(pw.selectionStart,3);assert.equal(pw.selectionEnd,7);assert.equal(pw.getAttribute('autocomplete'),'current-password');assert.equal(eye.getAttribute('aria-label'),'Hide password');
eye.emit('click');assert.equal(pw.type,'password');assert.equal(eye.getAttribute('aria-pressed'),'false');
const dynamic=new Element('input');dynamic.type='password';dynamic.placeholder='Confirm password';dynamic.value='test';form.append(dynamic);observer([{type:'childList',addedNodes:[dynamic]}]);const eye2=dynamic.parent.children[1];assert.equal(eye2.getAttribute('aria-label'),'Show confirm password');assert.notEqual(dynamic.id,pw.id);
observer([{type:'childList',addedNodes:[dynamic.parent]}]);assert.equal(dynamic.parent.children.length,2);
eye.emit('click');eye2.emit('click');document.hidden=true;document.emit('visibilitychange');assert.equal(pw.type,'password');assert.equal(dynamic.type,'password');
document.hidden=false;eye2.emit('click');document.emit('reset',{target:form});assert.equal(dynamic.type,'password');
pw.disabled=true;observer([{type:'attributes',target:pw}]);assert.equal(eye.disabled,true);
const offline=fs.readFileSync(new URL('../backup-recovery.html',import.meta.url),'utf8');assert(offline.includes("connect-src 'none'"));assert(!offline.includes('/assets/password-visibility.js'));assert(offline.includes('oasis-password-eye'));
const app=fs.readFileSync(new URL('../app/sw.js',import.meta.url),'utf8');assert(app.includes('password-visibility.js?v=20261231eye1'));assert(app.includes('password-visibility.css?v=20261231eye1'));
console.log('Password eye checks passed: masking, same original field/value and cursor, accessible label, old toggle replacement, dynamic confirmation field, no duplicate controls, reset/background masking, disabled state and offline/PWA assets.');
