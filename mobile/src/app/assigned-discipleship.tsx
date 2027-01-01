import React,{useCallback,useState} from 'react';
import {useFocusEffect} from 'expo-router';
import {useOasis} from '../lib/state';
import {rpc,Item} from '../lib/api';
import {Screen,Title,Txt,Card,Button,Empty} from '../components/ui';
import {useAppTheme} from '../components/appearance';
export default function AssignedDiscipleship(){
 useAppTheme();const a=useOasis(),uid=a.account?.user_id,online=!!uid&&!a.offlineAccount,[result,setResult]=useState<{uid:string;courses:Item[];error?:string}|null>(null),[selected,setSelected]=useState<string|null>(null);
 useFocusEffect(useCallback(()=>{let live=true;setResult(null);setSelected(null);if(online&&uid){void rpc('oasis_discipleship',{action:'catalog',payload:{}}).then(rows=>{if(live)setResult({uid,courses:Array.isArray(rows)?rows:[]})}).catch(e=>{if(live)setResult({uid,courses:[],error:e.message})})}return()=>{live=false;setResult(null);setSelected(null)}},[online,uid]));
 if(!online)return <Screen title="My assigned programmes" refreshable={false}><Empty>Connect and sign in with your verified membership to view assigned programmes.</Empty></Screen>;
 const loaded=result?.uid===uid?result:null,rows=loaded?.courses||[],current=rows.find(c=>c.id===selected);
 return <Screen title={current?.title||'My assigned programmes'} subtitle="Programmes for your membership or department." refreshable={false}>{!loaded?<Empty>Loading assigned programmes…</Empty>:loaded.error?<Empty>{loaded.error}</Empty>:current?<><Card><Txt>{current.description}</Txt></Card>{(current.lessons||[]).map((l:Item,i:number)=><Card key={i}><Title size={20}>Lesson {i+1} · {l.title}</Title>{!!l.scripture&&<Txt>{l.scripture}</Txt>}<Txt>{l.body}</Txt></Card>)}<Button label="All assigned programmes" outline onPress={()=>setSelected(null)}/></>:rows.length?rows.map(c=><Card key={c.id}><Title size={22}>{c.title}</Title><Txt>{c.description}</Txt><Button label="Open programme" onPress={()=>setSelected(c.id)}/></Card>):<Empty>No published programmes are assigned to your verified membership or department.</Empty>}</Screen>
}
