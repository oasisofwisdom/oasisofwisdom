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
function label(m){
 return [m.full_name,m.phone&&('Call: '+m.phone),m.details?.whatsapp_phone&&('WhatsApp: '+m.details.whatsapp_phone),m.email].filter(Boolean).join(' · ');
}
g.OasisMemberPicker={filter,results,label};
})(window);
