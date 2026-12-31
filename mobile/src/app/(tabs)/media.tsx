import React,{useState} from 'react';
import {View,Pressable,Share} from 'react-native';
import {router} from 'expo-router';
import {useOasis} from '../../lib/state';
import {C,Screen,Card,Title,Txt,Label,Icon,Button,Empty,Input,run,s} from '../../components/ui';
import {Item,validVideo,https,ops,mediaCount} from '../../lib/api';
import {Artwork} from '../../components/artwork';
import {sermonLink} from '../../lib/sermons';
import {audioFor} from '../../lib/media-match';
export default function Media(){const a=useOasis();const [mode,setMode]=useState<'video'|'audio'>('audio'),[query,setQuery]=useState(''),[busy,setBusy]=useState('');
 const rows:Item[]=mode==='video'?(a.data.media.videos||[]):(a.data.media.podcast_episodes||[]);
 const playedLabel=(x:Item)=>mode==='video'?(a.played['video:'+x.videoId]?'Watched':a.played['audio:'+audioFor(x,a.data.media.podcast_episodes||[])?.id]?'Listened':''):(a.played['audio:'+x.id]?'Listened':x.youtubeId&&a.played['video:'+x.youtubeId]?'Watched':'');
 const matched=rows.filter(x=>String(x.title||'').toLowerCase().includes(query.toLowerCase()));
 const live=a.data.media.live,active=live?.status==='live'&&validVideo(live.videoId)&&a.now.getTime()-Date.parse(live.checked_at||a.data.media.video_checked_at)<900000;
 const open=(x:Item)=>mode==='audio'?run(async()=>{await a.play(x);router.push('/now-playing')}):validVideo(x.videoId)&&router.push({pathname:'/video',params:{id:x.videoId,title:x.title}});
 const save=(x:Item)=>{if(!a.account){router.push('/profile');return;}const url=mode==='audio'?x.audio:'https://www.youtube.com/watch?v='+x.videoId;if(!https(url))return;void run(async()=>{await ops('save_sermon',{title:x.title,url});await a.refreshMember()},'Saved to My Oasis.')};
 return <Screen title="Watch & listen">
 <Card style={{backgroundColor:C.deep,borderColor:C.deep,padding:0,overflow:"hidden"}}><Pressable accessibilityRole="button" onPress={()=>{const x=active?live:rows[0];if(x){if(active)router.push({pathname:"/video",params:{id:live.videoId,title:"Live service",live:"1"}});else open(x)}}}><Artwork item={active?live:rows[0]} kind={active?'video':mode} media={a.data.media} style={{width:"100%",aspectRatio:16/9}}/><View style={{padding:17,gap:8}}><Label><Txt color="#E5CB91" bold size={12}>{active?'LIVE NOW':'LATEST FROM OASIS'}</Txt></Label><Title color="#fff">{active?'Church is live':rows[0]?.title||'Catch up on the Word'}</Title><Txt color="#BBD2C2">{active?'Join the service in real time.':mode==='video'?'Watch the latest message':'Listen to the latest message'}</Txt>{active&&<Button label="Watch live" icon="play" onPress={()=>router.push({pathname:'/video',params:{id:live.videoId,title:'Live service',live:'1'}})}/>}</View></Pressable></Card>
 <View style={{flexDirection:'row',gap:8}}>{(['audio','video'] as const).map(m=><Pressable key={m} onPress={()=>setMode(m)} style={{flex:1,backgroundColor:m===mode?C.dark:C.paper,borderRadius:15,padding:13,alignItems:'center'}}><Txt bold color={m===mode?'#fff':C.ink}>{m==='video'?'Video':'Audio'}</Txt></Pressable>)}</View>
 <Input value={query} onChange={setQuery} placeholder="Search messages or ministers"/>
 {!matched.length&&<Empty>No matching messages. Pull down to refresh.</Empty>}
 {matched.map((x,i)=><Card key={String(x.videoId||x.id||i)} style={{padding:12,gap:8,backgroundColor:"transparent"}}><Pressable style={s.row} onPress={()=>open(x)}><Artwork item={x} kind={mode} media={a.data.media} compact style={{width:mode==='video'?120:72,height:72,borderRadius:12}}/><View style={{flex:1,gap:5}}><Txt bold lines={3}>{x.title}</Txt><Txt size={12} color={C.muted}>{x.date||x.age||'Sermon'}{x.duration?' · '+x.duration:''}</Txt>{!!playedLabel(x)&&<Txt size={12} color={C.accent}>✓ {playedLabel(x)}</Txt>}</View><Icon name="play-circle" size={29}/></Pressable><View style={{flexDirection:'row',gap:9,flexWrap:'wrap'}}><Button label="Share" icon="share-social-outline" outline onPress={()=>run(()=>Share.share({message:x.title+'\n'+sermonLink(mode,x)}))}/><Button label="Save" icon="bookmark-outline" outline onPress={()=>save(x)}/>{mode==='audio'&&<Button label={a.downloads.some(d=>d.id===x.id)?'Downloaded':busy===x.id?'Downloading…':'Download'} icon="download-outline" outline disabled={!!busy||a.downloads.some(d=>d.id===x.id)} onPress={()=>{setBusy(x.id);void run(async()=>{await a.saveOffline('audio',x);if(a.analytics)void mediaCount('audio_download',x.id)},'Available offline.').finally(()=>setBusy(''))}}/>}</View></Card>)}
 </Screen>}
