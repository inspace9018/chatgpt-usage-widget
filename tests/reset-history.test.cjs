const assert=require('node:assert/strict');
const {quotaResets}=require('../reset-x');
const t=1798595378;
const sample=(seconds,usedPercent,end=t+604800)=>({at:t+seconds,usedPercent,resetsAt:end});
const old=t+500000;
const previous=sample(-60,5,old);
const drop=sample(0,0);
assert.deepEqual(quotaResets([previous,drop]),[]);
assert.deepEqual(quotaResets([previous,drop],sample(60,0)),[]);
assert.deepEqual(quotaResets([previous,drop],sample(120,0)),[{at:t*1000,before:5,after:0}]);
const restored=sample(60,5,old);
assert.deepEqual(quotaResets([previous,drop,restored,sample(240,5,old)]),[]);
assert.deepEqual(quotaResets([previous,drop,restored,sample(180,0),sample(300,0),sample(600,0)]),[{at:(t+180)*1000,before:5,after:0}]);
for(const prev of [sample(-60,5,t),sample(-60,5,t+604800),sample(-60,0,old),sample(-100000,15,old),{...previous,windowDurationMins:300}]){
  assert.deepEqual(quotaResets([prev,drop,sample(190,0)]),[]);
}
console.log('Quota reset history: early reset, jitter, delayed confirmation, duplicates, regular and 5h windows passed');
