'use strict';
// 用 multi2.js（多箱+坑+闸门）给 GDScript 生成对照数据：单人是否可解、回声最少拍数。
const fs=require('fs'),M=require('./multi2.js');
const toXsb=r=>[...r].map(c=>({'P':'@','B':'$','G':'.','.':'-','O':'^','1':'A','2':'B','#':'#','a':'a','b':'b','*':'*','+':'+'}[c])).join('');
const out=[];
function add(map,tape,tag){const L=M.parse(map),so=M.solveSolo(L),r=M.solveEcho(L,{tape,maxStates:2e6});
  if(!r.complete)return;out.push({tag,rows:map.map(toXsb),echoes:1,tape,solo:so.solvable,echo_beats:r.found?r.beats:-1,solo_states:so.states,echo_states:r.states});}
for(const f of ['out.json','out30.json']){const p='./data/'+f;
  if(fs.existsSync(p))for(const l of require(p).levels)add(l.map,8,'single-'+f);}
// 随机地图：不过滤，单人可解/不可解/回声无解都要有，覆盖面更大
function rng(seed){let s=seed>>>0;return()=>{s=(s+0x6D2B79F5)>>>0;let t=s;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return((t^(t>>>14))>>>0)/4294967296;};}
const rand=rng(99);
function randMap(iw,ih,nb,pits,gate){for(let tries=0;tries<1000;tries++){const rows=Array.from({length:ih+2},()=>Array(iw+2).fill('#')),fl=[];
  for(let y=1;y<=ih;y++)for(let x=1;x<=iw;x++)if(rand()<.75){rows[y][x]='.';fl.push([x,y]);}
  const need=1+nb*2+pits+(gate?2:0);if(fl.length<need+2)continue;
  const take=ch=>{const i=Math.floor(rand()*fl.length);const[x,y]=fl.splice(i,1)[0];rows[y][x]=ch;};
  take('P');for(let i=0;i<nb+pits;i++)take('B');for(let i=0;i<nb;i++)take('G');for(let i=0;i<pits;i++)take('O');if(gate){take('a');take('1');}
  return rows.map(r=>r.join(''));}}
const specs=[[4,4,1,0,0],[4,4,2,0,0],[5,4,2,1,0],[5,4,1,0,1],[5,5,2,1,1],[4,4,2,0,1],[5,4,2,0,1]];
for(let i=0;i<70;i++){const s=specs[i%specs.length];const m=randMap(...s);if(m)add(m,6+(i%4)*2,'random-'+s.join('x'));}
fs.writeFileSync('../../tests/fixtures/js_reference.json',JSON.stringify(out,null,1));
const c={n:out.length,solo:out.filter(o=>o.solo).length,echoOnly:out.filter(o=>!o.solo&&o.echo_beats>0).length,none:out.filter(o=>o.echo_beats<0).length};console.log(c);
