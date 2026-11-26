import {LinkedinSession} from './linkedin-session.mjs';
const ALARM = 'bridge-poll';
let busy = false;
const allowedOrigins = new Set(['http://127.0.0.1:5006','http://127.0.0.1:3000','http://localhost:5006','http://localhost:3000']);
const uiError = code => ({login_required:'Sign into LinkedIn, then reconnect.',checkpoint:'Complete LinkedIn verification, then reconnect.',identity_unavailable:'Could not identify your LinkedIn session. Sign in and reconnect.',account_mismatch:'LinkedIn account changed. Reconnect the correct account.',api_changed:'LinkedIn did not accept the background request. Sending is paused.',session_permission_required:'Allow LinkedIn session access for this extension, then reconnect.',rate_limited:'LinkedIn has limited invitations. Sending is paused.',delivery_unknown:'Invitation result is uncertain. Check LinkedIn before continuing.'}[code] || 'Check the dashboard for this invitation.');
async function installAlarm() { if(!await chrome.alarms.get(ALARM)) await chrome.alarms.create(ALARM,{periodInMinutes:1}); }
chrome.runtime.onInstalled.addListener(installAlarm);
chrome.runtime.onStartup.addListener(installAlarm);

async function request(connection, path, data) {
  const response=await fetch(`${connection.origin}/linkedin-bridge/runner/${path}`,{method:'POST',credentials:'omit',redirect:'error',headers:{'Content-Type':'application/json',...(connection.token?{'Authorization':`Bearer ${connection.token}`}:{})},body:JSON.stringify(data),signal:AbortSignal.timeout(20000)});
  if(!response.ok) {const error=new Error(response.status===401?'Reconnect the extension.':'Server request failed.');error.status=response.status;throw error;}
  return response.json();
}
async function pair({origin,pairCode}) {
  if(!allowedOrigins.has(origin))throw new Error('Use the LinkedIn Bridge website address.');
  if(!/^[A-Za-z0-9_-]{40,100}$/.test(pairCode))throw new Error('Paste a new pairing code from Account.');
  const identity=await new LinkedinSession().identity();
  const result=await request({origin},'pair',{pair_code:pairCode,profile_url:identity.profile_url,name:identity.name,transport:'session'});
  await chrome.storage.local.set({connection:{origin,token:result.token,profileUrl:result.profile_url},needsReconnect:false,status:'Connected. Sending is paused until you enable it in Account.'});
  await installAlarm();
}
async function finish(connection,job,result) {
  if(result.diagnostic)await chrome.storage.local.set({lastDiagnostic:result.diagnostic});
  await chrome.storage.local.set({activeJob:{...job,result}});
  if(['login_required','checkpoint','identity_unavailable','account_mismatch','session_permission_required'].includes(result.failure_code)) await chrome.storage.local.set({needsReconnect:true});
  await request(connection,`invitations/${job.id}/complete`,{claim_token:job.claim_token,...result});
  await chrome.storage.local.remove('activeJob');
  await chrome.storage.local.set({status:result.status==='sent'?'Invitation sent.':uiError(result.failure_code)+(result.diagnostic?' ('+result.diagnostic+')':'')});
}
export async function tick() {
  if(busy)return;
  busy=true;
  try {
    const {connection,activeJob,needsReconnect}=await chrome.storage.local.get(['connection','activeJob','needsReconnect']);
    if(!connection)return;
    if(activeJob){await finish(connection,activeJob,activeJob.result || {status:activeJob.stage==='sending'?'uncertain':'failed',failure_code:activeJob.stage==='sending'?'delivery_unknown':'connection_lost'});return;}
    const heartbeat=await request(connection,'heartbeat',{profile_url:connection.profileUrl,state:needsReconnect?'reconnect_required':'connected',transport:'session'});
    if(!heartbeat.sending_enabled){await chrome.storage.local.set({status:'Connected. Sending is paused.'});return;}
    const {invitation}=await request(connection,'work',{});
    if(!invitation){await chrome.storage.local.set({status:'Connected. Waiting for the next scheduled invitation.'});return;}
    let job={...invitation,stage:'leased'};
    await chrome.storage.local.set({activeJob:job});
    try {
      const client=new LinkedinSession();
      const identity=await client.identity();
      if(identity.profile_url!==invitation.profile_url)throw Object.assign(new Error('Account changed.'),{code:'account_mismatch'});
      if(identity.profile_url===invitation.linkedin_url)throw Object.assign(new Error('Cannot invite yourself.'),{code:'recipient_unavailable'});
      const ready=await client.prepare(invitation.linkedin_url);
      if(ready.status!=='ready'){await finish(connection,job,ready);return;}
      // Persist before asking for permission to send: a crash or lost response never repeats a click.
      job={...job,stage:'sending'};await chrome.storage.local.set({activeJob:job});
      await request(connection,`invitations/${job.id}/start`,{claim_token:job.claim_token});
      const result=await client.send(ready);
      await finish(connection,job,result);
    } catch(error) {
      const saved = await chrome.storage.local.get('activeJob');
      if(saved.activeJob?.result) throw error;
      if(error.status===409){await chrome.storage.local.remove('activeJob');await chrome.storage.local.set({status:'Invitation was cancelled or rescheduled.'});return;}
      const result={status:job.stage==='sending'?'uncertain':'failed',failure_code:error.code || (job.stage==='sending'?'delivery_unknown':'connection_lost')};
      await finish(connection,job,result);
    }
  } catch(error) {
    if(error.status===401){await chrome.storage.local.remove('connection');}
    await chrome.storage.local.set({status:error.message || 'Could not reach LinkedIn Bridge.'});
  } finally {busy=false;}
}
chrome.alarms.onAlarm.addListener(alarm=>{if(alarm.name===ALARM)tick();});
chrome.runtime.onMessage.addListener((message,sender,reply)=>{
  if(sender.id!==chrome.runtime.id)return;
  const internal=sender.url?.startsWith(chrome.runtime.getURL(''));
  let dashboard=false;
  try{const url=new URL(sender.url);dashboard=allowedOrigins.has(url.origin)&&url.pathname==='/linkedin-bridge/dashboard'&&sender.frameId===0&&message.origin===url.origin;}catch(_){}
  if(!internal&&!(dashboard&&['pair','capabilities'].includes(message.type)))return;
  if(message.type==='capabilities'){reply({ok:true,transport:'session',version:chrome.runtime.getManifest().version});return;}
  if(message.type==='pair'){
    if(busy){reply({error:'An invitation is in progress. Try again after it finishes.'});return;}
    busy=true;pair(message).then(()=>reply({ok:true})).catch(e=>reply({error:e.code?uiError(e.code):e.message})).finally(()=>{busy=false;});return true;
  }
  if(message.type==='check'){tick().then(()=>reply({ok:true}));return true;}
});

// Register event handlers synchronously so MV3 can wake the worker for an alarm.
void chrome.storage.local.setAccessLevel({accessLevel:'TRUSTED_CONTEXTS'});
void installAlarm();
