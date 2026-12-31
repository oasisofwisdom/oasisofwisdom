import {useAppTheme} from '../components/appearance';
import React,{useMemo,useRef,useState,useEffect} from 'react';
import {View,Platform,Linking,Share,ScrollView,useWindowDimensions} from 'react-native';
import {WebView,type WebViewProps,type WebViewMessageEvent} from 'react-native-webview';
import {router,Stack,useLocalSearchParams} from 'expo-router';
import {Screen,Title,Txt,Button,Card,C,run} from '../components/ui';
import {SafeAreaView} from 'react-native-safe-area-context';
import {useOasis} from '../lib/state';
import {validVideo,count,ops} from '../lib/api';
import {audioFor} from '../lib/media-match';
import {sermonLink} from '../lib/sermons';
import {SermonNotes} from '../components/sermon-notes';
const VideoWebView=WebView as unknown as React.ComponentType<WebViewProps & React.RefAttributes<WebView>>;
export default function Video(){
 useAppTheme();const p=useLocalSearchParams<{id:string,title:string,live?:string}>(),a=useOasis(),recorded=useRef(false),[failed,setFailed]=useState(false),[takingNotes,setTakingNotes]=useState(false),[openedNotes,setOpenedNotes]=useState(false),web=useRef<WebView>(null),[landscape,setLandscape]=useState(false),{width,height}=useWindowDimensions();
 const id=p.id,title=p.title||'Oasis sermon',video=(a.data.media.videos||[]).find((x:any)=>x.videoId===id)||{videoId:id,title},episode=audioFor(video,a.data.media.podcast_episodes||[]);
 const source=useMemo(()=>({html:'<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#000"><div id="player"></div><script src="https://www.youtube.com/iframe_api"></script><script>function onYouTubeIframeAPIReady(){window.oasisVideoPlayer=new YT.Player("player",{width:"100%",height:"100%",videoId:"'+(validVideo(id)?id:'')+'",playerVars:{playsinline:1,origin:"https://www.oowbc.com.ng"},events:{onStateChange:function(e){if(e.data===1)window.ReactNativeWebView.postMessage("playing")},onError:function(){window.ReactNativeWebView.postMessage("error")}}})}</script><style>html,body,#player,iframe{width:100%;height:100%;margin:0}</style></body></html>',baseUrl:'https://www.oowbc.com.ng'}),[id]);
 useEffect(()=>{recorded.current=false;void Promise.resolve().then(()=>{setFailed(false);setTakingNotes(false);setOpenedNotes(false);setLandscape(false)})},[id]);
 if(!validVideo(id))return <Screen><Txt>Invalid video.</Txt></Screen>;
 const horizontal=width>height;const maxVideoWidth=Math.min(width-32,1050);const playerHeight=horizontal?Math.max(140,Math.min(height-110,maxVideoWidth*9/16)):Math.min(460,maxVideoWidth*9/16);
 return <SafeAreaView edges={horizontal?['top','bottom','left','right']:['bottom']} style={{flex:1,backgroundColor:C.cream}}>
 <Stack.Screen options={{orientation:landscape?'landscape':'portrait',headerShown:!horizontal}}/>
 <View style={{backgroundColor:C.cream,paddingHorizontal:16,paddingTop:8,paddingBottom:8,gap:10,width:'100%',maxWidth:1100,alignSelf:'center'}}>
 {!horizontal&&<Title size={takingNotes?20:26}>{title}</Title>}
 {Platform.OS==='web'?<Card><Txt>Use the installed My Oasis app to watch here.</Txt></Card>:<View style={{height:playerHeight,backgroundColor:'#000',borderRadius:16,overflow:'hidden'}}><VideoWebView ref={web} source={source} javaScriptEnabled allowsFullscreenVideo allowsInlineMediaPlayback mediaPlaybackRequiresUserAction originWhitelist={['https://*','about:blank']} onMessage={(e:WebViewMessageEvent)=>{if(e.nativeEvent.data==='playing'){a.player.pause();if(!recorded.current){recorded.current=true;a.markPlayed('video',id);if(a.analytics)void count(p.live==='1'?'live_play':'video_play','media',id)}}if(e.nativeEvent.data==='error')setFailed(true)}} onError={()=>setFailed(true)}/></View>}
 <View style={{flexDirection:'row',flexWrap:'wrap',gap:8,justifyContent:horizontal?'center':'flex-start'}}>{!horizontal&&<Button label={takingNotes?'Hide sermon notes':'Take sermon notes'} icon="create-outline" outline onPress={()=>{setOpenedNotes(true);setTakingNotes(x=>!x)}}/>}{Platform.OS==='android'&&<Button label={landscape||horizontal?'Portrait view':'Landscape video'} icon={landscape||horizontal?'contract-outline':'expand-outline'} outline onPress={()=>setLandscape(!horizontal&&!landscape)}/>}</View>
 </View>
 <ScrollView style={{flex:1,display:horizontal?'none':'flex'}} keyboardShouldPersistTaps="handled" contentContainerStyle={{padding:16,gap:12,paddingBottom:26,width:'100%',maxWidth:680,alignSelf:'center'}}>
 {openedNotes&&<View style={{display:takingNotes?'flex':'none'}}><SermonNotes title={title} reference={episode?'sermon:audio:'+String(episode.id).slice(0,100):'sermon:video:'+id}/></View>}
 {!takingNotes&&<>{a.played['video:'+id]&&<Txt color={C.accent} bold>Watched</Txt>}{failed&&<Txt color={C.muted}>YouTube could not embed this video. You may open it in YouTube.</Txt>}{episode&&<Button label="Listen to audio" icon="headset-outline" onPress={()=>run(async()=>{web.current?.injectJavaScript('window.oasisVideoPlayer?.pauseVideo();true;');await a.play(episode);router.push('/now-playing')})}/>}<Button label="Share message" icon="share-social-outline" outline onPress={()=>run(()=>Share.share({message:title+'\n'+sermonLink('video',{videoId:id,title})}))}/><Button label="Open in YouTube" outline onPress={()=>run(()=>Linking.openURL('https://www.youtube.com/watch?v='+id))}/>{a.account&&<Button label="Save to My Oasis" icon="bookmark-outline" onPress={()=>run(async()=>{await ops('save_sermon',{title,url:'https://www.youtube.com/watch?v='+id});await a.refreshMember()},'Saved.')}/>}<Txt size={12} color={C.muted}>YouTube videos may be bookmarked, but cannot be downloaded here.</Txt></>}
 </ScrollView>
 </SafeAreaView>
}
