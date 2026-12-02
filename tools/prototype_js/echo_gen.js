'use strict';

// Coordinates include the solid outer wall. No dependencies; Node.js 18+.
const fs = require('node:fs');
const ACTIONS = ['W', 'U', 'D', 'L', 'R'];
const DELTAS = [[0,0], [0,-1], [0,1], [-1,0], [1,0]];

function parseLevel(map) {
  const height = map.length, width = map[0]?.length;
  if (!width || width > 6 || height > 6 || width < 3 || height < 3 || map.some(r => r.length !== width)) throw new Error('Map must be rectangular, 3..6 cells per side.');
  if (map.some((r,y) => [...r].some((c,x) => !'#.PBG'.includes(c) || ((x===0 || y===0 || x===width-1 || y===height-1) && c!=='#')))) throw new Error('Use # . P B G, with a solid outer wall.');
  const cells=[], lookup=new Map(), marks={P:[],B:[],G:[]};
  map.forEach((r,y) => [...r].forEach((c,x) => { if(c!=='#') { const i=cells.length;cells.push([x,y]);lookup.set(x+','+y,i);if(marks[c])marks[c].push(i); } }));
  if (Object.values(marks).some(a=>a.length!==1)) throw new Error('Exactly one P, one B, one G required.');
  const next=cells.map(([x,y],i)=>DELTAS.map(([dx,dy],a)=>a===0?i:(lookup.get((x+dx)+','+(y+dy))??-1)));
  const reached=new Set([0]), queue=[0];for(let k=0;k<queue.length;k++)for(const j of next[queue[k]])if(j>=0&&!reached.has(j)){reached.add(j);queue.push(j);}
  if(reached.size!==cells.length)throw new Error('Floor must be connected.');
  return {map,width,height,cells,next,n:cells.length,start:marks.P[0],box:marks.B[0],goal:marks.G[0]};
}

function step(level,p,b,a,other=-1) {
  const q=level.next[p][a];
  if(q<0 || a===0)return [p,b,false];
  if(q===b) { const r=level.next[b][a];if(r<0||r===other)return[p,b,false];return[q,r,true]; }
  return [q,b,false];
}

function solveSolo(level) {
  const {n,start,box,goal}=level, seen=new Uint8Array(n*n),q=[start+n*box];seen[q[0]]=1;
  for(let k=0;k<q.length;k++) { const key=q[k],p=key%n,b=Math.floor(key/n);if(b===goal)return{solvable:true,states:q.length};
    for(let a=1;a<5;a++){const[np,nb]=step(level,p,b,a),v=np+n*nb;if(!seen[v]){seen[v]=1;q.push(v);}}
  }
  return{solvable:false,states:q.length};
}

function solveCoop(level,{maxHandoffs=2,recordLimit=8,maxStates=500000}={}) {
  const {n,start,box,goal}=level, phases=recordLimit===null?1:recordLimit+1;
  const count=(maxHandoffs+1)*3*n*n*n*phases;
  const parent=new Int32Array(count);parent.fill(-2);
  const via=new Uint8Array(count),queue=[];
  const encode=(p,g,b,owner,sw,t)=>(((((sw*3+owner)*n+b)*n+g)*n+p)*phases+t);
  const decode=key=>{const t=key%phases;key=Math.floor(key/phases);const p=key%n;key=Math.floor(key/n);const g=key%n;key=Math.floor(key/n);const b=key%n;key=Math.floor(key/n);const owner=key%3,sw=Math.floor(key/3);return[p,g,b,owner,sw,t];};
  const root=encode(start,start,box,0,0,0);parent[root]=-1;queue.push(root);
  for(let k=0;k<queue.length;k++) {
    const key=queue[k],[p,g,b,owner,sw,t]=decode(key);
    if(b===goal) {
      const current=[],past=[];let cursor=key;
      while(parent[cursor]!==-1){const code=via[cursor];current.push(ACTIONS[Math.floor(code/5)]);past.push(ACTIONS[code%5]);cursor=parent[cursor];}
      current.reverse();past.reverse();
      const tape=(recordLimit===null?past:past.slice(0,recordLimit)).join('').replace(/W+$/,'');
      return{found:true,complete:true,states:queue.length,solution:{current:current.join(''),past:tape,beats:current.length,handoffs:sw}};
    }
    const frozen=recordLimit!==null&&t===recordLimit, nt=recordLimit===null?0:Math.min(t+1,recordLimit);
    for(let a=0;a<5;a++) {
      const[np,nb,push]=step(level,p,b,a,g);if(a&&np===p&&nb===b)continue;
      for(let c=0;c<(frozen?1:5);c++) {
        const[ng,fb,gpush]=step(level,g,nb,c,np);if(c&&ng===g&&fb===nb)continue;
        let no=owner,ns=sw;if(push){if(no&&no!==1)ns++;no=1;}if(gpush){if(no&&no!==2)ns++;no=2;}
        if(ns>maxHandoffs)continue;
        const v=encode(np,ng,fb,no,ns,nt);if(parent[v]!==-2)continue;
        if(queue.length>=maxStates)return{found:false,complete:false,states:queue.length};
        parent[v]=key;via[v]=a*5+c;queue.push(v);
      }
    }
  }
  return{found:false,complete:true,states:queue.length};
}

function replay(level,solution) {
  let p=level.start,g=level.start,b=level.box,owner=0,handoffs=0;const trace=[];
  for(let i=0;i<solution.current.length;i++) {
    const a=ACTIONS.indexOf(solution.current[i]),c=ACTIONS.indexOf(solution.past[i]||'W');
    if(a<0||c<0)throw new Error('Unknown action in solution.');
    let push,gpush;[p,b,push]=step(level,p,b,a,g);[g,b,gpush]=step(level,g,b,c,p);
    if(push){if(owner&&owner!==1)handoffs++;owner=1;}if(gpush){if(owner&&owner!==2)handoffs++;owner=2;}
    trace.push({beat:i+1,current:level.cells[p],past:level.cells[g],box:level.cells[b],currentPush:push,pastPush:gpush});
  }
  return{won:b===level.goal,handoffs,trace};
}

function rng(seed){let s=seed>>>0;return()=>{s=(s+0x6D2B79F5)>>>0;let t=s;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return((t^(t>>>14))>>>0)/4294967296;};}

function canonicalKey(map) {
  let grid=map.map(r=>[...r]);const keys=[];
  for(let i=0;i<4;i++) {
    keys.push(grid.map(r=>r.join('')).join('\n'));
    keys.push(grid.map(r=>r.slice().reverse().join('')).join('\n'));
    grid=grid[0].map((_,x)=>grid.map(r=>r[x]).reverse());
  }
  return keys.sort()[0];
}

function candidate(random,width,height) {
  const rows=Array.from({length:height},()=>Array(width).fill('#')),floor=[];
  const density=.48+random()*.30;
  for(let y=1;y<height-1;y++)for(let x=1;x<width-1;x++)if(random()<density){rows[y][x]='.';floor.push([x,y]);}
  if(floor.length<7||floor.length>14)return null;
  const neighbors=([x,y])=>DELTAS.slice(1).filter(([dx,dy])=>rows[y+dy]?.[x+dx]==='.').length;
  const leaves=floor.filter(c=>neighbors(c)===1);
  let edgeCount=floor.reduce((sum,c)=>sum+neighbors(c),0)/2;
  if(!leaves.length||edgeCount<floor.length)return null;
  const p=leaves[Math.floor(random()*leaves.length)],others=floor.filter(c=>c!==p);
  const b=others[Math.floor(random()*others.length)],goals=others.filter(c=>c!==b),g=goals[Math.floor(random()*goals.length)];
  rows[p[1]][p[0]]='P';rows[b[1]][b[0]]='B';rows[g[1]][g[0]]='G';
  try{return parseLevel(rows.map(r=>r.join('')));}catch{return null;}
}

function generate({seed=1,count=1,width=6,height=6,recordLimit=8,minHandoffs=2,maxAttempts=10000,maxStates=500000}={}) {
  for(const [key,value]of Object.entries({seed,count,width,height,recordLimit,minHandoffs,maxAttempts,maxStates}))if(!Number.isInteger(value))throw new Error(key+' must be an integer.');
  if(width<5||width>6||height<5||height>6||count<1||count>100||recordLimit<1||recordLimit>16||minHandoffs<1||minHandoffs>3||maxAttempts<1||maxStates<1)throw new Error('Invalid options: dimensions 5..6 (including walls), count 1..100, recording 1..16, handoffs 1..3, positive search budgets.');
  const random=rng(seed),levels=[],seen=new Set(),stats={attempts:0,structural:0,soloRejected:0,easyRejected:0,unsolved:0,inconclusive:0};
  while(stats.attempts<maxAttempts&&levels.length<count) {
    stats.attempts++;const level=candidate(random,width,height);if(!level)continue;
    const signature=canonicalKey(level.map);if(seen.has(signature))continue;seen.add(signature);stats.structural++;
    const solo=solveSolo(level);if(solo.solvable){stats.soloRejected++;continue;}
    let lower=null;
    if(minHandoffs>1) {
      lower=solveCoop(level,{maxHandoffs:minHandoffs-1,recordLimit:null,maxStates});
      if(!lower.complete){stats.inconclusive++;continue;}if(lower.found){stats.easyRejected++;continue;}
    }
    const solved=solveCoop(level,{maxHandoffs:minHandoffs,recordLimit,maxStates});
    if(!solved.found){stats[solved.complete?'unsolved':'inconclusive']++;continue;}
    const checked=replay(level,solved.solution);if(!checked.won||checked.handoffs<minHandoffs)throw new Error('Internal replay verification failed.');
    levels.push({id:levels.length+1,map:level.map,solution:solved.solution,verification:{singlePlayerSolvable:false,singlePlayerStates:solo.states,minHandoffs,lowerHandoffSearchStates:lower?.states??null,solutionSearchStates:solved.states,recordingLength:solved.solution.past.length,replayVerified:true},trace:checked.trace});
  }
  return{schemaVersion:1,options:{seed,count,width,height,recordLimit,minHandoffs,maxAttempts,maxStates},rules:{actors:2,boxes:1,order:'current-then-past',overlapPlayers:true,boxMayEnterPlayer:false,failedInputConsumesTurn:true,pastReplays:'inputs',pastStopsAfterTape:true,solidOuterWall:true},levels,stats,complete:levels.length===count};
}

module.exports={parseLevel,step,solveSolo,solveCoop,replay,generate};
if(require.main===module) {
  const opts={};let output;
  for(let i=2;i<process.argv.length;i+=2){const key=process.argv[i].replace(/^--/,'');const val=process.argv[i+1];if(val===undefined)throw new Error('Missing value for '+key);if(key==='output')output=val;else if(['seed','count','width','height','recordLimit','minHandoffs','maxAttempts','maxStates'].includes(key))opts[key]=Number(val);else throw new Error('Unknown option '+key);}
  const result=generate(opts),json=JSON.stringify(result,null,2)+'\n';
  if(output){fs.writeFileSync(output,json);console.log(JSON.stringify({output,generated:result.levels.length,complete:result.complete,stats:result.stats}));}else console.log(json);
  if(!result.complete)process.exitCode=2;
}
