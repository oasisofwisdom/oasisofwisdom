import React from 'react';
import {router} from 'expo-router';
import {useOasis} from '../lib/state';
import {prayerRows,prayerDate,prayerTitle} from '../lib/prophetic-prayer';
import {Card,Title,Label,Button} from './ui';
export function PropheticPrayerFeature(){const a=useOasis(),x=prayerRows(a.data.content,a.today)[0];return x?<Card><Label>Latest prayer · {prayerDate(x)}</Label><Title size={22}>{prayerTitle}</Title><Button label="Watch prayer" icon="play-outline" onPress={()=>router.push({pathname:'/prophetic-prayer',params:{slug:x.slug}})}/><Button label="Previous prayers" outline onPress={()=>router.push('/prophetic-prayer')}/></Card>:<Card><Title size={22}>{prayerTitle}</Title><Button label="Watch prayers" outline onPress={()=>router.push('/prophetic-prayer')}/></Card>}
