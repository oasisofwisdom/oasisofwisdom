(function(){
'use strict';
const button=document.querySelector('#portal-install');let installPrompt=null;
if(!button)return;
function standalone(){return window.matchMedia?.('(display-mode: standalone)')?.matches||navigator.standalone}
if(standalone())button.hidden=true;
if('serviceWorker' in navigator)navigator.serviceWorker.register('../sw.js',{scope:'../'}).catch(()=>{});
window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();installPrompt=e;button.hidden=false});
window.addEventListener('appinstalled',()=>{button.hidden=true;installPrompt=null});
button.onclick=async()=>{if(installPrompt){await installPrompt.prompt();await installPrompt.userChoice;installPrompt=null;if(standalone())button.hidden=true;return}
 const U=window.OasisOpsUI;U.modal('Install My Oasis','<p>Add the secure member portal to your phone’s home screen.</p><ol><li>Open this page in your device’s normal browser.</li><li>On Android, open the browser menu and choose Install app or Add to Home screen.</li><li>On iPhone, open Safari’s Share menu and choose Add to Home Screen.</li></ol><p>Sign in after installation. Private pages always require a connection.</p>')};
})();
