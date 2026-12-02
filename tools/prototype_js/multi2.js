'use strict';
// 回声推箱子原型 v2：多箱子 + 坑 + 压力板/闸门。
// 字符：# 墙  . 地板  P 玩家  B 箱子  G 目标  * 箱在目标  + 人在目标
//       O 坑（箱子推入后填平、箱子消失；人不能进未填的坑）
//       a b 压力板（颜色 a/b）  A B? —— 闸门用 1 2 表示：1 对应 a，2 对应 b
// 规则：每拍 当前先动 → 重算闸门 → 回声动 → 重算闸门；每拍结束判通关。
//       闸门：同色所有板都被（人/回声/箱子）压住 → 开；本来开着且门格上有东西 → 保持开。
//       关着的门对人和箱子都是墙。两人可重叠；箱子不能进任何一人所在格；不能连推。
const ACTIONS=['W','U','D','L','R'],DELTAS=[[0,0],[0,-1],[0,1],[-1,0],[1,0]];
const opp=a=>[0,2,1,4,3][a];

function parse(map){
  const cells=[],lookup=new Map(),boxes=[],goals=[],pits=[],plates={},gates={};let start=-1;
  map.forEach((r,y)=>[...r].forEach((c,x)=>{if(c==='#')return;const i=cells.length;cells.push([x,y]);lookup.set(x+','+y,i);
    if('P+'.includes(c))start=i;if('B*'.includes(c))boxes.push(i);if('G*+'.includes(c))goals.push(i);
    if(c==='O')pits.push(i);if('ab'.includes(c))(plates[c]??=[]).push(i);if('12'.includes(c))(gates['ab'[+c-1]]??=[]).push(i);}));
  const n=cells.length,next=cells.map(([x,y])=>DELTAS.map(([dx,dy],a)=>a===0?-1:(lookup.get((x+dx)+','+(y+dy))??-1)));
  const goalMask=new Uint8Array(n);goals.forEach(g=>goalMask[g]=1);
  const pitIndex=new Int8Array(n).fill(-1);pits.forEach((c,i)=>pitIndex[c]=i);
  const colors=Object.keys(gates).sort(),gateList=[];colors.forEach((col,ci)=>gates[col].forEach(c=>gateList.push([c,ci])));
  const gateIndex=new Int8Array(n).fill(-1);gateList.forEach(([c],i)=>gateIndex[c]=i);
  // 活格（乐观：门和坑都当地板）——箱子在死格上就永远到不了目标
  const live=new Uint8Array(n),q=[...goals];goals.forEach(g=>live[g]=1);
  for(let k=0;k<q.length;k++){const c=q[k];for(let a=1;a<5;a++){const prev=next[c][opp(a)],behind=prev>=0?next[prev][opp(a)]:-1;if(prev>=0&&behind>=0&&!live[prev]){live[prev]=1;q.push(prev);}}}
  const L={map,cells,next,n,start,boxes:boxes.sort((a,b)=>a-b),goals,goalMask,pits,pitIndex,plates,colors,gateList,gateIndex,live};
  L.initGates=recompute(L,start,start,L.boxes,0);
  return L;
}

// 闸门位 = 每道门是否开着
function recompute(L,p,g,boxes,gateBits){
  let out=0;
  const occ=c=>c===p||c===g||boxes.includes(c);
  const pressed=L.colors.map(col=>(L.plates[col]||[]).length>0&&L.plates[col].every(occ));
  L.gateList.forEach(([c,ci],i)=>{const wasOpen=(gateBits>>i)&1;if(pressed[ci]||(wasOpen&&occ(c)))out|=1<<i;});
  return out;
}
const closedGate=(L,c,gb)=>L.gateIndex[c]>=0&&!((gb>>L.gateIndex[c])&1);
const openPit=(L,c,pm)=>L.pitIndex[c]>=0&&!((pm>>L.pitIndex[c])&1);

// 单个人走一步。返回 [人, 箱子, 坑位, 是否推动]
function move(L,p,boxes,pm,gb,a,other){
  if(a===0)return[p,boxes,pm,false];
  const q=L.next[p][a];if(q<0||closedGate(L,q,gb)||openPit(L,q,pm))return[p,boxes,pm,false];
  const bi=boxes.indexOf(q);if(bi<0)return[q,boxes,pm,false];
  const r=L.next[q][a];if(r<0||r===other||closedGate(L,r,gb)||boxes.includes(r))return[p,boxes,pm,false];
  const nb=boxes.slice();
  if(openPit(L,r,pm)){nb.splice(bi,1);return[q,nb,pm|(1<<L.pitIndex[r]),true];}
  nb[bi]=r;nb.sort((x,y)=>x-y);return[q,nb,pm,true];
}

// 一拍：当前先动 → 重算闸门 → 回声动 → 重算闸门
function beat(L,s,a,e){
  let[p,g,b,pm,gb]=s,push,gp;
  [p,b,pm,push]=move(L,p,b,pm,gb,a,g);gb=recompute(L,p,g,b,gb);
  [g,b,pm,gp]=move(L,g,b,pm,gb,e,p);gb=recompute(L,p,g,b,gb);
  return[[p,g,b,pm,gb],push,gp];
}
const won=(L,b)=>L.goals.every(c=>b.includes(c));
const hopeless=(L,b)=>b.filter(c=>L.live[c]).length<L.goals.length;

function solveSolo(L,maxStates=3e6){
  // 单人 = 回声全程不动
  const s0=[L.start,-1,L.boxes,0,L.initGates],k=s=>s[0]+'|'+s[2]+'|'+s[3]+'|'+s[4],seen=new Set([k(s0)]),q=[s0];
  for(let i=0;i<q.length;i++){const s=q[i];if(won(L,s[2]))return{solvable:true,complete:true,states:q.length};
    for(let a=1;a<5;a++){const[ns]=beat(L,s,a,0);if(hopeless(L,ns[2]))continue;const kk=k(ns);if(!seen.has(kk)){seen.add(kk);q.push(ns);if(q.length>maxStates)return{solvable:false,complete:false,states:q.length};}}}
  return{solvable:false,complete:true,states:q.length};
}

function solveEcho(L,{tape=8,maxStates=3e6}={}){
  const s0=[L.start,L.start,L.boxes,0,L.initGates,0],sk=s=>s.join('|');
  const parent=new Map([[sk(s0),null]]),q=[s0];
  for(let i=0;i<q.length;i++){
    const s=q[i];
    if(won(L,s[2])){const cur=[],past=[];let c=sk(s);while(parent.get(c)){const[pk,a,e]=parent.get(c);cur.push(ACTIONS[a]);past.push(ACTIONS[e]);c=pk;}
      return{found:true,complete:true,states:q.length,current:cur.reverse().join(''),past:past.reverse().slice(0,tape).join('').replace(/W+$/,''),beats:cur.length};}
    const t=s[5],frozen=t>=tape,nt=Math.min(t+1,tape);
    for(let a=0;a<5;a++)for(let e=0;e<(frozen?1:5);e++){
      const[ns]=beat(L,s,a,e);ns.push(nt);if(hopeless(L,ns[2]))continue;
      const kk=sk(ns);if(parent.has(kk))continue;parent.set(kk,[sk(s),a,e]);q.push(ns);
      if(q.length>maxStates)return{found:false,complete:false,states:q.length};}
  }
  return{found:false,complete:true,states:q.length};
}

function replay(L,sol){
  let s=[L.start,L.start,L.boxes,0,L.initGates],owner=0,events=0,cp=0,ep=0,dbl=0,gateUses=0;
  for(let i=0;i<sol.current.length;i++){const a=ACTIONS.indexOf(sol.current[i]),e=ACTIONS.indexOf(sol.past[i]||'W');
    const[ns,x,y]=beat(L,s,a,e);s=ns;if(x)cp++;if(y)ep++;
    if(x&&y){dbl++;if(owner)events++;owner=2;}else if(x){if(owner===2)events++;owner=1;}else if(y){if(owner===1)events++;owner=2;}
    if(L.gateList.some(([c])=>c===s[0]||c===s[1]||s[2].includes(c)))gateUses++;}
  return{won:won(L,s[2]),events,curPush:cp,echoPush:ep,dbl,gateUses};
}

module.exports={parse,move,beat,recompute,solveSolo,solveEcho,replay};

if(require.main===module){
  // 手工关：验证规则 + 测状态量
  const levels={
    '撑门':[
      '#########',
      '#P..a#..#',
      '#....1.G#',
      '#..B.#..#',
      '#########'],
    '填坑后过门':[
      '##########',
      '#P.B.O..G#',
      '#..#a##1.#',
      '#.B......#',
      '##########'],
    '双门双板':[
      '###########',
      '#P.a..#.G.#',
      '#..B..1...#',
      '#.b...#.B.#',
      '#..B..2.G.#',
      '###########'],
  };
  for(const[name,map]of Object.entries(levels)){
    const L=parse(map),t0=Date.now(),so=solveSolo(L),r=solveEcho(L,{tape:+process.argv[2]||10});
    const rp=r.found?replay(L,r):null;
    console.log(name,'单人可解',so.solvable,'单人状态',so.states,'| 回声',r.found?`拍数 ${r.beats} 当前 ${r.current} 回声 ${r.past}`:'无解','状态',r.states,'耗时',Date.now()-t0+'ms',rp?JSON.stringify(rp):'');
  }
}
