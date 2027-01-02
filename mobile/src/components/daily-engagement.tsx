import React,{useCallback,useState} from 'react';
import {View} from 'react-native';
import {router,useFocusEffect} from 'expo-router';
import {useOasis} from '../lib/state';
import {rpc,Item} from '../lib/api';
import {Button,Card,Title,Txt,C,run,Icon,s} from './ui';
import {prepareEngagement} from '../lib/engagement';
export function DailyEngagement(){const a=useOasis(),uid=a.account?.user_id,[status,setStatus]=useState<Item|null>(null),[busy,setBusy]=useState(false);
 const refresh=useCallback(async()=>{if(uid&&!a.offlineAccount){await prepareEngagement(uid);return rpc('oasis_engagement',{action:'status',payload:{}})}return null},[uid,a.offlineAccount]);
 useFocusEffect(useCallback(()=>{let active=true;setStatus(null);void refresh().then(r=>{if(active)setStatus(r)}).catch(()=>{});return()=>{active=false}},[refresh,a.today]));
 if(!uid)return <Card><Txt>Sign in to keep your streaks across devices.</Txt><Button label="Sign in" onPress={()=>router.push('/profile')}/></Card>;
 if(!status)return <Card><Txt>{a.offlineAccount?'Reconnect to see your streaks.':'Loading your streaks…'}</Txt></Card>;
 const types=[['login','Daily login','Open My Oasis while signed in','log-in-outline'],['verse','Daily Bible verse','Read today’s verse','sunny-outline'],['bible','Bible chapters','Open a Bible chapter','book-outline'],['audio','Audio sermons','Start listening to a sermon','headset-outline'],['video','Video sermons','Start watching a sermon','play-circle-outline']] as const;
 return <><Card><View style={s.rowBetween}><Title size={22}>Daily streak</Title><Icon name="flame-outline" size={30} color={C.gold}/></View><Title size={32}>{status.streak||0} days</Title><Txt color={C.muted}>{status.checked_in?'Today’s streak is complete.':'Open My Oasis and read the daily verse to complete your streak.'}</Txt><Button label="Read today’s verse" onPress={()=>router.push('/daily-verse')}/>{status.can_restore&&<Button label="Restore yesterday’s streak" outline disabled={busy} onPress={()=>run(async()=>{setBusy(true);try{setStatus(await rpc('oasis_engagement',{action:'restore',payload:{}}))}finally{setBusy(false)}})}/>}<Txt color={C.muted} size={12}>{status.restorations_left} of 3 daily streak restorations left this year.</Txt></Card>{types.map(([k,label,description,icon])=>{const x=status.categories?.[k]||{};return <Card key={k}><View style={s.rowBetween}><View style={{flexDirection:'row',alignItems:'center',gap:8,flex:1}}><Icon name={icon} color={C.accent}/><View style={{flex:1}}><Txt bold>{label}</Txt><Txt size={12} color={C.muted}>{description}</Txt></View></View><View style={{alignItems:'flex-end'}}><Title size={22}>{x.current||0} days</Title><Txt size={12} color={x.today?C.accent:C.muted}>{x.today?'Done today':'Not yet today'}</Txt></View></View></Card>})}</>
}
