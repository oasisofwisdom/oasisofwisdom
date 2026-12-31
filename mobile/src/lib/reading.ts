import {useCallback,useEffect,useRef,useState} from 'react';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {devotional,library,rpc} from './api';
export type Progress={page:number;total:number;updated:number};
type Reading={dev:Record<string,boolean>;pdf:Record<string,Progress>;interest:Record<string,boolean>};
const empty=():Reading=>({dev:{},pdf:{},interest:{}});
export function useReading(scope:string){
 const [entry,setEntry]=useState<{scope:string;data:Reading}>({scope:'',data:empty()}),ref=useRef(entry),queue=useRef(Promise.resolve());
 const key='oasis-reading-v2:'+scope;
 const put=useCallback((data:Reading)=>{ref.current={scope,data};setEntry(ref.current);queue.current=queue.current.catch(()=>{}).then(()=>AsyncStorage.setItem(key,JSON.stringify(data)))},[key,scope]);
 useEffect(()=>{let live=true;ref.current={scope,data:empty()};(async()=>{let saved=empty();try{saved={...saved,...JSON.parse(await AsyncStorage.getItem(key)||'{}')}}catch{}if(!live)return;if(scope==='guest'){put(saved);return;}ref.current={scope,data:saved};
 const [d,l,interest]=await Promise.race([Promise.all([devotional('member').catch(()=>null),library('saved').catch(()=>null),rpc('oasis_event_interest',{action:"list",payload:{}}).catch(()=>null)]),new Promise<any[]>(r=>setTimeout(()=>r([null,null,null]),5000))]);if(!live)return;
 const next={...ref.current.data,dev:{...ref.current.data.dev},pdf:{...ref.current.data.pdf},interest:interest||ref.current.data.interest};
 for(const x of d?.items||[])if(x.read_at)next.dev[x.id]=true;
 for(const x of Array.isArray(l)?l:[]){if(!x.last_page)continue;const updated=Date.parse(x.updated_at)||0;if(!next.pdf[x.id]||updated>next.pdf[x.id].updated)next.pdf[x.id]={page:x.last_page,total:x.page_count||0,updated}}
 put(next);
 })();return()=>{live=false}},[scope,key,put]);
 const markDev=useCallback(async(id:string)=>{if(!id)return;put({...ref.current.data,dev:{...ref.current.data.dev,[id]:true}});if(scope!=='guest')await devotional('read',{id})},[scope,put]);
 const markPdf=useCallback((id:string,page:number,total:number)=>{const prior=ref.current.data.pdf[id];if(prior?.page===page&&prior.total===total)return;const p={page,total,updated:Date.now()};put({...ref.current.data,pdf:{...ref.current.data.pdf,[id]:p}});if(scope!=='guest')void library('progress',{id,page,state:page===total?'completed':'reading'}).catch(()=>{})},[scope,put]);
 const toggleInterest=useCallback(async(id:string)=>{const interested=!ref.current.data.interest[id];if(scope!=='guest')await rpc('oasis_event_interest',{action:'set',payload:{slug:id,interested}});put({...ref.current.data,interest:{...ref.current.data.interest,[id]:interested}})},[scope,put]);
 return {reading:entry.scope===scope?entry.data:empty(),readingReady:entry.scope===scope,markDev,markPdf,toggleInterest};
}
