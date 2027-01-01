import React,{useState} from 'react';
import {Image,View,StyleSheet,Text,StyleProp,ViewStyle} from 'react-native';
import {LinearGradient} from 'expo-linear-gradient';
import {Item} from '../lib/api';
import {artworkCandidates} from '../lib/sermons';
import {C,Icon} from './ui';
export function Artwork({item,media,kind,style,compact=false}:{item?:Item;media:Item;kind:'audio'|'video';style?:StyleProp<ViewStyle>;compact?:boolean}){
 const candidates=artworkCandidates(item,media,kind,compact),key=candidates.join('|');
 const [attempt,setAttempt]=useState({key:'',index:0});
 const current=attempt.key===key?attempt.index:0,uri=candidates[current];
 const fallback=()=>setAttempt(old=>old.key===key&&old.index>current?old:{key,index:current+1});
 return <View style={[{overflow:'hidden',backgroundColor:C.deep},style]}>{uri?<Image key={uri} source={{uri}} resizeMethod="auto" resizeMode="cover" fadeDuration={0} onError={fallback} onLoad={e=>{const width=e.nativeEvent.source.width;if(/i\.ytimg\.com\/vi\/.+\/(?:maxresdefault|sddefault|hqdefault)\.jpg$/.test(uri)&&width>0&&width<320)fallback()}} style={[StyleSheet.absoluteFill,{width:'100%',height:'100%'}]}/>:<LinearGradient colors={['#284C38','#173125','#101512']} style={{flex:1,alignItems:compact?'center':'flex-start',justifyContent:'center',padding:compact?4:20,gap:10}}><Icon name={kind==='audio'?'headset-outline':'play-circle-outline'} color={C.gold} size={compact?24:35}/>{!compact&&<><Text style={{fontSize:11,fontWeight:'700',color:C.gold,letterSpacing:1.5}}>OASIS MESSAGES</Text><Text numberOfLines={4} style={{color:C.ink,fontSize:23,fontWeight:'800'}}>{item?.title||'Encounter the Word'}</Text></>}</LinearGradient>}</View>
}
