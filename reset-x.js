'use strict';
// Shared by Node and the macOS app's JavaScriptCore. The only executable JS
// in the Mac context is this bundled file. All network payloads enter as data.
const HOUR = 3600000;
function postTime(id) { return Math.floor(Number(id)/4194304)+1288834974657; }
function xCandidates(page, now) {
  const matches = page.replace(/\\u002[fF]/g,'/').matchAll(/https:\/\/(?:x|twitter)\.com\/thsottiaux\/status\/(\d{18,20})(?!\d)/gi);
  const ids = Array.from(new Set(Array.from(matches, m=>m[1])));
  if (!ids.length) throw Error('unrecognized index');
  return ids.filter(id=>now-postTime(id)>=-300000 && now-postTime(id)<48*HOUR).sort().reverse().slice(0,32);
}
function isSource(account) {
  return account?.id==='1953337039510003712' && account.screen_name?.toLowerCase()==='thsottiaux';
}
function verifiedPost(data,id) {
  const t=JSON.parse(data).tweet;
  // FxTwitter resolves a repost ID to the original tweet. Never classify
  // the other author's text, or treat an ordinary ID mismatch as a repost.
  if (isSource(t?.reposted_by) && /^\d{18,20}$/.test(t.id) &&
      t.id!==id && postTime(t.id)<postTime(id) && t.author?.id && !isSource(t.author)) return null;
  if (!t || t.id!==id || !isSource(t.author) || typeof t.text!=='string' ||
      !Number.isFinite(t.created_timestamp) || Math.abs(t.created_timestamp*1000-postTime(id))>2000)
    throw Error('unverified post');
  return {id,text:t.text.slice(0,8000),at:t.created_timestamp*1000};
}
function pacificOffset(at) {
  // US Pacific daylight time starts on the second Sunday in March and
  // ends on the first Sunday in November. Also works in bare JSCore.
  const year=new Date(at).getUTCFullYear();
  const sunday=(month,day,hour)=>Date.UTC(year,month,day+(7-new Date(Date.UTC(year,month,day)).getUTCDay())%7,hour);
  return at>=sunday(2,8,10) && at<sunday(10,1,9)?7:8;
}
function tomorrowWindow(at) {
  const day=24*HOUR;
  const tomorrow=(Math.floor((at-pacificOffset(at)*HOUR)/day)+1)*day;
  const midnight=date=>date+pacificOffset(date+8*HOUR)*HOUR;
  const start=midnight(tomorrow), due=midnight(tomorrow+day);
  const md=date=>(date.getUTCMonth()+1)+'/'+date.getUTCDate();
  const korean=ms=>md(new Date(ms+9*HOUR));
  // The end of the Pacific calendar day is only a display expiry.
  return {start,due,label:'한국 '+korean(start)+'~'+korean(due-1)+' · 시각 미정 (미 서부 '+md(new Date(tomorrow))+')'};
}
function pacificDeadline(line,at) {
  const m=line.match(/\b(by|before|at|around|until)?\s*(\d{1,2})(?::(\d\d))?\s*(am|pm)\s*(pst|pdt|pt|utc)\b/i);
  if (!m || +m[2]<1 || +m[2]>12 || +(m[3]||0)>59) return null;
  const zone=m[5].toUpperCase();
  const offset=zone==='UTC'?0:zone==='PDT'?7:zone==='PT'?pacificOffset(at):8;
  const day=24*HOUR;
  const start=Math.floor((at-offset*HOUR)/day)*day+offset*HOUR;
  let due=start+((+m[2]%12)+(m[4].toLowerCase()==='pm'?12:0))*HOUR+Number(m[3]||0)*60000;
  if (/\btomorrow\b/i.test(line)) due+=day;
  else if (due<at && !/\btoday\b/i.test(line)) return null;
  if (zone==='PT') due+=(pacificOffset(due)-offset)*HOUR;
  const korea=new Date(due+9*HOUR);
  const stamp=(korea.getUTCMonth()+1)+'/'+korea.getUTCDate()+' '+String(korea.getUTCHours()).padStart(2,'0')+':'+String(korea.getUTCMinutes()).padStart(2,'0');
  const suffix=/^(by|before|until)$/i.test(m[1]||'')?'까지':(/^around$/i.test(m[1]||'')?'경':'');
  return {due,label:'한국 '+stamp+suffix};
}
// Only resolve a reference to the immediately preceding reset. Never carry
// a past completion, a deadline or an unrelated topic across the whole post.
function resetClause(parts,index) {
  let line=parts[index];
  const previous=parts[index-1]||'';
  const next=parts[index+1]||'';
  const explicit=/\breset(?:s|ting)?\b/i;
  const refersBack=/^(?:(?:tomorrow|tonight|later today)[, ]+)?(?:there(?:'s| is| will be) |we(?:'ll| will) (?:have|do) )?(?:another one|one more|a second one)\b/i;
  let implied=false;
  if (!explicit.test(line)) {
    if (!refersBack.test(line) || !explicit.test(previous) ||
        /[?]|\b(weekly|monthly|5.hour|regular|password|context|api|key|device|settings|referral|no|not|maybe|might|if|could|would|wish|hope|cancell?ed)\b/i.test(previous) ||
        /\b(release|update|model|feature|launch|event|video|ship|giveaway|sale|stream|post|announcement)\b/i.test(line)) return null;
    implied=true;
  }
  // A timing-only sentence can qualify the preceding promise. Keep this
  // short and anchored so that a product launch cannot supply a reset time.
  if (!/\b(?:pst|pdt|pt|utc)\b/i.test(line) &&
      /^(?:(?:it |this |that )?(?:(?:will |should )?land(?:s|ing)?|arrives?|starts?|rolls? out|is scheduled)(?: |$))?(?:(?:tomorrow|today)[, ]+)?(?:by|before|at|around|until) \d{1,2}(?::\d\d)?\s*(?:am|pm)\s*(?:pst|pdt|pt|utc)(?: (?:tomorrow|today))?$/i.test(next)) {
    line+='. '+next;
  }
  return {line,implied};
}
function xNotice(post,now,fromX=true) {
  const {id,text,at}=post;
  const age=now-at;
  if(age< -300000 || age>=48*HOUR) return null;
  const clean=text.replace(/https?:\/\/\S+/g,' ').replace(/@\w+/g,' ').replace(/’/g,"'");
  const parts=clean.split(/[.!\n]+/).map(s=>s.trim()).filter(Boolean);
  for (let index=0;index<parts.length;index++) {
    const candidate=resetClause(parts,index);
    if (!candidate) continue;
    const {line,implied}=candidate;
    if (/\?|\b(how about|let's say|maybe|might|would|could|wish|if|hope|no|not|won't|can't|cancelled|canceled|yesterday|already|have reset|has reset|was reset|been reset|just reset|reset is done|done|completed|finished|password|context|referral|redeem|api|every week|regular|usual|your (?:next |weekly )?reset)\b/i.test(line)) continue;
    if (/\b(weekly|5.hour|monthly)\b/i.test(line) && !/\b(all|everyone|extra|bonus|one.time|global|banked)\b/i.test(line)) continue;
    const deadline=pacificDeadline(line,at);
    if (deadline && deadline.due<=now) continue;
    const scheduled=/\b(tomorrow|tonight|later today|next (?:week|two days|few days|monday|tuesday|wednesday|thursday|friday|saturday|sunday)|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))\b/i.test(line);
    if (!deadline && !scheduled && !/\b(will|we'll|i'll|going to|planned for|scheduled|announced for|coming|incoming|upcoming|rolling out|about to|landing|in (?:the next |a few |\d+ )(?:minutes?|hours?))\b/i.test(line)) continue;
    // Only verified X posts can omit the product name in short promises.
    const promise=fromX && !/\b(device|settings|key|account|token|button|feature|game|server|never|don't|didn't)\b/i.test(line) &&
      ((deadline || scheduled) && /\b(?:ship|deliver|roll out|push|do) (?:a |the )?reset\b/i.test(line) ||
       /\b(?:we|i)(?:'ll| will| are going to|'re going to) reset again(?:$| (?:tomorrow|today|tonight|later|in|at|by|on|next)\b)/i.test(line));
    if (!implied && !promise && !/\b(usage|codex|quota|limits?|banked|allowance|global|extra|bonus|another|everyone|all paid|next reset|second reset|do a .*reset|reset(?:s)? (?:lands?|landing|coming|tomorrow|tonight|incoming|for all)|will be resets?|reset day|resetting (?:all|everyone))\b/i.test(line)) continue;
    const relative=line.match(/\bin (\d+) (minute|hour)s?\b/i);
    const ttl=relative?Math.min(48*HOUR,Number(relative[1])*(/^hour/i.test(relative[2])?HOUR:60000)):(scheduled?24:2)*HOUR;
    const timing=deadline || (fromX && !relative && /\btomorrow\b/i.test(line) ? tomorrowWindow(at) : null);
    const expires=timing?timing.due:at+ttl;
    if (now>=expires) continue;
    const starts=fromX && /\btomorrow\b/i.test(line)?tomorrowWindow(at).start:at;
    return {id,at,starts,expires,banked:/\bbanked|bankable|reset credit\b/i.test(line),
      evidence:(fromX && text.length<=150 ? text : line).replace(/\s+/g,' ').trim().slice(0,300),
      quote:((timing?timing.label+' · ':'')+line.replace(/\s+/g,' ')).slice(0,300)};
  }
  return null;
}
function xNotices(posts,now) {
  const results=[];
  for(const post of posts.slice().sort((a,b)=>b.at-a.at)){
    const item=xNotice(post,now);
    if(item) results.push(item);
    if (/\b(reset (?:is |has )?(?:done|landed|completed|propagated|cancelled)|(?:limits|usage) (?:have been |are |were )?reset|(?:fully|mostly) propagated|just reset (?:the |all )?(?:usage|limits))\b/i.test(post.text)) break;
  }
  return results;
}
// Only weekly account observations, in epoch seconds. The display time is
// the first stable observation, not a prediction of the server's reset time.
function quotaResets(samples,current) {
  const events=[];
  let previous, pending;
  for(const s of (current?samples.concat([current]):samples)) {
    if(!s || (s.windowDurationMins!=null && s.windowDurationMins!==10080) ||
       ![s.at,s.resetsAt,s.usedPercent].every(Number.isFinite) ||
       s.usedPercent<0 || s.usedPercent>100 || s.resetsAt<=s.at ||
       (previous && s.at<=previous.at)) continue;
    if(pending) {
      // A stale replica can return the old quota again just after a reset.
      if(s.resetsAt<=pending.oldEnd+120 || s.at-pending.at>3600) pending=null;
      else if(s.at-pending.at>=120) {
        events.push({at:Math.floor(pending.at*1000),before:pending.before,after:pending.after});
        pending=null;
      }
    }
    if(!pending && previous && s.at-previous.at<=86400 &&
       previous.resetsAt>s.at+120 && s.resetsAt>previous.resetsAt+120 &&
       s.resetsAt-604800>=previous.at-900 && s.resetsAt-604800<=s.at+120 &&
       s.usedPercent<previous.usedPercent && (s.usedPercent===0 ||
         (s.usedPercent<=5 && s.usedPercent*2<=previous.usedPercent)) &&
       (!events.length || s.at*1000-events[events.length-1].at>3600000)) {
      pending={at:s.at,oldEnd:previous.resetsAt,before:previous.usedPercent,after:s.usedPercent};
    }
    previous=s;
  }
  return events.slice(-30).reverse();
}
if(typeof module!=='undefined') module.exports={xCandidates,verifiedPost,xNotices,xNotice,quotaResets};
