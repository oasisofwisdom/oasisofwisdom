import {useAppTheme} from '../components/appearance';
import React from 'react';
import {View,Text,Share,Linking} from 'react-native';
import {router} from 'expo-router';
import * as Clipboard from 'expo-clipboard';
import {useOasis} from '../lib/state';
import {C,Screen,Card,Title,Txt,Label,Button,Empty,Icon,run,s} from '../components/ui';
import {SITE} from '../lib/config';
import {https} from '../lib/api';
export default function Giving(){useAppTheme();const a=useOasis(),settings=a.data.content.find(x=>x.kind==='settings'&&x.slug==='church');
 const accounts=settings?.giving_verified===true&&settings.giving_account_name?[{bank:'Wema Bank',number:settings.giving_wema,name:settings.giving_account_name,purpose:'Tithes, offerings and general giving'},{bank:'UBA',number:settings.giving_uba,name:settings.giving_uba_account_name||settings.giving_account_name,purpose:'Welfare Department'}].filter(x=>/^\d{10}$/.test(String(x.number))):[];
 return <Screen><View style={{gap:8}}><Icon name="heart-outline" size={35} color={C.gold}/><Title size={38}>Give with a grateful heart.</Title><Txt color={C.muted}>Support the ministry through tithes, offerings, thanksgiving and outreach.</Txt></View>{accounts.length?accounts.map(x=><Card key={x.bank}><View style={s.rowBetween}><Label>{x.bank}</Label><Icon name="checkmark-circle-outline" color={C.accent}/></View><Text selectable style={{fontSize:33,fontWeight:'800',color:C.ink,letterSpacing:2}}>{x.number}</Text><Txt bold>{x.name}</Txt><Txt color={C.muted}>{x.purpose}</Txt><Button label="Copy account number" icon="copy-outline" outline onPress={()=>run(async()=>{if(!await Clipboard.setStringAsync(String(x.number)))throw Error("Could not copy the account number.")},"Account number copied.")}/></Card>):<Empty>{a.loading?'Loading verified giving details…':'Verified giving details are unavailable. Contact the church office.'}</Empty>}{accounts.length>0&&<Txt size={13} color={C.muted}>Giving is voluntary. Confirm the beneficiary name in your banking app before transferring. My Oasis does not collect bank card information or PINs.</Txt>}{accounts.length>0&&https(settings?.giving_url)&&<Button label="Secure giving link" onPress={()=>run(()=>Linking.openURL(settings.giving_url))}/>}<Button label="Share giving page" icon="share-social-outline" outline onPress={()=>run(()=>Share.share({message:'Giving • Oasis of Wisdom Bible Church\n'+SITE+'/giving/'}))}/><Button label="Contact church office" outline onPress={()=>router.push('/church-info')}/></Screen>
}
