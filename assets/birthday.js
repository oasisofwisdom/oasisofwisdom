/* Birthday day/month control; ISO month-day value, deliberately no birth year. */
(function(g){
'use strict';
const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
const days=[31,29,31,30,31,30,31,31,30,31,30,31];
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const pad=n=>String(n).padStart(2,'0');
function valid(v){return /^(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/.test(String(v??''))&&Number(v.slice(3))<=days[Number(v.slice(0,2))-1]}
function label(v){return valid(v)?Number(v.slice(3))+' '+months[Number(v.slice(0,2))-1]:''}
function html({id,name,label:caption,value='',required=false}){
 const month=valid(value)?value.slice(0,2):'',day=valid(value)?value.slice(3):'',r=required?' required':'';
 const opts=(a,v)=>a.map(([k,l])=>'<option value="'+esc(k)+'" '+(k===v?'selected':'')+'>'+esc(l)+'</option>').join('');
 return '<fieldset class="field birthday-field" data-birthday-field data-required="'+String(required)+'"><legend>'+esc(caption)+(required?' *':'')+'</legend><div class="birthday-pair"><label for="'+esc(id)+'-day">Day<select id="'+esc(id)+'-day" data-birthday-day'+r+'><option value="">Day</option>'+opts(Array.from({length:31},(_,i)=>[pad(i+1),i+1]),day)+'</select></label><label for="'+esc(id)+'-month">Month<select id="'+esc(id)+'-month" data-birthday-month'+r+'><option value="">Month</option>'+opts(months.map((m,i)=>[pad(i+1),m]),month)+'</select></label></div><input type="hidden" id="'+esc(id)+'" name="'+esc(name)+'" data-birthday-value value="'+esc(valid(value)?value:'')+'"></fieldset>'
}
function bind(root){
 for(const box of root.querySelectorAll('[data-birthday-field]')){
  const day=box.querySelector('[data-birthday-day]'),month=box.querySelector('[data-birthday-month]'),value=box.querySelector('[data-birthday-value]'),required=box.dataset.required==='true';
  const update=()=>{day.required=required||!!month.value;month.required=required||!!day.value;const v=month.value+'-'+day.value;day.setCustomValidity(day.value&&month.value&&!valid(v)?'Choose a valid day for this month.':'');value.value=valid(v)?v:''};
  day.onchange=month.onchange=update;update();
 }
}
const monthOptions=[['','All months'],['__unset','Not recorded'],...months.map((m,i)=>[pad(i+1),m])];
const monthMatch=(v,filter)=>!filter||(filter==='__unset'?!valid(v):valid(v)&&v.slice(0,2)===filter);
g.OasisBirthday={html,bind,valid,label,monthOptions,monthMatch};
})(window);
