import React,{useEffect,useState} from 'react';
import {View} from 'react-native';
import {router,useLocalSearchParams} from 'expo-router';
import {useOasis} from '../lib/state';
import {Screen,Title,Txt,Card,Label,C,Button,Empty,run,serif} from '../components/ui';
import {devotional,publicCount,rpc,Item} from '../lib/api';
export default function Reader(){const {id,day}=useLocalSearchParams<{id:string,day?:string}>(),a=useOasis(),[detail,setItem]=useState<Item|undefined>();
 const row=[a.data.dev.current,a.data.dev.selected,...(a.data.dev.archive||[]),...a.downloads.filter(d=>d.kind==='devotional').map(d=>d.item)].find(x=>x?.id===id);
 const item=detail?.id===id?detail:row;
 useEffect(()=>{let alive=true;if(!row?.message&&(row?.publish_day||day))rpc('oasis_devotional_catalog',{p_day:row?.publish_day||day,p_before:null,p_query:''}).then(x=>{if(alive&&x.selected?.id===id)setItem(x.selected)}).catch(()=>{});if(a.analytics&&id)void publicCount('oasis_devotional_event',{p_id:id,p_kind:'open'});return()=>{alive=false}},[id,row?.id,row?.message,row?.publish_day,day,a.analytics]);
 if(!item)return <Screen><Empty>Devotional not available on this device. Refresh the Grow screen.</Empty></Screen>;
 const save=()=>run(async()=>{if(!item.message)throw new Error('Load the full devotional first.');await a.saveOffline('devotional',item)},'Available offline.');
 return <Screen refreshable={false}><Label>{item.publish_day}</Label><Title size={37}>{item.title}</Title><Card style={{backgroundColor:C.dark,borderColor:C.dark}}><Txt bold color="#E9CE91" size={13}>{item.scripture_ref}</Txt><Title size={22} color="#fff">{item.scripture_text||'Scripture'}</Title></Card>{item.message?<Txt size={18} style={{lineHeight:31,fontFamily:serif}}>{item.message}</Txt>:<Empty>The full devotional has not loaded.</Empty>}{item.prayer&&<Card><Label>Prayer point</Label><Txt size={18}>{item.prayer}</Txt></Card>}{item.declaration&&<Card><Label>Declaration</Label><Txt>{item.declaration}</Txt></Card>}{item.further_reading&&<Card><Label>Further reading</Label><Txt>{item.further_reading}</Txt><Button label="Open Bible" outline onPress={()=>router.push("/bible")}/></Card>}<Button label="Download for offline" icon="download-outline" onPress={save} disabled={a.downloads.some(d=>d.id===id)}/>{a.account&&<><Button label="Save to My Oasis" outline onPress={()=>run(()=>devotional('save',{id}),'Saved to your account.')}/><Button label="Mark as read" outline onPress={()=>run(()=>devotional('read',{id}),'Reading progress updated.')}/></>}</Screen>}
