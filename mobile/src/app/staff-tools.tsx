import React,{useCallback,useState} from 'react';
import {router,useFocusEffect} from 'expo-router';
import {useOasis} from '../lib/state';
import {rpc} from '../lib/api';
import {Screen,Card,RowLink,Empty,Txt,C} from '../components/ui';
import {useAppTheme} from '../components/appearance';
export default function StaffTools(){useAppTheme();const a=useOasis(),[role,setRole]=useState(''),[ready,setReady]=useState(false),online=!!a.account&&!a.offlineAccount;
 useFocusEffect(useCallback(()=>{let live=true;setReady(false);setRole('');if(online)void rpc('my_role').then(r=>{if(live)setRole(typeof r==='string'?r:'')}).catch(()=>{}).finally(()=>{if(live)setReady(true)});return()=>{live=false;setReady(false);setRole('')}},[online,a.account?.user_id]));
 const prayerPublisher=['owner','editor','media','devotional'].includes(role),units=a.home?.leader_units||[],attendance=['owner','events','usher'].includes(role),communications=['owner','communications'].includes(role),membership=['owner','membership','records'].includes(role),care=['owner','prayer'].includes(role),events=['owner','events'].includes(role);
 if(!online||!ready)return <Screen><Empty>{online?'Checking your permissions…':'Connect to the internet and sign in.'}</Empty></Screen>;
 return <Screen title="Staff tools" subtitle="Only the workspaces you are authorised to use"><Card>{prayerPublisher&&<RowLink title="Today in Prophecy" sub="Publish daily prayer videos" icon="play-circle-outline" onPress={()=>router.push('/staff-prophetic-prayer')}/>}{attendance&&<RowLink title="Attendance" sub="Scan cards, search members, check in and view live totals" icon="scan-outline" onPress={()=>router.push('/staff-attendance')}/>}
 {events&&<RowLink title="Event management" sub="Registration approvals and programme passes" icon="calendar-outline" onPress={()=>router.push('/staff-events')}/>}
 {membership&&<RowLink title="First-timer follow-up" sub="Consented, assigned visitor records" icon="people-outline" onPress={()=>router.push({pathname:'/staff-followups',params:{kind:'visitor'}})}/>}
 {care&&<RowLink title="Pastoral follow-up" sub="Assigned care cases and private progress" icon="heart-outline" onPress={()=>router.push({pathname:'/staff-followups',params:{kind:'care'}})}/>}
 {communications&&<RowLink title="Church notifications" sub="Compose, schedule and review delivery" icon="notifications-outline" onPress={()=>router.push('/staff-notifications')}/>}
 {role==='owner'&&<RowLink title="Quick analytics" sub="Church, membership and media statistics" icon="stats-chart-outline" onPress={()=>router.push('/staff-analytics')}/>}
 {units.map((x:any)=><RowLink key={x.slug} title={x.title} sub="Department management" icon="people-outline" onPress={()=>router.push({pathname:'/staff-department',params:{unit:x.slug}})}/>)}
 {!prayerPublisher&&!attendance&&!communications&&!membership&&!care&&!events&&!units.length&&<Empty>No mobile staff workspaces are available for your active role.</Empty>}
 <Txt color={C.muted} size={12}>Full administration remains on the website. Staff tools require a live connection and server permission.</Txt></Card></Screen>
}
