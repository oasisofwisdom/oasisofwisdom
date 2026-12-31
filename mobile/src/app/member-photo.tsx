import {useAppTheme} from '../components/appearance';
import React,{useState} from 'react';
import {View,Alert,Platform} from 'react-native';
import * as ImagePicker from 'expo-image-picker';
import {ImageManipulator,SaveFormat} from 'expo-image-manipulator';
import {File} from 'expo-file-system';
import {useOasis} from '../lib/state';
import {writePortrait,removePortrait} from '../lib/portraits';
import {Portrait} from '../components/portrait';
import {Screen,Card,Title,Txt,Button,Empty,C,run} from '../components/ui';
export default function Photo(){useAppTheme();const a=useOasis(),[selected,setSelected]=useState<string|null>(null),[busy,setBusy]=useState(false);
 if(!a.account||!a.portraitMeta?.id)return <Screen><Empty>Profile pictures are available after your church membership has been verified and linked.</Empty></Screen>;
 const id=a.portraitMeta.id;
 async function choose(){const r=await ImagePicker.launchImageLibraryAsync({mediaTypes:['images'],allowsEditing:true,aspect:[1,1],quality:1});if(!r.canceled)setSelected(r.assets[0].uri)}
 async function save(){if(!selected)return;setBusy(true);await run(async()=>{const ctx=ImageManipulator.manipulate(selected);ctx.resize({width:640});const image=await ctx.renderAsync();let done=false;for(const compress of [.86,.72,.58,.44,.3]){const out=await image.saveAsync({format:SaveFormat.JPEG,compress});const file=new File(out.uri);try{const bytes=await file.bytes();if(bytes.length<=300*1024){await writePortrait(id,bytes);done=true;break}}finally{if(file.exists)file.delete()}}if(!done)throw Error('Picture is too large after compression. Please choose another.');await a.refreshPortrait();setSelected(null)},'Your profile picture has been saved to My Oasis.');setBusy(false)}
 return <Screen title="Profile picture" subtitle="Your picture appears on your profile and membership card." refreshable={false}><Card style={{alignItems:'center',padding:25,gap:18}}><Portrait uri={selected||a.portrait} name={a.home?.profile?.full_name||a.account.display_name} size={176}/><Txt color={C.muted} size={13}>Choose and crop a photograph. Only a compressed portrait (up to 300 KB) is uploaded to the existing private church storage.</Txt></Card><Button label="Choose photograph" icon="image-outline" disabled={busy||Platform.OS==='web'} onPress={()=>run(choose)}/>{selected&&<Button label={busy?'Saving…':'Save profile picture'} disabled={busy} onPress={save}/>}<Button label="Remove picture" outline disabled={busy||!a.portrait} onPress={()=>Alert.alert('Remove profile picture?','Your app and website profile picture will be removed.',[{text:'Cancel'},{text:'Remove',style:'destructive',onPress:()=>run(async()=>{await removePortrait(id);setSelected(null);await a.refreshPortrait()},'Picture removed.')}])}/></Screen>}
