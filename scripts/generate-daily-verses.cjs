// Derive 365 verses only from the church's existing KJV reading-plan corpus.
const fs=require('node:fs'),vm=require('node:vm'),zlib=require('node:zlib');
const context={window:{},console,Intl,URL,URLSearchParams,Date,Map,Set};vm.createContext(context);
for(const file of ['assets/bible-data.js','assets/bible.js'])vm.runInContext(fs.readFileSync(file,'utf8'),context);
const {plan,books}=context.window.OasisBible;const bible=new Map();
const result=plan.map(day=>{const chapter=day.next[0]||day.old[0];const book=books.find(b=>b.code===chapter.book),file=book.files.kjv;if(!bible.has(file))bible.set(file,JSON.parse(zlib.gunzipSync(fs.readFileSync('assets/bible/'+file))));const verses=bible.get(file)[book.code][chapter.chapter-1];const entries=verses.map((v,i)=>({v,i,text:String(Array.isArray(v)?v[1]:v)}));const chosen=entries.find(e=>e.text.length>=45&&e.text.length<=190&&/[.!?]$/.test(e.text)&&/\b(?:God|Lord|Jesus|faith|grace|mercy|peace|love|hope|wisdom|righteousness|blessed)\b/i.test(e.text))||entries.find(e=>e.text.length>=35&&e.text.length<=190&&/[.!?]$/.test(e.text))||entries[0];const v=chosen.v;return {day:day.day,book:book.code,chapter:chapter.chapter,verse:String(Array.isArray(v)?v[0]:chosen.i+1),reference:book.name+' '+chapter.chapter+':'+(Array.isArray(v)?v[0]:chosen.i+1),text:Array.isArray(v)?v[1]:v}});
if(result.length!==365||result.some(x=>!x.text))throw Error('Missing scheduled verse');
fs.writeFileSync('app/daily-verses.json',JSON.stringify(result));
