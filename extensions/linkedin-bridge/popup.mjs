const status=document.querySelector('#status');
async function render(){
  const state=await chrome.storage.local.get(['connection','status','needsReconnect']);
  status.textContent=state.status||'Not connected';
  document.querySelector('#setup').hidden=!!state.connection&&!state.needsReconnect;
  document.querySelector('#connected').hidden=!state.connection;
  if(state.connection)document.querySelector('#dashboard').href=state.connection.origin+'/linkedin-bridge/dashboard#account';
}
document.querySelector('#check').addEventListener('click',async()=>{await chrome.runtime.sendMessage({type:'check'});await render();});
chrome.storage.onChanged.addListener(render);await render();
