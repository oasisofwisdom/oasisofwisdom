(function(){
'use strict';
// Dedicated recovery client. No shared portal session, analytics, or service worker.
const C=window.OASIS_CONFIG||{},KEY='oasis-password-recovery-pkce-v1',TTL=60*60*1000;
const screen=document.querySelector('#recovery-screen'),status=document.querySelector('#recovery-status');
let access='',factors=[],busy=false;
const base=C.supabaseUrl,redirect='https://www.oowbc.com.ng/reset-password.html';
const enabled=base==='https://tltsqzyrznlbeblruxno.supabase.co'&&location.origin==='https://www.oowbc.com.ng'&&!!C.supabaseAnonKey;
const say=(s)=>{status.textContent=s};
const b64=b=>btoa(String.fromCharCode(...b)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
function forget(){try{localStorage.removeItem(KEY)}catch{}}
function pending(){try{const p=JSON.parse(localStorage.getItem(KEY)||'null');return p&&/^[A-Za-z0-9_-]{43}$/.test(p.verifier)&&Number.isFinite(p.created)&&Date.now()>=p.created&&Date.now()-p.created<TTL?p:null}catch{return null}}
async function call(path,method,body,token=''){
 if(!enabled)throw Error('Recovery is unavailable on this address.');
 const h={apikey:C.supabaseAnonKey,'Content-Type':'application/json'};
 if(token)h.Authorization='Bearer '+token;
 const r=await fetch(base+'/auth/v1/'+path,{method,headers:h,body:body===undefined?undefined:JSON.stringify(body),cache:'no-store',redirect:'error',referrerPolicy:'no-referrer',signal:typeof AbortSignal.timeout==='function'?AbortSignal.timeout(15000):undefined});
 const data=await r.json().catch(()=>null);if(!r.ok){const e=Error('Request not completed');e.status=r.status;throw e}return data;
}
function disable(v){busy=v;const b=screen.querySelector('button[type=submit]');if(b)b.disabled=v}
function requestScreen(message=''){
 access='';factors=[];screen.innerHTML='<p>Enter your verified My Oasis email address. We will send a secure password reset link if your account is eligible.</p><form><label class="field">Email address<input type="email" name="email" required autocomplete="email"></label><button type="submit" class="btn">Send reset link</button></form><p class="ops-note">Open the email link in the same browser within one hour. If you use an installed app, open this page and the email link in the same normal browser.</p>';
 say(message);screen.querySelector('form').onsubmit=async e=>{
  e.preventDefault();if(busy)return;disable(true);
  try{
   const email=e.target.elements.email.value.trim();if(!email)return;
   const verifier=b64(crypto.getRandomValues(new Uint8Array(32))),challenge=b64(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(verifier))));
   // Do not request a link if browser storage is blocked. Email links open in a different tab.
   const record=JSON.stringify({verifier,created:Date.now()});localStorage.setItem(KEY,record);if(localStorage.getItem(KEY)!==record)throw Error('Storage unavailable');
   await call('recover?redirect_to='+encodeURIComponent(redirect),'POST',{email,code_challenge:challenge,code_challenge_method:'s256'});
   say('If this email is eligible, a reset link will arrive shortly. Check Spam and open it in this same browser.');
  }catch(err){forget();say(err.status===429?'Too many requests. Please wait before trying again.':'We could not request a reset link. Check your connection and browser storage, then try again or contact the church office.')}
  finally{disable(false)}
 };
}
async function endSession(scope='local'){
 const t=access;access='';if(!t)return true;
 try{await call('logout?scope='+scope,'POST',undefined,t);return true}catch{return false}
}
function passwordScreen(){
 screen.innerHTML='<p>Your recovery link has been verified. Choose a new password of at least eight characters.</p><form><label class="field">New password<input type="password" name="password" autocomplete="new-password" minlength="8" required></label><label class="field">Confirm new password<input type="password" name="confirm" autocomplete="new-password" minlength="8" required></label>'+(factors.length?'<label class="field">Six-digit authenticator code<input name="otp" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" required></label><p>For your security, your enrolled authenticator is still required.</p>':'')+'<button class="btn" type="submit">Change password</button></form><p class="ops-note">After the change, sign in again using the new password. Your roles and authenticator settings will not change.</p>';
 say('');
 screen.querySelector('form').onsubmit=async e=>{
  e.preventDefault();if(busy||!access)return;const v=e.target.elements,p=v.password.value;
  if(p.length<8||p!==v.confirm.value){say('Use at least eight characters and make sure both passwords match.');return}
  disable(true);
  try{
   if(factors.length){
    const factor=factors[0],otp=v.otp?.value||'';if(!/^\d{6}$/.test(otp))throw Error('Authenticator required');
    const path='factors/'+encodeURIComponent(factor.id);
    const challenge=await call(path+'/challenge','POST',{},access);
    const verified=await call(path+'/verify','POST',{challenge_id:challenge.id,code:otp},access);
    if(!verified?.access_token)throw Error('Authenticator not verified');access=verified.access_token;factors=[];
   }
   await call('user','PUT',{password:p},access);
   e.target.reset();const revoked=await endSession('global');forget();
   // Do not keep ordinary or recovery sessions from this tab after a reset.
   try{sessionStorage.removeItem('oasis-member-session');sessionStorage.removeItem('oasis-admin-session')}catch{}
   screen.innerHTML='<h2>Password changed</h2><p>Return to sign-in and use your new password.</p>';
   say(revoked?'Password updated. Please sign in again.':'Password updated. Remote sign-out could not be confirmed; close this tab and sign in again.');
  }catch(err){say(err.status===401?'Your recovery session has expired. Request another link.':'The password could not be changed. Check your password and authenticator code, then retry. If the problem persists, request another link.')}
  finally{disable(false)}
 };
}
async function init(){
 const q=new URLSearchParams(location.search),hash=new URLSearchParams(location.hash.slice(1));
 const code=q.get('code'),unexpected=hash.has('access_token')||hash.has('refresh_token')||q.has('token_hash');
 const error=q.has('error')||q.has('error_code')||hash.has('error')||hash.has('error_code');
 // Immediately strip sensitive callback parameters; never send them to other pages or analytics.
 if(location.search||location.hash)history.replaceState(null,'',location.pathname);
 if(!enabled){screen.textContent='Open this page at the official Oasis website to recover an account.';return}
 if(error||unexpected){forget();requestScreen('This reset link is invalid or expired. Request a new link.');return}
 if(!code){requestScreen();return}
 const saved=pending();forget();
 if(!saved||code.length>1024){requestScreen('This link must be opened in the browser that requested it. Please request a new link.');return}
 say('Verifying your secure link…');
 try{
  const r=await call('token?grant_type=pkce','POST',{auth_code:code,code_verifier:saved.verifier});
  if(!r?.access_token)throw Error('No session');access=r.access_token;
  const u=await call('user','GET',undefined,access);
  const verified=(u?.factors||[]).filter(x=>x.status==='verified');
  if(verified.some(x=>x.factor_type!=='totp'))throw Error('Unsupported authenticator');
  factors=verified.filter(x=>x.factor_type==='totp'&&/^[0-9a-f-]{36}$/i.test(x.id));
  if(factors.length!==verified.length)throw Error('Invalid authenticator');
  passwordScreen();
 }catch{await endSession();requestScreen('The recovery link could not be verified. Please request a new link.')}
}
init().catch(()=>{forget();requestScreen('Password recovery could not start. Please request a new link.')});
})();
