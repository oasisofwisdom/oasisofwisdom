import {SITE} from './config';
export type DeepKind='audio'|'video'|'devotional'|'bible'|'event'|'pdf';
export function appLink(kind:DeepKind,params:Record<string,string|number>){const q=new URLSearchParams({kind});Object.entries(params).forEach(([k,v])=>q.set(k,String(v)));return SITE+'/app/open?'+q.toString()}

/** Use the image-rich public preview when available; never strand a fresh or offline share. */
export async function previewLink(kind:DeepKind,params:Record<string,string|number>){const fallback=appLink(kind,params);if(kind==='bible')return fallback;const id=String(kind==='event'?params.slug:kind==='devotional'?params.day:params.id);if(!/^[A-Za-z0-9_-]{1,240}$/.test(id))return fallback;const url=SITE+'/share/'+kind+'/'+encodeURIComponent(id)+'/';const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),1800);try{const res=await fetch(url,{method:'HEAD',signal:controller.signal});return res.ok?url:fallback}catch{return fallback}finally{clearTimeout(timer)}}
