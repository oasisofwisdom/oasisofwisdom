import React,{useState} from 'react';
import {Pressable,View} from 'react-native';
import {Button,Card,Icon,Input,Txt,C,s} from './ui';
import type {Item} from '../lib/api';
import {formatWAT} from '../lib/staff';

export function StaffDisclosure({title,summary,children,initialOpen=false}:{title:string;summary?:string;children:React.ReactNode;initialOpen?:boolean}){
 const [open,setOpen]=useState(initialOpen);
 return <Card><Pressable accessibilityRole="button" accessibilityState={{expanded:open}} onPress={()=>setOpen(v=>!v)} style={s.rowBetween}><View style={{flex:1,minWidth:0}}><Txt bold>{title}</Txt>{summary&&<Txt color={C.muted} size={12}>{summary}</Txt>}</View><Icon name={open?'chevron-up':'chevron-down'} color={C.muted}/></Pressable>{open&&<View style={{gap:10}}>{children}</View>}</Card>;
}
export function StaffPicker({title,rows,value,onSelect,label,empty,initialOpen=false}:{title:string;rows:Item[];value?:string;onSelect:(row:Item)=>void;label:(row:Item)=>string;empty?:string;initialOpen?:boolean}){
 const [open,setOpen]=useState(initialOpen),[query,setQuery]=useState(''),[limit,setLimit]=useState(12);
 const selected=rows.find(r=>String(r.id)===value),found=rows.filter(r=>label(r).toLowerCase().includes(query.toLowerCase()));
 return <Card><Pressable accessibilityRole="button" accessibilityState={{expanded:open}} style={s.rowBetween} onPress={()=>{setOpen(v=>!v);setQuery('');setLimit(12)}}><View style={{flex:1,minWidth:0}}><Txt bold>{title}</Txt><Txt color={C.muted} size={12}>{selected?label(selected):rows.length+' available'}</Txt></View><Icon name={open?'chevron-up':'chevron-down'} color={C.muted}/></Pressable>{open&&<><Input value={query} onChange={v=>{setQuery(v);setLimit(12)}} placeholder="Search this list"/>{found.slice(0,limit).map((r,i)=><Button key={String(r.id)+':'+i} label={label(r)} outline={String(r.id)!==value} onPress={()=>{setOpen(false);onSelect(r)}}/>)}{!found.length&&<Txt color={C.muted}>{empty||'No matching records'}</Txt>}{found.length>limit&&<Button label={'Show more ('+(found.length-limit)+')'} outline onPress={()=>setLimit(n=>n+12)}/>}</>}</Card>;
}
export const programmeLabel=(p:Item)=>p.title+' · '+formatWAT(p.starts_at);
export function separateProgrammes(rows:Item[],now=Date.now()){
 const today=new Date(now+3600000).toISOString().slice(0,10);
 const past=(p:Item)=>!!(p.archived||p.attendance_complete||p.complete)||(!p.active&&(!p.checkin_open||Date.parse(p.starts_at)<now-86400000)&&Date.parse(p.ends_at||p.starts_at)<Date.parse(today+'T00:00:00+01:00'));
 const upcoming=rows.filter(p=>!past(p)).sort((a,b)=>Number(!!b.active)-Number(!!a.active)||Date.parse(a.starts_at)-Date.parse(b.starts_at));
 const archive=rows.filter(past).sort((a,b)=>Date.parse(b.starts_at)-Date.parse(a.starts_at));
 return {upcoming,archive};
}
