// AES-256-GCM authenticated encryption; passphrases never leave the browser.
(function(g){
'use strict';
const iterations=600000,encoder=new TextEncoder(),decoder=new TextDecoder();
const b64=bytes=>{let result='';for(let i=0;i<bytes.length;i+=8192)result+=String.fromCharCode(...bytes.subarray(i,i+8192));return btoa(result)};
const unb64=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
const aad=encoder.encode('Oasis Digital backup v1');
async function derive(pass,salt){
 if(typeof pass!=='string'||pass.length<14)throw Error('Use a passphrase of at least 14 characters.');
 const material=await crypto.subtle.importKey('raw',encoder.encode(pass),'PBKDF2',false,['deriveKey']);
 return crypto.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',salt,iterations},material,{name:'AES-GCM',length:256},false,['encrypt','decrypt']);
}
async function encrypt(data,pass){
 const salt=crypto.getRandomValues(new Uint8Array(16)),iv=crypto.getRandomValues(new Uint8Array(12));
 const key=await derive(pass,salt),cipher=new Uint8Array(await crypto.subtle.encrypt({name:'AES-GCM',iv,additionalData:aad},key,encoder.encode(JSON.stringify(data))));
 return JSON.stringify({format:'oasis-encrypted-backup-v1',algorithm:'AES-256-GCM',kdf:'PBKDF2-SHA256',iterations,salt:b64(salt),iv:b64(iv),data:b64(cipher)});
}
async function decrypt(text,pass){
 const box=JSON.parse(text);
 if(box.format!=='oasis-encrypted-backup-v1'||box.algorithm!=='AES-256-GCM'||box.kdf!=='PBKDF2-SHA256'||box.iterations!==iterations||typeof box.data!=='string')throw Error('Not an Oasis encrypted backup.');
 const salt=unb64(box.salt),iv=unb64(box.iv);if(salt.length!==16||iv.length!==12)throw Error('Invalid backup parameters.');
 const key=await derive(pass,salt);
 try{return JSON.parse(decoder.decode(await crypto.subtle.decrypt({name:'AES-GCM',iv,additionalData:aad},key,unb64(box.data))))}catch{throw Error('Unable to verify the backup. Check the passphrase or use an undamaged file.')}
}
g.OasisBackup={encrypt,decrypt};
})(window);
