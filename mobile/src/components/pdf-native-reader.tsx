import {useAppTheme} from './appearance';
import React,{useEffect,useMemo,useRef,useState} from 'react';
import {ActivityIndicator,FlatList,Image,PixelRatio,ScrollView,View,useWindowDimensions} from 'react-native';
import {useLocalSearchParams} from 'expo-router';
import {File} from 'expo-file-system';
import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Sharing from 'expo-sharing';
import {useOasis} from '../lib/state';
import {openPDF} from '../lib/publications';
import {library,publicCount} from '../lib/api';
import {Button,C,Card,IconButton,Input,Title,Txt,run,s} from './ui';
type RenderedPage={uri:string;page:number;total:number;width:number;height:number};
export type PDFNativeModule={renderPage:(uri:string,page:number,width:number)=>Promise<RenderedPage>};

function PageImage({renderer,file,page,width,height,renderWidth,seed}:{renderer:PDFNativeModule;file:string;page:number;width:number;height:number;renderWidth:number;seed?:RenderedPage}){
 const [image,setImage]=useState<RenderedPage|undefined>(seed),[failed,setFailed]=useState(false),[retry,setRetry]=useState(0);
 useEffect(()=>{let live=true;void renderer.renderPage(file,page,renderWidth).then(x=>{if(live){setImage(x);setFailed(false)}}).catch(()=>{if(live)setFailed(true)});return()=>{live=false}},[file,page,renderWidth,renderer,retry]);
 return <View style={{width,height,backgroundColor:'#fff',justifyContent:'center',alignItems:'center'}}>
 {failed?<><Txt color="#254533">Page {page} could not render.</Txt><Button label="Retry page" onPress={()=>{setFailed(false);setRetry(x=>x+1)}}/></>:image?<Image source={{uri:image.uri}} resizeMode="contain" onError={()=>setFailed(true)} style={{width,height}}/>:<><ActivityIndicator color="#315D3E"/><Txt color="#315D3E" size={12}>Page {page}</Txt></>}
 </View>
}

export default function NativePDFReader({renderer}:{renderer:PDFNativeModule}){
 useAppTheme();const {id}=useLocalSearchParams<{id:string}>(),a=useOasis(),{width,height}=useWindowDimensions();
 const download=a.downloads.find(x=>x.kind==='pdf'&&x.id===id),item=a.data.lib.find(x=>String(x.id)===id)||download?.item;
 const [pdf,setPdf]=useState<File>(),[first,setFirst]=useState<RenderedPage>(),[page,setPage]=useState(1),[startPage,setStartPage]=useState(1),[zoom,setZoom]=useState(1),[error,setError]=useState(''),[loading,setLoading]=useState(true),[retry,setRetry]=useState(0),[busy,setBusy]=useState(false),[jump,setJump]=useState(''),[showJump,setShowJump]=useState(false),[readingMode,setReadingMode]=useState<'scroll'|'swipe'>('scroll');
 useEffect(()=>{void AsyncStorage.getItem('oasis-pdf-mode').then(v=>{if(v==='swipe')setReadingMode(v)}).catch(()=>{})},[]);
 const list=useRef<FlatList<number>>(null),progress=useRef(a.markPdf),pageRef=useRef(1),scrollLock=useRef(0);useEffect(()=>{progress.current=a.markPdf},[a.markPdf]);
 const documentWidth=Math.max(240,width-24),displayWidth=documentWidth*zoom,displayHeight=first?displayWidth*first.height/first.width:height;
 const rowHeight=displayHeight+14,step=readingMode==='swipe'?width:rowHeight,renderWidth=Math.min(2000,Math.round(displayWidth*Math.min(2,PixelRatio.get())));
 const pages=useMemo(()=>Array.from({length:first?.total||0},(_,i)=>i+1),[first?.total]);
 useEffect(()=>{
  if(!item||!a.readingReady)return;let live=true;
  (async()=>{setLoading(true);setFirst(undefined);setError('');setPdf(undefined);try{const f=await openPDF(item,download?.uri);if(!live)return;const saved=a.reading.pdf[id]?.page||1;const initial=await renderer.renderPage(f.uri,saved,Math.min(2000,Math.round(documentWidth*Math.min(2,PixelRatio.get()))));if(!live)return;pageRef.current=initial.page;setStartPage(initial.page);setPage(initial.page);setZoom(1);setPdf(f);setFirst(initial);progress.current(id,initial.page,initial.total);if(a.analytics)void publicCount('oasis_library_count',{p_kind:'open',p_id:id})}catch(e:any){if(live)setError(e.message||'Unable to open the PDF.')}finally{if(live)setLoading(false)}})();
  return()=>{live=false}
 },[id,item?.id,a.readingReady,a.account?.user_id,retry]);
 function record(next:number){if(!first||next===pageRef.current)return;pageRef.current=next;setPage(next);progress.current(id,next,first.total);if(a.analytics)void publicCount('oasis_library_count',{p_kind:'page_turn',p_id:id})}
 function go(next:number){if(!first||loading)return;const n=Math.max(1,Math.min(first.total,Math.round(next)));scrollLock.current=Date.now()+350;list.current?.scrollToOffset({offset:(n-1)*step,animated:false});record(n);setShowJump(false)}
 function changeMode(mode:'scroll'|'swipe'){if(mode===readingMode)return;setStartPage(pageRef.current);setReadingMode(mode);scrollLock.current=Date.now()+500;void AsyncStorage.setItem('oasis-pdf-mode',mode)}
 function changeZoom(delta:number){const next=Math.max(1,Math.min(2.5,zoom+delta));if(next===zoom)return;setStartPage(pageRef.current);scrollLock.current=Date.now()+450;setZoom(next)}
 const share=()=>run(async()=>{if(!pdf?.exists||!await Sharing.isAvailableAsync())throw Error('The PDF is not ready.');await Sharing.shareAsync(pdf.uri,{mimeType:'application/pdf',UTI:'com.adobe.pdf'})});
 const preview=()=>run(async()=>{if(!pdf?.exists)throw Error('The PDF is not ready.');await pdf.preview()});
 if(!item)return <View style={{flex:1,padding:20,backgroundColor:C.cream}}><Card><Txt>This publication is unavailable. Open a downloaded copy from My Downloads.</Txt></Card></View>;
 return <View style={{flex:1,backgroundColor:C.cream}}>
 <View style={{padding:12,gap:8,borderBottomWidth:1,borderColor:C.line}}>
  <Title size={21}>{item.title}</Title>
  <View style={s.rowBetween}><IconButton name="chevron-back" label="Previous page" onPress={()=>go(page-1)}/><Button label={first?'Page '+page+' of '+first.total:'Preparing PDF'} outline disabled={!first||loading} onPress={()=>{setJump(String(page));setShowJump(x=>!x)}}/><IconButton name="chevron-forward" label="Next page" onPress={()=>go(page+1)}/></View>
  <View style={s.rowBetween}><Txt size={12} color={C.muted}>{readingMode==='swipe'?'Swipe left or right':'Scroll to read'} · progress saved</Txt><View style={s.row}><IconButton name="remove" label="Decrease PDF zoom" onPress={()=>changeZoom(-.25)}/><Txt size={13} bold>{Math.round(zoom*100)}%</Txt><IconButton name="add" label="Increase PDF zoom" onPress={()=>changeZoom(.25)}/></View></View>
  <View style={{flexDirection:'row',gap:8}}><Button label="Scroll" outline={readingMode!=='scroll'} onPress={()=>changeMode('scroll')}/><Button label="Swipe pages" outline={readingMode!=='swipe'} onPress={()=>changeMode('swipe')}/></View>
  {showJump&&first&&<View style={s.row}><View style={{flex:1}}><Input keyboard="number-pad" value={jump} onChange={setJump} placeholder={'Page 1–'+first.total}/></View><Button label="Go" onPress={()=>{const n=Number(jump);if(Number.isInteger(n)&&n>0)go(n)}}/></View>}
  {!!first&&<View style={{height:4,borderRadius:2,backgroundColor:C.line,overflow:'hidden'}}><View style={{height:4,width:`${Math.round(page/first.total*100)}%`,backgroundColor:C.accent}}/></View>}
 </View>
 {error?<View style={{flex:1,justifyContent:'center',padding:22,gap:12}}><Txt color={C.red}>{error}</Txt><Button label="Retry reader" onPress={()=>setRetry(x=>x+1)}/>{pdf?.exists&&<Button label="Open in device PDF viewer" outline onPress={preview}/>}</View>:<View style={{flex:1,backgroundColor:'#D9D9D3'}}>
 {first&&pdf&&<FlatList key={pdf.uri+':'+zoom+':'+width+':'+readingMode} ref={list} data={pages} horizontal={readingMode==='swipe'} pagingEnabled={readingMode==='swipe'} showsHorizontalScrollIndicator={false} initialScrollIndex={Math.min(startPage-1,pages.length-1)} keyExtractor={n=>String(n)} getItemLayout={(_,index)=>({length:step,offset:index*step,index})} initialNumToRender={1} maxToRenderPerBatch={1} windowSize={3} removeClippedSubviews scrollEventThrottle={120} onScroll={e=>{if(Date.now()<scrollLock.current)return;if(readingMode==='swipe'){record(Math.max(1,Math.min(first.total,Math.round(e.nativeEvent.contentOffset.x/width)+1)));return}const y=e.nativeEvent.contentOffset.y;const viewport=e.nativeEvent.layoutMeasurement.height;const n=Math.max(1,Math.min(first.total,Math.floor((Math.max(0,y)+Math.min(viewport*.25,rowHeight*.25))/rowHeight)+1));const bottom=y+viewport>=e.nativeEvent.contentSize.height-8;record(bottom?first.total:n)}} renderItem={({item:n})=>{const pageView=<ScrollView horizontal nestedScrollEnabled scrollEnabled={zoom>1} contentContainerStyle={{minWidth:width,paddingHorizontal:12,justifyContent:zoom===1?'center':'flex-start'}}><PageImage renderer={renderer} file={pdf.uri} page={n} width={displayWidth} height={displayHeight} renderWidth={renderWidth} seed={n===first.page?first:undefined}/></ScrollView>;return readingMode==='swipe'?<View style={{width,flex:1}}><ScrollView nestedScrollEnabled contentContainerStyle={{paddingVertical:7}}>{pageView}</ScrollView></View>:<View style={{height:rowHeight,paddingVertical:7}}>{pageView}</View>}}/>}

 {loading&&<View style={{flex:1,justifyContent:'center',alignItems:'center',gap:12}}><ActivityIndicator size="large" color="#315D3E"/><Txt color="#1C3626">Opening your publication…</Txt></View>}
 </View>}
 <View style={{flexDirection:'row',flexWrap:'wrap',justifyContent:'space-around',padding:12,gap:8,borderTopWidth:1,borderColor:C.line}}>
  <Button label={download?.uri?'Downloaded':busy?'Downloading…':'Download'} icon="download-outline" outline disabled={!!download?.uri||busy} onPress={()=>{setBusy(true);void run(()=>a.saveOffline('pdf',item),'Saved on your device.').finally(()=>setBusy(false))}}/>
  {a.account&&!a.offlineAccount&&<Button label="Save" icon="bookmark-outline" outline onPress={()=>run(()=>library('save',{id}),'Saved to My Oasis.')}/>}
  <IconButton name="share-social-outline" label="Share PDF" onPress={share}/>
 </View>
 </View>
}
