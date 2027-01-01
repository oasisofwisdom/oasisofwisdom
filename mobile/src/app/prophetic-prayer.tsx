import React,{useEffect,useState} from 'react';
import {Platform,View,Linking,Share} from 'react-native';
import {WebView} from 'react-native-webview';
import {router,useLocalSearchParams} from 'expo-router';
import {useOasis} from '../lib/state';
import {prayerRows,prayerDate,prayerLink,prayerCall} from '../lib/prophetic-prayer';
import {Screen,Card,Title,Txt,Label,Button,Empty,C,run} from '../components/ui';
import {useAppTheme} from '../components/appearance';
export default function PropheticPrayer(){useAppTheme();const a=useOasis(),p=useLocalSearchParams<{slug?:string}>(),rows=prayerRows(a.data.content,a.today),x=rows.find(r=>r.slug===p.slug)||rows[0];const [archive,setArchive]=useState(false),[savedOpen,setSavedOpen]=useState(false),[failedSlug,setFailedSlug]=useState(''),[pref,setPref]=useState<{enabled:boolean;saved:string[]}|null>(null);
 useEffect(()=>{let live=true;void Promise.resolve().then(async()=>{if(!live)return;setPref(null);if(a.account&&!a.offlineAccount){const r=await prayerCall('preferences');if(live)setPref(r)}}).catch(()=>{});return()=>{live=false}},[a.account,a.offlineAccount]);
 const failed=failedSlug===x?.slug;
 if(!x)return <Screen title="Today in Prophecy"><Empty>{a.loading?'Loading prayers…':'No prophetic prayer has been published.'}</Empty></Screen>;
 const embed='https://www.facebook.com/plugins/video.php?href='+encodeURIComponent(x.facebook_url)+'&show_text=false&width=400';
 const previous=rows.filter(r=>r.slug!==x.slug),saved=rows.filter(r=>pref?.saved.includes(r.slug));
 return <Screen title="Today in Prophecy" subtitle="Prayer Altar with Mummy G.O." wide><Card><Label>{prayerDate(x)}</Label><Title size={24}>{x.title}</Title><Txt color={C.muted}>Comfort Lola Fawenu</Txt>{!!x.description&&<Txt>{x.description}</Txt>}
 {Platform.OS!=='web'&&!failed&&<View style={{width:'100%',maxWidth:400,alignSelf:'center',aspectRatio:9/16,borderRadius:13,overflow:'hidden',backgroundColor:C.light}}><WebView key={x.slug} source={{uri:embed}} style={{flex:1}} allowsFullscreenVideo onError={()=>setFailedSlug(x.slug)} onHttpError={()=>setFailedSlug(x.slug)} onShouldStartLoadWithRequest={r=>r.url==='about:blank'||/^https:\/\/([a-z0-9-]+\.)?facebook\.com\//i.test(r.url)}/></View>}
 {failed&&<Txt color={C.muted}>Facebook could not embed this video. Open it directly instead.</Txt>}
 <Button label="Open on Facebook" outline onPress={()=>run(()=>Linking.openURL(x.facebook_url))}/><Button label="Share prayer link" outline icon="share-social-outline" onPress={()=>run(()=>Share.share({message:x.title+'\n'+prayerLink(x)}))}/>{pref&&<Button label={pref.saved.includes(x.slug)?'Remove from saved prayers':'Save prayer'} outline onPress={()=>run(async()=>{setPref(await prayerCall('save_toggle',{slug:x.slug}))})}/>}</Card>
 {pref&&<Card><Title size={19}>Prayer notifications</Title><Button label={pref.enabled?'Turn prayer alerts off':'Turn prayer alerts on'} outline onPress={()=>run(async()=>{setPref(await prayerCall('notify',{enabled:!pref.enabled}))})}/>{!!saved.length&&<><Button label={(savedOpen?'Hide':'Show')+' saved prayers ('+saved.length+')'} outline onPress={()=>setSavedOpen(!savedOpen)}/>{savedOpen&&saved.map(r=><Button key={r.slug} label={r.title+' · '+prayerDate(r)} outline onPress={()=>router.setParams({slug:r.slug})}/>)}</>}</Card>}
 {!!previous.length&&<Card><Button label={(archive?'Hide':'Show')+' previous prayers ('+previous.length+')'} outline onPress={()=>setArchive(!archive)} />{archive&&previous.map(r=><Card key={r.slug}><Title size={18}>{r.title}</Title><Txt color={C.muted}>{prayerDate(r)}</Txt><Button label="Watch prayer" outline onPress={()=>router.setParams({slug:r.slug})}/></Card>)}</Card>}</Screen>;
}
