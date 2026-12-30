import React from 'react';
import {View,Pressable} from 'react-native';
import {Tabs} from 'expo-router';
import {C,Icon,Txt,IconButton,s} from '../../components/ui';
import {useOasis} from '../../lib/state';
export default function TabsLayout(){const a=useOasis();return <View style={{flex:1,backgroundColor:C.cream}}>{a.track&&<View style={{backgroundColor:C.deep,paddingHorizontal:17,paddingVertical:9,flexDirection:'row',alignItems:'center',gap:10}}><Icon name="musical-notes" color="#E9CF92"/><View style={{flex:1}}><Txt size={12} color="#fff" bold lines={1}>{a.track.title}</Txt><Txt size={11} color="#C3D4C7">{Math.floor(a.audio.currentTime/60)}:{String(Math.floor(a.audio.currentTime%60)).padStart(2,'0')}</Txt></View><Pressable accessibilityLabel="Rewind 15 seconds" onPress={()=>a.player.seekTo(Math.max(0,a.audio.currentTime-15))}><Icon name="play-back" color="#fff"/></Pressable><Pressable accessibilityLabel={a.audio.playing?'Pause':'Play'} onPress={()=>a.audio.playing?a.player.pause():a.player.play()}><Icon size={29} name={a.audio.playing?'pause-circle':'play-circle'} color="#fff"/></Pressable><Pressable accessibilityLabel="Forward 15 seconds" onPress={()=>a.player.seekTo(Math.min(a.audio.duration||a.audio.currentTime+15,a.audio.currentTime+15))}><Icon name="play-forward" color="#fff"/></Pressable><Pressable accessibilityLabel="Close player" onPress={a.stop}><Icon name="close" color="#fff"/></Pressable></View>}<Tabs screenOptions={{headerShown:false,tabBarActiveTintColor:C.dark,tabBarInactiveTintColor:'#78857E',tabBarStyle:{backgroundColor:'#fff',borderTopColor:C.line,paddingTop:5},tabBarLabelStyle:{fontSize:11,fontWeight:'600'}}}>
<Tabs.Screen name="index" options={{title:'Home',tabBarIcon:({color})=><Icon name="home-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="media" options={{title:'Media',tabBarIcon:({color})=><Icon name="play-circle-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="word" options={{title:'Grow',tabBarIcon:({color})=><Icon name="book-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="events" options={{title:'Church',tabBarIcon:({color})=><Icon name="calendar-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="profile" options={{title:'My Oasis',tabBarIcon:({color})=><Icon name="person-circle-outline" color={String(color||C.muted)}/>}}/>
</Tabs></View>}
