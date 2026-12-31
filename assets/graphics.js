(function(g){
'use strict';
const API=g.OasisAPI,E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])),q=(el,s)=>el.querySelector(s);
const rpc=(action,payload={},auth=true)=>API.rpc('oasis_graphics',{action,payload},auth);
const W=1080,H=1350, logoPath='/assets/logo-small.webp';
const templates=[
 ['birthday-royal','birthday','Royal Elegance','#102e23','#1b6249','#8f6327','#173d2b','royal'],
 ['birthday-grace','birthday','Grace & Beauty','#f5e6d7','#e3b6a4','#8a5b34','#263f32','garden'],
 ['birthday-joy','birthday','Joyful Celebration','#21163c','#785199','#ffd168','#fff5de','festive'],
 ['anniversary-timeless','anniversary','Timeless Love','#fff3df','#ccaa77','#916833','#3d3428','garden'],
 ['anniversary-covenant','anniversary','Covenant of Love','#0b2c22','#20553b','#906327','#173d2b','royal'],
 ['anniversary-together','anniversary','Together in Grace','#3b1929','#9b5366','#f4c194','#fff7e9','festive'],
 ['event-energetic','event','Energetic','#062231','#087c79','#ffd675','#f3fbff','energy'],
 ['event-majestic','event','Majestic','#151c42','#263c76','#e4c580','#fff5df','royal'],
 ['event-atmospheric','event','Atmospheric','#151128','#704b9d','#f1d193','#fff7fe','sky']
].map(([id,kind,title,bg,high,accent,ink,style])=>({id,kind,title,design:{bg,high,accent,ink,style,art:id,premium:true}}));
const defaultDesign=kind=>kind==='event'?{
 photo:{x:534,y:185,w:484,h:885,shape:'arch'},name:{x:535,y:1053,w:491,size:42,align:'center'},heading:{x:40,y:550,w:484,size:122,align:'left'},date:{x:55,y:1050,w:465,size:45,align:'left'},title:{x:50,y:280,w:468,size:82,align:'left'}}:
 {photo:{x:277,y:355,w:526,h:526,shape:'circle'},photo2:{x:555,y:420,w:460,h:460,shape:'circle'},name:{x:80,y:895,w:920,size:75,align:'center'},heading:{x:55,y:135,w:970,size:114,align:'center'},date:{x:190,y:1010,w:700,size:45,align:'center'},title:{x:85,y:1105,w:910,size:35,align:'center'}};
const color=(v,f)=>/^#[0-9a-f]{6}$/i.test(v||'')?v:f;
const number=(v,f,min,max)=>Number.isFinite(+v)?Math.min(max,Math.max(min,+v)):f;
const layerNames={photo:'Photo',photo2:'Second photo',jointPhoto:'Joint photo',name:'Name',heading:'Headline',date:'Date',title:'Programme title / message',brand:'Church branding',footer:'Website'};
const artIds=new Set(templates.map(t=>t.id));
const fonts={'serif':'Georgia, serif','sans-serif':'Arial, sans-serif','elegant':'"Oasis Playfair", Georgia, serif','display':'"Oasis Barlow", Arial, sans-serif','modern':'"Oasis Montserrat", Arial, sans-serif'};
function designFor(t){
 const raw=t.design||{},kind=t.kind,def=defaultDesign(kind);
 def.brand={x:70,y:42,w:940,size:31,align:'center'};
 def.footer={x:100,y:1260,w:880,size:27,align:'center'};
 if(kind==='anniversary'){def.photo={x:92,y:365,w:418,h:418,shape:'circle'};def.photo2={x:570,y:365,w:418,h:418,shape:'circle'};def.jointPhoto={x:281,y:330,w:518,h:505,shape:'circle'};def.heading={...def.heading,size:86,y:205};def.name={...def.name,y:815,size:64};def.date={...def.date,y:946};def.title={...def.title,y:1038};def.footer={...def.footer,y:1190}}
 else delete def.photo2;
 const out={bg:color(raw.bg,'#143e2d'),high:color(raw.high,'#35664c'),accent:color(raw.accent,'#e1c484'),ink:color(raw.ink,'#ffffff'),style:raw.style||'royal',art:artIds.has(raw.art)?raw.art:'',premium:!!raw.premium,background:typeof raw.background==='string'&&/^data:image\/(jpeg|png|webp);base64,[a-z0-9+/=]+$/i.test(raw.background)?raw.background:'',font:Object.hasOwn(fonts,raw.font)?raw.font:'serif'};
 for(const [key,v] of Object.entries(def)){
  const a=raw[key]||{},isPhoto=!!v.h;
  const w=number(a.w,v.w,40,W),h=isPhoto?number(a.h,v.h,40,H):number(a.h,Math.min(H-v.y,Math.max(v.size*2.3,55)),30,H);
  out[key]={x:number(a.x,v.x,0,W-w),y:number(a.y,v.y,0,H-h),w,h,visible:a.visible!==false,...(isPhoto?{shape:['circle','arch','rectangle'].includes(a.shape)?a.shape:v.shape,border:number(a.border,raw.premium?10:0,0,25),borderColor:color(a.borderColor,out.accent)}:{size:number(a.size,v.size,16,180),align:['left','center','right'].includes(a.align)?a.align:v.align,color:color(a.color,key==='heading'?out.accent:out.ink),font:Object.hasOwn(fonts,a.font)?a.font:(raw.premium?(key==='heading'?(kind==='event'?'display':'elegant'):key==='name'?(kind==='event'?'modern':'elegant'):'modern'):out.font),weight:a.weight==='normal'?'normal':'bold',maxLines:number(a.maxLines,key==='heading'?(kind==='event'?4:2):key==='title'?(kind==='event'?3:2):2,1,5),plaque:a.plaque===true||(a.plaque!==false&&raw.premium&&(key==='name'||(key==='date'&&kind!=='event'))),plaqueColor:color(a.plaqueColor,key==='date'&&kind!=='event'?'#e8bf69':kind==='event'?'#dfb554':'#103f29'),italic:a.italic===true||(a.italic!==false&&raw.premium&&key==='heading')})}
 }
 if(raw.premium&&!raw.name){out.name.color=kind==='event'?'#092a2a':'#fff4cf';if(kind!=='event')out.date.color='#213a24'}
 if(raw.premium&&kind==='event'&&!raw.heading){out.heading.color='#f5d273';out.title.color='#ffffff';out.heading.h=405;out.title.h=270;out.name.h=112;out.date.h=132;out.brand.align='left'}
 if(raw.premium&&kind!=='event'&&!raw.heading){out.heading.h=kind==='anniversary'?155:205;out.name.h=110;out.date.h=74;out.title.h=120;out.heading.maxLines=2;out.footer.color=out.ink;if(raw.art==='anniversary-covenant'){out.brand.color='#fff9ed';out.footer.color='#fff9ed';out.title.color='#173d2b'}if(raw.art==='birthday-royal'){out.brand.color='#fff9ed';out.heading.color='#ffe7a2';out.title.color='#fff9ed';out.footer.color='#fff9ed'}}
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
function framePath(ctx,b){ctx.beginPath();if(b.shape==='circle')ctx.ellipse(b.x+b.w/2,b.y+b.h/2,b.w/2,b.h/2,0,0,Math.PI*2);else if(b.shape==='arch'){const r=Math.min(b.w/2,b.h);ctx.moveTo(b.x,b.y+b.h);ctx.lineTo(b.x,b.y+r);ctx.quadraticCurveTo(b.x,b.y,b.x+b.w/2,b.y);ctx.quadraticCurveTo(b.x+b.w,b.y,b.x+b.w,b.y+r);ctx.lineTo(b.x+b.w,b.y+b.h);ctx.closePath()}else ctx.rect(b.x,b.y,b.w,b.h)}
function portrait(ctx,b,im,crop,accent,base='#315347',premium=false){
 if(b.visible===false)return;const width=b.border===undefined?8:b.border;
 ctx.save();if(premium){ctx.shadowColor='#0008';ctx.shadowBlur=25;ctx.shadowOffsetY=14}framePath(ctx,b);ctx.fillStyle=base;ctx.fill();ctx.restore();
 ctx.save();framePath(ctx,b);ctx.clip();if(im)cover(ctx,im,b.x,b.y,b.w,b.h,crop);else{
 const x=b.x+b.w/2,y=b.y+b.h*.37,r=Math.min(b.w,b.h)*.13;ctx.fillStyle='rgba(255,255,255,.38)';ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fill();ctx.beginPath();ctx.ellipse(x,b.y+b.h*.82,b.w*.34,b.h*.26,0,0,Math.PI*2);ctx.fill()}
 ctx.restore();if(width>0){ctx.save();framePath(ctx,b);const gold=ctx.createLinearGradient(b.x,b.y,b.x+b.w,b.y+b.h);gold.addColorStop(0,'#fff1bc');gold.addColorStop(.24,'#a87223');gold.addColorStop(.48,'#ffe8a4');gold.addColorStop(.72,'#b47927');gold.addColorStop(1,'#f6d987');ctx.strokeStyle=premium?gold:(b.borderColor||accent);ctx.lineWidth=width;ctx.stroke();if(premium&&width>=5){ctx.lineWidth=2;ctx.strokeStyle='#ffefc0';ctx.stroke()}ctx.restore()}
}
function type(ctx,value,b,ink,font='serif',weight='bold',maxLines=3,premium=false){
 if(!b||b.visible===false)return;let s=String(value||'').trim().slice(0,220);if(!s)return;let size=b.size,lines=[],family=fonts[b.font||font]||fonts.serif,style=(b.italic?'italic ':'')+(b.weight||weight)+' ',limit=Math.max(1,Math.min(maxLines,b.maxLines||maxLines));
 function wrap(){let result=[],line='';for(const word of s.split(/\s+/)){if(ctx.measureText(word).width>b.w-10){return null}if(line&&ctx.measureText(line+' '+word).width>b.w-10){result.push(line);line=word}else line+=(line?' ':'')+word}if(line)result.push(line);return result}
 for(;size>=14;size-=2){ctx.font=style+size+'px '+family;lines=wrap();if(lines&&lines.length<=limit&&(!b.h||lines.length*size*1.06<=b.h-4))break}
 if(!lines){ctx.font=style+'14px '+family;lines=[s];size=14}ctx.save();
 ctx.fillStyle=b.color||ink;ctx.textAlign=b.align;ctx.textBaseline='top';const x=b.x+(b.align==='center'?b.w/2:b.align==='right'?b.w:0);const top=b.y+(b.plaque?Math.max(0,((b.h||size*1.15)-lines.length*size*1.06)/2):0);
 if(premium&&!b.plaque&&['#ffffff','#fff9ed','#fff5de','#fff7e9','#fff5df','#fff7fe','#f3fbff','#f5d273','#ffd168','#f6dd9a','#f4c194'].includes(b.color||ink)){ctx.shadowColor='#0008';ctx.shadowBlur=5;ctx.shadowOffsetY=3}
 lines.slice(0,limit).forEach((l,i)=>ctx.fillText(l,x,top+i*size*1.06,b.w));ctx.restore()
}
function plaque(ctx,b,d){
 if(!b.visible||!b.plaque)return;ctx.save();const x=b.x-10,y=b.y-6,w=b.w+20,h=b.h+12,g=ctx.createLinearGradient(x,y,x,y+h);g.addColorStop(0,b.plaqueColor);g.addColorStop(.48,b.plaqueColor);g.addColorStop(1,d.premium?'#917039':b.plaqueColor);
 ctx.beginPath();ctx.moveTo(x+24,y);ctx.lineTo(x+w-24,y);ctx.quadraticCurveTo(x+w-18,y+18,x+w,y+18);ctx.lineTo(x+w,y+h-18);ctx.quadraticCurveTo(x+w-18,y+h-18,x+w-24,y+h);ctx.lineTo(x+24,y+h);ctx.quadraticCurveTo(x+18,y+h-18,x,y+h-18);ctx.lineTo(x,y+18);ctx.quadraticCurveTo(x+18,y+18,x+24,y);ctx.closePath();ctx.shadowColor='#0005';ctx.shadowBlur=12;ctx.shadowOffsetY=6;ctx.fillStyle=d.premium?g:b.plaqueColor;ctx.fill();ctx.shadowBlur=0;ctx.strokeStyle=d.accent;ctx.lineWidth=d.premium?4:2;ctx.stroke();ctx.restore()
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
let logoPromise,fontsPromise;
const logo=()=>logoPromise||(logoPromise=img(logoPath).catch(()=>null));
const artCache=new Map();
function artwork(id){if(!artCache.has(id))artCache.set(id,img('/assets/graphics-art/'+id+'.webp').catch(()=>null));return artCache.get(id)}
function loadFonts(){if(!g.document?.fonts)return Promise.resolve();return fontsPromise||(fontsPromise=Promise.allSettled([document.fonts.load('italic 700 90px "Oasis Playfair"'),document.fonts.load('700 60px "Oasis Playfair"'),document.fonts.load('italic 700 100px "Oasis Barlow"'),document.fonts.load('700 60px "Oasis Montserrat"')]))}
async function render(t,values={},photos=[],crops=[]){
 const d=designFor(t),c=canvas(W,H),ctx=c.getContext('2d');await loadFonts();artistic(ctx,d);
 const back=d.background?await img(d.background):d.art?await artwork(d.art):null;if(back)cover(ctx,back,0,0,W,H);if(d.art==='birthday-royal'&&!d.background){ctx.save();const v=ctx.createRadialGradient(W/2,H*.46,225,W/2,H*.46,860);v.addColorStop(0,'#0b402d');v.addColorStop(.57,'#0a3b2deb');v.addColorStop(1,'#123d2c65');ctx.fillStyle=v;ctx.fillRect(0,0,W,H);ctx.restore()}
 const l=await logo();
 if(d.brand.visible){const b=d.brand,lw=Math.min(90,b.h-8),total=Math.min(b.w,900),left=b.align==='left'?b.x:b.x+(b.w-total)/2;
 if(l)ctx.drawImage(l,left,b.y,lw,lw);type(ctx,'OASIS OF WISDOM BIBLE CHURCH',{...b,x:left+lw+18,y:b.y+15,w:total-lw-18,align:b.align==='left'?'left':'center',h:Math.max(45,b.h-15),maxLines:2},d.ink,'modern','bold',2)}
 const isEvent=t.kind==='event',ann=t.kind==='anniversary',p1=ann&&values.joint?d.jointPhoto:d.photo;
 portrait(ctx,p1,photos[0],crops[0],d.accent,d.high,d.premium);if(ann&&!values.joint)portrait(ctx,d.photo2,photos[1],crops[1],d.accent,d.high,d.premium);
 const heading=values.heading||(isEvent?'I WILL BE THERE!':ann?'Happy Anniversary!':'Happy Birthday!');
 for(const [key,val] of [['heading',heading],['name',values.name||'Your name'],['date',values.date||''],['title',values.title||(isEvent?'Your programme':ann?'May your covenant be blessed with lasting joy.':'May your new year be filled with God’s goodness, grace and joy.')],['footer','oowbc.com.ng']]){
 const b=d[key];if(!b?.visible)continue;plaque(ctx,b,d);if(isEvent&&key==='heading'&&artIds.has(t.id)&&d.premium){type(ctx,'I WILL BE',{...b,h:156,size:112,color:'#ffffff',maxLines:1},d.ink,'display','bold',1,true);type(ctx,'THERE!',{...b,y:b.y+133,h:212,size:169,color:'#f5d273',maxLines:1},d.ink,'display','bold',1,true)}else type(ctx,(isEvent&&key==='title'&&artIds.has(t.id)?String(val).toUpperCase():val),b,d.ink,d.font,'bold',b.maxLines||2,d.premium)
 }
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
function daysUntil(v){const value=md(v);if(!value)return 9999;const now=new Intl.DateTimeFormat('sv-SE',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date()),[m,d]=value.split('-').map(Number);if(m<1||m>12||d<1||d>new Date(Date.UTC(2000,m,0)).getUTCDate())return 9999;const occurrence=y=>Date.UTC(y,m-1,Math.min(d,new Date(Date.UTC(y,m,0)).getUTCDate()));const y=+now.slice(0,4),today=Date.parse(now),thisYear=occurrence(y);return Math.round(((thisYear<today?occurrence(y+1):thisYear)-today)/86400000)}
async function readPortrait(id){try{if(!id)return null;const blob=await API.graphicsPhoto(id);const u=URL.createObjectURL(blob);try{return await img(u)}finally{URL.revokeObjectURL(u)}}catch{return null}}
async function own(){try{return await rpc('my_photo')}catch{return null}}
function mountEditor(el,{kind,options,selected,values={},initialPhotos=[],onDownload=null,photoLoader=null,locked=false,customize=false,onSave=null,staff=false}){
 let t=options.find(x=>x.id===selected)||options[0],images=[...initialPhotos],original=[...initialPhotos],crops=[{zoom:1,x:50,y:50},{zoom:1,x:50,y:50}],v={...values},last=null,gen=0;
 if(!t){el.textContent='No template is available.';return}
 el.innerHTML='<div class="gfx-workbench"><div class="gfx-controls">'+(!locked?choose('Design',options,'template'):'')+field('name',kind==='anniversary'?'Couple’s names':'Name',v.name||'')+(!locked?field('date','Date',v.date||'')+field('title',kind==='event'?'Programme title':'Message',v.title||''):'')+(kind==='anniversary'?'<label class="gfx-check"><input type="checkbox" data-joint '+(v.joint?'checked':'')+'> Use one joint photograph</label>':'')+upload(0,'Upload photograph')+(kind==='anniversary'?'<div data-second-photo>'+upload(1,'Upload second photograph')+'</div>':'')+(photoLoader?button('Use saved profile photo','profile'):'')+(customize?'<details open><summary>Template layout editor</summary><div data-design-editor></div></details>'+field('templateName','New template name','')+button('Save as reusable template','save-template',''):'')+'<div class="gfx-actions">'+button('Download PNG','download','')+button('Share flyer','share')+'</div><p data-gfx-status role="status"></p></div><div class="gfx-preview"><div data-preview aria-live="polite">Preparing preview…</div><p>1080 × 1350 px · ready for social media</p></div></div>';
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
 const ready=async()=>{if(!String(v.name||'').trim())throw Error('Enter the name first.');if(!images[0]||(kind==='anniversary'&&!v.joint&&designFor(t).photo2?.visible!==false&&!images[1]))throw Error('Add the photograph'+(kind==='anniversary'&&!v.joint?'s':'')+' before exporting.');return render(t,v,images,crops)};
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
 el.innerHTML='<div class="gfx-profile"><div data-profile-preview></div><div><h3>My profile picture</h3><p>Upload a JPG, PNG or WebP. Your portrait is cropped to a square and compressed to a maximum of 300 KB; the original stays on your device.</p><label class="gfx-field">Choose a picture<input type="file" data-profile-file accept="image/jpeg,image/png,image/webp"></label>'+cropControls(0)+button('Save profile picture','save','')+button('Remove picture','remove')+'<p data-profile-status role="status"></p></div></div>';
 let picture=state.has_photo?await readPortrait(state.id):null,pending=null,crop={zoom:1,x:50,y:50},out=q(el,'[data-profile-status]'),preview=canvas(640,640);
 const paint=()=>{let ctx=preview.getContext('2d');ctx.fillStyle='#e8efe7';ctx.fillRect(0,0,640,640);if(pending||picture)cover(ctx,pending||picture,0,0,640,640,crop);else portrait(ctx,{x:12,y:12,w:616,h:616,shape:'circle'},null,{},'#d9b86c');q(el,'[data-profile-preview]').replaceChildren(preview)};
 paint();q(el,'[data-profile-file]').onchange=async e=>{try{pending=await fromFile(e.target.files[0]);crop={zoom:1,x:50,y:50};el.querySelectorAll('[data-crop]').forEach(x=>x.value=crop[x.dataset.crop.split('-')[1]]);paint()}catch(e){out.textContent=e.message}};
 el.querySelectorAll('[data-crop]').forEach(x=>x.oninput=()=>{crop[x.dataset.crop.split('-')[1]]=+x.value;paint()});
 const saveBtn=q(el,'[data-gfx=save]');saveBtn.onclick=async()=>{if(!pending&&!picture){out.textContent='Choose a picture first.';return}saveBtn.disabled=true;try{let quality=.86,b=await new Promise(r=>preview.toBlob(r,'image/jpeg',quality));while(b.size>300*1024&&quality>.3){quality-=.1;b=await new Promise(r=>preview.toBlob(r,'image/jpeg',quality))}if(b.size>300*1024)throw Error('Picture is too large after compression.');await API.graphicsPhoto(state.id,b);picture=await readPortrait(state.id);pending=null;crop={zoom:1,x:50,y:50};paint();out.textContent='Profile picture saved.'}catch(e){out.textContent=e.message}finally{saveBtn.disabled=false}};
 q(el,'[data-gfx=remove]').onclick=async()=>{if(!confirm('Remove your saved profile picture?'))return;try{await API.graphicsPhoto(state.id,null,true);picture=pending=null;paint();out.textContent='Profile picture removed.'}catch(e){out.textContent=e.message}};
}
async function idCard(name,code,photo=null){
 const c=canvas(638,1011),ctx=c.getContext('2d'),green='#234e3e',gold='#d5b671';ctx.fillStyle='#fff';ctx.fillRect(0,0,638,1011);
 const curve=(y,center,fill)=>{ctx.beginPath();ctx.moveTo(0,0);ctx.lineTo(638,0);ctx.lineTo(638,y);ctx.quadraticCurveTo(319,center,0,y);ctx.closePath();ctx.fillStyle=fill;ctx.fill()};
 curve(278,448,gold);curve(272,441,'#fff');curve(268,436,green);
 ctx.save();ctx.beginPath();ctx.moveTo(0,0);ctx.lineTo(638,0);ctx.lineTo(638,268);ctx.quadraticCurveTo(319,436,0,268);ctx.closePath();ctx.clip();ctx.strokeStyle='#6b907c';ctx.globalAlpha=.25;ctx.lineWidth=2.5;for(const r of [110,146,182,218,254,290]){ctx.beginPath();ctx.arc(660,282,r,0,Math.PI*2);ctx.stroke()}ctx.restore();
 const l=await logo();if(l)ctx.drawImage(l,40,37,150,150);
 type(ctx,'Oasis of Wisdom',{x:207,y:62,w:415,size:51,align:'left'},'#fff','serif','bold',1);
 type(ctx,'Bible Church',{x:207,y:115,w:415,size:51,align:'left'},'#fff','serif','bold',1);
 type(ctx,'MY OASIS  /  MEMBERSHIP CARD',{x:42,y:204,w:352,size:21,align:'left'},gold,'sans-serif','normal',1);ctx.fillStyle=gold;ctx.fillRect(404,219,155,2);
 ctx.save();ctx.shadowColor='#0003';ctx.shadowBlur=15;ctx.shadowOffsetY=6;ctx.beginPath();ctx.arc(319,433,185,0,Math.PI*2);ctx.fillStyle='#fff';ctx.fill();ctx.restore();
 ctx.beginPath();ctx.arc(319,433,178,0,Math.PI*2);ctx.fillStyle=gold;ctx.fill();
 portrait(ctx,{x:148,y:262,w:342,h:342,shape:'circle',border:0},photo,{},gold,'#759284');
 type(ctx,'MEMBER NAME',{x:20,y:657,w:598,size:21,align:'center'},'#52675d','sans-serif','normal',1);
 type(ctx,name,{x:22,y:690,w:594,h:73,size:41,align:'center'},green,'serif','bold',2);
 ctx.fillStyle=gold;ctx.fillRect(245,759,148,3);
 ctx.beginPath();ctx.roundRect(32,779,574,177,15);ctx.fillStyle='#e8f1eb';ctx.fill();
 type(ctx,'MEMBERSHIP NUMBER',{x:57,y:816,w:281,size:19,align:'left'},green,'sans-serif','normal',1);
 type(ctx,code,{x:54,y:852,w:283,size:53,align:'left'},green,'serif','bold',1);
 ctx.fillStyle=gold;ctx.fillRect(356,797,2,141);
 ctx.beginPath();ctx.roundRect(405,790,164,157,8);ctx.fillStyle='#fff';ctx.fill();ctx.strokeStyle=gold;ctx.lineWidth=2;ctx.stroke();ctx.imageSmoothingEnabled=false;ctx.drawImage(g.qrCanvas(code),413,796,148,148);ctx.imageSmoothingEnabled=true;
 ctx.fillStyle=green;ctx.fillRect(0,970,638,41);type(ctx,'oowbc.com.ng  |  info@oowbc.com.ng  |  @oasisofwisdom',{x:12,y:984,w:614,size:14,align:'center'},'#fff','sans-serif','normal',1);c.setAttribute('role','img');c.setAttribute('aria-label','Oasis membership card: '+name+', '+code);return c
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
function sampleValues(kind){return {name:kind==='anniversary'?'Daniel & Grace Adebayo':'Grace Adeyemi',date:kind==='event'?'11–13 June 2027':'15 January',title:kind==='event'?'Oasis Youth Connect 2027':'',joint:false}}
function templateStudio(host,all,available,onSave){
 let kind='birthday',editing=null,view=0;
 function library(){
  const token=++view;editing=null;
  host.innerHTML='<section class="card"><div class="gfx-studio-top"><div><h3>Template library</h3><p>Choose a design, or upload your own finished artwork from Canva, Photoshop or another design tool.</p></div>'+button('Upload your own design','upload-art','')+'</div>'+choose('Template category',[{id:'birthday',title:'Birthday'},{id:'anniversary',title:'Wedding anniversary'},{id:'event',title:'Event publicity'}],'category')+'<div class="gfx-template-grid" data-template-grid></div></section>';
  const category=q(host,'[data-select=category]');category.value=kind;category.onchange=()=>{kind=category.value;library()};
  q(host,'[data-gfx=upload-art]').onclick=()=>open(null,true);
  const grid=q(host,'[data-template-grid]');
  for(const t of available(kind)){const item=document.createElement('article');item.className='gfx-template-card';item.innerHTML='<div data-template-preview></div><div><strong>'+E(t.title)+'</strong><small>'+ (t.id.startsWith('custom-')?'Your template':'Oasis collection')+'</small>'+button(t.id.startsWith('custom-')?'Edit template':'Customise design','edit')+'</div>';grid.append(item);q(item,'[data-gfx=edit]').onclick=()=>open(t,false);render(t,sampleValues(t.kind)).then(c=>{if(view===token&&item.isConnected)q(item,'[data-template-preview]').replaceChildren(c)}).catch(()=>{})}
 }
 function open(t,importing){
  const token=++view,original=t?.id.startsWith('custom-')?t:null;
  kind=t?.kind||kind;let working=designFor(t||{kind,design:{bg:'#f4eee6',high:'#ece8df',accent:'#bd9a52',ink:'#173e2c',premium:false}});
  if(importing){working.brand.visible=false;working.footer.visible=false;working.heading.visible=false;working.title.visible=false;working.date.visible=kind!=='event';working.name.plaque=false;working.premium=false;working.art=''}
  let selected='photo',values=sampleValues(kind),showBoxes=true,gen=0,lastCanvas=null;
  host.innerHTML='<section class="card"><div class="gfx-studio-top"><div><h3>'+E(importing?'Import your own template':'Edit template')+'</h3><p>'+E(importing?'Upload the artwork, then tell Oasis where each photo and variable text should appear.':'Adjust the artwork and the dynamic fields. The original Oasis starter design cannot be overwritten.')+'</p></div>'+button('Back to template library','library')+'</div><div class="gfx-studio-upload"><label class="gfx-field">Upload finished artwork (JPG, PNG or WebP)<input type="file" data-import-art accept="image/jpeg,image/png,image/webp"></label><p class="gfx-studio-guide">Recommended image: 1080 × 1350 pixels (4:5). Keep the photo area and name/date areas empty. Artwork can include your logo, headline and other fixed text; switch off any duplicate layers below.</p><p data-art-status role="status">'+(working.background?'Custom artwork loaded.':working.art?'Oasis artwork loaded.':'Choose your artwork to get started.')+'</p></div><div class="gfx-studio-layout"><div class="gfx-artboard-wrap"><div class="gfx-artboard" data-artboard><div data-art-canvas></div><div data-art-layers></div></div><p class="gfx-artboard-note">Drag a labelled box to move it. Drag its lower-right handle to resize it. Use the controls for precise positioning.</p><label class="gfx-check"><input data-show-boxes type="checkbox" checked> Show editing guides</label>'+(kind==='anniversary'?'<label class="gfx-check"><input data-joint-preview type="checkbox"> Preview joint photo instead of two portraits</label>':'')+'</div><div><label class="gfx-field">Template name<input data-template-name maxlength="100" value="'+E(original?.title||'')+'" placeholder="e.g. Youth Connect 2027"></label><h4>Dynamic layers</h4><div class="gfx-layer-picker" data-layer-picker></div><div class="gfx-layer-inspector" data-layer-inspector></div><details><summary>Preview text (not saved as member data)</summary>'+field('name','Sample name',values.name)+field('date','Sample date',values.date)+field('title','Sample programme / message',values.title)+'</details><div class="gfx-studio-actions">'+button(original?'Save changes':'Save template','save-design','')+(original?button('Save as new copy','copy-design'):'')+'</div><p data-studio-status role="status"></p></div></div></section>';
  const status=q(host,'[data-studio-status]'),say=m=>status.textContent=m,artStatus=q(host,'[data-art-status]'),board=q(host,'[data-artboard]'),layerHost=q(host,'[data-art-layers]');
  let keys=Object.keys(layerNames).filter(key=>working[key]&&(!values.joint?key!=='jointPhoto':!['photo','photo2'].includes(key)));
  const live=async()=>{const i=++gen;try{const c=await render({kind,design:working},values);if(view===token&&i===gen&&board.isConnected){lastCanvas=c;q(board,'[data-art-canvas]').replaceChildren(c)}}catch(e){say(e.message)}};
  let scheduled=false;function queue(){if(scheduled)return;scheduled=true;requestAnimationFrame(()=>{scheduled=false;live()})}
  function positionBox(box,key){const a=working[key];Object.assign(box.style,{left:a.x/W*100+'%',top:a.y/H*100+'%',width:a.w/W*100+'%',height:a.h/H*100+'%'})}
  function normalize(key){const a=working[key];a.w=number(a.w,200,40,W);a.h=number(a.h,80,30,H);a.x=number(a.x,0,0,W-a.w);a.y=number(a.y,0,0,H-a.h)}
  function inspector(){
   const a=working[selected];if(!a)return;const photo=['photo','photo2','jointPhoto'].includes(selected),p=q(host,'[data-layer-inspector]');
   const num=(k,label,min,max)=>'<label>'+E(label)+'<input type="number" min="'+min+'" max="'+max+'" step="1" data-setting="'+k+'" value="'+Math.round(a[k])+'"></label>';
   const choice=(k,label,options)=>'<label>'+E(label)+'<select data-setting="'+k+'">'+options.map(([v,n])=>'<option value="'+E(v)+'" '+(a[k]===v?'selected':'')+'>'+E(n)+'</option>').join('')+'</select></label>';
   const check=(k,label)=>'<label class="gfx-check"><input type="checkbox" data-setting="'+k+'" '+(a[k]?'checked':'')+'>'+E(label)+'</label>';
   const col=(k,label)=>'<label>'+E(label)+'<input type="color" data-setting="'+k+'" value="'+E(a[k])+'"></label>';
   p.innerHTML='<h4>'+E(layerNames[selected])+'</h4>'+check('visible','Show this layer')+'<div class="gfx-number-grid">'+num('x','Left',0,W)+num('y','Top',0,H)+num('w','Width',40,W)+num('h','Height',30,H)+(photo?choice('shape','Photo shape',[['circle','Circle / oval'],['arch','Arch'],['rectangle','Rectangle']])+num('border','Border width',0,25)+col('borderColor','Border colour'):num('size','Text size',16,180)+choice('font','Font',[['modern','Montserrat'],['elegant','Playfair Display'],['display','Barlow Condensed'],['sans-serif','Sans serif'],['serif','Serif']])+choice('align','Alignment',[['left','Left'],['center','Centre'],['right','Right']])+col('color','Text colour')+num('maxLines','Maximum lines',1,5))+'</div>'+(!photo?check('italic','Italic')+check('plaque','Add nameplate / text panel')+'<div class="gfx-number-grid">'+col('plaqueColor','Panel colour')+'</div>':'');
   p.querySelectorAll('[data-setting]').forEach(input=>input.oninput=()=>{let key=input.dataset.setting;working[selected][key]=input.type==='number'?+input.value:input.type==='checkbox'?input.checked:input.value;normalize(selected);layers();queue()})
  }
  function select(key){selected=key;picker();inspector();layers()}
  function picker(){q(host,'[data-layer-picker]').innerHTML=keys.map(k=>'<button type="button" data-layer-select="'+k+'" aria-pressed="'+String(k===selected)+'">'+E(layerNames[k])+'</button>').join('');q(host,'[data-layer-picker]').querySelectorAll('button').forEach(b=>b.onclick=()=>select(b.dataset.layerSelect))}
  function layers(){layerHost.replaceChildren();if(!showBoxes)return;for(const key of keys){const a=working[key];if(!a.visible)continue;const box=document.createElement('button');box.type='button';box.className='gfx-layer-box';box.dataset.layer=key;box.setAttribute('aria-label','Move '+layerNames[key]);box.setAttribute('aria-pressed',String(selected===key));box.innerHTML='<span>'+E(layerNames[key])+'</span><span class="gfx-resize" aria-hidden="true"></span>';positionBox(box,key);layerHost.append(box);
   box.onpointerdown=e=>{if(e.button!==0&&e.pointerType==='mouse')return;e.preventDefault();selected=key;picker();inspector();for(const n of layerHost.querySelectorAll('button'))n.setAttribute('aria-pressed',String(n===box));const rect=board.getBoundingClientRect(),scaleX=W/rect.width,scaleY=H/rect.height,start={x:e.clientX,y:e.clientY,a:{...a}},resize=e.target.classList.contains('gfx-resize');box.setPointerCapture(e.pointerId);
    box.onpointermove=ev=>{const dx=(ev.clientX-start.x)*scaleX,dy=(ev.clientY-start.y)*scaleY;if(resize){a.w=number(start.a.w+dx,start.a.w,40,W-a.x);a.h=number(start.a.h+dy,start.a.h,30,H-a.y)}else{a.x=number(start.a.x+dx,start.a.x,0,W-a.w);a.y=number(start.a.y+dy,start.a.y,0,H-a.h)}positionBox(box,key);queue()};
    const done=()=>{box.onpointermove=null;box.onpointerup=null;box.onpointercancel=null;normalize(key);inspector();layers();queue()};box.onpointerup=done;box.onpointercancel=done};
   box.onkeydown=e=>{if(!['ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(e.key))return;e.preventDefault();const step=e.shiftKey?10:1;if(e.key==='ArrowUp')a.y-=step;else if(e.key==='ArrowDown')a.y+=step;else if(e.key==='ArrowLeft')a.x-=step;else a.x+=step;normalize(key);positionBox(box,key);queue()};
  }}
  q(host,'[data-show-boxes]').onchange=e=>{showBoxes=e.target.checked;layers()};
  const joint=q(host,'[data-joint-preview]');if(joint)joint.onchange=e=>{values.joint=e.target.checked;keys=Object.keys(layerNames).filter(k=>working[k]&&(!values.joint?k!=='jointPhoto':!['photo','photo2'].includes(k)));selected=values.joint?'jointPhoto':'photo';picker();inspector();layers();queue()};
  host.querySelectorAll('[data-value]').forEach(i=>i.oninput=()=>{values[i.dataset.value]=i.value;queue()});
  q(host,'[data-import-art]').onchange=async e=>{try{const file=e.target.files[0];if(!file)return;artStatus.textContent='Preparing artwork…';const c=await fromFile(file,1350);let quality=.93,url=c.toDataURL('image/webp',quality);if(!/^data:image\/webp/.test(url))url=c.toDataURL('image/jpeg',quality);while(url.length>850000&&quality>.35){quality-=.07;url=c.toDataURL(url.startsWith('data:image/webp')?'image/webp':'image/jpeg',quality)}if(url.length>850000)throw Error('Artwork is too large after compression. Export a smaller 4:5 image.');working.background=url;working.art='';working.premium=false;artStatus.textContent='Artwork imported. Position your dynamic fields.';queue()}catch(err){artStatus.textContent=err.message}};
  async function saveDesign(copy=false){const title=q(host,'[data-template-name]').value.trim();if(!title){say('Enter a template name.');return}if(!working.art&&!working.background){say('Upload artwork before saving this template.');return}if(!working.name.visible||!working.photo.visible){say('Keep the name and primary photo layers enabled so the template can be personalised.');return}
   const btn=q(host,'[data-gfx=save-design]');btn.disabled=true;try{const id=original&&!copy?original.id:'custom-'+crypto.randomUUID();await onSave({id,kind,title,design:designFor({kind,design:working})});library();const n=document.createElement('p');n.className='notice success';n.setAttribute('role','status');n.textContent='Template saved. It is now available when creating flyers.';host.prepend(n)}catch(e){say(e.message)}finally{btn.disabled=false}}
  q(host,'[data-gfx=save-design]').onclick=()=>saveDesign(false);const copy=q(host,'[data-gfx=copy-design]');if(copy)copy.onclick=()=>saveDesign(true);
  q(host,'[data-gfx=library]').onclick=()=>{if(confirm('Return to the template library? Unsaved changes will be lost.'))library()};
  picker();inspector();layers();live();
 }
 library()
}
async function admin(el){
 el.innerHTML='<p>Loading Graphics Centre…</p>';
 try{const [directory,settings]=await Promise.all([rpc('directory'),rpc('settings')]);if(!el.isConnected)return;
 let all=[...templates,...settings.templates],mode='birthday';
 el.innerHTML='<section class="gfx-banner"><div><h2>Graphics Centre</h2><p>Personalised church designs, profile photos and public programme publicity.</p></div><div class="gfx-actions"><button type="button" class="btn" data-open-studio>Upload / design templates</button><a class="btn outline" href="/graphics/" target="_blank" rel="noopener">Open public graphics page</a></div></section><nav class="gfx-nav">'+[['birthday','Birthdays'],['anniversary','Wedding anniversaries'],['event','Event flyers'],['directory','Photo directory'],['templates','Upload & design templates']].map(([k,v])=>button(v,k)).join('')+'</nav><div data-gfx-pane></div>';
 const host=q(el,'[data-gfx-pane]');
 const switchTo=k=>{mode=k;el.querySelectorAll('.gfx-nav button').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.gfx===k)));paint()};
 el.querySelectorAll('.gfx-nav button').forEach(b=>b.onclick=()=>switchTo(b.dataset.gfx));q(el,'[data-open-studio]').onclick=()=>switchTo('templates');
 const available=k=>all.filter(t=>t.kind===k);
 async function makeCelebration(kind,record){const edit=q(host,'[data-editor]');edit.textContent='Preparing design…';const people=record?.people||[],photos=await Promise.all(people.map(m=>m.has_photo?readPortrait(m.id):null));if(!edit.isConnected||mode!==kind)return;
 let note=people.some(m=>!m.has_photo)?'No saved photo for one or more members. You can upload a picture for this flyer.':'';
 edit.innerHTML=(note?'<p class="gfx-note">'+E(note)+'</p>':'')+'<div data-compose></div>';mountEditor(q(edit,'[data-compose]'),{kind,options:available(kind),values:{name:record?.name||'',date:celebrationDate(record?.date)+(kind==='anniversary'&&/^\d{4}-/.test(record?.date||'')?' · '+anniversaryYears(record.date)+' years together':''),joint:false},initialPhotos:photos,staff:true})}
 function celebrations(kind){const list=(kind==='birthday'?directory.filter(x=>md(x.birthday)).map(m=>({id:m.id,name:m.name,date:m.birthday,people:[m]})).sort((a,b)=>daysUntil(a.date)-daysUntil(b.date)):couples(directory));
 host.innerHTML='<div class="card"><h3>'+E(kind==='birthday'?'Upcoming birthdays':'Upcoming wedding anniversaries')+'</h3><p>Celebrations are ordered by the next occurrence. Confirm the couple and date before export.</p><label class="gfx-field">Search members<input data-search type="search" placeholder="Name"></label><div data-list></div>'+button('Create manually','manual','')+'</div><div data-editor class="card ops-section"></div>';
 const paintList=()=>{const search=q(host,'[data-search]').value.toLowerCase();let rows=list.filter(m=>m.name.toLowerCase().includes(search));const row=m=>'<div class="gfx-list-row"><div><strong>'+E(m.name)+'</strong><small>'+E(celebrationDate(m.date))+' · '+(daysUntil(m.date)===0?'Today':daysUntil(m.date)+' days away')+(m.people.length===1&&kind==='anniversary'?' · spouse not confirmed':'')+'</small></div><button class="btn outline small" data-celebrate="'+E(m.id)+'">Create flyer</button></div>';q(host,'[data-list]').innerHTML=rows.slice(0,7).map(row).join('')+(rows.length>7?'<details><summary>More celebrations ('+(rows.length-7)+')</summary>'+rows.slice(7).map(row).join('')+'</details>':'')+(!rows.length?'<p>No matching celebrations.</p>':'');q(host,'[data-list]').querySelectorAll('[data-celebrate]').forEach(b=>b.onclick=()=>makeCelebration(kind,list.find(r=>r.id===b.dataset.celebrate)))};
 q(host,'[data-search]').oninput=paintList;q(host,'[data-gfx=manual]').onclick=()=>makeCelebration(kind,null);paintList();makeCelebration(kind,null)}
 function photoDirectory(){host.innerHTML='<section class="card"><h3>Member photo directory</h3><p>Private member identity records. Photos are loaded only when requested.</p><label class="gfx-field">Search name or membership number<input data-search type="search"></label><label class="gfx-check"><input data-no-photo type="checkbox"> Without profile pictures only</label><div data-list></div></section>';const draw=()=>{let s=q(host,'[data-search]').value.toLowerCase(),rows=directory.filter(m=>(m.name+' '+(m.code||'')).toLowerCase().includes(s)&&(!q(host,'[data-no-photo]').checked||!m.has_photo));const row=m=>'<div class="gfx-list-row"><div><strong>'+E(m.name)+'</strong><small>'+E(m.code||'No member number')+' · '+(m.has_photo?'Photo saved':'No photo')+'</small></div>'+(m.code?'<button class="btn outline small" data-id-card="'+E(m.id)+'">View ID card</button>':'')+'</div>';q(host,'[data-list]').innerHTML=rows.slice(0,10).map(row).join('')+(rows.length>10?'<details><summary>More members ('+(rows.length-10)+')</summary>'+rows.slice(10).map(row).join('')+'</details>':'');q(host,'[data-list]').querySelectorAll('[data-id-card]').forEach(b=>b.onclick=async()=>{let m=directory.find(x=>x.id===b.dataset.idCard);const c=await memberCard(m.name,m.code,m.id);if(!host.isConnected||mode!=='directory')return;const d=g.OasisOpsUI.modal('Membership card','<div data-id-preview class="gfx-id"></div>'+button('Download PNG','save','')+button('Print-size PDF','pdf'));q(d,'[data-id-preview]').append(c);q(d,'[data-gfx=save]').onclick=()=>save(c,'Oasis-membership-'+m.code);q(d,'[data-gfx=pdf]').onclick=()=>downloadIDPDF(c,m.code)})};q(host,'[data-search]').oninput=draw;q(host,'[data-no-photo]').onchange=draw;draw()}
 function events(){let progs=settings.programmes;host.innerHTML='<section class="card"><h3>Public programme flyers</h3><p>Choose an existing programme. Public access is off until you enable it. Counts are approximate export actions, not unique people.</p><label class="gfx-field">Search programmes<input data-search type="search"></label><div data-programmes></div><div data-campaign></div></section><div class="card ops-section" data-editor></div>';
 const chooseProgramme=p=>{const box=q(host,'[data-campaign]');box.innerHTML='<h3>'+E(p.title)+'</h3>'+choose('Event template',available('event'),'template')+'<label class="gfx-check"><input data-enable type="checkbox" '+(p.enabled?'checked':'')+'> Enable public flyer</label><label class="gfx-check"><input data-required type="checkbox" '+(p.registration_required?'checked':'')+'> Require approved event registration (My Oasis sign-in)</label>'+button('Save programme settings','save','')+'<p>Downloads / shares: '+E(p.generated)+'</p><label class="gfx-field">Direct link<input readonly data-link value="'+E(location.origin+'/graphics/?event='+p.id)+'"></label>'+button('Copy public link','copy')+'<p data-status role="status"></p>';const select=q(box,'[data-select=template]');select.value=p.template_id||available('event')[0].id;const editor=q(host,'[data-editor]');editor.innerHTML='<label class="gfx-field">Find a member (optional)<input type="search" data-member-search placeholder="Search name or membership number"></label><div data-member-results></div><div data-event-compose></div>';let person=null,photo=null,gen=0;const show=()=>mountEditor(q(editor,'[data-event-compose]'),{kind:'event',options:available('event'),selected:select.value,values:{name:person?.name||'',title:p.title,date:eventDate(p)},initialPhotos:[photo],staff:true});q(editor,'[data-member-search]').oninput=e=>{const term=e.target.value.trim().toLowerCase(),result=q(editor,'[data-member-results]');result.innerHTML=term?directory.filter(m=>(m.name+' '+(m.code||'')).toLowerCase().includes(term)).slice(0,8).map(m=>'<button type="button" class="btn outline small" data-member="'+E(m.id)+'">'+E(m.name)+'</button>').join(''):'';result.querySelectorAll('[data-member]').forEach(b=>b.onclick=async()=>{const token=++gen;person=directory.find(m=>m.id===b.dataset.member);photo=person.has_photo?await readPortrait(person.id):null;if(token!==gen||!editor.isConnected)return;result.textContent=person.name+(photo?' selected.':' selected. Upload a custom picture.');show()})};select.onchange=show;show();q(box,'[data-gfx=save]').onclick=async()=>{try{const patch={id:p.id,template_id:select.value,enabled:q(box,'[data-enable]').checked,registration_required:q(box,'[data-required]').checked};await rpc('save_campaign',patch);Object.assign(p,patch);q(box,'[data-status]').textContent='Programme flyer settings saved.'}catch(e){q(box,'[data-status]').textContent=e.message}};q(box,'[data-gfx=copy]').onclick=async()=>{try{await navigator.clipboard.writeText(q(box,'[data-link]').value);q(box,'[data-status]').textContent='Link copied.'}catch{q(box,'[data-link]').select()}}};
 const list=()=>{const s=q(host,'[data-search]').value.toLowerCase(),rows=progs.filter(p=>p.title.toLowerCase().includes(s));const row=p=>'<div class="gfx-list-row"><div><strong>'+E(p.title)+'</strong><small>'+E(eventDate(p))+' · '+(p.enabled?'Public flyer enabled':p.published?'Not enabled':'Unpublished')+'</small></div><button class="btn outline small" data-programme="'+E(p.id)+'">Manage</button></div>';q(host,'[data-programmes]').innerHTML=rows.slice(0,7).map(row).join('')+(rows.length>7?'<details><summary>More programmes ('+(rows.length-7)+')</summary>'+rows.slice(7).map(row).join('')+'</details>':'');q(host,'[data-programmes]').querySelectorAll('[data-programme]').forEach(b=>b.onclick=()=>chooseProgramme(progs.find(p=>p.id===b.dataset.programme)))};q(host,'[data-search]').oninput=list;list()}
 function manager(){templateStudio(host,all,available,async t=>{await rpc('save_template',t);const i=all.findIndex(x=>x.id===t.id);if(i>=0)all[i]=t;else all.push(t)})}
 function paint(){if(mode==='birthday'||mode==='anniversary')celebrations(mode);else if(mode==='directory')photoDirectory();else if(mode==='event')events();else manager()}
 switchTo('birthday')
 }catch(e){if(el.isConnected)el.textContent=e.message}
}
// Launch an individual celebration from the admin dashboard without exposing it in browser history.
async function openCelebration(record){
 if(!record||!['birthday','anniversary'].includes(record.kind))return;
 const dlg=g.OasisOpsUI.modal(record.kind==='birthday'?'Birthday graphic':'Wedding anniversary graphic','<div data-celebration-compose><p>Preparing personalised design…</p></div>');
 dlg.classList.add('gfx-celebration-modal');const host=q(dlg,'[data-celebration-compose]');
 try{
  const people=record.people||[],[settings,photos]=await Promise.all([rpc('settings'),Promise.all(people.map(m=>m.has_photo?readPortrait(m.id):null))]);if(!dlg.isConnected)return;
  const years=record.kind==='anniversary'&&/^\d{4}-/.test(record.source_date||'')?Number(record.due.slice(0,4))-Number(record.source_date.slice(0,4)):0;
  const date=new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'long',timeZone:'UTC'}).format(new Date(record.due+'T12:00:00Z'));
  host.innerHTML=(photos.some(p=>!p)?'<p class="gfx-note">A saved profile picture is unavailable for one or more members. Upload a photo for this design if needed.</p>':'')+'<div data-compose></div>';
  mountEditor(q(host,'[data-compose]'),{kind:record.kind,options:[...templates,...settings.templates].filter(t=>t.kind===record.kind),values:{name:people.map(p=>p.name).join(' & '),date:date+(years>0?' · '+years+' '+(years===1?'year':'years')+' together':''),joint:false},initialPhotos:photos,staff:true});
 }catch(e){if(host.isConnected)host.textContent=e.message||'Unable to prepare the design.'}
}
g.OasisGraphics={admin,profile,publicGallery,ownCard,memberCard,printPDF,downloadIDPDF,templates,render,idCard,couples,daysUntil,designFor,fromFile,readPortrait,templateStudio,openCelebration};
})(window);
