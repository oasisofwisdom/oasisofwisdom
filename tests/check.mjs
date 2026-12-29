// Structural and render smoke checks. Node only; no browser or database required.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const dir=path.resolve(path.dirname(new URL(import.meta.url).pathname),'..');
const scripts=['config','data','qr','api','bible-data','bible','birthday','site'];
const es=new Map();
function fake(selector){
 if(!es.has(selector))es.set(selector,{innerHTML:'',textContent:'',elements:{code:{disabled:false,innerHTML:'',value:''}},value:selector==='#evmonth'?'0':selector==='#evtype'?'annual':'',hidden:false,disabled:false,dataset:{},classList:{toggle:()=>false,contains:()=>false},addEventListener(){},setAttribute(){},append(){},replaceChildren(){},scrollIntoView(){},remove(){},querySelectorAll:()=>[],querySelector:()=>fake('nested'),showModal(){},close(){}});
 return es.get(selector);
}
const pages=['home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','bible-plan','bible','connect','visitor','member','form','giving','bbc','privacy','search','404','thanks'];
for(const page of pages){
 es.clear();
 const logs=[];
 const doc={body:{dataset:{page,root:''},classList:{toggle(){},contains(){return false}}},documentElement:{dataset:{}},querySelector:fake,querySelectorAll:()=>[],getElementById:fake,addEventListener(){},createElement:()=>fake('created')};
 const loc={href:'https://www.oowbc.com.ng/index.html'+(page==='form'?'?f=youth-update':''),origin:'https://www.oowbc.com.ng',search:page==='form'?'?f=youth-update':'',hash:'',protocol:'https:'};
 const c=vm.createContext({document:doc,location:loc,URL,URLSearchParams,Intl,Date,console,JSON,Math,AbortSignal,navigator:{},localStorage:{getItem:()=>null,setItem(){}},sessionStorage:{getItem:()=>null,setItem(){},removeItem(){}},setTimeout:()=>0,setInterval:()=>0,clearInterval(){},addEventListener(){},fetch:async()=>{throw Error('Unexpected network request')}});
 c.window=c;
 for(const s of scripts){vm.runInContext(fs.readFileSync(path.join(dir,'assets',s+'.js'),'utf8'),c,{filename:s+'.js'});if(s==='config'){c.OASIS_CONFIG.supabaseUrl='';c.OASIS_CONFIG.supabaseAnonKey='';}}
 await new Promise(r=>setImmediate(r));
 const html=fake('#main').innerHTML;assert(html.includes('<h1>'),page+' missing heading');assert(!html.includes('undefined'),page+' unexpected undefined');
 if(page==='home')assert(html.includes('id="next-programme"')&&html.includes('id="service-countdown"')&&html.includes('View full calendar')&&!html.includes('Time to be confirmed'), 'Home countdown missing or displaying unconfirmed times');
 if(page==='home'){for(const [img,href] of [['go-1.webp','watch-live/'],['church-21.webp','media/#radio'],['church-35.webp','media/#podcasts']]){assert(html.includes('href="'+href+'"><img class="media-card-photo" src="assets/gallery/'+img+'"'), 'Home media card missing photo or link');assert(fs.statSync(path.join(dir,'assets/gallery',img)).size>1000)}}
 if(page==='home')assert(html.includes('id="giving"')&&html.includes('Giving page')&&html.includes('verified giving details'), 'Home giving section missing');
 if(page==='media'||page==='live')assert(!html.includes('sermon-count')&&html.includes('id="sermon-more"')&&html.includes('id="refresh-episodes"'),page+' sermon library controls');
 if(page==='bbc')assert(html.includes('BBC 8.0')&&html.includes('Examination rules & fair-play controls')&&html.includes('Start / resume examination')&&!html.includes('BBC 5.0'),'BBC 8.0 registration and candidate controls');
 if(page==='visitor'||page==='member'||page==='form')assert(html.includes('Preview only')&&html.includes('disabled'),page+' lacks form safety');
 console.log('Rendered',page,html.length,'chars');
 // Flag for static prerender of public pages: use source HTML except private forms and admin.
 if(process.argv.includes('--prerender')&&!['visitor','member','form','404','thanks'].includes(page)){
  const map={home:['index.html'],calendar:['calendar.html','programs.html'],prophecy:['prophecy.html','prayer.html'],news:['news.html','updates.html'],about:['about.html'],ministries:['ministries.html'],media:['media.html'],live:['watch-live.html'],gallery:['gallery.html'],resources:['resources.html'],'bible-plan':['bible-plan.html'],bible:['bible.html'],connect:['connect.html'],giving:['giving.html'],bbc:['bbc.html','bbc-quiz.html'],privacy:['privacy.html'],search:['search.html']};
  for(const f of map[page]||[]){
   const fp=path.join(dir,f);let t=fs.readFileSync(fp,'utf8');t=t.replace(/<main id="main">[\s\S]*?<\/main>/,'<main id="main">'+html+'<noscript><p class="wrap notice">Enable JavaScript for interactive features, forms and live updates.</p></noscript></main>');t=t.replace(/<div id="site-header">[\s\S]*?<\/div>(?=<main id="main">)/,'<div id="site-header">'+fake('#site-header').innerHTML+'</div>');t=t.replace(/<div id="site-footer">[\s\S]*?<\/div>(?=<script src=)/,'<div id="site-footer">'+fake('#site-footer').innerHTML+'</div>');fs.writeFileSync(fp,t);
  }
 }
}
const seed=JSON.parse(fs.readFileSync(path.join(dir,'db/seed.json'),'utf8'));
assert.equal(seed.content.filter(x=>x.kind==='monthly'&&x.year===2027).length,12);
assert.equal(seed.content.filter(x=>x.kind==='monthly').length,13);
assert(seed.content.filter(x=>['monthly','prophecy'].includes(x.kind)).every(x=>x.scripture_text&&x.scripture_text.includes(' — ')));
assert.equal(seed.content.find(x=>x.slug==='bbc-weekend-one').end,'2027-05-02');
assert(seed.forms.find(x=>x.slug==='youth-update').fields.some(x=>x.key==='expected_graduation'));
assert(seed.forms.find(x=>x.slug==='youth-update').fields.some(x=>x.key==='relocation_date'));
assert.equal(new Set(seed.content.map(x=>x.kind+'|'+x.slug)).size,seed.content.length);
assert.equal(new Set(seed.forms.map(x=>x.slug)).size,seed.forms.length);
for(const f of seed.forms){assert.equal(new Set(f.fields.map(x=>x.key)).size,f.fields.length)}
for(const p of ['qr-first-timer','qr-member-update','qr-youth-update'])assert(fs.statSync(path.join(dir,'assets',p+'.png')).size>100);
const schema=fs.readFileSync(path.join(dir,'db/schema.sql'),'utf8');for(const t of ['submissions','members','exam_questions','exam_attempts','admin_roles'])assert(schema.includes('alter table public.'+t+' enable row level security'));
console.log('Data and security structure checked:',seed.content.length,'content entries;',seed.forms.length,'form templates.');
