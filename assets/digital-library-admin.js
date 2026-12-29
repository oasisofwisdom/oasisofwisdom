(function(g){
'use strict';
const A=g.OasisAPI,L=g.OasisDigitalLibrary,categories=L.categories;
const root=document.querySelector('#library-admin'),E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const api=(a,p={})=>A.rpc('oasis_library',{p_action:a,p_data:p},true);
const utcDay=()=>new Date().toLocaleDateString('sv-SE',{timeZone:'Africa/Lagos'});
const googleBase='https://www.googleapis.com/drive/v3',scope='https://www.googleapis.com/auth/drive.file';
const folderMarker='oasis-public-library-v1',maxBytes=50*1024*1024;
let owner=false,settings={},items=[],token='',expires=0,googleEmail='',folder='',gisLoaded=null,client=null,filter='',editing=null,uploaded=null;
const el=(s)=>root.querySelector(s),msg=(v,bad=false)=>{const n=el('[data-la-status]');if(n){n.textContent=v;n.classList.toggle('error',bad)}};
function driveLink(text){
 let u;try{u=new URL(text.trim())}catch{throw Error('Paste the Google Drive PDF share link.')}
 if(u.protocol!=='https:'||u.hostname!=='drive.google.com')throw Error('Use a Google Drive file link, not a folder or other website.');
 const id=u.pathname.match(/^\/file\/d\/([A-Za-z0-9_-]{10,150})(?:\/|$)/)?.[1]||((u.pathname==='/open'||u.pathname==='/uc')?u.searchParams.get('id'):'');
 const rk=u.searchParams.get('resourcekey')||u.searchParams.get('resourceKey')||'';
 if(!/^[A-Za-z0-9_-]{10,150}$/.test(id||'')||rk&&!/^[A-Za-z0-9_-]{1,160}$/.test(rk))throw Error('Use a single Google Drive PDF file link, not a folder.');
 return {drive_id:id,resource_key:rk,drive_managed:false,file_bytes:''};
}
function connected(){return !!token&&Date.now()<expires&&googleEmail===settings.drive_email}
function clearToken(){token='';expires=0;googleEmail='';folder='';client=null}
async function googleRequest(url,init={}){
 if(!token||Date.now()>=expires)throw Error('Connect the church Google Drive account again.');
 const parsed=new URL(url);if(parsed.protocol!=='https:'||parsed.hostname!=='www.googleapis.com')throw Error('Invalid Google API endpoint.');
 const res=await fetch(parsed.href,{...init,headers:{Authorization:'Bearer '+token,...(init.headers||{})},cache:'no-store',referrerPolicy:'no-referrer'});
 if(!res.ok){if(res.status===401)clearToken();let reason='Google Drive request failed ('+res.status+').';try{const j=await res.json();if(j.error?.message)reason=String(j.error.message).slice(0,300)}catch{}throw Error(reason)}
 return res;
}
const driveJson=(url,init={})=>googleRequest(url,{...init,headers:{'Content-Type':'application/json',...(init.headers||{})}}).then(r=>r.status===204?{}:r.json());
function loadGIS(){
 if(g.google?.accounts?.oauth2)return Promise.resolve();
 if(gisLoaded)return gisLoaded;
 gisLoaded=new Promise((resolve,reject)=>{const s=document.createElement('script');s.src='https://accounts.google.com/gsi/client';s.async=true;s.onload=resolve;s.onerror=()=>{gisLoaded=null;reject(Error('Google sign-in could not load.'))};document.head.append(s)});
 return gisLoaded;
}
async function ensurePrivateFolder(id){
 const f=await driveJson(googleBase+'/files/'+encodeURIComponent(id)+'?fields=id,mimeType,trashed,ownedByMe,appProperties,parents');
 if(f.trashed||!f.ownedByMe||f.mimeType!=='application/vnd.google-apps.folder'||f.appProperties?.oasisLibrary!==folderMarker)throw Error('The configured library folder is not a private folder created by Oasis. Import existing Drive links instead.');
 const permissions=await driveJson(googleBase+'/files/'+encodeURIComponent(id)+'/permissions?fields=permissions(type,role)&pageSize=100');
 if((permissions.permissions||[]).some(p=>p.role!=='owner'))throw Error('The upload folder is shared. Make the folder private in Google Drive before uploading drafts.');
 return f.id;
}
async function initFolder(){
 if(settings.folder_id){folder=await ensurePrivateFolder(settings.folder_id);return}if(!owner)throw Error('Ask the owner to configure the private Drive folder first, or import an approved public PDF link.');
 const q="trashed = false and mimeType = 'application/vnd.google-apps.folder' and appProperties has { key='oasisLibrary' and value='"+folderMarker+"' }";
 const found=await driveJson(googleBase+'/files?'+new URLSearchParams({q,fields:'files(id,name,ownedByMe),nextPageToken',pageSize:'100'}));
 const own=(found.files||[]).filter(x=>x.ownedByMe);if(own.length>1)throw Error('More than one Oasis Library folder exists. Ask the church administrator to resolve the duplicates.');
 const f=own[0]||await driveJson(googleBase+'/files?fields=id,name,ownedByMe',{method:'POST',body:JSON.stringify({name:'Oasis Digital Library',mimeType:'application/vnd.google-apps.folder',appProperties:{oasisLibrary:folderMarker}})});
 folder=await ensurePrivateFolder(f.id);
 await api('folder',{folder_id:folder,email:googleEmail});settings.folder_id=folder;
}
function updateConnection(){
 const n=el('[data-la-connection]');if(!n)return;
 n.textContent=connected()?'Connected to '+googleEmail+(folder?' · Private library folder ready':' · Connecting folder…'):(settings.google_client_id?'Direct upload is not connected. Connect the configured church Google account.':'Direct upload is not configured. You can still publish existing public Drive PDF links.');
 const b=el('[data-la-connect]');if(b)b.disabled=!settings.google_client_id||!settings.drive_email;
 const status=el('[data-la-drive-ready]');if(status)status.textContent=connected()&&folder?'Direct upload ready.':'Connect Google Drive before uploading, or use an existing link.';
}
async function connect(){
 if(!settings.google_client_id||!settings.drive_email)throw Error('Save the Google OAuth client ID and church Drive account first.');
 if(!g.google?.accounts?.oauth2){await loadGIS();msg('Google sign-in is ready. Click Connect Google Drive again.');return}
 clearToken();updateConnection();
 client=g.google.accounts.oauth2.initTokenClient({client_id:settings.google_client_id,scope,include_granted_scopes:false,callback:async response=>{
  try{if(response.error||!response.access_token)throw Error(response.error_description||'Google Drive authorization was cancelled.');if(!g.google.accounts.oauth2.hasGrantedAllScopes(response,scope))throw Error('The required per-file Google Drive permission was not granted.');
   token=response.access_token;expires=Date.now()+Math.max(0,(Number(response.expires_in)||3600)-60)*1000;
   const info=await driveJson(googleBase+'/about?fields=user(emailAddress,displayName)');
   googleEmail=String(info.user?.emailAddress||'').toLowerCase();
   if(googleEmail!==settings.drive_email){clearToken();throw Error('The selected Google account does not match the configured church account. No file was uploaded.')}
   await initFolder();updateConnection();msg('Church Google Drive connected. PDF uploads are ready.');
  }catch(err){clearToken();updateConnection();msg(err.message,true)}
 },error_callback:()=>{clearToken();updateConnection();msg('Google sign-in was closed or blocked. Try again.',true)}});
 client.requestAccessToken({prompt:'select_account'});
}
async function verifyPDF(file){
 if(!file||!file.size||file.size>maxBytes)throw Error('Choose a PDF file under 50 MB.');
 const signature=new TextDecoder().decode(await file.slice(0,1024).arrayBuffer());
 if(!signature.includes('%PDF-')||!(/\.pdf$/i.test(file.name)))throw Error('Choose a valid PDF document.');
}
function safeDriveId(v){return /^[A-Za-z0-9_-]{10,150}$/.test(String(v||''))}
async function upload(file){
 if(!connected()||!folder)throw Error('Connect the church Google Drive account before uploading.');
 await verifyPDF(file);await ensurePrivateFolder(folder);
 msg('Uploading PDF directly to Google Drive…');
 const meta={name:file.name.slice(0,180),mimeType:'application/pdf',parents:[folder],appProperties:{oasisLibrary:folderMarker}};
 const start=await googleRequest('https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id,name,mimeType,size,resourceKey,parents,ownedByMe,appProperties',{method:'POST',headers:{'Content-Type':'application/json','X-Upload-Content-Type':'application/pdf','X-Upload-Content-Length':String(file.size)},body:JSON.stringify(meta)});
 const location=start.headers.get('Location');if(!location)throw Error('Google did not return an upload session. Please retry.');
 const loc=new URL(location);if(loc.hostname!=='www.googleapis.com'||loc.protocol!=='https:'||!loc.pathname.startsWith('/upload/drive/'))throw Error('Invalid upload session.');
 const uploadedFile=await googleRequest(loc.href,{method:'PUT',headers:{'Content-Type':'application/pdf'},body:file}).then(r=>r.json());
 if(!safeDriveId(uploadedFile.id)||uploadedFile.mimeType!=='application/pdf'||!uploadedFile.ownedByMe||!uploadedFile.parents?.includes(folder))throw Error('Google Drive did not verify the uploaded PDF.');
 return {drive_id:uploadedFile.id,resource_key:uploadedFile.resourceKey||'',drive_managed:true,file_bytes:Number(uploadedFile.size)||file.size};
}
async function makePublic(ref){
 if(!connected()||!folder)throw Error('Connect Google Drive before publishing this uploaded draft.');
 await ensurePrivateFolder(folder);
 const id=ref.drive_id,base=googleBase+'/files/'+encodeURIComponent(id);
 const file=await driveJson(base+'?fields=id,mimeType,resourceKey,parents,ownedByMe,trashed,appProperties,size');
 if(file.trashed||file.mimeType!=='application/pdf'||!file.ownedByMe||!file.parents?.includes(folder)||file.appProperties?.oasisLibrary!==folderMarker)throw Error('Only PDFs uploaded to the church library folder can be published by this connection.');
 const permissions=await driveJson(base+'/permissions?fields=permissions(id,type,role,allowFileDiscovery)&pageSize=100');
 if((permissions.permissions||[]).some(p=>p.type==='anyone'&&p.role!=='reader'))throw Error('This file has an unsafe public editing permission. Correct it in Google Drive.');
 let created='';
 if(!(permissions.permissions||[]).some(p=>p.type==='anyone'&&p.role==='reader')){
  const p=await driveJson(base+'/permissions?fields=id,type,role',{method:'POST',body:JSON.stringify({type:'anyone',role:'reader',allowFileDiscovery:false})});
  if(p.type!=='anyone'||p.role!=='reader')throw Error('Google Drive did not confirm public reader access.');created=p.id;
 }
 try{const updated=await driveJson(base+'?fields=id,resourceKey,mimeType,size');ref.resource_key=updated.resourceKey||'';ref.file_bytes=Number(updated.size)||ref.file_bytes;return created}
 catch(err){if(created)try{await googleRequest(base+'/permissions/'+encodeURIComponent(created),{method:'DELETE'})}catch{}throw err}
}
function val(x,k,def=''){return E(x?.[k]??def)}
function field(label,k,value='',type='text',attrs=''){return '<label class="field">'+E(label)+'<input name="'+E(k)+'" type="'+type+'" value="'+E(value)+'" '+attrs+'></label>'}
function select(label,k,options,value=''){return '<label class="field">'+E(label)+'<select name="'+E(k)+'">'+options.map(v=>'<option value="'+E(v)+'" '+(v===value?'selected':'')+'>'+E(v)+'</option>').join('')+'</select></label>'}
function render(){
 root.innerHTML='<div class="dl-admin-title"><div><p class="eyebrow">Oasis Digital</p><h1>Digital Library</h1></div><div class="dl-actions"><a class="btn outline small" href="/admin/#digital-library">Back to admin</a><a class="btn outline small" href="/resources/library/">View public library</a></div></div><p data-la-status class="dl-status" aria-live="polite"></p><section class="card dl-admin-section"><h2>Google Drive connection</h2><p data-la-connection></p><div class="dl-actions"><button type="button" class="btn" data-la-connect>Connect Google Drive</button><button type="button" class="btn outline small" data-la-disconnect>Disconnect this session</button>'+(settings.folder_id?'<a class="btn outline small" target="_blank" rel="noopener noreferrer" href="https://drive.google.com/drive/folders/'+E(settings.folder_id)+'">Open library folder</a>':'')+'</div><details><summary>One-time Google Drive setup</summary><p>Use a Google Cloud web OAuth client for the church account with the Google Drive API enabled. Add <strong>https://www.oowbc.com.ng</strong> (and the bare domain if used) as authorised JavaScript origins, and grant the per-file Drive permission. Do not enter a client secret.</p><p><a href="https://console.cloud.google.com/apis/credentials" target="_blank" rel="noopener noreferrer">Open Google Cloud credentials</a></p><form data-la-settings class="dl-admin-form">'+field('Google OAuth web client ID','client_id',settings.google_client_id||'','text','placeholder="…apps.googleusercontent.com"')+field('Church Google Drive account','email',settings.drive_email||'','email','required')+'<div class="dl-wide"><button class="btn outline">Save connection settings</button></div></form></details><details class="dl-reader-setting"><summary>Enhanced page reader (optional)</summary><p>The custom page reader adds larger controls, fit-to-screen, zoom and automatic reading progress. It reads published PDFs directly from Google Drive without passing files through Supabase. Configure a Google browser API key restricted to the Oasis website and Google Drive API only. Never use an OAuth client secret or an unrestricted key.</p><p><a href="https://console.cloud.google.com/apis/credentials" target="_blank" rel="noopener noreferrer">Create a restricted browser API key</a></p><form data-la-reader-settings class="dl-admin-form">'+field('Restricted Google browser API key','reader_key',settings.reader_api_key||'','text','placeholder="Optional · leave empty to use Google preview"')+'<label class="dl-check"><input type="checkbox" name="restricted">I restricted this key to oowbc.com.ng and www.oowbc.com.ng and the Google Drive API.</label><div class="dl-wide"><button class="btn outline">Save reader settings</button></div></form></details></section><section class="card dl-admin-section"><div class="dl-admin-row"><h2>Publication catalogue</h2><button type="button" data-la-new class="btn">Add publication</button></div><p>'+items.filter(x=>x.state==='published').length+' published · '+items.filter(x=>x.state==='draft').length+' drafts · '+items.filter(x=>x.state==='archived').length+' archived</p><label class="field">Find a publication<input type="search" data-la-search placeholder="Search title, author or series" value="'+E(filter)+'"></label><div data-la-list class="dl-admin-list"></div></section><section data-la-editor hidden class="card dl-admin-section"></section>';
 if(!owner){el('[data-la-settings]')?.closest('details')?.remove();el('[data-la-reader-settings]')?.closest('details')?.remove();}updateConnection();paintList();
 el('[data-la-search]').oninput=e=>{filter=e.target.value;paintList()};
 el('[data-la-new]').onclick=()=>edit({});
 el('[data-la-connect]').onclick=async()=>{try{await connect()}catch(e){msg(e.message,true)}};
 el('[data-la-disconnect]').onclick=()=>{clearToken();updateConnection();msg('Google Drive disconnected from this browser session.')};
 if(owner&&el('[data-la-settings]'))el('[data-la-settings]').onsubmit=async e=>{e.preventDefault();const f=e.target,b=e.submitter;b.disabled=true;try{await api('configure',{client_id:f.elements.client_id.value.trim(),email:f.elements.email.value.trim()});clearToken();await refresh();msg('Connection settings saved. Connect the church Google account to continue.')}catch(err){msg(err.message,true);b.disabled=false}};
 if(owner&&el('[data-la-reader-settings]'))el('[data-la-reader-settings]').onsubmit=async e=>{e.preventDefault();const f=e.target,b=e.submitter,key=f.elements.reader_key.value.trim();if(key&&!/^AIza[A-Za-z0-9_-]{30,100}$/.test(key)){msg('Enter a Google browser API key beginning AIza. Do not paste your OAuth client ID or secret.',true);return}if(key&&!f.elements.restricted.checked){msg('Confirm that this browser API key is restricted to Oasis and Google Drive API only.',true);return}b.disabled=true;try{await A.rpc('oasis_library_reader_configure',{p_key:key},true);settings.reader_api_key=key;msg(key?'Enhanced reader configured. Open a published document to check its page reader.':'Enhanced reader disabled; Google preview remains available.')}catch(err){msg(err.message,true)}finally{b.disabled=false}};
 el('[data-la-list]').onclick=async e=>{const b=e.target.closest('[data-edit],[data-archive]');if(!b)return;const id=b.dataset.edit||b.dataset.archive,x=items.find(v=>v.id===id);if(!x)return;if(b.dataset.edit){edit(x);return}if(!confirm('Archive this publication? It will disappear from the site and My Library. A previously shared Google Drive link may still work; change its sharing in Drive if needed.'))return;b.disabled=true;try{await api('archive',{id});await refresh();msg('Publication archived. No file was deleted from Google Drive.')}catch(err){b.disabled=false;msg(err.message,true)}};
 if(settings.google_client_id)loadGIS().catch(()=>{});
}
function paintList(){
 const q=filter.toLowerCase(),list=items.filter(x=>[x.title,x.author,x.series,x.category,x.state].join(' ').toLowerCase().includes(q));
 el('[data-la-list]').innerHTML=list.length?list.map(x=>'<article class="card dl-admin-row"><div><h3>'+E(x.title)+'</h3><p class="dl-meta">'+E(x.author)+' · '+E(x.category)+' · '+E(x.state)+(x.drive_managed?' · Google Drive upload':' · Drive link')+'</p></div><div class="dl-actions">'+(x.state==='published'?'<a class="btn outline small" href="/resources/library/?publication='+E(x.id)+'" target="_blank" rel="noopener">Open</a>':'')+'<button type="button" class="btn outline small" data-edit="'+E(x.id)+'">Edit</button>'+(x.state!=='archived'?'<button type="button" class="btn outline small" data-archive="'+E(x.id)+'">Archive</button>':'')+'</div></article>').join(''):'<p>No publications yet. Use Add publication to get started.</p>';
}
async function refresh(){const r=await api('admin_list');owner=r.is_owner===true;settings=r.settings||{};items=r.items||[];render()}
function edit(x){
 editing=x||{};uploaded=null;
 const h=el('[data-la-editor]');h.hidden=false;
 const existing=editing.drive_id?'https://drive.google.com/file/d/'+editing.drive_id+'/view'+(editing.resource_key?'?resourcekey='+encodeURIComponent(editing.resource_key):''):'';
 h.innerHTML='<div class="dl-admin-row"><h2>'+E(editing.id?'Edit publication':'New publication')+'</h2><button type="button" class="btn outline small" data-la-close>Close</button></div><form data-la-form class="dl-admin-form">'+field('Title','title',editing.title||'','text','required maxlength="180"')+field('Minister / author','author',editing.author||'','text','required maxlength="160"')+select('Category','category',categories,editing.category||'Sermon notes')+field('Sermon or teaching series (optional)','series',editing.series||'','text','maxlength="160"')+field('Publication date','publication_date',editing.publication_date||utcDay(),'date','required')+field('Page count (optional)','page_count',editing.page_count||'','number','min="1" max="10000"')+'<label class="field dl-wide">Description<textarea name="description" rows="3" maxlength="5000">'+val(editing,'description')+'</textarea></label><fieldset class="dl-wide"><legend>PDF document</legend>'+select('File source','source',editing.drive_id?['Keep existing PDF','Upload PDF to Google Drive','Use existing public Google Drive link']:['Upload PDF to Google Drive','Use existing public Google Drive link'],editing.drive_id?'Keep existing PDF':connected()?'Upload PDF to Google Drive':'Use existing public Google Drive link')+'<div data-la-existing '+(existing?'':'hidden')+'>'+(existing?'<p><a href="'+E(existing)+'" target="_blank" rel="noopener noreferrer">Open current PDF in Drive</a></p>':'')+'</div><div data-la-upload hidden><label class="field">PDF file (maximum 50 MB)<input type="file" name="pdf" accept="application/pdf,.pdf"></label><p class="dl-meta" data-la-drive-ready></p><p class="dl-meta">Uploads are stored in the church Drive folder, not Supabase. If publishing, reader access is granted only to the file you approve.</p></div><div data-la-link hidden>'+field('Public Google Drive file link','drive_link',existing,'url','placeholder="https://drive.google.com/file/d/…"')+'<p class="dl-meta">Use a PDF you have permission to publish. In Drive, set General access to Anyone with the link – Viewer, then copy its file link. No sharing changes are made by link import.</p><button type="button" class="btn outline small" data-la-preview>Open Drive preview</button></div></fieldset>'+field('Cover image URL (optional)','cover_url',editing.cover_url||'','url','placeholder="https://…"')+field('Related sermon title (exact title in Media Centre)','media_title',editing.media_title||'','text','maxlength="250"')+field('Related audio URL (optional)','audio_url',editing.audio_url||'','url','placeholder="https://…"')+field('Related YouTube video URL (optional)','video_url',editing.video_url||'','url','placeholder="https://…"')+'<div class="dl-wide"><label class="dl-check"><input type="checkbox" name="confirmed"> I confirm that this PDF is approved for public reading and download. If using a Drive link, I have verified it opens without signing in.</label></div><p class="dl-meta dl-wide">A draft is not visible in the website catalogue. If you import an already public link, its existing sharing remains unchanged. Archiving or drafting a publication does not revoke a public link that was already shared.</p><div class="dl-actions dl-wide"><button class="btn outline" type="submit" value="draft">Save draft</button><button class="btn" type="submit" value="published">Publish</button></div><p data-la-edit-status class="dl-status dl-wide" aria-live="polite"></p></form>';
 const f=h.querySelector('form'),st=h.querySelector('[data-la-edit-status]');
 const update=()=>{const mode=f.elements.source.value;h.querySelector('[data-la-existing]').hidden=mode!=='Keep existing PDF';h.querySelector('[data-la-upload]').hidden=mode!=='Upload PDF to Google Drive';h.querySelector('[data-la-link]').hidden=mode!=='Use existing public Google Drive link';updateConnection()};
 f.elements.source.onchange=()=>{uploaded=null;update()};f.elements.pdf.onchange=()=>{uploaded=null};
 h.querySelector('[data-la-close]').onclick=()=>{h.hidden=true;editing=null;uploaded=null};
 h.querySelector('[data-la-preview]').onclick=()=>{try{const ref=driveLink(f.elements.drive_link.value);window.open(L.driveURL(ref,'view'),'_blank','noopener,noreferrer')}catch(e){st.textContent=e.message}};
 f.onsubmit=async e=>{
  e.preventDefault();const target=e.submitter,wanted=target.value,mode=f.elements.source.value,confirmed=f.elements.confirmed.checked;
  if(wanted==='published'&&!confirmed){st.textContent='Confirm public approval before publishing.';return}
  const values=Object.fromEntries(new FormData(f));delete values.pdf;delete values.source;delete values.drive_link;
  let ref,createdPermission='';
  const btns=[...f.querySelectorAll('button[type="submit"]')];btns.forEach(b=>b.disabled=true);
  try{
   if(mode==='Keep existing PDF'){if(!editing.drive_id)throw Error('No existing PDF.');ref={drive_id:editing.drive_id,resource_key:editing.resource_key||'',drive_managed:editing.drive_managed,file_bytes:editing.file_bytes||''}}
   else if(mode==='Use existing public Google Drive link'){ref=driveLink(f.elements.drive_link.value)}
   else{ref=uploaded||await upload(f.elements.pdf.files[0]);uploaded=ref;st.textContent='PDF uploaded to Google Drive. Saving catalogue…'}
   // For newly uploaded or previously private app-managed files, add reader access only upon publishing.
   if(wanted==='published'&&ref.drive_managed&&(mode!=='Keep existing PDF'||editing.state!=='published'||connected()))createdPermission=await makePublic(ref);
   const payload={...values,...ref,id:editing.id||'',expected_updated_at:editing.updated_at||'',state:wanted,confirmed};
   await api('admin_save',payload);uploaded=null;await refresh();msg(wanted==='published'?'Publication published in the Digital Library.':'Draft saved.');window.scrollTo({top:0,behavior:'smooth'});
  }catch(err){
   if(createdPermission&&ref)try{await googleRequest(googleBase+'/files/'+encodeURIComponent(ref.drive_id)+'/permissions/'+encodeURIComponent(createdPermission),{method:'DELETE'})}catch{/* The document remains outside the catalogue; administrator can manage the permission in Drive. */}
   st.textContent=err.message+(uploaded?' Your PDF is already in Google Drive. Retry to save the catalogue without uploading again.':'');st.classList.add('error');btns.forEach(b=>b.disabled=false);
  }
 };
 update();h.scrollIntoView({behavior:'smooth',block:'start'});
}
(async()=>{if(!A.hasSession()){root.innerHTML='<div class="card"><h1>Sign in to manage the library</h1><p>Use your authorised Oasis Admin account.</p><a class="btn" href="/admin/">Sign in to Oasis Admin</a></div>';return}
 try{await refresh()}catch(e){root.innerHTML='<div class="card"><h1>Library manager unavailable</h1><p>'+E(e.message)+'</p><a class="btn" href="/admin/">Return to Admin</a></div>'}})();
g.OasisDigitalLibraryAdmin={driveLink};
})(window);
