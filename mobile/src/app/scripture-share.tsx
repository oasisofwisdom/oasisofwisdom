import React from 'react';
import {useLocalSearchParams} from 'expo-router';
import {Screen,Empty} from '../components/ui';
import {useAppTheme} from '../components/appearance';
import {ScriptureImage} from '../components/scripture-image';
export default function ScriptureShare(){useAppTheme();const p=useLocalSearchParams<{text?:string;reference?:string;label?:string}>();const text=typeof p.text==='string'?p.text:'',reference=typeof p.reference==='string'?p.reference:'';return <Screen title="Share Scripture" refreshable={false}>{text&&reference?<ScriptureImage text={text.slice(0,5000)} reference={reference.slice(0,160)} label={p.label==='Verse of the day'?'Verse of the day':'Scripture'}/>:<Empty>Select a Bible verse to create an image.</Empty>}</Screen>}
