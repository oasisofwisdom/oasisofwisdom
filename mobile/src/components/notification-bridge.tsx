import React,{useEffect,useState} from 'react';
import {Modal,View,Platform} from 'react-native';
import {router,usePathname} from 'expo-router';
import * as Notifications from 'expo-notifications';
import {useOasis} from '../lib/state';
import {getAlertPrefs,setAlertPrefs,requestAlerts,synchronizePhoneAlerts,clearPhoneAlerts} from '../lib/phone-alerts';
import {C,Title,Txt,Button,Icon,Card} from './ui';
export function NotificationBridge(){const a=useOasis(),uid=a.account?.user_id,[prompt,setPrompt]=useState<string|null>(null),[busy,setBusy]=useState(false);

 useEffect(()=>{if(!uid||Platform.OS==='web')return;let alive=true;getAlertPrefs(uid).then(x=>{if(alive&&!x.introduced)setPrompt(uid)});return()=>{alive=false}},[uid]);
 useEffect(()=>{if(!uid)return;let active=true;void synchronizePhoneAlerts(uid,a.inbox,()=>active);return()=>{active=false}},[uid,a.inbox]);
 useEffect(()=>{if(Platform.OS==='web')return;const sub=Notifications.addNotificationResponseReceivedListener(r=>{const d=r.notification.request.content.data;if(d?.oasisInbox){if(d.kind==='devotional'&&typeof d.day==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(d.day))router.push({pathname:'/reader',params:{day:d.day}});else router.push('/inbox')}});return()=>sub.remove()},[]);
 useEffect(()=>{if(!uid)void clearPhoneAlerts()},[uid]);
 async function answer(enable:boolean){if(!uid)return;setBusy(true);try{const p=await getAlertPrefs(uid);const enabled=enable?await requestAlerts():false;await setAlertPrefs(uid,{...p,introduced:true,enabled,previews:enable?true:p.previews});setPrompt(null);if(enable&&!enabled)router.push('/inbox')}finally{setBusy(false)}}
 return <Modal visible={!!uid&&prompt===uid} transparent animationType="fade" onRequestClose={()=>void answer(false)}><View style={{flex:1,backgroundColor:'#000A',justifyContent:'center',padding:22}}><Card style={{backgroundColor:C.paper,padding:25,gap:17}}><View style={{width:58,height:58,borderRadius:20,backgroundColor:C.light,alignItems:'center',justifyContent:'center'}}><Icon name="notifications-outline" size={30} color={C.accent}/></View><Title size={27}>Stay connected</Title><Txt>Receive alerts for church messages, sermons, programmes, birthdays and more from your My Oasis inbox. The message title and text may appear on your lock screen. You can hide previews in Notification Settings.</Txt><Txt size={12} color={C.muted}>This preview checks for new notifications while the app is open or when you return. Alerts while the app is closed require native push setup.</Txt><Button label={busy?'Please wait…':'Allow notifications'} disabled={busy} onPress={()=>void answer(true)}/><Button label="Not now" outline disabled={busy} onPress={()=>void answer(false)}/></Card></View></Modal>}
