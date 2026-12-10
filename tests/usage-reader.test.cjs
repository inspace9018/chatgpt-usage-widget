'use strict';
const assert=require('node:assert/strict');
const {EventEmitter}=require('node:events');
const {PassThrough}=require('node:stream');
const fs=require('node:fs');
const os=require('node:os');
const path=require('node:path');
const {resolveCodexExecutable}=require('../codex-runtime.cjs');
const {createReader}=require('../usage-reader.cjs');

// Reproduce an app update: stale installed hint and PATH, but a new hash directory exists.
const tempBase=fs.realpathSync(os.tmpdir());
const temporary=fs.mkdtempSync(path.join(tempBase,'usage-widget-resolver-'));
try {
  const bin=path.join(temporary,'OpenAI','Codex','bin');
  const old=path.join(bin,'old','codex.exe'),latest=path.join(bin,'new','codex.exe');
  for(const file of [old,latest]){fs.mkdirSync(path.dirname(file),{recursive:true});fs.writeFileSync(file,'test fixture');}
  fs.utimesSync(old,10,10);fs.utimesSync(latest,20,20);
  fs.writeFileSync(path.join(temporary,'autostart-paths.json'),'\uFEFF'+JSON.stringify({codex:old}));
  const options={env:{LOCALAPPDATA:temporary},root:temporary,run:()=>({stdout:old})};
  assert.equal(resolveCodexExecutable(options),latest,'new installation must win over the cached old PATH');
  fs.unlinkSync(old);
  assert.equal(resolveCodexExecutable(options),latest,'deleted cached binary must not block new installation');
  assert.equal(resolveCodexExecutable({...options,env:{}}),latest,'the stable parent of a deleted cached path must work without LOCALAPPDATA or PATH');
  fs.unlinkSync(latest);
  assert.equal(resolveCodexExecutable(options),null,'missing installation should be retried by the reader');
}finally{
  const target=fs.realpathSync(temporary);
  if(path.dirname(target)!==tempBase || !path.basename(target).startsWith('usage-widget-resolver-'))throw new Error('Refusing unexpected cleanup target');
  fs.rmSync(target,{recursive:true,force:true});
}

function clock() {
  let sequence=0;const jobs=new Map();
  return {
    jobs,
    setTimeout(fn,delay){const id=++sequence;jobs.set(id,{fn,delay,interval:false});return id;},
    clearTimeout(id){jobs.delete(id);},
    setInterval(fn,delay){const id=++sequence;jobs.set(id,{fn,delay,interval:true});return id;},
    clearInterval(id){jobs.delete(id);},
    run(delay){const found=[...jobs].find(([,j])=>j.delay===delay&&!j.interval);assert(found,`No ${delay}ms retry scheduled`);jobs.delete(found[0]);found[1].fn();}
  };
}
class Server extends EventEmitter {
  constructor(){super();this.stdout=new PassThrough();this.stderr=new PassThrough();this.stdin=new PassThrough();this.sent=[];this.stdin.on('data',d=>this.sent.push(JSON.parse(d.toString())));}
  kill(){this.killed=true;this.emit('close',1);}
  message(message){this.stdout.write(JSON.stringify(message)+'\n');}
  ready(){this.message({id:1,result:{}});}
  success(value=25){const request=this.sent.findLast(m=>m.method==='account/rateLimits/read');this.message({id:request.id,result:{rateLimits:{primary:{usedPercent:value,windowDurationMins:10080,resetsAt:2000000000}}}});}
}
const timers=clock(),states=[],servers=[];
let executable=null;
const reader=createReader({timers,resolveExecutable:()=>executable,spawnServer:()=>{const p=new Server();servers.push(p);return p;},
  now:()=>1999700000000,history:{samples:[]},writeState:s=>states.push(s),saveHistory:()=>{}});
reader.start();assert.equal(states.at(-1).status,'error');
executable='new/codex.exe';timers.run(10000);
servers[0].ready();servers[0].success();assert.equal(states.at(-1).status,'ok');
// A broken pipe used to kill the reader; it must now reconnect and keep the last good value.
servers[0].stdin.emit('error',Object.assign(new Error('broken pipe'),{code:'EPIPE'}));
assert.equal(states.at(-1).status,'error');assert.equal(states.at(-1).windows[0].usedPercent,25);
timers.run(10000);servers[1].ready();servers[1].success(26);
const writes=states.length;
servers[0].emit('close',1);
assert.equal(states.length,writes,'late close from the old server must not break the new connection');
assert.equal(states.at(-1).status,'ok');assert.equal(states.at(-1).windows[0].usedPercent,26);
// A server that never answers initialization should also recover.
servers[1].emit('close',1);timers.run(10000);timers.run(25000);
assert.equal(states.at(-1).status,'error');timers.run(10000);
servers[3].ready();servers[3].success(27);assert.equal(states.at(-1).status,'ok');
reader.stop();assert.equal(timers.jobs.size,0,'stopping must remove all reconnect/poll timers');
console.log('Reader checks passed: replaced runtime, missing-binary retry, EPIPE recovery, stale child events, initialization timeout, shutdown');
