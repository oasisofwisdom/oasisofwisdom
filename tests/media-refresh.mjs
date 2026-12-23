import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const site=fs.readFileSync(new URL('../assets/site.js',import.meta.url),'utf8'),css=fs.readFileSync(new URL('../assets/style.css',import.meta.url),'utf8'),sw=fs.readFileSync(new URL('../sw.js',import.meta.url),'utf8');
const fn=site.match(/function nextSundayService\(now,clock='07:00'\)\{[^\n]+\}/)[0];
const c=vm.createContext({Date,Intl});vm.runInContext(fn,c);
for(const [now,expect] of [
 ['2026-12-27T05:59:00Z','2026-12-27T06:00:00Z'],
 ['2026-12-27T06:00:00Z','2026-12-27T06:00:00Z'],
 ['2026-12-27T06:01:00Z','2027-01-03T06:00:00Z'],
 ['2026-12-26T20:00:00Z','2026-12-27T06:00:00Z'],
 ['2026-12-25T20:00:00Z','2026-12-27T06:00:00Z']])
 assert.equal(new Date(c.nextSundayService(new Date(now))).toISOString(),new Date(expect).toISOString(),now);
assert(site.includes('https://open.spotify.com/embed/show/0DVWzznTFh7y9y8nB5WiUH'));
assert(site.includes('https://embed.podcasts.apple.com/us/podcast/wonders-of-wisdom-hour/id1642910204'));
assert(site.includes('https://widget.deezer.com/widget/auto/show/4553217'));
assert(css.includes('columns:2;column-gap:8px'));
assert(sw.includes("cache:isPage?'no-store':'no-cache'"));
assert(sw.includes('Promise.allSettled'));
console.log('Sunday 7am (Lagos) countdown, three podcast embeds, mobile gallery and service worker checks passed.');
const media=fs.readFileSync(new URL('../assets/media.js',import.meta.url),'utf8');
const ctx=vm.createContext({window:{},URL,Date,Intl,console});vm.runInContext(media,ctx);
const player=ctx.window.OasisMedia, mockAudio={};
for(const rate of [.75,1,1.25,1.5,1.75,2]){
 assert.equal(player.applyPlaybackRate(mockAudio,rate),rate);
 assert.equal(mockAudio.playbackRate,rate);assert.equal(mockAudio.defaultPlaybackRate,rate);
}
assert.equal(player.applyPlaybackRate(mockAudio,'bad'),1);
const markup=player.radioMarkup();
assert(markup.includes('id="sermon-speed"')&&markup.includes('1.25×')&&markup.includes('2×'));
assert(media.includes('RSS_REFRESH_MS=5*60*1000')&&media.includes('refreshButton.onclick=()=>refresh(true)'));
const match=site.match(/function youtubeLiveEmbed\(value\)\{[\s\S]*?\n\}/);
assert(match);
vm.runInContext(match[0],ctx);
assert.equal(ctx.youtubeLiveEmbed('https://youtu.be/abcdefgHi12'),'https://www.youtube-nocookie.com/embed/abcdefgHi12');
assert.equal(ctx.youtubeLiveEmbed('https://www.youtube.com/watch?v=abcdefgHi12'),'https://www.youtube-nocookie.com/embed/abcdefgHi12');
assert.equal(ctx.youtubeLiveEmbed('https://www.youtube.com/live/abcdefgHi12?feature=share'),'https://www.youtube-nocookie.com/embed/abcdefgHi12');
assert.equal(ctx.youtubeLiveEmbed('https://example.com/watch?v=abcdefgHi12'),'');
assert.equal(ctx.youtubeLiveEmbed('https://www.youtube.com/embed/live_stream?channel=xyz'),'');
for(const file of ['media.html','watch-live.html']){
 const page=fs.readFileSync(new URL('../'+file,import.meta.url),'utf8');
 for(const name of ['couple-2.webp','church-08.webp','go-4.webp','go-2.webp','mrs-cos-2.webp','bob-1.webp'])assert(page.includes(name),file+' missing '+name);
 assert(page.includes('id="refresh-episodes"')&&page.includes('https://www.youtube.com/@oasisofwisdom/live'));
}
console.log('Playback speed options, manual RSS refresh, specific live video URL parsing, image selections and live channel fallback passed.');
const catalogue=JSON.parse(fs.readFileSync(new URL('../assets/sermon-catalog.json',import.meta.url),'utf8'));
assert.equal(catalogue.video_source,'https://www.youtube.com/@oasisofwisdom/streams');
assert.equal(catalogue.video.length,90);
assert(catalogue.video.every(v=>v.source==='youtube-live'));
assert.equal(catalogue.video[0].videoId,'kawhR3pe8Ao');
assert.equal(catalogue.video[1].videoId,'3i1H1fe8NhI');
assert.equal(catalogue.podcast.length,274);
const merged=player.combine(catalogue.podcast,catalogue.video);
const carol=merged.find(r=>r.videoId==='kawhR3pe8Ao');
assert(carol?.audio,'Christmas Carol should offer both actual recorded video and podcast audio');
assert(merged.some(r=>r.videoId==='3i1H1fe8NhI'&&r.audio));
assert(!merged.some(r=>r.videoId==='tIYzWIS-dP0'||r.videoId==='v8swp5-2zK8'));
assert.equal(player.combine(catalogue.podcast,[{videoId:'tIYzWIS-dP0',title:carol.title}]).filter(r=>r.videoId).length,0);
assert(site.includes('id="recent-stream-player"')&&site.includes("const streamArchive=channel+'/streams'"));
assert(!site.includes('playlistSource'));
console.log('Verified Live archive IDs, correct audio/video pairings, and removal of podcast video duplicates.');
for(const v of catalogue.video){
 assert(/^sheet-\d{2}\.webp$/.test(v.thumbSheet));
 assert(fs.statSync(new URL('../assets/sermon-thumbs/'+v.thumbSheet,import.meta.url)).size>10000);
 assert(v.thumbCol>=0&&v.thumbCol<5&&v.thumbRow>=0&&v.thumbRow<3);
 const thumbnail=player.videoThumbnail(v);
 assert(thumbnail.includes('sermon-video-sprite')&&thumbnail.includes('assets/sermon-thumbs/'+v.thumbSheet));
 assert(thumbnail.includes('--thumb-x:'+(-v.thumbCol*100)+'%')&&thumbnail.includes('--thumb-y:'+(-v.thumbRow*100)+'%'));
}
assert(player.videoThumbnail(carol).includes('assets/sermon-thumbs/sheet-01.webp'));
assert(css.includes('width:500%;height:300%;left:var(--thumb-x,0%);top:var(--thumb-y,0%)'));
console.log('All 90 original video thumbnail locations, local sheets, combined audio/video cards and sprite positions verified.');

assert(!media.includes('sermon-count')&&!/tracks\.length\s*\+\s*['"] messages/.test(media));
const givingFn=site.match(/function givingDetails\(\)\{[^\n]+\}/)[0];
const givingContext=vm.createContext({settings:{giving_verified:true,giving_account_name:'Test Church',giving_wema:'1111111111',giving_uba:'2222222222',giving_uba_account_name:'Test Welfare'},E:x=>String(x??''),link:()=>''});
vm.runInContext(givingFn,givingContext);
const giving=givingContext.givingDetails();
assert(giving.includes('data-copy="1111111111"')&&giving.includes('data-copy="2222222222"')&&giving.includes('Test Welfare'));
givingContext.settings.giving_verified=false;
assert(!givingContext.givingDetails().includes('1111111111'));
console.log('Sermon counters removed; shared giving cards show only verified details.');
