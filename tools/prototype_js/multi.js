'use strict';
// 多箱子回声推箱子原型。规则沿用 echo_gen.js：当前先动、回声后动；两人可重叠；
// 箱子不能进任何一人所在格；不能连推；失败输入占一拍；回声录的是输入；录制满 L 拍后回声停住。
// 新增：多箱多目标（箱子数 = 目标数），每拍结束时所有目标都有箱子即通关。
const ACTIONS=['W','U','D','L','R'],DELTAS=[[0,0],[0,-1],[0,1],[-1,0],[1,0]];

function parse(map){
  const h=map.length,w=map[0].length,cells=[],lookup=new Map(),boxes=[],goals=[];let start=-1;
  map.forEach((r,y)=>[...r].forEach((c,x)=>{if(c==='#')return;const i=cells.length;cells.push([x,y]);lookup.set(x+','+y,i);
    if('P+'.includes(c))start=i;if('B*'.includes(c))boxes.push(i);if('G*+'.includes(c))goals.push(i);}));
  const next=cells.map(([x,y])=>DELTAS.map(([dx,dy],a)=>a===0?-1:(lookup.get((x+dx)+','+(y+dy))??-1)));
  const goalMask=new Uint8Array(cells.length);goals.forEach(g=>goalMask[g]=1);
  // 死格：从目标反向"拉"能到达的格子才是活格（推一次仍需人站后面、前面空）
  const live=new Uint8Array(cells.length),q=[...goals];goals.forEach(g=>live[g]=1);
  for(let k=0;k<q.length;k++){const c=q[k];for(let a=1;a<5;a++){const prev=next[c][opp(a)],behind=prev>=0?next[prev][opp(a)]:-1;if(prev>=0&&behind>=0&&!live[prev]){live[prev]=1;q.push(prev);}}}
  return{map,w,h,cells,next,n:cells.length,start,boxes:boxes.sort((a,b)=>a-b),goals,goalMask,live};
}
function opp(a){return a===1?2:a===2?1:a===3?4:3;}

// boxes: 排好序的数组；返回 [新位置, 新箱子数组, 是否推动]
function step(L,p,boxes,a,other){
  if(a===0)return[p,boxes,false];const q=L.next[p][a];if(q<0)return[p,boxes,false];
  const bi=boxes.indexOf(q);if(bi<0)return[q,boxes,false];
  const r=L.next[q][a];if(r<0||r===other||boxes.includes(r)||!L.live[r])return[p,boxes,false];
  const nb=boxes.slice();nb[bi]=r;nb.sort((x,y)=>x-y);return[q,nb,true];
}
// 注意：推到死格这里当成"推不动"——只是求解器剪枝，游戏里是允许推的（推进去就卡死）。
// 求解器里等价：进入死格的状态必然无解，直接不生成。
const won=(L,b)=>b.every(c=>L.goalMask[c]);
const key=(L,parts)=>parts.join(',');

function solveSolo(L,maxStates=2e6){
  const seen=new Set(),q=[[L.start,L.boxes]];seen.add(key(L,[L.start,...L.boxes]));
  for(let k=0;k<q.length;k++){const[p,b]=q[k];if(won(L,b))return{solvable:true,states:q.length,complete:true};
    for(let a=1;a<5;a++){const[np,nb]=step(L,p,b,a,-1);const s=key(L,[np,...nb]);if(!seen.has(s)){seen.add(s);q.push([np,nb]);if(q.length>maxStates)return{solvable:false,complete:false,states:q.length};}}}
  return{solvable:false,complete:true,states:q.length};
}

// 状态 (p,g,boxes,t)；BFS 求最少拍数。记录每拍是否双推、谁推了，用于质量统计。
function solveEcho(L,{tape=8,maxStates=3e6}={}){
  const start=[L.start,L.start,L.boxes,0],sk=s=>s[0]+'|'+s[1]+'|'+s[2].join(',')+'|'+s[3];
  const parent=new Map([[sk(start),null]]),q=[start];
  for(let k=0;k<q.length;k++){
    const s=q[k],[p,g,b,t]=s;
    if(won(L,b)){const cur=[],past=[];let c=sk(s);while(parent.get(c)){const[pk,a,e]=parent.get(c);cur.push(ACTIONS[a]);past.push(ACTIONS[e]);c=pk;}
      return{found:true,complete:true,states:q.length,current:cur.reverse().join(''),past:past.reverse().slice(0,tape).join('').replace(/W+$/,''),beats:cur.length};}
    const frozen=t>=tape,nt=Math.min(t+1,tape);
    for(let a=0;a<5;a++){const[np,nb,push]=step(L,p,b,a,g);if(a&&!push&&np===p)continue;
      for(let e=0;e<(frozen?1:5);e++){const[ng,fb,gp]=step(L,g,nb,e,np);if(e&&!gp&&ng===g)continue;
        const ns=[np,ng,fb,nt],kk=sk(ns);if(parent.has(kk))continue;parent.set(kk,[sk(s),a,e]);q.push(ns);
        if(q.length>maxStates)return{found:false,complete:false,states:q.length};}}
  }
  return{found:false,complete:true,states:q.length};
}

// 回放并统计：各自推了几次、双推拍数、"合作事件"次数（推动者切换，同拍双推算 1 次）
function replay(L,sol){
  let p=L.start,g=L.start,b=L.boxes,owner=0,events=0,curPush=0,echoPush=0,dbl=0;
  for(let i=0;i<sol.current.length;i++){const a=ACTIONS.indexOf(sol.current[i]),e=ACTIONS.indexOf(sol.past[i]||'W');
    let x,y;[p,b,x]=step(L,p,b,a,g);[g,b,y]=step(L,g,b,e,p);
    if(x)curPush++;if(y)echoPush++;
    if(x&&y){dbl++;if(owner)events++;owner=2;}else if(x){if(owner===2)events++;owner=1;}else if(y){if(owner===1)events++;owner=2;}}
  return{won:won(L,b),events,curPush,echoPush,dbl};
}

function rng(seed){let s=seed>>>0;return()=>{s=(s+0x6D2B79F5)>>>0;let t=s;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return((t^(t>>>14))>>>0)/4294967296;};}

function candidate(rand,iw,ih,nBoxes){
  const W=iw+2,H=ih+2,rows=Array.from({length:H},()=>Array(W).fill('#')),floor=[];
  const dens=.55+rand()*.25;
  for(let y=1;y<=ih;y++)for(let x=1;x<=iw;x++)if(rand()<dens){rows[y][x]='.';floor.push([x,y]);}
  if(floor.length<nBoxes*2+4)return null;
  const pick=()=>floor.splice(Math.floor(rand()*floor.length),1)[0];
  const P=pick();rows[P[1]][P[0]]='P';
  for(let i=0;i<nBoxes;i++){const c=pick();rows[c[1]][c[0]]='B';}
  for(let i=0;i<nBoxes;i++){const c=pick();rows[c[1]][c[0]]='G';}
  const L=parse(rows.map(r=>r.join('')));
  // 连通
  const seen=new Set([L.start]),q=[L.start];for(let k=0;k<q.length;k++)for(let a=1;a<5;a++){const j=L.next[q[k]][a];if(j>=0&&!seen.has(j)){seen.add(j);q.push(j);}}
  if(seen.size!==L.n)return null;
  if(L.boxes.some(c=>!L.live[c]))return null;
  return L;
}

module.exports={parse,step,solveSolo,solveEcho,replay};
if(require.main===module){
  const args=Object.fromEntries(process.argv.slice(2).map(s=>s.split('=')));
  const iw=+args.w||5,ih=+args.h||5,nb=+args.boxes||2,tape=+args.tape||8,want=+args.count||5,seed=+args.seed||1,maxAttempts=+args.attempts||5000;
  const rand=rng(seed),st={attempts:0,solo:0,unsolved:0,inconclusive:0,boring:0,ok:0},kept=[],sizes=[];const t0=Date.now();
  while(st.attempts<maxAttempts&&kept.length<want){st.attempts++;const L=candidate(rand,iw,ih,nb);if(!L)continue;
    const so=solveSolo(L);if(so.solvable||!so.complete){st.solo++;continue;}
    const t1=Date.now();const r=solveEcho(L,{tape});sizes.push([r.states,Date.now()-t1]);
    if(!r.found){st[r.complete?'unsolved':'inconclusive']++;continue;}
    const rp=replay(L,r);if(!rp.won)throw new Error('replay mismatch');
    if(rp.echoPush<2||rp.curPush<2||rp.events<2){st.boring++;continue;}
    st.ok++;kept.push({map:L.map,...r,...rp});}
  sizes.sort((a,b)=>a[0]-b[0]);const pct=f=>sizes.length?sizes[Math.min(sizes.length-1,Math.floor(sizes.length*f))]:null;
  console.log(JSON.stringify({iw,ih,nb,tape,ms:Date.now()-t0,st,echoSearches:sizes.length,'状态数中位/90%/最大':[pct(.5),pct(.9),sizes.at(-1)]}));
  for(const k of kept)console.log(k.map.join('\n')+`\n拍数 ${k.beats} 当前 ${k.current} 回声 ${k.past} 推动 当前${k.curPush}/回声${k.echoPush} 合作 ${k.events} 双推 ${k.dbl} 状态 ${k.states}\n`);
}
