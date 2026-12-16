/** One run as the pane shows it, built from `culmination phase list` and `status`. */
export type RunView = {
  run: string
  phase: string
  stage: string | null
  outcome: string
  /** Tasks accepted and total, for Build. */
  tasks: { done: number; total: number } | null
  /** Lens and checklist reviews still missing. */
  missing: number
  /** Assigned attempts not yet submitted (whether or not a helper is on them). */
  open: number
  /** Open attempts whose helper stopped and left them open. */
  stalled: number
  /** A current checkpoint waiting for the user's decision. */
  waitingCheckpoint: number | null
  audit: boolean
  blockers: number
  /** Why this run's status could not be read this time; the rest is the last read. */
  error: string | null
}

export type Snapshot = {
  /** Epoch ms of the last successful read. */
  at: number
  runs: RunView[]
  /** Why nothing could be read, for example no state in this project. */
  note: string | null
}

declare module 'claude-code' {
  interface PluginState {
    'culmination-progress': { snapshot: Shaped<Snapshot> }
  }
}
