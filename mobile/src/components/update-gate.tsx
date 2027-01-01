import React,{useState} from 'react';
import {Modal,View,Alert,Platform} from 'react-native';
import * as Updates from 'expo-updates';
import {Button,Card,Title,Txt} from './ui';
// Play edition: only compatible OTA JavaScript/assets are handled here.
// All native package installations and upgrades are managed by Google Play.
export function UpdateGate(){
 const [otaDismissed,setOtaDismissed]=useState(false);
 const ota=Updates.useUpdates(),ready=Platform.OS==='android'&&!__DEV__&&Updates.isEnabled&&ota.isUpdatePending&&!otaDismissed;
 function restart(){Alert.alert('Restart My Oasis?','Finish any unsaved notes or ongoing activity before restarting.',[{text:'Later',style:'cancel',onPress:()=>setOtaDismissed(true)},{text:'Restart',onPress:()=>{void Updates.reloadAsync().catch(()=>{setOtaDismissed(true);Alert.alert('Update ready','Close and reopen My Oasis to apply the update.')})}}])}
 return <Modal visible={ready} transparent animationType="fade" onRequestClose={()=>setOtaDismissed(true)}><View style={{flex:1,justifyContent:'center',padding:24,backgroundColor:'#000A'}}><Card><Title size={25}>My Oasis update ready</Title><Txt>A compatible small update has downloaded. Restart when convenient to apply it.</Txt><Button label="Restart now" disabled={ota.isRestarting} onPress={restart}/><Button label="Later" outline onPress={()=>setOtaDismissed(true)}/></Card></View></Modal>
}
