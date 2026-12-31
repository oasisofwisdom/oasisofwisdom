export function time12(value:unknown):string{
 return String(value||'').replace(/\b([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?!\d|\s*(?:am|pm))/gi,(_,h,m)=>`${Number(h)%12||12}:${m} ${Number(h)<12?'AM':'PM'}`);
}
export function dateTime12(value:string){const d=new Date(value);return Number.isFinite(d.valueOf())?d.toLocaleString('en-NG',{dateStyle:'medium',timeStyle:'short',hour12:true,timeZone:'Africa/Lagos'}):time12(value)}
