// Recovery key generation and verification happen only in the owner's browser.
(function(g){
'use strict';
const U=g.OasisOpsUI,A=g.OasisAPI,B=g.OasisBackup,{E,Q,date,btn,field,form,modal,status,download}=U,enc=new TextEncoder(),dec=new TextDecoder();
const rpc=(action,payload={})=>A.rpc('oasis_backup_admin',{action,payload},true);
const b64=b=>{let s='';const bytes=new Uint8Array(b);for(let i=0;i<bytes.length;i+=8192)s+=String.fromCharCode(...bytes.subarray(i,i+8192));return btoa(s)};
const bytes=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
const digest=async data=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',data)),b=>b.toString(16).padStart(2,'0')).join('');
async function generateRecovery(pass){
 const pair=await crypto.subtle.generateKey({name:'RSA-OAEP',modulusLength:3072,publicExponent:new Uint8Array([1,0,1]),hash:'SHA-256'},true,['encrypt','decrypt']);
 const spki=await crypto.subtle.exportKey('spki',pair.publicKey),key_id=await digest(spki),private_jwk=await crypto.subtle.exportKey('jwk',pair.privateKey);
 return B.encrypt({format:'oasis-recovery-key-v1',key_id,public_spki:b64(spki),private_jwk},pass);
}
async function openRecovery(file,pass){
 const k=await B.decrypt(file,pass);
 if(k.format!=='oasis-recovery-key-v1'||!k.private_jwk||typeof k.public_spki!=='string'||await digest(bytes(k.public_spki))!==k.key_id)throw Error('This recovery key is not recognised.');
 const pub=await crypto.subtle.importKey('spki',bytes(k.public_spki),{name:'RSA-OAEP',hash:'SHA-256'},false,['encrypt']);
 const priv=await crypto.subtle.importKey('jwk',k.private_jwk,{name:'RSA-OAEP',hash:'SHA-256'},false,['decrypt']);
 if(pub.algorithm.modulusLength<3072||priv.algorithm.modulusLength<3072)throw Error('Invalid recovery key.');
 const test=crypto.getRandomValues(new Uint8Array(32)),cipher=await crypto.subtle.encrypt({name:'RSA-OAEP'},pub,test),verified=new Uint8Array(await crypto.subtle.decrypt({name:'RSA-OAEP'},priv,cipher));
 if(verified.some((v,i)=>v!==test[i]))throw Error('Recovery key failed verification.');
 return {privateKey:priv,public_spki:k.public_spki,key_id:k.key_id};
}
async function decryptSnapshot(text,recovery){
 const box=JSON.parse(text);
 if(box.format!=='oasis-automatic-backup-v1'||box.key_id!==recovery.key_id||!/^[a-f0-9-]{36}$/.test(box.id))throw Error('This backup does not match the recovery key.');
 const raw=await crypto.subtle.decrypt({name:'RSA-OAEP'},recovery.privateKey,bytes(box.encrypted_key));
 const key=await crypto.subtle.importKey('raw',raw,'AES-GCM',false,['decrypt']);
 const iv=bytes(box.iv);if(iv.length!==12)throw Error('Invalid encrypted backup.');
 const clear=await crypto.subtle.decrypt({name:'AES-GCM',iv,additionalData:enc.encode('Oasis automatic backup v1:'+box.id+':'+box.key_id)},key,bytes(box.data));
 const data=JSON.parse(dec.decode(clear));
 if(data.format!=='oasis-operations-snapshot-v2'||!data.tables||!Array.isArray(data.tables['public.members'])||!Array.isArray(data.auth_accounts))throw Error('Invalid backup format.');
 return data;
}
const fileText=async (f,name)=>{const file=f.elements[name]?.files?.[0];if(!file||file.size>25000000)throw Error('Choose the requested file (under 25 MB).');return file.text()};
function setup(onDone){
 const d=modal('Set up automatic encrypted backups','<p>Generate a recovery key, save it securely, then verify it. Only the public encryption key is sent to Supabase. Keep the recovery-key file outside the backup folder and its passphrase separate. If both are lost, these backups cannot be decrypted.</p><div data-auto-stage>'+form(field('Recovery passphrase (at least 14 characters)','pass','','password',true,'autocomplete="new-password" minlength="14"')+field('Confirm passphrase','confirm','','password',true,'autocomplete="new-password" minlength="14"'),'Generate and download recovery key')+'</div><div data-auto-result aria-live="polite"></div>');
 const result=()=>Q(d,'[data-auto-result]');
 let expected='';
 function stage2(){
  Q(d,'[data-auto-stage]').innerHTML='<p><strong>Now select the downloaded recovery-key file and enter the same passphrase.</strong> This verifies that you can actually recover your backups.</p>'+form('<label class="field">Recovery key file<input type="file" name="keyfile" accept=".oasiskry,application/json" required></label>'+field('Recovery passphrase','pass','','password',true,'autocomplete="current-password" minlength="14"'),'Verify key and enable weekly backups');
  Q(d,'form').onsubmit=async e=>{e.preventDefault();e.submitter.disabled=true;try{const f=e.target,k=await openRecovery(await fileText(f,'keyfile'),f.elements.pass.value);if(k.key_id!==expected)throw Error('Select the recovery key just generated.');await rpc('configure',{public_spki:k.public_spki,key_id:k.key_id});f.reset();status(result(),'Automatic weekly backups enabled. The first encrypted snapshot has been requested.');onDone?.();Q(d,'[data-auto-stage]').innerHTML=''}catch(err){status(result(),err.message,true)}finally{e.submitter.disabled=false}};
 }
 Q(d,'form').onsubmit=async e=>{e.preventDefault();e.submitter.disabled=true;try{const f=e.target,pass=f.elements.pass.value;if(pass.length<14||pass!==f.elements.confirm.value)throw Error('Use matching passphrases of at least 14 characters.');const file=await generateRecovery(pass),k=await openRecovery(file,pass);expected=k.key_id;download('oasis-recovery-key-'+expected.slice(0,12)+'.oasiskry',file);f.reset();stage2();status(result(),'Recovery key generated. Save the downloaded file safely before continuing.')}catch(err){status(result(),err.message,true)}finally{e.submitter.disabled=false}};
}
function verify(onDone){
 const d=modal('Verify automatic backup','<p>Verification decrypts the encrypted snapshot locally with the recovery key. No private data is uploaded or restored. Keep the key file and passphrase separate from the backups.</p>'+form('<label class="field">Automatic backup file<input type="file" name="backup" accept=".oasisauto,application/json" required></label><label class="field">Recovery key file<input type="file" name="keyfile" accept=".oasiskry,application/json" required></label>'+field('Recovery passphrase','pass','','password',true,'autocomplete="current-password" minlength="14"'),'Verify backup locally')+'<div data-auto-result aria-live="polite"></div>');
 Q(d,'form').onsubmit=async e=>{e.preventDefault();e.submitter.disabled=true;try{const f=e.target,k=await openRecovery(await fileText(f,'keyfile'),f.elements.pass.value),text=await fileText(f,'backup'),data=await decryptSnapshot(text,k),box=JSON.parse(text),sha256=await digest(enc.encode(text));try{await rpc('verify',{id:box.id,sha256})}catch{/* independent older backup may no longer be in the live system */}status(Q(d,'[data-auto-result]'),'Verified: '+data.tables['public.members'].length+' member records, '+data.tables['public.submissions'].length+' form submissions, '+data.auth_accounts.length+' login account references. No production records were changed.');f.reset();onDone?.()}catch(err){status(Q(d,'[data-auto-result]'),err.message,true)}finally{e.submitter.disabled=false}};
}
function show(el){
 if(!el)return;
 const action=(label,a,id='')=>'<button type="button" class="btn outline small" data-backup-action="'+E(a)+'" data-id="'+E(id)+'">'+E(label)+'</button>';
 const stamp=v=>v?date(v):'Not recorded';
 const offline='<p><a class="btn small outline" href="../backup-recovery.html" target="_blank" rel="noopener">Offline recovery tool</a></p>';
 let seq=0;
 el.innerHTML='<div class="card ops-section"><h3>Automatic encrypted backups</h3><p>Checking live backup status…</p></div>';
 async function load(){
  const request=++seq;
  try{const d=await rpc('status');if(!el.isConnected||request!==seq)return;
   const copies=Array.isArray(d.copies)?d.copies:[],latest=copies[0],offsite=copies.find(b=>b.offsite_copied_at),verified=copies.find(b=>b.verified_at);
   const state=!d.configured?'Not set up':!d.enabled?'Paused':d.last_error?'Needs attention':'Enabled';
   const overdue=d.enabled&&d.next_at&&Date.now()-Date.parse(d.next_at)>60*60*1000;
   const drive=!d.offsite_folder_url?'Not configured':!d.offsite_sync_authorized?'Not authorized':offsite?'Authorized — copy recorded':'Authorized — awaiting first copy';
   el.innerHTML='<div class="card ops-section"><h3>Automatic encrypted backups</h3><div class="ops-grid">'+
   U.stat('Weekly schedule',state)+U.stat('Latest encrypted snapshot',stamp(latest?.created_at))+U.stat('Latest independent copy',stamp(offsite?.offsite_copied_at))+'</div>'+
   '<p><strong>Next backup:</strong> '+E(d.enabled&&d.next_at?date(d.next_at):'Not scheduled')+' · <strong>Last worker attempt:</strong> '+E(stamp(d.last_attempt))+'</p><p><strong>Latest local decryption check:</strong> '+E(stamp(verified?.verified_at))+'</p>'+
   (!d.configured?'<p class="notice">Automatic backups are not running yet. Create, download and verify your private recovery key to activate them. Keep the key and its passphrase separate from the backup folder.</p>'+action('Set up automatic backups','setup'):(d.enabled?action('Request backup now','request'): '')+action(d.enabled?'Pause weekly backups':'Resume weekly backups',d.enabled?'pause':'resume')+action('Verify automatic backup','verify')+'<p class="ops-note">Recovery key ID: '+E(d.key_id?.slice(0,12)||'Unknown')+'…</p>')+
   action('Refresh status','refresh')+
   (d.last_error?'<p class="notice error">'+E(d.last_error)+'</p>':overdue?'<p class="notice error">The next backup is overdue. Refresh and check with your administrator if it remains pending.</p>':'')+
   '<h4>Independent Google Drive copies</h4><p><strong>Status:</strong> '+E(drive)+'</p>'+
   (d.offsite_folder_url&&/^https:\/\/drive\.google\.com\/drive\/folders\/[A-Za-z0-9_-]+$/.test(d.offsite_folder_url)?'<p><a class="btn small outline" href="'+E(d.offsite_folder_url)+'" target="_blank" rel="noopener">Open private backup folder</a></p>':'')+
   (d.configured&&d.offsite_folder_url?action(d.offsite_sync_authorized?'Stop off-site copying':'Authorize private Drive copies',d.offsite_sync_authorized?'offsite-off':'offsite-on'):'')+
   '<p class="ops-note">The daily external copy task records a copy only after transfer and checksum checks. Authorization or a scheduled task alone does not prove a successful copy.</p>'+
   (copies.length?'<h4>Backup history</h4>'+copies.map(b=>'<div class="card ops-section"><strong>'+E(date(b.created_at))+'</strong><p>'+E(Math.round(b.size_bytes/1024))+' KB · '+E(b.offsite_copied_at?'Drive copied '+date(b.offsite_copied_at):'Drive copy not recorded')+' · '+E(b.verified_at?'Decryption verified '+date(b.verified_at):'Decryption not yet checked')+'</p>'+action('Download encrypted snapshot','download',b.id)+'</div>').join(''):'<p>No automatic snapshots recorded.</p>')+
   '<h4>Secure recovery</h4><p>Use your saved recovery key and passphrase to verify or decrypt a snapshot offline. Recovery is not an automatic production restore; the authorized database administrator must review a restore in a separate environment first.</p>'+offline+
   '<p class="ops-note">Application snapshots include membership, form, ministry, programme, exam data and login-account references. They are not full PostgreSQL backups and exclude passwords, session tokens, MFA secrets, active access codes and uploaded storage files.</p><div data-auto-status aria-live="polite"></div></div>';
  }catch(err){if(!el.isConnected||request!==seq)return;const m=String(err?.message||'Status unavailable');el.innerHTML='<div class="card ops-section"><h3>Automatic encrypted backups</h3><p class="notice error">Status unavailable: '+E(m)+'</p><p>Backup controls require an owner account verified with an authenticator. Set up two-step verification in the security section, or sign out and sign back in with your authenticator code, then refresh. No backup status has been assumed.</p>'+action('Refresh status','refresh')+offline+'<div data-auto-status aria-live="polite"></div></div>'}
 }
 el.addEventListener('click',async e=>{const t=e.target.closest('[data-backup-action]');if(!t||!el.contains(t))return;e.stopPropagation();t.disabled=true;try{
  const a=t.dataset.backupAction;if(a==='refresh'){await load();return}if(a==='setup')setup(load);else if(a==='verify')verify(load);else if(a==='download'){const b=await rpc('download',{id:t.dataset.id});if(!b?.envelope||await digest(enc.encode(b.envelope))!==b.sha256)throw Error('Backup checksum does not match.');download('oasis-weekly-'+t.dataset.id+'.oasisauto',b.envelope);status(Q(el,'[data-auto-status]'),'Download prepared. Keep a private independent copy.')}else if(a==='offsite-on'||a==='offsite-off'){if(a==='offsite-on'&&!confirm('Confirm that the linked Google Drive account is church-controlled and authorized to hold encrypted church backups. No recovery key or passphrase will be copied.'))return;await rpc('authorize_offsite',{enabled:a==='offsite-on'});await load();status(Q(el,'[data-auto-status]'),a==='offsite-on'?'Independent encrypted backup copying authorized.':'Off-site copying paused. Existing files remain.')}else if(['pause','resume','request'].includes(a)){if(a==='pause'&&!confirm('Pause weekly backup generation? Existing encrypted snapshots remain.'))return;await rpc(a);await load();status(Q(el,'[data-auto-status]'),a==='request'?'Backup requested. Refresh in a few minutes.':'Backup schedule updated.')}
 }catch(err){status(Q(el,'[data-auto-status]'),err.message,true)}finally{t.disabled=false}});
 load();
}
g.OasisAutomaticBackups={show,generateRecovery,openRecovery,decryptSnapshot,digest};
})(window);
