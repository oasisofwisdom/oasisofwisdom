(function(g){
'use strict';
const E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt=v=>v==null?'—':Number(v).toLocaleString('en-NG');
const pretty=s=>({home:'Homepage',programs:'Programmes',prayer:'Prayer',updates:'Updates',article:'Articles',live:'Watch live',media:'Media centre',radio:'Sermon radio',library:'Digital Library',direct:'Direct / unknown',internal:'Within Oasis',google:'Google',facebook:'Facebook',instagram:'Instagram',whatsapp:'WhatsApp',youtube:'YouTube',other_search:'Other search',other_referral:'Other referrals',video_open:'Video opened',live_open:'Live player opened',podcast_play:'Podcast played',video_play:'Video played',live_play:'Live stream played'}[s]||String(s||'').replace(/_/g,' ').replace(/^./,x=>x.toUpperCase()));
const lagos=()=>{const parts=new Intl.DateTimeFormat('en-GB',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());return ['year','month','day'].map(t=>parts.find(p=>p.type===t).value).join('-')};
const iso=d=>d.toISOString().slice(0,10);
const days=(s,n)=>{const d=new Date(s+'T12:00:00Z');d.setUTCDate(d.getUTCDate()+n);return iso(d)};
const dateLabel=s=>new Date(s+'T12:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
const stat=(label,n,note='')=>'<div class="card analytics-stat"><span>'+E(label)+'</span><strong>'+fmt(n)+'</strong>'+(note?'<small>'+E(note)+'</small>':'')+'</div>';
const statText=(label,value,note='')=>'<div class="card analytics-stat"><span>'+E(label)+'</span><strong>'+E(value)+'</strong>'+(note?'<small>'+E(note)+'</small>':'')+'</div>';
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
const mediaKeys=['podcast_plays','video_plays','live_plays','video_opens','live_opens','downloads','saves','audio_samples','audio_seconds','video_samples','video_seconds'];
const num=(r,k)=>Number(r?.[k])||0;
const mediaPlay=r=>num(r,'podcast_plays')+num(r,'video_plays')+num(r,'live_plays');
const mediaOpens=r=>num(r,'video_opens')+num(r,'live_opens');
const mediaNorm=s=>String(s||'').normalize('NFKD').toLowerCase().replace(/\b(?:reverend|rev)\.?\s+/g,'rev ').replace(/\b(?:brother|bro)\.?\s+/g,'bro ').replace(/[^a-z0-9]+/g,' ').trim();
const audioId=id=>/^[a-f0-9-]{36}$/i.test(String(id||''));
function splitTitle(title,preacher=''){const parts=String(title||'').split(/\s*\|\s*/);return {name:parts[0].trim()||'Untitled sermon',speaker:preacher||parts.slice(1).join(' · ').trim()}}
function durationAverage(seconds,samples){if(!samples)return '—';const s=Math.round(seconds/samples);return s>=3600?Math.floor(s/3600)+'h '+Math.floor(s%3600/60)+'m':s>=60?Math.floor(s/60)+'m '+s%60+'s':s+'s'}
function mediaGroups(media,titles,metadata=new Map()){
 // Pair only an explicit link, curated alias, or an unambiguous exact complete title
 // with compatible dates. Never blend records simply because they share a speaker/topic.
 const info=id=>metadata.get(id)||{title:titles.get(id)||''};
 const all=recordingRows(media),audios=[...new Set([...all.filter(r=>audioId(r.item)).map(r=>r.item),...[...metadata.keys()].filter(audioId)])];
 const groups=new Map();
 function pair(id){if(audioId(id))return id;const v=info(id);const direct=audios.filter(a=>info(a).youtubeId===id);if(direct.length===1)return direct[0];if(direct.length>1)return id;
  const keys=[mediaNorm(v.title),mediaNorm(v.audioTitle)].filter(Boolean);
  const candidates=audios.filter(a=>{const x=info(a);const da=Date.parse(x.date||''),dv=Date.parse(v.date||'');return keys.includes(mediaNorm(x.title))&&(!x.youtubeId||x.youtubeId===id||mediaNorm(v.audioTitle)===mediaNorm(x.title)||Number.isFinite(da)&&Number.isFinite(dv)&&Math.abs(da-dv)<=21*86400000)&&(!Number.isFinite(da)||!Number.isFinite(dv)||Math.abs(da-dv)<=21*86400000)});
  return candidates.length===1?candidates[0]:id;
 }
 for(const r of all){const id=pair(r.item);const m=info(id);if(!groups.has(id)){const title=m.title||recordingTitle(r,titles);const p=splitTitle(title,m.preacher);groups.set(id,{id,title,name:p.name,speaker:p.speaker,date:m.date||'',items:[],hasAudio:audioId(id),hasVideo:false,...Object.fromEntries(mediaKeys.map(k=>[k,0]))})}
  const g=groups.get(id);g.items.push({...r,title:recordingTitle(r,titles)});g.hasAudio ||= audioId(r.item);g.hasVideo ||= !audioId(r.item);for(const k of mediaKeys)g[k]+=num(r,k);
 }
 return [...groups.values()].sort((a,b)=>mediaPlay(b)-mediaPlay(a)||mediaOpens(b)-mediaOpens(a)||a.name.localeCompare(b.name));
}
const initialMediaState=()=>({query:'',format:'all',sort:'plays',trend:'day',page:0,selected:''});
function mediaTrend(media,from,to,scale){
 const rows=media.daily||[];if(!rows.length)return empty('No media activity recorded for this period.');
 const dates=new Map(rows.map(r=>[r.day,r])),buckets=new Map();
 for(let d=from;d<=to;d=days(d,1)){const day=dates.get(d)||{},dt=new Date(d+'T12:00:00Z'),key=scale==='month'?d.slice(0,7)+'-01':scale==='week'?days(d,-((dt.getUTCDay()+6)%7)):d;if(!buckets.has(key))buckets.set(key,{day:key,podcast_plays:0,video_plays:0,live_plays:0});const b=buckets.get(key);for(const k of ['podcast_plays','video_plays','live_plays'])b[k]+=num(day,k)}
 const data=[...buckets.values()],w=640,h=194,left=39,right=12,top=12,base=h-28,span=base-top,max=Math.max(1,...data.map(r=>Math.max(r.podcast_plays,r.video_plays,r.live_plays))),x=i=>left+(w-left-right)*(data.length===1?.5:i/(data.length-1)),y=v=>base-span*v/max;
 const series=[['podcast_plays','Podcast','#28845f'],['video_plays','Video','#b17b28'],['live_plays','Live','#587daa']];
 const labels=[0,Math.round(max/2),max].filter((v,i,a)=>a.indexOf(v)===i);
 return '<div class="media-chart-legend">'+series.map(([k,l,c])=>'<span><i style="background:'+c+'"></i>'+l+'</span>').join('')+'</div><div class="analytics-chart"><svg role="img" aria-label="Podcast, video and livestream plays by '+E(scale)+'" viewBox="0 0 '+w+' '+h+'">'+labels.map(v=>'<line x1="'+left+'" x2="'+(w-right)+'" y1="'+y(v)+'" y2="'+y(v)+'" stroke="currentColor" opacity=".15"/><text text-anchor="end" x="'+(left-6)+'" y="'+(y(v)+4)+'">'+fmt(v)+'</text>').join('')+series.map(([k,l,c])=>'<polyline fill="none" stroke="'+c+'" stroke-width="2.5" points="'+data.map((r,i)=>x(i).toFixed(1)+','+y(r[k]).toFixed(1)).join(' ')+'"/>'+(data.length===1?'<circle cx="'+x(0)+'" cy="'+y(data[0][k])+'" r="4" fill="'+c+'"/>':'')).join('')+'<text x="'+left+'" y="'+(h-5)+'">'+E(data[0].day)+'</text><text text-anchor="end" x="'+(w-right)+'" y="'+(h-5)+'">'+E(data.at(-1).day)+'</text></svg></div><details class="analytics-detail"><summary>View trend data</summary>'+table(['Period starting','Podcast','Video','Live'],data.map(r=>[dateLabel(r.day),fmt(r.podcast_plays),fmt(r.video_plays),fmt(r.live_plays)]))+'</details>';
}
function mediaTable(media,titles,metadata,state){
 const groups=mediaGroups(media,titles,metadata),q=mediaNorm(state.query);
 const filtered=groups.filter(r=>(!q||mediaNorm([r.name,r.speaker,r.title,r.date,...r.items.map(x=>x.title)].join(' ')).includes(q))&&(state.format==='all'||state.format==='audio'&&r.hasAudio||state.format==='video'&&r.hasVideo||state.format==='live'&&(r.live_plays||r.live_opens)));
 const scores={plays:mediaPlay,audio:r=>r.podcast_plays,video:r=>r.video_plays,listen:r=>r.audio_seconds,watch:r=>r.video_seconds,downloads:r=>r.downloads,saves:r=>r.saves,opens:mediaOpens};
 filtered.sort((a,b)=>(scores[state.sort]||mediaPlay)(b)-(scores[state.sort]||mediaPlay)(a)||mediaPlay(b)-mediaPlay(a)||a.name.localeCompare(b.name));
 const pageCount=Math.max(1,Math.ceil(filtered.length/10));state.page=Math.max(0,Math.min(state.page,pageCount-1));const rows=filtered.slice(state.page*10,state.page*10+10),selected=groups.find(r=>r.id===state.selected);
 const detail=selected?'<section class="media-sermon-detail" aria-label="Sermon report"><div class="media-detail-header"><div><h4>'+E(selected.name)+'</h4><p>'+E(selected.speaker||'Minister not recorded')+(selected.date?' · '+E(selected.date.slice(0,10)):'')+'</p></div><button type="button" class="btn outline small" data-media-close>Close</button></div><div class="media-detail-grid">'+[['Podcast plays',fmt(selected.podcast_plays)],['Video plays',fmt(selected.video_plays)],['Live plays',fmt(selected.live_plays)],['Player opens',fmt(mediaOpens(selected))],['Downloads',fmt(selected.downloads)],['Saves',fmt(selected.saves)],['Avg listening segment',durationAverage(selected.audio_seconds,selected.audio_samples)],['Avg viewing segment',durationAverage(selected.video_seconds,selected.video_samples)]].map(([l,v])=>'<div><small>'+E(l)+'</small><strong>'+E(v)+'</strong></div>').join('')+'</div><p class="ops-note">Measured segments: '+fmt(selected.audio_samples)+' audio · '+fmt(selected.video_samples)+' video. '+fmt(selected.items.length)+' recording'+(selected.items.length===1?'':'s')+' with activity.</p>'+table(['Recording','Audio','Video','Live','Opens'],selected.items.map(r=>[r.title,fmt(r.podcast_plays),fmt(r.video_plays),fmt(r.live_plays),fmt(mediaOpens(r))]))+'</section>':'';
 if(!rows.length)return empty('No sermons match these filters.')+detail;
 return '<div class="media-performance-table"><table><thead><tr><th scope="col">Sermon</th><th scope="col">Audio</th><th scope="col">Video</th><th scope="col" class="media-table-live">Live</th><th scope="col" class="media-table-extra">Downloads</th><th scope="col" class="media-table-extra">Saves</th><th scope="col"><span class="media-sr-only">Details</span></th></tr></thead><tbody>'+rows.map(r=>'<tr'+(r.id===state.selected?' class="media-selected"':'')+'><td><button type="button" class="media-sermon-name" data-media-sermon="'+E(r.id)+'"><strong>'+E(r.name)+'</strong>'+(r.speaker?'<small>'+E(r.speaker)+'</small>':'')+'</button></td><td>'+fmt(r.podcast_plays)+'</td><td>'+fmt(r.video_plays)+'</td><td class="media-table-live">'+fmt(r.live_plays)+'</td><td class="media-table-extra">'+fmt(r.downloads)+'</td><td class="media-table-extra">'+fmt(r.saves)+'</td><td><button type="button" class="media-row-arrow" aria-label="View details for '+E(r.name)+'" data-media-sermon="'+E(r.id)+'">›</button></td></tr>').join('')+'</tbody></table></div><div class="media-pagination"><span>'+fmt(state.page*10+1)+'–'+fmt(state.page*10+rows.length)+' of '+fmt(filtered.length)+' sermons</span><div><button type="button" class="btn outline small" data-media-prev '+(state.page===0?'disabled':'')+'>Previous</button> <button type="button" class="btn outline small" data-media-next '+(state.page===pageCount-1?'disabled':'')+'>Next</button></div></div>'+detail;
}
const measuredTime=(seconds,samples)=>samples?durationAverage(seconds,1):'—';
function mediaInsights(m,groups,from,to){
 const ministerRows=new Map();for(const r of groups){const name=r.speaker||'Minister not recorded',key=mediaNorm(name);if(!ministerRows.has(key))ministerRows.set(key,{name,...Object.fromEntries(mediaKeys.map(k=>[k,0]))});const x=ministerRows.get(key);for(const k of mediaKeys)x[k]+=num(r,k);}
 const ranked=[...ministerRows.values()].filter(r=>mediaPlay(r)||r.audio_samples||r.video_samples||r.downloads||r.saves).sort((a,b)=>mediaPlay(b)-mediaPlay(a)||a.name.localeCompare(b.name));
 const plays=num(m,'podcast_plays')+num(m,'video_plays')+num(m,'live_plays'),pct=x=>plays?(100*x/plays).toFixed(1)+'%':'—';
 const weekday=['Sunday','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'].map(label=>({label,total:0,audio:0,video:0,live:0,days:0}));
 const daysMap=new Map((m.daily||[]).map(r=>[r.day,r]));
 for(let d=from;d<=to;d=days(d,1)){const r=daysMap.get(d),x=weekday[new Date(d+'T12:00:00Z').getUTCDay()];x.days++;x.audio+=num(r,'podcast_plays');x.video+=num(r,'video_plays');x.live+=num(r,'live_plays');x.total=x.audio+x.video+x.live;}
 const peak=weekday.filter(x=>x.total).sort((a,b)=>b.total/b.days-a.total/a.days)[0];
 const topList=(key)=>groups.filter(r=>num(r,key)).sort((a,b)=>num(b,key)-num(a,key)).slice(0,5).map(r=>({label:r.name+(r.speaker?' · '+r.speaker:''),total:num(r,key)}));
 const channels=[{label:'Podcast',total:num(m,'podcast_plays')},{label:'Video',total:num(m,'video_plays')},{label:'Livestream',total:num(m,'live_plays')}];
 return '<div class="analytics-kpis media-kpis">'+statText('Measured listening time',measuredTime(num(m,'audio_seconds'),num(m,'audio_samples')),'Sum of measured audio segments')+statText('Measured viewing time',measuredTime(num(m,'video_seconds'),num(m,'video_samples')),'Sum of measured video segments')+statText('Peak weekday',peak?peak.label:'—',peak?'Highest average starts per calendar day':'No starts in selected period')+'</div>'+
 '<div class="analytics-columns">'+group('Most played audio sermons',bars(topList('podcast_plays'),x=>x),'Audio starts in the selected period.')+group('Most played sermon videos',bars(topList('video_plays'),x=>x),'Video starts recorded in the website player.')+'</div>'+
 '<div class="analytics-columns">'+group('Playback format mix',table(['Format','Starts','Share'],channels.map(r=>[r.label,fmt(r.total),pct(r.total)])),'Separate audio, video and live starts.')+group('Weekly viewing and listening pattern',table(['Weekday','Audio','Video','Live','Avg starts/day'],weekday.map(r=>[r.label,fmt(r.audio),fmt(r.video),fmt(r.live),r.days?(r.total/r.days).toFixed(1):'—'])),'Average adjusts for the number of each weekday in the selected range.')+'</div>'+
 group('Minister engagement by format',table(['Minister','Audio starts','Video starts','Live starts','Listening time','Viewing time','Downloads','Saves'],ranked.map(r=>[r.name,fmt(r.podcast_plays),fmt(r.video_plays),fmt(r.live_plays),measuredTime(r.audio_seconds,r.audio_samples),measuredTime(r.video_seconds,r.video_samples),fmt(r.downloads),fmt(r.saves)])),'Ranked by total starts; unknown minister labels are kept separate, and external audience counts are excluded.');
}
function mediaPerformance(d,titles,metadata,state){
 const m=d.media,groups=mediaGroups(m,titles,metadata),ministers=new Map();for(const r of groups){if(!r.speaker||!mediaPlay(r))continue;const key=mediaNorm(r.speaker);if(!ministers.has(key))ministers.set(key,{label:r.speaker,total:0});ministers.get(key).total+=mediaPlay(r)}
 const ranked=[...ministers.values()].sort((a,b)=>b.total-a.total).slice(0,8),opt=(vals,val)=>vals.map(([v,l])=>'<option value="'+v+'"'+(v===val?' selected':'')+'>'+l+'</option>').join('');
 const newAvailable=m.new_metrics_from&&d.to>=m.new_metrics_from,metric=k=>newAvailable?m[k]??0:null;
 return '<h2>Media performance</h2><div class="analytics-kpis media-kpis">'+stat('Podcast plays',m.podcast_plays)+stat('Video plays',m.video_plays||0)+stat('Livestream plays',m.live_plays||0)+stat('Audio downloads',metric('downloads'))+stat('Saved to My Oasis',metric('saves'))+stat('Video / live player opens',num(m,'video_opens')+num(m,'live_opens'))+statText('Avg listening segment',durationAverage(num(m,'audio_seconds'),num(m,'audio_samples')),fmt(num(m,'audio_samples'))+' measured segments')+statText('Avg viewing segment',durationAverage(num(m,'video_seconds'),num(m,'video_samples')),fmt(num(m,'video_samples'))+' measured segments')+'</div>'+
 '<section class="card analytics-panel media-performance"><div class="media-header"><div><h3>Sermon performance</h3><p class="ops-note">Select a sermon to see its detailed engagement.</p></div><span class="media-total">'+fmt(groups.length)+' sermons</span></div><div class="media-filters"><label class="media-search">Search sermons<input type="search" data-media-search placeholder="Title or minister" value="'+E(state.query)+'" autocomplete="off"></label><label>Format<select data-media-format>'+opt([['all','All formats'],['audio','Audio'],['video','Video'],['live','Live']],state.format)+'</select></label><label>Sort by<select data-media-sort>'+opt([['plays','Most played'],['audio','Audio starts'],['video','Video starts'],['listen','Listening time'],['watch','Viewing time'],['downloads','Downloads'],['saves','Saves'],['opens','Player opens']],state.sort)+'</select></label></div><div data-media-body>'+mediaTable(m,titles,metadata,state)+'</div></section>'+
 '<div class="analytics-columns"><section class="card analytics-panel"><div class="media-header"><h3>Listening & viewing trends</h3><label class="media-trend-select"><span class="media-sr-only">Group trends by</span><select data-media-trend>'+opt([['day','Daily'],['week','Weekly'],['month','Monthly']],state.trend)+'</select></label></div><div data-media-chart>'+mediaTrend(m,d.from,d.to,state.trend)+'</div></section>'+group('Minister engagement',bars(ranked,x=>x),'Confirmed plays grouped by published minister names.')+'</div>'+mediaInsights(m,groups,d.from,d.to)+
 '<p class="ops-note">Plays are starts, not unique people. Audio and video are combined only when the catalogue provides a clear match. Video opens are not plays. Downloads count when the named audio file is handed to the browser; saves count successful new public-sermon saves. Duration measures observed playback segments (pause, end or exit), not skipped time; missing samples are not estimated. '+(m.new_metrics_from?'New download, save and duration measurement began '+E(dateLabel(m.new_metrics_from))+'. ':'New engagement metrics are not available yet. ')+'External platform activity is excluded; browser privacy signals are respected.'+(m.recording_count>500?' Showing up to 500 active recordings.':'')+'</p>';
}
function csvCell(v){let s=String(v??'');if(/^\s*[=+\-@\t\r]/.test(s))s="'"+s;return '"'+s.replace(/"/g,'""')+'"'}
function exportReport(data,titles){
 const rows=[['Section','Metric','Date or category','Value','Other value'],['Report','Selected range',data.from+' to '+data.to,'','']];
 for(const [section,values] of Object.entries(data))if(values&&typeof values==='object'&&!Array.isArray(values)){
  for(const [metric,v] of Object.entries(values)){
   if(section==='media'&&metric==='recordings'){for(const r of v){for(const [label,key] of [['Podcast starts','podcast_plays'],['Video starts','video_plays'],['Live starts','live_plays'],['Video opens','video_opens'],['Live opens','live_opens'],['Downloads','downloads'],['Saves','saves'],['Audio measured seconds','audio_seconds'],['Audio samples','audio_samples'],['Video measured seconds','video_seconds'],['Video samples','video_samples']])if(Number(r[key]))rows.push(['Media',label,recordingTitle(r,titles),r[key],''])}continue;}
   if(section==='media'&&metric==='daily'){for(const r of v)for(const k of ['podcast_plays','video_plays','live_plays','downloads','saves'])rows.push(['Media trend',k,r.day,r[k]??0,'']);continue;}
   if(section==='library'&&metric==='publications'){for(const r of v)for(const k of ['opens','engaged','downloads','saves','completions','page_turns'])rows.push(['Digital Library',k,r.title+' · '+r.author,r[k]??0,'']);continue;}
   if(section==='library'&&metric==='daily'){for(const r of v)for(const k of ['catalog','opens','engaged','downloads'])rows.push(['Digital Library trend',k,r.day,r[k]??0,'']);continue;}
   if(Array.isArray(v))for(const r of v)rows.push([section,metric,[r.day,r.label||titles.get(r.item)||r.item,r.kind].filter(Boolean).join(' · '),r.total??r.views??r.registered??'',r.browsers??r.attended??'']);
   else rows.push([section,metric,'',v,'']);
  }
 }
 const url=URL.createObjectURL(new Blob(['\uFEFF'+rows.map(r=>r.map(csvCell).join(',')).join('\r\n')],{type:'text/csv;charset=utf-8'})); const a=document.createElement('a');a.href=url;a.download='Oasis-Analytics-'+data.from+'-to-'+data.to+'.csv';a.click();setTimeout(()=>URL.revokeObjectURL(url),1500);
}

function libraryPerformance(d){
 const l=d.library;if(!l)return '<h2>Digital Library</h2>'+empty('Library analytics are not available yet.');
 const docs=Array.isArray(l.publications)?l.publications:[],rank=[...docs].sort((a,b)=>Number(b.engaged)-Number(a.engaged)||Number(b.opens)-Number(a.opens)||Number(b.downloads)-Number(a.downloads)||String(a.title).localeCompare(String(b.title)));
 const groupCounts=(key)=>{const counts=new Map();for(const p of docs){const label=p[key]||'Not recorded';counts.set(label,(counts.get(label)||0)+Number(p.opens||0))}return [...counts].filter(([,n])=>n>0).map(([label,total])=>({label,total})).sort((a,b)=>b.total-a.total)};
 return '<h2>Digital Library</h2><div class="analytics-kpis">'+stat('Publications available',l.published,'Current catalogue')+stat('Library visits',l.catalog)+stat('Document opens',l.opens)+stat('Reading visits ≥30 sec',l.engaged,'Estimated reader engagement')+stat('Download clicks',l.downloads)+stat('Saved to My Oasis',l.saves)+stat('Marked complete',l.completions)+stat('Page turns',l.page_turns,'Enhanced page reader only')+'</div>'+
 '<p class="ops-note">'+(l.first_recorded?'First recorded library activity: '+E(dateLabel(l.first_recorded))+'. ':'Library measurement starts with this update. ')+'Counts are anonymous actions, not unique people. Reading visits are estimated from reader time in view, not proof that someone finished a document. Downloads are clicks, and completion is a member action. Google preview does not expose PDF page turns. Browser privacy choices are respected.'+(l.capped_days?' Daily count limit reached on '+fmt(l.capped_days)+' day(s).':'')+'</p>'+
 group('Publication performance',table(['Publication','Minister / author','Opens','Reading visits','Downloads','Saves','Completed','Page turns'],rank.map(p=>[p.title+(p.state==='archived'?' (Archived)':''),p.author,fmt(p.opens),fmt(p.engaged),fmt(p.downloads),fmt(p.saves),fmt(p.completions),fmt(p.page_turns)])),'Ranked by reading visits, opens and downloads in the selected period.')+
 '<div class="analytics-columns">'+group('Document opens by day',timeseries(l.daily,d.from,d.to,'opens','Document opens',true))+group('Reading visits by day',timeseries(l.daily,d.from,d.to,'engaged','Reading visits',true))+group('Most opened ministers / authors',bars(groupCounts('author'),s=>s))+group('Most opened categories',bars(groupCounts('category'),s=>s))+'</div>';
}

function renderReport(d,titles,metadata=new Map(),mediaState=initialMediaState()){
 const w=d.website,m=d.membership,c=d.church,media=d.media,n=d.communication;
 const comparison=w.previous_views!=null&&w.previous_views>0&&w.first_recorded&&w.first_recorded<=days(d.from,-(Math.round((Date.parse(d.to)-Date.parse(d.from))/86400000)+1))?((w.views-w.previous_views)/w.previous_views*100):null;
 const prior=comparison===null?'Previous comparable period not available':(comparison>=0?'+':'')+comparison.toFixed(1)+'% vs prior equal-length period';
 return '<div class="analytics-report"><p class="analytics-period">Reporting period: '+E(dateLabel(d.from))+' – '+E(dateLabel(d.to))+' (WAT)</p><h2>Website engagement</h2><div class="analytics-kpis">'+stat('Page views',w.views,prior)+stat('Anonymous page views',w.anonymous_views,'No visitor identifier collected')+stat('Pages visited',w.pages.length,'Distinct public page categories')+'</div>'+
 '<p class="ops-note">'+(w.first_recorded?'First recorded activity: '+E(dateLabel(w.first_recorded))+'. ': 'Website traffic tracking is new; no historical visits have been reconstructed. ')+'Public-page and sermon activity counts are automatic, without opt-in or visitor identifiers. Repeat page visits are counted separately. The report includes earlier recorded totals, not unique people, and does not collect location. Explicit browser privacy choices are respected.'+(w.capped_days?' Daily storage limit reached on '+fmt(w.capped_days)+' day(s); counts may be incomplete.':'')+'</p>'+
 group('Daily website visits',timeseries(w.daily,d.from,d.to,'views','Page views',true))+
 '<div class="analytics-columns">'+group('Most visited pages',bars(w.pages))+group('Device types',bars(w.devices))+group('Traffic sources',bars(w.sources),'Direct / unknown includes referrers that browsers and messaging apps withhold.')+'</div>'+
 mediaPerformance(d,titles,metadata,mediaState)+libraryPerformance(d)+
 '<h2>Membership & My Oasis</h2><p class="ops-note">Current totals and demographics are snapshots today, not historical headcounts for the selected period.</p><div class="analytics-kpis">'+stat('Member records',m.members)+stat('Portal accounts',m.accounts)+stat('Email-verified accounts',m.verified_accounts)+stat('Approved linked accounts',m.linked)+stat('New portal accounts',m.new_accounts,'Selected period')+stat('Missing contact information',m.missing_contact)+stat('Gender not recorded',m.missing_gender)+'</div>'+
 group('Membership growth',timeseries(m.growth,d.from,d.to,'total','Recorded members'),'Actual saved snapshots only; gaps are not invented.')+
 '<div class="analytics-columns">'+group('Gender',bars(m.gender,x=>x))+group('Recorded age groups',bars(m.groups,x=>x),'Age categories only; exact ages are not inferred.')+group('My Oasis account status',bars(m.account_states))+group('Confirmed departments',bars(m.departments,x=>x),'Active department records; one member may belong to more than one department.')+'</div>'+
 '<h2>Church activity</h2><div class="analytics-kpis">'+stat('First-time visitor submissions',c.visitors)+stat('Membership form submissions',c.membership_forms)+stat('Completed service records',c.services.length)+stat('Event registrations',c.events.reduce((a,r)=>a+r.registered,0))+'</div>'+
 '<div class="analytics-columns">'+group('Visitor follow-up',bars(c.followup))+group('Service attendance',table(['Date','Service','Recorded check-ins'],c.services.map(r=>[dateLabel(r.day),r.label,fmt(r.total)])),'Completed, non-test service records only.')+'</div>'+
 group('Programme registrations & attendance',table(['Date','Programme','Registered','Check-ins','Attendance status'],c.events.map(r=>[dateLabel(r.day),r.label,fmt(r.registered),fmt(r.attended),r.complete?'Complete':'Not finalised'])),'Published, non-test events starting in the selected period.')+
 '<h2>Communication</h2><div class="analytics-kpis">'+stat('Push subscribers',n.subscribers,'Current unique accounts')+stat('Enabled devices',n.devices,'Current')+stat('Inbox notices',n.inbox_notices)+stat('Read notices',n.read_notices)+stat('Emails sent',n.emails_sent)+'</div><div class="analytics-columns">'+group('Email status',bars(n.email_states))+group('Push queue status',bars(n.push_states),'Sent means accepted for sending, not necessarily read or received.')+'</div></div>';
}
function mount(el,{role,demo=false}={}){
 if(!el||role!=='owner'||demo){if(el)el.textContent='Analytics requires an authenticated full access administrator.';return}
 let today=lagos();const titles=new Map(),metadata=new Map(),mediaState=initialMediaState();let generation=0,report=null,busy=false,dirty=false,lastUpdated='',previousPeriod='';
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
  const changed={value:false},put=(id,title,meta={},archive=false)=>{if(!id||!title)return;const old=metadata.get(id)||{},next=archive?{...meta,...old,title:titles.get(id)||title}:{...old,...meta,title};if(JSON.stringify(next)!==JSON.stringify(old)){metadata.set(id,next);titles.set(id,next.title);changed.value=true}};
  const options={cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer',signal:typeof AbortSignal!=='undefined'&&typeof AbortSignal.timeout==='function'?AbortSignal.timeout(12000):undefined};
  const archive=fetch('/assets/sermon-catalog.json',options).then(r=>{if(!r.ok)throw Error('Catalogue unavailable');return r.json()}).then(data=>{for(const a of data.podcast||[])put(a.id,a.title,{date:a.date||a.published||'',preacher:a.preacher||'',youtubeId:a.youtubeId||''},true);for(const v of data.video||[])put(v.videoId,v.title,{date:v.date||v.published||'',preacher:v.preacher||'',audioTitle:v.audioTitle||''},true)});
  const rss=fetch('https://anchor.fm/s/b3f408cc/podcast/rss?oasis_refresh='+Math.floor(Date.now()/60000),options).then(r=>{if(!r.ok)throw Error('RSS unavailable');return r.text()}).then(xml=>{const doc=new DOMParser().parseFromString(xml,'application/xml');for(const item of doc.querySelectorAll('channel > item')){const id=item.querySelector('guid')?.textContent?.trim(),title=item.querySelector('title')?.textContent?.trim();if(/^[a-f0-9-]{36}$/i.test(id||'')){const date=item.querySelector('pubDate')?.textContent||'',desc=item.querySelector('description')?.textContent||'',link=desc.match(/(?:youtube\.com\/(?:watch\?v=|live\/|embed\/)|youtu\.be\/)([A-Za-z0-9_-]{11})/i)?.[1]||'';put(id,title,{date:Number.isFinite(Date.parse(date))?new Date(date).toISOString().slice(0,10):'',...(link?{youtubeId:link}:{})})}}});
  const latest=Promise.resolve().then(()=>g.OasisAPI.rest?.('oasis_media_status','select=live,videos&id=eq.true')).then(rows=>{const r=rows?.[0];if(r){for(const v of r.videos||[])put(v.videoId,v.title,{date:v.published||v.date||'',...(v.audioTitle?{audioTitle:v.audioTitle}:{})});put(r.live?.videoId,r.live?.title,{date:r.live?.published||r.live?.date||''})}});
  catalogueFlight=Promise.allSettled([archive,rss,latest]).then(()=>changed.value).finally(()=>{catalogueFlight=null});return catalogueFlight;
 }
 function repaintReport(){if(!report||!el.isConnected)return;const active=document.activeElement,searchFocused=active?.matches?.('[data-media-search]'),selection=searchFocused?[active.selectionStart,active.selectionEnd]:null;const open=[...out.querySelectorAll('details')].map(d=>d.open);out.innerHTML=renderReport(report,titles,metadata,mediaState);out.querySelectorAll('details').forEach((d,i)=>d.open=!!open[i]);if(searchFocused){const input=out.querySelector?.('[data-media-search]');input?.focus({preventScroll:true});if(selection)input?.setSelectionRange(...selection)}}

 function refreshMediaBody(){if(report){const body=out.querySelector?.('[data-media-body]');if(body)body.innerHTML=mediaTable(report.media,titles,metadata,mediaState)}}
 out.addEventListener?.('input',e=>{if(e.target.matches('[data-media-search]')){mediaState.query=e.target.value;mediaState.page=0;mediaState.selected='';refreshMediaBody()}});
 out.addEventListener?.('change',e=>{const t=e.target;if(t.matches('[data-media-format]'))mediaState.format=t.value;else if(t.matches('[data-media-sort]'))mediaState.sort=t.value;else if(t.matches('[data-media-trend]')){mediaState.trend=t.value;const chart=out.querySelector('[data-media-chart]');if(report&&chart)chart.innerHTML=mediaTrend(report.media,report.from,report.to,mediaState.trend);return}else return;mediaState.page=0;mediaState.selected='';refreshMediaBody()});
 out.addEventListener?.('click',e=>{const b=e.target.closest('button');if(!b)return;if(b.hasAttribute('data-media-prev'))mediaState.page--;else if(b.hasAttribute('data-media-next'))mediaState.page++;else if(b.hasAttribute('data-media-close'))mediaState.selected='';else if(b.hasAttribute('data-media-sermon'))mediaState.selected=b.dataset.mediaSermon;else return;refreshMediaBody();if(b.hasAttribute('data-media-sermon'))out.querySelector('.media-sermon-detail')?.scrollIntoView({block:'nearest',behavior:'smooth'})});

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
g.OasisAnalyticsAdmin={mount,renderReport,mediaGroups,mediaTrend,durationAverage,mediaInsights};
})(window);
