/* Private, account-scoped offline journal. Never sends queued changes for another account. */
(function(root){
const key=uid=>'oasis-pwa-journal-v1:'+uid;
const read=uid=>{try{return JSON.parse(localStorage.getItem(key(uid))||'null')||{rows:[],queue:[]}}catch{return {rows:[],queue:[]}}};
const write=(uid,state)=>localStorage.setItem(key(uid),JSON.stringify(state));
const fields=p=>Object.fromEntries(['kind','ref','title','body','color','bookmarked'].map(k=>[k,p[k]??(k==='bookmarked'?false:'')]));
const same=(a,b)=>Object.keys(fields(a)).every(k=>fields(a)[k]===fields(b)[k]);
const locks=new Map();
async function doAccess({uid,online,action,payload={},remote}){
 if(!uid)throw Error('Sign in to use your private journal.');
 let state=read(uid);
 async function sync(){
  if(!online)return;
  let server;try{server=await remote('list')}catch(e){if(!navigator.onLine)return;throw e}
  if(!Array.isArray(server))throw Error('Invalid journal response.');
  for(const q of state.queue){
   const current=server.find(x=>x.id===q.id);
   try{
    if(q.action==='delete'){
     if(current){await remote('delete',{id:q.id,expected_updated_at:q.expected});server=server.filter(x=>x.id!==q.id)}
    }else{
     if(q.expected&&current&&same(current,q.draft)){} // previous successful request with lost response
     else if(q.expected&&(!current||current.updated_at!==q.expected)){q.conflict=true;continue}
     else if(!q.expected&&server.some(x=>same(x,q.draft)&&Date.parse(x.created_at)>=Date.parse(q.queued_at)-1000)){}
     else{const saved=await remote('save',{...q.draft,...(q.expected?{id:q.id,expected_updated_at:q.expected}:{})});server=[saved,...server.filter(x=>x.id!==saved.id)]}
    }
    q.done=true;
   }catch(e){if(/changed on another|unavailable/i.test(e.message||''))q.conflict=true;else break}
  }
  state.queue=state.queue.filter(q=>!q.done);state.rows=server;write(uid,state);
 }
 function view(){const rows=state.rows.filter(x=>!state.queue.some(q=>q.id===x.id&&!q.conflict));for(const q of state.queue){if(q.action==='save')rows.unshift({...q.draft,id:q.conflict?'conflict:'+q.id:q.id,created_at:q.queued_at,updated_at:q.queued_at,_pending:true,_conflict:!!q.conflict})}return rows}
 if(action==='list'){try{await sync()}catch(e){if(!state.rows.length&&!state.queue.length)throw e}return view()}
 if(action==='delete'&&String(payload.id).startsWith('conflict:')){state.queue=state.queue.filter(q=>q.id!==String(payload.id).slice(9));write(uid,state);return {ok:true}}
 if(action==='save'&&String(payload.id||'').startsWith('conflict:'))throw Error('This is an offline conflict copy. Copy the text to a new note before removing it.');
 if(action==='save'||action==='delete'){
  const existing=state.queue.find(q=>q.id===payload.id);
  if(online&&!existing){try{const result=await remote(action,payload);state.rows=state.rows.filter(x=>x.id!==(payload.id||result.id));if(action==='save')state.rows.unshift(result);write(uid,state);return result}catch(e){if(navigator.onLine)throw e}}
  const id=payload.id||crypto.randomUUID(),draft=fields(payload),queued_at=new Date().toISOString();
  if(action==='save'&&draft.kind==='note'&&(!draft.title.trim()||!draft.body.trim()))throw Error('Add a title and note text.');
  if(action==='delete'&&existing&&!existing.expected){state.queue=state.queue.filter(q=>q!==existing);write(uid,state);return {ok:true}}
  const q={action,id,expected:existing?existing.expected:payload.expected_updated_at||null,draft,queued_at};
  state.queue=state.queue.filter(x=>x.id!==id);state.queue.push(q);write(uid,state);
  if(online)await sync().catch(()=>{});
  return action==='delete'?{ok:true}:view().find(x=>x.id===id)||state.rows.find(x=>same(x,draft))||{...draft,id,updated_at:queued_at,_pending:true};
 }
 throw Error('Invalid journal action');
}
const api={pending:uid=>read(uid).queue.length,access:options=>{const uid=options.uid;if(!uid)return Promise.reject(Error('Sign in first.'));const prior=locks.get(uid)||Promise.resolve();const next=prior.catch(()=>{}).then(()=>doAccess(options));locks.set(uid,next);return next.finally(()=>{if(locks.get(uid)===next)locks.delete(uid)})}};
root.OasisJournal=api;
})(globalThis);
