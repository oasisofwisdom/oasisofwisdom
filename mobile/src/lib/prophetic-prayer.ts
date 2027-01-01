import {Item, rpc} from './api';
export const prayerCall=(action:string,payload:Record<string,unknown>={})=>rpc('oasis_prophetic_prayer',{action,payload});
export const prayerRows=(rows:Item[],today:string)=>rows.filter(x=>x.kind==='daily-prayer'&&/^https:\/\/www\.facebook\.com\/reel\/\d{5,30}$/.test(x.facebook_url||'')&&/^\d{4}-\d{2}-\d{2}$/.test(x.date||'')&&x.date<=today).sort((a,b)=>String(b.date).localeCompare(String(a.date))||String(b.added_at||'').localeCompare(String(a.added_at||'')));
export const prayerDate=(x:Item)=>(x.date_source==='added'?'Added ':'')+new Date(x.date+'T12:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'});
export const prayerLink=(x:Item)=>'https://www.oowbc.com.ng/share/prayer-altar/?prayer='+encodeURIComponent(x.slug);

export const prayerTitle = 'Today in Prophecy Prayer Altar with Rev. Mrs COS Fawenu';
export const prayerRatio=(x:Item)=>{const r=Number(x.video_width)/Number(x.video_height);return r>=0.4&&r<=2.6?r:16/9};
export const prayerPlayer=(x:Item)=>'https://www.oowbc.com.ng/prayer-player/?id='+encodeURIComponent(String(x.facebook_url).split('/').pop()||'')+'&w='+encodeURIComponent(x.video_width||'')+'&h='+encodeURIComponent(x.video_height||'')+'&v=stable1';
