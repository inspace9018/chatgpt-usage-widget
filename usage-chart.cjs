'use strict';
const WEEK=604800;
function chartFor(samples, quota, now=Math.floor(Date.now()/1000)) {
  const end=quota.resetsAt, start=end-WEEK;
  const progress=Math.max(0,Math.min(1,(now-start)/WEEK));
  // A few seconds of server reset-time jitter belong to the same weekly window.
  const current=samples.filter(s=>Math.abs(s.resetsAt-end)<=60 && s.at>=start && s.at<=now)
    .sort((a,b)=>a.at-b.at);
  const perMinute=new Map();
  for(const s of current) perMinute.set(Math.floor(s.at/60),s);
  const actual=[];
  for(const s of perMinute.values()) {
    if(!actual.length || actual[actual.length-1].usedPercent!==s.usedPercent)
      actual.push({at:s.at,usedPercent:s.usedPercent});
  }
  // Do not invent observations before the earliest recorded value.
  actual.push({at:now,usedPercent:quota.usedPercent});
  const groups=new Map();
  for(const s of samples) {
    const weeksBack=Math.round((end-s.resetsAt)/WEEK);
    if(weeksBack<1 || weeksBack>4 || Math.abs((end-s.resetsAt)-weeksBack*WEEK)>60)continue;
    const key=end-weeksBack*WEEK;
    if(!groups.has(key))groups.set(key,[]);
    groups.get(key).push(s);
  }
  const comparable=[];
  for(const [reset,rows] of groups) {
    rows.sort((a,b)=>a.at-b.at);
    const first=(rows[0].at-(reset-WEEK))/WEEK;
    const last=(rows.at(-1).at-(reset-WEEK))/WEEK;
    // Both ends must have been observed; omit changed/reset or incomplete weeks.
    const drop=rows.some((s,i)=>i && s.usedPercent<rows[i-1].usedPercent-2);
    if(first<=.04 && last>=.95 && !drop)comparable.push({reset,rows});
  }
  const baseline=[];
  for(let i=0;i<=56;i++) {
    const x=i/56;
    let value=x*100;
    if(comparable.length) {
      value=comparable.reduce((total,{reset,rows})=> {
        const at=reset-WEEK+x*WEEK;
        let v=0;
        for(const row of rows) { if(row.at>at)break; v=row.usedPercent; }
        return total+v;
      },0)/comparable.length;
    }
    baseline.push({progress:x,usedPercent:value});
  }
  let baselineNow=progress*100;
  if(comparable.length) {
    baselineNow=comparable.reduce((sum,{reset,rows})=> {
      const at=reset-WEEK+progress*WEEK;let v=0;
      for(const row of rows){if(row.at>at)break;v=row.usedPercent;}
      return sum+v;
    },0)/comparable.length;
  }
  return {periodStart:start,periodEnd:end,observedAt:now,actual,baseline,baselineNow,
    baselineKind:comparable.length?'historical_average':'equal_budget',
    baselineLabel:comparable.length?'평소 사용량':'균등 기준',baselineSampleCount:comparable.length,
    differencePp:quota.usedPercent-baselineNow,
    note:comparable.length?`이전 ${comparable.length}주 같은 시점 평균`:'평소 기록 수집 중 · 주간 한도를 고르게 쓰는 기준',
    actualLabel:'현재 사용량'};
}
module.exports={chartFor};
