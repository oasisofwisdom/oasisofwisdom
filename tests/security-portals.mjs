import assert from 'node:assert/strict';
import fs from 'node:fs';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
for(const file of ['admin/index.html','member/index.html']){
 const html=read(file), csp=html.match(/<meta http-equiv="Content-Security-Policy" content="([^"]+)">/);
 assert(csp && csp.index<html.indexOf('<script'));
 for(const part of ["script-src 'self'","object-src 'none'","base-uri 'none'","form-action 'none'","frame-src 'none'"]) assert(csp[1].split(';').map(s=>s.trim()).includes(part));
 assert(!csp[1].includes("'unsafe-inline'")&&!csp[1].includes("'unsafe-eval'"));
 assert(html.includes('<meta name="referrer" content="no-referrer">'));
 for(const m of html.matchAll(/<script\b([^>]*)>/g))assert(/src="(?:\.\.)?\/assets\/[a-z0-9.-]+\.js(?:\?[^"]*)?"/i.test(m[1]));
 assert(!/<[^>]+\son[a-z]+\s*=\s*["']/i.test(html));
}
const admin=read('assets/admin.js');
assert(!admin.includes('<button onclick="window.print()">'));
assert(admin.includes("getElementById('print-certificate').addEventListener('click',()=>w.print())"));
console.log('Private portal CSP, origin restrictions, referrer policy and certificate print handler verified.');
