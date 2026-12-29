(function(g){
'use strict';
const A=g.OasisAPI,U=g.OasisOpsUI,{E,Q,field,select,form,modal,status,check}=U;
const button=(t,a,cls='outline')=>'<button type="button" class="btn '+cls+' small" data-recovery="'+E(a)+'">'+E(t)+'</button>';
const msg=(host,t,err=false)=>status(Q(host,'[data-recovery-status]'),t,err);
const signout=async()=>{try{await A.logout()}catch{}location.reload()};
document.addEventListener('click',e=>{if(!e.target.closest('[data-recovery-help]'))return;e.preventDefault();modal('Lost access to your authenticator?','<p>First sign in normally with your verified email and password. At the two-step verification screen, select <strong>Lost access to authenticator?</strong></p><p>If you have a backup authenticator, use it instead. If you saved your Oasis recovery codes, you can request a secure reset after verifying your registered email. Otherwise, request help from the church office.</p><p>Full-access administrators without a recovery code must use the authorised Supabase recovery procedure. Never send passwords, authenticator setup keys or recovery codes to anyone.</p>');});
function stepUp(exclude=''){
 return new Promise(async(resolve,reject)=>{
  let factors;try{factors=(await A.verifiedFactors()).filter(f=>f.factor_type==='totp'&&f.id!==exclude)}catch(e){return reject(e)}
  if(!factors.length)return reject(Error('No eligible authenticator is available.'));
  let completed=false;
  const d=modal('Verify your authenticator', '<p>For your security, enter a current code before making this change.</p>'+form(select('Device','factor',factors[0].id,factors.map((f,i)=>[f.id,f.friendly_name||'Authenticator '+(i+1)]),true)+field('Six-digit code','code','','text',true,'inputmode="numeric" autocomplete="one-time-code" maxlength="6" pattern="[0-9]{6}"'),'Verify'));
  d.addEventListener('close',()=>{if(!completed)reject(Error('Verification cancelled.'))});
  Q(d,'form').onsubmit=async e=>{e.preventDefault();const b=e.submitter,before=new FormData(e.target);b.disabled=true;try{const f=factors.find(x=>x.id===before.get('factor'));if(!f)throw Error('Choose an authenticator.');await A.verifyMfa(f.id,String(before.get('code')));completed=true;d.close();resolve()}catch(err){status(Q(d,'[data-modal-status]'),err.message,true);b.disabled=false}};
 });
}
async function requireEnrollment(host,complete){
 host.innerHTML='<div class="wrap narrow section"><div class="card portal-auth"><h1>Set up your authenticator</h1><p>Your account requires two-step protection before you can proceed. Install an authenticator app on your phone, then scan the setup QR code and enter the six-digit code.</p>'+button('Set up authenticator','enrol','')+button('Sign out','out')+'<div data-recovery-status aria-live="polite"></div></div></div>';
 Q(host,'[data-recovery="out"]').onclick=signout;
 Q(host,'[data-recovery="enrol"]').onclick=async e=>{e.target.disabled=true;try{await U.enrollMfa('Oasis primary device '+String(Date.now()).slice(-6),complete)}catch(err){msg(host,err.message,true)}finally{e.target.disabled=false}};
}
async function start(host,complete){
 const wrap=h=>{host.innerHTML='<div class="wrap narrow section"><div class="card portal-auth"><h1>Recover authenticator access</h1>'+h+'<div data-recovery-status aria-live="polite"></div><div class="ops-actions">'+button('Back to authenticator','back')+button('Sign out','out')+'</div></div></div>';Q(host,'[data-recovery="out"]').onclick=signout;Q(host,'[data-recovery="back"]').onclick=()=>U.mfaPrompt(host,complete)};
 wrap('<p>We will send a one-time code to the verified email already registered to your account. Choose how you would like to recover access.</p><div class="ops-actions">'+button('Use my offline recovery code','code','')+button('I have no recovery code — request help','assisted')+'</div><p class="ops-note">Neither your email alone nor a password reset can remove two-step verification. Full-access staff without an offline code need authorisation from the Supabase administrator.</p>');
 let ctx;try{ctx=await A.recoveryContext();if(ctx.last_status==='pending_review')msg(host,'Your previous recovery request is awaiting identity review.');else if(ctx.last_status==='provider_only')msg(host,'Your previous request requires the independent Supabase administrator.');else if(ctx.last_status==='failed')msg(host,'A previous reset could not be confirmed; contact the authorised administrator.',true)}catch(e){msg(host,e.message,true)}
 for(const mode of ['code','assisted'])Q(host,'[data-recovery="'+mode+'"]').onclick=async e=>{
  const b=e.target;b.disabled=true;try{
   const r=await A.recoveryAction({action:'start',mode});
   wrap('<p>Check your registered email (including spam). Enter the verification code within 15 minutes.'+(mode==='code'?' Then enter one of the offline recovery codes you generated earlier.':'')+'</p>'+form(field('Email verification code','email_code','','text',true,'autocomplete="one-time-code" maxlength="20" autocapitalize="characters" spellcheck="false"')+(mode==='code'?field('Offline Oasis recovery code','recovery_code','','password',true,'maxlength="60" autocomplete="off"'):'') ,mode==='code'?'Verify and reset authenticator':'Submit recovery request'));
   Q(host,'form').onsubmit=async e=>{e.preventDefault();const b=e.submitter,d=Object.fromEntries(new FormData(e.target));b.disabled=true;try{
    const result=await A.recoveryAction({action:'confirm',id:r.id,...d});
    if(result.status==='completed'){
     wrap('<div class="notice success">Your old authenticator has been removed. Sign in again with your password and enrol a new device. Your former recovery codes are invalid.</div>'+button('Sign in again','signin',''));Q(host,'[data-recovery="signin"]').onclick=signout;
    }else if(result.status==='provider_only'){
     wrap('<div class="notice">Your email has been verified, but this account has protected administrative access. No church dashboard user can reset it for you. Contact the independently authorised Supabase administrator.</div><p><a href="https://supabase.com/docs/guides/platform/multi-factor-authentication" target="_blank" rel="noopener">Supabase account recovery guidance</a></p>');
    }else{
     wrap('<div class="notice success">Your recovery request has been submitted. An authorised owner must independently verify your identity before approval. You will receive an email when the request is processed. Contact the church office for help.</div>');
    }
   }catch(err){msg(host,err.message,true);b.disabled=false}};
  }catch(err){msg(host,err.message,true);b.disabled=false}
 };
}
async function mountSecurity(host){
 host.innerHTML='<div class="card"><h2>Account security</h2><p>Loading authenticator settings…</p></div>';
 try{
  const c=await A.recoveryContext(),factors=await A.verifiedFactors();
  if(!host.isConnected)return;
  host.innerHTML='<div class="card"><h2>Account security</h2><p>Protect your account with a password and a six-digit code from an authenticator app.</p><h3>Authenticator devices</h3>'+
   (factors.length?'<ul>'+factors.map((f,i)=>'<li style="margin-bottom:12px"><strong>'+E(f.friendly_name||'Authenticator '+(i+1))+'</strong> · Verified '+(factors.length>1&&f.factor_type==='totp'?'<button type="button" class="btn small outline" data-remove-factor="'+E(f.id)+'">Remove</button>':'')+'</li>').join('')+'</ul>':'<p>No verified authenticator yet.</p>')+
   button(factors.length?'Add a backup authenticator':'Set up two-step verification','add','')+
   '<p class="ops-note">Set up a second device you control, and keep at least one authenticator available. Never share its setup key.</p><hr><h3>Offline recovery codes</h3><p>'+ (factors.length?(c.aal2?E(c.code_count)+' unused recovery code'+(c.code_count===1?'':'s')+' available. ':'Verify your authenticator to manage recovery codes. ')+'Generate eight one-use codes and store them safely offline. Each reset also needs your password and a fresh email verification. Generating a new set invalidates the previous one.':'Set up an authenticator first to create recovery codes.')+'</p>'+
   (factors.length?button(c.code_count?'Replace recovery codes':'Generate recovery codes','codes',''):'')+
   (c.protected?'<hr><h3>Emergency administrator recovery</h3><p>Keep a separate backup authenticator and offline Oasis recovery codes. Also secure the independent Supabase dashboard account and save its own platform recovery codes. No other church staff member can reset a protected account via this dashboard.</p><p><a href="https://supabase.com/dashboard/account/security" target="_blank" rel="noopener">Supabase account security</a> · <a href="https://supabase.com/docs/guides/platform/multi-factor-authentication" target="_blank" rel="noopener">Emergency recovery guidance</a></p>':'')+
   '<div data-recovery-status aria-live="polite"></div></div>';
  Q(host,'[data-recovery="add"]').onclick=async e=>{const b=e.target;b.disabled=true;try{
   if(factors.length)await stepUp();
   const d=modal('Name this authenticator',form(field('Device name','device',factors.length?'Backup phone':'Primary phone','text',true,'maxlength="45"'),'Continue'));
   U.bindForm(d,async data=>{const name=String(data.device||'').trim();if(!name)throw Error('Enter a device name.');d.close();await U.enrollMfa(name+' '+String(Date.now()).slice(-5),()=>mountSecurity(host));});
  }catch(err){msg(host,err.message,true)}finally{b.disabled=false}};
  if(Q(host,'[data-recovery="codes"]'))Q(host,'[data-recovery="codes"]').onclick=async e=>{
   if(c.code_count&&!confirm('Replace all previous unused codes? Only the new set will work.'))return;
   const b=e.target;b.disabled=true;try{
    await stepUp();const r=await A.recoveryAction({action:'generate'});
    const d=modal('Save your recovery codes now','<p><strong>These codes are shown only once.</strong> Store them offline somewhere only you can access. Do not email them to anyone. A successful reset invalidates the entire old set.</p><div class="ops-personal-value" style="font-family:monospace;overflow-wrap:anywhere">'+r.codes.map(v=>'<p>'+E(v)+'</p>').join('')+'</div><div class="ops-actions">'+button('Copy codes','copy')+button('Download text file','download')+button('I have saved them','saved','')+'</div>');
    Q(d,'[data-recovery="copy"]').onclick=async()=>{try{await navigator.clipboard.writeText(r.codes.join('\n'));status(Q(d,'[data-modal-status]'),'Codes copied. Clear your clipboard after saving.')}catch{status(Q(d,'[data-modal-status]'),'Copy manually or download.',true)}};
    Q(d,'[data-recovery="download"]').onclick=()=>U.download('oasis-private-recovery-codes.txt','PRIVATE — My Oasis recovery codes\nStore securely offline. Never share.\n\n'+r.codes.join('\n'),'text/plain');
    Q(d,'[data-recovery="saved"]').onclick=()=>d.close();
    d.addEventListener('close',()=>{r.codes.length=0;mountSecurity(host)});
   }catch(err){msg(host,err.message,true)}finally{b.disabled=false}};
  host.querySelectorAll('[data-remove-factor]').forEach(b=>b.onclick=async()=>{if(!confirm('Remove this authenticator? Keep your other device safe.'))return;b.disabled=true;try{await stepUp(b.dataset.removeFactor);await A.removeAuthenticator(b.dataset.removeFactor);await mountSecurity(host)}catch(err){msg(host,err.message,true);b.disabled=false}});
 }catch(err){host.innerHTML='<div class="card"><h2>Account security</h2><div class="notice error">'+E(err.message)+'</div>'+button('Try again','retry')+'</div>';Q(host,'[data-recovery="retry"]').onclick=()=>mountSecurity(host)}
}
async function mountReview(host){
 host.innerHTML='<div class="card"><h2>Authenticator recovery requests</h2><p>Only an authorised owner who has verified their authenticator can review requests. Confirm identity independently, for example in person or through a trusted church contact already on record. Never ask for the person’s password, codes or secret keys.</p><p>Owner and other protected accounts cannot be reset through this review screen; follow the independent Supabase recovery procedure.</p>'+button('Verify and load requests','load','')+'<div data-recovery-status aria-live="polite"></div><div data-review-list></div></div>';
 const list=Q(host,'[data-review-list]');
 async function load(){
  const result=await A.recoveryAction({action:'list'});if(!host.isConnected)return;
  list.innerHTML=result.requests.length?result.requests.map(r=>'<article class="card" style="margin-top:12px"><p><strong>'+E(r.email)+'</strong></p><p>'+E(r.mode==='code'?'Offline code recovery':'Assisted recovery')+' · '+E(r.status.replaceAll('_',' '))+'</p><p class="ops-note">Requested '+E(U.date(r.created_at))+' · Expires '+E(U.date(r.expires_at))+'</p>'+(r.review_note?'<p>Verification note: '+E(r.review_note)+'</p>':'')+(r.status==='pending_review'&&Date.parse(r.expires_at)>Date.now()?'<div class="ops-actions"><button class="btn small" data-review-approve="'+E(r.id)+'">Review and approve reset</button><button class="btn outline small" data-review-deny="'+E(r.id)+'">Decline</button></div>':'')+'</article>').join(''):'<p>No recovery requests.</p>';
  if(Array.isArray(result.audit)){list.insertAdjacentHTML('beforeend','<details class="card" style="margin-top:12px"><summary><strong>Recovery security activity log</strong></summary>'+U.table(['When','Activity','Actor','Account'],result.audit.map(x=>[E(U.date(x.occurred_at)),E(x.event.replaceAll('_',' ')),E(x.actor),E(x.target)]))+'</details>');}
  list.querySelectorAll('[data-review-approve],[data-review-deny]').forEach(b=>b.onclick=()=>{
   const approve=!!b.dataset.reviewApprove,id=b.dataset.reviewApprove||b.dataset.reviewDeny;
   const d=modal(approve?'Confirm independent identity review':'Decline recovery request','<p>'+(approve?'This permanently removes the old authenticator factors and invalidates old recovery codes. The person must enrol a new authenticator. Do not approve based solely on an email or phone call to a new number.':'Explain the decision briefly.')+'</p>'+form((approve?check('I independently verified this identity using a trusted existing record or in person.','identity'):'')+field('Verification or decision note (no passwords or sensitive documents)','note','','textarea',true,'minlength="12" maxlength="500"'),approve?'Approve authenticator reset':'Decline request'));
   U.bindForm(d,async data=>{if(approve&&data.identity!=='on')throw Error('Independently verify the identity before approving.');if(String(data.note||'').trim().length<12)throw Error('Write a short verification note of at least 12 characters.');await A.recoveryAction({action:approve?'approve':'deny',id,note:data.note,identity_confirmed:approve&&data.identity==='on'});d.close();msg(host,approve?'Reset completed. An account notice has been queued.':'Request declined.');await load()});
  });
 }
 Q(host,'[data-recovery="load"]').onclick=async e=>{e.target.disabled=true;try{await stepUp();await load()}catch(err){msg(host,err.message,true)}finally{e.target.disabled=false}};
}
g.OasisRecovery={start,requireEnrollment,mountSecurity,mountReview};
})(window);
