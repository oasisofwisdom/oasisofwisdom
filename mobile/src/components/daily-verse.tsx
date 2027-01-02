import React,{useState,useCallback} from 'react';
import {Share,View,AppState} from 'react-native';
import {router,useFocusEffect} from 'expo-router';
import {planDay} from '../lib/reading-plan';
import {useOasis} from '../lib/state';
import {Card,Title,Txt,Label,Button,C,run,Icon,s} from './ui';
import {rpc} from '../lib/api';
import {readDailyVerse} from '../lib/engagement';
import verses from '../data/daily-verses.json';
function verseFor(date:string){const year=date.slice(0,4),index=Math.max(0,Math.min(364,Math.floor((Date.parse(date+'T00:00:00Z')-Date.parse(year+'-01-01T00:00:00Z'))/86400000)));return verses[index]}
export function DailyVerse(){const a=useOasis(),date=a.today,v=verseFor(date),uid=a.account?.user_id,[status,setStatus]=useState<any>(null);
 useFocusEffect(useCallback(()=>{let active=true;setStatus(null);if(uid&&!a.offlineAccount)void rpc('oasis_engagement',{action:'status',payload:{}}).then(r=>{if(active)setStatus(r)}).catch(()=>{});return()=>{active=false}},[uid,a.offlineAccount,date]));if(!v)return null;
 return <Card><Label>VERSE OF THE DAY · KJV</Label><View style={s.rowBetween}><Title size={23}>{v.reference}</Title>{status&&<View style={{flexDirection:'row',alignItems:'center',gap:5}}><Icon name="flame-outline" color={status.checked_in?C.accent:C.gold}/><Txt size={13} bold color={status.checked_in?C.accent:C.gold}>{status.streak||0} days</Txt></View>}</View><Txt lines={2}>{v.text}</Txt><Button label="Read today’s verse" onPress={()=>router.push({pathname:'/daily-verse',params:{day:date}})}/>{uid&&<Button label="My streaks" icon="flame-outline" outline onPress={()=>router.push('/streaks')}/>}</Card>
}
export function DailyVerseDetail({day}:{day?:string}){const a=useOasis(),date=day&&/^\d{4}-\d{2}-\d{2}$/.test(day)&&day<=a.today&&Number.isFinite(Date.parse(day+'T00:00:00Z'))?day:a.today,v=verseFor(date),[read,setRead]=useState(false),uid=a.account?.user_id;
 useFocusEffect(useCallback(()=>{let active=true;setRead(false);if(!uid||a.offlineAccount||date!==a.today)return;const timer=setTimeout(()=>{if(AppState.currentState==='active')void readDailyVerse(uid,date).then(()=>{if(active)setRead(true)}).catch(()=>{})},2000);return()=>{active=false;clearTimeout(timer)}},[uid,a.offlineAccount,date,a.today]));if(!v)return null;
 const textShare=()=>Share.share({message:v.text+'\n'+v.reference+' (KJV)\nhttps://www.oowbc.com.ng/app/?view=daily-verse&day='+date});
 return <Card><Label>{date} · KING JAMES VERSION</Label><Title size={23}>{v.reference}</Title><Txt color={C.ink}>{v.text}</Txt><Button label="Read chapter" outline onPress={()=>router.push({pathname:'/bible',params:{version:'kjv',book:v.book,chapter:String(v.chapter),verse:v.verse}})}/><Button label="Today’s Bible reading plan" outline onPress={()=>router.push({pathname:'/bible-plan',params:{day:String(planDay(date))}})}/><Button label="Create verse image" onPress={()=>router.push({pathname:'/scripture-share',params:{text:v.text,reference:v.reference+' · KJV',label:'Verse of the day'}})}/><Button label="Share text" outline onPress={()=>run(textShare)}/>{read&&<Txt color={C.accent} bold>✓ Today’s verse read · daily streak complete.</Txt>}</Card>
}
