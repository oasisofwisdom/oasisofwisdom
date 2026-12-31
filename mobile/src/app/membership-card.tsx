import React,{useEffect,useState} from 'react';
import {Image,View,useWindowDimensions} from 'react-native';
import QRCode from 'react-native-qrcode-svg';
import {router} from 'expo-router';
import {useOasis} from '../lib/state';
import {Item,supabase} from '../lib/api';
import {readPortrait} from '../lib/portraits';
import {Portrait} from '../components/portrait';
import {Screen,Card,Txt,Empty,Button,C} from '../components/ui';
const green='#153f2d',gold='#d9b86c';
export default function MembershipCard(){const a=useOasis(),[data,setData]=useState<Item|null>(null),[photos,setPhotos]=useState<Record<string,string|null>>({}),[error,setError]=useState(''),[retry,setRetry]=useState(0),width=Math.min(useWindowDimensions().width-40,400),scale=width/638,uid=a.account?.user_id;
 useEffect(()=>{if(!uid)return;let active=true;const ctrl=new AbortController();const timeout=setTimeout(()=>{ctrl.abort();if(active)setError('The card could not load in time. Check your connection and try again.')},15000);Promise.resolve(supabase.rpc('oasis_attendance',{action:'portal_card',payload:{}}).abortSignal(ctrl.signal)).then(async ({data:x,error:e})=>{if(e)throw e;if(!active||ctrl.signal.aborted)return;clearTimeout(timeout);setData({...x,owner:uid});const rows=await Promise.all((x?.dependants||[]).map(async (d:Item)=>[d.id,await readPortrait(d.id).catch(()=>null)]));if(active)setPhotos(Object.fromEntries(rows))}).catch(e=>{if(active&&!ctrl.signal.aborted){clearTimeout(timeout);setError(e.message||'Your membership card could not load.')}});return()=>{active=false;clearTimeout(timeout);ctrl.abort()}},[uid,retry]);
 if(!a.account)return <Screen><Empty>Sign in to view your membership card.</Empty><Button label="Sign in" onPress={()=>router.replace('/profile')}/></Screen>;
 const valid=data?.owner===uid?data:null,cards=[valid?.card,...(valid?.dependants||[])].filter(x=>x?.code);
 return <Screen refreshable={false}>{!valid&&!error&&<Empty>Loading your verified membership card…</Empty>}{!!error&&<Card><Txt>{error}</Txt><Button label="Retry" onPress={()=>{setError('');setData(null);setPhotos({});setRetry(x=>x+1)}}/></Card>}{valid&&!cards.length&&<Empty>Your card will appear once the church verifies and links your membership record.</Empty>}{cards.map(x=>{const own=x===valid?.card;return <View key={x.code} style={{width,alignSelf:'center',height:1011*scale,backgroundColor:'#FFF',borderRadius:12,overflow:'hidden',alignItems:'center'}}>
 <View style={{height:205*scale,width:'100%',backgroundColor:green,alignItems:'center',justifyContent:'center',gap:4}}><Image source={require('../../assets/oasis-icon.png')} style={{width:136*scale,height:136*scale}}/><Txt size={Math.max(13,33*scale)} bold color="#fff" lines={1}>Oasis of Wisdom Bible Church</Txt></View><View style={{height:8*scale,backgroundColor:gold,width:'100%'}}/>
 <View style={{position:'absolute',top:227*scale,alignItems:'center',width:'100%'}}><Txt size={22*scale} bold color={green}>{own?'MY OASIS  /  MEMBERSHIP CARD':'MY OASIS  /  DEPENDANT CARD'}</Txt></View>
 <View style={{position:'absolute',top:268*scale}}><Portrait uri={own?a.portrait:photos[x.id]} name={x.name} size={216*scale} light/></View>
 <View style={{position:'absolute',top:503*scale,width:'94%',alignItems:'center',gap:3}}><Txt color="#526c5f" size={21*scale}>MEMBER NAME</Txt><Txt color={green} size={Math.min(42*scale,24)} bold lines={2} style={{textAlign:'center'}}>{x.name}</Txt></View>
 <View style={{position:'absolute',top:632*scale,height:108*scale,width:554*scale,backgroundColor:'#edf3ee',alignItems:'center',justifyContent:'center'}}><Txt color={green} size={21*scale}>MEMBERSHIP NUMBER</Txt><Txt size={50*scale} color={green} bold>{x.code}</Txt></View>
 <View style={{position:'absolute',top:748*scale,backgroundColor:'#fff',padding:3}}><QRCode value={String(x.code)} size={214*scale}/></View>
 <View style={{position:'absolute',bottom:8*scale,width:'96%',alignItems:'center'}}><Txt color={green} size={Math.max(7,16*scale)} lines={1}>oowbc.com.ng  |  info@oowbc.com.ng  |  @oasisofwisdom</Txt></View>
 </View>})}{!!valid?.card&&<Button label="Update profile picture" icon="camera-outline" outline onPress={()=>router.push('/member-photo')}/>}<Txt size={12} color={C.muted}>Show the verified card to an authorised usher when you arrive at church.</Txt></Screen>}
