'use strict';
// Read only the official app-server quota API. Never store server logs or credentials.
const {spawn}=require('node:child_process');
const fs=require('node:fs');
const path=require('node:path');
const readline=require('node:readline');
const {chartFor}=require('./usage-chart.cjs');
const {quotaResets}=require('./reset-x.js');
const {resolveCodexExecutable}=require('./codex-runtime.cjs');

function createReader(options={}) {
  const root=options.root||process.env.CHATGPT_USAGE_WIDGET_DATA_DIR||__dirname;
  if(!options.writeState)fs.mkdirSync(root,{recursive:true});
  const statePath=path.join(root,'usage-state.json'),historyPath=path.join(root,'usage-history.json');
  const now=options.now||Date.now;
  const timers=options.timers||{setTimeout,clearTimeout,setInterval,clearInterval};
  const resolve=options.resolveExecutable||(()=>resolveCodexExecutable({root}));
  const spawnServer=options.spawnServer||(executable=>spawn(executable,['app-server','--stdio'],{stdio:['pipe','pipe','pipe'],windowsHide:true}));
  const load=(file,fallback)=>{try{return JSON.parse(fs.readFileSync(file,'utf8').replace(/^\uFEFF/,''));}catch{return fallback;}};
  const atomicWrite=(file,data)=>{fs.writeFileSync(file+'.tmp',JSON.stringify(data,null,2),'utf8');fs.renameSync(file+'.tmp',file);};
  const writeState=options.writeState||(data=>atomicWrite(statePath,data));
  const saveHistory=options.saveHistory||(data=>atomicWrite(historyPath,data));
  let history=options.history||load(historyPath,{version:1,source:'Local Codex quota observations',samples:[]});
  if(!Array.isArray(history.samples))history.samples=[];
  let lastGood=options.initialState||load(statePath,null);
  let connection=null,reconnect=null,stopping=false,serial=10;
  const timestamp=()=>new Date(now()).toISOString();
  function publish(data) {try{writeState(data);}catch{/* A brief Windows file lock must not terminate the reader. */}}
  function saveError(message) {publish({...lastGood,status:'error',error:message,checkedAt:timestamp()});}
  function detach(current) {
    if(!current)return;
    timers.clearInterval(current.poll);timers.clearTimeout(current.init);timers.clearTimeout(current.timeout);
    current.lines?.close();
    try{current.proc.kill();}catch{}
  }
  function retry(message) {
    if(stopping)return;
    const previous=connection;connection=null;
    detach(previous);timers.clearTimeout(reconnect);
    saveError(message);
    reconnect=timers.setTimeout(connect,10000);
  }
  function fail(current,message) {if(connection===current)retry(message);}
  function send(current,message) {
    if(stopping||connection!==current)return;
    try {
      if(!current.proc.stdin.writable)throw new Error('closed input');
      current.proc.stdin.write(JSON.stringify(message)+'\n',error=>{
        if(error)fail(current,'사용량 연결이 끊겼습니다. 자동으로 다시 연결합니다.');
      });
    }catch{fail(current,'사용량 연결이 끊겼습니다. 자동으로 다시 연결합니다.');}
  }
  function request(current) {
    if(stopping||connection!==current||current.pending!==null)return;
    current.pending=++serial;
    current.timeout=timers.setTimeout(()=>fail(current,'조회 응답이 늦어지고 있습니다. 자동으로 다시 연결합니다.'),25000);
    send(current,{id:current.pending,method:'account/rateLimits/read'});
  }
  function sanitize(result) {
    const bucket=result?.rateLimitsByLimitId?.codex??result?.rateLimits;
    if(!bucket)throw new Error('계정에서 사용 한도를 제공하지 않았습니다.');
    const windows=[bucket.primary,bucket.secondary].filter(w=>w&&Number.isFinite(w.usedPercent)
      &&Number.isFinite(w.windowDurationMins)&&w.windowDurationMins>0&&Number.isFinite(w.resetsAt))
      .map(w=>({usedPercent:Math.max(0,Math.min(100,w.usedPercent)),windowDurationMins:w.windowDurationMins,resetsAt:w.resetsAt}));
    if(!windows.length)throw new Error('사용 가능한 한도 정보가 없습니다.');
    const time=Math.floor(now()/1000),weekly=windows.find(w=>w.windowDurationMins===10080);
    let chart=null;
    if(weekly) {
      const recent=history.samples.at(-1);
      if(!recent||recent.usedPercent!==weekly.usedPercent||Math.abs(recent.resetsAt-weekly.resetsAt)>60||time-recent.at>=900) {
        history.samples.push({at:time,...weekly});
        history.samples=history.samples.filter(s=>s.at>time-8*604800).slice(-20000);
        try{saveHistory(history);}catch{}
      }
      chart=chartFor(history.samples,weekly,time);
    }
    const resetEvents=quotaResets(history.samples,weekly && {at:time,...weekly});
    return {status:'ok',source:'Codex / ChatGPT Work',updatedAt:timestamp(),checkedAt:timestamp(),windows,chart,resetEvents};
  }
  function accept(result) {lastGood=sanitize(result);publish(lastGood);}
  function connect() {
    if(stopping)return;
    timers.clearTimeout(reconnect);reconnect=null;
    let executable;
    try{executable=resolve();}catch{}
    if(!executable){retry('Codex 실행 파일을 찾는 중입니다. 앱 업데이트 후에도 자동으로 다시 확인합니다.');return;}
    const current={proc:null,pending:null,poll:null,init:null,timeout:null,lines:null};
    try{current.proc=spawnServer(executable);}catch{retry('Codex 사용량 연결을 시작하지 못했습니다. 다시 시도합니다.');return;}
    connection=current;
    const proc=current.proc;
    proc.stdin.on('error',()=>fail(current,'사용량 연결이 끊겼습니다. 자동으로 다시 연결합니다.'));
    proc.on('error',()=>fail(current,'Codex 사용량 연결을 실행하지 못했습니다. 다시 시도합니다.'));
    proc.on('close',()=>fail(current,'사용량 연결이 종료되었습니다. 자동으로 다시 연결합니다.'));
    proc.stderr.resume();
    current.lines=readline.createInterface({input:proc.stdout});
    current.lines.on('line',line=>{
      if(stopping||connection!==current)return;
      let msg;try{msg=JSON.parse(line);}catch{return;}
      if(msg.id===1) {
        timers.clearTimeout(current.init);
        if(msg.error){fail(current,'사용량 연결을 초기화하지 못했습니다. 다시 시도합니다.');return;}
        send(current,{method:'initialized',params:{}});
        if(connection!==current)return;
        current.poll=timers.setInterval(()=>request(current),60000);
        request(current);
      }else if(current.pending!==null&&msg.id===current.pending) {
        timers.clearTimeout(current.timeout);current.pending=null;
        if(msg.error){fail(current,'계정 사용량 조회에 실패했습니다. 자동으로 다시 연결합니다.');return;}
        try{accept(msg.result);}catch(error){fail(current,error.message);}
      }else if(msg.method==='account/rateLimits/updated') {
        try{accept(msg.params);}catch{}
      }
    });
    current.init=timers.setTimeout(()=>fail(current,'연결 시간이 초과되었습니다. 자동으로 다시 연결합니다.'),25000);
    send(current,{id:1,method:'initialize',params:{clientInfo:{name:'local_usage_widget',title:'Local Usage Widget',version:'1.0.0'}}});
  }
  function stop() {
    stopping=true;timers.clearTimeout(reconnect);reconnect=null;
    const previous=connection;connection=null;detach(previous);
  }
  return {start:connect,stop};
}
module.exports={createReader};
if(require.main===module) {
  const reader=createReader();
  process.stdin.resume();process.stdin.on('end',reader.stop);
  process.on('SIGINT',reader.stop);process.on('SIGTERM',reader.stop);
  reader.start();
}
