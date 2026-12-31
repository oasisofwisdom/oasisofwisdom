import React,{useRef,useState} from 'react';
import {View,Platform,Linking,Share} from 'react-native';
import {WebView} from 'react-native-webview';
import {useLocalSearchParams} from 'expo-router';
import {Screen,Title,Txt,Button,Card,C,run} from '../components/ui';
import {useOasis} from '../lib/state';
import {validVideo,count,ops} from '../lib/api';
import {sermonLink} from '../lib/sermons';
export default function Video(){const p=useLocalSearchParams<{id:string,title:string,live?:string}>(),a=useOasis(),recorded=useRef(false),[failed,setFailed]=useState(false);
 if(!validVideo(p.id))return <Screen><Txt>Invalid video.</Txt></Screen>;
 const id=p.id,title=p.title||'Oasis sermon';
 const html='<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#000"><div id="player"></div><script src="https://www.youtube.com/iframe_api"></script><script>function onYouTubeIframeAPIReady(){new YT.Player("player",{width:"100%",height:innerHeight,videoId:"'+id+'",playerVars:{playsinline:1,origin:"https://www.oowbc.com.ng"},events:{onStateChange:function(e){if(e.data===1)window.ReactNativeWebView.postMessage("playing")},onError:function(){window.ReactNativeWebView.postMessage("error")}}})}</script></body></html>';
 return <Screen refreshable={false}><Title>{title}</Title>{Platform.OS==='web'?<Card><Txt>Use the installed My Oasis app to watch here.</Txt></Card>:<View style={{height:230,backgroundColor:'#000',borderRadius:16,overflow:'hidden'}}><WebView source={{html,baseUrl:'https://www.oowbc.com.ng'}} javaScriptEnabled allowsFullscreenVideo allowsInlineMediaPlayback mediaPlaybackRequiresUserAction originWhitelist={['https://*','about:blank']} onMessage={e=>{if(e.nativeEvent.data==='playing'&&!recorded.current){recorded.current=true;a.markPlayed('video',id);if(a.analytics)void count(p.live==='1'?'live_play':'video_play','media',id)}if(e.nativeEvent.data==='error')setFailed(true)}} onError={()=>setFailed(true)} /></View>}{failed&&<Txt color={C.muted}>YouTube could not embed this video. You may open it in YouTube.</Txt>}<Button label="Share message" icon="share-social-outline" outline onPress={()=>run(()=>Share.share({message:title+'\n'+sermonLink('video',{videoId:id,title})}))}/><Button label="Open in YouTube" outline onPress={()=>run(()=>Linking.openURL('https://www.youtube.com/watch?v='+id))}/>{a.account&&<Button label="Save to My Oasis" icon="bookmark-outline" onPress={()=>run(async()=>{await ops('save_sermon',{title,url:'https://www.youtube.com/watch?v='+id});await a.refreshMember()},'Saved.')}/>}<Txt size={12} color={C.muted}>YouTube videos may be bookmarked, but cannot be downloaded here.</Txt></Screen>
}
