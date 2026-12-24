import { expect, test } from 'claude-code/testing'

const PANE = {
  plugin: 'culmination-progress',
  component: 'Pane',
  requestId: 'culmination',
  props: {
    title: 'Culmination',
    isFocused: false,
    bodyColumns: 60,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 20 },
    view: {},
  },
} as const

const LIST = {
  ok: true,
  runs: [
    { run: 'run-1', phase: 'shape', outcome: 'candidate_accepted' },
    { run: 'run-3', phase: 'build', outcome: 'active' },
  ],
}
const STATUS = {
  ok: true,
  phase: 'build',
  stage: null,
  build: { tasks: [{ task: 'T1', state: 'accepted' }, { task: 'T2', state: 'accepted' }, { task: 'T3', state: 'assigned' }] },
  status: {
    outcome: 'active',
    checkpoint: 2,
    checkpoint_current: true,
    candidate_blockers: [],
    missing_reviews: [],
    running_attempts: [],
  },
}

test('the pane shows each run and what waits on the user', async ($, on) => {
  on('command.register', () => ({ value: { command: 'culmination' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 1 }))
  on('ui.status', () => ({ value: undefined }))
  on('process.run', (_, e) => {
    const out = e.argv.includes('list') ? LIST : STATUS
    return { value: { exitCode: 0, stdout: JSON.stringify(out), stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/p', surface: 'desktop', isInteractive: true })

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /Tasks 2\/3/ }))?.text).toBe('Tasks 2/3 accepted')
  expect((await ui.find({ type: 'Text', text: /Waiting on you/ }))?.text).toBe('Waiting on you: checkpoint 2, review the evidence')
  expect((await ui.find({ type: 'Text', text: /Ended/ }))?.text).toContain('shape run-1 · candidate accepted')
  await ui.unmount()
})

test('an audit asks for report review without implying delivery approval', async ($, on) => {
  on('command.register', () => ({ value: { command: 'culmination' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 1 }))
  on('ui.status', () => ({ value: undefined }))
  on('process.run', (_, e) => {
    const out = e.argv.includes('list') ? LIST : { ...STATUS, status: { ...STATUS.status, review_brief: { purpose: 'repository_audit' } } }
    return { value: { exitCode: 0, stdout: JSON.stringify(out), stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/p', surface: 'desktop', isInteractive: true })

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /Tasks 2\/3/ }))?.text).toBe('Tasks 2/3 accepted')
  expect((await ui.find({ type: 'Text', text: /Waiting on you/ }))?.text).toBe('Waiting on you: checkpoint 2, review the report')
  expect((await ui.find({ type: 'Text', text: /Ended/ }))?.text).toContain('shape run-1 · candidate accepted')
  await ui.unmount()
})

test('without Culmination state the pane says so', async ($, on) => {
  on('command.register', () => ({ value: { command: 'culmination' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 1 }))
  on('ui.status', () => ({ value: undefined }))
  on('process.run', () => ({
    value: { exitCode: 3, stdout: JSON.stringify({ ok: false, refused: { message: 'no state here' } }), stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await ui.find({ type: 'Text' }))?.text).toBe('culmination refused: no state here')
  await ui.unmount()
})

test('it runs culmination through the resolver, so nothing needs to be on PATH', async ($, on) => {
  const seen: string[][] = []
  on('command.register', () => ({ value: { command: 'culmination' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 1 }))
  on('ui.status', () => ({ value: undefined }))
  on('process.run', (_, e) => {
    seen.push([...e.argv])
    const out = e.argv.includes('list') ? LIST : STATUS
    return { value: { exitCode: 0, stdout: JSON.stringify(out), stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
  expect(seen.length).toBeGreaterThanOrEqual(2)
  for (const argv of seen) {
    expect(argv.slice(0, 2)).toEqual(['sh', '-c'])
    expect(argv[2]).toContain('${CULMINATION_INSTALL_DIR:-${TASKPLANE_INSTALL_DIR:-$HOME/.culmination/bin}}/culmination')
    expect(argv[2]).toContain('binary.json')
    expect(argv[3]).toBe('sh')
  }
  const calls = seen.map(argv => argv.slice(4).join(' '))
  expect(calls).toContain('phase list')
  expect(calls).toContain('phase status run-3')
})

test('when no culmination can be found the pane says how to get it', async ($, on) => {
  on('command.register', () => ({ value: { command: 'culmination' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 1 }))
  on('ui.status', () => ({ value: undefined }))
  on('process.run', () => ({ value: { exitCode: 127, stdout: '', stderr: 'sh: culmination: not found', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await ui.find({ type: 'Text' }))?.text).toMatch(/not installed yet/)
  await ui.unmount()
})

const res = (exitCode: number, stdout: string, stderr = '') => ({
  value: { exitCode, stdout, stderr, isStdoutTruncated: false, isStderrTruncated: false },
})

/** Start a session whose process.run answers with `answer`, and mount the pane. */
async function paneWith($: any, on: any, answer: (argv: readonly string[]) => any, clock = () => 1) {
  on('command.register', () => ({ value: { command: 'culmination' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: clock() }))
  on('ui.status', () => ({ value: undefined }))
  on('process.run', (_: unknown, e: { argv: readonly string[] }) => answer(e.argv))
  on('session.start', (_: unknown, e: { cwd: string }) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
  return $.ui.mount({ ...PANE, surface: 'terminal' })
}

test('each failure says what went wrong', async ($, on) => {
  const cases: [any, RegExp][] = [
    [res(126, ''), /cannot be run \(not executable\)/],
    [res(0, 'not json', ''), /printed no JSON/],
    [res(101, '', "thread 'main' panicked at x"), /failed \(exit 101\): thread 'main' panicked/],
    [res(3, JSON.stringify({ ok: false, refused: { message: 'state format 21 is from an older build' } })), /refused: state format 21/],
  ]
  let answer: any = cases[0]![0]
  let ui = await paneWith($, on, () => answer)
  for (const [next, want] of cases) {
    answer = next
    await ui.unmount()
    await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
    ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
    expect((await ui.find({ type: 'Text' }))?.text).toMatch(want)
  }
  await ui.unmount()
})

test('a call that outlives its timeout says so', async ($, on) => {
  let t = 0
  const ui = await paneWith($, on, () => ({ deny: 'timed out' }), () => (t += 10_000))
  expect((await ui.find({ type: 'Text' }))?.text).toMatch(/did not answer within 10 s/)
  await ui.unmount()
})

test('a failed poll hides only the stale decision prompt', async ($, on) => {
  const two = { ok: true, runs: [{ run: 'run-1', phase: 'engineering', outcome: 'active' }, { run: 'run-2', phase: 'build', outcome: 'active' }] }
  let broken = false
  const ui = await paneWith($, on, argv => {
    if (argv.includes('list')) return res(0, JSON.stringify(two))
    if (argv.includes('run-2') && broken) return res(101, '', 'boom')
    return res(0, JSON.stringify(STATUS))
  })
  expect((await ui.findAll({ type: 'Text', text: /Waiting on you/ })).length).toBe(2)
  broken = true
  await ui.unmount()
  await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
  const after = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await after.findAll({ type: 'Text', text: /Waiting on you/ })).length).toBe(1)
  expect((await after.find({ type: 'Text', text: /Status unavailable/ }))?.text).toBe(
    'Status unavailable: culmination failed (exit 101): boom',
  )
  await after.unmount()
})

test('a failed list hides every stale decision prompt', async ($, on) => {
  let broken = false
  const ui = await paneWith($, on, argv => {
    if (argv.includes('list')) return broken ? res(101, '', 'boom') : res(0, JSON.stringify(LIST))
    return res(0, JSON.stringify(STATUS))
  })
  expect((await ui.findAll({ type: 'Text', text: /Waiting on you/ })).length).toBe(1)
  broken = true
  await ui.unmount()
  await $.session.start({ cwd: '/p', surface: 'terminal', isInteractive: true })
  const after = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await after.findAll({ type: 'Text', text: /Waiting on you/ })).length).toBe(0)
  await after.unmount()
})

test('open attempts nobody holds are not shown as in progress', async ($, on) => {
  const one = { ok: true, runs: [{ run: 'run-1', phase: 'engineering', outcome: 'active' }, { run: 'run-0', phase: 'engineering', outcome: 'abandoned' }] }
  const st = {
    ok: true,
    phase: 'engineering',
    status: { outcome: 'active', checkpoint: null, missing_reviews: ['qa', 'security'], running_attempts: ['a1', 'a2'], candidate_blockers: [] },
    open_attempts: [
      { attempt: 'a1', lens: 'qa', agent: 'x', state: 'stalled' },
      { attempt: 'a2', lens: 'security', agent: null, state: 'unclaimed' },
    ],
  }
  const ui = await paneWith($, on, argv => res(0, JSON.stringify(argv.includes('list') ? one : st)))
  expect((await ui.find({ type: 'Text', text: /reviews to go/ }))?.text).toBe('2 reviews to go, 2 open, 1 stalled')
  expect(await ui.find({ type: 'Text', text: /in progress/ })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /Ended/ }))?.text).toContain('engineering run-0 · abandoned')
  await ui.unmount()
})
