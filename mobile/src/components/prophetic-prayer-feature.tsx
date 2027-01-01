import React from 'react';
import {router} from 'expo-router';
import {useOasis} from '../lib/state';
import {prayerRows,prayerDate} from '../lib/prophetic-prayer';
import {Card,Title,Txt,Label,Button,C} from './ui';
export function PropheticPrayerFeature(){const a=useOasis(),x=prayerRows(a.data.content,a.today)[0];return x?<Card><Label>Today in Prophecy · {prayerDate(x)}</Label><Title size={22}>{x.title}</Title><Txt color={C.muted}>Comfort Lola Fawenu</Txt><Button label="Watch prayer" icon="play-outline" onPress={()=>router.push({pathname:'/prophetic-prayer',params:{slug:x.slug}})}/><Button label="Previous prayers" outline onPress={()=>router.push('/prophetic-prayer')}/></Card>:null}
