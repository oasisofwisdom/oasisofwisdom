import React,{useEffect,useMemo,useRef,useState} from 'react';
import {ActivityIndicator,Image,PixelRatio,ScrollView,View,useWindowDimensions} from 'react-native';
import {useLocalSearchParams} from 'expo-router';
import {File} from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import {useOasis} from '../lib/state';
import {openPDF} from '../lib/publications';
import {library,publicCount} from '../lib/api';
import {Button,C,Card,IconButton,Input,Title,Txt,run,s} from './ui';
type RenderedPage={uri:string;page:number;total:number;width:number;height:number};
export type PDFNativeModule={renderPage:(uri:string,page:number,width:number)=>Promise<RenderedPage>};
export default function NativePDFReader({renderer}:{renderer:PDFNativeModule}){
 const {id}=useLocalSearchParams<{id:string}>(),a=useOasis(),{width}=useWindowDimensions();
 const download=a.downloads.find(x=>x.kind==='pdf'&&x.id===id),item=a.data.lib.find(x=>String(x.id)===id)||download?.item;
 const [pdf,setPdf]=useState<File>(),[image,setImage]=useState<RenderedPage>(),[page,setPage]=useState(1),[zoom,setZoom]=useState(1),[error,setError]=useState(''),[loading,setLoading]=useState(true),[retry,setRetry]=useState(0),[busy,setBusy]=useState(false),[jump,setJump]=useState(''),[showJump,setShowJump]=useState(false);
 const scroll=useRef<React.ComponentRef<typeof ScrollView>>(null),progress=useRef(a.markPdf);useEffect(()=>{progress.current=a.markPdf},[a.markPdf]);
 const documentWidth=Math.max(240,width-24),displayWidth=documentWidth*zoom;
 const renderWidth=useMemo(()=>Math.min(2000,Math.round(displayWidth*Math.min(2,PixelRatio.get()))),[displayWidth]);
 useEffect(()=>{
  if(!item||!a.readingReady)return;let live=true;
  (async()=>{await Promise.resolve();if(!live)return;setLoading(true);setImage(undefined);setError('');setPdf(undefined);try{const f=await openPDF(item,download?.uri);if(!live)return;setPage(a.reading.pdf[id]?.page||1);setZoom(1);setPdf(f);if(a.analytics)void publicCount('oasis_library_count',{p_kind:'open',p_id:id})}catch(e:any){if(live){setError(e.message||'Unable to download the PDF.');setLoading(false)}}})();
  return()=>{live=false}
 },[id,item?.id,a.readingReady,a.account?.user_id,retry]);
 useEffect(()=>{
  if(!pdf)return;let live=true;
  Promise.resolve().then(()=>{if(!live)throw Error('Cancelled');setLoading(true);setError('');return renderer.renderPage(pdf.uri,page,renderWidth)}).then(result=>{if(!live)return;setImage(result);if(result.page!==page)setPage(result.page);setLoading(false);scroll.current?.scrollTo({y:0,animated:false});progress.current(id,result.page,result.total);if(a.analytics)void publicCount('oasis_library_count',{p_kind:'page_turn',p_id:id})}).catch(e=>{if(live){setError('Could not render this page. '+String(e?.message||'').slice(0,110));setLoading(false)}});
  return()=>{live=false}
 },[renderer,pdf?.uri,page,renderWidth,id]);
 function go(next:number){if(!image||loading)return;const n=Math.max(1,Math.min(image.total,Math.round(next)));setPage(n);setShowJump(false)}
 const share=()=>run(async()=>{if(!pdf?.exists||!await Sharing.isAvailableAsync())throw Error('The PDF is not ready.');await Sharing.shareAsync(pdf.uri,{mimeType:'application/pdf',UTI:'com.adobe.pdf'})});
 const preview=()=>run(async()=>{if(!pdf?.exists)throw Error('The PDF is not ready.');await pdf.preview()});
 if(!item)return <View style={{flex:1,padding:20,backgroundColor:C.cream}}><Card><Txt>This publication is unavailable. Refresh the digital library.</Txt></Card></View>;
 return <View style={{flex:1,backgroundColor:C.cream}}>
 <View style={{padding:14,gap:8,borderBottomWidth:1,borderColor:C.line}}>
  <Txt size={12} color={C.muted}>{item.author||'Oasis Digital Library'}</Txt><Title size={21}>{item.title}</Title>
  <View style={s.rowBetween}><IconButton name="chevron-back" label="Previous page" onPress={()=>go(page-1)}/><Button label={image?'Page '+page+' of '+image.total:'Preparing PDF'} outline disabled={!image||loading} onPress={()=>{setJump(String(page));setShowJump(x=>!x)}}/><IconButton name="chevron-forward" label="Next page" onPress={()=>go(page+1)}/><Button label={Math.round(zoom*100)+'%'} outline disabled={!image||loading} onPress={()=>setZoom(z=>z>=2?1:z+.25)}/></View>
  {showJump&&image&&<View style={s.row}><View style={{flex:1}}><Input keyboard="number-pad" value={jump} onChange={setJump} placeholder={'Page 1–'+image.total}/></View><Button label="Go" onPress={()=>{const n=Number(jump);if(Number.isInteger(n)&&n>0)go(n)}}/></View>}
  {!!image&&<><View style={{height:5,borderRadius:3,backgroundColor:C.line,overflow:'hidden'}}><View style={{height:5,width:`${Math.round(image.page/image.total*100)}%`,backgroundColor:C.accent}}/></View><Txt size={11} color={C.muted}>{Math.round(image.page/image.total*100)}% read · progress saved</Txt></>}
 </View>
 {error?<View style={{flex:1,justifyContent:'center',padding:22,gap:12}}><Txt color={C.red}>{error}</Txt><Button label="Retry reader" onPress={()=>setRetry(x=>x+1)}/>{pdf?.exists&&<><Button label="Open in device PDF viewer" outline onPress={preview}/><Button label="Share PDF" outline onPress={share}/></>}</View>:<View style={{flex:1,backgroundColor:'#D9D9D3'}}>
  {image&&<ScrollView ref={scroll} style={{flex:1}} contentContainerStyle={{paddingVertical:12}}><ScrollView horizontal={zoom>1} nestedScrollEnabled contentContainerStyle={{minWidth:width,alignItems:'center',justifyContent:zoom===1?'center':'flex-start',paddingHorizontal:12}}><Image key={image.uri} source={{uri:image.uri}} resizeMode="contain" onError={()=>setError('This page could not be displayed. Please retry.')} style={{width:displayWidth,height:displayWidth*image.height/image.width,backgroundColor:'#fff'}}/></ScrollView></ScrollView>}
  {loading&&<View style={{position:'absolute',left:0,right:0,top:0,bottom:0,backgroundColor:'#D9D9D3dd',justifyContent:'center',alignItems:'center',gap:12}}><ActivityIndicator size="large" color="#315D3E"/><Txt color="#1C3626">{pdf?'Rendering page '+page+'…':'Downloading your publication…'}</Txt></View>}
 </View>}
 <View style={{flexDirection:'row',flexWrap:'wrap',justifyContent:'space-around',padding:12,gap:8,borderTopWidth:1,borderColor:C.line}}>
  <Button label={download?'Downloaded':busy?'Downloading…':'Download'} icon="download-outline" outline disabled={!!download||busy} onPress={()=>{setBusy(true);void run(()=>a.saveOffline('pdf',item),'Saved on your device.').finally(()=>setBusy(false))}}/>
  {a.account&&<Button label="Save" icon="bookmark-outline" outline onPress={()=>run(()=>library('save',{id}),'Saved to My Oasis.')}/>}
  <IconButton name="share-social-outline" label="Share PDF" onPress={share}/>
 </View>
 </View>
}
