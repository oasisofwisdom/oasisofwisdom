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
