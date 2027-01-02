import {useAppTheme} from '../components/appearance';
import React,{useCallback,useState} from 'react';
import {View,Platform,Linking,Share,ScrollView,useWindowDimensions} from 'react-native';
import {router,Stack,useFocusEffect,useLocalSearchParams} from 'expo-router';
import {Screen,Title,Txt,Button,Card,C,run} from '../components/ui';
import {SafeAreaView} from 'react-native-safe-area-context';
import {useOasis} from '../lib/state';
import {validVideo,ops} from '../lib/api';
import {audioFor} from '../lib/media-match';
import {sermonShareLink} from '../lib/sermons';
import {SermonNotes} from '../components/sermon-notes';
import {useVideoSession} from '../components/video-session';
import {useNoteScroll} from '../components/note-scroll';
export default function Video(){
 useAppTheme();const p=useLocalSearchParams<{id:string,title:string,live?:string}>(),a=useOasis(),player=useVideoSession(),[takingNotes,setTakingNotes]=useState(false),[openedNotes,setOpenedNotes]=useState(false),[landscape,setLandscape]=useState(false),{width,height}=useWindowDimensions();
 const {scroll:noteScroll,focus:noteFocus,schedule:noteSchedule}=useNoteScroll();
 const id=p.id,title=p.title||'Oasis sermon',video=(a.data.media.videos||[]).find((x:any)=>x.videoId===id)||{videoId:id,title},episode=audioFor(video,a.data.media.podcast_episodes||[]);
 const {open}=player;
 useFocusEffect(useCallback(()=>{if(validVideo(id)){open({id,title,live:p.live})}},[open,id,title,p.live]));
 if(!validVideo(id))return <Screen><Txt>Invalid video.</Txt><Button label="Back to messages" onPress={()=>router.replace('/media')}/></Screen>;
 const horizontal=width>height;
 return <SafeAreaView edges={['bottom']} style={{flex:1,backgroundColor:C.cream}}>
 <Stack.Screen options={{orientation:landscape?'landscape':(Platform.OS==='ios'?'default':'portrait'),headerShown:false}}/>
 {Platform.OS==='web'&&<Card><Txt>Watch using the dedicated My Oasis PWA.</Txt><Button label="Open My Oasis" onPress={()=>run(()=>Linking.openURL('https://www.oowbc.com.ng/app/?view=video&id='+id))}/></Card>}
 <ScrollView ref={noteScroll} onLayout={noteSchedule} keyboardShouldPersistTaps="handled" contentContainerStyle={{padding:16,gap:12,paddingBottom:26,width:'100%',alignSelf:'stretch'}}>
 {!takingNotes&&!horizontal&&<Title size={23}>{title}</Title>}
 <View style={{flexDirection:'row',flexWrap:'wrap',gap:8}}><Button label={takingNotes?'Hide sermon notes':'Take sermon notes'} icon="create-outline" outline onPress={()=>{setOpenedNotes(true);setTakingNotes(x=>!x);}}/>{Platform.OS==='android'&&<Button label={landscape||horizontal?'Portrait view':'Landscape video'} icon={landscape||horizontal?'contract-outline':'expand-outline'} outline onPress={()=>setLandscape(!horizontal&&!landscape)}/>}</View>
 {openedNotes&&<View style={{display:takingNotes?'flex':'none'}}><SermonNotes key={id} onFocus={noteFocus} title={title} reference={episode?'sermon:audio:'+String(episode.id).slice(0,100):'sermon:video:'+id}/></View>}
 {!takingNotes&&<>{a.played['video:'+id]&&<Txt color={C.accent} bold>Watched</Txt>}{player.failed&&<Txt color={C.muted}>YouTube could not embed this video. You may open it in YouTube.</Txt>}{episode?<Button label="Listen to audio" icon="headset-outline" onPress={()=>run(async()=>{player.close();await a.play(episode);router.replace('/now-playing')})}/>:<Button label="Browse audio sermons" icon="headset-outline" outline onPress={()=>router.push('/media')}/>}<Button label="Share message" icon="share-social-outline" outline onPress={()=>run(async()=>Share.share({message:title+'\n'+await sermonShareLink('video',{videoId:id,title})}))}/><Button label="Open in YouTube" outline onPress={()=>{player.pause();run(()=>Linking.openURL('https://www.youtube.com/watch?v='+id))}}/>{a.account&&<Button label="Save to My Oasis" icon="bookmark-outline" onPress={()=>run(async()=>{await ops('save_sermon',{title,url:'https://www.youtube.com/watch?v='+id});await a.refreshMember()},'Saved.')}/>}<Txt size={12} color={C.muted}>You can keep watching as you browse My Oasis. YouTube video pauses when the app is minimized; use the audio version for background listening.</Txt></>}
 </ScrollView>
 </SafeAreaView>
}
