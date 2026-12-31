import React,{useEffect,useState} from 'react';
import {View,TextInput,Pressable} from 'react-native';
import {router} from 'expo-router';
import {useOasis} from '../lib/state';
import {JournalEntry,listJournal,saveJournal,verseKey} from '../lib/journal';
import {Button,Card,Txt,C,s,Icon} from './ui';
const colors=[{name:'',label:'None',value:'#77827B'},{name:'gold',label:'Gold',value:'#D1A54B'},{name:'green',label:'Green',value:'#70A779'},{name:'blue',label:'Blue',value:'#77A9D5'},{name:'rose',label:'Rose',value:'#D78AA6'}];
export function VerseJournal({version,book,chapter,verse,title,verseText,onSaved}:{version:string;book:string;chapter:number;verse:string;title:string;verseText?:string;onSaved?:(v:JournalEntry)=>void}){
 const a=useOasis(),ref=verseKey(version,book,chapter,verse),[prior,setPrior]=useState<JournalEntry>(),[body,setBody]=useState(''),[color,setColor]=useState(''),[bookmark,setBookmark]=useState(false),[ready,setReady]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(''),[retry,setRetry]=useState(0);const online=!!a.account&&!a.offlineAccount;
 useEffect(()=>{let live=true;void Promise.resolve().then(()=>{if(!live)return;setPrior(undefined);setBody('');setColor('');setBookmark(false);setReady(false);setError('');if(online)void listJournal().then(rows=>{const j=rows.find(x=>x.kind==='verse'&&x.ref===ref);if(live){setPrior(j);setBody(j?.body||'');setColor(j?.color||'');setBookmark(j?.bookmarked||false);setReady(true)}}).catch(e=>{if(live)setError(e.message||'Could not load saved verse.')})});return()=>{live=false}},[online,ref,a.account?.user_id,retry]);
 async function save(){if(!ready||busy)return;setBusy(true);setError('');try{const item=await saveJournal({kind:'verse',ref,title,body,color,bookmarked:bookmark},prior);setPrior(item);onSaved?.(item)}catch(e:any){setError(e.message||'Could not save verse.')}finally{setBusy(false)}}
 return <Card><Txt bold size={19}>{title}</Txt>{!!verseText&&<Txt size={18}>{verseText}</Txt>}{!online?<><Txt color={C.muted}>{a.account?'Connect to the internet to save this verse.':'Sign in to save Bible bookmarks, highlights and notes.'}</Txt>{!a.account&&<Button label="Sign in" outline onPress={()=>router.push('/profile')}/>}</>:<>
 {!ready?<><Txt color={error?C.red:C.muted}>{error||'Loading verse options…'}</Txt>{!!error&&<Button label="Retry" outline onPress={()=>setRetry(x=>x+1)}/>}</>:<>
 <Button label={bookmark?'Bookmarked · tap to remove':'Bookmark verse'} icon={bookmark?'bookmark':'bookmark-outline'} outline={!bookmark} disabled={busy} onPress={()=>setBookmark(x=>!x)}/>
 <Txt bold size={13}>Highlight colour</Txt><View style={{flexDirection:'row',flexWrap:'wrap',gap:10}}>{colors.map(x=><Pressable key={x.label} accessibilityRole="button" accessibilityLabel={x.label+' highlight'} accessibilityState={{selected:x.name===color}} disabled={busy} onPress={()=>setColor(x.name)} style={{alignItems:'center',gap:5,minWidth:47}}><View style={{height:39,width:39,borderRadius:20,backgroundColor:x.value,borderWidth:x.name===color?3:1,borderColor:x.name===color?C.ink:C.line,alignItems:'center',justifyContent:'center'}}>{x.name===color&&<Icon name="checkmark" size={19} color="#102016"/>}</View><Txt size={11}>{x.label}</Txt></Pressable>)}</View>
 <TextInput multiline value={body} onChangeText={x=>setBody(x.slice(0,20000))} placeholder="Write a Bible note" placeholderTextColor={C.muted} style={[s.input,{minHeight:85,textAlignVertical:'top'}]}/>{!!error&&<Txt color={C.red}>{error}</Txt>}
 <Button label={busy?'Saving…':'Save verse to My Oasis'} disabled={busy||(!prior&&!bookmark&&!color&&!body.trim())} onPress={()=>void save()}/></>}
 </>}</Card>
}
