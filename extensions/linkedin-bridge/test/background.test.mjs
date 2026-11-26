import {test} from 'node:test';
import assert from 'node:assert/strict';
let sequence=0;
async function setup({paused=false,completionFailure=false,identityMismatch=false,activeJob=null,startConflict=false,postFailure=false}={}){
  const state={connection:{origin:'http://localhost:3000',token:'test-only-token',profileUrl:'https://www.linkedin.com/in/test-sender'},...(activeJob?{activeJob}:{})};
  const calls=[],requests=[];let failed=false,messageHandler;
  globalThis.chrome={cookies:{get:async()=>({value:'ajax:test-csrf'})},storage:{local:{setAccessLevel:async()=>{},get:async keys=>{if(typeof keys==='string')keys=[keys];return structuredClone(Object.fromEntries(keys.filter(k=>k in state).map(k=>[k,state[k]])));},set:async data=>Object.assign(state,structuredClone(data)),remove:async keys=>{for(const k of typeof keys==='string'?[keys]:keys)delete state[k];}}},alarms:{get:async()=>({}),create:async()=>{},onAlarm:{addListener:()=>{}}},runtime:{getManifest:()=>({version:'0.3.0'}),id:'a'.repeat(32),getURL:path=>'chrome-extension://'+'a'.repeat(32)+'/'+path,onInstalled:{addListener:()=>{}},onStartup:{addListener:()=>{}},onMessage:{addListener:handler=>{messageHandler=handler;}}}};
  Object.defineProperty(chrome,'tabs',{get:()=>assert.fail('Must never access tabs')});
  Object.defineProperty(chrome,'scripting',{get:()=>assert.fail('Must never execute page scripts')});
  const ok=(body,status=200)=>({ok:status<400,status,json:async()=>body});
  globalThis.fetch=async(url,options)=>{
    requests.push({url,options});
    if(url.startsWith('https://www.linkedin.com/')){
      if(url.endsWith('/me')){calls.push('identity');return ok({data:{miniProfile:{publicIdentifier:identityMismatch?'other':'test-sender',firstName:'Test',lastName:'Sender'}}});}
      if(url.includes('/identity/dash/profiles?')){calls.push('prepare');return ok({included:[{publicIdentifier:'recipient',entityUrn:'urn:li:fsd_profile:recipient'}]});}
      calls.push('send');if(postFailure)throw new Error('network');return ok({data:{value:{}}});
    }
    const path=url.split('/runner/')[1];calls.push(path);
    if(path==='heartbeat')return ok({sending_enabled:!paused});
    if(path==='work')return ok({invitation:{id:1,linkedin_url:'https://www.linkedin.com/in/recipient',profile_url:'https://www.linkedin.com/in/test-sender',claim_token:'test-claim'}});
    if(path.endsWith('/start')&&startConflict)return ok({},409);
    if(path.endsWith('/complete')&&completionFailure&&!failed){failed=true;return ok({},503);}
    return ok(path==='pair'?{token:'paired-token',profile_url:'https://www.linkedin.com/in/test-sender'}:{});
  };
  const module=await import('../background.mjs?test='+sequence++);return {...module,state,calls,requests,messageHandler};
}
test('paused accounts do not contact LinkedIn or open tabs',async()=>{const env=await setup({paused:true});await env.tick();assert.deepEqual(env.calls,['heartbeat']);});
test('one authenticated background request follows server authorization without tabs',async()=>{const env=await setup();await env.tick();assert.equal(env.calls.filter(c=>c==='send').length,1);assert.ok(env.calls.indexOf('invitations/1/start')<env.calls.indexOf('send'));assert.equal(env.state.activeJob,undefined);});
test('LinkedIn session material never reaches the dashboard server',async()=>{const env=await setup();await env.tick();for(const r of env.requests.filter(r=>r.url.startsWith('http://localhost:3000'))){assert.equal(r.options.credentials,'omit');assert.equal(JSON.stringify(r.options).includes('ajax:test-csrf'),false);}});
test('lost completion responses retry only the result',async()=>{const env=await setup({completionFailure:true});await env.tick();assert.equal(env.state.activeJob.result.status,'sent');await env.tick();assert.equal(env.calls.filter(c=>c==='send').length,1);assert.equal(env.calls.filter(c=>c.endsWith('/complete')).length,2);});
test('worker restart during sending reports uncertain without another request',async()=>{const env=await setup({activeJob:{id:1,claim_token:'test-claim',stage:'sending'}});await env.tick();assert.equal(env.calls.includes('send'),false);assert.equal(env.calls.includes('work'),false);assert.equal(env.state.activeJob,undefined);});
test('switched accounts stop before preparing or sending',async()=>{const env=await setup({identityMismatch:true});await env.tick();assert.equal(env.calls.includes('send'),false);assert.equal(env.calls.includes('prepare'),false);assert.equal(env.state.needsReconnect,true);});
test('cancelled server start never makes the LinkedIn write',async()=>{const env=await setup({startConflict:true});await env.tick();assert.equal(env.calls.includes('send'),false);assert.equal(env.state.activeJob,undefined);});
test('an ambiguous LinkedIn write is reported uncertain and not retried',async()=>{const env=await setup({postFailure:true});await env.tick();const result=env.requests.find(r=>r.url.endsWith('/complete'));assert.equal(JSON.parse(result.options.body).status,'uncertain');assert.equal(env.calls.filter(c=>c==='send').length,1);});
test('dashboard pairing is restricted to the exact trusted origin, path and top frame',async()=>{
  const env=await setup();
  for(const sender of [{url:'https://evil.example/linkedin-bridge/dashboard',frameId:0},{url:'http://localhost:3000/other',frameId:0},{url:'http://localhost:3000/linkedin-bridge/dashboard',frameId:1},{url:'http://localhost:9999/linkedin-bridge/dashboard',frameId:0}])env.messageHandler({type:'pair',origin:'http://localhost:3000',pairCode:'x'.repeat(43)},{id:chrome.runtime.id,...sender},()=>assert.fail('Untrusted sender accepted'));
  assert.deepEqual(env.calls,[]);
  await new Promise(resolve=>env.messageHandler({type:'pair',origin:'http://localhost:3000',pairCode:'x'.repeat(43)},{id:chrome.runtime.id,url:'http://localhost:3000/linkedin-bridge/dashboard',frameId:0},result=>{assert.equal(result.ok,true);resolve();}));
  assert.ok(env.calls.includes('pair'));
});

test('capability handshake reports the worker transport without touching LinkedIn',async()=>{
  const env=await setup();let reply;
  env.messageHandler({type:'capabilities',origin:'http://localhost:3000'},{id:chrome.runtime.id,url:'http://localhost:3000/linkedin-bridge/dashboard',frameId:0},value=>{reply=value;});
  assert.equal(reply.transport,'session');assert.equal(reply.version,'0.3.0');assert.deepEqual(env.calls,[]);
});
