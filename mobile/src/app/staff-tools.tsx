import {StaffPicker} from '../components/staff-list';
import {Alert} from 'react-native';
import React,{useCallback,useState} from 'react';
import {router,useFocusEffect} from 'expo-router';
import {useOasis} from '../lib/state';
import {rpc} from '../lib/api';
import {Screen,Card,RowLink,Empty,Txt,C,run,openSite} from '../components/ui';
import {useAppTheme} from '../components/appearance';
export default function StaffTools(){useAppTheme();const a=useOasis(),[role,setRole]=useState(''),[workspace,setWorkspace]=useState<any>(null),[ready,setReady]=useState(false),online=!!a.account&&!a.offlineAccount;
 useFocusEffect(useCallback(()=>{let live=true;setReady(false);setRole('');setWorkspace(null);if(online)void Promise.all([rpc('my_role'),rpc('oasis_staff_workspaces',{p_role:null}).catch(()=>null)]).then(([r,w])=>{if(live){setRole(typeof r==='string'?r:'');setWorkspace(w)}}).catch(()=>{}).finally(()=>{if(live)setReady(true)});return()=>{live=false;setReady(false);setRole('');setWorkspace(null)}},[online,a.account?.user_id]));
 const prayerPublisher=['owner','editor','media','devotional'].includes(role),units=a.home?.leader_units||[],attendance=['owner','events','usher'].includes(role),communications=['owner','communications'].includes(role),membership=['owner','membership','records'].includes(role),care=['owner','prayer'].includes(role),events=['owner','events'].includes(role);
 if(!online||!ready)return <Screen><Empty>{online?'Checking your permissions…':'Connect to the internet and sign in.'}</Empty></Screen>;
 return <Screen title="Staff tools" subtitle="Only the workspaces you are authorised to use">{workspace?.roles?.length>1&&<StaffPicker title="Switch staff workspace" rows={workspace.roles.map((r:string)=>({id:r,label:r==="owner"?"Full access":r}))} value={role} label={r=>r.label} onSelect={x=>{if(x.id!==role)Alert.alert("Switch workspace?","Save any unfinished work first.",[{text:"Cancel",style:"cancel"},{text:"Switch",onPress:()=>run(async()=>{await rpc("oasis_staff_workspaces",{p_role:x.id});setRole(await rpc("my_role"));setWorkspace(await rpc("oasis_staff_workspaces",{p_role:null}))})}])}}/>}<Card>{prayerPublisher&&<RowLink title="Today in Prophecy" sub="Publish daily prayer videos" icon="play-circle-outline" onPress={()=>router.push('/staff-prophetic-prayer')}/>}{attendance&&<RowLink title="Attendance" sub="Scan cards, search members, check in and view live totals" icon="scan-outline" onPress={()=>router.push('/staff-attendance')}/>}
 {events&&<RowLink title="Event management" sub="Registration approvals and programme passes" icon="calendar-outline" onPress={()=>router.push('/staff-events')}/>}
 {membership&&<RowLink title="First-timer follow-up" sub="Consented, assigned visitor records" icon="people-outline" onPress={()=>router.push({pathname:'/staff-followups',params:{kind:'visitor'}})}/>}
 {care&&<RowLink title="Pastoral follow-up" sub="Assigned care cases and private progress" icon="heart-outline" onPress={()=>router.push({pathname:'/staff-followups',params:{kind:'care'}})}/>}
 {["owner","communications","records"].includes(role)&&<RowLink title="SMS Centre" sub="Compose, schedule and review cost" icon="chatbubble-outline" onPress={()=>router.push("/staff-sms")}/>}
 {communications&&<RowLink title="Church notifications" sub="Compose, schedule and review delivery" icon="notifications-outline" onPress={()=>router.push('/staff-notifications')}/>}
 {role==='owner'&&<RowLink title="Quick analytics" sub="Church, membership and media statistics" icon="stats-chart-outline" onPress={()=>router.push('/staff-analytics')}/>}
 {units.map((x:any)=><RowLink key={x.slug} title={x.title} sub="Department management" icon="people-outline" onPress={()=>router.push({pathname:'/staff-department',params:{unit:x.slug}})}/>)}
 {role&&<RowLink title="Website administration" sub="Additional authorised tools; sign in if prompted" icon="globe-outline" onPress={()=>openSite("/admin/")}/>}{!role&&!units.length&&<Empty>No staff workspace is assigned.</Empty>}
 <Txt color={C.muted} size={12}>Full administration remains on the website. Staff tools require a live connection and server permission.</Txt></Card></Screen>
}
