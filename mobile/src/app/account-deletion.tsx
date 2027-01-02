import React,{useEffect,useState} from 'react';
import {Alert} from 'react-native';
import {useAppTheme} from '../components/appearance';
import {Screen,Card,Title,Txt,Button,C,openSite} from '../components/ui';
import {useOasis} from '../lib/state';
import {rpc} from '../lib/api';

type RequestRecord={id:string;status:'requested'|'reviewing'|'ready'|'completed'|'cancelled';requested_at:string};
const labels:Record<RequestRecord['status'],string>={requested:'Request received',reviewing:'Under review',ready:'Approved for verified removal',completed:'Completed',cancelled:'Closed without deletion'};

export default function AccountDeletion(){
 const a=useOasis();
 const online=!!(a.account||a.needsAccount)&&!a.offlineAccount&&!a.mfa;
 return <DeletionRequest key={String(online)+':'+(a.account?.user_id??'unlinked')} online={online}/>;
}
function DeletionRequest({online}:{online:boolean}){
 useAppTheme();
 const [record,setRecord]=useState<RequestRecord|null>(null),[checked,setChecked]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 useEffect(()=>{let active=true;
  if(online)void rpc('oasis_account_deletion',{p_action:'status'}).then(r=>{if(active){setRecord(r);setChecked(true)}}).catch(()=>{if(active)setMessage('Unable to verify your account. Use the website option below if you cannot sign in.')});
  return()=>{active=false};
 },[online]);
 async function submit(){
  setBusy(true);setMessage('');
  try{setRecord(await rpc('oasis_account_deletion',{p_action:'request'}));setChecked(true)}
  catch{setMessage('Unable to submit a verified request. Please try reconnecting or use the website or email option.')}
  finally{setBusy(false)}
 }
 const pending=record&&['requested','reviewing','ready'].includes(record.status);
 return <Screen title="Delete My Oasis account" refreshable={false}>
  <Card><Title size={22}>Permanent account deletion</Title><Txt>You can request deletion of your My Oasis account and associated personal data. This does not simply sign you out. An authorised church administrator verifies and processes your request.</Txt><Txt color={C.muted}>Separate records may only be retained where justified; the church will explain any applicable exception. Uninstalling the app does not remove the online account.</Txt>
  {pending?<><Title size={18}>{labels[record.status]}</Title><Txt>Request reference: {record.id}</Txt><Txt color={C.muted}>The account remains available until the verified removal is processed.</Txt></>:online&&checked?<Button label={busy?'Submitting…':'Request permanent account deletion'} disabled={busy} onPress={()=>Alert.alert('Request permanent deletion?','You are requesting permanent removal of this My Oasis account and associated data. The team will verify and process the request.',[{text:'Cancel',style:'cancel'},{text:'Submit request',style:'destructive',onPress:()=>void submit()}])}/>:<Txt color={C.muted}>{online&&!message?'Checking your account…':'To submit without a verified in-app session, use the website or email option below.'}</Txt>}
  {!!message&&<Txt color={C.red}>{message}</Txt>}
  <Button label="Website and email request options" outline onPress={()=>openSite('/account-deletion/')}/><Button label="Privacy policy" outline onPress={()=>openSite('/privacy/#my-oasis-app')}/></Card>
 </Screen>
}
