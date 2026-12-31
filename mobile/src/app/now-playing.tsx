import {useAppTheme} from '../components/appearance';
import React,{useState} from 'react';
import {View,Pressable,Share,ScrollView,useWindowDimensions} from 'react-native';
import Slider from '@react-native-community/slider';
import {router} from 'expo-router';
import {LinearGradient} from 'expo-linear-gradient';
import {SafeAreaView} from 'react-native-safe-area-context';
import {useOasis} from '../lib/state';
import {C,Icon,Txt,Title,IconButton,Button,run,s} from '../components/ui';
import {ops,https} from '../lib/api';
import {Artwork} from '../components/artwork';
import {sermonLink,videoFor} from '../lib/sermons';
const clock=(n:number)=>{const m=Math.max(0,Math.floor(n||0));return Math.floor(m/60)+':'+String(m%60).padStart(2,'0')};
export default function NowPlaying(){useAppTheme();const a=useOasis(),[seeking,setSeeking]=useState<number|null>(null),[speed,setSpeed]=useState(1),[busy,setBusy]=useState(false),{width:w,height:h}=useWindowDimensions();
 if(!a.track)return <SafeAreaView style={{flex:1,backgroundColor:C.cream,padding:24,gap:16}}><Title>No sermon playing</Title><Button label="Browse messages" onPress={()=>router.replace('/media')}/></SafeAreaView>;
 const track=a.track,video=videoFor(track,a.data.media),duration=Math.max(0,a.audio.duration||0),position=seeking??Math.min(duration||Infinity,a.audio.currentTime||0);
 const next=()=>{const arr=a.data.media.podcast_episodes||[],i=arr.findIndex((x:any)=>x.id===track.id);if(i>=0&&arr[i+1])run(()=>a.play(arr[i+1]));};
 const changeSpeed=()=>{const rates=[1,1.25,1.5,1.75,2,.75],r=rates[(rates.indexOf(speed)+1)%rates.length];a.player.setPlaybackRate(r);setSpeed(r)};
 return <LinearGradient colors={['#29402C','#101512','#101512']} style={{flex:1}}><SafeAreaView edges={['top','bottom']} style={{flex:1}}><ScrollView showsVerticalScrollIndicator={false} contentContainerStyle={{flexGrow:1,paddingHorizontal:25,paddingTop:6,justifyContent:'space-between',paddingBottom:22,gap:9}}>
 <View style={s.rowBetween}><IconButton name="chevron-down" label="Close now playing" onPress={()=>router.back()}/><Txt size={12} bold color={C.muted}>NOW PLAYING</Txt><IconButton name="share-social-outline" label="Share" onPress={()=>run(()=>Share.share({message:track.title+'\n'+sermonLink('audio',track)}))}/></View>
 <View style={{alignItems:'center',marginTop:10}}><Artwork item={track} media={a.data.media} kind='audio' style={{width:Math.min(w-60,h*(video?.videoId ? .25 : .31),310),height:Math.min(w-60,h*(video?.videoId ? .25 : .31),310),borderRadius:20}}/></View>
 <View style={{gap:7,marginTop:10}}><Txt color={C.accent} size={12} bold>OASIS SERMONS</Txt><Txt size={26} bold lines={3}>{track.title}</Txt><Txt color={C.muted}>Oasis of Wisdom Bible Church</Txt></View>
 {video&&<Button label="Watch video version" icon="play-circle-outline" outline onPress={()=>{a.player.pause();router.push({pathname:"/video",params:{id:video.videoId,title:video.title||track.title}})}}/>}<View style={{gap:0}}><Slider value={position} minimumValue={0} maximumValue={duration||1} minimumTrackTintColor={C.accent} maximumTrackTintColor={C.line} thumbTintColor={C.accent} onSlidingStart={setSeeking} onValueChange={v=>{if(seeking!==null)setSeeking(v)}} onSlidingComplete={v=>{a.player.seekTo(v);setSeeking(null)}}/><View style={s.rowBetween}><Txt size={12} color={C.muted}>{clock(position)}</Txt><Txt size={12} color={C.muted}>{clock(duration)}</Txt></View></View>
 <View style={{flexDirection:'row',justifyContent:'space-around',alignItems:'center'}}><Pressable accessibilityRole="button" accessibilityLabel="Rewind fifteen seconds" onPress={()=>a.player.seekTo(Math.max(0,position-15))} style={{alignItems:'center',padding:10}}><Icon name="play-back-outline" size={27}/><Txt size={10}>15s</Txt></Pressable><Pressable accessibilityRole="button" accessibilityLabel={a.audio.playing?'Pause':'Play'} onPress={()=>a.audio.playing?a.player.pause():a.player.play()} style={{width:76,height:76,borderRadius:38,alignItems:'center',justifyContent:'center',backgroundColor:C.accent}}><Icon name={a.audio.playing?'pause':'play'} size={35} color="#142319"/></Pressable><Pressable accessibilityRole="button" accessibilityLabel="Forward fifteen seconds" onPress={()=>a.player.seekTo(Math.min(duration||position+15,position+15))} style={{alignItems:'center',padding:10}}><Icon name="play-forward-outline" size={27}/><Txt size={10}>15s</Txt></Pressable></View>
 <View style={{flexDirection:'row',justifyContent:'space-between',alignItems:'center'}}><Pressable accessibilityRole="button" onPress={changeSpeed} style={{padding:10}}><Txt bold>{speed}×</Txt></Pressable><IconButton name="play-skip-forward-outline" label="Next sermon" onPress={next}/><IconButton name="bookmark-outline" label="Save sermon" onPress={()=>a.account?run(()=>ops('save_sermon',{title:track.title,url:track.audio}),'Saved to My Oasis.'):router.push('/profile')}/><IconButton name={a.downloads.some(d=>d.id===track.id)?'checkmark-circle-outline':'download-outline'} label="Download for offline" onPress={()=>{if(busy||a.downloads.some(d=>d.id===track.id))return;setBusy(true);run(()=>a.saveOffline('audio',track),'Downloaded.').finally(()=>setBusy(false))}}/></View>
 {busy&&<Txt size={12} color={C.muted}>Downloading sermon…</Txt>}
 </ScrollView></SafeAreaView></LinearGradient>}
