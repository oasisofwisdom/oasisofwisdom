import React,{useCallback,useState} from 'react';
import {router,useFocusEffect} from 'expo-router';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {useOasis} from '../lib/state';
import {positionKey} from '../lib/playback';
import {Card,Section,Txt,Button,C,run} from './ui';
export function ContinueReading(){const a=useOasis(),scope=String(a.account?.user_id||'guest'),[audioId,setAudioId]=useState(''),[bible,setBible]=useState<any>(null);
 useFocusEffect(useCallback(()=>{let live=true;void Promise.resolve().then(async()=>{const [r,b]=await Promise.all([AsyncStorage.getItem('oasis-audio-recent:'+scope),AsyncStorage.getItem('oasis-bible-last')]);if(!live)return;setBible(b?JSON.parse(b):null);let id=r||'';if(id&&Number(await AsyncStorage.getItem(positionKey(scope,id)))<=0)id='';if(live)setAudioId(id)}).catch(()=>{});return()=>{live=false}},[scope]));
 const pdf=Object.entries(a.reading.pdf).filter(([,x])=>x.page>0&&x.page<x.total).sort((x,y)=>y[1].updated-x[1].updated)[0],doc=pdf&&(a.data.lib.find(x=>String(x.id)===pdf[0])||a.downloads.find(x=>x.id===pdf[0])?.item),audio=[...(a.data.media.podcast_episodes||[]),...a.downloads.filter(x=>x.kind==='audio').map(x=>x.item)].find((x:any)=>String(x.id)===audioId);
 if(!doc&&!audio&&!bible)return null;
 return <><Section title="Continue where you stopped"/>{audio&&<Card><Txt color={C.muted} size={12}>AUDIO SERMON</Txt><Txt bold>{audio.title}</Txt><Button label="Resume listening" onPress={()=>run(async()=>{await a.play(audio);router.push('/now-playing')})}/></Card>}{doc&&pdf&&<Card><Txt color={C.muted} size={12}>DIGITAL LIBRARY · PAGE {pdf[1].page}</Txt><Txt bold>{doc.title}</Txt><Button label="Continue reading" onPress={()=>router.push({pathname:'/pdf-reader',params:{id:pdf[0]}})}/></Card>}{bible&&<Card><Txt color={C.muted} size={12}>BIBLE</Txt><Txt bold>{bible.code} {bible.chapter}{bible.verse?':'+bible.verse:''}</Txt><Button label="Resume Bible" onPress={()=>router.push({pathname:'/bible',params:{book:bible.code,chapter:String(bible.chapter),version:bible.version,verse:bible.verse||''}})}/></Card>}</>
}
