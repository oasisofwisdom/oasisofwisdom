import React from 'react';
import {View,Image,Pressable,ImageBackground} from 'react-native';
import {LinearGradient} from 'expo-linear-gradient';
import {router} from 'expo-router';
import {useOasis} from '../../lib/state';
import {C,Screen,Card,Title,Txt,Label,Icon,Section,Button,s} from '../../components/ui';
import {SITE} from '../../lib/config';
import {validVideo} from '../../lib/api';
export default function Home(){
 const a=useOasis(),profile=a.home?.profile,name=String(profile?.full_name||a.account?.display_name||'').trim().split(' ')[0];
 const hour=a.now.getHours(),greeting=hour<12?'Good morning':hour<17?'Good afternoon':'Good evening';
 const localMonthDay=String(a.now.getMonth()+1).padStart(2,'0')+'-'+String(a.now.getDate()).padStart(2,'0');
 const birthday=!!profile?.birthday_month_day&&String(profile.birthday_month_day).slice(-5)===localMonthDay;
 const anniversary=!!profile?.wedding_date&&String(profile.wedding_date).slice(-5)===localMonthDay;
 const monthly=a.data.content.find(x=>x.kind==='monthly'&&x.slug===a.today.slice(0,7));
 const prophecy=a.data.content.find(x=>x.kind==='prophecy'&&x.slug===a.today.slice(0,4));
 const live=a.data.media.live,active=live?.status==='live'&&validVideo(live.videoId)&&a.now.getTime()-Date.parse(live.checked_at||a.data.media.video_checked_at)<15*60*1000;
 const video=(a.data.media.videos||[])[0],dev=a.data.dev.current;
 const next=a.data.content.filter(x=>x.kind==='event'&&(x.end||x.start)>=a.today).sort((x,y)=>String(x.start).localeCompare(y.start))[0];
 return <Screen showBrand>
 <View style={{gap:6}}><Label>{a.now.toLocaleDateString('en-NG',{weekday:'long',day:'numeric',month:'long'})}</Label><Title size={34}>{greeting}{name?', '+name:'.'}</Title><Txt color={C.muted}>A little closer to God, every day.</Txt></View>
 {(birthday||anniversary)&&<LinearGradient colors={['#835C26','#C69E5A']} style={{borderRadius:23,padding:23,gap:9}}><Icon name={birthday?'gift-outline':'heart-outline'} size={28} color="#fff"/><Title size={30} color="#fff">{birthday?'Happy birthday':'Happy anniversary'}{name?', '+name:''}!</Title><Txt color="#fff">May God fill this new chapter with joy, grace and boundless blessings. With love from your Oasis family.</Txt></LinearGradient>}
 <ImageBackground source={{uri:SITE+'/assets/gallery/church-13-640.webp'}} imageStyle={{borderRadius:26}} style={{minHeight:240,borderRadius:26,overflow:'hidden',backgroundColor:C.deep}}><LinearGradient colors={['rgba(8,39,30,0.22)','#0B3229']} style={{flex:1,justifyContent:'flex-end',padding:23,gap:10}}><View style={{flexDirection:'row',gap:7,alignItems:'center'}}><View style={{width:8,height:8,backgroundColor:active?'#FF5959':'#DDBA74',borderRadius:4}}/><Txt color="#F1DAA1" bold size={12}>{active?'LIVE NOW':'WORSHIP WITH US'}</Txt></View><Title size={32} color="#fff">{active?'Join the service':video?.title||'Encounter the Word'}</Title><Txt color="#E0EAE3" size={13}>{active?'Watch live from wherever you are.':'Messages of faith, wisdom and transformation.'}</Txt><Pressable style={{alignSelf:'flex-start',flexDirection:'row',gap:8,alignItems:'center',backgroundColor:'#F2D69D',borderRadius:14,paddingHorizontal:16,paddingVertical:11}} onPress={()=>active?router.push({pathname:'/video',params:{id:live.videoId,title:'Live service',live:'1'}}):video&&validVideo(video.videoId)?router.push({pathname:'/video',params:{id:video.videoId,title:video.title}}):router.push('/media')}><Icon name="play" size={17}/><Txt bold>{active?'Watch live':'Watch sermon'}</Txt></Pressable></LinearGradient></ImageBackground>
 <View style={{flexDirection:'row',justifyContent:'space-between',gap:7}}>{([{icon:'book-outline',label:'Devotional',path:'/word'},{icon:'scan-outline',label:'Check in',path:'/checkin'},{icon:'download-outline',label:'Downloads',path:'/downloads'},{icon:'person-outline',label:'My Oasis',path:'/profile'}] as const).map(x=><Pressable key={x.label} accessibilityRole="button" onPress={()=>router.push(x.path)} style={{flex:1,alignItems:'center',gap:8}}><View style={{width:57,height:57,backgroundColor:C.paper,borderRadius:20,borderWidth:1,borderColor:C.line,alignItems:'center',justifyContent:'center'}}><Icon name={x.icon}/></View><Txt size={11} bold>{x.label}</Txt></Pressable>)}</View>
 {monthly&&<Card style={{backgroundColor:'#E8EEE4',borderColor:'#DCE5D8'}}><Label>{a.now.toLocaleDateString('en-NG',{month:'long'})} in prophecy</Label><Title size={26}>{monthly.title}</Title>{!!monthly.description&&<Txt>{monthly.description}</Txt>}{!!monthly.declaration&&<Txt>{String(monthly.declaration)}</Txt>}</Card>}
 {prophecy&&<Card><Label>{a.today.slice(0,4)} watchword</Label><Title size={25}>{prophecy.title}</Title>{!!prophecy.description&&<Txt color={C.muted}>{prophecy.description}</Txt>}</Card>}
 <Section title="Daily devotional" action="Explore" onPress={()=>router.push('/word')}/>
 <Card><View style={s.row}><View style={[s.tileIcon,{backgroundColor:'#F0E5CA'}]}><Icon name="sunny-outline" color="#83622D"/></View><View style={{flex:1,gap:3}}><Label>{dev?.publish_day||'Quiet time'}</Label><Title size={23}>{dev?.title||'Start your day with the Word'}</Title><Txt size={13} color={C.muted}>{dev?.scripture_ref||'Browse published devotionals'}</Txt></View></View><Button label="Read devotional" onPress={()=>dev?router.push({pathname:'/reader',params:{id:dev.id}}):router.push('/word')} outline/></Card>
 {next&&<><Section title="Coming up" action="All events" onPress={()=>router.push('/events')}/><Card><View style={s.row}><View style={{backgroundColor:C.dark,borderRadius:15,padding:12,alignItems:'center',minWidth:62}}><Txt color="#ECD6A7" bold size={11}>{new Date(next.start+'T12:00:00').toLocaleDateString('en-NG',{month:'short'})}</Txt><Title color="#fff">{String(next.start).slice(-2)}</Title></View><View style={{flex:1}}><Txt bold>{next.title}</Txt><Txt color={C.muted} size={13}>{next.time||next.start} · Oasis, Ilorin</Txt></View></View></Card></>}
 </Screen>
}
