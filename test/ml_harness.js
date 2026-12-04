/* Minimal DOM shim to execute dashboard-live.html's main script in Node.
   Verifies the ML view renders and the dos.ml* actions work against the
   live Django backend on :8000. */
const fs = require('fs');
const vm = require('vm');

const html = fs.readFileSync(process.argv[2], 'utf8');
const blocks = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]);

function makeEl() {
  const el = {
    style: {}, dataset: {}, value: 'local-rules', innerHTML: '', textContent: '',
    scrollTop: 0, offsetTop: 0, clientHeight: 400, clientWidth: 800,
    classList: { toggle() {}, add() {}, remove() {} },
    addEventListener() {}, onclick: null, onmousemove: null, onmouseleave: null, onclick: null,
    querySelector: () => null,
    focus() {}, setSelectionRange() {},
  };
  return el;
}
const els = {};
const getEl = sel => (els[sel] ||= makeEl());

const captured = { view: '', drawer: '' };
const sandbox = {
  console, setTimeout, setInterval, clearInterval, Math, Date, JSON, Object, Array, String, Number, Promise, URLSearchParams: URLSearchParams,
  fetch: (url, opts) => fetch(url, opts),
  localStorage: { store: {}, getItem(k) { return this.store[k] ?? null }, setItem(k, v) { this.store[k] = String(v) } },
  location: { hash: '', origin: 'http://localhost:8000', protocol: 'http:' },
  addEventListener() {},
  scrollTo() {}, scrollY: 0, innerWidth: 1400,
  matchMedia: () => ({ matches: true }),
  ResizeObserver: class { observe() {} disconnect() {} },
  document: {
    querySelector: sel => getEl(sel),
    querySelectorAll: () => [],
    documentElement: { dataset: {} },
    createElement: () => ({ className: '', textContent: '', remove() {} }),
    body: { appendChild() {} },
  },
};
sandbox.window = sandbox;
sandbox.globalThis = sandbox;
const calls = [];
const realFetch = sandbox.fetch;
sandbox.fetch = (url, opts) => {
  calls.push({url: String(url), method: (opts && opts.method) || 'GET', body: opts && opts.body});
  return realFetch(url, opts);
};

// capture rendered view HTML via the #view element setter
const viewEl = getEl('#view');
Object.defineProperty(viewEl, 'innerHTML', {
  set(v) { captured.view = String(v); }, get() { return captured.view; },
});
const drawerEl = getEl('#drawer');
Object.defineProperty(drawerEl, 'innerHTML', {
  set(v) { captured.drawer = String(v); }, get() { return captured.drawer; },
});

(async () => {
  const ctx = vm.createContext(sandbox);
  for (const [i, src] of blocks.entries()) {
    vm.runInContext(src, ctx, { filename: `block${i}.js` });
  }
  // bootstrap fetch is async; wait for it
  await new Promise(r => setTimeout(r, 1500));
  sandbox.location.hash = '#ml';
  vm.runInContext('render()', ctx);
  await new Promise(r => setTimeout(r, 2500)); // let mlRefresh land
  vm.runInContext('render()', ctx);
  const v = captured.view;
  const checks = ['ML engine', 'Churn model pipeline', 'Campaign simulator', 'LLM offer driver', 'Model versions'];
  for (const c of checks) {
    console.log(v.includes(c) ? `  ✓ ${c}` : `  ✗ MISSING: ${c}`);
  }
  console.log('render length:', v.length);
  // exercise the actions
  await vm.runInContext('dos.mlSim()', ctx);
  await new Promise(r => setTimeout(r, 1200));
  vm.runInContext('render()', ctx);
  const v2 = captured.view;
  for (const c of ['Simulated campaign', 'Last 30d, dataset', 'Sample assignments']) {
    console.log(v2.includes(c) ? `  ✓ sim: ${c}` : `  ✗ sim MISSING: ${c}`);
  }
  getEl('#ml-driver').value = '9000003';
  await vm.runInContext('dos.mlAsk()', ctx);
  await new Promise(r => setTimeout(r, 800));
  vm.runInContext('render()', ctx);
  const v3 = captured.view;
  console.log(v3.includes('picked') && v3.includes('guard pass') ? '  ✓ agent decision rendered' : '  ✗ agent decision missing');
  // regression: agent selection must persist across re-renders and reach the API
  getEl('#ml-agent').value = 'snapp-glm';
  vm.runInContext('dos.mlAgentChange()', ctx);
  vm.runInContext('render()', ctx);
  const sel = /<option value="snapp-glm" selected>/.test(captured.view);
  console.log(sel ? '  ✓ agent selection persists (selected marker)' : '  ✗ selection reset to first option');
  getEl('#ml-driver').value = '9000003';
  vm.runInContext('dos.mlDriverChange()', ctx);
  await vm.runInContext('dos.mlAsk()', ctx);
  await new Promise(r => setTimeout(r, 500));
  const ask = [...calls].reverse().find(c => c.url.includes('/agent/select-offer/'));
  const okAsk = ask && ask.body && JSON.parse(ask.body).llm === 'snapp-glm';
  console.log(okAsk ? '  ✓ Ask posts llm=snapp-glm (not reset)' : '  ✗ Ask used wrong agent: ' + (ask && ask.body));
  console.log(v3.includes('mobile mock with this exact offer') ? '  ✓ phone embedded in agent card' : '  ✗ phone not embedded in agent card');
  // "Use this offer" must make the pick visible in the app preview
  const um = v3.match(/Use this offer in the queue for driver (\d+)/);
  if (um) {
    await vm.runInContext(`dos.mlUse(${um[1]},'fuel')`, ctx);
    vm.runInContext(`location.hash='#driver-${um[1]}';render()`, ctx);
    const d2 = captured.drawer + captured.view;
    console.log(d2.includes('AI agent pick') || d2.includes('Chosen in the ops queue')
      ? `  ✓ app preview shows the pick for driver ${um[1]}` : '  ✗ pick invisible in app preview');
    // user scenario: Approve with a guard-failing selected offer must not be silent
    vm.runInContext(`location.hash='#driver-${um[1]}';render()`, ctx);
    vm.runInContext(`dos.decide(${um[1]},'approved')`, ctx);
    await new Promise(r => setTimeout(r, 200));
    const s1 = captured.drawer + captured.view;
    const switched = s1.includes('Safe.') && s1.includes('Approved:');
    vm.runInContext(`dos.decide(${um[1]},'approved')`, ctx);
    await new Promise(r => setTimeout(r, 200));
    const s2 = captured.drawer + captured.view;
    const confirmed = s2.includes('Approved:');
    console.log(switched && confirmed
      ? '  ✓ guard-fail Approve: auto-switched to safe offer, then confirmed'
      : `  ✗ guard-fail Approve broken (switched:${switched} confirmed:${confirmed})`);
  }
  // regression: Approve button in the profile decide card must work
  vm.runInContext("location.hash='#queue';render()", ctx);
  const qid = (captured.view.match(/dos\.sel\((\d+)\)/) || [])[1];
  const target = qid || '9000003';
  vm.runInContext(`location.hash='#driver-${target}';render()`, ctx);
  vm.runInContext(`dos.decide(${target},'approved')`, ctx);
  await new Promise(r => setTimeout(r, 400));
  const after = captured.drawer + captured.view;
  const okAppr = after.includes('Approved') && !after.includes(`dos.decide(${target},'approved')`);
  console.log(okAppr ? `  ✓ Approve works for driver ${target}` : '  ✗ Approve did nothing');
  if (!okAppr) {
  }
  // the app preview must reflect the approval
  vm.runInContext("location.hash='#driver-" + target + "';render()", ctx);
  const ap = captured.drawer + captured.view;
  const okPhone = ap.includes('approved in ops') && ap.includes('Activate offer');
  console.log(okPhone ? '  ✓ app preview shows the approved offer for ' + target : '  ✗ approved offer invisible in app preview');
  const storedPicks = JSON.parse(sandbox.localStorage.store['dos-picked'] || '{}');
  const okPersist = Object.keys(storedPicks).length > 0;
  console.log(okPersist ? '  ✓ picks persist in localStorage' : '  ✗ picks not persisted');
  // Mobile view: approved offers appear, and search works
  vm.runInContext("location.hash='#mobile';render()", ctx);
  const mob = captured.view;
  console.log(mob.includes('Mobile — what drivers see') ? '  ✓ Mobile view renders' : '  ✗ Mobile view missing');
  console.log(mob.toLowerCase().includes('approved in ops') && mob.includes(target) ? `  ✓ approved offer for ${target} in the Mobile feed` : '  ✗ approved offer missing from Mobile feed');
  vm.runInContext("dos.mobSearch('zzznomatch')", ctx);
  vm.runInContext('render()', ctx);
  console.log(captured.view.includes('No offers match') ? '  ✓ search filters (no match state)' : '  ✗ search broken');
  vm.runInContext("dos.mobSearch('" + target + "')", ctx);
  vm.runInContext('render()', ctx);
  const back = captured.view;
  console.log(back.includes(target) && back.toLowerCase().includes('approved in ops') && !back.includes('No offers match') ? `  ✓ search by id finds ${target}` : '  ✗ id search failed');
  vm.runInContext("dos.mobSearch('');dos.mobFilter('Approved')", ctx);
  vm.runInContext('render()', ctx);
  console.log(captured.view.toLowerCase().includes('approved in ops') ? '  ✓ Approved filter shows decisions' : '  ✗ Approved filter broken');
  process.exit(0);
})().catch(e => { console.error('HARNESS FAIL:', e); process.exit(1); });
