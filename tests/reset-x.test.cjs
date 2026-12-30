const assert=require('node:assert/strict');
const {xCandidates,verifiedPost,xNotices,xNotice}=require('../reset-x');
const id='2136595292728484104', at=Date.parse('2026-12-25T22:49:48Z'), now=Date.parse('2026-12-26T16:50Z');
const test=(text,when=at+300000)=>xNotice({id,text,at},when);
const real='Second reset landing tomorrow by 4pm PST.';
assert.equal(test(real,now).quote,'한국 12/27 09:00까지 · Second reset landing tomorrow by 4pm PST');
assert(!test(real,Date.parse('2026-12-27T00:00:00Z')));
assert(!test('Reset lands before 1pm PST today.'));
assert(test("I'll do another reset on Monday"));
assert(test("Next two days will be resets… banked…").banked);
assert(test("We will credit everyone with a banked reset today.").banked);
assert(!test('Codex usage will reset in 30 minutes',at+3600000));
for(const s of ['Weekly usage will reset tomorrow','How about I reset every day for a few days.', 'Will limits reset tomorrow?', 'We already reset usage today', "We won't reset Codex tomorrow",'Your weekly reset is coming', 'Reset the password tomorrow','I have reset limits for all users']) assert(!test(s),s);
assert.deepEqual(xNotices([{id,text:real,at},{id:'2',text:'Reset is done.',at:at+1000}],now),[]);
// Posted 17:21 PST on Dec 26. "Tomorrow" belongs to the author's time zone.
const posted=Date.parse('2026-12-27T01:21:52Z'), due=Date.parse('2026-12-28T00:00:00Z');
const split=(text,when=posted+1000)=>xNotice({id:'example',text,at:posted},when);
const mixed='Plus reset got a bit stuck, but done now. Tomorrow there is another one to celebrate the holidays. Lands by 4pm PST.';
assert.equal(split(mixed).expires,due);
assert(split(mixed,due-1).quote.startsWith('한국 12/28 09:00까지 · Tomorrow'));
assert(!split(mixed,due));
assert.equal(split("Reset finished! Another one tomorrow.\nIt will land by 3:15pm PST.").expires,due-45*60000);
assert.equal(split("We will reset Codex limits tomorrow. By 4pm PST.").expires,due);
for(const s of [
 'Plus reset finished. Tomorrow there might be another one. Lands by 4pm PST.',
 'Your weekly reset is done. Another one tomorrow. Lands by 4pm PST.',
 'Password reset done. Another one tomorrow. Lands by 4pm PST.',
 'Plus reset is done. A new feature tomorrow. Lands by 4pm PST.',
 'Plus reset done. Another one tomorrow? Lands by 4pm PST.',
 'Plus reset done. Tomorrow there is another one but it was cancelled. Lands by 4pm PST.',
 'Tomorrow there is another one. Lands by 4pm PST.',
 'Reset done. New model announcement. Another one tomorrow. Lands by 4pm PST.',
 'Reset is done. Lands by 4pm PST.'
]) assert(!split(s),s);
const sample={tweet:{id,text:real,author:{id:'1953337039510003712',screen_name:'thsottiaux'},created_timestamp:at/1000}};
assert(verifiedPost(JSON.stringify(sample),id));
sample.tweet.author.id='123';
assert.throws(()=>verifiedPost(JSON.stringify(sample),id));
assert.throws(()=>xCandidates('https://x.com/other/status/'+id,now));
// Repost responses contain the original ID and a separate reposting account.
const source={id:'1953337039510003712',screen_name:'thsottiaux'};
const repostID='2137655649362379013';
const other={id:'2137619257206976604',author:{id:'999',screen_name:'other'},text:real};
const response=tweet=>JSON.stringify({tweet});
assert.equal(verifiedPost(response({...other,reposted_by:source}),repostID),null);
assert.throws(()=>verifiedPost(response(other),repostID));
assert.throws(()=>verifiedPost(response({...other,reposted_by:{...source,id:'123'}}),repostID));
assert.throws(()=>verifiedPost(response({...other,author:source,reposted_by:source}),repostID));
const early={id:'2137685978311720999',at:Date.parse('2026-12-28T23:03:48Z'),
 text:"We're going to stick to the script and ship a reset by 4pm PST."};
const reply={id:'2137714741552595054',at:Date.parse('2026-12-29T00:58:05Z'),
 text:'@user We will reset again tomorrow'};
const earlyDue=Date.parse('2026-12-29T00:00Z'), endPT=Date.parse('2026-12-30T08:00Z');
assert.equal(xNotice(early,early.at+300000).expires,earlyDue);
assert(xNotice(early,earlyDue-1).quote.startsWith('한국 12/29 09:00까지'));
assert(!xNotice(early,earlyDue));
const next=xNotices([early,reply],reply.at+300000);
assert.equal(next.length,1);
assert(next[0].quote.startsWith('한국 12/29~12/30 · 시각 미정'));
assert.equal(next[0].evidence,reply.text);
assert.equal(next[0].expires,endPT);
assert(!xNotice(reply,endPT));
assert(!xNotice(reply,reply.at+1000,false));
for(const text of ["We won't ship a reset by 4pm PST","Will we ship a reset by 4pm PST?",
 "We will reset again tomorrow?","We will reset again tomorrow if needed",
 "We will reset again tomorrow for the weekly schedule","We will ship a reset button by 4pm PST",
 "We might reset again tomorrow","We will reset again tomorrow for API keys"]) {
  assert(!xNotice({...early,text},early.at+30000),text);
}
const dst={...reply,at:Date.parse('2026-03-08T02:00Z')};
assert.equal(xNotice(dst,dst.at+1000).expires,Date.parse('2026-03-09T07:00Z'));
if(process.argv.includes('--replay')){
 const read=f=>require('fs').readFileSync('../x/'+f,'utf8');
 const multiId='2136995950824673692';
 const original=verifiedPost(read(multiId+'.json'),multiId);
 assert.equal(xNotices([original],posted+1000)[0].expires,due);
 for (const f of ['latest','tibo']) assert(xCandidates(read(f),now).includes(id));
 const list=[id,'2136713824992731588','2136714611739308541'].map(n=>verifiedPost(read(n+'.json'),n));
 assert.deepEqual(xNotices(list,now).map(n=>n.id),[id]);
}
console.log('X source, author, expiry, completion, weekly exclusions and KST tests passed');
