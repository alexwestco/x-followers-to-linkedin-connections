(() => {
  const demoPeople = [];
  const $ = selector => document.querySelector(selector);
  const escape = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const live = document.body.dataset.signedIn === 'true';
  const queueKey='linkedin-bridge:research-batch-001:accepted',scheduleKey='linkedin-bridge:schedule:v1',accountKey='linkedin-bridge:account:v1';
  let editingInvite=null;
  let demoTimes={};try{demoTimes=JSON.parse(localStorage.getItem("linkedin-bridge:invite-times:v1"))||{};}catch(_){}
  let account=null,people=live?[]:demoPeople.map(p=>({...p,key:p.handle,discoveredOn:'2026-11-23',score:({High:95,Medium:75,Low:50})[p.confidence]}));
  let accepted=new Set(live?[]:[]);
  let settings={rate:'automatic',daily:5,start:'09:00',end:'17:00',weekdays:true,timezone:Intl.DateTimeFormat().resolvedOptions().timeZone};
  let month=new Date();month=new Date(month.getFullYear(),month.getMonth(),1);
  const scheduleForm=$('#schedule-form');
  const timezoneOptions=[...new Set(['UTC',settings.timezone,...Intl.supportedValuesOf('timeZone')])].sort();
  scheduleForm.elements.timezone.innerHTML=timezoneOptions.map(zone=>`<option value="${escape(zone)}">${escape(zone.replaceAll('_',' '))}</option>`).join('');
  if(!live){
    try{const stored=JSON.parse(localStorage.getItem(queueKey));if(Array.isArray(stored))accepted=new Set(stored.filter(h=>people.some(p=>p.key===h&&p.linkedin)));}catch(_){}
    try{const stored=JSON.parse(localStorage.getItem(scheduleKey));if(stored&&/^\d{2}:\d{2}$/.test(stored.start)&&/^\d{2}:\d{2}$/.test(stored.end)&&stored.end>stored.start)settings={...settings,...stored};}catch(_){}
    try{const stored=JSON.parse(localStorage.getItem(accountKey));if(stored&&/^[A-Za-z0-9_]{1,15}$/.test(stored.username))$('#account-form').elements.username.value=stored.username;}catch(_){}
  }
  async function request(path='',method='GET',data){
    const response=await fetch('/linkedin-bridge/api'+path,{method,credentials:'same-origin',redirect:'error',headers:{'Content-Type':'application/json','X-Bridge-Timezone':Intl.DateTimeFormat().resolvedOptions().timeZone,'X-CSRF-Token':$('meta[name="csrf-token"]')?.content||''},...(data?{body:JSON.stringify(data)}:{})});
    const body=await response.json();
    if(!response.ok)throw new Error(body.error || body.errors?.join('. ') || 'Could not save changes.');
    return body;
  }
  function applyForms(){
    if(![...scheduleForm.elements.timezone.options].some(option=>option.value===settings.timezone))scheduleForm.elements.timezone.add(new Option(settings.timezone.replaceAll('_',' '),settings.timezone));
    for(const k of ['rate','daily','start','end','timezone'])scheduleForm.elements[k].value=settings[k];
    scheduleForm.elements.weekdays.checked=settings.weekdays;
    updateRateField();
  }
  function updateRateField(){const custom=scheduleForm.elements.rate.value==='custom';$('#custom-rate-field').hidden=!custom;scheduleForm.elements.daily.disabled=!custom;scheduleForm.elements.daily.required=custom;}
  scheduleForm.elements.rate.addEventListener('change',updateRateField);
  async function refreshState(updateForms=false){
    const state=await request();account=state.account;
    people=state.invitations.map(p=>({key:String(p.id),id:p.id,handle:p.x_username,name:p.linkedin_name||p.linkedin_url.split('/').pop(),linkedin:p.linkedin_url,xImage:p.x_image_url,linkedinImage:p.linkedin_image_url,score:p.confidence,evidence:[],discoveredOn:p.discovered_on,status:p.status,startedAt:p.started_at,scheduledAt:p.scheduled_at,failure:p.failure_code}));
    people.push(...(state.discovered_followers||[]).map(p=>({key:'follower-'+p.id,handle:p.x_username,name:p.name||p.x_username,xImage:p.x_image_url,evidence:[],discoveredOn:p.discovered_on,status:p.status})));
    const discovery=state.discovery;
    if(discovery){
      const checked=discovery.checked_at?new Date(discovery.checked_at).toLocaleString('en',{dateStyle:'medium',timeStyle:'short'}):'';
      $('#discovery-status').textContent=!discovery.enabled?'Daily discovery is not configured.':(discovery.status==='running'||discovery.status==='partial')?`${discovery.baseline?'Saving initial follower baseline':'Checking the full X follower list'} · ${discovery.pages_checked||0} pages scanned…`:discovery.error_code==='confirming_end'?'Verifying the end of your follower list…':discovery.status==='failed'?'Discovery could not finish. Completed matches are saved; a later run will retry.':checked&&discovery.baseline?`Initial baseline saved: ${(discovery.snapshot_size||0).toLocaleString()} followers. New followers will be checked daily.`:checked?`Last checked ${checked} · ${discovery.followers_found||0} followers discovered · ${discovery.matches_found||0} new matches.${discovery.status==='partial'?' Latest batch checked; more followers remain.':''}`:'Daily discovery is waiting for its first run.';
    }
    accepted=new Set(people.filter(p=>['queued','leased','sending'].includes(p.status)).map(p=>p.key));
    settings={rate:account.invite_rate,daily:account.daily_limit,start:account.start_time,end:account.end_time,weekdays:account.weekdays_only,timezone:account.timezone};
    if(updateForms){applyForms();$('#account-form').elements.username.value=account.x_username||'';}
    $('.account small').textContent=account.x_username?'@'+account.x_username:'';
    render();renderSchedule();renderConnection();
  }
  function action(p){
    if(live&&p.status==='failed'&&!p.startedAt)return `<button class="pipeline-button add-to-queue" data-pipeline="${escape(p.key)}">Retry</button>`;
    if(live&&!['queued','removed','leased'].includes(p.status)){
      const label=({sending:'Sending…',sent:'Sent',skipped:p.failure==='invitation_pending'?'Already invited':'Already connected',failed:'Failed',uncertain:'Check LinkedIn'})[p.status]||p.status;
      return `<span class="invitation-status ${escape(p.status)}" title="${escape(p.failure||'')}">${escape(label)}</span>`;
    }
    const queued=accepted.has(p.key);
    return `<button class="pipeline-button ${queued?'queued':'add-to-queue'}" data-pipeline="${escape(p.key)}" aria-label="${queued?'Remove':'Add'} ${escape(p.name)} ${queued?'from':'to'} queue">${queued?'<span class="queue-status"><span aria-hidden="true">✔️</span> Added to queue</span><span class="queue-remove" aria-hidden="true">╳ Remove from queue</span>':'Add back to queue'}</button>`;
  }
  function avatar(value){
    if(typeof value!=='string'||!value.startsWith('https://'))return '';
    try{const url=new URL(value);if(url.username||url.password||url.port&&url.port!=='443')return '';}catch(_){return '';}
    return `<img class="profile-avatar" src="${escape(value)}" alt="" width="32" height="32" loading="lazy" referrerpolicy="no-referrer">`;
  }
  $('#followers').addEventListener('error',event=>{if(event.target.matches('.profile-avatar'))event.target.remove();},true);
  const row=p=>`<tr><td>${p.handle?`<a class="x-profile profile-with-image" href="https://x.com/${encodeURIComponent(p.handle)}" target="_blank" rel="noopener noreferrer">${avatar(p.xImage)}<span>@${escape(p.handle)}</span></a>`:'<span class="unresolved">—</span>'}</td><td>${p.linkedin?`<div class="linkedin-match"><a class="profile-with-image" href="${escape(p.linkedin)}" target="_blank" rel="noopener noreferrer">${avatar(p.linkedinImage)}<span>${escape(p.linkedinName||p.name)}</span></a></div>`:'<span class="unresolved">—</span>'}</td><td>${p.score!=null?`<span class="confidence ${p.score>=75?'confidence-green':'confidence-orange'}" title="${escape(p.evidence.join(' '))}">${p.score} / 100</span>`:'<span class="unresolved">—</span>'}</td><td>${p.linkedin?action(p):''}</td></tr>`;
  const table=members=>`<div class="table-scroll"><table class="audience-table"><thead><tr><th scope="col">X account</th><th scope="col">LinkedIn account</th><th scope="col">Confidence</th><th scope="col" aria-label="Queue"></th></tr></thead><tbody>${members.map(row).join('')}</tbody></table></div>`;
  function render(){
    const expanded=new Set([...document.querySelectorAll('[data-unmatched-day][open]')].map(el=>el.dataset.unmatchedDay));
    $('#import-research').hidden=!(live&&document.body.dataset.canImport==='true'&&!demoPeople.filter(p=>p.linkedin).every(p=>people.some(existing=>existing.linkedin?.replace(/\/$/,'')===p.linkedin)));
    const groups=new Map();for(const p of people){if(!groups.has(p.discoveredOn))groups.set(p.discoveredOn,[]);groups.get(p.discoveredOn).push(p);}
    $('#followers').innerHTML=[...groups].sort(([a],[b])=>b.localeCompare(a)).map(([day,members])=>{
      const date=new Date(day+'T12:00:00'),n=date.getDate(),suffix=n%100>=11&&n%100<=13?'th':({1:'st',2:'nd',3:'rd'}[n%10]||'th');
      const label=`${n}${suffix} of ${date.toLocaleDateString('en',{month:'long'})}`,matched=members.filter(p=>p.linkedin),unmatched=members.filter(p=>!p.linkedin);
      return `<section class="follower-day" aria-label="Discovered ${escape(label)}"><h2><time datetime="${escape(day)}">${escape(label)}</time></h2>${matched.length?table(matched):''}${unmatched.length?`<details class="unmatched-followers" data-unmatched-day="${escape(day)}" ${expanded.has(day)?'open':''}><summary>${unmatched.length} without a LinkedIn match</summary>${table(unmatched)}</details>`:''}</section>`;
    }).join('')||(live?'<p class="inline-status">No profiles yet.</p>':'');
  }
  function dailyLimit(size){return size?(settings.rate==='custom'?settings.daily:Math.ceil(size/5)):0;}
  function planInvites(){
    if(live)return people.filter(p=>['queued','leased','sending'].includes(p.status)&&p.scheduledAt).map(p=>({person:p,time:new Date(p.scheduledAt)})).sort((a,b)=>a.time-b.time);
    const queue=people.filter(p=>accepted.has(p.key)),plan=[];let index=0;const day=new Date();day.setHours(0,0,0,0);day.setDate(day.getDate()+1);
    const minutes=t=>Number(t.split(':')[0])*60+Number(t.split(':')[1]);
    while(index<queue.length){if(!settings.weekdays||![0,6].includes(day.getDay())){const count=Math.min(dailyLimit(queue.length-index),queue.length-index);for(let slot=0;slot<count;slot++){const time=new Date(day),minute=minutes(settings.start)+(count===1?0:Math.round(slot*(minutes(settings.end)-minutes(settings.start))/(count-1)));time.setHours(Math.floor(minute/60),minute%60,0,0);const person=queue[index++];plan.push({person,time:demoTimes[person.key]?new Date(demoTimes[person.key]):time});}}day.setDate(day.getDate()+1);}return plan;
  }
  const dateKey=d=>{const parts=new Intl.DateTimeFormat('en',{timeZone:settings.timezone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d);return ['year','month','day'].map(type=>parts.find(p=>p.type===type).value).join('-');};
  const timeLabel=d=>d.toLocaleTimeString('en',{timeZone:settings.timezone,hour:'2-digit',minute:'2-digit',hour12:false});
  function renderSchedule(){
    const plan=planInvites();$('#automatic-rate-option').textContent=`Automatic (${Math.ceil(accepted.size/5)}/day)`;
    $('#calendar-month').textContent=month.toLocaleDateString('en',{month:'long',year:'numeric'});
    const first=new Date(month);first.setDate(1-((first.getDay()+6)%7));
    $('#calendar-grid').innerHTML=Array.from({length:42},(_,i)=>{const d=new Date(first);d.setDate(d.getDate()+i);const key=`${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`;return `<div class="calendar-day ${d.getMonth()!==month.getMonth()?'outside':''} ${key===dateKey(new Date())?'today':''}"><time datetime="${key}">${d.getDate()}</time>${plan.filter(s=>dateKey(s.time)===key).map(s=>`<button class="calendar-event calendar-invite" data-person="${escape(s.person.key)}">${timeLabel(s.time)} ${escape(s.person.linkedinName||s.person.name)}</button>`).join('')}</div>`;}).join('');
    $('#upcoming-invites').innerHTML=plan.map(s=>`<div class="upcoming-row"><div><strong>${escape(s.person.linkedinName||s.person.name)}</strong>${s.person.handle?`<small>@${escape(s.person.handle)}</small>`:''}</div><span>${s.time.toLocaleDateString('en',{timeZone:settings.timezone,month:'short',day:'numeric'})} · ${timeLabel(s.time)}</span><button class="row-button" data-pipeline="${escape(s.person.key)}" ${s.person.status==='sending'?'disabled':''}>Remove</button></div>`).join('')||'<p class="inline-status">No invitations queued.</p>';
  }
  async function togglePipeline(key,button){
    try{if(button)button.disabled=true;if(live){const p=people.find(p=>p.key===key);await request(`/invitations/${p.id}`,'PATCH',{invitation:{status:accepted.has(key)?'removed':'queued'}});await refreshState();}else{if(accepted.has(key))accepted.delete(key);else accepted.add(key);localStorage.setItem(queueKey,JSON.stringify([...accepted]));render();renderSchedule();}$('#announcement').textContent='Queue updated.';}catch(e){$('#queue-status').textContent=e.message;if(button)button.disabled=false;}
  }
  for(const selector of ['#followers','#upcoming-invites'])$(selector).addEventListener('click',e=>{const b=e.target.closest('[data-pipeline]');if(b)togglePipeline(b.dataset.pipeline,b);});
  $('#calendar-grid').addEventListener('click',e=>{const b=e.target.closest('[data-person]');if(!b)return;const p=people.find(p=>p.key===b.dataset.person),slot=planInvites().find(s=>s.person.key===p.key);$('#invite-recipient').textContent=`To ${p.linkedinName||p.name}`;$('#invite-scheduled').textContent=slot?`${slot.time.toLocaleDateString('en',{timeZone:settings.timezone,day:'numeric',month:'long'})} at ${timeLabel(slot.time)} · ${settings.timezone}`:'';editingInvite=p;$('#invite-time-form').elements.scheduled.value=slot?BridgeTime.input(slot.time,settings.timezone):'';$('#invite-time-form').elements.scheduled.disabled=p.status==='sending';$('#invite-time-form').querySelector('button').disabled=p.status==='sending';$('#invite-timezone').textContent=settings.timezone;$('#invite-time-status').textContent='';$('#invite-dialog').showModal();});
  $('#invite-time-form').addEventListener('submit',async event=>{
    event.preventDefault();const button=event.currentTarget.querySelector('button');button.disabled=true;
    try{const scheduledAt=BridgeTime.instant(event.currentTarget.elements.scheduled.value,settings.timezone);
      if(live){await request(`/invitations/${editingInvite.id}`,'PATCH',{invitation:{scheduled_at:scheduledAt}});await refreshState();}
      else{demoTimes[editingInvite.key]=scheduledAt;localStorage.setItem('linkedin-bridge:invite-times:v1',JSON.stringify(demoTimes));renderSchedule();}
      $('#invite-dialog').close();
    }catch(error){$('#invite-time-status').textContent=error.message;}finally{button.disabled=false;}
  });
  $('#close-invite').addEventListener('click',()=>$('#invite-dialog').close());
  $('#invite-dialog').addEventListener('click',e=>{if(e.target!==e.currentTarget)return;const r=e.target.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)e.target.close();});
  $('#previous-month').addEventListener('click',()=>{month.setMonth(month.getMonth()-1);renderSchedule();});$('#next-month').addEventListener('click',()=>{month.setMonth(month.getMonth()+1);renderSchedule();});$('#calendar-today').addEventListener('click',()=>{month=new Date();month=new Date(month.getFullYear(),month.getMonth(),1);renderSchedule();});
  scheduleForm.addEventListener('submit',async e=>{
    e.preventDefault();const f=scheduleForm.elements;if(f.end.value<=f.start.value){$('#schedule-status').textContent='End time must be after start time.';return;}
    try{if(live){await request('/account','PATCH',{account:{invite_rate:f.rate.value,daily_limit:Number(f.daily.value),start_time:f.start.value,end_time:f.end.value,weekdays_only:f.weekdays.checked,timezone:f.timezone.value}});await refreshState(true);}else{if(!Intl.supportedValuesOf('timeZone').includes(f.timezone.value)&&f.timezone.value!=='UTC')throw new Error('Enter a valid timezone.');settings={rate:f.rate.value,daily:Number(f.daily.value),start:f.start.value,end:f.end.value,weekdays:f.weekdays.checked,timezone:f.timezone.value};localStorage.setItem(scheduleKey,JSON.stringify(settings));renderSchedule();}$('#schedule-status').textContent='Saved';}catch(e){$('#schedule-status').textContent=e.message;}
  });
  $('#account-form').addEventListener('submit',async e=>{e.preventDefault();const username=e.target.elements.username.value;try{if(live){await request('/account','PATCH',{account:{x_username:username}});await refreshState();}else{localStorage.setItem(accountKey,JSON.stringify({username}));$('.account small').textContent='@'+username;}$('#account-status').textContent='Saved';}catch(e){$('#account-status').textContent=e.message;}});
  $('#add-profile-form').addEventListener('submit',async e=>{e.preventDefault();try{await request('/invitations','POST',{invitation:{linkedin_url:e.target.elements.linkedin_url.value}});e.target.reset();await refreshState();$('#queue-status').textContent='';}catch(e){$('#queue-status').textContent=e.message;}});
  $('#import-research').addEventListener('click',async e=>{e.target.disabled=true;try{for(const p of demoPeople.filter(p=>p.linkedin)){if(people.some(existing=>existing.linkedin.replace(/\/$/,'')===p.linkedin))continue;await request('/invitations','POST',{invitation:{linkedin_url:p.linkedin,linkedin_name:p.linkedinName||p.name,x_username:p.handle,confidence:({High:95,Medium:75,Low:50})[p.confidence]}});}await refreshState();$('#queue-status').textContent='Research profiles imported.'+(account.sending_enabled?'':' Sending is paused.');}catch(error){$('#queue-status').textContent=error.message;}finally{e.target.disabled=false;}});
  function renderConnection(){
    $('#bridge-sign-in').hidden=live;$('#pair-extension').hidden=!live;$('#download-extension').hidden=false;
    if(!live){$('#connection-state').textContent='Not connected';return;}
    const paired=account&&account.connection_status!=='disconnected';
    const online=account?.runner_last_seen_at&&Date.now()-new Date(account.runner_last_seen_at).getTime()<180000;
    const updateRequired=paired&&account.runner_transport!=='session';
    $('#connection-state').textContent=updateRequired?'Update extension':account?.connection_status==='reconnect_required'?'Reconnect required':paired?(online?(account.linkedin_name||'Connected'):'Browser offline'):'Not connected';
    $('#pair-extension').textContent=paired&&!updateRequired?'Reconnect LinkedIn':'Connect LinkedIn';
    $('#extension-steps').hidden=paired&&!updateRequired;
    $('#disconnect-extension').hidden=!paired;$('#sending-toggle').hidden=!paired||updateRequired;
    $('#sending-toggle').textContent=account?.sending_enabled?'Pause sending':'Start sending';
    $('#sending-toggle').disabled=!account?.sending_enabled&&(!online||account.connection_status!=='connected'||account.runner_transport!=='session');
  }
  function extensionRequest(type,data={},timeout=3000){
    return new Promise((resolve,reject)=>{
      const id=crypto.randomUUID();
      const listener=event=>{
        if(event.source!==window||event.origin!==location.origin||event.data?.source!=='linkedin-bridge-extension'||event.data.id!==id)return;
        clearTimeout(timer);window.removeEventListener('message',listener);
        if(event.data.error)reject(new Error(event.data.error));else resolve(event.data);
      };
      const timer=setTimeout(()=>{window.removeEventListener('message',listener);reject(new Error(type==='ping'?'Install or reload the extension, then refresh this page.':'Connection timed out. Try connecting again.'));},timeout);
      window.addEventListener('message',listener);
      window.postMessage({source:'linkedin-bridge-dashboard',id,type,...data},location.origin);
    });
  }
  $('#download-extension').addEventListener('click',async event=>{
    if(!live)return;
    event.preventDefault();
    const url=event.currentTarget.href;
    try{await request('/extension-download','POST',{});}catch(_){}
    window.location.assign(url);
  });
  $('#pair-extension').addEventListener('click',async e=>{
    const button=e.currentTarget;button.disabled=true;button.textContent='Connecting…';$('#connection-status').textContent='';
    try{
      const extension=await extensionRequest('ping');
      if(extension.transport!=='session')throw new Error('Update LinkedIn Bridge to version 0.3.0 or later to connect without opening tabs.');
      const result=await request('/pairing','POST',{});
      await extensionRequest('pair',{pairCode:result.pair_code},90000);
      await refreshState();$('#connection-status').textContent='Connected. Sending is paused.';
    }catch(error){$('#connection-status').textContent=error.message;}
    finally{button.disabled=false;renderConnection();}
  });
  $('#disconnect-extension').addEventListener('click',async()=>{try{await request('/disconnect','POST',{});await refreshState();}catch(e){$('#connection-status').textContent=e.message;}});
  $('#sending-toggle').addEventListener('click',async e=>{e.target.disabled=true;try{await request('/sending','PATCH',{enabled:!account.sending_enabled});await refreshState();$('#connection-status').textContent=account.sending_enabled?'Sending enabled':'Sending paused';}catch(error){$('#connection-status').textContent=error.message;renderConnection();}});
  function changeView(){const view=['dashboard','schedule','account'].includes(location.hash.slice(1))?location.hash.slice(1):'dashboard';for(const v of ['dashboard','schedule','account'])$('#'+v+'-view').hidden=v!==view;document.querySelectorAll('[data-view]').forEach(a=>{a.classList.toggle('active',a.dataset.view===view);if(a.dataset.view===view)a.setAttribute('aria-current','page');else a.removeAttribute('aria-current');});if(view==='schedule')renderSchedule();}
  window.addEventListener('hashchange',changeView);applyForms();render();renderSchedule();renderConnection();changeView();$('#add-profile-form').hidden=!live;
  if(live){refreshState(true).catch(e=>{$('#queue-status').textContent=e.message;});setInterval(()=>refreshState().catch(()=>{}),15000);}
})();
