import React,{useEffect,useState} from 'react';
import {View} from 'react-native';
import {JournalEntry} from '../lib/journal';
import {getChapter,versions,Version} from '../lib/bibles';
import {C,Txt,serif} from './ui';
export const verseColor=(color:string)=>({gold:'#856B2D55',green:'#39865755',blue:'#467BA355',rose:'#AE526A55'} as Record<string,string>)[color];
export function SavedVerseText({entry}:{entry:JournalEntry}){
 const [text,setText]=useState(''),[failed,setFailed]=useState(false);
 useEffect(()=>{let active=true;void Promise.resolve().then(()=>{if(!active)return;setText('');setFailed(false);const [version,book,chapter,verse]=entry.ref.split(':');if(!Object.hasOwn(versions,version)){setFailed(true);return}getChapter(book,Number(chapter),version as Version).then(rows=>{const found=rows.find((v:any,i:number)=>String(Array.isArray(v)?v[0]:i+1)===verse);if(active){if(found)setText(String(Array.isArray(found)?found[1]:found));else setFailed(true)}}).catch(()=>{if(active)setFailed(true)})});return()=>{active=false}},[entry.ref]);
 return <View style={{backgroundColor:verseColor(entry.color)||C.light,borderRadius:10,padding:12}}><Txt style={{fontFamily:serif}} size={18}>{text|| (failed?'Verse text unavailable. Connect to the internet or download this Bible translation.':'Loading verse…')}</Txt></View>
}
