import {prepareEngagement,recordEngagement} from './engagement';
import {setJournalIdentity,listJournal} from './journal';
import React,{createContext,useContext,useEffect,useRef,useState} from 'react';
import {AppState, Alert,Platform} from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import * as SecureStore from 'expo-secure-store';
import {useAudioPlayer,useAudioPlayerStatus,setAudioModeAsync} from 'expo-audio';
import {File,Paths} from 'expo-file-system';
import {supabase,ops,connect,rpc,getPublished,Item,https,cleanMediaCatalogue,managedMedia,mediaCount,count,day} from './api';
import {openPDF} from './publications';
import {unregisterNativePush} from './phone-alerts';
import {ownPortrait} from './portraits';
import {artworkFor} from './sermons';
import {useReading,Progress} from './reading';
import {usePlayed} from './history';
import {positionKey,resumePosition,retrievePosition,storePosition} from './playback';
const memberCacheKey='oasis-member-offline-v1';
const memberStorage=Platform.OS==='web'?AsyncStorage:{getItem:SecureStore.getItemAsync,setItem:SecureStore.setItemAsync,removeItem:SecureStore.deleteItemAsync};
type OfflineMember={account:Item;profile:Item|null};
async function readMemberCache():Promise<OfflineMember|null>{try{const v=JSON.parse(await memberStorage.getItem(memberCacheKey)||'null');return v?.account?.user_id?v:null}catch{return null}}
async function saveMemberCache(account:Item,profile:Item|null){const safe={account:{user_id:account.user_id,display_name:account.display_name,state:account.state,profile_reviewed_at:account.profile_reviewed_at},profile:profile?{full_name:profile.full_name,membership_number:profile.membership_number}:null};await memberStorage.setItem(memberCacheKey,JSON.stringify(safe))}
type PublicData={content:Item[];media:Item;mediaRaw?:Item;dev:Item;lib:Item[];ended?:string[]};
type Download={id:string;title:string;kind:'audio'|'pdf'|'devotional';uri?:string;missing?:boolean;item:Item};
const DOWNLOAD_KEY='oasis-downloads-v1';
const downloadBackup=()=>new File(Paths.document,'oasis-download-index-v1.json');
function documentDownload(d:Download){if(Platform.OS==='web'||d.kind==='devotional')return undefined;return new File(Paths.document,'oasis-'+d.id+(d.kind==='audio'?'.mp3':'.pdf'))}
function reconcileDownload(d:Download):Download{if(d.kind==='devotional')return {...d,missing:false};try{const file=documentDownload(d);if(file?.exists&&file.size>0)return {...d,uri:file.uri,missing:false};if(d.uri){const old=new File(d.uri);if(old.exists&&old.size>0)return {...d,missing:false}}}catch{}return {...d,uri:undefined,missing:true}}
async function restoreDownloads(raw:string|null):Promise<Download[]>{let rows:Download[]|undefined;try{if(raw){const parsed=JSON.parse(raw);if(Array.isArray(parsed))rows=parsed}}catch{}if(!rows&&Platform.OS!=='web')try{const f=downloadBackup();if(f.exists){const parsed=JSON.parse(await f.text());if(Array.isArray(parsed))rows=parsed}}catch{}return (rows||[]).filter(d=>d&&/^[\w-]{1,100}$/.test(d.id)&&['audio','pdf','devotional'].includes(d.kind)&&d.item).map(reconcileDownload)}
async function persistDownloads(rows:Download[]){const text=JSON.stringify(rows);await AsyncStorage.setItem(DOWNLOAD_KEY,text);if(Platform.OS!=='web')await downloadBackup().write(text).catch(()=>{})}
const empty:PublicData={content:[],media:{},dev:{},lib:[],ended:[]};
const Context=createContext<any>(null);
export function useOasis(){return useContext(Context) as {data:PublicData;refresh:()=>Promise<void>;loading:boolean;status:string;account:Item|null;needsAccount:boolean;authReady:boolean;offlineAccount:boolean;portrait:string|null;portraitMeta:Item|null;refreshPortrait:()=>Promise<void>;home:Item|null;inbox:Item[];programmes:Item[];activity:Item|null;bbc:Item[];authError:string;mfa:string|null;authBusy:boolean;login:(e:string,p:string)=>Promise<void>;verify:(c:string)=>Promise<void>;logout:()=>Promise<void>;refreshMember:()=>Promise<void>;downloads:Download[];saveOffline:(kind:Download['kind'],item:Item)=>Promise<void>;removeDownload:(id:string)=>Promise<void>;track:Item|null;player:ReturnType<typeof useAudioPlayer>;audio:ReturnType<typeof useAudioPlayerStatus>;play:(item:Item,uri?:string)=>Promise<void>;stop:()=>void;today:string;now:Date;played:Record<string,boolean>;markPlayed:(kind:'audio'|'video',id:string)=>void;reading:{dev:Record<string,boolean>;pdf:Record<string,Progress>;interest:Record<string,boolean>};readingReady:boolean;markDev:(id:string)=>Promise<void>;markPdf:(id:string,page:number,total:number)=>void;toggleInterest:(id:string)=>Promise<void>;analytics:boolean;setAnalytics:(x:boolean)=>void}}
export function OasisProvider({children}:{children:React.ReactNode}){
 const [data,setData]=useState(empty),[loading,setLoading]=useState(true),[status,setStatus]=useState('');
 const [account,setAccount]=useState<Item|null>(null),[home,setHome]=useState<Item|null>(null),[inbox,setInbox]=useState<Item[]>([]),[programmes,setProgrammes]=useState<Item[]>([]),[activity,setActivity]=useState<Item|null>(null),[bbc,setBbc]=useState<Item[]>([]);
 const [needsAccount,setNeedsAccount]=useState(false),[authReady,setAuthReady]=useState(false),[offlineAccount,setOfflineAccount]=useState(false),[portrait,setPortrait]=useState<string|null>(null),[portraitMeta,setPortraitMeta]=useState<Item|null>(null);
 const [authError,setAuthError]=useState(''),[mfa,setMfa]=useState<string|null>(null),[authBusy,setAuthBusy]=useState(false);
 const [downloads,setDownloads]=useState<Download[]>([]),[track,setTrack]=useState<Item|null>(null),[now,setNow]=useState(new Date()),[analytics,setAnalyticsState]=useState(false);
 const dataRef=useRef(empty),downloadRef=useRef<Download[]>([]),generation=useRef(0),authInFlight=useRef(false),refreshing=useRef(false),cachedMember=useRef<OfflineMember|null>(null),restored=useRef(false);
 const player=useAudioPlayer(null,{updateInterval:1000}),audio=useAudioPlayerStatus(player);
 const analyticsRef=useRef(false),tracked=useRef(false);
 const playRequest=useRef(0),activePosition=useRef<{key:string;id:string;ready:boolean;last:number;finished:boolean}|null>(null),positionWrites=useRef(Promise.resolve());
 const readingState=useReading(String(account?.user_id||'guest'));
 const {played,markPlayed}=usePlayed(String(account?.user_id||'guest'));
 function setAnalytics(x:boolean){analyticsRef.current=x;setAnalyticsState(x);void AsyncStorage.setItem('oasis-analytics',String(x))}
 async function refresh(){
  if(refreshing.current)return;refreshing.current=true;setLoading(true);
  try{
   const r=await getPublished(),old=dataRef.current;
   const content=r.content.error?old.content:(r.content.data||[]).map(x=>({...x,...x.payload}));const mediaRaw=r.media.error?(old.mediaRaw||old.media):cleanMediaCatalogue(r.media.data||{});const next={content,mediaRaw,media:managedMedia(mediaRaw,content),dev:r.dev.error?old.dev:(r.dev.data||{}),lib:r.lib.error?old.lib:(r.lib.data||[]),ended:r.ended.error?old.ended:Array.isArray(r.ended.data)?r.ended.data:[]};
   dataRef.current=next;setData(next);setStatus(Object.values(r).some(x=>x.error)?'Some sections could not refresh. Showing last available content.':'');
   await AsyncStorage.setItem('oasis-public-v1',JSON.stringify(next));
  }catch{setStatus('Offline or connection unavailable. Showing last available content.')}finally{refreshing.current=false;setLoading(false)}
 }
 function clearMember(){void prepareEngagement();setJournalIdentity();cachedMember.current=null;setOfflineAccount(false);void memberStorage.removeItem(memberCacheKey).catch(()=>{});setNeedsAccount(false);setPortrait(null);setPortraitMeta(null);setAccount(null);setHome(null);setInbox([]);setProgrammes([]);setActivity(null);setBbc([]);setMfa(null)}
 async function refreshPortrait(){const version=generation.current;try{const p=await ownPortrait();if(version===generation.current){setPortraitMeta(p.info);setPortrait(p.uri)}}catch{}}
 function showCachedMember(){const c=cachedMember.current;if(!c)return false;void prepareEngagement();setJournalIdentity(c.account.user_id,true);setAccount(c.account);setHome(h=>h||{profile:c.profile});setOfflineAccount(true);setAuthError('');return true}
 async function refreshMember(){
  if(authInFlight.current){return}authInFlight.current=true;const run=++generation.current;setAuthBusy(true);setAuthError('');
  try{
   const result=await supabase.auth.getSession();const session=result.data.session;
   if(result.error)throw result.error;
   if(!session){clearMember();return}
   if(cachedMember.current?.account.user_id!==session.user.id&&cachedMember.current)clearMember();
   const factors=await supabase.auth.mfa.getAuthenticatorAssuranceLevel();if(factors.error)throw factors.error;
   if(factors.data.nextLevel==='aal2'&&factors.data.currentLevel!=='aal2'){
    const f=await supabase.auth.mfa.listFactors();if(f.error)throw f.error;clearMember();setMfa(f.data.totp.find(x=>x.status==='verified')?.id||null);setAuthError('Enter your authenticator code to continue.');return
   }
   const recovery=await rpc('oasis_mfa_recovery_context');
   if(recovery?.needs_enrollment||(recovery?.protected&&!recovery?.factors)){clearMember();throw new Error('Complete the required authenticator setup on the secure My Oasis website first.')}
   const a=await ops('account');if(run!==generation.current)return;
   if(!a?.account){clearMember();setNeedsAccount(true);return}
   const [h,p,n,act,b,ctx]=await Promise.all([ops('portal_home'),ops('portal_programmes').catch(()=>[]),connect('inbox').catch(()=>null),rpc('oasis_member_activity').catch(()=>null),rpc('oasis_bbc_rounds').catch(()=>[]),rpc('oasis_profile_context').catch(()=>null)]);
   if(h?.profile&&ctx?.extras)h.profile={...h.profile,...ctx.extras};
   if(run!==generation.current)return;setNeedsAccount(false);const verified={...a.account,user_id:session.user.id};void prepareEngagement(verified.user_id);setJournalIdentity(verified.user_id,false);void listJournal().catch(()=>{});setAccount(verified);setOfflineAccount(false);setHome(h);cachedMember.current={account:verified,profile:h?.profile||null};void saveMemberCache(verified,h?.profile||null).catch(()=>{});setProgrammes(Array.isArray(p)?p:[]);if(n)setInbox(n.items||[]);setActivity(act);setBbc(Array.isArray(b)?b:[]);setMfa(null);void refreshPortrait();
  }catch(e:any){if(run===generation.current){
   // Fail closed for explicit revocation/auth errors; keep the last verified identity only for connectivity failures.
   const message=String(e?.message||'');const denied=/invalid (jwt|refresh token)|refresh token not found|not authenticated|not authorized|access denied|permission denied|verified portal account required|authenticator|session (expired|not found)|user not found/i.test(message)||[401,403].includes(e?.status);
   if(denied||!showCachedMember()){clearMember();setAuthError(message||'Account unavailable.')}
  }}finally{authInFlight.current=false;setAuthBusy(false);setAuthReady(true)}
 }
 async function login(email:string,password:string){setAuthBusy(true);setAuthError('');const {error}=await supabase.auth.signInWithPassword({email:email.trim(),password});setAuthBusy(false);if(error){setAuthError(error.message);return;}await refreshMember()}
 async function verify(code:string){if(!mfa)return;setAuthBusy(true);try{const {error}=await supabase.auth.mfa.challengeAndVerify({factorId:mfa,code:code.trim()});if(error)throw error;await refreshMember()}catch(e:any){setAuthError(e.message)}finally{setAuthBusy(false)}}
 async function logout(){if(account?.user_id&&offlineAccount)throw Error('Connect to the internet to sign out securely.');if(account?.user_id)await unregisterNativePush(account.user_id).catch(()=>{});generation.current++;clearMember();setAuthError('');await memberStorage.removeItem(memberCacheKey).catch(()=>{});await supabase.auth.signOut({scope:'local'})}
 useEffect(()=>{
  let active=true;
  (async()=>{try{const [c,d,a,m]=await Promise.all([AsyncStorage.getItem('oasis-public-v1'),AsyncStorage.getItem('oasis-downloads-v1'),AsyncStorage.getItem('oasis-analytics'),readMemberCache()]);if(!active)return;if(!restored.current){restored.current=true;if(m){cachedMember.current=m;showCachedMember();setAuthReady(true)}}if(c){const saved=JSON.parse(c);dataRef.current={...saved,media:managedMedia(cleanMediaCatalogue(saved.mediaRaw||saved.media||{}),saved.content||[])};setData(dataRef.current)}const restoredDownloads=await restoreDownloads(d);if(!active)return;downloadRef.current=restoredDownloads;setDownloads(restoredDownloads);void persistDownloads(restoredDownloads).catch(()=>{});setAnalyticsState(a!=='false');analyticsRef.current=a!=='false'}catch{}if(active){void refresh();void refreshMember()}})();
  let publicPollAt=Date.now();const timer=setInterval(()=>{setNow(new Date());if(AppState.currentState==='active'){const now=Date.now();if(now-publicPollAt>=120000){publicPollAt=now;void refresh()}if(cachedMember.current)void refreshMember()}},60000);
  const sub=AppState.addEventListener('change',s=>{if(s==='active'){publicPollAt=Date.now();setNow(new Date());void refresh();void refreshMember()}});
  const {data:{subscription}}=supabase.auth.onAuthStateChange((event)=>{if(event==='SIGNED_OUT'){generation.current++;clearMember()}});
  return()=>{active=false;clearInterval(timer);sub.remove();subscription.unsubscribe()}
 },[]);
 useEffect(()=>{void setAudioModeAsync({playsInSilentMode:true,shouldPlayInBackground:true,interruptionMode:'doNotMix'}).catch(()=>{})},[]);
 useEffect(()=>{if(track&&audio.playing&&activePosition.current?.ready&&!tracked.current){tracked.current=true;markPlayed('audio',String(track.id));recordEngagement('audio',String(track.id));if(analyticsRef.current)void count('podcast_play','media',String(track.id))}},[audio.playing,track,markPlayed]);
 // Refresh only the authenticated inbox while the app is foregrounded. This avoids waiting for a full portal refresh.
 useEffect(()=>{const uid=account?.user_id;if(!uid)return;let active=true,busy=false;const poll=async()=>{if(!active||busy||AppState.currentState!=='active')return;busy=true;try{const n=await connect('inbox');if(active&&n&&Array.isArray(n.items))setInbox(n.items)}catch{}finally{busy=false}};void poll();const t=setInterval(poll,12000),sub=AppState.addEventListener('change',x=>{if(x==='active')void poll()});return()=>{active=false;clearInterval(t);sub.remove()}},[account?.user_id]);
 function savePosition(force=false,completed=false){const p=activePosition.current;if(!p?.ready)return;const seconds=resumePosition(player.currentTime,player.duration,completed);if(completed)p.finished=true;else if(player.playing&&seconds>1)p.finished=false;const value=p.finished?0:seconds;if(!force&&Math.abs(value-p.last)<4&&value!==0)return;if(value===p.last)return;p.last=value;positionWrites.current=positionWrites.current.catch(()=>{}).then(()=>storePosition(p.key,value))}
 useEffect(()=>{const p=activePosition.current;if(!p?.ready||!audio.isLoaded)return;savePosition(!audio.playing||audio.didJustFinish,audio.didJustFinish)},[audio.currentTime,audio.playing,audio.didJustFinish,audio.isLoaded]);
 useEffect(()=>{const sub=AppState.addEventListener('change',x=>{if(x!=='active')savePosition(true)});return()=>sub.remove()},[player]);
 async function play(item:Item,uri?:string){
  const source=uri||downloadRef.current.find(x=>x.kind==='audio'&&x.id===String(item.id))?.uri||item.audio;
  if(!source||(!https(source)&&!source.startsWith('file:')))throw new Error('Audio is not available.');
  const id=String(item.id),scope=String(account?.user_id||'guest'),key=positionKey(scope,id);
  if(activePosition.current?.id===id&&activePosition.current?.key===key&&activePosition.current.ready){if(activePosition.current.finished||player.duration>0&&player.currentTime>=player.duration-.75){await player.seekTo(0);activePosition.current.finished=false;}player.play();return;}
  const request=++playRequest.current;savePosition(true);player.pause();activePosition.current={key,id,ready:false,last:-1,finished:false};tracked.current=false;setTrack(item);player.replace(source);player.setPlaybackRate(1);
  // Wait for the new source to load before seeking. Never play the old recording or apply its position to the new one.
  await new Promise(r=>setTimeout(r,250));const deadline=Date.now()+20000;while(request===playRequest.current&&(!player.isLoaded||!(player.duration>0))&&Date.now()<deadline)await new Promise(r=>setTimeout(r,200));
  if(request!==playRequest.current)return;if(!player.isLoaded||!(player.duration>0)){activePosition.current=null;setTrack(null);throw Error('The audio could not load. Check your connection and try again.')}
  await positionWrites.current.catch(()=>{});const saved=resumePosition(await retrievePosition(key),player.duration);if(request!==playRequest.current)return;await player.seekTo(saved);void AsyncStorage.setItem('oasis-audio-recent:'+scope,id);if(request!==playRequest.current)return;activePosition.current={key,id,ready:true,last:saved,finished:false};player.setActiveForLockScreen(true,{title:item.title,artist:'Oasis of Wisdom Bible Church',albumTitle:'Oasis Sermons',artworkUrl:artworkFor(item,data.media,'audio')});player.play();
 }
 function stop(){++playRequest.current;savePosition(true);activePosition.current=null;player.pause();player.setActiveForLockScreen(false);setTrack(null)}
 async function saveOffline(kind:Download['kind'],item:Item){
  const id=String(item.id||item.publish_day||'');if(!/^[\w-]{1,100}$/.test(id))throw new Error('Invalid publication.');
  const existing=downloadRef.current.find(x=>x.id===id&&x.kind===kind);if(existing&&!reconcileDownload(existing).missing)return;
  if(Platform.OS==='web'&&kind!=='devotional')throw new Error('File downloads are available in the installed app.');
  let uri:string|undefined;
  if(kind==='pdf'){uri=(await openPDF(item,undefined,true)).uri;}else if(kind==='audio'){
   const url=item.audio;
   if(!https(url))throw new Error('Download is unavailable.');
   const file=new File(Paths.document,'oasis-'+id+'.mp3'),tmp=new File(Paths.document,'oasis-'+id+'.mp3.part');
   try{const result=await File.downloadFileAsync(url,tmp,{idempotent:true});if(!result.exists||!result.size)throw new Error('The download was empty.');if(file.exists)file.delete();await result.move(file);uri=file.uri;}finally{const leftover=new File(Paths.document,'oasis-'+id+'.mp3.part');if(leftover.exists)leftover.delete()}
  }
  const next=[{id,kind,title:String(item.title||'Devotional'),uri,item,missing:false},...downloadRef.current.filter(x=>x.id!==id||x.kind!==kind)];await persistDownloads(next);downloadRef.current=next;setDownloads(next);
 }
 async function removeDownload(id:string){const d=downloadRef.current.find(x=>x.id===id);if(d?.uri){try{const f=new File(d.uri);if(f.exists)f.delete()}catch{}}const next=downloadRef.current.filter(x=>x.id!==id);downloadRef.current=next;setDownloads(next);await persistDownloads(next)}
 return <Context.Provider value={{data,refresh,loading,status,account,needsAccount,authReady,portrait,portraitMeta,refreshPortrait,home,inbox,programmes,activity,bbc,authError,mfa,authBusy,offlineAccount,login,verify,logout,refreshMember,downloads,saveOffline,removeDownload,track,player,audio,play,stop,now,today:day(),played,markPlayed,...readingState,analytics,setAnalytics}}>{children}</Context.Provider>
}
