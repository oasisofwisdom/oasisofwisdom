import React,{useState} from 'react';
import {Alert,View,Platform} from 'react-native';
import * as Updates from 'expo-updates';
import {Screen,Title,Txt,Card,Button,C,run} from '../components/ui';
import {useAppTheme,type AppearancePreference} from '../components/appearance';
import {checkUpdate,downloadUpdate,type Update} from '../lib/updates';

export default function SettingsScreen(){
 const t=useAppTheme(),[available,setAvailable]=useState<Update|null>(null),[busy,setBusy]=useState(false),[status,setStatus]=useState(''),[otaBusy,setOtaBusy]=useState(false),[otaStatus,setOtaStatus]=useState('');
 const updates=Updates.useUpdates(),canOTA=(Platform.OS==='android'||Platform.OS==='ios')&&!__DEV__&&Updates.isEnabled,otaWorking=otaBusy||updates.isChecking||updates.isDownloading||updates.isStartupProcedureRunning||updates.isRestarting;
 async function smallUpdate(){
  if(!canOTA||otaWorking)return;
  setOtaBusy(true);setOtaStatus('');
  try{
   const result=await Updates.checkForUpdateAsync();
   if(!result.isAvailable&&!result.isRollBackToEmbedded){setOtaStatus('Your app is up to date.');return}
   const downloaded=await Updates.fetchUpdateAsync();
   setOtaStatus(downloaded.isNew||downloaded.isRollBackToEmbedded?'Update downloaded. Restart when convenient.':'No new update was downloaded.');
  }catch{setOtaStatus('Unable to check or download the update. Please try again when connected.')}finally{setOtaBusy(false)}
 }
 function restart(){Alert.alert('Apply update?','My Oasis will restart. Finish any unsaved notes or ongoing activity first.',[{text:'Later',style:'cancel'},{text:'Restart',onPress:()=>{void Updates.reloadAsync().catch(()=>Alert.alert('Unable to restart','Close and reopen My Oasis to apply the update.'))}}])}
 return <Screen title="Settings" refreshable={false}>
  <Card><Title size={22}>Appearance</Title>{(['light','dark','system'] as AppearancePreference[]).map(p=><View key={p}><Button label={(p==='light'?'Light mode':p==='dark'?'Dark mode':'System default')+(t.preference===p?' · Selected':'')} outline={t.preference!==p} onPress={()=>t.setPreference(p)}/></View>)}<Txt size={13} color={C.muted}>Your appearance preference is saved on this device.</Txt></Card>
  <Card><Title size={22}>App updates</Title><Txt>My Oasis v1.9.5</Txt>{canOTA&&<><Txt size={13} color={C.muted}>{updates.currentlyRunning.isEmbeddedLaunch?'Installed app version':'Running a downloaded update'}{Updates.createdAt?' · '+Updates.createdAt.toLocaleDateString('en-NG',{day:'numeric',month:'short',year:'numeric'}):''}</Txt><Title size={18}>Small updates</Title><Txt>Compatible improvements download in the background and apply when the app restarts. No full installation is needed.</Txt>{updates.isUpdatePending?<Button label="Restart to apply update" disabled={updates.isRestarting} onPress={restart}/>:<Button label={updates.isDownloading?'Downloading update…':otaWorking?'Checking…':'Check for small updates'} disabled={otaWorking} onPress={()=>void smallUpdate()}/>}
  {!!otaStatus&&<Txt size={13} color={C.muted}>{otaStatus}</Txt>}</>}
  {Platform.OS==='android'?<><Title size={18}>Full Android updates</Title><Txt size={13} color={C.muted}>Changes to native features still require a signed Android APK.</Txt>
  <Button label={busy?'Checking…':'Check for full app update'} outline disabled={busy} onPress={()=>{setBusy(true);void run(async()=>{const u=await checkUpdate();setAvailable(u);setStatus(u?'Version '+u.version+' is ready.':'No compatible published APK update is currently available.')}).finally(()=>setBusy(false))}}/>{!!status&&<Txt>{status}</Txt>}{available&&<><Txt bold>{available.version}</Txt>{available.notes.map((n,i)=><Txt key={i}>• {n}</Txt>)}<Button label="Download & update" disabled={busy} onPress={()=>{setBusy(true);void run(async()=>{const r=await downloadUpdate(available);if(r==='permission')Alert.alert('Installation permission','Allow My Oasis to install updates, then tap Download & update again.')}).finally(()=>setBusy(false))}}/></>}</>:Platform.OS==='ios'?<><Title size={18}>Full iOS updates</Title><Txt size={13} color={C.muted}>New native versions will be distributed through TestFlight or the App Store once available.</Txt></>:null}</Card>
 </Screen>
}
