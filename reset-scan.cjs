'use strict';
const fs=require('node:fs');
const path=require('node:path');
const {xCandidates,verifiedPost,xNotices,xNotice}=require('./reset-x.js');
const indexes=['https://tibosay.com/','https://raw.githubusercontent.com/PengZoneLab/thsottiaux-Tibo-x-monitor/master/latest.md'];
const community='https://community.openai.com';
const feeds=['/c/codex/37.rss','/tag/announcement.rss','/tag/rate-limit.rss'];
async function get(address) {
  const res=await fetch(address,{signal:AbortSignal.timeout(14000),redirect:'follow'});
  if(!res.ok||new URL(res.url).origin!==new URL(address).origin) throw Error('unavailable');
  let total=0;
  const chunks=[];
  for await (const chunk of res.body) {
    if((total+=chunk.length)>4000000) throw Error('oversize');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}
function findTopics(xml,now){
  const ids=[];
  let ok=false;
  for(const [item] of xml.matchAll(/<item>[\s\S]*?<\/item>/g)){
    const id=item.match(/community\.openai\.com-topic-(\d+)/)?.[1];
    const date=Date.parse(item.match(/<pubDate>([^<]+)<\/pubDate>/)?.[1]);
    if(!id||!Number.isFinite(date))continue;
    ok=true;
    if(now-date>=-300000&&now-date<86400000&&/\breset(s|ting)?\b/i.test(item))ids.push(id);
  }
  if(!ok)throw Error('unknown RSS format');
  return ids;
}
async function scan(cache,read=get,now=Date.now()){
  const result={checked:now,x:0,community:0,verified:0,reposts:0,failed:0,items:[]};
  const ids=new Set(),topics=new Set();
  async function attempt(fn){try{await fn();}catch{result.failed++}}
  await Promise.all([
    ...indexes.map(url=>attempt(async()=>{
      xCandidates(await read(url),now).forEach(id=>ids.add(id));result.x++;
    })),
    ...feeds.map(route=>attempt(async()=>{
      findTopics(await read(community+route),now).forEach(id=>topics.add(id));result.community++;
    }))
  ]);
  const posts=[];
  for(const key of Object.keys(cache)) if(now-cache[key].time>=3600000)delete cache[key];
  const jobs=[...ids].sort().reverse().slice(0,32).map(id=>async()=>{
    if(cache[id])return;
    const post=verifiedPost(await read('https://api.fxtwitter.com/thsottiaux/status/'+id),id);
    if(post===null){result.reposts++;return;}
    cache[id]={time:now,post};
  });
  for(const id of topics)jobs.push(async()=>{
    const topic=JSON.parse(await read(community+'/t/'+id+'.json'));
    const first=topic.post_stream.posts[0];
    if(String(topic.id)!==id||first.post_number!==1||first.staff!==true)return;
    const text=(topic.title+'\n'+first.cooked.replace(/<\/(?:p|div|span)>|<br\s*\/?>/gi,'\n').replace(/<[^>]*>/g,' ')).replace(/&#39;/g,"'");
    if(topic.category_id!==37&&!/\bcodex\b/i.test(text))return;
    const at=Date.parse(first.created_at);
    if(!Number.isFinite(at)||now-at>86400000)return;
    const notice=xNotice({id,text,at},now,false);
    if(notice)result.items.push({...notice,source:'community'});
  });
  await Promise.all(Array.from({length:3},async()=>{while(jobs.length)await attempt(jobs.shift())}));
  for(const entry of Object.values(cache)) posts.push(entry.post);
  result.verified=posts.length;
  for(const item of xNotices(posts,now))result.items.push({...item,source:'x'});
  result.items.sort((a,b)=>b.at-a.at);
  return result;
}
module.exports={scan,findTopics};
if(require.main===module){
  const root=process.env.CHATGPT_USAGE_WIDGET_DATA_DIR||__dirname;
  const location=name=>path.join(root,'reset-'+name+'.json');
  const write=(name,object)=>{
    const file=location(name);
    fs.writeFileSync(file+'.tmp',JSON.stringify(object),'utf8');fs.renameSync(file+'.tmp',file);
  };
  let cache={};
  try{cache=JSON.parse(fs.readFileSync(location('cache'),'utf8'))}catch{}
  scan(cache).then(result=>{write('scan',result);write('cache',cache)}).catch(()=>{process.exitCode=1});
}
