import {Share,Platform} from 'react-native';
import {Asset} from 'expo-asset';
import {File,Paths} from 'expo-file-system';
import {fetch as expoFetch} from 'expo/fetch';
import {SUPABASE_URL,SUPABASE_KEY} from './config';
import type {Item} from './api';
const maxPDF=20*1024*1024;
function pdfMagic(bytes:Uint8Array){if(bytes.length<5)return false;for(let i=0;i<Math.min(bytes.length-4,1024);i++)if(bytes[i]===37&&bytes[i+1]===80&&bytes[i+2]===68&&bytes[i+3]===70&&bytes[i+4]===45)return true;return false}
async function validFile(file:File){try{return file.exists&&file.size>0&&file.size<=maxPDF&&pdfMagic(await file.bytes())}catch{return false}}
function remove(file:File){try{if(file.exists)file.delete()}catch{}}
export async function openPDF(item:Item,offlineUri?:string,persistent=false){
 const id=String(item.id||'');if(!/^[\w-]{1,100}$/.test(id))throw new Error('Invalid publication.');
 if(offlineUri){const f=new File(offlineUri);if(await validFile(f))return f}
 const saved=new File(Paths.document,'oasis-'+id+'.pdf');if(await validFile(saved))return saved;
 const file=new File(persistent?Paths.document:Paths.cache,'oasis-'+id+'.pdf');
 if(await validFile(file))return file;
 if(persistent){const cached=new File(Paths.cache,'oasis-'+id+'.pdf');if(await validFile(cached)){await file.write(await cached.bytes());if(await validFile(file))return file}}
 remove(file);
 const url=SUPABASE_URL+'/functions/v1/oasis-library-pdf?id='+encodeURIComponent(id);
 const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),28000);
 try{
  const response=await expoFetch(url,{headers:{apikey:SUPABASE_KEY,Accept:'application/pdf'},signal:controller.signal});
  if(response.status===429)throw new Error('The library has reached its download limit. Please try again later.');
  if(response.status===404)throw new Error('This publication is no longer available.');
  if(response.status===413)throw new Error('This publication is too large to download.');
  if(!response.ok)throw new Error('The library server returned HTTP '+response.status+'. Please retry shortly.');
  const length=Number(response.headers.get('content-length')||0);
  if(length>maxPDF)throw new Error('This publication is too large to download.');
  const bytes=await response.bytes();
  if(bytes.length>maxPDF||!pdfMagic(bytes))throw new Error('The library server returned an invalid PDF.');
  // SDK 58 file writes are asynchronous. Validate actual bytes before opening or saving.
  await file.write(bytes);
  if(!file.exists||file.size!==bytes.length)throw new Error('The PDF could not be saved on this device. Check available storage.');
  return file;
 }catch(e:any){remove(file);if(e?.name==='AbortError')throw new Error('The PDF download timed out. Please retry.');throw new Error(String(e?.message||'The PDF download failed. Please retry.').slice(0,160))}
 finally{clearTimeout(timer)}
}
async function script(module:number){const asset=Asset.fromModule(module);await asset.downloadAsync();if(!asset.localUri)throw new Error('The bundled reader was unavailable.');return new File(asset.localUri).text()}
let readerScripts:Promise<string[]>|undefined;
export async function makePDFViewer(_item:Item,pdf:File,page:number){
 readerScripts ||= Promise.all([script(require('../../assets/reader/pdf.min.txt')),script(require('../../assets/reader/pdf.worker.min.txt'))]).catch(e=>{readerScripts=undefined;throw e});
 const [core,worker]=await readerScripts;
 if((pdf.size||0)>45*1024*1024)throw new Error('This PDF is too large for the in-app reader. Download it for offline reading instead.');
 const size=pdf.size||0;
 const quote=(v:string)=>JSON.stringify(v).replace(/</g,'\\u003c');

 // A standalone renderer using the bundled PDF.js sources: no website, iframe, credentials, or remote JavaScript.
 const html=`<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=3,user-scalable=yes"><meta name="color-scheme" content="light"><style>html,body{margin:0;background:#d9d9d3;color:#203421;font:16px system-ui}#paper{display:flex;justify-content:center;align-items:flex-start;min-height:100vh;padding:8px;box-sizing:border-box}canvas{background:white;box-shadow:0 2px 12px #0002;display:block;max-width:none}#status{position:fixed;top:12px;left:12px;right:12px;text-align:center;background:#f8f8f0;padding:12px;border-radius:8px;z-index:2}#status:empty{display:none}</style></head><body><div id="status">Opening publication…</div><div id="paper"><canvas id="page"></canvas></div><script>
(async()=>{
const post=v=>window.ReactNativeWebView?.postMessage(JSON.stringify(v));const status=document.querySelector('#status'),canvas=document.querySelector('#page');let pdf,page=${Math.max(1,Math.floor(page)||1)},zoom=1,busy=null,serial=0;
async function draw(){const gen=++serial;if(busy)try{busy.cancel()}catch{};status.textContent='Loading page '+page+'…';try{const p=await pdf.getPage(page);if(gen!==serial)return;let base=p.getViewport({scale:1});const width=Math.max(200,innerWidth-16);const view=p.getViewport({scale:width/base.width*zoom});const ratio=Math.min(2,devicePixelRatio||1);canvas.width=Math.ceil(view.width*ratio);canvas.height=Math.ceil(view.height*ratio);canvas.style.width=view.width+'px';canvas.style.height=view.height+'px';busy=p.render({canvas,viewport:view,transform:ratio===1?null:[ratio,0,0,ratio,0,0]});await busy.promise;if(gen!==serial)return;status.textContent='';window.scrollTo(0,0);post({type:'page',page,total:pdf.numPages});}catch(e){if(gen===serial){status.textContent='Page could not render.';post({type:'error',message:String(e.message||e)})}}}
window.oasisGo=n=>{if(pdf){page=Math.max(1,Math.min(pdf.numPages,Math.round(n)));draw()}};
window.oasisZoom=n=>{if(pdf){zoom=Math.max(1,Math.min(2.5,n));draw()}};
try{const workerUrl=URL.createObjectURL(new Blob([${quote(worker)}],{type:'text/javascript'}));const lib=await import(URL.createObjectURL(new Blob([${quote(core)}],{type:'text/javascript'})));lib.GlobalWorkerOptions.workerSrc=workerUrl;try{globalThis.pdfjsWorker=await import(workerUrl)}catch{};const bytes=new Uint8Array(${size});let offset=0;window.oasisFeed=async(chunk,last)=>{try{const bin=atob(chunk);if(offset+bin.length>bytes.length)throw Error('Invalid PDF block');for(let i=0;i<bin.length;i++)bytes[offset++]=bin.charCodeAt(i);if(last){if(offset!==bytes.length)throw Error('Incomplete PDF');pdf=await lib.getDocument({data:bytes,isEvalSupported:false,useSystemFonts:true,enableXfa:false,disableAutoFetch:true}).promise;page=Math.min(page,pdf.numPages);draw();}}catch(e){post({type:'error',message:String(e.message||e)})}};post({type:'ready'});}catch(e){status.textContent='Could not open this PDF.';post({type:'error',message:String(e.message||e)})}
})().catch(e=>window.ReactNativeWebView?.postMessage(JSON.stringify({type:"error",message:String(e)})));
</script></body></html>`;
 return html;
}

export async function sharePublication(item:Item){
 const id=String(item.id||'');if(!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(id))throw Error('This publication does not have a public reading link.');
 const url='https://www.oowbc.com.ng/resources/library/?publication='+encodeURIComponent(id);
 const title=String(item.title||'Oasis Digital Library');
 await Share.share(Platform.OS==='ios'?{message:title,url}:{message:title+'\n'+url});
}
