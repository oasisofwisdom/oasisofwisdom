(function(g){
'use strict';
const API=g.OasisAPI,E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])),q=(el,s)=>el.querySelector(s);
const rpc=(action,payload={},auth=true)=>API.rpc('oasis_graphics',{action,payload},auth);
const W=1080,H=1350, logoPath='/assets/logo-small.webp';
const templates=[
 ['birthday-royal','birthday','Royal Elegance','#102e23','#1b6249','#f6dd9a','#fff9ed','royal'],
 ['birthday-grace','birthday','Grace & Beauty','#f5e6d7','#e3b6a4','#8a5b34','#263f32','garden'],
 ['birthday-joy','birthday','Joyful Celebration','#21163c','#785199','#ffd168','#fff5de','festive'],
 ['anniversary-timeless','anniversary','Timeless Love','#fff3df','#ccaa77','#916833','#3d3428','garden'],
 ['anniversary-covenant','anniversary','Covenant of Love','#0b2c22','#20553b','#e6c783','#fff0d8','royal'],
 ['anniversary-together','anniversary','Together in Grace','#3b1929','#9b5366','#f4c194','#fff7e9','festive'],
 ['event-energetic','event','Energetic','#062231','#087c79','#ffd675','#f3fbff','energy'],
 ['event-majestic','event','Majestic','#151c42','#263c76','#e4c580','#fff5df','royal'],
 ['event-atmospheric','event','Atmospheric','#151128','#704b9d','#f1d193','#fff7fe','sky']
].map(([id,kind,title,bg,high,accent,ink,style])=>({id,kind,title,design:{bg,high,accent,ink,style}}));
const defaultDesign=kind=>kind==='event'?{photo:{x:540,y:190,w:470,h:940,shape:'arch'},name:{x:54,y:870,w:470,size:67,align:'left'},heading:{x:54,y:265,w:470,size:88,align:'left'},date:{x:54,y:1080,w:470,size:37,align:'left'},title:{x:54,y:125,w:970,size:57,align:'left'}}:
 {photo:{x:280,y:330,w:520,h:520,shape:'circle'},photo2:{x:560,y:355,w:430,h:430,shape:'circle'},name:{x:70,y:866,w:940,size:68,align:'center'},heading:{x:80,y:180,w:920,size:100,align:'center'},date:{x:80,y:1030,w:920,size:43,align:'center'},title:{x:80,y:1110,w:920,size:34,align:'center'}};
const color=(v,f)=>/^#[0-9a-f]{6}$/i.test(v||'')?v:f;
const number=(v,f,min,max)=>Number.isFinite(+v)?Math.min(max,Math.max(min,+v)):f;
function designFor(t){
 const raw=t.design||{},kind=t.kind,def=defaultDesign(kind);
 const out={bg:color(raw.bg,'#143e2d'),high:color(raw.high,'#35664c'),accent:color(raw.accent,'#e1c484'),ink:color(raw.ink,'#ffffff'),style:raw.style||'royal',background:typeof raw.background==='string'&&/^data:image\/(jpeg|png|webp);base64,[a-z0-9+/=]+$/i.test(raw.background)?raw.background:'',font:['serif','sans-serif'].includes(raw.font)?raw.font:'serif'};
 for(const [key,v] of Object.entries(def)){const a=raw[key]||{};out[key]={x:number(a.x,v.x,0,W-40),y:number(a.y,v.y,0,H-40),w:number(a.w,v.w,40,W),...(v.h?{h:number(a.h,v.h,40,H),shape:['circle','arch','rectangle'].includes(a.shape)?a.shape:v.shape}:{size:number(a.size,v.size,16,180),align:['left','center','right'].includes(a.align)?a.align:v.align})}}
 if(kind==='anniversary'&&!raw.photo){out.photo={x:90,y:420,w:430,h:430,shape:'circle'};out.photo2={x:560,y:420,w:430,h:430,shape:'circle'};out.heading={...out.heading,size:76,y:186}}
 if(kind==='event'&&raw.style==='royal'&&!raw.photo){out.photo={x:300,y:382,w:480,h:480,shape:'circle'};out.heading={x:65,y:206,w:950,size:80,align:'center'};out.title={x:65,y:145,w:950,size:43,align:'center'};out.name={x:70,y:900,w:940,size:74,align:'center'};out.date={x:70,y:1060,w:940,size:43,align:'center'}}
 if(kind==='event'&&raw.style==='sky'&&!raw.photo){out.photo={x:522,y:350,w:510,h:510,shape:'circle'};out.heading={x:54,y:275,w:460,size:84,align:'left'};out.name={x:58,y:882,w:964,size:72,align:'center'};out.date={x:60,y:1060,w:960,size:40,align:'center'}}
 return out
}
const img=src=>new Promise((res,rej)=>{const i=new Image();i.onload=()=>res(i);i.onerror=()=>rej(Error('Unable to read this image.'));i.src=src});
async function fromFile(file,max=1800){
 if(!file||!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>20*1024*1024)throw Error('Choose a JPG, PNG or WebP photo under 20 MB.');
 const u=URL.createObjectURL(file);try{const i=await img(u),c=document.createElement('canvas');const ratio=Math.min(1,max/Math.max(i.width,i.height));c.width=Math.max(1,Math.round(i.width*ratio));c.height=Math.max(1,Math.round(i.height*ratio));const ctx=c.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,c.width,c.height);ctx.drawImage(i,0,0,c.width,c.height);return c}finally{URL.revokeObjectURL(u)}
}
function canvas(w,h){let c=document.createElement('canvas');c.width=w;c.height=h;return c}
function cover(ctx,im,x,y,w,h,crop={}){
 const iw=im.width,ih=im.height,z=number(crop.zoom,1,1,3),scale=Math.max(w/iw,h/ih)*z,dw=iw*scale,dh=ih*scale;
 const dx=x+(w-dw)*(number(crop.x,50,0,100)/100),dy=y+(h-dh)*(number(crop.y,50,0,100)/100);
 ctx.drawImage(im,dx,dy,dw,dh)
}
function framePath(ctx,b){ctx.beginPath();if(b.shape==='circle')ctx.ellipse(b.x+b.w/2,b.y+b.h/2,b.w/2,b.h/2,0,0,Math.PI*2);else if(b.shape==='arch'){ctx.moveTo(b.x,b.y+b.h);ctx.lineTo(b.x,b.y+b.w/2);ctx.arc(b.x+b.w/2,b.y+b.w/2,b.w/2,Math.PI,0);ctx.lineTo(b.x+b.w,b.y+b.h);ctx.closePath()}else ctx.rect(b.x,b.y,b.w,b.h)}
function portrait(ctx,b,im,crop,accent,base='#315347'){
 ctx.save();framePath(ctx,b);ctx.fillStyle=base;ctx.fill();ctx.clip();if(im)cover(ctx,im,b.x,b.y,b.w,b.h,crop);else{
 const x=b.x+b.w/2,y=b.y+b.h*.37,r=Math.min(b.w,b.h)*.13;ctx.fillStyle='rgba(255,255,255,.38)';ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fill();ctx.beginPath();ctx.ellipse(x,b.y+b.h*.82,b.w*.34,b.h*.26,0,0,Math.PI*2);ctx.fill()}
 ctx.restore();ctx.save();framePath(ctx,b);ctx.strokeStyle=accent;ctx.lineWidth=8;ctx.stroke();ctx.restore()
}
function type(ctx,value,b,ink,font='serif',weight='bold',maxLines=3){
 let s=String(value||'').trim().slice(0,200);if(!s)return;let size=b.size,lines;
 for(;size>=14;size-=2){ctx.font=weight+' '+size+'px '+(font==='serif'?'Georgia, serif':'Arial, sans-serif');lines=[];let line='';for(const word of s.split(/\s+/)){if(ctx.measureText(word).width>b.w){if(size>18){lines=Array(maxLines+1).fill('');line='';break}if(line){lines.push(line);line=''};let k='';for(const ch of word){if(k&&ctx.measureText(k+ch).width>b.w){lines.push(k);k=''}k+=ch}line=k;continue}if(line&&ctx.measureText(line+' '+word).width>b.w){lines.push(line);line=word}else line+=(line?' ':'')+word}if(line)lines.push(line);if(lines.length<=maxLines)break}
 ctx.fillStyle=ink;ctx.textAlign=b.align;ctx.textBaseline='top';const x=b.x+(b.align==='center'?b.w/2:b.align==='right'?b.w:0);lines.slice(0,maxLines).forEach((l,i)=>ctx.fillText(l,x,b.y+i*size*1.06,b.w))
}
function artistic(ctx,d){
 let grad=ctx.createLinearGradient(0,0,W,H);grad.addColorStop(0,d.bg);grad.addColorStop(.52,d.high);grad.addColorStop(1,d.bg);ctx.fillStyle=grad;ctx.fillRect(0,0,W,H);
 // Reproducible layered gradients, subtle particles and ornamental linework.
 const rnd=(()=>{let n=91;return()=>((n=(n*1664525+1013904223)>>>0)/4294967296)})();
 for(let i=0;i<22;i++){const x=rnd()*W,y=rnd()*H,r=80+rnd()*300;const glow=ctx.createRadialGradient(x,y,0,x,y,r);glow.addColorStop(0,d.accent+'20');glow.addColorStop(1,d.accent+'00');ctx.fillStyle=glow;ctx.fillRect(x-r,y-r,r*2,r*2)}
 for(let i=0;i<420;i++){const x=rnd()*W,y=rnd()*H;ctx.fillStyle=i%7===0?d.accent+'b0':d.ink+'16';ctx.beginPath();ctx.arc(x,y,i%7===0?1+rnd()*2:1,0,Math.PI*2);ctx.fill()}
 ctx.save();ctx.strokeStyle=d.accent;ctx.globalAlpha=.38;
 if(d.style==='energy'||d.style==='sky'){for(let i=0;i<14;i++){ctx.lineWidth=i%5===0?5:1;ctx.beginPath();ctx.moveTo(-140,250+i*96);ctx.quadraticCurveTo(W*.52,-350+i*155,W+150,270+i*93);ctx.stroke()}ctx.globalAlpha=.16;ctx.fillStyle=d.accent;for(let i=0;i<4;i++){ctx.beginPath();ctx.moveTo(W,0);ctx.lineTo(0,900+i*120);ctx.lineTo(0,960+i*120);ctx.fill()}}
 else{for(let i=0;i<8;i++){ctx.lineWidth=i===0?2.5:.8;ctx.beginPath();ctx.ellipse(W/2,670,480+i*26,630+i*29,0,0,Math.PI*2);ctx.stroke()}for(const side of [-1,1]){ctx.save();ctx.translate(side===-1?70:W-70,1220);ctx.scale(side===-1?1:-1,1);ctx.lineWidth=3;ctx.beginPath();ctx.moveTo(0,20);ctx.bezierCurveTo(180,-90,10,-270,190,-380);ctx.stroke();for(let i=0;i<7;i++){ctx.save();ctx.translate(25+i*19,-35-i*48);ctx.rotate(i%2?-1:.8);ctx.fillStyle=d.accent+'80';ctx.beginPath();ctx.moveTo(0,0);ctx.bezierCurveTo(-36,-45,25,-68,0,-100);ctx.bezierCurveTo(45,-65,42,-25,0,0);ctx.fill();ctx.restore()}ctx.restore()}}
 ctx.restore();
 if(d.style==='garden'){for(const [x,y,r] of [[100,172,66],[980,160,72],[105,1130,73],[960,1160,55]]){ctx.save();ctx.translate(x,y);for(let i=0;i<8;i++){ctx.rotate(Math.PI/4);const g=ctx.createRadialGradient(0,-r*.6,3,0,-r*.6,r);g.addColorStop(0,d.accent+'65');g.addColorStop(1,d.high+'20');ctx.fillStyle=g;ctx.beginPath();ctx.ellipse(0,-r*.55,r*.32,r*.66,0,0,Math.PI*2);ctx.fill()}ctx.fillStyle=d.accent+'a0';ctx.beginPath();ctx.arc(0,0,r*.14,0,Math.PI*2);ctx.fill();ctx.restore()}}
 if(d.style==='festive'){for(let i=0;i<58;i++){const x=rnd()*W,y=rnd()*H;if(x>180&&x<W-180&&y>150&&y<H-160)continue;ctx.save();ctx.translate(x,y);ctx.rotate(rnd()*Math.PI);ctx.fillStyle=i%3===0?d.ink+'a0':d.accent+'b0';ctx.fillRect(-3,-10,6,20);ctx.restore()}for(let i=0;i<3;i++){ctx.strokeStyle=d.accent+'90';ctx.lineWidth=4;ctx.beginPath();ctx.moveTo(0,80+i*47);ctx.bezierCurveTo(185,220+i*30,-40,360+i*35,110,490+i*53);ctx.stroke()}}
 ctx.strokeStyle=d.accent+'a0';ctx.lineWidth=2;ctx.strokeRect(32,32,W-64,H-64)
}
let logoPromise;
const logo=()=>logoPromise||(logoPromise=img(logoPath).catch(()=>null));
async function render(t,values={},photos=[],crops=[]){
 const d=designFor(t),c=canvas(W,H),ctx=c.getContext('2d');artistic(ctx,d);
 if(d.background){const im=await img(d.background);cover(ctx,im,0,0,W,H)}
 const l=await logo();if(l){ctx.drawImage(l,50,49,66,66)}
 type(ctx,'OASIS OF WISDOM BIBLE CHURCH',{x:132,y:64,w:W-185,size:26,align:'left'},d.ink,'sans-serif','bold',1);
 const isEvent=t.kind==='event',ann=t.kind==='anniversary';
 let p1=d.photo;if(ann&&values.joint){p1={...d.photo,x:280,w:520,h:520,y:338}}
 portrait(ctx,p1,photos[0],crops[0],d.accent,d.high);if(ann&&!values.joint)portrait(ctx,d.photo2,photos[1],crops[1],d.accent,d.high);
 const heading=values.heading||(isEvent?'I WILL BE THERE!':ann?'Happy Anniversary!':'Happy Birthday!');
 type(ctx,heading,d.heading,d.accent,d.font,'bold',isEvent?4:2);
 type(ctx,values.name||'Your name',d.name,d.ink,d.font,'bold',2);
 type(ctx,values.date||'',d.date,d.ink,'sans-serif','bold',2);
 type(ctx,values.title||(isEvent?'Your programme':ann?'May your covenant be blessed with lasting joy.':'May your new year overflow with grace and joy.'),d.title,d.ink,isEvent?'sans-serif':d.font,isEvent?'bold':'normal',isEvent?2:3);
 type(ctx,'oowbc.com.ng',{x:72,y:1280,w:936,size:26,align:'center'},d.ink,'sans-serif','normal',1);
 c.setAttribute('role','img');c.setAttribute('aria-label','Personalised '+t.kind+' graphic');return c
}
function save(c,name){const a=document.createElement('a');a.download=name+'.png';a.href=c.toDataURL('image/png');document.body.append(a);a.click();a.remove()}
const cropControls=i=>'<div class="gfx-crop"><label>Zoom<input data-crop="'+i+'-zoom" type="range" min="1" max="3" step=".05" value="1"></label><label>Horizontal position<input data-crop="'+i+'-x" type="range" min="0" max="100" value="50"></label><label>Vertical position<input data-crop="'+i+'-y" type="range" min="0" max="100" value="50"></label></div>';
const upload=(i,label)=>'<label class="gfx-field">'+E(label)+'<input type="file" accept="image/jpeg,image/png,image/webp" data-upload="'+i+'"></label><button type="button" class="btn outline small" data-reset-photo="'+i+'">Restore profile picture</button>'+cropControls(i);
const field=(id,label,value='')=>'<label class="gfx-field">'+E(label)+'<input data-value="'+id+'" maxlength="150" value="'+E(value)+'"></label>';
const choose=(label,items,id)=>'<label class="gfx-field">'+E(label)+'<select data-select="'+id+'">'+items.map(x=>'<option value="'+E(x.id)+'">'+E(x.title)+'</option>').join('')+'</select></label>';
const button=(label,id,cls='outline')=>'<button type="button" class="btn '+cls+'" data-gfx="'+id+'">'+E(label)+'</button>';
const dateLabel=v=>{if(!v)return '';const x=new Date(v);return Number.isNaN(+x)?String(v):new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'long',year:'numeric',timeZone:'Africa/Lagos'}).format(x)};
function eventDate(p){const start=dateLabel(p.starts_at),end=dateLabel(p.ends_at);return end&&end!==start?start+' – '+end:start}
function md(v){let s=String(v||'');return /^\d{4}-\d\d-\d\d$/.test(s)?s.slice(5):/^\d\d-\d\d$/.test(s)?s:''}
function celebrationDate(v){let m=md(v);if(!m)return '';return new Date('2000-'+m+'T12:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'long',timeZone:'UTC'})}
function anniversaryYears(v){const now=new Intl.DateTimeFormat('sv-SE',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());return Math.max(0,+now.slice(0,4)+(md(v)<now.slice(5)?1:0)-+String(v).slice(0,4))}
function daysUntil(v){const value=md(v);if(!value)return 9999;const now=new Intl.DateTimeFormat('sv-SE',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());return Math.round((Date.parse(now.slice(0,4)+'-'+value)<Date.parse(now)?Date.parse((+now.slice(0,4)+1)+'-'+value):Date.parse(now.slice(0,4)+'-'+value))-Date.parse(now))/86400000}
async function readPortrait(id){try{if(!id)return null;const blob=await API.graphicsPhoto(id);const u=URL.createObjectURL(blob);try{return await img(u)}finally{URL.revokeObjectURL(u)}}catch{return null}}
async function own(){try{return await rpc('my_photo')}catch{return null}}
function mountEditor(el,{kind,options,selected,values={},initialPhotos=[],onDownload=null,photoLoader=null,locked=false,customize=false,onSave=null,staff=false}){
 let t=options.find(x=>x.id===selected)||options[0],images=[...initialPhotos],original=[...initialPhotos],crops=[{zoom:1,x:50,y:50},{zoom:1,x:50,y:50}],v={...values},last=null,gen=0;
 if(!t){el.textContent='No template is available.';return}
 el.innerHTML='<div class="gfx-workbench"><div class="gfx-controls">'+(!locked?choose('Design',options,'template'):'')+field('name',kind==='anniversary'?'Couple’s names':'Name',v.name||'')+(!locked?field('date','Date',v.date||'')+field('title',kind==='event'?'Programme title':'Message',v.title||''):'')+(kind==='anniversary'?'<label class="gfx-check"><input type="checkbox" data-joint '+(v.joint?'checked':'')+'> Use one joint photograph</label>':'')+upload(0,'Upload photograph')+(kind==='anniversary'?'<div data-second-photo>'+upload(1,'Upload second photograph')+'</div>':'')+(photoLoader?button('Use saved profile photo','profile'):'')+(customize?'<details open><summary>Template layout editor</summary><div data-design-editor></div></details>'+field('templateName','New template name','')+button('Save as reusable template','save-template',''):'')+(staff?'<label class="gfx-check"><input type="checkbox" data-authorised> I have permission to use the selected photographs for this publicity design.</label>':'')+'<div class="gfx-actions">'+button('Download PNG','download','')+button('Share flyer','share')+'</div><p data-gfx-status role="status"></p></div><div class="gfx-preview"><div data-preview aria-live="polite">Preparing preview…</div><p>1080 × 1350 px · ready for social media</p></div></div>';
 const state=q(el,'[data-gfx-status]'),say=s=>state.textContent=s;
 const update=async()=>{const token=++gen;try{const c=await render(t,v,images,crops);if(token!==gen||!el.isConnected)return;last=c;q(el,'[data-preview]').replaceChildren(c)}catch(e){say(e.message)}};
 const resetCrop=i=>{crops[i]={zoom:1,x:50,y:50};for(const x of el.querySelectorAll('[data-crop^="'+i+'-"]'))x.value=crops[i][x.dataset.crop.split('-')[1]]};
 const templateSelect=q(el,'[data-select=template]');if(templateSelect){templateSelect.value=t.id;templateSelect.onchange=()=>{t=options.find(x=>x.id===templateSelect.value);if(customize)drawDesign();update()}}
 el.querySelectorAll('[data-value]').forEach(x=>x.oninput=()=>{v[x.dataset.value]=x.value;update()});
 el.querySelectorAll('[data-upload]').forEach(x=>x.onchange=async()=>{if(!x.files[0])return;try{const i=+x.dataset.upload;images[i]=await fromFile(x.files[0]);resetCrop(i);say('');update()}catch(e){say(e.message)}});
 el.querySelectorAll('[data-reset-photo]').forEach(x=>x.onclick=()=>{let i=+x.dataset.resetPhoto;images[i]=original[i]||null;resetCrop(i);update()});
 el.querySelectorAll('[data-crop]').forEach(x=>x.oninput=()=>{let [i,k]=x.dataset.crop.split('-');crops[i][k]=+x.value;update()});
 const joint=q(el,'[data-joint]');if(joint){q(el,'[data-second-photo]').hidden=joint.checked;joint.onchange=()=>{v.joint=joint.checked;q(el,'[data-second-photo]').hidden=v.joint;update()}}
 const load=q(el,'[data-gfx=profile]');if(load)load.onclick=async()=>{try{const i=await photoLoader();if(!i)throw Error('No saved profile photograph is available. Upload one or open My profile.');images[0]=original[0]=i;resetCrop(0);update();say('Profile photograph loaded.')}catch(e){say(e.message)}};
 const ready=async()=>{if(staff&&!q(el,'[data-authorised]')?.checked)throw Error('Confirm permission to use the selected photographs.');if(!String(v.name||'').trim())throw Error('Enter the name first.');if(!images[0]||(kind==='anniversary'&&!v.joint&&!images[1]))throw Error('Add the photograph'+(kind==='anniversary'&&!v.joint?'s':'')+' before exporting.');return render(t,v,images,crops)};
 q(el,'[data-gfx=download]').onclick=async()=>{try{const c=await ready();save(c,'Oasis-'+kind+'-'+String(v.name).replace(/[^a-z0-9]+/gi,'-').slice(0,70));say('Flyer downloaded.');if(onDownload)await onDownload()}catch(e){say(e.message)}};
 q(el,'[data-gfx=share]').onclick=async()=>{try{const c=await ready(),blob=await new Promise(r=>c.toBlob(r,'image/png')),file=new File([blob],'Oasis-'+kind+'.png',{type:'image/png'});if(navigator.canShare?.({files:[file]})){await navigator.share({files:[file],title:'Oasis '+kind+' flyer'});if(onDownload)await onDownload()}else{save(c,'Oasis-'+kind);say('Image downloaded. Open your social app to share it.');if(onDownload)await onDownload()}}catch(e){if(e.name!=='AbortError')say(e.message)}};
 function drawDesign(){let d=designFor(t);t={...t,design:d};const p=q(el,'[data-design-editor]');p.innerHTML='<label class="gfx-field">Custom background (optional)<input type="file" data-bg accept="image/jpeg,image/png,image/webp"></label>'+button('Remove custom background','remove-bg')+'<div class="gfx-colors">'+['bg','high','accent','ink'].map(k=>'<label>'+E(k)+'<input type="color" data-color="'+k+'" value="'+d[k]+'"></label>').join('')+'</div><label class="gfx-field">Display font<select data-font><option value="serif">Elegant serif</option><option value="sans-serif">Modern sans serif</option></select></label>'+Object.entries(d).filter(([k,a])=>a&&typeof a==='object').map(([k,a])=>'<fieldset><legend>'+E(k)+'</legend><div class="gfx-layout">'+Object.entries(a).map(([f,val])=>typeof val==='number'?'<label>'+E(f)+'<input type="number" data-pos="'+k+'.'+f+'" value="'+val+'" min="0" max="1350"></label>':'<label>'+E(f)+'<select data-pos="'+k+'.'+f+'">'+(f==='shape'?['circle','arch','rectangle']:['left','center','right']).map(i=>'<option '+(val===i?'selected':'')+'>'+i+'</option>').join('')+'</select></label>').join('')+'</div></fieldset>').join('');
 p.querySelectorAll('[data-pos]').forEach(x=>x.oninput=()=>{const [k,f]=x.dataset.pos.split('.');d[k][f]=x.type==='number'?+x.value:x.value;update()});p.querySelectorAll('[data-color]').forEach(x=>x.oninput=()=>{d[x.dataset.color]=x.value;update()});q(p,'[data-font]').value=d.font;q(p,'[data-font]').onchange=e=>{d.font=e.target.value;update()};q(p,'[data-bg]').onchange=async e=>{try{const c=await fromFile(e.target.files[0],1350);let quality=.8,url=c.toDataURL('image/jpeg',quality);while(url.length>850000&&quality>.25){quality-=.1;url=c.toDataURL('image/jpeg',quality)}if(url.length>850000)throw Error('Background image too large.');d.background=url;update()}catch(e){say(e.message)}};q(p,'[data-gfx=remove-bg]').onclick=()=>{d.background='';update()}
 }
 if(customize){drawDesign();q(el,'[data-gfx=save-template]').onclick=async()=>{try{const title=q(el,'[data-value=templateName]').value.trim();if(!title)throw Error('Enter a template name.');await onSave({id:'custom-'+crypto.randomUUID(),kind,title,design:designFor(t)});say('Template saved. Reopen the Graphics Centre to use it.')}catch(e){say(e.message)}}}
 update()
}
async function profile(el){
 const state=await own();if(!el.isConnected)return;if(!state){el.innerHTML='<p>Profile photos become available after your membership record is verified and linked.</p>';return}
 el.innerHTML='<div class="gfx-profile"><div data-profile-preview></div><div><h3>My profile picture</h3><p>Upload a JPG, PNG or WebP. Your portrait is cropped to a square and compressed to a maximum of 300 KB; the original stays on your device.</p><label class="gfx-field">Choose a picture<input type="file" data-profile-file accept="image/jpeg,image/png,image/webp"></label>'+cropControls(0)+button('Save profile picture','save','')+button('Remove picture','remove')+'<label class="gfx-check"><input type="checkbox" data-consent '+(state.consent?'checked':'')+'> Allow authorised church staff to use my profile photo for public birthday and anniversary designs.</label><p data-profile-status role="status"></p></div></div>';
 let picture=state.has_photo?await readPortrait(state.id):null,pending=null,crop={zoom:1,x:50,y:50},out=q(el,'[data-profile-status]'),preview=canvas(640,640);
 const paint=()=>{let ctx=preview.getContext('2d');ctx.fillStyle='#e8efe7';ctx.fillRect(0,0,640,640);if(pending||picture)cover(ctx,pending||picture,0,0,640,640,crop);else portrait(ctx,{x:12,y:12,w:616,h:616,shape:'circle'},null,{},'#d9b86c');q(el,'[data-profile-preview]').replaceChildren(preview)};
 paint();q(el,'[data-profile-file]').onchange=async e=>{try{pending=await fromFile(e.target.files[0]);crop={zoom:1,x:50,y:50};el.querySelectorAll('[data-crop]').forEach(x=>x.value=crop[x.dataset.crop.split('-')[1]]);paint()}catch(e){out.textContent=e.message}};
 el.querySelectorAll('[data-crop]').forEach(x=>x.oninput=()=>{crop[x.dataset.crop.split('-')[1]]=+x.value;paint()});
 const saveBtn=q(el,'[data-gfx=save]');saveBtn.onclick=async()=>{if(!pending&&!picture){out.textContent='Choose a picture first.';return}saveBtn.disabled=true;try{let quality=.86,b=await new Promise(r=>preview.toBlob(r,'image/jpeg',quality));while(b.size>300*1024&&quality>.3){quality-=.1;b=await new Promise(r=>preview.toBlob(r,'image/jpeg',quality))}if(b.size>300*1024)throw Error('Picture is too large after compression.');await API.graphicsPhoto(state.id,b);picture=await readPortrait(state.id);pending=null;crop={zoom:1,x:50,y:50};paint();out.textContent='Profile picture saved.'}catch(e){out.textContent=e.message}finally{saveBtn.disabled=false}};
 q(el,'[data-gfx=remove]').onclick=async()=>{if(!confirm('Remove your saved profile picture?'))return;try{await API.graphicsPhoto(state.id,null,true);await rpc('consent',{enabled:false});q(el,'[data-consent]').checked=false;picture=pending=null;paint();out.textContent='Profile picture removed.'}catch(e){out.textContent=e.message}};
 q(el,'[data-consent]').onchange=async e=>{const prev=!e.target.checked;e.target.disabled=true;try{await rpc('consent',{enabled:e.target.checked});out.textContent='Publicity preference saved.'}catch(err){e.target.checked=prev;out.textContent=err.message}finally{e.target.disabled=false}}
}
async function idCard(name,code,photo=null){
 const c=canvas(638,1011),ctx=c.getContext('2d'),green='#153f2d',gold='#d9b86c';ctx.fillStyle='#fff';ctx.fillRect(0,0,c.width,c.height);ctx.fillStyle=green;ctx.fillRect(0,0,638,205);ctx.fillStyle=gold;ctx.fillRect(0,205,638,8);const l=await logo();if(l)ctx.drawImage(l,251,10,136,136);
 type(ctx,'Oasis of Wisdom Bible Church',{x:20,y:159,w:598,size:36,align:'center'},'#fff','sans-serif','bold',1);
 type(ctx,'MY OASIS  /  MEMBERSHIP CARD',{x:24,y:227,w:590,size:22,align:'center'},green,'sans-serif','bold',1);
 portrait(ctx,{x:211,y:268,w:216,h:216,shape:'circle'},photo,{},gold,'#759284');
 type(ctx,'MEMBER NAME',{x:20,y:503,w:598,size:21,align:'center'},'#526c5f','sans-serif','normal',1);
 type(ctx,name,{x:24,y:535,w:590,size:42,align:'center'},green,'sans-serif','bold',2);
 ctx.fillStyle='#edf3ee';ctx.fillRect(42,632,554,108);type(ctx,'MEMBERSHIP NUMBER',{x:42,y:640,w:554,size:21,align:'center'},green,'sans-serif','bold',1);type(ctx,code,{x:42,y:672,w:554,size:50,align:'center'},green,'sans-serif','bold',1);
 ctx.imageSmoothingEnabled=false;ctx.drawImage(g.qrCanvas(code),209,748,220,220);ctx.imageSmoothingEnabled=true;
 type(ctx,'oowbc.com.ng  |  info@oowbc.com.ng  |  @oasisofwisdom',{x:12,y:978,w:614,size:16,align:'center'},green,'sans-serif','normal',1);return c
}
function printPDF(c,code){
 const jpg=Uint8Array.from(atob(c.toDataURL('image/jpeg',.98).split(',')[1]),x=>x.charCodeAt(0)),w=53.98*72/25.4,h=85.60*72/25.4;
 let chunks=[],len=0,offset=[0];const add=v=>{const b=typeof v==='string'?new TextEncoder().encode(v):v;chunks.push(b);len+=b.length};
 const obj=(i,body)=>{offset[i]=len;add(i+' 0 obj\n');add(body);add('\nendobj\n')};
 add('%PDF-1.4\n');obj(1,'<< /Type /Catalog /Pages 2 0 R >>');obj(2,'<< /Type /Pages /Kids [3 0 R] /Count 1 >>');obj(3,'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 '+w.toFixed(4)+' '+h.toFixed(4)+'] /Resources << /XObject << /Im 4 0 R >> >> /Contents 5 0 R >>');
 offset[4]=len;add('4 0 obj\n<< /Type /XObject /Subtype /Image /Width '+c.width+' /Height '+c.height+' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length '+jpg.length+' >>\nstream\n');add(jpg);add('\nendstream\nendobj\n');
 const content='q '+w.toFixed(4)+' 0 0 '+h.toFixed(4)+' 0 0 cm /Im Do Q';obj(5,'<< /Length '+content.length+' >>\nstream\n'+content+'\nendstream');const xref=len;add('xref\n0 6\n0000000000 65535 f \n'+offset.slice(1).map(x=>String(x).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF');
 return new Blob(chunks,{type:'application/pdf'});
}
function downloadIDPDF(c,code){const url=URL.createObjectURL(printPDF(c,code));const a=document.createElement('a');a.href=url;a.download='Oasis-membership-'+String(code).replace(/[^a-z0-9-]/gi,'')+'.pdf';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000)}
async function memberCard(name,code,id){const photo=id?await readPortrait(id):null;return idCard(name,code,photo)}
async function ownCard(name,code){const state=await own();return memberCard(name,code,state?.id)}
async function publicGallery(el,{member=false,name='',preferred=''}={}){
 try{
 const list=await rpc('public_list',{},false);if(!el.isConnected)return;
 const requested=preferred||new URLSearchParams(location.search).get('event')||'';
 if(!list.length){el.innerHTML='<div class="card"><h2>No active programme flyers</h2><p>Check back when the church publishes a programme design.</p></div>';return}
 el.innerHTML='<section class="card"><h2>Choose a programme</h2>'+choose('Programme',list.map(p=>({id:p.id,title:p.title+' · '+dateLabel(p.starts_at)})),'programme')+'<p data-event-note></p><div data-public-editor></div></section>';
 const select=q(el,'[data-select=programme]');if(requested&&list.some(p=>p.id===requested))select.value=requested;
 let generation=0;
 const show=async()=>{const token=++generation,p=list.find(x=>x.id===select.value),target=q(el,'[data-public-editor]');q(el,'[data-event-note]').textContent=p.registration_required?'Approved event registration required.':'Open to everyone — no account required.';target.textContent='Loading programme design…';
 if(p.registration_required&&!member){target.innerHTML='<p>Sign in to My Oasis with the account linked to your approved event registration.</p><a class="btn" href="/member/#graphics&graphic_event='+encodeURIComponent(p.id)+'">Open My Oasis</a>';return}
 try{const data=await rpc('campaign',{id:p.id},member);if(token!==generation||!target.isConnected)return;const t=data.design?{id:data.template_id,kind:'event',title:'Programme design',design:data.design}:templates.find(t=>t.id===data.template_id);if(!t)throw Error('Template not available.');
 mountEditor(target,{kind:'event',options:[t],locked:true,values:{name,title:p.title,date:eventDate(p)},photoLoader:member?async()=>{let s=await own();return readPortrait(s?.id)}:null,onDownload:()=>rpc('generated',{id:p.id},member).catch(()=>{})})}catch(e){if(token===generation)target.textContent=e.message}};
 select.onchange=show;await show()
 }catch(e){if(el.isConnected)el.textContent=e.message}
}
function couples(list){
 const by=new Map(),seen=new Set(),out=[];
 for(const m of list){if(!m.family_id)continue;const a=by.get(m.family_id)||[];a.push(m);by.set(m.family_id,a)}
 for(const a of by.values()){let refs=a.filter(m=>m.relationship==='Reference person'),sp=a.filter(m=>m.relationship==='Spouse');if(refs.length!==1||sp.length!==1)continue;let x=refs[0],y=sp[0];if(x.marital!=='Married'||y.marital!=='Married')continue;let v=x.wedding||y.wedding;if(x.wedding&&y.wedding&&x.wedding!==y.wedding)continue;if(md(v)){seen.add(x.id);seen.add(y.id);out.push({id:x.id,name:x.name+' & '+y.name,date:v,people:[x,y]})}}
 for(const x of list)if(x.marital==='Married'&&md(x.wedding)&&!seen.has(x.id))out.push({id:x.id,name:x.name,date:x.wedding,people:[x]});
 return out.sort((a,b)=>daysUntil(a.date)-daysUntil(b.date))
}
async function admin(el){
 el.innerHTML='<p>Loading Graphics Centre…</p>';
 try{const [directory,settings]=await Promise.all([rpc('directory'),rpc('settings')]);if(!el.isConnected)return;
 let all=[...templates,...settings.templates],mode='birthday';
 el.innerHTML='<section class="gfx-banner"><div><h2>Graphics Centre</h2><p>Personalised church designs, profile photos and public programme publicity.</p></div><a class="btn outline" href="/graphics/" target="_blank" rel="noopener">Open public graphics page</a></section><nav class="gfx-nav">'+[['birthday','Birthdays'],['anniversary','Wedding anniversaries'],['event','Event flyers'],['directory','Photo directory'],['templates','Template manager']].map(([k,v])=>button(v,k)).join('')+'</nav><div data-gfx-pane></div>';
 const host=q(el,'[data-gfx-pane]');
 const switchTo=k=>{mode=k;el.querySelectorAll('.gfx-nav button').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.gfx===k)));paint()};
 el.querySelectorAll('.gfx-nav button').forEach(b=>b.onclick=()=>switchTo(b.dataset.gfx));
 const available=k=>all.filter(t=>t.kind===k);
 async function makeCelebration(kind,record){const edit=q(host,'[data-editor]');edit.textContent='Preparing design…';const people=record?.people||[],photos=await Promise.all(people.map(m=>m.consent?readPortrait(m.id):null));if(!edit.isConnected||mode!==kind)return;
 let note=people.some(m=>!m.consent)?'One or more members have not consented to public use of their saved profile picture. Upload an authorised custom image instead.':'Confirm permission before sharing a member’s photograph.';
 edit.innerHTML='<p class="gfx-note">'+E(note)+'</p><div data-compose></div>';mountEditor(q(edit,'[data-compose]'),{kind,options:available(kind),values:{name:record?.name||'',date:celebrationDate(record?.date)+(kind==='anniversary'&&/^\d{4}-/.test(record?.date||'')?' · '+anniversaryYears(record.date)+' years together':''),joint:false},initialPhotos:photos,staff:true})}
 function celebrations(kind){const list=(kind==='birthday'?directory.filter(x=>md(x.birthday)).map(m=>({id:m.id,name:m.name,date:m.birthday,people:[m]})).sort((a,b)=>daysUntil(a.date)-daysUntil(b.date)):couples(directory));
 host.innerHTML='<div class="card"><h3>'+E(kind==='birthday'?'Upcoming birthdays':'Upcoming wedding anniversaries')+'</h3><p>Celebrations are ordered by the next occurrence. Confirm the couple and date before export.</p><label class="gfx-field">Search members<input data-search type="search" placeholder="Name"></label><div data-list></div>'+button('Create manually','manual','')+'</div><div data-editor class="card ops-section"></div>';
 const paintList=()=>{const search=q(host,'[data-search]').value.toLowerCase();let rows=list.filter(m=>m.name.toLowerCase().includes(search));const row=m=>'<div class="gfx-list-row"><div><strong>'+E(m.name)+'</strong><small>'+E(celebrationDate(m.date))+' · '+(daysUntil(m.date)===0?'Today':daysUntil(m.date)+' days away')+(m.people.length===1&&kind==='anniversary'?' · spouse not confirmed':'')+'</small></div><button class="btn outline small" data-celebrate="'+E(m.id)+'">Create flyer</button></div>';q(host,'[data-list]').innerHTML=rows.slice(0,7).map(row).join('')+(rows.length>7?'<details><summary>More celebrations ('+(rows.length-7)+')</summary>'+rows.slice(7).map(row).join('')+'</details>':'')+(!rows.length?'<p>No matching celebrations.</p>':'');q(host,'[data-list]').querySelectorAll('[data-celebrate]').forEach(b=>b.onclick=()=>makeCelebration(kind,list.find(r=>r.id===b.dataset.celebrate)))};
 q(host,'[data-search]').oninput=paintList;q(host,'[data-gfx=manual]').onclick=()=>makeCelebration(kind,null);paintList();makeCelebration(kind,null)}
 function photoDirectory(){host.innerHTML='<section class="card"><h3>Member photo directory</h3><p>Private member identity records. Photos are loaded only when requested.</p><label class="gfx-field">Search name or membership number<input data-search type="search"></label><label class="gfx-check"><input data-no-photo type="checkbox"> Without profile pictures only</label><div data-list></div></section>';const draw=()=>{let s=q(host,'[data-search]').value.toLowerCase(),rows=directory.filter(m=>(m.name+' '+(m.code||'')).toLowerCase().includes(s)&&(!q(host,'[data-no-photo]').checked||!m.has_photo));const row=m=>'<div class="gfx-list-row"><div><strong>'+E(m.name)+'</strong><small>'+E(m.code||'No member number')+' · '+(m.has_photo?'Photo saved':'No photo')+'</small></div>'+(m.code?'<button class="btn outline small" data-id-card="'+E(m.id)+'">View ID card</button>':'')+'</div>';q(host,'[data-list]').innerHTML=rows.slice(0,10).map(row).join('')+(rows.length>10?'<details><summary>More members ('+(rows.length-10)+')</summary>'+rows.slice(10).map(row).join('')+'</details>':'');q(host,'[data-list]').querySelectorAll('[data-id-card]').forEach(b=>b.onclick=async()=>{let m=directory.find(x=>x.id===b.dataset.idCard);const c=await memberCard(m.name,m.code,m.id);if(!host.isConnected||mode!=='directory')return;const d=g.OasisOpsUI.modal('Membership card','<div data-id-preview class="gfx-id"></div>'+button('Download PNG','save','')+button('Print-size PDF','pdf'));q(d,'[data-id-preview]').append(c);q(d,'[data-gfx=save]').onclick=()=>save(c,'Oasis-membership-'+m.code);q(d,'[data-gfx=pdf]').onclick=()=>downloadIDPDF(c,m.code)})};q(host,'[data-search]').oninput=draw;q(host,'[data-no-photo]').onchange=draw;draw()}
 function events(){let progs=settings.programmes;host.innerHTML='<section class="card"><h3>Public programme flyers</h3><p>Choose an existing programme. Public access is off until you enable it. Counts are approximate export actions, not unique people.</p><label class="gfx-field">Search programmes<input data-search type="search"></label><div data-programmes></div><div data-campaign></div></section><div class="card ops-section" data-editor></div>';
 const chooseProgramme=p=>{const box=q(host,'[data-campaign]');box.innerHTML='<h3>'+E(p.title)+'</h3>'+choose('Event template',available('event'),'template')+'<label class="gfx-check"><input data-enable type="checkbox" '+(p.enabled?'checked':'')+'> Enable public flyer</label><label class="gfx-check"><input data-required type="checkbox" '+(p.registration_required?'checked':'')+'> Require approved event registration (My Oasis sign-in)</label>'+button('Save programme settings','save','')+'<p>Downloads / shares: '+E(p.generated)+'</p><label class="gfx-field">Direct link<input readonly data-link value="'+E(location.origin+'/graphics/?event='+p.id)+'"></label>'+button('Copy public link','copy')+'<p data-status role="status"></p>';const select=q(box,'[data-select=template]');select.value=p.template_id||available('event')[0].id;const editor=q(host,'[data-editor]');editor.innerHTML='<label class="gfx-field">Find a member (optional)<input type="search" data-member-search placeholder="Search name or membership number"></label><div data-member-results></div><div data-event-compose></div>';let person=null,photo=null,gen=0;const show=()=>mountEditor(q(editor,'[data-event-compose]'),{kind:'event',options:available('event'),selected:select.value,values:{name:person?.name||'',title:p.title,date:eventDate(p)},initialPhotos:[photo],staff:true});q(editor,'[data-member-search]').oninput=e=>{const term=e.target.value.trim().toLowerCase(),result=q(editor,'[data-member-results]');result.innerHTML=term?directory.filter(m=>(m.name+' '+(m.code||'')).toLowerCase().includes(term)).slice(0,8).map(m=>'<button type="button" class="btn outline small" data-member="'+E(m.id)+'">'+E(m.name)+'</button>').join(''):'';result.querySelectorAll('[data-member]').forEach(b=>b.onclick=async()=>{const token=++gen;person=directory.find(m=>m.id===b.dataset.member);photo=person.consent?await readPortrait(person.id):null;if(token!==gen||!editor.isConnected)return;result.textContent=person.name+(person.consent?' selected.':' selected. Upload an authorised custom picture.');show()})};select.onchange=show;show();q(box,'[data-gfx=save]').onclick=async()=>{try{const patch={id:p.id,template_id:select.value,enabled:q(box,'[data-enable]').checked,registration_required:q(box,'[data-required]').checked};await rpc('save_campaign',patch);Object.assign(p,patch);q(box,'[data-status]').textContent='Programme flyer settings saved.'}catch(e){q(box,'[data-status]').textContent=e.message}};q(box,'[data-gfx=copy]').onclick=async()=>{try{await navigator.clipboard.writeText(q(box,'[data-link]').value);q(box,'[data-status]').textContent='Link copied.'}catch{q(box,'[data-link]').select()}}};
 const list=()=>{const s=q(host,'[data-search]').value.toLowerCase(),rows=progs.filter(p=>p.title.toLowerCase().includes(s));const row=p=>'<div class="gfx-list-row"><div><strong>'+E(p.title)+'</strong><small>'+E(eventDate(p))+' · '+(p.enabled?'Public flyer enabled':p.published?'Not enabled':'Unpublished')+'</small></div><button class="btn outline small" data-programme="'+E(p.id)+'">Manage</button></div>';q(host,'[data-programmes]').innerHTML=rows.slice(0,7).map(row).join('')+(rows.length>7?'<details><summary>More programmes ('+(rows.length-7)+')</summary>'+rows.slice(7).map(row).join('')+'</details>':'');q(host,'[data-programmes]').querySelectorAll('[data-programme]').forEach(b=>b.onclick=()=>chooseProgramme(progs.find(p=>p.id===b.dataset.programme)))};q(host,'[data-search]').oninput=list;list()}
 function manager(){host.innerHTML='<section class="card"><h3>Reusable template editor</h3><p>Choose a category and starter design, upload your own background, then adjust the photo and text boxes using the live preview. Save a new reusable version; existing templates remain unchanged.</p>'+choose('Category',['birthday','anniversary','event'].map(x=>({id:x,title:x})),'category')+'<div data-manager></div></section>';const show=()=>{const kind=q(host,'[data-select=category]').value;mountEditor(q(host,'[data-manager]'),{kind,options:available(kind),values:{name:kind==='anniversary'?'Daniel & Grace':'Daniel Adebayo',date:'15 January',title:kind==='event'?'Oasis Youth Connect 2027':''},customize:true,onSave:async t=>{await rpc('save_template',t);all.push(t)}})};q(host,'[data-select=category]').onchange=show;show()}
 function paint(){if(mode==='birthday'||mode==='anniversary')celebrations(mode);else if(mode==='directory')photoDirectory();else if(mode==='event')events();else manager()}
 switchTo('birthday')
 }catch(e){if(el.isConnected)el.textContent=e.message}
}
g.OasisGraphics={admin,profile,publicGallery,ownCard,memberCard,printPDF,downloadIDPDF,templates,render,idCard,couples,daysUntil,designFor,fromFile};
})(window);
