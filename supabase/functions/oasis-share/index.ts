const SITE='https://www.oowbc.com.ng', BASE=Deno.env.get('SUPABASE_URL')!, KEY=Deno.env.get('SUPABASE_ANON_KEY')!;
const photos:Record<string,string>={home:'/assets/logo.png',news:'/assets/gallery/church-39.webp',event:'/assets/gallery/church-19.webp',video:'/assets/gallery/go-1.webp',audio:'/assets/gallery/church-35.webp',devotional:'/assets/gallery/church-13-640.webp',pdf:'/assets/gallery/church-21.webp',bible:'/assets/gallery/church-13-640.webp',prophecy:'/assets/gallery/go-1.webp',discipleship:'/assets/gallery/church-39.webp','reading-plan-detail':'/assets/gallery/church-13-640.webp','spiritual-programme':'/assets/gallery/church-19.webp',media:'/assets/gallery/go-1.webp',resources:'/assets/gallery/church-13-640.webp',about:'/assets/gallery/church-39.webp',giving:'/assets/gallery/church-21.webp',app:'/assets/logo.png'};
const esc=(x:unknown)=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!));
const compact=(x:unknown,n=180)=>String(x??'').replace(/\s+/g,' ').trim().slice(0,n);
function img(v:unknown,fallback:string){try{const u=new URL(String(v||fallback),SITE);return u.protocol==='https:'&&u.username===''&&u.password===''?u.href:SITE+fallback}catch{return SITE+fallback}}
async function rest(path:string,body?:unknown){const r=await fetch(BASE+'/rest/v1/'+path,{method:body?'POST':'GET',headers:{apikey:KEY,Authorization:'Bearer '+KEY,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{})});if(!r.ok)throw Error('Public content unavailable');return await r.json()}
const slugOk=(s:string)=>/^[a-z0-9][a-z0-9-]{0,99}$/.test(s);
const headers={'Content-Type':'text/html; charset=utf-8','Cache-Control':'public,max-age=60','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'none'; img-src https:; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'"};
Deno.serve(async(req:Request)=>{
 if(!['GET','HEAD'].includes(req.method))return new Response('Method not allowed',{status:405,headers:{Allow:'GET, HEAD'}});
 const u=new URL(req.url),p=u.searchParams,kind=p.get('kind')||'home',slug=p.get('slug')||'',id=p.get('id')||'',day=p.get('day')||'';
 let title='Oasis of Wisdom Bible Church',description='Connect with Oasis of Wisdom Bible Church, Ilorin.',image=photos[kind]||photos.home,destination=SITE+'/',status=200;
 try{
  const collections:Record<string,string>={'discipleship':'discipleship','reading-plan-detail':'reading-plans','spiritual-programme':'spiritual-programmes'};
  if(['news','event','discipleship','reading-plan-detail','spiritual-programme'].includes(kind)){
   if(!slugOk(slug))return new Response('Invalid link',{status:400});
   const filters=new URLSearchParams({select:'title,description,payload',kind:'eq.'+kind,slug:'eq.'+slug,published:'eq.true',limit:'1'}),rows=await rest('content?'+filters),x=rows?.[0];
   if(!x)status=404;else{title=x.title;description=x.description||description;image=x.payload?.image||image;destination=kind==='news'?SITE+'/news/?article='+encodeURIComponent(slug):kind==='event'?SITE+'/calendar/?event='+encodeURIComponent(slug):SITE+'/resources/?collection='+collections[kind]+'&item='+encodeURIComponent(slug)}
  }else if(kind==='audio'||kind==='video'){
   if(!id||id.length>240||kind==='video'&&!/^[\w-]{11}$/.test(id))return new Response('Invalid media link',{status:400});
   const r=await rest('oasis_media_status?select=videos,podcast_episodes,podcast_artwork,podcast_video_ids&id=eq.true&limit=1'),m=r?.[0]||{};
   const x=(kind==='audio'?m.podcast_episodes||[]:m.videos||[]).find((x:any)=>String(kind==='audio'?x.id:x.videoId)===id);
   if(!x||kind==='video'&&(m.podcast_video_ids||[]).includes(id))status=404;else{
    const o=await rest('content?'+new URLSearchParams({select:'payload',kind:'eq.media-override',published:'eq.true','payload->>source_type':'eq.'+kind,'payload->>source_id':'eq.'+id,limit:'1'})).catch(()=>[]);
    const rule=o?.[0]?.payload;if(rule?.hidden===true)status=404;else{title=rule?.display_title||x.title||title;description=kind==='audio'?'Listen to this message from Oasis.':'Watch this message from Oasis.';image=rule?.image||(kind==='audio'?x.artwork||m.podcast_artwork:'https://i.ytimg.com/vi/'+id+'/hqdefault.jpg')||image;destination=SITE+'/app/open/?'+new URLSearchParams({kind,id})}}
  }else if(kind==='devotional'){
   if(!/^\d{4}-\d{2}-\d{2}$/.test(day))return new Response('Invalid date',{status:400});
   const d=await rest('rpc/oasis_devotional_catalog',{p_day:day,p_before:null,p_query:''}),x=d?.selected||(d?.current?.publish_day===day?d.current:null);
   if(!x||x.publish_day!==day)status=404;else{title=x.title;description=x.scripture_ref||'Daily devotional from Oasis.';image=x.image||image;destination=SITE+'/app/open/?'+new URLSearchParams({kind,day})}
  }else if(kind==='pdf'){
   if(!id||id.length>100)return new Response('Invalid publication',{status:400});const list=await rest('rpc/oasis_library_catalog',{}),x=Array.isArray(list)?list.find((x:any)=>String(x.id)===id):null;
   if(!x)status=404;else{title=x.title;description=x.author||'Oasis Digital Library';image=x.cover_url||image;destination=SITE+'/app/open/?'+new URLSearchParams({kind,id})}
  }else if(kind==='bible'){
   const book=p.get('book')||'',chapter=p.get('chapter')||'',verse=p.get('verse')||'',version=p.get('version')||'kjv';
   if(!/^[A-Z0-9]{3}$/.test(book)||!/^\d{1,3}$/.test(chapter)||!/^\d{0,3}$/.test(verse)||!/^[a-z0-9-]{1,12}$/.test(version))return new Response('Invalid Scripture link',{status:400});
   title='Read Scripture · '+book+' '+chapter+(verse?':'+verse:'');description='Open Scripture in My Oasis.';destination=SITE+'/app/open/?'+new URLSearchParams({kind,book,chapter,verse,version})
  }else{
   const routes:Record<string,[string,string]>={home:['/','Oasis of Wisdom Bible Church'],news:['/news/','Oasis News'],media:['/media/','Watch and listen'],resources:['/resources/','Spiritual resources'],about:['/about/','About Oasis'],giving:['/giving/','Giving'],prophecy:['/prophecy/','In Prophecy'],app:['/app/','My Oasis'],calendar:['/calendar/','Church calendar'],prayers:['/resources/library/prayers/','Prayer Room'],library:['/resources/library/','Digital Library'],help:['/help/','Help Centre'],bbc:['/bbc/','Back to the Bible Challenge']};const route=routes[kind];if(!route)return new Response('Unknown public page',{status:404});
   destination=SITE+route[0];title=route[1];const rows=await rest('content?'+new URLSearchParams({select:'title,description,payload',kind:'eq.share-preview',published:'eq.true','payload->>placement':'eq.'+kind,limit:'1'})).catch(()=>[]);if(rows?.[0]){title=rows[0].title||title;description=rows[0].description||description;image=rows[0].payload?.image||image}
  }
 }catch{status=503}
 if(status!==200){title=status===404?'Content unavailable':'Oasis of Wisdom Bible Church';description='Visit Oasis for the latest published resources.';image=photos.home;destination=SITE+'/'}
 const preview=img(image,photos[kind]||photos.home),t=compact(title,160),d=compact(description,200),nonce=JSON.stringify(destination).replace(/</g,'\\u003c');
 const body='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>'+esc(t)+'</title><meta name="description" content="'+esc(d)+'"><meta property="og:type" content="'+(kind==='news'?'article':'website')+'"><meta property="og:site_name" content="Oasis of Wisdom Bible Church"><meta property="og:title" content="'+esc(t)+'"><meta property="og:description" content="'+esc(d)+'"><meta property="og:image" content="'+esc(preview)+'"><meta property="og:image:alt" content="'+esc(t)+'"><meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="'+esc(t)+'"><meta name="twitter:description" content="'+esc(d)+'"><meta name="twitter:image" content="'+esc(preview)+'"><link rel="canonical" href="'+esc(destination)+'"></head><body style="font:18px system-ui;background:#10362a;color:white;padding:32px"><h1>'+esc(t)+'</h1><p>'+esc(d)+'</p><a style="color:#f5dc8f" href="'+esc(destination)+'">Open on Oasis</a><script>location.replace('+nonce+')</script></body></html>';
 return new Response(req.method==='HEAD'?null:body,{status,headers});
});