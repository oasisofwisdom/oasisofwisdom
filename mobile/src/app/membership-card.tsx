import React,{useEffect,useState} from 'react';
import {Image,View} from 'react-native';
import QRCode from 'react-native-qrcode-svg';
import {router} from 'expo-router';
import {useOasis} from '../lib/state';
import {rpc,Item} from '../lib/api';
import {Screen,Card,Title,Txt,Label,Empty,Button,C} from '../components/ui';
export default function MembershipCard(){const a=useOasis(),[data,setData]=useState<Item|null>(null),[error,setError]=useState(''),[retry,setRetry]=useState(0);
 useEffect(()=>{if(!a.account)return;let active=true;rpc('oasis_attendance',{action:'portal_card',payload:{}}).then(x=>{if(active)setData(x)}).catch(e=>{if(active)setError(e.message)});return()=>{active=false}},[a.account?.user_id,retry]);
 if(!a.account)return <Screen><Empty>Sign in to view your membership card.</Empty><Button label="Sign in" onPress={()=>router.replace('/profile')}/></Screen>;
 const cards=[data?.card,...(data?.dependants||[])].filter(x=>x?.code);
 return <Screen refreshable={false}>{!data&&!error&&<Empty>Loading your verified membership card…</Empty>}{!!error&&<Card><Txt>{error}</Txt><Button label="Retry" onPress={()=>{setError('');setRetry(x=>x+1)}}/></Card>}{data&&!cards.length&&<Empty>No verified membership card is available yet. Please contact the church office if your membership has been confirmed.</Empty>}{cards.map((x,i)=><Card key={String(x.code)} style={{backgroundColor:'#F5F6EB',borderColor:'#F5F6EB',alignItems:'center',paddingVertical:24,gap:16}}><Image source={require('../../assets/oasis-icon.png')} style={{width:60,height:60}}/><Txt color="#26372B" bold size={13}>OASIS OF WISDOM BIBLE CHURCH</Txt><Txt color="#26372B" size={12}>{i===0?'MEMBERSHIP CARD':'DEPENDANT CARD'}</Txt><Title color="#132B1A" size={27}>{x.name}</Title><Txt color="#26372B" bold>{String(x.code)}</Txt><View style={{padding:12,backgroundColor:'#fff',borderRadius:12}}><QRCode value={String(x.code)} size={178}/></View><Txt color="#26372B" size={12}>Present this code at church check-in.</Txt><Txt color="#26372B" size={11}>oowbc.com.ng  ·  info@oowbc.com.ng</Txt></Card>)}</Screen>}
