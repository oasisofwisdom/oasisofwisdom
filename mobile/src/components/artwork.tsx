import React,{useState} from 'react';
import {Image,View,StyleSheet,Text,StyleProp,ViewStyle,Platform} from 'react-native';
import {LinearGradient} from 'expo-linear-gradient';
import {Item} from '../lib/api';
import {artworkFor} from '../lib/sermons';
import {C,Icon} from './ui';
export function Artwork({item,media,kind,style,compact=false}:{item?:Item;media:Item;kind:'audio'|'video';style?:StyleProp<ViewStyle>;compact?:boolean}){
 const uri=artworkFor(item,media,kind),[failed,setFailed]=useState<string>();
 return <View style={[{overflow:'hidden',backgroundColor:C.deep},style]}>{uri&&failed!==uri?<Image source={{uri}} resizeMethod={Platform.OS==='android'&&compact?'resize':'auto'} resizeMode="cover" onError={()=>setFailed(uri)} style={[StyleSheet.absoluteFill,{width:'100%',height:'100%'}]}/>:<LinearGradient colors={['#284C38','#173125','#101512']} style={{flex:1,alignItems:compact?'center':'flex-start',justifyContent:'center',padding:compact?4:20,gap:10}}><Icon name={kind==='audio'?'headset-outline':'play-circle-outline'} color={C.gold} size={compact?24:35}/>{!compact&&<><Text style={{fontSize:11,fontWeight:'700',color:C.gold,letterSpacing:1.5}}>OASIS MESSAGES</Text><Text numberOfLines={4} style={{color:C.ink,fontSize:23,fontWeight:'800'}}>{item?.title||'Encounter the Word'}</Text></>}</LinearGradient>}</View>
}
