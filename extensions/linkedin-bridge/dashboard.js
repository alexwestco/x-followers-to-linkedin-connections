(() => {
  const origins=new Set(['http://127.0.0.1:5006','http://127.0.0.1:3000','http://localhost:5006','http://localhost:3000']);
  if(window!==window.top||!origins.has(location.origin)||location.pathname!=='/linkedin-bridge/dashboard')return;
  window.addEventListener('message',async event=>{
    if(event.source!==window||event.origin!==location.origin)return;
    const message=event.data;
    if(message?.source!=='linkedin-bridge-dashboard'||!['ping','pair'].includes(message.type)||typeof message.id!=='string')return;
    let result;
    if(message.type==='ping'){
      try{result=await chrome.runtime.sendMessage({type:'capabilities',origin:location.origin});}catch(_){}
      if(result?.transport!=='session')result={error:'Update LinkedIn Bridge to version 0.3.0 or later to connect without opening tabs.'};
    }
    if(message.type==='pair'){
      try{result=await chrome.runtime.sendMessage({type:'pair',origin:location.origin,pairCode:message.pairCode});}
      catch(_){result={error:'Reload the extension and this page, then try again.'};}
    }
    window.postMessage({source:'linkedin-bridge-extension',id:message.id,...result},location.origin);
  });
})();
