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
