import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {stripTypeScriptTypes} from 'node:module';

const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const source=stripTypeScriptTypes(read('supabase/functions/oasis-sms/index.ts'));
const job={id:'fictional-job',sender_id:'OasisYouth',recipients:['2347012345678'],count:1,estimate:6.49,unicode:false,body:'Fictional test'};
async function simulate({sender=job.sender_id,balance=100,providerStatus=200,response={status:'success',code:'BSNG-0000',data:{message_id:'mock-id',cost:6.49,currency:'NGN',page_count:1,recipients_count:1}}}={}){
 const calls=[],final=[];
 const ctx=vm.createContext({Deno:{env:{get:k=>({SUPABASE_URL:'https://database.example.invalid',SUPABASE_SERVICE_ROLE_KEY:'fictional-service',BULKSMSNIGERIA_API_TOKEN:'fictional-provider'}[k])},serve:()=>{}},Response,AbortSignal,URLSearchParams,
 fetch:async(url,options)=>{
  const path=new URL(url).pathname;
  calls.push({path,method:options.method,body:options.body?JSON.parse(options.body):undefined});
  const json=(data,status=200)=>new Response(JSON.stringify(data),{status,headers:{'content-type':'application/json'}});
  if(path==='/rest/v1/rpc/oasis_sms_worker'){const body=JSON.parse(options.body);if(body.action==='claim')return json({...job,sender_id:sender});if(body.action==='finish'){final.push(body.payload);return json({ok:true})}}
  if(path==='/api/v2/balance')return json({status:'success',data:{balance}});
  if(path==='/api/v2/sms')return json(response,providerStatus);
  throw Error('Unexpected request: '+path);
 }});
 vm.runInContext(source,ctx);const result=await vm.runInContext('work("fictional-worker")',ctx);
 return {result,calls,final};
}
let test=await simulate();
assert.equal(test.result.state,'accepted');
assert.equal(test.calls.filter(c=>c.path==='/api/v2/sms').length,1);
assert.equal(test.calls.find(c=>c.path==='/api/v2/sms').body.from,'OasisYouth');
assert.equal(test.calls.find(c=>c.path==='/api/v2/sms').body.gateway,'direct-refund');
assert.equal(test.calls.some(c=>c.path==='/api/v2/sender-ids'),false);
assert.equal(test.final[0].state,'accepted');

for(const sender of ['TwelveLetter','Oasis Youth','Oasis!','123Oasis']){
 test=await simulate({sender});assert.equal(test.result.state,'rejected');assert.equal(test.final[0].code,'invalid_sender_id');assert.ok(!test.calls.some(c=>c.path==='/api/v2/sms'));
}
test=await simulate({balance:1});assert.equal(test.final[0].code,'insufficient_balance');assert.ok(!test.calls.some(c=>c.path==='/api/v2/sms'));
test=await simulate({providerStatus:422,response:{status:'error',code:'BSNG-2000'}});assert.equal(test.result.state,'uncertain');assert.equal(test.calls.filter(c=>c.path==='/api/v2/sms').length,1);
const ui=read('assets/sms-centre.js');assert.match(ui,/prior provider registration is not required/);assert.match(ui,/maxlength="11"/);assert.match(ui,/I authorize the use of this sender name/);assert.doesNotMatch(ui,/I have verified that the provider approved/);
console.log('Dynamic sender tests passed: local authorization, standard route, no provider registration gate, invalid names, balance and zero retry.');
