import React,{useCallback,useState} from 'react';
import {View} from 'react-native';
import {useFocusEffect} from 'expo-router';
import {useOasis} from '../lib/state';
import {Item,rpc} from '../lib/api';
import {Screen,Card,Title,Txt,Empty,Button,C,s} from '../components/ui';
import {useAppTheme} from '../components/appearance';
const day=(d:Date)=>new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos',year:'numeric',month:'2-digit',day:'2-digit'}).format(d);
export default function StaffAnalytics(){useAppTheme();const a=useOasis(),[days,setDays]=useState(30),[report,setReport]=useState<Item|null>(null),[error,setError]=useState(''),online=!!a.account&&!a.offlineAccount;
 useFocusEffect(useCallback(()=>{let live=true;setReport(null);setError('');if(online)void rpc('my_role').then(r=>{if(r!=='owner')throw Error('Full access administrator required.');const today=new Date();return rpc('oasis_analytics_report',{p_from:day(new Date(today.getTime()-(days-1)*86400000)),p_to:day(today)})}).then(r=>{if(live)setReport(r)}).catch(e=>{if(live)setError(e.message)});return()=>{live=false;setReport(null)}},[online,a.account?.user_id,days]));
 if(!online)return <Screen><Empty>Connect to see live analytics.</Empty></Screen>;
 return <Screen title="Quick analytics" subtitle="Church and media overview"><View style={s.row}>{[7,30,90].map(x=><Button key={x} label={x+' days'} outline={days!==x} onPress={()=>setDays(x)}/>)}</View>{!report?<Empty>{error||'Loading authorised analytics…'}</Empty>:<>{[
 {title:'Membership',rows:[['Church members',report.membership?.members],['My Oasis accounts',report.membership?.accounts],['Verified accounts',report.membership?.verified_accounts],['New accounts',report.membership?.new_accounts]]},
 {title:'Church activity',rows:[['Visitor forms',report.church?.visitors],['Membership forms',report.church?.membership_forms],['Completed service attendance',(report.church?.services||[]).reduce((n:number,r:Item)=>n+Number(r.total||0),0)],['Event registrations',(report.church?.events||[]).reduce((n:number,r:Item)=>n+Number(r.registered||0),0)]]},
 {title:'Media and website',rows:[['Website page views',report.website?.views],['Audio plays',report.media?.podcast_plays],['Video plays',report.media?.video_plays]]},
 {title:'Communication',rows:[['Inbox notices',report.communication?.inbox_notices],['Read notices',report.communication?.read_notices],['Emails sent',report.communication?.emails_sent]]}
 ].map(group=><Card key={group.title}><Title size={22}>{group.title}</Title>{group.rows.map(([label,value])=><View key={label} style={s.rowBetween}><Txt>{label}</Txt><Title size={22} color={C.accent}>{typeof value==='number'?value.toLocaleString():'—'}</Title></View>)}</Card>)}<Card><Title size={22}>Recent completed services</Title>{(report.church?.services||[]).slice(-10).reverse().map((r:Item,i:number)=><View key={i} style={s.rowBetween}><View style={{flex:1}}><Txt bold>{r.label}</Txt><Txt color={C.muted} size={12}>{r.day}</Txt></View><Title size={21}>{r.total}</Title></View>)}</Card><Txt size={12} color={C.muted}>Aggregated server records; completed services only. Membership totals are current, while activity totals cover the selected dates.</Txt></>}</Screen>
}
