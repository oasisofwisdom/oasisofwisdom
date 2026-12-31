import {Asset} from 'expo-asset';
import {File,Paths} from 'expo-file-system';
import {SUPABASE_URL,SUPABASE_KEY,SITE} from './config';
import type {Item} from './api';
export async function openPDF(item:Item,offlineUri?:string,persistent=false){
 const id=String(item.id||'');if(!/^[\w-]{1,100}$/.test(id))throw new Error('Invalid publication.');
 if(offlineUri){const f=new File(offlineUri);if(f.exists&&f.size>0)return f}
 const file=new File(persistent?Paths.document:Paths.cache,'oasis-'+id+'.pdf');
 if(file.exists&&file.size>0){if((await file.slice(0,5).text()).startsWith('%PDF-'))return file;file.delete()}
 const urls=[{url:SUPABASE_URL+'/functions/v1/oasis-library-pdf?id='+encodeURIComponent(id),headers:{apikey:SUPABASE_KEY,Origin:SITE}}];
 if(item.drive_id==='1AevoFh28GBa5VRWdwWfPw1YVa9g4h4ij')urls.push({url:SITE+'/assets/publications/510-prophetic-prayer-points.pdf',headers:{} as any});
 for(const {url,headers} of urls){try{const f=await File.downloadFileAsync(url,file,{headers,idempotent:true});if(!f.exists||!f.size||!(await f.slice(0,5).text()).startsWith('%PDF-'))throw new Error('Invalid PDF');return f}catch{if(file.exists)file.delete()}}
 throw new Error('The PDF could not load. Check your connection, then retry.');
}
async function script(module:number){const asset=Asset.fromModule(module);await asset.downloadAsync();if(!asset.localUri)throw new Error('The bundled reader was unavailable.');return new File(asset.localUri).text()}
let readerScripts:Promise<string[]>|undefined;
export async function makePDFViewer(_item:Item,pdf:File,page:number){
 readerScripts ||= Promise.all([script(require('../../assets/reader/pdf.min.txt')),script(require('../../assets/reader/pdf.worker.min.txt'))]).catch(e=>{readerScripts=undefined;throw e});
 const [core,worker]=await readerScripts;
 if((pdf.size||0)>45*1024*1024)throw new Error('This PDF is too large for the in-app reader. Download it for sharing instead.');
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
