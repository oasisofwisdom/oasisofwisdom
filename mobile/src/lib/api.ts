import 'react-native-url-polyfill/auto';
import Constants from 'expo-constants';
import {createClient} from '@supabase/supabase-js';
import * as SecureStore from 'expo-secure-store';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {AppState, Platform} from 'react-native';
import {SUPABASE_KEY,SUPABASE_URL,SITE} from './config';

const secure = {
  async getItem(key:string) {
    const n = Number(await SecureStore.getItemAsync(key+'.count')||0);
    if (n < 1 || n > 100) return null;
    const values=await Promise.all(Array.from({length:n},(_,i)=>SecureStore.getItemAsync(key+'.'+i)));
    return values.some(v=>v===null)?null:values.join('');
  },
  async setItem(key:string,value:string) {
    await this.removeItem(key);
    const pieces=value.match(/[\s\S]{1,1500}/g)||[''];
    await Promise.all(pieces.map((p,i)=>SecureStore.setItemAsync(key+'.'+i,p)));
    await SecureStore.setItemAsync(key+'.count',String(pieces.length));
  },
  async removeItem(key:string) {
    const n=Math.min(100,Number(await SecureStore.getItemAsync(key+'.count')||0));
    await SecureStore.deleteItemAsync(key+'.count');
    await Promise.all(Array.from({length:n},(_,i)=>SecureStore.deleteItemAsync(key+'.'+i)));
  }
};
// Unsigned cloud simulator has no keychain entitlement. Never persist its auth tokens.
export const simulatorPreview=Platform.OS==='ios'&&Constants.expoConfig?.extra?.simulatorPreview===true;
export const supabase=createClient(SUPABASE_URL,SUPABASE_KEY,{
  auth:{storage:Platform.OS==='web'?AsyncStorage:simulatorPreview?undefined:secure,autoRefreshToken:true,persistSession:Platform.OS!=='web'&&!simulatorPreview,detectSessionInUrl:false}
});
if(Platform.OS!=='web') AppState.addEventListener('change',s=>{if(s==='active')supabase.auth.startAutoRefresh();else supabase.auth.stopAutoRefresh()});
export async function rpc(name:string,args:Record<string,unknown>={}) {
  const {data,error}=await supabase.rpc(name,args);if(error)throw new Error(error.message);return data;
}
export const ops=(action:string,payload={})=>rpc('oasis_operations',{action,payload});
export const connect=(action:string,payload={})=>rpc('oasis_connect',{action,payload});
export const devotional=(action:string,p_data={})=>rpc('oasis_devotional',{p_action:action,p_data});
export const library=(action:string,p_data={})=>rpc('oasis_library',{p_action:action,p_data});
export const day=()=>{const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());return ['year','month','day'].map(x=>parts.find(p=>p.type===x)?.value).join('-')};
export const validVideo=(s:unknown):s is string=>typeof s==='string'&&/^[\w-]{11}$/.test(s);
export const https=(s:unknown):s is string=>typeof s==='string'&&/^https:\/\//i.test(s);
export type Item=Record<string,any>;
/** Keep YouTube's RSS-generated podcast copies out of the recording catalogue. */
export function cleanMediaCatalogue(media:Item){
 const excluded=new Set((Array.isArray(media.podcast_video_ids)?media.podcast_video_ids:[]).filter(validVideo));
 return {...media,
  videos:(Array.isArray(media.videos)?media.videos:[]).filter((v:Item)=>validVideo(v.videoId)&&!excluded.has(v.videoId)),
  podcast_episodes:(Array.isArray(media.podcast_episodes)?media.podcast_episodes:[]).filter((v:Item)=>https(v.audio)).map((v:Item)=>excluded.has(v.youtubeId)?{...v,youtubeId:undefined}:v)
 };
}
async function allPublished(){const rows:Item[]=[];for(let offset=0;;offset+=500){const result=await supabase.from('content').select('kind,slug,title,description,payload,updated_at').eq('published',true).order('kind').order('slug').range(offset,offset+499);if(result.error)return {data:null,error:result.error};rows.push(...(result.data||[]));if((result.data||[]).length<500)return {data:rows,error:null}}}
export function managedMedia(media:Item,rows:Item[]){const apply=(list:Item[],type:string)=>list.map(x=>{const r=rows.find(r=>r.kind==='media-override'&&r.source_type===type&&String(r.source_id)===String(type==='video'?x.videoId:x.id));return r?{...x,title:r.display_title||x.title,managed_artwork:typeof r.image==='string'&&r.image.startsWith('/')&&!r.image.startsWith('//')?SITE+r.image:r.image,managed_featured:r.featured===true,managed_hidden:r.hidden===true,category:r.category||x.category}:x}).filter(x=>!x.managed_hidden).sort((a,b)=>Number(!!b.managed_featured)-Number(!!a.managed_featured));return {...media,videos:apply(media.videos||[],'video'),podcast_episodes:apply(media.podcast_episodes||[],'audio')}}
export async function getPublished() {
 const [content,media,dev,lib,ended]=await Promise.all([
   allPublished(),
   supabase.from('oasis_media_status').select('live,videos,podcast_episodes,podcast_artwork,podcast_video_ids,video_checked_at,podcast_checked_at').eq('id',true).maybeSingle(),
   rpc('oasis_devotional_catalog',{p_day:null,p_before:null,p_query:''}).then(data=>({data,error:null})).catch(error=>({data:null,error})),
   rpc('oasis_library_catalog').then(data=>({data,error:null})).catch(error=>({data:null,error})),
   rpc('oasis_calendar_ended_slugs').then(data=>({data,error:null})).catch(error=>({data:null,error}))
 ]);
 return {content,media:media.data?{...media,data:cleanMediaCatalogue(media.data)}:media,dev,lib,ended};
}
export async function count(kind:string,page:string,item='') {
 try { await fetch(SUPABASE_URL+'/rest/v1/rpc/oasis_analytics_count',{method:'POST',headers:{apikey:SUPABASE_KEY,'Content-Type':'application/json'},body:JSON.stringify({p_kind:kind,p_page:page,p_item:item,p_device:'mobile',p_source:'direct'})}); }catch{}
}
export async function mediaCount(kind:string,item:string,seconds=0) {
 try {await fetch(SUPABASE_URL+'/rest/v1/rpc/oasis_media_activity',{method:'POST',headers:{apikey:SUPABASE_KEY,'Content-Type':'application/json'},body:JSON.stringify({p_kind:kind,p_item:item,p_seconds:Math.floor(seconds)})});}catch{}
}
export async function publicCount(name:string,args:Record<string,unknown>) {
 try{await fetch(SUPABASE_URL+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:SUPABASE_KEY,'Content-Type':'application/json'},body:JSON.stringify(args)})}catch{}
}
