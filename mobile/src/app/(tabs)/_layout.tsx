import {useAppTheme} from '../../components/appearance';
import React from 'react';
import {View,Pressable} from 'react-native';
import {Tabs,router} from 'expo-router';
import {BottomTabBar,BottomTabBarProps} from 'expo-router/js-tabs';
import {C,Icon,Txt} from '../../components/ui';
import {useOasis} from '../../lib/state';
import {useVideoSession} from '../../components/video-session';
import {Artwork} from '../../components/artwork';
import {useResponsive} from '../../components/responsive';
export function MiniPlayer(){useAppTheme();const a=useOasis(),video=useVideoSession();if(!a.track||video.session)return null;const progress=a.audio.duration>0?Math.max(0,Math.min(1,a.audio.currentTime/a.audio.duration)):0;
return <View style={{paddingHorizontal:10,paddingTop:5,paddingBottom:4,backgroundColor:C.cream}}><View style={{backgroundColor:C.light,borderRadius:12,overflow:'hidden'}}><View style={{flexDirection:'row',alignItems:'center',padding:8,gap:11}}><Pressable accessibilityRole="button" accessibilityLabel="Open now playing" onPress={()=>router.push('/now-playing')} style={{flex:1,flexDirection:'row',alignItems:'center',gap:10}}><Artwork item={a.track} media={a.data.media} kind='audio' compact style={{width:46,height:46,borderRadius:7}}/><View style={{flex:1}}><Txt size={13} bold lines={1}>{a.track.title}</Txt><Txt size={11} color={C.muted}>Oasis Sermons</Txt></View></Pressable><Pressable accessibilityRole="button" accessibilityLabel={a.audio.playing?'Pause':'Play'} onPress={()=>a.audio.playing?a.player.pause():a.player.play()} style={{width:42,height:44,alignItems:'center',justifyContent:'center'}}><Icon size={29} name={a.audio.playing?'pause':'play'} color={C.ink}/></Pressable><Pressable accessibilityRole="button" accessibilityLabel="Close player" onPress={a.stop} style={{width:34,height:44,alignItems:'center',justifyContent:'center'}}><Icon name="close" color={C.muted}/></Pressable></View><View style={{height:2,backgroundColor:C.line}}><View style={{height:2,width:(progress*100)+'%',backgroundColor:C.accent}}/></View></View></View>}
function TabsBar(props:BottomTabBarProps){return <View style={{backgroundColor:C.cream,width:'100%',alignSelf:'stretch'}}><MiniPlayer/><BottomTabBar {...props}/></View>}
export default function TabsLayout(){useAppTheme();const layout=useResponsive();return <Tabs safeAreaInsets={{left:layout.insets.left,right:layout.insets.right,bottom:layout.insets.bottom}} tabBar={props=><TabsBar {...props}/>} screenOptions={{headerShown:false,tabBarActiveTintColor:C.accent,tabBarInactiveTintColor:C.muted,tabBarStyle:{backgroundColor:C.cream,borderTopColor:C.line,paddingTop:5},tabBarLabelPosition:'below-icon',tabBarLabelStyle:{fontSize:layout.compact?10:11,fontWeight:'600'},tabBarItemStyle:{minWidth:0,flex:1}}}>
<Tabs.Screen name="index" options={{title:'Discover',tabBarIcon:({color})=><Icon name="home-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="media" options={{title:layout.width<500?'Media':'Watch & Listen',tabBarIcon:({color})=><Icon name="play-circle-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="word" options={{title:'Grow',tabBarIcon:({color})=><Icon name="book-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="events" options={{title:'Church',tabBarIcon:({color})=><Icon name="calendar-outline" color={String(color||C.muted)}/>}}/>
<Tabs.Screen name="profile" options={{title:'My Oasis',tabBarIcon:({color})=><Icon name="person-circle-outline" color={String(color||C.muted)}/>}}/>
</Tabs>}
