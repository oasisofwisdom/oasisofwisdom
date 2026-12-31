import {useAppTheme} from '../components/appearance';
import React from 'react';
import {Share} from 'react-native';
import {router,useLocalSearchParams} from 'expo-router';
import {useOasis} from '../lib/state';
import {Screen,Title,Txt,Card,Button,Label,Empty,C,run} from '../components/ui';
import {ops} from '../lib/api';
import {time12,dateTime12} from '../lib/event-time';
import {appLink} from '../lib/app-links';
import {addChurchEvent} from '../lib/calendar';
import {appMetric} from '../lib/metrics';
export default function EventDetail(){useAppTheme();const a=useOasis(),{slug}=useLocalSearchParams<{slug:string}>();const x=a.data.content.find(x=>x.kind==='event'&&x.slug===slug);if(!x)return <Screen><Empty>Programme unavailable. Refresh the events page.</Empty></Screen>;
 const matching=a.programmes.filter(p=>p.calendar_event_slug===slug||p.event_slug===slug||String(p.title||'').trim().toLowerCase()===String(x.title).trim().toLowerCase()&&String(p.starts_at||'').slice(0,10)===x.start);
 const programme=matching.length===1?matching[0]:undefined;
 const registered=programme&&(a.home?.registrations||[]).some((r:any)=>r.programme_id===programme.id||r.event_id===programme.id);
 const interest=!!a.reading.interest[slug],current=(x.start<=a.today&&(x.end||x.start)>=a.today);
 return <Screen refreshable={false}><Label>{x.category||'Church programme'}</Label><Title size={34}>{x.title}</Title><Card><Label>Date & time</Label><Title size={22}>{new Date(x.start+'T12:00:00').toLocaleDateString('en-NG',{weekday:'long',month:'long',day:'numeric',year:'numeric'})}</Title>{x.end&&x.end!==x.start&&<Txt>Through {new Date(x.end+'T12:00:00').toLocaleDateString('en-NG',{month:'long',day:'numeric',year:'numeric'})}</Txt>}{x.time&&<Txt color={C.accent} bold>{time12(x.time)}</Txt>}{Object.entries(x.start_times||{}).length>1&&Object.entries(x.start_times).map(([d,t])=><Txt key={d}>{d}: {time12(t)}</Txt>)}</Card>{(x.description||x.note)&&<Card><Txt>{x.description||x.note}</Txt></Card>}{programme&&<Card><Label>Official registration</Label><Txt>{programme.starts_at?dateTime12(programme.starts_at):programme.title}</Txt><Button label={registered?'Registered':'Register for programme'} disabled={!!registered} onPress={()=>run(async()=>{await ops('register',{programme_id:programme.id});await a.refreshMember()},'Registration submitted.')}/></Card>}{!a.account&&<Button label="Sign in for member registrations" outline onPress={()=>router.push('/profile')}/>}<Card><Button label={interest?'Interested · remove interest':a.account?'Register interest':'Save programme'} icon={interest?'checkmark-circle-outline':'bookmark-outline'} onPress={()=>run(()=>a.toggleInterest(slug))}/><Txt size={12} color={C.muted}>{a.account?"Your interest is saved in My Oasis. This is not a confirmed registration or attendance record.":"Save this programme on this device, or sign in to register interest with the church."}</Txt></Card>{current&&<Card><Button label="Mark attendance / scan QR" icon="qr-code-outline" onPress={()=>router.push({pathname:'/checkin',params:programme?{service:String(programme.id)}:{}})}/><Txt size={12} color={C.muted}>Attendance is recorded only while the church check-in window is open.</Txt></Card>}<Button label="Add to my calendar" icon="calendar-outline" onPress={()=>run(async()=>{if(a.analytics)appMetric("calendar");await addChurchEvent(x,programme)})}/><Button label="Share programme" outline icon="share-social-outline" onPress={()=>run(()=>Share.share({message:x.title+'\n'+appLink('event',{slug})}))}/></Screen>
}
