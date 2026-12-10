'use strict';
const fs=require('node:fs');
const path=require('node:path');
const {spawnSync}=require('node:child_process');

function resolveCodexExecutable({env=process.env,root=__dirname,run=spawnSync}={}) {
  const exists=p=>typeof p==='string' && (()=>{try{return fs.statSync(p).isFile();}catch{return false;}})();
  let hints={};
  try{hints=JSON.parse(fs.readFileSync(path.join(root,'autostart-paths.json'),'utf8').replace(/^\uFEFF/,''));}catch{}
  const bins=[];
  if(env.LOCALAPPDATA)bins.push(path.join(env.LOCALAPPDATA,'OpenAI','Codex','bin'));
  // The saved executable can disappear, while its stable bin parent still exists.
  if(typeof hints.codex==='string') {
    const cachedBin=path.dirname(path.dirname(hints.codex));
    if(path.basename(cachedBin).toLowerCase()==='bin' && path.basename(path.dirname(cachedBin)).toLowerCase()==='codex')bins.push(cachedBin);
  }
  // Desktop updates replace these hash-named directories. Resolve them afresh on every reconnect.
  for(const bin of new Set(bins)) {
    try {
      const installed=fs.readdirSync(bin,{withFileTypes:true}).filter(d=>d.isDirectory())
        .map(d=>path.join(bin,d.name,'codex.exe')).filter(exists)
        .map(file=>({file,modified:fs.statSync(file).mtimeMs}))
        .sort((a,b)=>b.modified-a.modified || a.file.localeCompare(b.file));
      if(installed.length)return installed[0].file;
    }catch{}
  }
  try {
    const found=run('where.exe',['codex.exe'],{encoding:'utf8',windowsHide:true,env,timeout:5000});
    const candidate=(found.stdout||'').split(/\r?\n/).map(p=>p.trim()).find(exists);
    if(candidate)return candidate;
  }catch{}
  if(exists(hints.codex))return hints.codex;
  return null;
}
module.exports={resolveCodexExecutable};
