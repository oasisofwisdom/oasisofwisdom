import {recordEngagement} from '../lib/engagement';
import React,{createContext,useCallback,useContext,useEffect,useMemo,useRef,useState} from 'react';
import {AppState,Keyboard,KeyboardAvoidingView,Platform,View,useWindowDimensions} from 'react-native';
import {SafeAreaView} from 'react-native-safe-area-context';
import {router,usePathname} from 'expo-router';
import {WebView,type WebViewProps,type WebViewMessageEvent} from 'react-native-webview';
import {useOasis} from '../lib/state';
import {validVideo,count} from '../lib/api';
import {C,IconButton,Txt,useAppTheme} from './ui';

type Session={id:string;title:string;live?:string};
type Playback={session:Session|null;failed:boolean;open:(s:Session)=>void;close:()=>void;pause:()=>void};
const Context=createContext<Playback|null>(null);
export function useVideoSession(){const v=useContext(Context);if(!v)throw Error('Video session unavailable');return v}
const VideoWebView=WebView as unknown as React.ComponentType<WebViewProps & React.RefAttributes<WebView>>;
export function VideoSessionProvider({children}:{children:React.ReactNode}){
 const a=useOasis(),path=usePathname(),expanded=path==='/video',web=useRef<WebView>(null),recorded=useRef(''),current=useRef<Session|null>(null);
 const [session,setSession]=useState<Session|null>(null),[failed,setFailed]=useState(false),[keyboard,setKeyboard]=useState(false);
 const {width,height}=useWindowDimensions();useAppTheme();
 const pause=useCallback(()=>{web.current?.injectJavaScript('window.oasisVideoPlayer?.pauseVideo();true;')},[]);
 const close=useCallback(()=>{pause();current.current=null;setSession(null);setFailed(false);recorded.current=''},[pause]);
 const open=useCallback((s:Session)=>{if(!validVideo(s.id))return;if(current.current?.id===s.id)return;pause();a.player.pause();current.current=s;recorded.current='';setFailed(false);setSession(s)},[pause,a.player]);
 useEffect(()=>{const show=Keyboard.addListener('keyboardDidShow',()=>setKeyboard(true)),hide=Keyboard.addListener('keyboardDidHide',()=>setKeyboard(false)),app=AppState.addEventListener('change',state=>{if(state!=='active')pause()});return()=>{show.remove();hide.remove();app.remove()}},[pause]);
 // A separate official audio episode is allowed to continue in the background; never mix it with YouTube.
 useEffect(()=>{if(a.audio.playing&&current.current)close()},[a.audio.playing,close]);
 const source=useMemo(()=>session?({html:'<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#000"><div id="player"></div><script src="https://www.youtube.com/iframe_api"></script><script>function onYouTubeIframeAPIReady(){window.oasisVideoPlayer=new YT.Player("player",{width:"100%",height:"100%",videoId:"'+session.id+'",playerVars:{playsinline:1,origin:"https://www.oowbc.com.ng"},events:{onStateChange:function(e){if(e.data===1)window.ReactNativeWebView.postMessage("playing")},onError:function(){window.ReactNativeWebView.postMessage("error")}}})}document.addEventListener("visibilitychange",function(){if(document.hidden)window.oasisVideoPlayer?.pauseVideo()})</script><style>html,body,#player,iframe{width:100%;height:100%;margin:0}</style></body></html>',baseUrl:'https://www.oowbc.com.ng'}):null,[session]);
 const w=Math.max(120,Math.min(width-24,expanded?width-24:Math.min(340,width-100)));
 const videoHeight=expanded?Math.max(200,Math.min(keyboard?200:height>width?460:Math.max(200,height-150),w*9/16)):200;
 function message(e:WebViewMessageEvent){if(!session||session.id!==current.current?.id)return;if(e.nativeEvent.data==='playing'){if(AppState.currentState!=='active'){pause();return}a.player.pause();if(recorded.current!==session.id){recorded.current=session.id;a.markPlayed('video',session.id);recordEngagement('video',session.id);if(a.analytics)void count(session.live==='1'?'live_play':'video_play','media',session.id)}}else if(e.nativeEvent.data==='error')setFailed(true)}
 const leave=()=>{if(router.canGoBack())router.back();else router.replace('/media')};
 const show=()=>{if(session&&!expanded)router.push({pathname:'/video',params:session})};
 return <Context.Provider value={{session,failed,open,close,pause}}>
 <KeyboardAvoidingView behavior={Platform.OS==='ios'||expanded||path==='/now-playing'?'padding':undefined} style={{flex:1,backgroundColor:C.cream}}>
 <View style={{flex:1,flexDirection:expanded?'column-reverse':'column'}}>
 <View style={{flex:1,minHeight:0}}>{children}</View>
 {session&&source&&Platform.OS!=='web'&&<SafeAreaView edges={expanded?['top','left','right']:['bottom','left','right']} style={{backgroundColor:C.cream,borderColor:C.line,borderTopWidth:expanded?0:1,paddingHorizontal:12,paddingBottom:expanded?4:6}}>
 <View style={{width:'100%',alignSelf:'stretch',flexDirection:expanded?'column':'row',alignItems:'center',gap:6}}>
 {expanded&&<View style={{flexDirection:'row',alignItems:'center',width:'100%',gap:8,paddingVertical:keyboard?0:3}}><IconButton name="chevron-down" label="Minimize video" onPress={leave}/><Txt bold size={14} lines={1} style={{flex:1}}>{session.title}</Txt><IconButton name="close" label="Close video" onPress={()=>{close();leave()}}/></View>}
 <View style={{width:w,height:videoHeight,backgroundColor:'#000',borderRadius:12,overflow:'hidden'}}><VideoWebView key={session.id} ref={web} source={source} javaScriptEnabled allowsFullscreenVideo allowsInlineMediaPlayback mediaPlaybackRequiresUserAction originWhitelist={['https://*','about:blank']} onMessage={message} onError={()=>setFailed(true)}/></View>
 {!expanded&&<View style={{flex:1,minWidth:0,alignItems:'center',gap:7}}><IconButton name="expand-outline" label="Expand video" onPress={show}/><Txt size={11} lines={2} bold style={{textAlign:'center'}}>{session.title}</Txt><IconButton name="close" label="Close video" onPress={close}/></View>}
 </View></SafeAreaView>}
 </View></KeyboardAvoidingView></Context.Provider>
}
