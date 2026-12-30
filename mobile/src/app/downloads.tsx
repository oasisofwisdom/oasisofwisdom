import React from 'react';
import {View,Alert,Platform} from 'react-native';
import {router} from 'expo-router';
import * as Sharing from 'expo-sharing';
import {File} from 'expo-file-system';
import {useOasis} from '../lib/state';
import {Screen,Card,Txt,Icon,Button,Empty,run,s,C} from '../components/ui';
export default function Downloads(){const a=useOasis();return <Screen subtitle="Available when you have no internet connection." refreshable={false}>{!a.downloads.length&&<Empty>Download a podcast, devotional or PDF to find it here.</Empty>}{a.downloads.map(d=><Card key={d.kind+d.id}><View style={s.row}><View style={s.tileIcon}><Icon name={d.kind==='audio'?'headset-outline':'book-outline'}/></View><View style={{flex:1}}><Txt bold>{d.title}</Txt><Txt color={C.muted} size={12}>{d.kind==='audio'?'Audio sermon':d.kind==='pdf'?'PDF publication':'Devotional'}</Txt></View></View><View style={{flexDirection:'row',gap:8,flexWrap:'wrap'}}><Button label={d.kind==='audio'?'Play':'Open'} onPress={()=>d.kind==='audio'?run(()=>{if(!d.uri||!new File(d.uri).exists)throw new Error('Download missing. Remove it and download again.');return a.play(d.item,d.uri).then(()=>router.push("/now-playing"))}):d.kind==='devotional'?router.push({pathname:'/reader',params:{id:d.id}}):router.push({pathname:"/pdf-reader",params:{id:d.id}})}/><Button label="Remove" outline onPress={()=>Alert.alert('Remove download?','You can download it again while online.',[{text:'Cancel'},{text:'Remove',style:'destructive',onPress:()=>run(()=>a.removeDownload(d.id))}])}/></View></Card>)}</Screen>}
