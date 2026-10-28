'use strict';
// Read-only client of the official Codex app-server account API.
const {spawn, spawnSync} = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline');
const {chartFor} = require('./usage-chart.cjs');
const root = __dirname;
const statePath = path.join(root, 'usage-state.json');
const historyPath = path.join(root, 'usage-history.json');
let history={version:1,source:'Local Codex quota observations',samples:[]};
try { const h=JSON.parse(fs.readFileSync(historyPath,'utf8')); if(Array.isArray(h.samples))history=h; } catch {}
let child, reconnect, poll, timeout, stopping = false, serial = 10, pending = null;
let lastGood = null;
try { lastGood = JSON.parse(fs.readFileSync(statePath, 'utf8')); } catch {}
function saveError(message) {
  write({...lastGood, status:'error', error:message, checkedAt:new Date().toISOString()});
}
function write(data) {
  const temporary = statePath + '.tmp';
  fs.writeFileSync(temporary, JSON.stringify(data, null, 2), 'utf8');
  fs.renameSync(temporary, statePath);
}
function send(message) {
  if (child && !child.killed && child.stdin.writable) child.stdin.write(JSON.stringify(message)+'\n');
}
function request() {
  if (pending !== null || stopping) return;
  pending = ++serial;
  send({id:pending, method:'account/rateLimits/read'});
  timeout = setTimeout(() => {
    saveError('조회 응답이 늦어지고 있습니다. 다시 연결합니다.');
    child?.kill();
  }, 25000);
}
function sanitize(result) {
  const bucket = result.rateLimitsByLimitId?.codex ?? result.rateLimits;
  if (!bucket) throw new Error('계정에서 사용 한도를 제공하지 않았습니다.');
  const windows = [bucket.primary, bucket.secondary].filter(w => w && Number.isFinite(w.usedPercent)
    && Number.isFinite(w.windowDurationMins) && w.windowDurationMins > 0 && Number.isFinite(w.resetsAt))
    .map(w => ({usedPercent:Math.max(0,Math.min(100,w.usedPercent)),
      windowDurationMins:w.windowDurationMins, resetsAt:w.resetsAt}));
  if (!windows.length) throw new Error('사용 가능한 한도 정보가 없습니다.');
  const now=Math.floor(Date.now()/1000);
  const weekly=windows.find(w=>w.windowDurationMins===10080);
  let chart=null;
  if(weekly) {
    const recent=history.samples.at(-1);
    if(!recent || recent.usedPercent!==weekly.usedPercent || Math.abs(recent.resetsAt-weekly.resetsAt)>60 || now-recent.at>=900) {
      history.samples.push({at:now,...weekly});
      history.samples=history.samples.filter(s=>s.at>now-8*604800).slice(-20000);
      fs.writeFileSync(historyPath+'.tmp',JSON.stringify(history),'utf8');
      fs.renameSync(historyPath+'.tmp',historyPath);
    }
    chart=chartFor(history.samples,weekly,now);
  }
  return {status:'ok', source:'Codex / ChatGPT Work', updatedAt:new Date().toISOString(),
    checkedAt:new Date().toISOString(), windows,chart};
}
function connect() {
  if (stopping) return;
  const found = spawnSync('where.exe', ['codex.exe'], {encoding:'utf8', windowsHide:true});
  const executable = (found.stdout || '').split(/\r?\n/).find(p => fs.existsSync(p.trim()))?.trim();
  if (!executable) { saveError('Codex 실행 파일을 찾지 못했습니다. 앱을 실행한 후 다시 여세요.'); return; }
  child = spawn(executable, ['app-server','--stdio'], {stdio:['pipe','pipe','pipe'], windowsHide:true});
  // Never retain account identifiers, credentials, auth responses, or app-server logs.
  child.stderr.resume();
  const lines = readline.createInterface({input:child.stdout});
  lines.on('line', line => {
    let msg; try { msg=JSON.parse(line); } catch { return; }
    if (msg.id===1) {
      clearTimeout(timeout);
      if (msg.error) { saveError('사용량 연결을 초기화하지 못했습니다.'); child.kill(); return; }
      send({method:'initialized',params:{}});
      request();
      poll = setInterval(request, 60000);
    } else if (msg.id===pending) {
      clearTimeout(timeout); pending=null;
      if (msg.error) { saveError('계정 사용량을 읽지 못했습니다. Codex 로그인 상태를 확인하세요.'); return; }
      try { lastGood=sanitize(msg.result); write(lastGood); }
      catch(e) { saveError(e.message); }
    } else if (msg.method==='account/rateLimits/updated') {
      try { lastGood=sanitize(msg.params); write(lastGood); } catch {}
    }
  });
  child.on('error', () => saveError('Codex 사용량 연결을 실행하지 못했습니다.'));
  child.on('close', () => {
    clearInterval(poll); clearTimeout(timeout); pending=null;
    if (!stopping) {
      saveError('사용량 연결이 끊겼습니다. 1분 후 다시 시도합니다.');
      reconnect=setTimeout(connect,60000);
    }
  });
  send({id:1,method:'initialize',params:{clientInfo:{name:'local_usage_widget',title:'Local Usage Widget',version:'1.0.0'}}});
  timeout=setTimeout(() => { saveError('연결 시간이 초과되었습니다.'); child?.kill(); },25000);
}
function stop() {
  stopping=true; clearInterval(poll); clearTimeout(timeout); clearTimeout(reconnect);
  child?.kill(); setTimeout(()=>process.exit(0),300).unref();
}
process.stdin.resume();
process.stdin.on('end',stop);
process.on('SIGINT',stop);
process.on('SIGTERM',stop);
connect();
