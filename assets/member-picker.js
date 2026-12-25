// Search only the already-authorised member records held in the admin session.
(function(g){
'use strict';
const clean=v=>String(v??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
const digits=v=>String(v??'').replace(/\D/g,'');
const local=v=>{const n=digits(v);return /^234\d{10}$/.test(n)?'0'+n.slice(3):/^\d{10}$/.test(n)?'0'+n:n};
const phones=m=>[m.phone,m.details?.whatsapp_phone].filter(Boolean);
function filter(rows,query){
 const q=clean(query).trim();
 if(!q)return rows;
 const terms=q.split(/\s+/);
 return rows.filter(m=>{
  const words=clean([m.full_name,m.email].filter(Boolean).join(' '));
  const numbers=phones(m).flatMap(p=>{const n=local(p);return [digits(p),n,...(/^0\d{10}$/.test(n)?['234'+n.slice(1),n.slice(1)]:[])]});
  const matchesNumber=v=>{const d=digits(v);return d.length>0&&numbers.some(n=>n.includes(d)||n.includes(local(d)))};
  if(/^[+\d\s().-]+$/.test(q))return matchesNumber(q);
  return terms.every(term=>words.includes(term)||(/^[+\d().-]+$/.test(term)&&matchesNumber(term)));
 });
}
function results(rows,query,selected='',limit=30){
 const matched=filter(rows,query),visible=matched.slice(0,limit),chosen=rows.find(m=>String(m.id)===String(selected));
 if(chosen&&!visible.some(m=>m.id===chosen.id))visible.unshift(chosen);
 return {visible,total:matched.length,pinned:!!chosen&&!matched.some(m=>m.id===chosen.id)};
}
// Exact signals are suggestions only; never create or link a member record.
const normalizedName=v=>clean(v).replace(/[^\p{L}\p{N}]+/gu,' ').trim().split(/\s+/).filter(Boolean).sort().join(' ');
const emailKey=v=>String(v||'').trim().toLowerCase();
const phoneKey=v=>{const d=digits(v);return d.length>=7&&d.length<=15?local(d):''};
function suggest(rows,applicant){
 const name=normalizedName(applicant.display_name),email=emailKey(applicant.email),phone=phoneKey(applicant.call_phone);
 return rows.map(member=>{
  const reasons=[];let score=0;
  if(email&&email===emailKey(member.email)){reasons.push('Same email');score+=4}
  if(phone&&phones(member).some(p=>phoneKey(p)===phone)){reasons.push('Same phone number');score+=4}
  if(name&&name===normalizedName(member.full_name)){reasons.push('Same full name');score+=2}
  return {member,reasons,score};
 }).filter(x=>x.score).sort((a,b)=>b.score-a.score||String(a.member.full_name).localeCompare(String(b.member.full_name)));
}
function label(m){
 return [m.full_name,m.phone&&('Call: '+m.phone),m.details?.whatsapp_phone&&('WhatsApp: '+m.details.whatsapp_phone),m.email].filter(Boolean).join(' · ');
}
g.OasisMemberPicker={filter,results,label,suggest};
})(window);
