import React,{useEffect,useRef,useState} from 'react';
import {View,Pressable,Share,Platform,useWindowDimensions} from 'react-native';
import Svg,{Rect,Circle,Defs,LinearGradient,Stop,Text as SvgText,Image as SvgImage} from 'react-native-svg';
import {File,Paths} from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import * as Font from 'expo-font';
import {Button,C,Card,Title,Txt,run} from './ui';
import widths from '../assets/verse-fonts/widths.json';
const themes=[{name:'Forest',bg:'#193c2d',ink:'#f8f2de',accent:'#d6b875',end:'#10271e'},{name:'Sage',bg:'#bcc7b4',ink:'#223b2c',accent:'#48694b',end:'#dbe3ce'},{name:'Warm sand',bg:'#e9dbbd',ink:'#372c24',accent:'#79552d',end:'#f7ecd6'},{name:'Midnight',bg:'#172b40',ink:'#fff4dd',accent:'#dcbf7a',end:'#0c1825'},{name:'Rose',bg:'#f0dcd5',ink:'#492d36',accent:'#8b4b57',end:'#fff0e9'},{name:'Plum',bg:'#48364b',ink:'#fff4e1',accent:'#e4c1ae',end:'#231d35'}];
const fonts=[
 {name:'Modern sans',key:'modern',family:'sans-serif',asset:0},
 {name:'Playfair Display',key:'playfair',family:'OasisVersePlayfair',asset:require('../assets/verse-fonts/playfair.ttf')},
 {name:'Great Vibes',key:'great-vibes',family:'OasisVerseGreatVibes',asset:require('../assets/verse-fonts/great-vibes.ttf')},
 {name:'Alex Brush',key:'alex-brush',family:'OasisVerseAlexBrush',asset:require('../assets/verse-fonts/alex-brush.ttf')},
 {name:'Pinyon Script',key:'pinyon-script',family:'OasisVersePinyonScript',asset:require('../assets/verse-fonts/pinyon-script.ttf')},
 {name:'Cormorant Garamond',key:'cormorant',family:'OasisVerseCormorant',asset:require('../assets/verse-fonts/cormorant.ttf')},
 {name:'Cinzel',key:'cinzel',family:'OasisVerseCinzel',asset:require('../assets/verse-fonts/cinzel.ttf')},
 {name:'Lora',key:'lora',family:'OasisVerseLora',asset:require('../assets/verse-fonts/lora.ttf')}];
const layouts=['Editorial','Centered','Gold frame','Minimal'];
const formats=[{name:'Portrait',h:1350},{name:'Square',h:1080},{name:'Story',h:1920}];
const metrics=widths as Record<string,Record<string,number>>;
function measure(text:string,key:string,size:number){return Array.from(text).reduce((a,c)=>a+(metrics[key]?.[c]??(c===' '?0.32:0.65)),0)*size}
function wrap(text:string,key:string,size:number,maxWidth:number){const result:string[]=[];let line='';for(const word of text.trim().split(/\s+/)){const next=line?line+' '+word:word;if(line&&measure(next,key,size)>maxWidth){result.push(line);line=word}else line=next}if(line)result.push(line);return result}
function Options({values,selected,onSelect}:{values:string[];selected:number;onSelect:(i:number)=>void}){return <View style={{flexDirection:'row',gap:8,flexWrap:'wrap'}}>{values.map((f,i)=><Pressable key={f} accessibilityRole="button" accessibilityState={{selected:i===selected}} style={{padding:10,borderRadius:10,backgroundColor:selected===i?C.accent:C.paper,borderWidth:1,borderColor:C.line}} onPress={()=>onSelect(i)}><Txt size={13} color={selected===i?C.onAccent:C.ink}>{f}</Txt></Pressable>)}</View>}
export function ScriptureImage({text,reference,label='Scripture'}:{text:string;reference:string;label?:string}){
 const [theme,setTheme]=useState(0),[font,setFont]=useState(1),[layout,setLayout]=useState(0),[format,setFormat]=useState(0),svg=useRef<Svg>(null),{width}=useWindowDimensions(),[busy,setBusy]=useState(false),[ready,setReady]=useState(''),[failedFont,setFailedFont]=useState('');
 const t=themes[theme],f=fonts[font],H=formats[format].h,center=layout!==0,margin=layout===2?132:96,maxWidth=1080-2*margin,bodyX=center?540:margin,anchor=center?'middle':'start',start=center?345:310,end=H-220,script=font>=2&&font<=4,leading=script?1.36:1.22;
 useEffect(()=>{let active=true;const load=!f.asset||Font.isLoaded(f.family)?Promise.resolve():Font.loadAsync({[f.family]:f.asset});load.then(()=>{if(active){setReady(f.family);setFailedFont('')}}).catch(()=>{if(active)setFailedFont(f.family)});return()=>{active=false}},[f]);
 let size=script?84:68,lines:string[]=[];for(;size>=12;size--){lines=wrap(text,f.key,size,maxWidth-30);if(lines.length*size*leading<=end-start&&lines.every(l=>measure(l,f.key,size)<=maxWidth-12))break}
 const fits=size>=12,step=size*leading,bodyHeight=lines.length*step,top=center?start+(end-start-bodyHeight)/2+size:end-bodyHeight+size,preview=Math.max(190,Math.min(width-68,390)),fontError=failedFont===f.family,loaded=ready===f.family&&!fontError;
 async function shareImage(){if(busy||!loaded||!fits)return;setBusy(true);try{if(Platform.OS==='web'||!svg.current||!await Sharing.isAvailableAsync()){await Share.share({message:text+'\n'+reference+'\nhttps://www.oowbc.com.ng'});return}const base64=await new Promise<string>((resolve,reject)=>{const wait=setTimeout(()=>reject(Error('Image could not render')),7000);svg.current?.toDataURL(data=>{clearTimeout(wait);resolve(data)},{width:1080,height:H})});const data=Uint8Array.from(atob(base64.replace(/^data:image\/png;base64,/,'')),c=>c.charCodeAt(0));const file=new File(Paths.cache,'Oasis-Scripture-'+Date.now()+'.png');file.write(data);await Sharing.shareAsync(file.uri,{mimeType:'image/png',UTI:'public.png',dialogTitle:'Share Scripture image'})}finally{setBusy(false)}}
 return <Card><Title size={22}>Create Scripture image</Title>
 <View accessibilityLabel={'Scripture artwork: '+reference} style={{alignItems:'center'}}><Svg ref={svg} width={preview} height={preview*H/1080} viewBox={'0 0 1080 '+H}>
 <Defs><LinearGradient id="background" x1="0" y1="0" x2="1" y2="1"><Stop offset="0" stopColor={t.bg}/><Stop offset="1" stopColor={layout===3?t.bg:t.end}/></LinearGradient></Defs><Rect width={1080} height={H} fill="url(#background)"/>
 {layout===2&&<><Rect x={48} y={48} width={984} height={H-96} stroke={t.accent} strokeWidth={3} fill="none"/><Rect x={60} y={60} width={960} height={H-120} stroke={t.accent} strokeWidth={3} fill="none"/></>}
 {layout===1&&<><Circle cx={1080} cy={0} r={320} stroke={t.accent} strokeWidth={3} opacity={.22} fill="none"/><Circle cx={1080} cy={0} r={260} stroke={t.accent} strokeWidth={3} opacity={.22} fill="none"/></>}
 {center?<><SvgImage x={495} y={92} width={90} height={90} href={require('../../assets/oasis-icon.png')} preserveAspectRatio="xMidYMid meet"/><SvgText x={540} y={221} textAnchor="middle" fontSize={23} fontWeight="600" fill={t.ink}>OASIS OF WISDOM BIBLE CHURCH</SvgText></>:<><Rect x={96} y={65} width={90} height={5} fill={t.accent}/><SvgImage x={96} y={94} width={90} height={90} href={require('../../assets/oasis-icon.png')} preserveAspectRatio="xMidYMid meet"/><SvgText x={208} y={132} fontSize={27} fontWeight="600" fill={t.ink}>OASIS OF WISDOM</SvgText><SvgText x={208} y={163} fontSize={22} fill={t.ink}>BIBLE CHURCH</SvgText></>}
 <SvgText x={bodyX} y={center?280:255} textAnchor={anchor} fontSize={24} fontWeight="600" fill={t.accent}>{label.toUpperCase()}</SvgText>
 {loaded&&fits&&lines.map((line,i)=><SvgText key={i} x={bodyX} y={top+i*step} textAnchor={anchor} fill={t.ink} fontSize={size} fontFamily={f.family} fontWeight={font===0?'600':'normal'}>{line}</SvgText>)}
 <SvgText x={bodyX} y={H-153} textAnchor={anchor} fontSize={32} fontFamily="serif" fontStyle="italic" fill={t.accent}>{reference}</SvgText><Rect x={margin} y={H-111} width={maxWidth} height={2} fill={t.accent}/><SvgText x={bodyX} y={H-72} textAnchor={anchor} fontSize={26} fontWeight="600" fill={t.ink}>oowbc.com.ng</SvgText></Svg></View>
 {fontError?<Txt color={C.muted}>This font could not load. Choose another font.</Txt>:!loaded?<Txt color={C.muted}>Loading font…</Txt>:!fits?<Txt color={C.muted}>This passage is too long. Select fewer verses or the Story format.</Txt>:null}
 <Txt bold size={13}>Design</Txt><Options values={layouts} selected={layout} onSelect={setLayout}/>
 <Txt bold size={13}>Font</Txt><Options values={fonts.map(x=>x.name)} selected={font} onSelect={setFont}/>
 <Txt bold size={13}>Colour</Txt><View style={{flexDirection:'row',flexWrap:'wrap',gap:8}}>{themes.map((x,i)=><Pressable key={x.name} accessibilityRole="button" accessibilityState={{selected:theme===i}} onPress={()=>setTheme(i)} style={{padding:10,borderWidth:theme===i?2:1,borderColor:theme===i?C.accent:C.line,borderRadius:12,backgroundColor:x.bg}}><Txt color={x.ink} size={13} bold>{x.name}</Txt></Pressable>)}</View>
 <Txt bold size={13}>Format</Txt><Options values={formats.map(x=>x.name)} selected={format} onSelect={setFormat}/><Button label={busy?'Preparing…':'Share or save image'} icon="share-social-outline" disabled={busy||!loaded||!fits} onPress={()=>run(shareImage)}/></Card>
}
