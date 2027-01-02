import React,{useState} from 'react';
import {Pressable,View} from 'react-native';
import {Button,Txt,C} from './ui';
const pad=(n:number)=>String(n).padStart(2,'0');
const today=()=>new Date(Date.now()+3600000).toISOString().slice(0,10);
export function WATDateTime({date,time,onDate,onTime}:{date:string;time:string;onDate:(v:string)=>void;onTime:(v:string)=>void}){
 const [open,setOpen]=useState<'date'|'time'|null>(null),[month,setMonth]=useState(()=>new Date((date||today()).slice(0,7)+'-01T12:00:00Z'));
 const match=time.match(/^(\d+):(\d+)\s*(AM|PM)$/i),hour=Number(match?.[1]||7),minute=Number(match?.[2]||0),period=match?.[3]||'AM';
 const chooseTime=(h:number,m:number,p:string)=>onTime(h+':'+pad(m)+' '+p);
 const y=month.getUTCFullYear(),m=month.getUTCMonth(),offset=new Date(Date.UTC(y,m,1)).getUTCDay(),days=new Date(Date.UTC(y,m+1,0)).getUTCDate();
 const shift=(n:number)=>setMonth(new Date(Date.UTC(y,m+n,1,12)));
 return <View style={{gap:8}}><Txt bold>Date and time (West Africa Time)</Txt>
 <Button label={date?date:'Choose date'} outline onPress={()=>{if(date)setMonth(new Date(date.slice(0,7)+'-01T12:00:00Z'));setOpen(open==='date'?null:'date')}}/>
 {open==='date'&&<View style={{gap:8,borderWidth:1,borderColor:C.line,borderRadius:12,padding:8}}>
 <View style={{flexDirection:'row',justifyContent:'space-between',alignItems:'center'}}><Button label="‹" outline onPress={()=>shift(-1)}/><Txt bold>{month.toLocaleDateString('en-NG',{month:'long',year:'numeric',timeZone:'UTC'})}</Txt><Button label="›" outline onPress={()=>shift(1)}/></View>
 <View style={{flexDirection:'row',flexWrap:'wrap'}}>{['Su','Mo','Tu','We','Th','Fr','Sa'].map(d=><View key={d} style={{width:'14.28%',alignItems:'center',paddingVertical:5}}><Txt size={12} color={C.muted}>{d}</Txt></View>)}{Array.from({length:offset+days},(_,i)=>{const day=i-offset+1,v=y+'-'+pad(m+1)+'-'+pad(day);return <View key={i} style={{width:'14.28%',padding:1}}>{day>0&&<Pressable accessibilityRole="button" accessibilityLabel={v} accessibilityState={{selected:date===v}} onPress={()=>{onDate(v);setOpen('time')}} style={{minHeight:36,alignItems:'center',justifyContent:'center',borderRadius:8,backgroundColor:date===v?C.accent:'transparent'}}><Txt color={date===v?C.onAccent:C.ink}>{day}</Txt></Pressable>}</View>})}</View>
 <Button label="Today" outline onPress={()=>{onDate(today());setOpen('time')}}/></View>}
 <Button label={time||'Choose time'} outline onPress={()=>{if(!time)chooseTime(7,0,'AM');setOpen(open==='time'?null:'time')}}/>
 {open==='time'&&<View style={{gap:8,borderWidth:1,borderColor:C.line,padding:8,borderRadius:12}}><Txt bold>Hour</Txt><View style={{flexDirection:'row',flexWrap:'wrap',gap:6}}>{Array.from({length:12},(_,i)=>i+1).map(h=><Button key={h} label={String(h)} outline={hour!==h} onPress={()=>chooseTime(h,minute,period)}/>)}</View><Txt bold>Minute</Txt><View style={{flexDirection:'row',gap:8,alignItems:'center',justifyContent:'space-between'}}><Button label="− 1" outline onPress={()=>chooseTime(hour,(minute+59)%60,period)}/><Txt bold>{pad(minute)}</Txt><Button label="+ 1" outline onPress={()=>chooseTime(hour,(minute+1)%60,period)}/></View><View style={{flexDirection:'row',flexWrap:'wrap',gap:6}}>{[0,15,30,45].map(m=><Button key={m} label={pad(m)} outline={minute!==m} onPress={()=>chooseTime(hour,m,period)}/>)}</View><View style={{flexDirection:'row',gap:8}}>{['AM','PM'].map(p=><Button key={p} label={p} outline={period!==p} onPress={()=>chooseTime(hour,minute,p)}/>)}</View><Button label="Done" onPress={()=>setOpen(null)}/></View>}
 </View>
}
