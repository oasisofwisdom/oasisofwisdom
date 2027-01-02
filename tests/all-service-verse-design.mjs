import assert from 'node:assert/strict';
import {readFileSync,statSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const sql=read('db/all-service-attendance.sql'),js=read('app/oasis.js'),sw=read('app/sw.js'),site=read('assets/site.js');
assert(sql.includes('select distinct pr.id')&&sql.includes('t.attendance_superseded_by is null')&&sql.includes('not pr.attendance_test'));
assert(sql.includes("'service_breakdown',service_breakdown")&&sql.includes("'church_services',attendance_total"));
for(const name of ['playfair','great-vibes','alex-brush','pinyon-script','cormorant','cinzel','lora']){
 assert(sw.includes('/app/verse-fonts/'+name+'.ttf'));
 assert(statSync(new URL('../app/verse-fonts/'+name+'.ttf',import.meta.url)).size>10000);
 assert(read('app/verse-fonts/'+name+'-OFL.txt').includes('SIL OPEN FONT LICENSE'));
}
assert(js.includes('new FontFace')&&js.includes('Gold frame')&&js.includes("'1920','Story'"));
assert(js.includes("'church_services',label")&&js.includes('r.service_breakdown'));
assert(site.includes('id="install" href="\'+root+\'download/"'));
console.log('Attendance, service breakdown, genuine font assets, design formats and install link passed.');
