import {Platform} from 'react-native';
import * as Notifications from 'expo-notifications';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {noticeDay} from './sermons';
import type {Item} from './api';
export const prefsKey=(uid:string)=>'oasis-phone-alerts:'+uid;
export type AlertPrefs={enabled:boolean;previews:boolean;introduced:boolean};
export const defaults:AlertPrefs={enabled:false,previews:false,introduced:false};
export async function getAlertPrefs(uid:string):Promise<AlertPrefs>{try{return {...defaults,...JSON.parse(await AsyncStorage.getItem(prefsKey(uid))||'{}')}}catch{return defaults}}
export async function setAlertPrefs(uid:string,p:AlertPrefs){await AsyncStorage.setItem(prefsKey(uid),JSON.stringify(p));return p}
export async function requestAlerts(){if(Platform.OS==='web')return false;
 // Expo 58 exports this enum through an export-star; eslint's namespace resolver misses it.
 // eslint-disable-next-line import/namespace
 if(Platform.OS==='android')await Notifications.setNotificationChannelAsync('church-alerts',{name:'My Oasis church alerts',importance:Notifications.AndroidImportance.HIGH});const now=await Notifications.getPermissionsAsync();return now.granted||(await Notifications.requestPermissionsAsync()).granted}
if(Platform.OS!=='web')Notifications.setNotificationHandler({handleNotification:async()=>({shouldShowBanner:true,shouldShowList:true,shouldPlaySound:true,shouldSetBadge:false})});
const inFlight=new Set<string>();
export async function synchronizePhoneAlerts(uid:string,items:Item[],active:()=>boolean){if(Platform.OS==='web'||inFlight.has(uid)||!items.length)return;inFlight.add(uid);try{const prefs=await getAlertPrefs(uid),key='oasis-alert-seen:'+uid,raw=await AsyncStorage.getItem(key),now=new Set(items.map(x=>String(x.id)).filter(Boolean)),old=new Set<string>(raw?JSON.parse(raw):[]);if(!raw||!prefs.enabled||nativeDeliveryReady(uid)){if(active())await AsyncStorage.setItem(key,JSON.stringify([...new Set([...now,...old])].slice(0,300)));return}const permission=await Notifications.getPermissionsAsync();if(!permission.granted)return;const unread=items.filter(x=>!x.read_at&&!old.has(String(x.id))&&x.id).sort((a,b)=>Date.parse(a.created_at)-Date.parse(b.created_at));for(const x of unread.slice(-6)){if(!active())return;await Notifications.scheduleNotificationAsync({content:{title:prefs.previews?String(x.title||'My Oasis'):'My Oasis',body:prefs.previews?String(x.body||''): 'You have a new church notification. Open My Oasis to read it.',data:{oasisInbox:true,noticeId:String(x.id),kind:x.kind,day:noticeDay(x.created_at)},sound:'default'},trigger:null})}if(active())await AsyncStorage.setItem(key,JSON.stringify([...new Set([...now,...old])].slice(0,300)))}catch{}finally{inFlight.delete(uid)}}
export async function clearPhoneAlerts(){if(Platform.OS!=='web'){await Notifications.cancelAllScheduledNotificationsAsync().catch(()=>{});await Notifications.dismissAllNotificationsAsync().catch(()=>{})}}
// FCM tokens are device identifiers, not service account credentials. Use the authenticated portal RPC.
import {rpc} from './api';
const nativeTokenKey='oasis-fcm-token-v1';
const pushStatus=new Map<string,{ready:boolean;checked:number}>();
export function nativeDeliveryReady(uid:string){const s=pushStatus.get(uid);return !!s?.ready&&Date.now()-s.checked<180000}
export async function syncNativePush(uid:string,prefs?:AlertPrefs,rotated?:string){
 if(Platform.OS!=='android'||!uid)return false;
 try{
  const p=prefs||await getAlertPrefs(uid);
  const previous=await AsyncStorage.getItem(nativeTokenKey);
  const allowed=p.enabled&&(await Notifications.getPermissionsAsync()).granted;
  if(!allowed){if(previous)await rpc('oasis_native_push',{action:'unsubscribe',payload:{token:previous}});pushStatus.delete(uid);return false}
  const native=rotated||String((await Notifications.getDevicePushTokenAsync()).data||'');if(!native||native.length<30)return false;
  if(previous&&previous!==native)await rpc('oasis_native_push',{action:'unsubscribe',payload:{token:previous}}).catch(()=>{});
  const result=await rpc('oasis_native_push',{action:'subscribe',payload:{token:native,previews:p.previews}});
  await AsyncStorage.setItem(nativeTokenKey,native);
  pushStatus.set(uid,{ready:!!result?.delivery_ready,checked:Date.now()});
  return !!result?.delivery_ready;
 }catch{pushStatus.delete(uid);return false}
}
export async function unregisterNativePush(uid:string){if(Platform.OS!=='android')return;pushStatus.delete(uid);const token=await AsyncStorage.getItem(nativeTokenKey);if(token)await rpc('oasis_native_push',{action:'unsubscribe',payload:{token}}).catch(()=>{})}
