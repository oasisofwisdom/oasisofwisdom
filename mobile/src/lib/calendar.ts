import {createEventInCalendarAsync} from 'expo-calendar/legacy';
import {Item} from './api';
export async function addChurchEvent(event:Item,programme?:Item){
 let start:Date,end:Date,allDay=false;
 if(programme?.starts_at&&Number.isFinite(Date.parse(programme.starts_at))){start=new Date(programme.starts_at);end=programme.ends_at&&Date.parse(programme.ends_at)>start.getTime()?new Date(programme.ends_at):new Date(start.getTime()+3600000)}
 else{
  if(!/^\d{4}-\d{2}-\d{2}$/.test(String(event.start)))throw Error('Programme date is not yet confirmed.');
  const raw=String(event.start_times?.[event.start]||event.time||'').trim(),m=raw.match(/^(\d{1,2})(?::([0-5]\d))?\s*(AM|PM)?$/i);
  if(m&&(m[3]?Number(m[1])>=1&&Number(m[1])<=12:Number(m[1])<=23&&!!m[2])){const h=m[3]?Number(m[1])%12+(m[3].toUpperCase()==='PM'?12:0):Number(m[1]);start=new Date(event.start+'T'+String(h).padStart(2,'0')+':'+(m[2]||'00')+':00+01:00');end=new Date(start.getTime()+3600000)}
  else{allDay=true;start=new Date(event.start+'T00:00:00+01:00');end=new Date((event.end||event.start)+'T00:00:00+01:00');end=new Date(end.getTime()+86400000)}
 }
 if(!Number.isFinite(start.getTime())||!Number.isFinite(end.getTime())||end<=start)throw Error('Invalid programme date.');
 return createEventInCalendarAsync({title:String(event.title),startDate:start,endDate:end,allDay,location:'Oasis of Wisdom Bible Church, Ilorin',notes:'Review the programme details in My Oasis. Calendar duration may be adjusted.'});
}
