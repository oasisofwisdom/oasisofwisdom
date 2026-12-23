// RFC 8291 single-record aes128gcm Web Push encryption (RFC 8188).
const enc=new TextEncoder();
export const decode=s=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')+'='.repeat((4-s.length%4)%4)),c=>c.charCodeAt(0));
export function concat(...parts){const out=new Uint8Array(parts.reduce((n,p)=>n+p.byteLength,0));let i=0;for(const p of parts){out.set(p,i);i+=p.byteLength}return out}
async function hkdf(key,salt,info,length){const k=await crypto.subtle.importKey('raw',key,'HKDF',false,['deriveBits']);return new Uint8Array(await crypto.subtle.deriveBits({name:'HKDF',hash:'SHA-256',salt,info},k,length*8))}
export async function encryptPush(p256dh,auth,payload){
 const receiver=decode(p256dh),secret=decode(auth);
 if(receiver.length!==65||receiver[0]!==4||secret.length!==16)throw Error('Invalid device encryption key');
 const peer=await crypto.subtle.importKey('raw',receiver,{name:'ECDH',namedCurve:'P-256'},false,[]);
 const pair=await crypto.subtle.generateKey({name:'ECDH',namedCurve:'P-256'},true,['deriveBits']);
 const sender=new Uint8Array(await crypto.subtle.exportKey('raw',pair.publicKey));
 const shared=new Uint8Array(await crypto.subtle.deriveBits({name:'ECDH',public:peer},pair.privateKey,256));
 const ikm=await hkdf(shared,secret,concat(enc.encode('WebPush: info\0'),receiver,sender),32);
 const salt=crypto.getRandomValues(new Uint8Array(16));
 const key=await hkdf(ikm,salt,enc.encode('Content-Encoding: aes128gcm\0'),16);
 const nonce=await hkdf(ikm,salt,enc.encode('Content-Encoding: nonce\0'),12);
 const data=enc.encode(JSON.stringify(payload));if(data.length>3000)throw Error('Notification too long');
 const aes=await crypto.subtle.importKey('raw',key,'AES-GCM',false,['encrypt']);
 const ciphertext=new Uint8Array(await crypto.subtle.encrypt({name:'AES-GCM',iv:nonce},aes,concat(data,new Uint8Array([2]))));
 const header=new Uint8Array(5);new DataView(header.buffer).setUint32(0,4096);header[4]=sender.length;
 return concat(salt,header,sender,ciphertext);
}
