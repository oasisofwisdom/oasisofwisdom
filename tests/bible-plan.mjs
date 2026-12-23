// Validates all KJV books, chapters and verses, plan coverage and local reading.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import zlib from 'node:zlib';
import assert from 'node:assert/strict';
const dir=new URL('../',import.meta.url);
const read=p=>fs.readFileSync(new URL(p,dir));
let stored=null;const c=vm.createContext({window:{},Date,Intl,Map,Set,URLSearchParams,TextDecoder,Uint8Array,DecompressionStream,Response,Blob,console,localStorage:{getItem:()=>stored,setItem:(_,v)=>{stored=v}},location:{search:''},fetch:async url=>{assert(url.startsWith('assets/bible/'),'Local Bible text must load without any external request');return new Response(read(url),{status:200})}});c.window=c;for(const s of ['bible-data','bible'])vm.runInContext(read('assets/'+s+'.js').toString(),c);
const B=c.OasisBible;assert.equal(B.books.length,66);assert.equal(B.plan.length,365);assert.equal(B.books.slice(0,39).reduce((n,b)=>n+b.chapters,0),929);assert.equal(B.books.slice(39).reduce((n,b)=>n+b.chapters,0),260);
const seen=new Set(),actual={};
for(const d of B.plan){
 assert(d.old.length>=2&&d.old.length<=3&&d.next.length<=1);
 for(const item of [...d.old,...d.next]){const id=item.book+':'+item.chapter;assert(!seen.has(id),'Duplicate '+id);seen.add(id)}
}
assert.equal(seen.size,1189);
let count=0,chapterCount=0;const chunks=new Map();
for(const b of B.books){
 if(!chunks.has(b.file))chunks.set(b.file,JSON.parse(zlib.gunzipSync(read('assets/bible/'+b.file))));
 const chapters=chunks.get(b.file)[b.code];assert.equal(chapters.length,b.chapters);
 chapters.forEach((verses,i)=>{assert(seen.has(b.code+':'+(i+1)));assert(verses.every(v=>typeof v==='string'&&v.trim()));count+=verses.length;chapterCount++});
}
assert.equal(count,31102);assert.equal(chapterCount,1189);
assert.equal(B.label(B.plan[0].old),'Genesis 1–3');assert.equal(B.label(B.plan[0].next),'Matthew 1');
assert.equal(B.label(B.plan[364].old),'Malachi 3–4');assert.equal(B.label(B.plan[364].next),'Revelation 22');
assert.equal(B.dayAt('2027-01-01','2026-12-23'),1);assert.equal(B.dayAt('2027-01-01','2027-02-01'),32);assert.equal(B.dayAt('2027-01-01','2027-12-31'),365);
assert.equal(B.isoToday(new Date('2026-12-31T23:30:00Z')),'2027-01-01');assert.equal(B.addDays('2027-01-01',364),'2027-12-31');
assert.equal(B.monthGroups('2027-01-01').size,12);assert.equal(B.csvPlan('2027-01-01').split('\r\n').length,366);
assert.equal(B.readQuery('?book=PSA&chapter=999').chapter,150);assert.equal(B.readQuery('?book=bad&chapter=NaN').book,'GEN');assert.equal(B.readQuery('?day=365').day,365);
const gen=await B.loadChapter('GEN',1);assert.equal(gen.length,31);assert.equal(gen[0],'In the beginning God created the heaven and the earth.');
const john=await B.loadChapter('JOH',3);assert.equal(john.length,36);assert(john[15].includes('For God so loved the world'));
const rev=await B.loadChapter('REV',22);assert.equal(rev.length,21);assert(rev[20].includes('The grace of our Lord Jesus Christ'));
let s=B.readState('2026-12-23');assert.equal(s.start,'2027-01-01');s=B.setDone(s,1,true);assert.equal(s.done.length,1);s=B.setDone(s,1,false);assert.equal(s.done.length,0);
assert(B.planMarkup().includes('Read all passages'));assert(B.readerMarkup().includes('King James Version'));
for(const page of ['resources.html','index.html'])assert(read(page).toString().includes('bible-plan.html'));
console.log('Bible plan verified: 365 days, 66 books, 1,189 unique chapters, 31,102 verses; local decompression and navigation passed.');
for(const [version,expected] of [['bsb',31086],['web',31098]]){
 let verses=0,chapters=0;const files=new Map();
 for(const b of B.books){
  const file=b.files[version];assert(file.startsWith(version+'-'));
  if(!files.has(file))files.set(file,JSON.parse(zlib.gunzipSync(read('assets/bible/'+file))));
  const list=files.get(file)[b.code];assert.equal(list.length,b.chapters);
  for(const chapter of list){assert(chapter.length);assert(chapter.every(([n,t],i)=>Number.isInteger(n)&&n>0&&typeof t==='string'&&t.trim()&&(!i||n>chapter[i-1][0])));verses+=chapter.length;chapters++}
 }
 assert.equal(chapters,1189);assert.equal(verses,expected);const genesis=await B.loadChapter('GEN',1,'',version);assert.equal(genesis[0][0],1);assert(genesis[0][1].includes('heavens and the earth'));
 assert.equal(B.readQuery('?day=365&version='+version).version,version);
}
const bsb=await B.loadChapter('MAT',17,'','bsb');assert(!bsb.some(v=>v[0]===21));assert(bsb.some(v=>v[0]===22));
const web=await B.loadChapter('LUK',17,'','web');assert(!web.some(v=>v[0]===36));assert(web.some(v=>v[0]===37));
assert.equal(B.verseParts(bsb.find(v=>v[0]===22),20).number,22);
assert.equal(B.verseParts(gen[0],0).number,1);
assert(B.planMarkup().includes('Preferred translation'));
assert(B.readerMarkup().includes('Berean Standard Bible')&&B.readerMarkup().includes('World English Bible')&&B.readerMarkup().includes('These licensed translations open on Bible Gateway'));
assert(B.gatewayURL('Genesis 1–3; Matthew 1','NIV').includes('Genesis%201-3'));
console.log('All three local translations verified, with original verse numbering, translation selector and external licensed-version links.');
