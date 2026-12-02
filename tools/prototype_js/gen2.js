'use strict';
const M=require('./multi2.js');
function rng(seed){let s=seed>>>0;return()=>{s=(s+0x6D2B79F5)>>>0;let t=s;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return((t^(t>>>14))>>>0)/4294967296;};}
const D=[[0,-1],[0,1],[-1,0],[1,0]];
function connected(rows,skip){const fl=[];rows.forEach((r,y)=>r.forEach((c,x)=>{if(c!=='#'&&!(skip&&skip[0]===x&&skip[1]===y))fl.push(x+','+y);}));
  if(!fl.length)return true;const set=new Set(fl),seen=new Set([fl[0]]),q=[fl[0]];
  for(let k=0;k<q.length;k++){const[x,y]=q[k].split(',').map(Number);for(const[dx,dy]of D){const s=(x+dx)+','+(y+dy);if(set.has(s)&&!seen.has(s)){seen.add(s);q.push(s);}}}return seen.size===set.size;}
// mode: box | pit | gate | mix
function candidate(rand,iw,ih,nb,mode){
  const rows=Array.from({length:ih+2},()=>Array(iw+2).fill('#'));const floor=[];
  const dens=.6+rand()*.25;for(let y=1;y<=ih;y++)for(let x=1;x<=iw;x++)if(rand()<dens){rows[y][x]='.';floor.push([x,y]);}
  if(!connected(rows)||floor.length<nb*2+6)return null;
  const take=pred=>{const c=floor.filter(pred||(()=>true));if(!c.length)return null;const v=c[Math.floor(rand()*c.length)];floor.splice(floor.indexOf(v),1);return v;};
  const put=(c,ch)=>{if(!c)return false;rows[c[1]][c[0]]=ch;return true;};
  if(mode==='gate'||mode==='mix'){ // 门放在割点上
    const cut=take(c=>!connected(rows,c));if(!cut)return null;put(cut,'1');if(!put(take(),'a'))return null;}
  let extra=0;if(mode==='pit'||mode==='mix'){const k=1+Math.floor(rand()*2);for(let i=0;i<k;i++)if(!put(take(),'O'))return null;extra=k;}
  if(!put(take(),'P'))return null;
  for(let i=0;i<nb+extra;i++)if(!put(take(),'B'))return null;
  for(let i=0;i<nb;i++)if(!put(take(),'G'))return null;
  const L=M.parse(rows.map(r=>r.join('')));if(L.boxes.filter(c=>L.live[c]).length<L.goals.length)return null;return L;}
const a=Object.fromEntries(process.argv.slice(2).map(s=>s.split('=')));
const iw=+a.w||5,ih=+a.h||5,nb=+a.boxes||2,tape=+a.tape||10,mode=a.mode||'mix',want=+a.count||5,att=+a.attempts||3000;
const rand=rng(+a.seed||3),st={attempts:0,solo:0,unsolved:0,inconclusive:0,unused:0,ok:0},sz=[],kept=[];const t0=Date.now();
while(st.attempts<att&&kept.length<want){st.attempts++;const L=candidate(rand,iw,ih,nb,mode);if(!L)continue;
  const so=M.solveSolo(L);if(so.solvable||!so.complete){st.solo++;continue;}
  const t1=Date.now(),r=M.solveEcho(L,{tape,maxStates:1.5e6});sz.push([r.states,Date.now()-t1]);
  if(!r.found){st[r.complete?'unsolved':'inconclusive']++;continue;}
  const rp=M.replay(L,r);if(!rp.won)throw new Error('replay');
  // 机关必须用上：有门就要有人或箱子经过门；有坑就要填过坑
  const usesGate=!L.gateList.length||rp.gateUses>0,usesPit=!L.pits.length||L.map.join('').split('O').length-1>0&&rp.curPush+rp.echoPush>0;
  if(!usesGate||rp.events<1){st.unused++;continue;}
  st.ok++;kept.push({map:L.map,r,rp});}
sz.sort((x,y)=>x[0]-y[0]);const p=f=>sz.length?sz[Math.min(sz.length-1,Math.floor(sz.length*f))]:null;
console.log(JSON.stringify({mode,iw,ih,nb,tape,ms:Date.now()-t0,st,'状态[数,ms] 中位/90%/最大':[p(.5),p(.9),sz.at(-1)]}));
if(a.show)for(const k of kept)console.log(k.map.join('\n'),`\n拍 ${k.r.beats} 当前 ${k.r.current} 回声 ${k.r.past}`,JSON.stringify(k.rp),'\n');
