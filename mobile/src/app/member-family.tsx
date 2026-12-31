import {useAppTheme} from '../components/appearance';
import React,{useEffect,useState} from 'react';
import {View} from 'react-native';
import {useOasis} from '../lib/state';
import {rpc,Item} from '../lib/api';
import {Screen,Card,Title,Txt,Empty,Label,Button,C} from '../components/ui';
import {router} from 'expo-router';
export default function Family(){useAppTheme();const a=useOasis(),[data,setData]=useState<Item|null>(null),[error,setError]=useState('');useEffect(()=>{let active=true;if(a.account)rpc('oasis_family_dashboard').then(x=>{if(active)setData(x)}).catch(e=>{if(active)setError(e.message)});return()=>{active=false}},[a.account?.user_id]);if(!a.account)return <Screen><Empty>Sign in to view your linked family.</Empty></Screen>;
 const family=data?.family,rows=data?.children||[];
 return <Screen refreshable={false}>{!data&&!error?<Empty>Loading family records…</Empty>:error?<Empty>{error}</Empty>:<><Title>{family?.name||family?.family_name||'My family'}</Title>{!rows.length&&<Empty>No linked family records are available yet.</Empty>}{rows.map((x:any,i:number)=><Card key={x.id||i}><Txt bold>{x.full_name||x.name||'Family member'}</Txt><Txt color={C.muted}>{x.relationship||x.group||x.code||''}</Txt></Card>)}<Button label="View family membership cards" outline onPress={()=>router.push('/membership-card')}/></>}</Screen>}
