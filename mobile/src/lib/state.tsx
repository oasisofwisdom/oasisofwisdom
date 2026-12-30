import React,{createContext,useContext,useEffect,useRef,useState} from 'react';
import {AppState, Alert,Platform} from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {useAudioPlayer,useAudioPlayerStatus,setAudioModeAsync} from 'expo-audio';
import {File,Paths} from 'expo-file-system';
import {supabase,ops,connect,rpc,getPublished,Item,https,mediaCount,count,day} from './api';
import {SUPABASE_URL,SUPABASE_KEY} from './config';
type PublicData={content:Item[];media:Item;dev:Item;lib:Item[]};
type Download={id:string;title:string;kind:'audio'|'pdf'|'devotional';uri?:string;item:Item};
const empty:PublicData={content:[],media:{},dev:{},lib:[]};
const Context=createContext<any>(null);
export function useOasis(){return useContext(Context) as {data:PublicData;refresh:()=>Promise<void>;loading:boolean;status:string;account:Item|null;home:Item|null;inbox:Item[];programmes:Item[];activity:Item|null;bbc:Item[];authError:string;mfa:string|null;authBusy:boolean;login:(e:string,p:string)=>Promise<void>;verify:(c:string)=>Promise<void>;logout:()=>Promise<void>;refreshMember:()=>Promise<void>;downloads:Download[];saveOffline:(kind:Download['kind'],item:Item)=>Promise<void>;removeDownload:(id:string)=>Promise<void>;track:Item|null;player:ReturnType<typeof useAudioPlayer>;audio:ReturnType<typeof useAudioPlayerStatus>;play:(item:Item,uri?:string)=>Promise<void>;stop:()=>void;today:string;now:Date;analytics:boolean;setAnalytics:(x:boolean)=>void}}
export function OasisProvider({children}:{children:React.ReactNode}){
 const [data,setData]=useState(empty),[loading,setLoading]=useState(true),[status,setStatus]=useState('');
 const [account,setAccount]=useState<Item|null>(null),[home,setHome]=useState<Item|null>(null),[inbox,setInbox]=useState<Item[]>([]),[programmes,setProgrammes]=useState<Item[]>([]),[activity,setActivity]=useState<Item|null>(null),[bbc,setBbc]=useState<Item[]>([]);
 const [authError,setAuthError]=useState(''),[mfa,setMfa]=useState<string|null>(null),[authBusy,setAuthBusy]=useState(false);
 const [downloads,setDownloads]=useState<Download[]>([]),[track,setTrack]=useState<Item|null>(null),[now,setNow]=useState(new Date()),[analytics,setAnalyticsState]=useState(true);
 const dataRef=useRef(empty),downloadRef=useRef<Download[]>([]),generation=useRef(0),authInFlight=useRef(false),refreshing=useRef(false);
 const player=useAudioPlayer(null,{updateInterval:1000}),audio=useAudioPlayerStatus(player);
 const analyticsRef=useRef(true),tracked=useRef(false);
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
 function clearMember(){setAccount(null);setHome(null);setInbox([]);setProgrammes([]);setActivity(null);setBbc([]);setMfa(null)}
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
   if(!a?.account){clearMember();throw new Error('Complete your My Oasis account registration on the church website first.')}
   const [h,p,n,act,b]=await Promise.all([ops('portal_home'),ops('portal_programmes').catch(()=>[]),connect('inbox').catch(()=>({items:[]})),rpc('oasis_member_activity').catch(()=>null),rpc('oasis_bbc_rounds').catch(()=>[])]);
   if(run!==generation.current)return;setAccount(a.account);setHome(h);setProgrammes(Array.isArray(p)?p:[]);setInbox(n.items||[]);setActivity(act);setBbc(Array.isArray(b)?b:[]);setMfa(null);
  }catch(e:any){if(run===generation.current){clearMember();setAuthError(e.message||'Account unavailable.')}}finally{authInFlight.current=false;setAuthBusy(false)}
 }
 async function login(email:string,password:string){setAuthBusy(true);setAuthError('');const {error}=await supabase.auth.signInWithPassword({email:email.trim(),password});setAuthBusy(false);if(error){setAuthError(error.message);return;}await refreshMember()}
 async function verify(code:string){if(!mfa)return;setAuthBusy(true);try{const {error}=await supabase.auth.mfa.challengeAndVerify({factorId:mfa,code:code.trim()});if(error)throw error;await refreshMember()}catch(e:any){setAuthError(e.message)}finally{setAuthBusy(false)}}
 async function logout(){generation.current++;clearMember();setAuthError('');await supabase.auth.signOut({scope:'local'})}
 useEffect(()=>{
  let active=true;
  (async()=>{try{const [c,d,a]=await Promise.all([AsyncStorage.getItem('oasis-public-v1'),AsyncStorage.getItem('oasis-downloads-v1'),AsyncStorage.getItem('oasis-analytics')]);if(!active)return;if(c){dataRef.current=JSON.parse(c);setData(dataRef.current)}if(d){downloadRef.current=JSON.parse(d);setDownloads(downloadRef.current)}if(a==='false'){setAnalyticsState(false);analyticsRef.current=false}}catch{}if(active){void refresh();void refreshMember()}})();
  const timer=setInterval(()=>{setNow(new Date());if(AppState.currentState==='active'){void refresh();if(account)void refreshMember()}},60000);
  const sub=AppState.addEventListener('change',s=>{if(s==='active'){setNow(new Date());void refresh();void refreshMember()}});
  const {data:{subscription}}=supabase.auth.onAuthStateChange((event)=>{if(event==='SIGNED_OUT'){generation.current++;clearMember()}});
  return()=>{active=false;clearInterval(timer);sub.remove();subscription.unsubscribe()}
 },[account?.user_id]);
 useEffect(()=>{void setAudioModeAsync({playsInSilentMode:true,shouldPlayInBackground:true,interruptionMode:'doNotMix'}).catch(()=>{})},[]);
 useEffect(()=>{if(track&&audio.playing&&!tracked.current){tracked.current=true;if(analyticsRef.current)void count('podcast_play','media',String(track.id))}},[audio.playing,track]);
 async function play(item:Item,uri?:string){
  const source=uri||downloadRef.current.find(x=>x.kind==='audio'&&x.id===String(item.id))?.uri||item.audio;
  if(!source||(!https(source)&&!source.startsWith('file:')))throw new Error('Audio is not available.');
  tracked.current=false;setTrack(item);player.replace(source);player.setActiveForLockScreen(true,{title:item.title,artist:'Oasis of Wisdom Bible Church',albumTitle:'Oasis Sermons',artworkUrl:https(data.media.podcast_artwork)?data.media.podcast_artwork:undefined});player.play();
 }
 function stop(){player.pause();player.setActiveForLockScreen(false);setTrack(null)}
 async function saveOffline(kind:Download['kind'],item:Item){
  const id=String(item.id||item.publish_day||'');if(!/^[\w-]{1,100}$/.test(id))throw new Error('Invalid publication.');
  if(downloadRef.current.some(x=>x.id===id&&x.kind===kind))return;
  if(Platform.OS==='web'&&kind!=='devotional')throw new Error('File downloads are available in the installed app.');
  let uri:string|undefined;
  if(kind!=='devotional'){
   const url=kind==='audio'?item.audio:SUPABASE_URL+'/functions/v1/oasis-library-pdf?id='+encodeURIComponent(id);
   if(!https(url))throw new Error('Download is unavailable.');
   const file=new File(Paths.document,'oasis-'+id+(kind==='pdf'?'.pdf':'.mp3'));
   try{const result=await File.downloadFileAsync(url,file,{headers:kind==='pdf'?{apikey:SUPABASE_KEY}:undefined,idempotent:true});if(!result.exists||!result.size)throw new Error('The download was empty.');if(kind==='pdf'&&!(await result.slice(0,5).text()).startsWith('%PDF-'))throw new Error('The server did not return a PDF.');uri=result.uri;}catch(e){if(file.exists)file.delete();throw e}
  }
  const next=[{id,kind,title:String(item.title||'Devotional'),uri,item},...downloadRef.current];downloadRef.current=next;setDownloads(next);await AsyncStorage.setItem('oasis-downloads-v1',JSON.stringify(next));
 }
 async function removeDownload(id:string){const d=downloadRef.current.find(x=>x.id===id);if(d?.uri){try{const f=new File(d.uri);if(f.exists)f.delete()}catch{}}const next=downloadRef.current.filter(x=>x.id!==id);downloadRef.current=next;setDownloads(next);await AsyncStorage.setItem('oasis-downloads-v1',JSON.stringify(next))}
 return <Context.Provider value={{data,refresh,loading,status,account,home,inbox,programmes,activity,bbc,authError,mfa,authBusy,login,verify,logout,refreshMember,downloads,saveOffline,removeDownload,track,player,audio,play,stop,now,today:day(),analytics,setAnalytics}}>{children}</Context.Provider>
}
