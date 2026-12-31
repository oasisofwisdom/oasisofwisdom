import {useAppTheme} from '../components/appearance';
import React,{useEffect,useState} from 'react';
import {View,Share} from 'react-native';
import {router,useLocalSearchParams} from 'expo-router';
import {useOasis} from '../lib/state';
import {Screen,Title,Txt,Card,Label,C,Button,Empty,run,serif} from '../components/ui';
import {devotional,publicCount,rpc,Item} from '../lib/api';
import {devotionalLink} from '../lib/sermons';
export default function Reader(){useAppTheme();const {id,day}=useLocalSearchParams<{id:string,day?:string}>(),a=useOasis(),[detail,setItem]=useState<Item|undefined>();
 const wantedDay=typeof day==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(day)?day:undefined;
 const [failed,setFailed]=useState(false),[retry,setRetry]=useState(0);
 const row=[...a.downloads.filter(d=>d.kind==='devotional').map(d=>d.item),a.data.dev.current,a.data.dev.selected,...(a.data.dev.archive||[])].find(x=>x&&(id?x.id===id:wantedDay&&x.publish_day===wantedDay));
 const item=detail&&(id?detail.id===id:detail.publish_day===wantedDay)?detail:row;
 const resolvedId=item?.id;
 useEffect(()=>{let alive=true;const date=row?.publish_day||wantedDay;if(!row?.message&&date){rpc('oasis_devotional_catalog',{p_day:date,p_before:null,p_query:''}).then(x=>{if(alive){if(x.selected&&(id?x.selected.id===id:x.selected.publish_day===wantedDay))setItem(x.selected);else setFailed(true)}}).catch(()=>{if(alive)setFailed(true)})}else if(!row)Promise.resolve().then(()=>{if(alive)setFailed(true)});return()=>{alive=false}},[id,row?.id,row?.message,row?.publish_day,wantedDay,retry]);
 useEffect(()=>{if(a.analytics&&resolvedId)void publicCount('oasis_devotional_event',{p_id:resolvedId,p_kind:'open'})},[resolvedId,a.analytics]);
 if(!item)return <Screen><Empty>{failed?'This devotional is not available. Check your connection or try again.':'Loading the devotional…'}</Empty>{failed&&<Button label="Retry" onPress={()=>{setFailed(false);setRetry(x=>x+1)}}/>}</Screen>;
 const save=()=>run(async()=>{if(!item.message)throw new Error('Load the full devotional first.');await a.saveOffline('devotional',item)},'Available offline.');
 return <Screen refreshable={false}><Label>{item.publish_day} · {a.reading.dev[resolvedId]?'Read':'Unread'}</Label><Title size={37}>{item.title}</Title><Card style={{backgroundColor:C.dark,borderColor:C.dark}}><Txt bold color="#E9CE91" size={13}>{item.scripture_ref}</Txt><Title size={22} color="#fff">{item.scripture_text||'Scripture'}</Title></Card>{item.message?<Txt size={18} style={{lineHeight:31,fontFamily:serif}}>{item.message}</Txt>:<Empty>The full devotional has not loaded.</Empty>}{item.prayer&&<Card><Label>Prayer point</Label><Txt size={18}>{item.prayer}</Txt></Card>}{item.declaration&&<Card><Label>Declaration</Label><Txt>{item.declaration}</Txt></Card>}{item.further_reading&&<Card><Label>Further reading</Label><Txt>{item.further_reading}</Txt><Button label="Open Bible" outline onPress={()=>router.push("/bible")}/></Card>}<Button label="Share devotional" outline icon="share-social-outline" onPress={()=>run(()=>Share.share({message:item.title+'\n'+devotionalLink(item.publish_day)}))}/><Button label="Download for offline" icon="download-outline" onPress={save} disabled={a.downloads.some(d=>d.id===resolvedId)}/>{a.account&&<><Button label="Save to My Oasis" outline onPress={()=>run(()=>devotional('save',{id:resolvedId}),'Saved to your account.')}/></>}{item.message&&<Button label={a.reading.dev[resolvedId]?"Read":"Mark as read"} icon="checkmark-circle-outline" disabled={!!a.reading.dev[resolvedId]} onPress={()=>run(()=>a.markDev(resolvedId),"Reading progress updated.")}/> }</Screen>}
