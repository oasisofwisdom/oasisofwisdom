import React from 'react';
import {Linking} from 'react-native';
import {useLocalSearchParams} from 'expo-router';
import {useOasis} from '../lib/state';
import {Screen,Title,Txt,Card,Button,Empty,run,C} from '../components/ui';
import {useAppTheme} from '../components/appearance';
import {COLLECTIONS,managedRows,ManagedCard,ManagedProgress,openManaged,shareNews,managedUrl} from '../components/managed-content';
import {SITE} from '../lib/config';
export default function ManagedContent(){useAppTheme();const a=useOasis(),params=useLocalSearchParams<{kind?:string;id?:string}>(),kind=params.kind&&Object.prototype.hasOwnProperty.call(COLLECTIONS,params.kind)?params.kind:'discipleship',rows=managedRows(a.data.content,kind),x=params.id?rows.find(r=>r.slug===params.id):undefined;
if(kind==='news')rows.sort((a,b)=>String(b.date||'').localeCompare(String(a.date||'')));
return <Screen title={x?.title||COLLECTIONS[kind]} subtitle={x?.category}>
{params.id&&!x?<Empty>This content is no longer published.</Empty>:x?<><ManagedCard item={x}/>{kind==='news'&&<><Card><Txt>{String(x.body||'').replace(/<[^>]+>/g,'')}</Txt><Txt size={13} color={C.muted}>{[x.author,x.date].filter(Boolean).join(' · ')}</Txt><Button label="Share article" onPress={()=>run(()=>shareNews(x))}/><Button label="Read on website" outline onPress={()=>run(()=>Linking.openURL(SITE+'/news/?article='+encodeURIComponent(x.slug)))}/></Card></>}
{kind==='discipleship'&&managedRows(a.data.content,'discipleship-lesson').filter(l=>l.course===x.slug).map(l=><Card key={l.slug}><Title size={20}>Lesson {l.order||''} · {l.title}</Title>{!!l.scripture&&<Txt color={C.accent}>{l.scripture}</Txt>}<Txt>{l.description}</Txt>{!!managedUrl(l.url)&&<Button label="Study material" outline onPress={()=>run(()=>Linking.openURL(managedUrl(l.url)))}/>}</Card>)}
{String(x.days||'').split(/\n/).map(v=>v.trim()).filter(Boolean).map((reading,index)=><ManagedProgress key={index} kind={kind} slug={x.slug} reading={reading} index={index}/>)}</>:<>{kind==='reading-plan-detail'&&<Card><Title size={21}>Bible in a year</Title><Button label="Open original 365-day plan" onPress={()=>run(()=>Linking.openURL(SITE+'/bible-plan/'))}/></Card>}{rows.map(r=><ManagedCard key={r.slug} item={r}><Button label="Read" onPress={()=>openManaged(kind,r.slug)}/></ManagedCard>)}{!rows.length&&<Empty>New content will appear here when published.</Empty>}</>}</Screen>
}
