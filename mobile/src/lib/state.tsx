import React,{createContext,useContext,useEffect,useRef,useState} from 'react';
import {AppState, Alert,Platform} from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {useAudioPlayer,useAudioPlayerStatus,setAudioModeAsync} from 'expo-audio';
import {File,Paths} from 'expo-file-system';
import {supabase,ops,connect,rpc,getPublished,Item,https,mediaCount,count,day} from './api';
import {openPDF} from './publications';
import {unregisterNativePush} from './phone-alerts';
import {ownPortrait} from './portraits';
import {artworkFor} from './sermons';
import {useReading,Progress} from './reading';
import {usePlayed} from './history';
import {positionKey,resumePosition,retrievePosition,storePosition} from './playback';
type PublicData={content:Item[];media:Item;dev:Item;lib:Item[]};
type Download={id:string;title:string;kind:'audio'|'pdf'|'devotional';uri?:string;item:Item};
const empty:PublicData={content:[],media:{},dev:{},lib:[]};
const Context=createContext<any>(null);
export function useOasis(){return useContext(Context) as {data:PublicData;refresh:()=>Promise<void>;loading:boolean;status:string;account:Item|null;needsAccount:boolean;authReady:boolean;portrait:string|null;portraitMeta:Item|null;refreshPortrait:()=>Promise<void>;home:Item|null;inbox:Item[];programmes:Item[];activity:Item|null;bbc:Item[];authError:string;mfa:string|null;authBusy:boolean;login:(e:string,p:string)=>Promise<void>;verify:(c:string)=>Promise<void>;logout:()=>Promise<void>;refreshMember:()=>Promise<void>;downloads:Download[];saveOffline:(kind:Download['kind'],item:Item)=>Promise<void>;removeDownload:(id:string)=>Promise<void>;track:Item|null;player:ReturnType<typeof useAudioPlayer>;audio:ReturnType<typeof useAudioPlayerStatus>;play:(item:Item,uri?:string)=>Promise<void>;stop:()=>void;today:string;now:Date;played:Record<string,boolean>;markPlayed:(kind:'audio'|'video',id:string)=>void;reading:{dev:Record<string,boolean>;pdf:Record<string,Progress>;interest:Record<string,boolean>};readingReady:boolean;markDev:(id:string)=>Promise<void>;markPdf:(id:string,page:number,total:number)=>void;toggleInterest:(id:string)=>Promise<void>;analytics:boolean;setAnalytics:(x:boolean)=>void}}
export function OasisProvider({children}:{children:React.ReactNode}){
 const [data,setData]=useState(empty),[loading,setLoading]=useState(true),[status,setStatus]=useState('');
 const [account,setAccount]=useState<Item|null>(null),[home,setHome]=useState<Item|null>(null),[inbox,setInbox]=useState<Item[]>([]),[programmes,setProgrammes]=useState<Item[]>([]),[activity,setActivity]=useState<Item|null>(null),[bbc,setBbc]=useState<Item[]>([]);
 const [needsAccount,setNeedsAccount]=useState(false),[authReady,setAuthReady]=useState(false),[portrait,setPortrait]=useState<string|null>(null),[portraitMeta,setPortraitMeta]=useState<Item|null>(null);
 const [authError,setAuthError]=useState(''),[mfa,setMfa]=useState<string|null>(null),[authBusy,setAuthBusy]=useState(false);
 const [downloads,setDownloads]=useState<Download[]>([]),[track,setTrack]=useState<Item|null>(null),[now,setNow]=useState(new Date()),[analytics,setAnalyticsState]=useState(true);
 const dataRef=useRef(empty),downloadRef=useRef<Download[]>([]),generation=useRef(0),authInFlight=useRef(false),refreshing=useRef(false);
 const player=useAudioPlayer(null,{updateInterval:1000}),audio=useAudioPlayerStatus(player);
 const analyticsRef=useRef(true),tracked=useRef(false);
 const playRequest=useRef(0),activePosition=useRef<{key:string;id:string;ready:boolean;last:number;finished:boolean}|null>(null),positionWrites=useRef(Promise.resolve());
 const readingState=useReading(String(account?.user_id||'guest'));
 const {played,markPlayed}=usePlayed(String(account?.user_id||'guest'));
 function setAnalytics(x:boolean){analyticsRef.current=x;setAnalyticsState(x);void AsyncStorage.setItem('oasis-analytics',String(x))}
 async function refresh(){
  if(refreshing.current)return;refreshing.current=true;setLoading(true);
  try{
   const r=await getPublished(),old=dataRef.current;
   const next={content:r.content.error?old.content:(r.content.data||[]).map(x=>({...x,...x.payload})),media:r.media.error?old.media:(r.media.data||{}),dev:r.dev.error?old.dev:(r.dev.data||{}),lib:r.lib.error?old.lib:(r.lib.data||[])};
   dataRef.current=next;setData(next);setStatus(Object.values(r).some(x=>x.error)?'Some sections could not refresh. Showing last available content.':'');
   await AsyncStorage.setItem('oasis-public-v1',JSON.stringify(next));
  }catch{setStatus('Offline or connection unavailable. Showing last available content.')}finally{refreshing.current=false;setLoading(false)}
 }
 function clearMember(){setNeedsAccount(false);setPortrait(null);setPortraitMeta(null);setAccount(null);setHome(null);setInbox([]);setProgrammes([]);setActivity(null);setBbc([]);setMfa(null)}
 async function refreshPortrait(){const version=generation.current;try{const p=await ownPortrait();if(version===generation.current){setPortraitMeta(p.info);setPortrait(p.uri)}}catch{}}
 async function refreshMember(){
  if(authInFlight.current)return;authInFlight.current=true;const run=++generation.current;setAuthBusy(true);setAuthError('');
  try{
   const session=(await supabase.auth.getSession()).data.session;if(!session){clearMember();return}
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
   if(run!==generation.current)return;setNeedsAccount(false);setAccount({...a.account,user_id:session.user.id});setHome(h);setProgrammes(Array.isArray(p)?p:[]);if(n)setInbox(n.items||[]);setActivity(act);setBbc(Array.isArray(b)?b:[]);setMfa(null);void refreshPortrait();
  }catch(e:any){if(run===generation.current){clearMember();setAuthError(e.message||'Account unavailable.')}}finally{authInFlight.current=false;setAuthBusy(false);setAuthReady(true)}
 }
 async function login(email:string,password:string){setAuthBusy(true);setAuthError('');const {error}=await supabase.auth.signInWithPassword({email:email.trim(),password});setAuthBusy(false);if(error){setAuthError(error.message);return;}await refreshMember()}
 async function verify(code:string){if(!mfa)return;setAuthBusy(true);try{const {error}=await supabase.auth.mfa.challengeAndVerify({factorId:mfa,code:code.trim()});if(error)throw error;await refreshMember()}catch(e:any){setAuthError(e.message)}finally{setAuthBusy(false)}}
 async function logout(){if(account?.user_id)await unregisterNativePush(account.user_id).catch(()=>{});generation.current++;clearMember();setAuthError('');await supabase.auth.signOut({scope:'local'})}
 useEffect(()=>{
  let active=true;
  (async()=>{try{const [c,d,a]=await Promise.all([AsyncStorage.getItem('oasis-public-v1'),AsyncStorage.getItem('oasis-downloads-v1'),AsyncStorage.getItem('oasis-analytics')]);if(!active)return;if(c){dataRef.current=JSON.parse(c);setData(dataRef.current)}if(d){downloadRef.current=JSON.parse(d);setDownloads(downloadRef.current)}if(a==='false'){setAnalyticsState(false);analyticsRef.current=false}}catch{}if(active){void refresh();void refreshMember()}})();
  const timer=setInterval(()=>{setNow(new Date());if(AppState.currentState==='active'){void refresh();if(account)void refreshMember()}},60000);
  const sub=AppState.addEventListener('change',s=>{if(s==='active'){setNow(new Date());void refresh();void refreshMember()}});
  const {data:{subscription}}=supabase.auth.onAuthStateChange((event)=>{if(event==='SIGNED_OUT'){generation.current++;clearMember()}});
  return()=>{active=false;clearInterval(timer);sub.remove();subscription.unsubscribe()}
 },[account?.user_id]);
 useEffect(()=>{void setAudioModeAsync({playsInSilentMode:true,shouldPlayInBackground:true,interruptionMode:'doNotMix'}).catch(()=>{})},[]);
 useEffect(()=>{if(track&&audio.playing&&activePosition.current?.ready&&!tracked.current){tracked.current=true;markPlayed('audio',String(track.id));if(analyticsRef.current)void count('podcast_play','media',String(track.id))}},[audio.playing,track,markPlayed]);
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
  await positionWrites.current.catch(()=>{});const saved=resumePosition(await retrievePosition(key),player.duration);if(request!==playRequest.current)return;await player.seekTo(saved);if(request!==playRequest.current)return;activePosition.current={key,id,ready:true,last:saved,finished:false};player.setActiveForLockScreen(true,{title:item.title,artist:'Oasis of Wisdom Bible Church',albumTitle:'Oasis Sermons',artworkUrl:artworkFor(item,data.media,'audio')});player.play();
 }
 function stop(){++playRequest.current;savePosition(true);activePosition.current=null;player.pause();player.setActiveForLockScreen(false);setTrack(null)}
 async function saveOffline(kind:Download['kind'],item:Item){
  const id=String(item.id||item.publish_day||'');if(!/^[\w-]{1,100}$/.test(id))throw new Error('Invalid publication.');
  if(downloadRef.current.some(x=>x.id===id&&x.kind===kind))return;
  if(Platform.OS==='web'&&kind!=='devotional')throw new Error('File downloads are available in the installed app.');
  let uri:string|undefined;
  if(kind==='pdf'){uri=(await openPDF(item,undefined,true)).uri;}else if(kind==='audio'){
   const url=item.audio;
   if(!https(url))throw new Error('Download is unavailable.');
   const file=new File(Paths.document,'oasis-'+id+'.mp3');
   try{const result=await File.downloadFileAsync(url,file,{idempotent:true});if(!result.exists||!result.size)throw new Error('The download was empty.');uri=result.uri;}catch(e){if(file.exists)file.delete();throw e}
  }
  const next=[{id,kind,title:String(item.title||'Devotional'),uri,item},...downloadRef.current];downloadRef.current=next;setDownloads(next);await AsyncStorage.setItem('oasis-downloads-v1',JSON.stringify(next));
 }
 async function removeDownload(id:string){const d=downloadRef.current.find(x=>x.id===id);if(d?.uri){try{const f=new File(d.uri);if(f.exists)f.delete()}catch{}}const next=downloadRef.current.filter(x=>x.id!==id);downloadRef.current=next;setDownloads(next);await AsyncStorage.setItem('oasis-downloads-v1',JSON.stringify(next))}
 return <Context.Provider value={{data,refresh,loading,status,account,needsAccount,authReady,portrait,portraitMeta,refreshPortrait,home,inbox,programmes,activity,bbc,authError,mfa,authBusy,login,verify,logout,refreshMember,downloads,saveOffline,removeDownload,track,player,audio,play,stop,now,today:day(),played,markPlayed,...readingState,analytics,setAnalytics}}>{children}</Context.Provider>
}
