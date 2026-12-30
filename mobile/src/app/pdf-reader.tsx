import React,{useEffect,useRef,useState} from 'react';
import {View,ActivityIndicator,Platform} from 'react-native';
import {WebView} from 'react-native-webview';
import type {WebViewProps,WebViewMessageEvent} from 'react-native-webview';
import type {ShouldStartLoadRequest} from 'react-native-webview/lib/WebViewTypes';
const ReaderWebView=WebView as unknown as React.ComponentType<WebViewProps & React.RefAttributes<WebView>>;
import {useLocalSearchParams,router} from 'expo-router';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {File} from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import {useOasis} from '../lib/state';
import {openPDF,makePDFViewer} from '../lib/publications';
import {C,Title,Txt,IconButton,Button,Card,run,s} from '../components/ui';
import {library,publicCount} from '../lib/api';
export default function PDFReader(){const {id}=useLocalSearchParams<{id:string}>(),a=useOasis(),web=useRef<WebView>(null),[viewer,setViewer]=useState(''),[pdf,setPdf]=useState<File>(),[error,setError]=useState(''),[page,setPage]=useState(1),[total,setTotal]=useState(0),[zoom,setZoom]=useState(1),[retry,setRetry]=useState(0),[busy,setBusy]=useState(false);
 const download=a.downloads.find(x=>x.kind==='pdf'&&x.id===id),item=a.data.lib.find(x=>String(x.id)===id)||download?.item;
 useEffect(()=>{if(!item||Platform.OS==='web')return;let active=true;let html:File|undefined;
 (async()=>{try{const f=await openPDF(item,download?.uri),saved=Number(await AsyncStorage.getItem('oasis-pdf-page:'+id)||1);html=await makePDFViewer(item,f,saved);if(!active){if(html.exists)html.delete();return}setPdf(f);setViewer(html.uri);if(a.analytics)void publicCount('oasis_library_count',{p_kind:'open',p_id:id})}catch(e:any){if(active)setError(e.message)}})();
 return()=>{active=false;try{if(html?.exists)html.delete()}catch{}}
 },[id,item?.id,retry]);
 function go(n:number){if(total)web.current?.injectJavaScript('window.oasisGo('+Math.max(1,Math.min(total,n))+');true;')}
 function setScale(){const n=zoom>=2?1:zoom+.25;setZoom(n);web.current?.injectJavaScript('window.oasisZoom('+n+');true;')}
 const share=()=>run(async()=>{if(!pdf?.exists||!await Sharing.isAvailableAsync())throw new Error('The PDF is not ready.');await Sharing.shareAsync(pdf.uri,{mimeType:'application/pdf',UTI:'com.adobe.pdf'})});
 return <View style={{flex:1,backgroundColor:C.cream}}><View style={{padding:15,gap:8,borderBottomWidth:1,borderColor:C.line}}><Txt size={12} color={C.muted}>{item?.author||'Oasis Digital Library'}</Txt><Title size={22}>{item?.title||'Publication'}</Title><View style={s.rowBetween}><IconButton name="chevron-back" label="Previous page" onPress={()=>go(page-1)}/><Txt bold>{total?'Page '+page+' of '+total:'Preparing PDF'}</Txt><IconButton name="chevron-forward" label="Next page" onPress={()=>go(page+1)}/><Button label={Math.round(zoom*100)+'%'} outline onPress={setScale}/></View></View>
 {Platform.OS==='web'||!item?<View style={{padding:20}}><Card><Txt>Open this publication in the installed My Oasis app.</Txt></Card></View>:error?<View style={{flex:1,padding:20,justifyContent:'center',gap:12}}><Txt color={C.red}>{error}</Txt><Button label="Retry reader" onPress={()=>{setError('');setViewer('');setRetry(x=>x+1)}}/>{pdf?.exists&&<Button label="Share PDF instead" outline onPress={share}/>}</View>:viewer?<ReaderWebView ref={web} source={{uri:viewer}} style={{flex:1,backgroundColor:'#D9D9D3'}} allowFileAccess allowFileAccessFromFileURLs={false} allowUniversalAccessFromFileURLs={false} javaScriptEnabled originWhitelist={['file://*','about:blank']} onShouldStartLoadWithRequest={(r:ShouldStartLoadRequest)=>r.url===viewer||r.url==='about:blank'} onError={()=>setError('The publication reader could not open.')} onMessage={(e:WebViewMessageEvent)=>{try{const m=JSON.parse(e.nativeEvent.data);if(m.type==='page'&&Number.isInteger(m.page)&&m.page>=1&&Number.isInteger(m.total)&&m.page<=m.total){setPage(m.page);setTotal(m.total);void AsyncStorage.setItem('oasis-pdf-page:'+id,String(m.page));if(a.account)void library('progress',{id,page:m.page,state:'reading'}).catch(()=>{});if(a.analytics)void publicCount('oasis_library_count',{p_kind:'page_turn',p_id:id})}else if(m.type==='error')setError('Unable to render this PDF. Retry or share the downloaded document.')}catch{}}}/>:<View style={{flex:1,justifyContent:'center',alignItems:'center',gap:15}}><ActivityIndicator size="large" color={C.accent}/><Txt color={C.muted}>Preparing your publication…</Txt></View>}
 {item&&<View style={{flexDirection:'row',padding:12,gap:8,justifyContent:'space-around',flexWrap:'wrap',borderTopWidth:1,borderColor:C.line}}><Button label={download?'Downloaded':busy?'Downloading…':'Download'} icon="download-outline" outline disabled={!!download||busy} onPress={()=>{setBusy(true);run(()=>a.saveOffline('pdf',item),'Saved on your device.').finally(()=>setBusy(false))}}/>{a.account&&<Button label="Save" icon="bookmark-outline" outline onPress={()=>run(()=>library('save',{id}),'Saved to My Oasis.')}/>}<IconButton name="share-social-outline" label="Share PDF" onPress={share}/></View>}</View>
}
