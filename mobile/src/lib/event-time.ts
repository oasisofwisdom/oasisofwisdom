export function time12(value:unknown):string{
 return String(value||'').replace(/\b([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?!\d|\s*(?:am|pm))/gi,(_,h,m)=>`${Number(h)%12||12}:${m} ${Number(h)<12?'AM':'PM'}`);
}
export function dateTime12(value:string){const d=new Date(value);return Number.isFinite(d.valueOf())?d.toLocaleString('en-NG',{dateStyle:'medium',timeStyle:'short',hour12:true,timeZone:'Africa/Lagos'}):time12(value)}

export function isUpcomingProgramme(event:Record<string,any>,today:string,ended:readonly string[]=[]){
 return event.kind==='event'&&typeof (event.end||event.start)==='string'&&(event.end||event.start)>=today&&!ended.includes(event.slug);
}
export function upcomingProgrammes(events:Record<string,any>[],today:string,ended:readonly string[]=[],includeRecurring=false){
 return events.filter(x=>isUpcomingProgramme(x,today,ended)&&(includeRecurring||!x.recurring)).sort((x,y)=>String(x.start).localeCompare(String(y.start))||String(x.time||'').localeCompare(String(y.time||'')));
}
