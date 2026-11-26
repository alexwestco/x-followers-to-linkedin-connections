import {test} from 'node:test';
import assert from 'node:assert/strict';
import {LinkedinSession} from '../linkedin-session.mjs';
const url='https://www.linkedin.com/in/recipient';
function setup({status=200,payload={data:{}},cookie='"ajax:test-only"',permission=true}={}){
  const calls=[],cookies=[];
  globalThis.chrome={cookies:{get:async query=>{cookies.push(query);if(!permission)throw new Error('denied');return cookie?{value:cookie}:null;}}};
  globalThis.fetch=async(path,options)=>{calls.push({path,options});return {ok:status>=200&&status<300,status,json:async()=>payload};};
  return {client:new LinkedinSession(),calls,cookies};
}
test('permits only profile reads and invitation writes, never posting endpoints',async()=>{
  const {client,calls,cookies}=setup();
  for(const [path,options] of [
    ['/voyager/api/contentCreation/normShares',{body:{text:'Post'}}],
    ['/voyager/api/me',{body:{text:'Post'}}],
    ['/voyager/api/identity/dash/profiles?q=memberIdentity',{body:{text:'Post'}}],
    ['/voyager/api/feed/updates',{}]
  ])await assert.rejects(client.request(path,options),{code:'api_changed'});
  assert.deepEqual(calls,[]);
  assert.deepEqual(cookies,[]);
});
test('reads only the CSRF cookie and uses browser credentials without any tab',async()=>{
  const {client,calls,cookies}=setup({payload:{data:{'*miniProfile':'urn:li:fs_miniProfile:self'},included:[{entityUrn:'urn:li:fs_miniProfile:self',publicIdentifier:'Sender',firstName:'Test',lastName:'Sender'}]}});
  assert.deepEqual(await client.identity(),{profile_url:'https://www.linkedin.com/in/sender',name:'Test Sender'});
  assert.deepEqual(cookies,[{url:'https://www.linkedin.com',name:'JSESSIONID'}]);
  assert.equal(calls[0].options.credentials,'include');assert.equal(calls[0].options.redirect,'error');
  assert.equal(calls[0].options.headers['csrf-token'],'ajax:test-only');
  assert.equal(calls[0].options.headers.Cookie,undefined);
});
test('does not guess an account from an ambiguous identity response',async()=>{
  const {client}=setup({payload:{included:[{$type:'x.MiniProfile',publicIdentifier:'one'},{$type:'x.MiniProfile',publicIdentifier:'two'}]}});
  await assert.rejects(client.identity(),{code:'identity_unavailable'});
});
test('resolves only the requested recipient, ignoring recommendation URNs',async()=>{
  const {client}=setup({payload:{included:[{publicIdentifier:'other',entityUrn:'urn:li:fsd_profile:other'},{publicIdentifier:'recipient',entityUrn:'urn:li:fsd_profile:correct'}]}});
  assert.equal((await client.prepare(url)).urn,'urn:li:fsd_profile:correct');
});
test('rejects mismatched and ambiguous recipients and untrusted URLs',async()=>{
  const {client,calls}=setup({payload:{included:[{publicIdentifier:'other',entityUrn:'urn:li:fsd_profile:other'}]}});
  await assert.rejects(client.prepare(url),{code:'recipient_unavailable'});
  await assert.rejects(client.prepare('https://evil.example/in/person'),{code:'recipient_unavailable'});
  assert.equal(calls.length,1);
});
test('recognized pending and connected states skip the write',async()=>{
  for(const [field,value,reason] of [['invitationPending',true,'invitation_pending'],['distance','DISTANCE_1','already_connected']]){
    const {client,calls}=setup({payload:{data:{elements:[{publicIdentifier:'recipient',entityUrn:'urn:li:fsd_profile:r',[field]:value}]}}});
    assert.equal((await client.prepare(url)).failure_code,reason);assert.equal(calls.length,1);
  }
});
test('sends exactly one blank invitation request',async()=>{
  const {client,calls}=setup();
  assert.deepEqual(await client.send({status:'ready',profileUrl:url,urn:'urn:li:fsd_profile:r'}),{status:'sent'});
  assert.equal(calls.length,1);assert.equal(calls[0].options.method,'POST');
  assert.deepEqual(JSON.parse(calls[0].options.body),{invitee:{inviteeUnion:{memberProfile:'urn:li:fsd_profile:r'}}});
  assert.equal(calls[0].options.body.includes('customMessage'),false);
});
test('missing permission or login pauses without making a request',async()=>{
  for(const [options,code] of [[{permission:false},'session_permission_required'],[{cookie:null},'login_required']]){
    const {client,calls}=setup(options);await assert.rejects(client.identity(),{code});assert.equal(calls.length,0);
  }
});
test('auth, rate limits and changed API responses are explicit failures',async()=>{
  for(const [status,code] of [[401,'login_required'],[403,'login_required'],[429,'rate_limited'],[404,'api_changed']]){
    const {client,calls}=setup({status});await assert.rejects(client.identity(),{code});assert.equal(calls.length,1);
  }
});
test('ambiguous write responses are never retried or treated as success',async()=>{
  const {client,calls}=setup({status:503,payload:{error:'server error'}});
  await assert.rejects(client.send({status:'ready',profileUrl:url,urn:'urn:li:fsd_profile:r'}),{code:'delivery_unknown'});assert.equal(calls.length,1);
});
test('a lost write response is uncertain and does not leak session data',async()=>{
  const {client}=setup();let count=0;globalThis.fetch=async()=>{count++;throw new Error('request failed with private values');};
  await assert.rejects(client.send({status:'ready',profileUrl:url,urn:'urn:li:fsd_profile:r'}),error=>error.code==='delivery_unknown'&&!error.message.includes('private'));
  assert.equal(count,1);
});
