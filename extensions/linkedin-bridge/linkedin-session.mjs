// Runs only in the extension worker. LinkedIn session material never reaches Rails.
const ORIGIN='https://www.linkedin.com';
const PROFILE_DECORATION='com.linkedin.voyager.dash.deco.identity.profile.WebTopCardCore-19';
const INVITE_PATH='/voyager/api/voyagerRelationshipsDashMemberRelationships?action=verifyQuotaAndCreateV2&decorationId=com.linkedin.voyager.dash.deco.relationships.InvitationCreationResultWithInvitee-2';
export class SessionError extends Error {
  constructor(code){super(code);this.code=code;}
}
function slug(url){
  try{const parsed=new URL(url);if(parsed.protocol==='https:'&&parsed.hostname==='www.linkedin.com'&&/^\/in\/[a-z0-9_%\-]+\/?$/i.test(parsed.pathname))return parsed.pathname.split('/')[2].toLowerCase();}catch(_){}
  throw new SessionError('recipient_unavailable');
}
function normalizedRecords(body){
  const data=body?.data?.data||body?.data||body;
  return {data,records:[...(Array.isArray(body?.included)?body.included:[]),...(Array.isArray(body?.data?.included)?body.data.included:[]),...(Array.isArray(data?.elements)?data.elements:[])]};
}
export class LinkedinSession {
  async request(path,{body}={}){
    const profileRead=path==='/voyager/api/me'||path.startsWith('/voyager/api/identity/dash/profiles?');
    const invitationWrite=path===INVITE_PATH;
    if(body?!invitationWrite:!profileRead)throw new SessionError('api_changed');
    let cookie;
    try{cookie=await chrome.cookies.get({url:ORIGIN,name:'JSESSIONID'});}catch(_){throw new SessionError('session_permission_required');}
    if(!cookie?.value)throw new SessionError('login_required');
    const csrf=cookie.value.replace(/^"|"$/g,'');
    if(!csrf||/[\r\n]/.test(csrf))throw new SessionError('login_required');
    let response;
    try{
      response=await fetch(ORIGIN+path,{method:body?'POST':'GET',credentials:'include',redirect:'error',cache:'no-store',headers:{accept:'application/vnd.linkedin.normalized+json+2.1','csrf-token':csrf,'x-restli-protocol-version':'2.0.0',...(body?{'content-type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(20000)});
    }catch(_){throw new SessionError(body?'delivery_unknown':'connection_lost');}
    // Never retry a write, including a failed response or an unreadable body.
    if([401,403].includes(response.status))throw new SessionError('login_required');
    if(response.status===429)throw new SessionError('rate_limited');
    if(!response.ok)throw new SessionError(body&&response.status>=500?'delivery_unknown':'api_changed');
    let result;
    try{result=await response.json();}catch(_){throw new SessionError(body?'delivery_unknown':'api_changed');}
    if(!result||typeof result!=='object'||Array.isArray(result))throw new SessionError(body?'delivery_unknown':'api_changed');
    if(result.error||result.exception||Number(result.status)>=400)throw new SessionError(body?'delivery_unknown':'api_changed');
    return result;
  }
  async identity(){
    const body=await this.request('/voyager/api/me');
    const {data,records}=normalizedRecords(body);
    const ref=data?.['*miniProfile'];
    let person=typeof data?.miniProfile==='object'?data.miniProfile:null;
    if(!person&&ref)person=records.find(record=>record.entityUrn===ref);
    if(!person){const candidates=records.filter(record=>record?.$type?.endsWith('.MiniProfile')&&record.publicIdentifier);if(candidates.length===1)person=candidates[0];}
    if(!person?.publicIdentifier||!/^[a-z0-9_%\-]+$/i.test(person.publicIdentifier))throw new SessionError('identity_unavailable');
    return {profile_url:ORIGIN+'/in/'+person.publicIdentifier.toLowerCase(),name:[person.firstName,person.lastName].filter(value=>typeof value==='string').join(' ').slice(0,200)};
  }
  async prepare(profileUrl){
    const publicId=slug(profileUrl);
    const query=new URLSearchParams({q:'memberIdentity',memberIdentity:publicId,decorationId:PROFILE_DECORATION});
    const body=await this.request('/voyager/api/identity/dash/profiles?'+query);
    const {data,records}=normalizedRecords(body);
    const matches=[data,...records].filter(record=>typeof record?.publicIdentifier==='string'&&record.publicIdentifier.toLowerCase()===publicId&&/^urn:li:fsd_profile:[A-Za-z0-9_-]+$/.test(record.entityUrn||''));
    const urns=new Set(matches.map(record=>record.entityUrn));
    if(urns.size!==1)throw new SessionError('recipient_unavailable');
    const person=matches[0];
    if(person.invitationPending===true)return {status:'skipped',failure_code:'invitation_pending'};
    if(person.distance==='DISTANCE_1')return {status:'skipped',failure_code:'already_connected'};
    return {status:'ready',profileUrl:ORIGIN+'/in/'+publicId,urn:person.entityUrn};
  }
  async send(recipient){
    if(recipient?.status!=='ready'||!/^urn:li:fsd_profile:[A-Za-z0-9_-]+$/.test(recipient.urn||''))throw new SessionError('recipient_unavailable');
    slug(recipient.profileUrl);
    // No customMessage field: invitations are always sent without a note.
    await this.request(INVITE_PATH,{body:{invitee:{inviteeUnion:{memberProfile:recipient.urn}}}});
    return {status:'sent'};
  }
}
