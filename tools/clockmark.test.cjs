'use strict';
const fs = require('node:fs');
const assert = require('node:assert/strict');
const { test } = require('node:test');
const C = new Function(fs.readFileSync(require('node:path').join(__dirname,'..','preview','ClockMark.html'),'utf8').split('<script>')[1].split('function clockPDF(')[0]+'\nreturn C')();
const mon = '2026-12-21';
const shift = (overrides={}) => ({
  id:C.id(), day:mon, start:480, end:990, pause:30, rate:2500, job:'Dock', ...overrides
});
const from = (...shifts) => ({...C.blank(),shifts});
const paid = review => C.span(review.x)-review.x.pause;
const stamp = (day,h,m,s=0) => {
  const [y,mo,d] = day.split('-').map(Number);
  return new Date(y,mo-1,d,h,m,s).getTime();
};
const withZone = (zone,fn) => {
  const original = process.env.TZ;
  process.env.TZ = zone;
  try { fn() } finally {
    if (original === undefined) delete process.env.TZ;
    else process.env.TZ = original;
  }
};

test('civil week starts, leap day and year boundary',()=>{
  assert.equal(C.weekStart('2026-12-27'),mon);
  assert.equal(C.weekStart(mon,true),'2026-12-20');
  assert.equal(C.weekStart('2027-01-01'),'2026-12-28');
  assert.equal(C.add('2028-02-28',1),'2028-02-29');
  assert.equal(C.add('2026-12-31',1),'2027-01-01');
  assert.equal(C.minutes('00:00'),0);
  assert.equal(C.minutes('23:59'),1439);
  assert.equal(C.time(1439),'23:59');
  for (const bad of ['1:30','24:00','12:60','-1:00']) assert.equal(C.minutes(bad),-1);
});

test('rates, gross inputs, integer cents, limits and rounding',()=>{
  assert.equal(C.parse('12,5'),1250);
  assert.equal(C.parse(' 12.05 '),1205);
  assert.equal(C.parse('0'),null);
  assert.equal(C.parse('0',true),0);
  assert.equal(C.parse('999999999,99',true),99999999999);
  assert.equal(C.parse('9999.99'),999999);
  assert.equal(C.parse('10000.00'),null);
  for(const bad of ['12.345','-1','10.2.3','0x10','','1e3','1000000000']) {
    assert.equal(C.parse(bad,true),null);
  }
  assert.equal(C.amount(123456),'1234,56');
  const b = from(shift({start:0,end:1,pause:0,rate:33}));
  assert.equal(C.calc(b,mon).gross,1);
});

test('USD presentation formats cents once, including a shortfall',()=>{
  const digits = n=>C.money(n).replace(/[^\d,-]/g,'');
  assert.equal(digits(133000),'1330');
  assert.equal(digits(128050),'1280,50');
  assert.equal(digits(-250),'-2,50');
  assert.equal(C.plus(700), '+'+C.money(700));
});

test('sample week, shared cap, double time, overtime off',()=>{
  const b=C.example(mon), w=C.calc(b,mon);
  assert.deepEqual([w.first,w.last,w.rows.length],[mon,'2026-12-27',5]);
  assert.deepEqual([w.paid,w.regular,w.ot,w.breaks,w.gross],[2700,2400,300,150,133000]);
  assert.equal(w.rows.at(-1).cents,32200);
  b.rules.double=true;
  assert.equal(C.calc(b,mon).gross,140000);
  b.rules.mode='off';
  assert.equal(C.calc(b,mon).gross,126000);
  assert.equal(C.calc(b,mon).ot,0);
});

test('filter is after overtime pricing; independent jobs change the cap',()=>{
  const b=C.example(mon);
  const a=C.calc(b,mon,'Ana depo'), count=C.calc(b,mon,'Sayım');
  assert.deepEqual([a.paid,a.ot,a.gross],[2160,0,100800]);
  assert.deepEqual([count.paid,count.regular,count.ot,count.gross],[540,240,300,32200]);
  assert.equal(a.gross+count.gross,C.calc(b,mon).gross);
  assert.deepEqual(count.jobs,['Ana depo','Sayım']);
  b.rules.separate=true;
  assert.equal(C.calc(b,mon).gross,126000);
  assert.equal(C.calc(b,mon,'Sayım').gross,25200);
  assert.equal(C.calc(b,mon,'Sayım').ot,0);
});

test('normalise spaces, case and unassigned jobs without merging all jobs',()=>{
  const b=from(shift({job:'  Dock  West '}),shift({job:'dock\tWEST',day:C.add(mon,1)}),shift({job:'  ',day:C.add(mon,2)}));
  Object.assign(b.rules,{weekly:10,separate:true});
  const w=C.calc(b,mon,'DOCK west ');
  assert.equal(w.jobs.length,2);
  assert.equal(w.paid,960);
  assert.equal(w.ot,360);
  assert.equal(C.calc(b,mon,'').paid,480);
  assert.equal(C.calc(b,mon).paid,1440);
  assert.notEqual(C.calc(b,mon).scope,C.calc(b,mon,'').scope);
  assert.equal(C.calc(b,mon,'no match').gross,0);
  assert.equal(C.calc(b,mon,'dock west').scope,w.scope);
});

test('daily mixed rates price in chronological order and reset each day',()=>{
  const early=shift({start:420,end:780,pause:0,rate:1000});
  const late=shift({start:840,end:1080,pause:0,rate:2400,job:'Other'});
  const next=shift({day:C.add(mon,1),start:540,end:660,pause:0,rate:1800});
  const b=from(late,next,early);
  b.rules.mode='day';
  const w=C.calc(b,mon);
  assert.deepEqual(w.rows.map(r=>r.ot),[0,120,0]);
  assert.equal(w.gross,21600);
  assert.equal(C.calc(b,mon,'Other').gross,12000);
  assert.equal(b.shifts[0],late);
  b.rules.separate=true;
  assert.equal(C.calc(b,mon).ot,0);
  assert.equal(C.calc(b,mon).gross,19200);
});

test('no payroll entry, zero gross, replacement, clear, invalid entries',()=>{
  const b=C.example(mon);
  const w=()=>C.calc(b,mon);
  assert.deepEqual([w().actual,w().diff,w().stale],[null,null,false]);
  C.record(b,w(),0);
  assert.deepEqual([w().actual,w().diff],[0,-133000]);
  C.record(b,w(),126000);
  assert.equal(w().diff,-7000);
  assert.equal(b.receipts.length,1);
  for (const bad of [-1,1.2,1e11,NaN,Infinity,'100']) assert.throws(()=>C.record(b,w(),bad));
  assert.equal(w().actual,126000);
  C.record(b,w(),null);
  assert.equal(w().actual,null);
  assert.equal(b.receipts.length,0);
});

test('pay comparison scoped by week and job; stale differences hidden until reconfirmed',()=>{
  const b=C.example(mon);
  C.record(b,C.calc(b,mon),133000);
  C.record(b,C.calc(b,mon,'ANA  DEPO'),101000);
  assert.equal(C.calc(b,mon,'Ana depo').diff,200);
  assert.equal(C.calc(b,mon,'Sayım').actual,null);
  assert.equal(C.calc(b,C.add(mon,7)).actual,null);
  b.rules.separate=true;
  const stale=C.calc(b,mon);
  assert.deepEqual([stale.actual,stale.stale,stale.diff],[133000,true,null]);
  assert.equal(C.calc(b,mon,'Ana depo').stale,false);
  C.record(b,stale,133000);
  assert.equal(C.calc(b,mon).diff,7000);
  C.record(b,C.calc(b,mon),null);
  assert.equal(C.calc(b,mon,'Ana depo').actual,101000);
});

test('new break can invalidate a gross comparison even if paid minutes stay fixed',()=>{
  const b=from(shift());
  C.record(b,C.calc(b,mon),20000);
  b.shifts[0].pause++;
  b.shifts[0].end++;
  assert.equal(C.calc(b,mon).gross,20000);
  assert.equal(C.calc(b,mon).stale,true);
});

test('22:00–07:00 with 30-minute break on Saturday earns 8h30m of extra time',()=>{
  const b=C.example(mon);
  const night=shift({day:C.add(mon,5),start:1320,end:420,rate:2800,job:'Sayım'});
  assert.equal(C.issue(night,b.shifts),'');
  b.shifts.push(night);
  const w=C.calc(b,mon);
  assert.deepEqual([w.paid,w.ot,w.breaks,w.gross],[3210,810,180,168700]);
  assert.deepEqual([w.rows.at(-1).paid,w.rows.at(-1).cents],[510,35700]);
});

test('overnight counted once at start date; half-open overlap across week boundary',()=>{
  const night=shift({day:C.add(mon,6),start:1320,end:420});
  const morning=shift({day:C.add(mon,7),start:419,end:540,pause:0});
  assert.ok(C.issue(morning,[night]));
  assert.ok(C.issue(night,[morning]));
  assert.equal(C.issue({...morning,start:420},[night]),'');
  assert.equal(C.issue(night,[night]),'');
  assert.equal(C.calc(from(night),mon).paid,510);
  assert.equal(C.calc(from(night),morning.day).paid,0);
});

test('bad dates, rates, bounds, zero length and breaks rejected',()=>{
  const invalid=[{day:'2026-02-29'},{day:'abc'},{day:'2026-04-31'},{start:990},{end:1440},{start:-1},{pause:-1},{pause:510},{pause:0.5},{rate:0},{rate:1000000}];
  for(const item of invalid) assert.ok(C.issue(shift(item)),JSON.stringify(item));
});

test('template preview skips conflicts, rebuilds full week, preserves ledger',()=>{
  const sat=shift({day:C.add(mon,5),rate:4000});
  const b=from(sat), template=shift();
  const result=C.batch(b,mon,template,[0,1,2,3,4,5]);
  assert.equal(result.ok.length,5);
  assert.equal(result.blocked.length,1);
  assert.equal(result.blocked[0].day,sat.day);
  assert.equal(result.after.gross,148000);
  assert.equal(result.after.rows.at(-1).ot,480);
  assert.deepEqual(b.shifts,[sat]);
  assert.equal(new Set(result.ok.map(r=>r.id)).size,5);
  assert(!result.ok.find(r=>r.id===template.id));
});

test('previous week preserves past pay, supports selective days and copies once',()=>{
  const b=C.example(mon), next=C.add(mon,7);
  b.jobs[0].rate=6000;
  const copied=C.batch(b,next,null,[0,1,2,3,4,5,6]);
  assert.equal(copied.ok.length,5);
  assert.equal(copied.after.gross,133000);
  assert.equal(copied.ok[0].rate,2800);
  assert.equal(copied.ok[4].end,90);
  assert.equal(C.batch(b,next,null,[4]).ok.length,1);
  assert.equal(C.batch(b,next,null,[]).ok.length,0);
  b.shifts.push(...copied.ok);
  const repeated=C.batch(b,next,null,[0,1,2,3,4,5,6]);
  assert.deepEqual([repeated.ok.length,repeated.blocked.length],[0,5]);
  assert.equal(C.batch(C.blank(),mon,null,[0,1]).ok.length,0);
});

test('template input cannot write a day outside the displayed week',()=>{
  const result=C.batch(C.blank(),mon,shift(),[-1,0,2.5,7]);
  assert.deepEqual(result.ok.map(r=>r.day),[mon]);
});

test('paused timer spans midnight, excludes multiple breaks, prevents overlap',()=>{
  const t0=stamp(mon,22,0);
  const t=C.startTimer('Dock',2800,t0);
  const m=n=>t0+n*60000;
  C.toggle(t,m(60));
  assert.equal(C.elapsed(t,m(80)),3600);
  assert.ok(C.issue(shift({start:1340,end:1390,pause:0}),[],t,m(80)));
  assert.equal(C.issue(shift(),[],t,m(80)),'');
  C.toggle(t,m(80));
  C.toggle(t,m(180));
  C.toggle(t,m(190));
  const review=C.review(t,C.blank().rules,m(540));
  assert.equal(review.correction,false);
  assert.equal(review.x.day,mon);
  assert.equal(review.x.end,420);
  assert.equal(review.x.pause,30);
  assert.equal(C.elapsed(t,m(540)),510*60);
  assert.equal(paid(review),510);
  assert.equal(C.issue(review.x,[],t,m(540)),'');
});

test('paused review paid minutes remain fixed through partial minutes',()=>{
  const start=stamp(mon,8,0,45), t=C.startTimer('Dock',2800,start), rules=C.blank().rules;
  const pause=stamp(mon,8,10,55);
  C.toggle(t,pause);
  const initial=paid(C.review(t,rules,pause));
  assert.equal(initial,10);
  for(const seconds of [1,10,25,35,59,60,61,83,250,1850]){
    const now=pause+seconds*1000;
    assert.equal(C.elapsed(t,now),610);
    assert.equal(paid(C.review(t,rules,now)),initial,'paused +'+seconds+' seconds');
  }
});

test('suggestion is optional, respects threshold, never doubles manual break',()=>{
  const rules={...C.blank().rules,suggest:6,rest:30};
  const start=stamp(mon,8,0), t=C.startTimer('Dock',2800,start);
  assert.equal(C.review(t,rules,start+359*60000).suggestion,0);
  const review=C.review(t,rules,start+360*60000);
  assert.equal(review.suggestion,30);
  assert.equal(review.x.pause,0);
  C.toggle(t,start+120*60000);
  C.toggle(t,start+135*60000);
  assert.equal(C.review(t,rules,start+360*60000).suggestion,0);
});

test('timer clock regressions, 24 h and 25 h require correction',()=>{
  const start=stamp(mon,8,0), t=C.startTimer('Dock',2800,start), rules=C.blank().rules;
  for(const ms of [-1,86400000,90000000]) {
    const r=C.review(t,rules,start+ms);
    assert.equal(r.correction,true);
    assert.equal(r.suggestion,0);
  }
});

test('DST jump and repeated hour require correction; ordinary midnight does not',()=>{
  withZone('America/New_York',()=>{
    const rules=C.blank().rules;
    for(const [iso,expected] of [['2026-03-08T06:45:00Z',true],['2026-11-01T05:45:00Z',true],['2026-12-22T04:45:00Z',false]]){
      const start=Date.parse(iso), t=C.startTimer('Dock',2800,start);
      assert.equal(C.review(t,rules,start+1800000).correction,expected,iso);
      assert.equal(C.elapsed(t,start+1800000),1800);
    }
    const start=Date.parse('2026-03-08T06:30:00Z'), timer=C.startTimer('Dock',2500,start);
    const manual=shift({day:'2026-03-08',start:190,end:200,pause:0});
    assert.ok(C.issue(manual,[],timer,start+3600000),'03:10 overlaps the 01:30–03:30 spring-forward timer');
  });
});
