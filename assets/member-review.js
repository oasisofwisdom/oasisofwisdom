/* Client-side preview only; final approval and identity checks are enforced by the database. */
(function(g){
'use strict';
const has=v=>v!==undefined&&v!==null&&['string','number','boolean'].includes(typeof v)&&String(v).trim()!=='';
const phone=v=>{let n=String(v??'').replace(/\D/g,'');return /^234\d{10}$/.test(n)?'0'+n.slice(3):/^\d{10}$/.test(n)?'0'+n:n};
const name=v=>String(v??'').toLowerCase().replace(/[\p{P}\s]+/gu,' ').trim().split(/ +/).filter(Boolean).sort().join(' ');
const email=v=>String(v??'').trim().toLowerCase();
const same=(key,a,b)=>has(a)&&has(b)&&(['phone','alternate_phone','whatsapp_phone'].includes(key)?phone(a)===phone(b):String(a).trim().toLowerCase()===String(b).trim().toLowerCase());
const core=['full_name','phone','email'];
const value=(m,k)=>m?(core.includes(k)?m[k]:Object.hasOwn(m.details||{},k)?m.details[k]:undefined):undefined;
function candidates(data,members){let n=name(data.full_name), e=email(data.email), numbers=[phone(data.phone),phone(data.alternate_phone),phone(data.whatsapp_phone)].filter(p=>p.length>=7);
return members.map(m=>({member_id:m.id,contact_match:(!!e&&e===email(m.email))||numbers.some(p=>[phone(m.phone),phone(m.details?.alternate_phone),phone(m.details?.whatsapp_phone)].includes(p)),name_match:!!n&&n===name(m.full_name)})).filter(x=>x.contact_match||x.name_match).sort((a,b)=>Number(b.contact_match)-Number(a.contact_match)||Number(b.name_match)-Number(a.name_match))}
function rows(data,m){return Object.entries(data).filter(([,v])=>has(v)).map(([key,submitted])=>{const existing=value(m,key);return {key,submitted,existing,kind:!m||!has(existing)?'new':same(key,existing,submitted)?'same':'changed'}})}
const visitorFields=new Set(['full_name','phone','whatsapp_phone','alternate_phone','email','birthday_month_day','preferred_title','other_title','gender','marital_status','work_study_status','area','interested_unit']);
function profileData(sub){return sub.category==='visitor'?Object.fromEntries(Object.entries(sub.data).filter(([k])=>visitorFields.has(k))):sub.data}
function matchType(sub,all){if(!['membership','visitor'].includes(sub.category))return '';if(sub.status==='merged')return sub.duplicate_submission?'repeat':'imported';let c=candidates(sub.data,all);return c.length>1?'ambiguous':c.length===1?(c[0].contact_match&&c[0].name_match?'contact_name':'possible'):sub.duplicate_submission?'possible':sub.category==='visitor'?'visitor_new':'new'}
const labels={visitor_new:'No register match',new:'New member',contact_name:'Contact + name match',possible:'Possible duplicate',ambiguous:'Multiple matches',repeat:'Repeat submission',imported:'Processed'};
g.OasisMemberReview={has,phone,name,same,value,candidates,rows,profileData,matchType,labels};
})(window);
