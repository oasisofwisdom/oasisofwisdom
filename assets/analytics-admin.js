(function(g){
'use strict';
const E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt=v=>v==null?'—':Number(v).toLocaleString('en-NG');
const pretty=s=>({home:'Homepage',programs:'Programmes',prayer:'Prayer',updates:'Updates',article:'Articles',live:'Watch live',media:'Media centre',radio:'Sermon radio',direct:'Direct / unknown',internal:'Within Oasis',google:'Google',facebook:'Facebook',instagram:'Instagram',whatsapp:'WhatsApp',youtube:'YouTube',other_search:'Other search',other_referral:'Other referrals',video_open:'Video opened',live_open:'Live player opened',podcast_play:'Podcast played',video_play:'Video played',live_play:'Live stream played'}[s]||String(s||'').replace(/_/g,' ').replace(/^./,x=>x.toUpperCase()));
const lagos=()=>{const parts=new Intl.DateTimeFormat('en-GB',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());return ['year','month','day'].map(t=>parts.find(p=>p.type===t).value).join('-')};
const iso=d=>d.toISOString().slice(0,10);
const days=(s,n)=>{const d=new Date(s+'T12:00:00Z');d.setUTCDate(d.getUTCDate()+n);return iso(d)};
const dateLabel=s=>new Date(s+'T12:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
const stat=(label,n,note='')=>'<div class="card analytics-stat"><span>'+E(label)+'</span><strong>'+fmt(n)+'</strong>'+(note?'<small>'+E(note)+'</small>':'')+'</div>';
const group=(title,body,note='')=>'<section class="card analytics-panel"><h3>'+E(title)+'</h3>'+(note?'<p class="ops-note">'+E(note)+'</p>':'')+body+'</section>';
const empty=(s='No recorded activity in this period.')=>'<p class="analytics-empty">'+E(s)+'</p>';
function bars(rows,label=pretty){
 if(!rows?.length)return empty();
 const max=Math.max(1,...rows.map(r=>Number(r.total)));
 return '<div class="analytics-bars">'+rows.map(r=>'<div class="analytics-bar"><span>'+E(label(r.label))+'</span><strong>'+fmt(r.total)+'</strong><div class="analytics-track" aria-hidden="true"><i style="width:'+Math.max(0,Math.min(100,Number(r.total)/max*100))+'%"></i></div></div>').join('')+'</div>';
}
function timeseries(rows,from,to,key,label,fill=false){
 if(!rows?.length)return empty(key==='total'?'No membership snapshots saved in this period.':'No public visits recorded in this period.');
 const map=new Map(rows.map(r=>[r.day,r])), data=[];
 if(fill){for(let d=from;d<=to;d=days(d,1))data.push({day:d,[key]:map.get(d)?.[key]||0})}else data.push(...rows);
 const max=Math.max(1,...data.map(r=>Number(r[key]))),w=640,h=180,left=40,right=10,top=12,bottom=24,base=h-bottom,span=base-top;
 const x=i=>left+(w-left-right)*(data.length===1?.5:i/(data.length-1)),y=v=>base-span*Number(v)/max;
 const points=data.map((r,i)=>x(i).toFixed(2)+','+y(r[key]).toFixed(2)).join(' ');
 const labels=[0,Math.round(max/2),max].filter((v,i,a)=>a.indexOf(v)===i);
 const grid=labels.map(v=>'<line x1="'+left+'" y1="'+y(v)+'" x2="'+(w-right)+'" y2="'+y(v)+'" stroke="currentColor" opacity=".15"/><text x="'+(left-6)+'" y="'+(y(v)+4)+'" text-anchor="end">'+fmt(v)+'</text>').join('');
 return '<div class="analytics-chart"><svg role="img" aria-label="'+E(label)+'" viewBox="0 0 '+w+' '+h+'">'+grid+'<polyline points="'+points+'" fill="none" stroke="#28956c" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/>'+(data.length===1?'<circle cx="'+x(0)+'" cy="'+y(data[0][key])+'" r="4" fill="#28956c"/>':'')+'<text x="'+left+'" y="'+(h-4)+'">'+E(data[0].day)+'</text><text x="'+(w-right)+'" y="'+(h-4)+'" text-anchor="end">'+E(data.at(-1).day)+'</text></svg></div><details class="analytics-detail"><summary>View data table</summary>'+table(['Date',label],data.map(r=>[dateLabel(r.day),fmt(r[key])]))+'</details>';
}
function table(headers,rows){return rows.length?'<div class="table-scroll"><table><thead><tr>'+headers.map(x=>'<th>'+E(x)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(r=>'<tr>'+r.map(x=>'<td>'+E(x)+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>':empty()}
function recordingRows(media){
 if(Array.isArray(media.recordings))return media.recordings;
 const grouped=new Map();
 for(const r of media.top||[]){const item=r.item;if(!grouped.has(item))grouped.set(item,{item,podcast_plays:0,video_plays:0,live_plays:0,video_opens:0,live_opens:0});
 const row=grouped.get(item),key={podcast_play:'podcast_plays',video_play:'video_plays',live_play:'live_plays',video_open:'video_opens',live_open:'live_opens'}[r.kind];if(key)row[key]+=Number(r.total)||0}
 return [...grouped.values()];
}
const recordingTitle=(r,titles)=>titles.get(r.item)||('Recording '+r.item);
function recordingList(rows,titles,video=false){
 if(!rows.length)return empty(video?'No video activity recorded in this period.':'No podcast plays recorded in this period.');
 const score=r=>video?Number(r.video_plays||0)+Number(r.live_plays||0):Number(r.podcast_plays||0);
 const opens=r=>Number(r.video_opens||0)+Number(r.live_opens||0);
 const ranked=rows.slice().sort((a,b)=>score(b)-score(a)||opens(b)-opens(a)||recordingTitle(a,titles).localeCompare(recordingTitle(b,titles)));
 const render=list=>'<ul class="analytics-recordings">'+list.map(r=>'<li><div><strong>'+E(recordingTitle(r,titles))+'</strong>'+(video?'<small>'+ (r.live_opens||r.live_plays?'Live / video · ':'')+fmt(opens(r))+' player open'+(opens(r)===1?'':'s')+'</small>':'')+'</div><div class="analytics-recording-count"><strong>'+fmt(score(r))+'</strong><small>'+ (score(r)===1?'play':'plays')+'</small></div></li>').join('')+'</ul>';
 return render(ranked.slice(0,5))+(ranked.length>5?'<details class="analytics-detail analytics-recording-more"><summary>Show all '+fmt(ranked.length)+' recordings</summary>'+render(ranked.slice(5))+'</details>':'');
}
function csvCell(v){let s=String(v??'');if(/^\s*[=+\-@\t\r]/.test(s))s="'"+s;return '"'+s.replace(/"/g,'""')+'"'}
function exportReport(data,titles){
 const rows=[['Section','Metric','Date or category','Value','Other value'],['Report','Selected range',data.from+' to '+data.to,'','']];
 for(const [section,values] of Object.entries(data))if(values&&typeof values==='object'&&!Array.isArray(values)){
  for(const [metric,v] of Object.entries(values)){
   if(section==='media'&&metric==='recordings'){for(const r of v){for(const [label,key] of [['Podcast starts','podcast_plays'],['Video starts','video_plays'],['Live starts','live_plays'],['Video opens','video_opens'],['Live opens','live_opens']])if(Number(r[key]))rows.push(['Media',label,recordingTitle(r,titles),r[key],''])}continue;}
   if(Array.isArray(v))for(const r of v)rows.push([section,metric,[r.day,r.label||titles.get(r.item)||r.item,r.kind].filter(Boolean).join(' · '),r.total??r.views??r.registered??'',r.browsers??r.attended??'']);
   else rows.push([section,metric,'',v,'']);
  }
 }
 const url=URL.createObjectURL(new Blob(['\uFEFF'+rows.map(r=>r.map(csvCell).join(',')).join('\r\n')],{type:'text/csv;charset=utf-8'})); const a=document.createElement('a');a.href=url;a.download='Oasis-Analytics-'+data.from+'-to-'+data.to+'.csv';a.click();setTimeout(()=>URL.revokeObjectURL(url),1500);
}
function renderReport(d,titles){
 const w=d.website,m=d.membership,c=d.church,media=d.media,n=d.communication;
 const comparison=w.previous_views!=null&&w.previous_views>0&&w.first_recorded&&w.first_recorded<=days(d.from,-(Math.round((Date.parse(d.to)-Date.parse(d.from))/86400000)+1))?((w.views-w.previous_views)/w.previous_views*100):null;
 const prior=comparison===null?'Previous comparable period not available':(comparison>=0?'+':'')+comparison.toFixed(1)+'% vs prior equal-length period';
 return '<div class="analytics-report"><p class="analytics-period">Reporting period: '+E(dateLabel(d.from))+' – '+E(dateLabel(d.to))+' (WAT)</p><h2>Website engagement</h2><div class="analytics-kpis">'+stat('Page views',w.views,prior)+stat('Anonymous page views',w.anonymous_views,'No visitor identifier collected')+stat('Pages visited',w.pages.length,'Distinct public page categories')+stat('Podcast starts',media.podcast_plays)+stat('Video / live starts',Number(media.video_plays||0)+Number(media.live_plays||0))+'</div>'+
 '<p class="ops-note">'+(w.first_recorded?'First recorded activity: '+E(dateLabel(w.first_recorded))+'. ': 'Website traffic tracking is new; no historical visits have been reconstructed. ')+'Public-page and sermon activity counts are automatic, without opt-in or visitor identifiers. Repeat page visits are counted separately. The report includes earlier recorded totals, not unique people, and does not collect location. Explicit browser privacy choices are respected.'+(w.capped_days?' Daily storage limit reached on '+fmt(w.capped_days)+' day(s); counts may be incomplete.':'')+'</p>'+
 group('Daily website visits',timeseries(w.daily,d.from,d.to,'views','Page views',true))+
 '<div class="analytics-columns">'+group('Most visited pages',bars(w.pages))+group('Device types',bars(w.devices))+group('Traffic sources',bars(w.sources),'Direct / unknown includes referrers that browsers and messaging apps withhold.')+'</div>'+
 '<h2>Membership & My Oasis</h2><p class="ops-note">Current totals and demographics are snapshots today, not historical headcounts for the selected period.</p><div class="analytics-kpis">'+stat('Member records',m.members)+stat('Portal accounts',m.accounts)+stat('Email-verified accounts',m.verified_accounts)+stat('Approved linked accounts',m.linked)+stat('New portal accounts',m.new_accounts,'Selected period')+stat('Missing contact information',m.missing_contact)+stat('Gender not recorded',m.missing_gender)+'</div>'+
 group('Membership growth',timeseries(m.growth,d.from,d.to,'total','Recorded members'),'Actual saved snapshots only; gaps are not invented.')+
 '<div class="analytics-columns">'+group('Gender',bars(m.gender,x=>x))+group('Recorded age groups',bars(m.groups,x=>x),'Age categories only; exact ages are not inferred.')+group('My Oasis account status',bars(m.account_states))+group('Confirmed departments',bars(m.departments,x=>x),'Active department records; one member may belong to more than one department.')+'</div>'+
 '<h2>Church activity</h2><div class="analytics-kpis">'+stat('First-time visitor submissions',c.visitors)+stat('Membership form submissions',c.membership_forms)+stat('Completed service records',c.services.length)+stat('Event registrations',c.events.reduce((a,r)=>a+r.registered,0))+'</div>'+
 '<div class="analytics-columns">'+group('Visitor follow-up',bars(c.followup))+group('Service attendance',table(['Date','Service','Recorded check-ins'],c.services.map(r=>[dateLabel(r.day),r.label,fmt(r.total)])),'Completed, non-test service records only.')+'</div>'+
 group('Programme registrations & attendance',table(['Date','Programme','Registered','Check-ins','Attendance status'],c.events.map(r=>[dateLabel(r.day),r.label,fmt(r.registered),fmt(r.attended),r.complete?'Complete':'Not finalised'])),'Published, non-test events starting in the selected period.')+
 '<h2>Media engagement</h2><div class="analytics-kpis">'+stat('Podcast starts',media.podcast_plays)+stat('Video starts',media.video_plays||0)+stat('Live starts',media.live_plays||0)+stat('Video / live player opens',media.video_opens+media.live_opens)+'</div>'+
 '<div class="analytics-columns">'+group('Most played podcast episodes',recordingList(recordingRows(media).filter(r=>Number(r.podcast_plays)>0),titles))+
 group('Sermon video & live recordings',recordingList(recordingRows(media).filter(r=>Number(r.video_plays||0)+Number(r.live_plays||0)+Number(r.video_opens||0)+Number(r.live_opens||0)>0),titles,true))+'</div>'+
 '<p class="ops-note">Playback starts are counted once per selected recording or player session, not once per person. Video starts are verified by the embedded YouTube player. Previously recorded video opens remain opens, not reconstructed plays. External YouTube and podcast-platform activity is excluded.'+(media.recording_count>500?' Showing the 500 recordings with the most activity.':'')+'</p>'+

 '<h2>Communication</h2><div class="analytics-kpis">'+stat('Push subscribers',n.subscribers,'Current unique accounts')+stat('Enabled devices',n.devices,'Current')+stat('Inbox notices',n.inbox_notices)+stat('Read notices',n.read_notices)+stat('Emails sent',n.emails_sent)+'</div><div class="analytics-columns">'+group('Email status',bars(n.email_states))+group('Push queue status',bars(n.push_states),'Sent means accepted for sending, not necessarily read or received.')+'</div></div>';
}
function mount(el,{role,demo=false}={}){
 if(!el||role!=='owner'||demo){if(el)el.textContent='Analytics requires an authenticated full access administrator.';return}
 let today=lagos();const titles=new Map();let generation=0,report=null,busy=false,dirty=false,lastUpdated='',previousPeriod='';
 el.innerHTML='<div class="card analytics-toolbar"><p>View website activity and private church statistics, without exporting personal records.</p><div class="analytics-controls"><label>Period<select data-analytics-period><option value="7">Last 7 days</option><option value="30" selected>Last 30 days</option><option value="90">Last 90 days</option><option value="365">Last 365 days</option><option value="month">This month</option><option value="custom">Custom range</option></select></label><label>From<input type="date" data-analytics-from required></label><label>To<input type="date" data-analytics-to required></label><button class="btn" type="button" data-analytics-refresh>Refresh / apply filter</button><button class="btn outline" type="button" data-analytics-csv disabled>Export CSV (Excel)</button><button class="btn outline" type="button" data-analytics-print disabled>Print / Save PDF</button></div><p data-analytics-status role="status" aria-live="polite"></p><p class="ops-note" data-analytics-browser-notice hidden></p></div><div data-analytics-report></div>';
 const q=s=>el.querySelector(s),from=q('[data-analytics-from]'),to=q('[data-analytics-to]'),period=q('[data-analytics-period]'),status=q('[data-analytics-status]'),out=q('[data-analytics-report]'),csv=q('[data-analytics-csv]'),print=q('[data-analytics-print]');
 // Report is independent of this browser preference. Surface it only if it explains a missed self-test.
 const browserNotice=q('[data-analytics-browser-notice]');
 try{if(typeof navigator!=='undefined'&&(navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true)){browserNotice.hidden=false;browserNotice.textContent='This browser sends a privacy signal, so your own test visits are not counted. Other visitors are unaffected.'}
 else if(typeof localStorage!=='undefined'&&localStorage.getItem('oasis-basic-analytics')==='no'){browserNotice.hidden=false;browserNotice.innerHTML='Anonymous measurement was previously disabled on this browser. This does not affect other visitors. <button type="button" class="btn outline small" data-analytics-restore>Restore measurement on this browser</button>';const restore=q('[data-analytics-restore]');restore.onclick=()=>{try{if(navigator.doNotTrack==='1'||navigator.globalPrivacyControl===true){browserNotice.textContent='Your browser sends a privacy signal. Other visitors are unaffected.';return}localStorage.removeItem('oasis-basic-analytics');browserNotice.textContent='Anonymous measurement has been restored on this browser. Future eligible public-page and media visits will count.'}catch{browserNotice.textContent='Unable to restore measurement in this browser. Existing website counts are unaffected.'}}}}catch{}
 from.min=to.min=days(today,-399);from.max=to.max=today;
 function preset(){today=lagos();from.min=to.min=days(today,-399);from.max=to.max=today;if(period.value==='custom')return;to.value=today;from.value=period.value==='month'?today.slice(0,7)+'-01':days(today,1-Number(period.value))}
 // Resolve IDs using the saved archive, the current official podcast RSS and the
 // latest published video metadata. Only public title data is requested.
 let catalogueFlight=null,catalogueAt=0;
 function refreshTitles(){
  if(catalogueFlight)return catalogueFlight;if(Date.now()-catalogueAt<60000)return Promise.resolve(false);catalogueAt=Date.now();
  const changed={value:false},put=(id,title)=>{if(id&&title&&titles.get(id)!==title){titles.set(id,title);changed.value=true}};
  const options={cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer',signal:typeof AbortSignal!=='undefined'&&typeof AbortSignal.timeout==='function'?AbortSignal.timeout(12000):undefined};
  const archive=fetch('/assets/sermon-catalog.json',options).then(r=>{if(!r.ok)throw Error('Catalogue unavailable');return r.json()}).then(data=>{for(const a of data.podcast||[])if(!titles.has(a.id))put(a.id,a.title);for(const v of data.video||[])if(!titles.has(v.videoId))put(v.videoId,v.title)});
  const rss=fetch('https://anchor.fm/s/b3f408cc/podcast/rss?oasis_refresh='+Math.floor(Date.now()/60000),options).then(r=>{if(!r.ok)throw Error('RSS unavailable');return r.text()}).then(xml=>{const doc=new DOMParser().parseFromString(xml,'application/xml');for(const item of doc.querySelectorAll('channel > item')){const id=item.querySelector('guid')?.textContent?.trim(),title=item.querySelector('title')?.textContent?.trim();if(/^[a-f0-9-]{36}$/i.test(id||''))put(id,title)}});
  const latest=Promise.resolve().then(()=>g.OasisAPI.rest?.('oasis_media_status','select=live,videos&id=eq.true')).then(rows=>{const r=rows?.[0];if(r){for(const v of r.videos||[])put(v.videoId,v.title);put(r.live?.videoId,r.live?.title)}});
  catalogueFlight=Promise.allSettled([archive,rss,latest]).then(()=>changed.value).finally(()=>{catalogueFlight=null});return catalogueFlight;
 }
 function repaintReport(){if(!report||!el.isConnected)return;const open=[...out.querySelectorAll('details')].map(d=>d.open);out.innerHTML=renderReport(report,titles);out.querySelectorAll('details').forEach((d,i)=>d.open=!!open[i])}

 async function load(automatic=false){
  if(automatic&&(busy||dirty||!el.isConnected||document.visibilityState==='hidden'))return;
  if(automatic&&period.value!=='custom')preset();
  const token=++generation,range=from.value+' / '+to.value;busy=true;dirty=false;
  if(!from.value||!to.value||from.value>to.value||from.value<from.min||to.value>today||Date.parse(to.value)-Date.parse(from.value)>365*86400000){busy=false;dirty=true;status.textContent='Choose a valid range of up to 366 days within the last 400 days.';return}
  if(range!==previousPeriod){report=null;csv.disabled=print.disabled=true;out.innerHTML='';}
  if(!automatic)status.textContent='Loading analytics…';
  try{const result=await g.OasisAPI.rpc('oasis_analytics_report',{p_from:from.value,p_to:to.value},true);if(token!==generation||!el.isConnected)return;if(!result?.website||!result?.membership||!result?.church||!result?.media||!result?.communication)throw Error('Incomplete analytics response');
   const changed=JSON.stringify(report)!==JSON.stringify(result);report=result;previousPeriod=range;if(changed)repaintReport()
   lastUpdated=new Date().toLocaleTimeString('en-NG',{timeZone:'Africa/Lagos',hour:'2-digit',minute:'2-digit',second:'2-digit'});status.textContent='Last checked '+lastUpdated+' WAT · Automatically refreshes every 15 seconds while open.';csv.disabled=print.disabled=false;
   refreshTitles().then(updated=>{if(updated&&el.isConnected&&report)repaintReport()})
  }catch(e){if(token===generation&&el.isConnected)status.textContent=report?'Refresh failed; showing the last successful report ('+lastUpdated+' WAT). Retrying automatically.':'Unable to load analytics. Check your full access and internet connection. Retrying automatically.'}
  finally{if(token===generation)busy=false}
 }
 period.onchange=()=>{preset();if(period.value==='custom'){dirty=true;generation++;busy=false;status.textContent='Apply the selected dates to view the report.';return}load()};from.onchange=to.onchange=()=>{period.value='custom';generation++;busy=false;dirty=true;report=null;csv.disabled=print.disabled=true;out.innerHTML='';status.textContent='Apply the selected dates to view the report.'};q('[data-analytics-refresh]').onclick=()=>load();
 const timer=setInterval(()=>{if(!el.isConnected){clearInterval(timer);return}load(true)},15000);

 csv.onclick=()=>{if(report)exportReport(report,titles)};print.onclick=()=>{if(report){document.body.classList.add('analytics-print');try{g.print()}finally{document.body.classList.remove('analytics-print')}}};preset();load();
}
g.OasisAnalyticsAdmin={mount,renderReport};
})(window);
