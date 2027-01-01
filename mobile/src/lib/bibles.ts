import {Platform} from 'react-native';
import {Directory,File,Paths} from 'expo-file-system';
import {fetch as expoFetch} from 'expo/fetch';
import {gunzipSync,strFromU8} from 'fflate';
import AsyncStorage from '@react-native-async-storage/async-storage';
import books from '../data/bible-books.json';
import versions from '../data/bible-versions.json';
import {SITE} from './config';
export type Version=keyof typeof versions;
export {books,versions};
const memory=new Map<string,Record<string,any>>();
let recovering:Promise<void>|undefined;
function filesFor(version:Version){return [...new Set(books.map(b=>b.files[version]))]}
function localFile(name:string){if(!/^[a-z]+-\d+\.json\.gz$/.test(name))throw Error('Invalid Bible file');const folder=new Directory(Paths.document,'oasis-bibles-v1');if(!folder.exists)folder.create({intermediates:true,idempotent:true});return new File(folder,name)}
function decode(bytes:Uint8Array):Record<string,any>{const data=JSON.parse(strFromU8(bytes[0]===31&&bytes[1]===139?gunzipSync(bytes):bytes));if(!data||typeof data!=='object'||Array.isArray(data))throw Error('Invalid Bible data');return data}
function validate(name:string,version:Version,data:Record<string,any>){for(const b of books.filter(b=>b.files[version]===name)){const v=data[b.code];if(!Array.isArray(v)||v.length!==b.chapters||v.some(c=>!Array.isArray(c)||!c.length))throw Error('Incomplete translation file');}}
async function fetchChunk(name:string){const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),30000);try{const response=await expoFetch(SITE+'/assets/bible/'+name,{signal:controller.signal});if(!response.ok)throw Error('Scripture could not load. Connect to the internet or download this translation.');const bytes=await response.bytes();if(!bytes.length||bytes.length>4*1024*1024)throw Error('Invalid download');return bytes}finally{clearTimeout(timer)}}
export async function getChapter(code:string,chapter:number,version:Version){const b=books.find(x=>x.code===code);if(!b||chapter<1||chapter>b.chapters)throw Error('Invalid chapter');const name=b.files[version];let data=memory.get(name);
 if(!data&&Platform.OS!=='web'){const f=localFile(name);if(f.exists){try{data=decode(await f.bytes());validate(name,version,data)}catch{data=undefined}}}
 if(!data){try{const cached=await AsyncStorage.getItem('bible-chunk:'+name);if(cached){const parsed=JSON.parse(cached);validate(name,version,parsed);data=parsed}}catch{}}
 if(!data){const bytes=await fetchChunk(name);data=decode(bytes);validate(name,version,data);if(Platform.OS!=='web'){/* Reading a chapter is not a full-version download; only explicit downloads persist all files. */}}
 if(!data)throw Error('No Bible data');memory.delete(name);memory.set(name,data);if(memory.size>(Platform.OS==='android'?2:3))memory.delete(memory.keys().next().value!);
 const verses=data[code]?.[chapter-1];if(!Array.isArray(verses)||!verses.length)throw Error('This chapter is unavailable.');return verses;
}
export function downloadedVersions():Version[]{if(Platform.OS==='web')return [];return (Object.keys(versions) as Version[]).filter(v=>filesFor(v).every(f=>{try{return localFile(f).exists&&localFile(f).size>0}catch{return false}}))}

// Keep the same durable Documents directory across releases; recover legacy
// cached chunks without deleting a user's existing translation.
async function saveChunk(name:string,version:Version,bytes:Uint8Array){
 validate(name,version,decode(bytes));
 const dest=localFile(name),tmp=new File(new Directory(Paths.document,'oasis-bibles-v1'),name+'.part');
 try{
  await tmp.write(bytes);
  if(!tmp.exists||tmp.size!==bytes.length)throw Error('Bible file did not save. Check device storage.');
  validate(name,version,decode(await tmp.bytes()));
  if(dest.exists)dest.delete();
  await tmp.move(dest);
  if(!dest.exists||dest.size!==bytes.length)throw Error('Bible file could not be verified.');
 }finally{const leftover=new File(new Directory(Paths.document,'oasis-bibles-v1'),name+'.part');if(leftover.exists)leftover.delete()}
}
export function recoverBibleDownloads():Promise<void>{
 if(Platform.OS==='web')return Promise.resolve();
 if(recovering)return recovering;
 recovering=(async()=>{
  const oldFolder=new Directory(Paths.cache,'oasis-bibles-v1');
  const keys=new Set((await AsyncStorage.getAllKeys().catch(()=>[])).filter(k=>k.startsWith('bible-chunk:')));
  for(const version of Object.keys(versions) as Version[])for(const name of filesFor(version)){
   try{
    if(localFile(name).exists)continue;
    const prior=new File(oldFolder,name);
    if(prior.exists){const bytes=await prior.bytes();await saveChunk(name,version,bytes);continue}
    if(keys.has('bible-chunk:'+name)){const raw=await AsyncStorage.getItem('bible-chunk:'+name);if(raw){const bytes=new TextEncoder().encode(raw);await saveChunk(name,version,bytes)}}
   }catch{/* Leave source intact if storage is unavailable or a legacy chunk is invalid. */}
  }
 })().finally(()=>{recovering=undefined});
 return recovering;
}
export async function downloadVersion(version:Version,onProgress:(done:number,total:number)=>void){
 if(Platform.OS==='web')throw Error('Offline Bible downloads are available in the installed app.');
 await recoverBibleDownloads();const files=filesFor(version);let done=0;onProgress(done,files.length);
 for(const name of files){const f=localFile(name);let valid=false;if(f.exists){try{validate(name,version,decode(await f.bytes()));valid=true}catch{}}
  if(!valid)await saveChunk(name,version,await fetchChunk(name));onProgress(++done,files.length)
 }
}
export async function removeVersion(version:Version){if(Platform.OS==='web')return;await recoverBibleDownloads();for(const name of filesFor(version)){memory.delete(name);for(const f of [localFile(name),new File(new Directory(Paths.cache,'oasis-bibles-v1'),name)])if(f.exists)f.delete();await AsyncStorage.removeItem('bible-chunk:'+name).catch(()=>{})}}
