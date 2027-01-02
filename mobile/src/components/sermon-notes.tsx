import React,{useEffect,useRef,useState,type ComponentRef} from 'react';
import {TextInput,View} from 'react-native';
import {router} from 'expo-router';
import {useOasis} from '../lib/state';
import {JournalEntry,listJournal,saveJournal} from '../lib/journal';
import {Card,Title,Txt,Button,C,s} from './ui';

// This composer remains on the playback screen; it never navigates away or pauses media.
export function SermonNotes({title,reference,onFocus}:{title:string;reference:string;onFocus?:(input:ComponentRef<typeof TextInput>|null)=>void}){
 const input=useRef<ComponentRef<typeof TextInput>>(null);
 const a=useOasis(),uid=a.account?.user_id,online=!!uid;
 const [prior,setPrior]=useState<JournalEntry>(),[body,setBody]=useState(''),[loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[message,setMessage]=useState(''),[error,setError]=useState(''),[retry,setRetry]=useState(0);
 useEffect(()=>{let active=true;void Promise.resolve().then(()=>{if(!active)return;setPrior(undefined);setBody('');setMessage('');setError('');setLoading(online);
 if(online)void listJournal().then(items=>{if(active){const item=items.find(x=>x.kind==='note'&&x.ref===reference);setPrior(item);setBody(item?.body||'')}}).catch(e=>{if(active)setError(e.message||'Could not load your note.')}).finally(()=>{if(active)setLoading(false)})});
 return()=>{active=false}},[uid,online,reference,retry]);
 async function save(){if(!online||loading||busy||!body.trim())return;setBusy(true);setError('');setMessage('');try{const row=await saveJournal({kind:'note',ref:reference,title:title.slice(0,180),body,color:'',bookmarked:false},prior);setPrior(row);setMessage(row._pending?'Saved on this device. It will sync when you reconnect.':'Saved to your My Oasis account.')}catch(e:any){setError(e.message||'Could not save. Please try again.')}finally{setBusy(false)}}
 return <Card><Title size={21}>Sermon notes</Title>{!online?<><Txt color={C.muted}>{'Sign in to save and sync your private notes.'}</Txt>{!uid&&<Button label="Sign in" outline onPress={()=>router.push('/profile')}/>}</>:<>
 {loading?<Txt color={C.muted}>Loading your note…</Txt>:error&&!prior&&!body?<View style={{gap:8}}><Txt color={C.red}>{error}</Txt><Button label="Retry" outline onPress={()=>setRetry(x=>x+1)}/></View>:<>
 <TextInput ref={input} onFocus={()=>onFocus?.(input.current)} accessibilityLabel="Sermon notes" multiline value={body} onChangeText={v=>{setBody(v.slice(0,20000));setMessage('')}} placeholder="Write down what stands out to you…" placeholderTextColor={C.muted} style={[s.input,{minHeight:104,maxHeight:180,textAlignVertical:'top'}]}/>
 <Button label={busy?'Saving…':'Save note'} disabled={busy||!body.trim()} onPress={()=>void save()}/>
 {!!error&&<Txt color={C.red}>{error}</Txt>}{!!message&&<Txt color={C.accent}>{message}</Txt>}
 <Txt size={12} color={C.muted}>Your note is saved offline when disconnected and syncs when you reconnect.</Txt></>}
 </>}</Card>
}
