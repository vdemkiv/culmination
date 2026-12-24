import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { RunView, Snapshot } from '../types'

// Culmination progress, shown where the user already works: a pane beside
// the chat, a status line, and a band above the prompt when a checkpoint
// waits on them. It only reads what `culmination phase list` and `status`
// print; it keeps no state of its own beyond the last snapshot.

const PANE = 'culmination'
const POLL_MS = 3000
const EMPTY: Snapshot = { at: 0, runs: [], note: 'Reading Culmination runs…' }
// Change the tag when RunView's fields change: it declines what an earlier
// version stored, which outlives a reload.
const snapshot = atom({ plugin: 'culmination-progress', key: 'snapshot' } as const, EMPTY, {
  shape: 'snapshot-2',
})

type Json = Record<string, unknown>

// Which culmination to run, in the hook wrapper's order, so the pane reads a
// project with the build its runs were started with: CULMINATION_BIN; else the
// build recorded in the project's .culmination/local/binary.json, while executable;
// else `culmination` on PATH; else the link the culmination plugin's launcher
// keeps to the build it last ran, under CULMINATION_INSTALL_DIR (default
// ~/.culmination/bin). Exits 127 when there is none and 126 when the one found
// cannot be run. A setting under its older TASKPLANE_ name is still read, and
// a recorded build from before the rename (named `taskplane`) is passed over,
// as the hook wrapper does. The lines between the markers are JSON strings, run as a
// shell script by the CLI's tests.
// resolver:begin
export const RESOLVE = [
  "d=$PWD; s=",
  "while :; do",
  "  if [ -f \"$d/.culmination/local/state.sqlite3\" ]; then s=$d/.culmination/local; break; fi",
  "  if [ -f \"$d/.taskplane2/state.sqlite3\" ]; then s=$d/.taskplane2; break; fi",
  "  [ \"$d\" = / ] && break",
  "  d=$(dirname \"$d\")",
  "done",
  "b=${CULMINATION_BIN:-${TASKPLANE_BIN:-}}",
  "if [ -z \"$b\" ] && [ -n \"$s\" ] && [ -f \"$s/binary.json\" ]; then",
  "  r=$(sed -n 's/.*\"path\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p' \"$s/binary.json\" | head -n 1)",
  "  case $r in */taskplane) r= ;; esac",
  "  [ -n \"$r\" ] && [ -x \"$r\" ] && b=$r",
  "fi",
  "if [ -z \"$b\" ] && command -v culmination >/dev/null 2>&1; then b=culmination; fi",
  "[ -n \"$b\" ] || b=${CULMINATION_INSTALL_DIR:-${TASKPLANE_INSTALL_DIR:-$HOME/.culmination/bin}}/culmination",
  "case $b in",
  "  */*) [ -e \"$b\" ] || exit 127; [ -x \"$b\" ] || exit 126 ;;",
  "esac",
  "exec \"$b\" \"$@\"",
].join('\n')
// resolver:end

/** The argv that runs `culmination <args>`, found as RESOLVE says. */
export const culmination = (...args: string[]): string[] => ['sh', '-c', RESOLVE, 'sh', ...args]

const TIMEOUT_MS = 10_000

/** What one culmination call came to: its JSON, or an honest reason it has none. */
export type Called = { ok: true; json: Json } | { ok: false; note: string }

const firstLine = (t: string): string => t.trim().split('\n')[0]?.slice(0, 200) ?? ''

/** Turn one finished call into JSON or a note that says what went wrong. */
export function classify(r: { exitCode: number; stdout: string; stderr: string }): Called {
  if (r.exitCode === 127) {
    return { ok: false, note: 'Culmination is not installed yet: run any culmination command in Claude Code once, or the Culmination installer.' }
  }
  if (r.exitCode === 126) {
    return { ok: false, note: 'The culmination build found for this project cannot be run (not executable). Check CULMINATION_BIN, .culmination/local/binary.json or ~/.culmination/bin/culmination.' }
  }
  let parsed: Json | null = null
  try {
    parsed = obj(JSON.parse(r.stdout))
  } catch {
    parsed = null
  }
  if (parsed === null) {
    const why = firstLine(r.stderr)
    return {
      ok: false,
      note:
        r.exitCode === 0
          ? `culmination printed no JSON${why ? `: ${why}` : '.'}`
          : `culmination failed (exit ${r.exitCode})${why ? `: ${why}` : '.'}`,
    }
  }
  if (parsed.ok !== true) {
    const why = str(obj(parsed.refused).message)
    return { ok: false, note: why ? `culmination refused: ${why}` : `culmination refused (exit ${r.exitCode}).` }
  }
  return { ok: true, json: parsed }
}

/** Run `culmination <args>` in the project and classify what came back. */
async function call($: EngineInterface, cwd: string, ...args: string[]): Promise<Called> {
  const started = await $.clock.now()
  try {
    return classify(await $.process.run(culmination(...args), { cwd, timeoutMs: TIMEOUT_MS }))
  } catch (e) {
    // process.run rejects when sh cannot start or the call outlives its timeout.
    const waited = (await $.clock.now()) - started
    return {
      ok: false,
      note:
        waited >= TIMEOUT_MS - 250
          ? `culmination did not answer within ${TIMEOUT_MS / 1000} s; is another command holding the state?`
          : `culmination could not be started: ${e instanceof Error ? e.message : String(e)}`,
    }
  }
}

const obj = (v: unknown): Json => (v && typeof v === 'object' ? (v as Json) : {})
const list = (v: unknown): unknown[] => (Array.isArray(v) ? v : [])
const str = (v: unknown): string | null => (typeof v === 'string' ? v : null)
const num = (v: unknown): number | null => (typeof v === 'number' ? v : null)

/** One run's view from its `phase status` JSON. */
export function view(listed: Json, status: Json): RunView {
  const s = obj(status.status)
  const build = obj(status.build)
  const tasks = list(build.tasks)
  const outcome = str(s.outcome) ?? str(listed.outcome) ?? 'unknown'
  const checkpoint = num(s.checkpoint)
  const isWaiting =
    outcome === 'active' && checkpoint !== null && s.checkpoint_current === true
  return {
    run: str(listed.run) ?? '?',
    phase: str(listed.phase) ?? str(status.phase) ?? '?',
    stage: str(status.stage),
    outcome,
    tasks:
      tasks.length > 0
        ? {
            done: tasks.filter(t => obj(t).state === 'accepted').length,
            total: tasks.length,
          }
        : null,
    missing: list(s.missing_reviews).length,
    // `open_attempts` (from 2.0.0-alpha.3) says which are stalled; older
    // builds list only the attempt ids.
    open: Array.isArray(status.open_attempts)
      ? list(status.open_attempts).length
      : list(s.running_attempts).length,
    stalled: list(status.open_attempts).filter(a => obj(a).state === 'stalled').length,
    waitingCheckpoint: isWaiting ? checkpoint : null,
    audit: obj(s.review_brief).purpose === 'repository_audit',
    blockers: list(s.candidate_blockers).length + (num(obj(s.candidate_attention).linked_blockers) ?? 0),
    error: null,
  }
}

/** What the open attempts amount to, never claiming work nobody is doing. */
export function attempts(r: RunView): string {
  const stalled = r.stalled > 0 ? `, ${r.stalled} stalled` : ''
  return `${r.missing} reviews to go, ${r.open} open${stalled}`
}

/** A short line for one run, used by the status line and the pane. */
export function line(r: RunView): string {
  const parts = [`${r.phase} ${r.run}`]
  if (r.stage) parts.push(r.stage)
  if (r.error !== null) parts.push('status unavailable')
  if (r.outcome !== 'active') {
    parts.push(r.outcome.replace(/_/g, ' '))
    return parts.join(' · ')
  }
  if (r.tasks) parts.push(`tasks ${r.tasks.done}/${r.tasks.total}`)
  if (r.waitingCheckpoint !== null) {
    parts.push(
      r.audit ? `audit report ${r.waitingCheckpoint} waits on you` : r.blockers > 0
        ? `checkpoint ${r.waitingCheckpoint} waits on you (${r.blockers} blockers)`
        : `checkpoint ${r.waitingCheckpoint} waits on you`,
    )
  } else if (r.open > 0 || r.missing > 0) {
    parts.push(attempts(r))
  } else {
    parts.push('working')
  }
  return parts.join(' · ')
}

/** Read every run once, store the snapshot and set the status line. One
 * run's failed status keeps its last view, marked, and the others stay. */
async function refresh($: EngineInterface, cwd: string): Promise<void> {
  const before = await read($, snapshot)
  let next: Snapshot
  const listed = await call($, cwd, 'phase', 'list')
  if (!listed.ok) {
    // Nothing is known about any run now: none may still say a checkpoint
    // waits on the user, as one run's failed status already does
    // (self-review FRONTEND-1).
    next = {
      at: before.at,
      runs: before.runs.map(v => ({ ...v, waitingCheckpoint: null, error: listed.note })),
      note: listed.note,
    }
  } else {
    const runs: RunView[] = []
    for (const r of list(listed.json.runs)) {
      const one = obj(r)
      const id = str(one.run)
      if (!id) continue
      // Ended runs stay in the list, but are not polled.
      if (one.outcome !== 'active') {
        runs.push(view(one, {}))
        continue
      }
      const status = await call($, cwd, 'phase', 'status', id)
      if (status.ok) {
        runs.push(view(one, status.json))
      } else {
        const last = before.runs.find(v => v.run === id)
        runs.push({ ...(last ?? view(one, {})), waitingCheckpoint: null, error: status.note })
      }
    }
    next = { at: await $.clock.now(), runs, note: runs.length === 0 ? 'No Culmination runs yet.' : null }
  }
  await update($, snapshot, () => next)
  const active = next.runs.filter(r => r.outcome === 'active')
  const waiting = active.find(r => r.waitingCheckpoint !== null)
  $.ui.status(waiting ? line(waiting) : active[0] ? line(active[0]) : undefined)
}

export const register: Register = on => {
  let polling: { cancel: () => void } | null = null

  on('session.start', async ($, e, next) => {
    const started = await next(e)
    await $.command.register({
      name: 'culmination',
      description: 'Show Culmination runs and what waits on you, beside the chat',
    })
    const cwd = e.cwd
    await refresh($, cwd)
    polling?.cancel()
    polling = $.clock.every(POLL_MS, () => refresh($, cwd))
    const now = await read($, snapshot)
    if (now.runs.some(r => r.outcome === 'active')) {
      void $.ui.open({ id: PANE, title: 'Culmination' })
    }
    return started
  })

  on('command.run', { command: 'culmination' }, async $ => {
    await $.ui.open({ id: PANE, title: 'Culmination' })
    return { text: 'Culmination progress opened beside the chat.' }
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const snap = await read($, snapshot)
    const active = snap.runs.filter(r => r.outcome === 'active')
    const ended = snap.runs.filter(r => r.outcome !== 'active')
    return (
      <Box flexDirection="column">
        {snap.note !== null && <Text dimColor>{snap.note}</Text>}
        {active.map(r => (
          <Box flexDirection="column" marginBottom={1}>
            <Text bold>
              {r.phase} {r.run}
              {r.stage ? ` · ${r.stage}` : ''}
            </Text>
            {r.tasks && (
              <Text>
                Tasks {r.tasks.done}/{r.tasks.total} accepted
              </Text>
            )}
            {r.waitingCheckpoint !== null ? (
              <Text color="yellow">
                Waiting on you: checkpoint {r.waitingCheckpoint}
                {r.missing > 0 ? ', reviews missing' : r.audit ? ', review the report' : r.blockers > 0 ? `, ${r.blockers} blockers` : ', review the evidence'}
              </Text>
            ) : (
              <Text dimColor>{attempts(r)}</Text>
            )}
            {r.error !== null && <Text color="red">Status unavailable: {r.error}</Text>}
          </Box>
        ))}
        {ended.length > 0 && <Text dimColor>Ended: {ended.map(line).join('; ')}</Text>}
      </Box>
    )
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const snap = await read($, snapshot)
    const waiting = snap.runs.find(r => r.outcome === 'active' && r.waitingCheckpoint !== null)
    if (!waiting) return next(e)
    const { Box, Text } = $.ui.resolve(e)
    return (
      <Box>
        <Text color="yellow">Culmination: {line(waiting)}</Text>
      </Box>
    )
  })
}
