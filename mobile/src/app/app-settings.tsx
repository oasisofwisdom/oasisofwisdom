import React,{useState} from 'react';
import {Alert,View,Platform,Linking} from 'react-native';
import {router} from 'expo-router';
import * as Updates from 'expo-updates';
import {Screen,Title,Txt,Card,Button,C,run,openSite} from '../components/ui';
import {useAppTheme,type AppearancePreference} from '../components/appearance';
const playStore='https://play.google.com/store/apps/details?id=ng.com.oowbc.myoasis';
export default function SettingsScreen(){
 const t=useAppTheme(),[otaBusy,setOtaBusy]=useState(false),[otaStatus,setOtaStatus]=useState('');
 const updates=Updates.useUpdates(),canOTA=Platform.OS==='android'&&!__DEV__&&Updates.isEnabled,otaWorking=otaBusy||updates.isChecking||updates.isDownloading||updates.isStartupProcedureRunning||updates.isRestarting;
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
  <Card><Title size={22}>Privacy and account data</Title><Txt>Learn how My Oasis handles your information or request permanent deletion of your online account and associated data.</Txt><Button label="Privacy policy" outline onPress={()=>openSite('/privacy/#my-oasis-app')}/><Button label="Request account and data deletion" outline onPress={()=>router.push('/account-deletion')}/></Card>
  <Card><Title size={22}>App updates</Title><Txt>My Oasis · Google Play edition</Txt>{canOTA&&<><Txt size={13} color={C.muted}>{updates.currentlyRunning.isEmbeddedLaunch?'Installed app version':'Running a downloaded update'}{Updates.createdAt?' · '+Updates.createdAt.toLocaleDateString('en-NG',{day:'numeric',month:'short',year:'numeric'}):''}</Txt><Title size={18}>Small updates</Title><Txt>Compatible improvements download in the background and apply when you restart.</Txt>{updates.isUpdatePending?<Button label="Restart to apply update" disabled={updates.isRestarting} onPress={restart}/>:<Button label={updates.isDownloading?'Downloading update…':otaWorking?'Checking…':'Check for small updates'} disabled={otaWorking} onPress={()=>void smallUpdate()}/>}{!!otaStatus&&<Txt size={13} color={C.muted}>{otaStatus}</Txt>}</>}
  {Platform.OS==='android'&&<><Title size={18}>Google Play updates</Title><Txt size={13} color={C.muted}>Install new Android versions through Google Play.</Txt><Button label="Open Google Play" outline onPress={()=>run(()=>Linking.openURL(playStore))}/></>}</Card>
 </Screen>
}
