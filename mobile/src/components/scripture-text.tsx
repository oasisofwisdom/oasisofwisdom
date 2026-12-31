import React from 'react';
import {Text} from 'react-native';
import {router} from 'expo-router';
import {Txt,C} from './ui';
import {scriptureRefs} from '../lib/scripture-refs';
export function ScriptureText({value,size=15,style,color,bold,lines}:{value:string;size?:number;style?:any;color?:string;bold?:boolean;lines?:number}){const text=String(value||''),refs=scriptureRefs(text);let at=0;const children:React.ReactNode[]=[];for(const r of refs){children.push(text.slice(at,r.start),<Text key={r.start} style={{color:color||C.accent,textDecorationLine:'underline',fontWeight:'600'}} accessibilityRole="link" onPress={()=>router.push({pathname:'/bible',params:{book:r.book,chapter:String(r.chapter),verse:r.verse}})}>{r.label}</Text>);at=r.end}children.push(text.slice(at));return <Txt size={size} style={style} color={color} bold={bold} lines={lines}>{children}</Txt>}
