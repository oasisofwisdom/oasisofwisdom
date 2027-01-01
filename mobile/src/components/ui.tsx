import React from 'react';
import {View,Text,Pressable,StyleSheet,ScrollView,RefreshControl,Image,Alert,Linking,TextInput,Platform,AppState} from 'react-native';
import {Ionicons} from '@expo/vector-icons';
import {router,usePathname} from 'expo-router';
import {useOasis} from '../lib/state';
import {SITE} from '../lib/config';
import {count} from '../lib/api';
import {C,useAppTheme} from './appearance';
import {useResponsive} from './responsive';
export {C,useAppTheme};
export const serif=Platform.select({ios:'Georgia',android:'serif',default:'Georgia'});
export function Txt({children,size=15,color=C.ink,bold=false,style,lines}:{children:React.ReactNode;size?:number;color?:string;bold?:boolean;style?:any;lines?:number}){return <Text numberOfLines={lines} style={[{fontSize:size,color,fontWeight:bold?'700':'400',lineHeight:size*1.32},style]}>{children}</Text>}
export function Title({children,size=29,color=C.ink}:{children:React.ReactNode;size?:number;color?:string}){return <Text style={{fontSize:size,color,lineHeight:size*1.12,fontWeight:'800',letterSpacing:-0.7,flexShrink:1}}>{children}</Text>}
export function Icon({name,size=23,color=C.ink}:{name:keyof typeof Ionicons.glyphMap;size?:number;color?:string}){return <Ionicons name={name} size={size} color={color}/>}
export function IconButton({name,onPress,label,color=C.ink}:{name:keyof typeof Ionicons.glyphMap;onPress:()=>void;label:string;color?:string}){return <Pressable accessibilityRole="button" accessibilityLabel={label} onPress={onPress} style={s.iconButton}><Icon name={name} color={color}/></Pressable>}
export function Button({label,onPress,icon,outline=false,disabled=false}:{label:string;onPress:()=>void;icon?:keyof typeof Ionicons.glyphMap;outline?:boolean;disabled?:boolean}){return <Pressable accessibilityRole="button" disabled={disabled} onPress={onPress} style={({pressed})=>[s.button,outline&&s.outline,{opacity:disabled?.45:pressed?.76:1}]}>{icon&&<Icon name={icon} size={18} color={outline?C.ink:C.onAccent}/>}<Txt bold color={outline?C.ink:C.onAccent} style={{flexShrink:1,textAlign:'center'}}>{label}</Txt></Pressable>}
export function Card({children,style}:{children:React.ReactNode;style?:any}){return <View style={[s.card,style]}>{children}</View>}
export function Label({children}:{children:React.ReactNode}){return <Txt size={11} bold color={C.muted} style={{letterSpacing:1.6,textTransform:'uppercase'}}>{children}</Txt>}
export function Section({title,action,onPress}:{title:string;action?:string;onPress?:()=>void}){return <View style={s.rowBetween}><Title size={23}>{title}</Title>{action&&<Pressable onPress={onPress}><Txt size={13} bold color={C.accent}>{action}  ›</Txt></Pressable>}</View>}
export function Empty({children}:{children:React.ReactNode}){return <Card><Txt color={C.muted}>{children}</Txt></Card>}
export function FoldRailHeader({layout,children}:{layout:ReturnType<typeof useResponsive>;children:React.ReactNode}){return <View style={{minHeight:layout.insets.top,paddingHorizontal:layout.padding,paddingRight:Math.max(layout.padding,layout.insets.railRight+layout.padding-layout.insets.right),paddingVertical:8,gap:5,justifyContent:'center',backgroundColor:C.cream}}>{children}</View>}
export function Screen({children,title,subtitle,refreshable=true,showBrand=false,wide: _wide=false}:{children:React.ReactNode;title?:string;subtitle?:string;refreshable?:boolean;showBrand?:boolean;wide?:boolean}){
 const a=useOasis();const path=usePathname();const layout=useResponsive();
 React.useEffect(()=>{const publicPage:Record<string,string>={'/':'home','/media':'media','/word':'resources','/events':'events'};if(a.analytics&&publicPage[path])void count('page_view',publicPage[path])},[path,a.analytics]);
 const tab=['/','/media','/word','/events','/profile'].includes(path),insets=layout.insets;
 const header=<>{showBrand&&<View style={s.rowBetween}><View style={[s.row,{flex:1,minWidth:0}]}><Image source={require('../../assets/oasis-icon.png')} style={{width:43,height:43}}/><View style={{flex:1,minWidth:0}}><Txt size={17} bold>My Oasis</Txt><Txt size={11} color={C.muted}>Oasis of Wisdom Bible Church</Txt></View></View><IconButton name="notifications-outline" label="Notifications" onPress={()=>router.push('/inbox')}/></View>}{title&&<View style={{gap:5}}><Title size={layout.compact?30:36}>{title}</Title>{subtitle&&<Txt color={C.muted}>{subtitle}</Txt>}</View>}{!!a.status&&<Txt size={12} color={C.muted}>{a.status}</Txt>}</>;
 const railHeader=tab&&insets.rail&&(!!title||showBrand);
 return <View style={{flex:1,alignSelf:'stretch',width:'100%',backgroundColor:C.cream,paddingLeft:insets.left,paddingRight:insets.right,paddingTop:railHeader?0:tab?insets.top:insets.rail?Math.max(0,insets.top-52):0,paddingBottom:tab?0:insets.bottom}}>
 {railHeader&&<FoldRailHeader layout={layout}>{header}</FoldRailHeader>}
 <ScrollView style={{flex:1,width:'100%'}} contentContainerStyle={[s.screen,{paddingTop:railHeader?2:12,paddingHorizontal:layout.padding,gap:layout.compact?16:21}]} keyboardShouldPersistTaps="handled" refreshControl={refreshable?<RefreshControl refreshing={a.loading} onRefresh={async()=>{await a.refresh();if(a.account)await a.refreshMember()}} tintColor={C.accent}/>:undefined}>
 {!railHeader&&header}{children}
 </ScrollView></View>
}
export const run=async(fn:()=>Promise<unknown>,success?:string)=>{try{await fn();if(success)Alert.alert('My Oasis',success)}catch(e:any){Alert.alert('My Oasis',e.message||'Please try again.')}};
export const openSite=(path:string)=>run(()=>Linking.openURL(SITE+path));
export function RowLink({icon,title,sub,onPress}:{icon:keyof typeof Ionicons.glyphMap;title:string;sub?:string;onPress:()=>void}){return <Pressable accessibilityRole="button" onPress={onPress} style={[s.row,{paddingVertical:13,borderBottomWidth:1,borderColor:C.line}]}><View style={s.tileIcon}><Icon name={icon}/></View><View style={{flex:1,gap:3}}><Txt bold>{title}</Txt>{sub&&<Txt color={C.muted} size={12}>{sub}</Txt>}</View><Icon name="chevron-forward" size={17} color={C.muted}/></Pressable>}
export function Input({value,onChange,placeholder,secure=false,keyboard='default'}:{value:string;onChange:(s:string)=>void;placeholder:string;secure?:boolean;keyboard?:any}){
 const [shown,setShown]=React.useState(false);
 React.useEffect(()=>{if(!secure)return;const sub=AppState.addEventListener('change',state=>{if(state!=='active')setShown(false)});return()=>sub.remove()},[secure]);
 const input=<TextInput accessibilityLabel={placeholder} value={value} onChangeText={onChange} placeholder={placeholder} placeholderTextColor={C.muted} secureTextEntry={secure&&!shown} keyboardType={keyboard} autoCapitalize="none" autoCorrect={secure?false:undefined} spellCheck={secure?false:undefined} style={[s.input,secure&&{paddingRight:56}]}/>;
 if(!secure)return input;
 return <View style={{position:'relative',alignSelf:'stretch',minWidth:0}}>{input}<Pressable accessibilityRole="button" accessibilityLabel={shown?'Hide password':'Show password'} accessibilityState={{selected:shown}} onPress={()=>setShown(v=>!v)} style={({pressed})=>({position:'absolute',right:5,top:0,bottom:0,minWidth:44,alignItems:'center',justifyContent:'center',opacity:pressed?.65:1})}><Icon name={shown?'eye-off-outline':'eye-outline'} color={C.muted} size={23}/></Pressable></View>
}
const makeStyles=()=>StyleSheet.create({screen:{paddingHorizontal:20,paddingTop:12,paddingBottom:28,gap:21,width:'100%',alignSelf:'stretch'},row:{flexDirection:'row',alignItems:'center',gap:12},rowBetween:{minWidth:0,flexDirection:'row',alignItems:'center',justifyContent:'space-between',gap:10},card:{backgroundColor:C.paper,borderRadius:17,padding:18,gap:12,borderWidth:1,borderColor:C.line},button:{minWidth:0,maxWidth:'100%',flexShrink:1,backgroundColor:C.accent,borderRadius:13,minHeight:48,paddingHorizontal:15,paddingVertical:12,flexDirection:'row',alignItems:'center',justifyContent:'center',gap:7},outline:{backgroundColor:'transparent',borderWidth:1,borderColor:C.line},iconButton:{minWidth:44,minHeight:44,borderRadius:22,backgroundColor:C.paper,alignItems:'center',justifyContent:'center',borderWidth:1,borderColor:C.line},tileIcon:{width:43,height:43,backgroundColor:C.light,borderRadius:15,alignItems:'center',justifyContent:'center'},input:{padding:15,minHeight:49,borderWidth:1,borderColor:C.line,borderRadius:13,backgroundColor:C.paper,color:C.ink,fontSize:15}})

let paletteKey=C.cream,styles=makeStyles();
export const s=new Proxy(styles,{get(_target,prop){if(paletteKey!==C.cream){paletteKey=C.cream;styles=makeStyles()}return styles[prop as keyof typeof styles]}});
