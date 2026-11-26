window.BridgeTime={
  input(date,zone){const parts=Object.fromEntries(new Intl.DateTimeFormat('en-GB',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(new Date(date)).map(p=>[p.type,p.value]));return `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}`;},
  instant(value,zone){
    if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value))throw new Error('Choose a valid date and time.');
    const wall=Date.parse(value+'Z');let instant=wall;
    for(let i=0;i<3;i++)instant+=wall-Date.parse(this.input(instant,zone)+'Z');
    if(this.input(instant,zone)!==value)throw new Error('This time does not exist in your timezone. Choose another time.');
    if(instant<=Date.now())throw new Error('Choose a future date and time.');
    return new Date(instant).toISOString();
  }
};
