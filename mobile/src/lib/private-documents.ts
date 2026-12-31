import {Directory,File,Paths} from 'expo-file-system';
import {fetch as expoFetch} from 'expo/fetch';
import {supabase,Item} from './api';
import {SUPABASE_KEY,SUPABASE_URL} from './config';
const cache=()=>new Directory(Paths.cache,'oasis-leadership-temporary');
export function clearPrivateDocuments(){try{const dir=cache();if(dir.exists)dir.delete()}catch{}}
export async function previewLeadershipDocument(doc:Item){
 if(!/^[a-f0-9-]{36}$/i.test(String(doc.id))||!Number.isInteger(doc.file_size)||doc.file_size<1||doc.file_size>6291456)throw Error('Invalid private document.');
 const {data:{session}}=await supabase.auth.getSession();if(!session)throw Error('Sign in again.');
 const extension=String(doc.filename||'').match(/\.(pdf|docx|xlsx|pptx|txt)$/i)?.[1]?.toLowerCase();if(!extension)throw Error('Unsupported document format.');
 const types:Record<string,string>={pdf:'application/pdf',docx:'application/vnd.openxmlformats-officedocument.wordprocessingml.document',xlsx:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',pptx:'application/vnd.openxmlformats-officedocument.presentationml.presentation',txt:'text/plain'};
 const r=await expoFetch(SUPABASE_URL+'/storage/v1/object/authenticated/leadership-documents/'+doc.id,{headers:{apikey:SUPABASE_KEY,Authorization:'Bearer '+session.access_token}});if(!r.ok)throw Error('Access to this private document is no longer available.');
 const bytes=await r.bytes();if(bytes.length!==doc.file_size||bytes.length>6291456)throw Error('The document download is incomplete.');
 clearPrivateDocuments();const dir=cache();dir.create({intermediates:true,idempotent:true});const f=new File(dir,'leadership-document.'+extension);
 try{await f.write(bytes);if(!await f.canPreview({mimeType:types[extension]}))throw Error('Install a compatible document viewer to open this file.');await f.preview({title:String(doc.title),mimeType:types[extension]});}catch(e){try{if(f.exists)f.delete()}catch{}throw e}
 // Private documents do not appear in the offline library; remove temporary copies after viewing.
 setTimeout(()=>{try{if(f.exists)f.delete()}catch{}},5*60*1000);
}
