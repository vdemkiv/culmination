# Culmination for Claude Code

Codex loads this same folder through `.codex-plugin/plugin.json` and `hooks/codex.json`; see [Culmination for Codex](../codex/README.md) for what differs there.

A thin adapter: five phase skills, two helper agent types and the hooks. The `review` skill makes the session the Engineering phase agent, the `shape` skill makes it the Shape phase agent (requirements, design and plan, with two checkpoints), the `build` skill makes it the Build phase agent (the accepted plan's tasks, fanned out to helpers), the `evaluate` skill makes it the Evaluate phase agent (each accepted criterion proven on the candidate, read-only), the `ship` skill makes it the Ship phase agent (the evaluated candidate deployed on your go-ahead: the project's Terraform planned, shown, applied through its GitHub Actions workflow, and the product published), and the `culmination` CLI is the harness that holds state and enforces the rules.

## Hooks

The hooks are plugin-level, so they apply to every phase and every agent of Culmination, and stay out of everything else. Each event calls `launcher/culmination-hook <event>`, a small wrapper around `culmination hook <event>`:

| Event | Entry point | What it does |
| --- | --- | --- |
| PreToolUse (shells, file edits, built-ins with side effects, every `mcp__` tool) | `culmination hook pre-tool` | The run's rules, below. Read-only tools such as Grep, Glob, Agent and Skill never start the hook. Read starts it for one purpose: a helper's read of Culmination's own lens and checklist files (under `lenses/` and `checklists/` of the installed build, outside the project) is allowed without a permission prompt. Without that entry the allow was never printed, and a headless session stopped at the prompt for every such read. Every other read passes through unchanged, and a hook that fails never blocks a read. |
| SessionStart (startup, resume, clear, compact) | `culmination hook session-start` | After `/clear`, links the new session to the one that cleared (below). Adds a short summary of the active runs this session owns (run, phase, stage, missing reviews, open attempts, latest checkpoint, next action), so a fresh or compacted agent resumes from the harness. Nothing when there are none. |
| SessionEnd | `culmination hook session-end` | Notes a `/clear` (reason `clear`) with the Claude Code process that ran it. Never blocks. |
| UserPromptSubmit | `culmination hook user-prompt` | While the session owns an active run, keeps the SHA-256 of the user's latest prompt (its first 4 KB, last 20 per session) in `.culmination/local/host.sqlite3`, outside the command log, never the words. `decide` records a reference to it (row, time, SHA-256, and a caveat on how it was chosen). Claude Code also delivers background task notifications (`<task-notification>…`) and peer messages through this event, with the same fields as a typed prompt, so those are skipped by their leading tag. |
| SubagentStart | `culmination hook subagent-start` | Records the subagent's id and type with the session. Never blocks. |
| SubagentStop | `culmination hook subagent-stop` | Keeps a helper working while an attempt it checked or submitted under is still open, with the collector's last refusal as the reason. Lets it stop when `stop_hook_active` is set. |
| Stop | `culmination hook stop` | Once per run revision, keeps the main session going when an Engineering run it owns has every review accepted but no current checkpoint. Never holds Shape, which pauses for the user by design. |

### Isolation

Culmination governs only registered sessions. `phase start` records `CLAUDE_CODE_SESSION_ID` (the id Claude Code passes to hooks as `session_id`; `--session <id>` overrides it) as the run's owner and registers that session with an empty marker file, `.culmination/local/sessions/<session_id>`. A session is registered while it owns an active run; the PreToolUse hook keeps the marker in step, adding it back if it is lost and removing it once the session's runs have ended.

For every other session, each hook exits at once with no output: no denial, no question, no added context, no record in `.culmination/local/host.sqlite3`, and its subagents are neither rewritten nor held. In a project without `.culmination/local/state.sqlite3` the wrapper does not even run the binary. A run started outside a host session has no owner and binds no session. So other tools and plugins, TaskPlane 1.x included, never see Culmination outside its own runs.

This includes Culmination's own commands: the confirmation on `culmination phase decide`, `dispose`, `amend`, `waive`, `allow-run`, `correct-check` and `abandon`, and the rule that subagents never change a run, apply only within a registered session.

Within a registered session the rules apply to all of its subagents, so no helper can step around the run. Helper-only behaviour (the `--agent` rewrite, attempt ownership, being kept working until an attempt is finished) applies only to helpers of the session's own runs.

`/clear` gives the session a new `session_id` (observed in Claude Code 2.1.319; `/compact` keeps it), and the SessionStart that follows carries no previous id. Both events come from the same Claude Code process, so SessionEnd notes the clearing session under that process id (`CLAUDE_PID`, passed on as `CULMINATION_HOST_PID`) and the next SessionStart with source `clear` from it, within two minutes, is recorded as its successor in `.culmination/local/host.sqlite3`. Every hook then acts for the first session of the chain, and `phase start` in the successor makes that session the owner, so runs stay owned across any number of `/clear`s. Without the side records (deleted, or a `/clear` they missed) the new session owns nothing and is unrestricted, as any other session.

The rules:

- While its run is in progress the session is read-only except the run's declared outputs and result files. Bash must be plain inspection. Read-only tools (Read, Grep, Glob, WebFetch, WebSearch, TodoWrite, ToolSearch, Skill, Agent, AskUserQuestion and similar) stay available; every other tool, including MCP tools and PowerShell, is denied until the run is published.
- The Build lead keeps a normal shell. Helpers run builds and tests only through `culmination phase check <run> <attempt> <check>`. File edits are allowed only in the run's worktree (`.culmination/local/worktrees/<run>`, on branch `culmination/<run>`) under the plan's paths; a helper may edit only its own task's paths, after `culmination phase claim <run> <attempt>`. The snapshot refuses any diff outside the plan's paths.
- `culmination phase decide`, `dispose`, `amend`, `waive`, `allow-run` and `abandon` in the main session ask the user to confirm, quoting the run, checkpoint and choice, so a choice is recorded only when the user agrees. One `dispose` call records one answer for all the findings it covers (several named, `--all`, or a file mapping each finding to its disposition), all or none, and the prompt quotes the file, so an answer such as "fix them all" is confirmed once. A headless run (`claude -p`) cannot ask, so the call is denied and the reason says nothing was recorded.
- A review checkout is not a sandbox: a build or test check runs the change's dependencies and their install scripts as you. When the change under review alters what gets installed (dependencies, lockfile entries from outside a registry, install or build scripts), the run shows those signals at the start (`install_risk`) and holds the checks that execute code until you allow them (`culmination phase allow-run <run> --by <you>`), once per run and set of signals. Checks that only read files run as usual, and so does every review of a change that touches none of this. It reads the two commits only; it says where to look and does not judge the packages.
- Evaluate is read-only like an Engineering review; its checks run only through `culmination phase check` and `regression`.
- Claude Code's own memory files (`projects/<project>/memory/` under its configuration folder) are not part of any run and stay writable throughout, except to the read-only lens helper.
- Subagents never start, assign, dispose, retarget, amend, publish, decide, abandon, snapshot, verify, run regression, accept or refuse tasks, or add corrective tasks. Their `culmination phase submit`, `check` and `claim` must be plain commands on their own; the hook adds `--agent <agent_id>`, and the first agent to check or submit an attempt owns it.
- A session that owns no active run is otherwise unrestricted, so phases can run side by side.

The hooks fail closed only for a registered session. If `culmination` is missing or fails, the wrapper denies that session's tool calls and says how to install it; other sessions, and projects without Culmination state, are never blocked. When the state cannot be read, the registered session's helpers are held to inspection and every other session is left alone. A payload that names no session is denied only while some session of the project is registered. PreToolUse also sets `onFailure: "block"`, so a hook that times out blocks the call.

PreToolUse is matched to the tools Culmination governs, not `*`. A built-in tool Claude Code adds later is not on the list, so it is not held during a run until the list in `hooks/hooks.json` names it. The first run started in a project records the build that started it in `.culmination/local/binary.json` (its path and state format). The wrapper runs that build while it is still executable, so reinstalling the shared `culmination` with another state format does not break a project in progress; a different build that cannot read the state says which build to run. A newer build's first command that writes upgrades older state (after a backup beside it) and records itself as the project's build, since the older one can no longer read it. Reads (`phase list`, `status`, `show`, `ready`) never create, upgrade or write state: they refuse another format unchanged, and `culmination state migrate` upgrades on request. `CULMINATION_BIN` overrides both.

## Helpers

A phase never does a lens or a task in its own context: it assigns it and hands the assignment to a helper. The plugin ships the two helpers as agent types, in [`agents/`](agents), so a phase starts one by name and passes it nothing but the output of `culmination phase assign`:

| Agent type | For | Tools | What holds it |
| --- | --- | --- | --- |
| `culmination:lens-helper` | One lens or checklist of a review, of Shape or of Evaluate (its criteria rows included). Read-only. | Read, Grep, Glob, Bash, Write, WebFetch, WebSearch | Read-only by its type in every phase, also beside a Build: Bash is plain inspection plus `culmination phase check` and `submit`, and the only file it writes is its result, `.culmination/local/results/<attempt>.json`. |
| `culmination:task-helper` | One task of a Build run. | Read, Grep, Glob, Bash, Edit, Write, NotebookEdit, WebFetch, WebSearch | Builds and tests through `culmination phase check` only. Edits stay under its task's paths in the run's worktree after `culmination phase claim`. |
| `culmination:phase-agent` | One phase (Shape, Build, Evaluate or Ship) for the main session, in a fresh context, up to the next point the user must answer; it returns that point and the commands that record each answer. The main session only leads: it shows the user the checkpoint, records their choice, resumes the agent or starts the next phase's, so nothing is cleared by hand between phases. | All (it loads the phase skill and starts helpers) | Works as the main session does, except that the user's choices (`decide`, `dispose`, `waive`, `allow-run`, `abandon`, `sync`, `correct-check`, `amend --remove` and rewording, `--full` rounds, `deploy --again`) are refused: they stay with the main session, which asks the user. Its tokens count as the lead's in `culmination cost`. |

Each definition is the helper's whole contract: what its assignment holds, what it may do, its steps, where the result goes and how to submit it. The phase skills no longer carry those steps and are told not to reword them. Every assignment names its helper (`helper.agent`) and the command that prints the same instructions (`helper.instructions`, `culmination helper lens-helper` or `task-helper`): the definitions are built into the binary, so a host without plugin agent types, Codex today, starts a plain helper that runs that command first. `culmination helper` lists them.

The rules themselves stay in the hooks, not in the agent's tool list: a helper of any other type (a plain subagent told to follow the printed instructions) is held by the session's run exactly as before. Neither helper can start another agent.

## Models

A project chooses which model each phase's helpers run on. The installer asks once (Balanced, Sonnet, is the default; `CULMINATION_MODELS=<preset>` answers it), and `culmination models` shows and changes the choice: `culmination models thorough` picks a preset for every phase, and `culmination models --phase design-review thorough` sets one phase apart. The presets are `balanced` (Sonnet), `thorough` (Opus), `budget` (Haiku), `careful-design` (Opus for the design review, Sonnet elsewhere) and `session` (whatever the session runs). The phases are shape, design-review, build, build-review, evaluate and ship; an Engineering review takes its phase from the run it serves. The choice lives in `.culmination/config.json`, which is committed, so a team runs the same models. [`definitions/models.json`](../../definitions/models.json) says which model each level means on each host.

- **Helpers.** Every assignment names its model as `helper.model`, and the PreToolUse hook sets it on the Agent call that starts a Culmination helper, so the lead cannot forget it or pick another. That is the only thing the hook does for the Agent tool: it never refuses or asks, and a failing hook does not stop a helper.
- **Main session.** A running session's model cannot be changed from outside. `phase start` returns `models`, with a `note` when the session runs another model than the phase's: one line for the user with the `/model` command. It informs and never blocks.
- A project that never chose (set up by an older build) keeps every phase on the session's model.

## Cost and usage

`culmination cost` shows what the runs used: tokens with the share of them read from the prompt cache in brackets, reasoning (thinking) tokens, an estimated cost at list prices, work time and helpers, per run, per phase, per feature and for the project (`page` is a table to show the user; `--feature <name>` and `--run <run>` narrow it). The numbers come from Claude Code's own session files, so nothing is sent anywhere and nothing needs setting up; a run whose files are gone shows as not measured, never as zero. The cost is an estimate from the token counts, not a bill: on a subscription nothing is charged per token, so there the tokens are the number to watch. Reasoning tokens are part of the output; Claude Code writes them from 2.1.333, and an older session shows them as not reported. Each run's record, the feature's status page and, in a shared project, the pull request carry the same numbers. `culmination cost --measure` measures older runs whose session files are still on the machine. The page names the models the project chose and has a Models table: one line per phase and model, with its tokens, cached share, reasoning tokens and cost, so mixed models can be read apart (each run's `by_model` holds the same).

## A run left behind

A run whose session ended before it finished stays active: its open attempts keep the session's rules and show in the progress pane. `culmination phase status <run>` lists each open attempt as `unclaimed` (no helper took it), `claimed` (its helper has not been seen to stop) or `stalled` (its helper stopped and left it open). When the user does not want to finish it, `culmination phase abandon <run> --by <user> --reason "<their words>"` ends it as `abandoned` without a checkpoint and closes its open attempts. It is the user's choice, confirmed like `decide`, and refused for a run that has already ended. A review's throwaway checkout is removed; a Build run's worktree and `culmination/<run>` branch are kept with the work. The session's registration lapses once it owns no other active run.

## Install it per project

Culmination is in neither the Claude Code plugin directory nor the Codex one; it comes from its own marketplace, the [`.claude-plugin/marketplace.json`](../../.claude-plugin/marketplace.json) of the public repository [vdemkiv/culmination](https://github.com/vdemkiv/culmination), which also holds the release downloads. Inside Claude Code (2.1.275 or later), in the project:

```text
/plugin marketplace add vdemkiv/culmination
/plugin install culmination@culmination
/plugin install culmination-progress@culmination
```

The plugin's first `culmination` command fetches the build; then have `culmination setup` run once, which shares the plugin with teammates through the project's settings and installs the scanners. The one-line installer does all of that in one go, and is the route for Codex and for CI. From the Git project you want reviewed:

```bash
curl -fsSL https://raw.githubusercontent.com/vdemkiv/culmination/main/install.sh | sh
```

It needs Claude Code, git and curl; everything it fetches is public, so no GitHub account is needed. Nothing is built: [`install.sh`](../../install.sh) adds the marketplace (or refreshes one already known) and installs, or updates, the plugin and its progress mod ([`culmination-progress`](../claude-code-mod/README.md): a pane, status line and band beside the chat) for this project only, fetches the prebuilt `culmination` for your machine into `~/.culmination/bin/<version>/`, runs `culmination setup`, installs every scanner a lens check can run and that is missing (`culmination tools --install`: with Homebrew, else pipx or uv, `npm -g`, `cargo install`, `go install`; never `sudo`; a failure only warns; `CULMINATION_NO_TOOLS=1` skips it; see [what the installer installs](../../README.md#what-the-installer-installs)), then offers to open Claude Code on a first Engineering review of HEAD (`CULMINATION_NO_LAUNCH=1` skips it).

`culmination setup` edits only the project's `.claude/settings.json` and its `.culmination/` folder, and running it again changes nothing. It enables `culmination@culmination` and `culmination-progress@culmination`, disables TaskPlane 1 (`"taskplane@taskplane-marketplace": false`, since 1.x's own PreToolUse hook refuses `culmination …` commands), declares the marketplace (`extraKnownMarketplaces`, GitHub `vdemkiv/culmination`, branch `main`) unless one is declared already (one that still names the private source repository, where the marketplace lived through 2.0.0-alpha.6, is pointed at the public one), and prepares `.culmination/`: its own `.gitignore` keeps `.culmination/local/` (the run state) out of Git, `config.json` records the project as private or shared (`--sharing`, private unless said). A project set up by an older build keeps its state in `.taskplane2/` until its first writing command moves it into `.culmination/local/`. Your user settings and other projects are untouched.

**Teammates.** Commit `.claude/settings.json` and `.culmination/`. A teammate who opens the project in Claude Code and trusts the folder is offered the marketplace and the plugin; the plugin's first `culmination` command fetches the build. They need nothing else, or they can run the same one command.

**T3 Code and other hosts built on the Agent SDK.** Such a host starts Claude Code without its terminal, and then only installed plugins load: one the project's settings enable but nobody installed is not offered, so neither the skills nor the hooks run. The installer installs it for the project; after a bare `culmination setup`, its warnings say when it is missing (`claude plugin install culmination@culmination --scope project`), and when TaskPlane 1 is on in your own settings, whose hooks such a host can still run (`claude plugin disable taskplane@taskplane-marketplace --scope user`). Each choice still needs your typed yes in the thread: a message T3 sends through its own tools says it did not come from you, so it confirms nothing. T3 runs Claude Code in its default permission mode, so commands ask one by one (72 asks for one Shape in the beta.16 test). Your own `.claude/settings.local.json` can allow what a run does all the time; Culmination's hooks still hold every choice for you, and still refuse writes outside a run's paths:

```json
{
  "permissions": {
    "allow": [
      "Bash(culmination:*)",
      "Edit(.culmination/local/results/**)",
      "Edit(.culmination/features/**)",
      "Bash(git status:*)", "Bash(git log:*)", "Bash(git diff:*)", "Bash(git show:*)",
      "Bash(git rev-parse:*)", "Bash(git ls-files:*)",
      "Bash(cat:*)", "Bash(head:*)", "Bash(sed -n:*)", "Bash(rg:*)", "Bash(grep:*)", "Bash(ls:*)", "Bash(wc:*)"
    ]
  }
}
```

An `Edit` rule covers the Write tool too (Claude Code matches no `Write(...)` rule). `.culmination/features/**` is where Shape writes requirements.md, design.md and plan.md; outside a run's own paths Culmination's hooks still refuse those writes. Git reads in a run's worktree, `git -C <worktree> …` and `cd <worktree> && git …`, ask whatever the rules say (52 of 67 asks in the beta.19 test). Culmination's hook now lets those through by itself when every part of the command is a git read in a run's worktree, optionally piped into `head`, `tail` or `wc`; anything else still goes through your rules. Do not add `"Bash(git -C *)"` for them: it would allow every git command written that way, `push` included. Checkpoints arrive as chat text, and T3 may show the thread as completed while it waits for your answer.

**How the binary arrives.** The plugin's SessionStart hook adds its `launcher/` folder to the Bash tool's PATH (through `CLAUDE_ENV_FILE`), so a session opened after the plugin was installed finds `culmination`. The folder is not named `bin/`, which Claude Code would add by itself, because claude.ai and the desktop app's Plugins page refuse a plugin with a top-level `bin/`. `launcher/culmination` is a launcher: it runs the release build matching the plugin's version, fetching `culmination-<version>-<target>.tar.gz` from release `v<version>` of the public repository with curl on first use and checking its SHA-256 (`CULMINATION_DOWNLOAD_URL` names another place that holds `<tag>/<asset>`). The bundle holds the binary with `lenses/`, `definitions/` and `checklists/`, which the binary finds beside itself. `~/.culmination/bin/culmination` links to the build the installer last installed, so the progress mod and Codex, which run outside the Bash tool's PATH, find it; the launcher makes that link only when there is none, so a project whose plugin is an older version never moves it back. Builds exist for macOS (Apple silicon and Intel) and Linux (x86_64 and arm64). The hook wrapper runs the build a project recorded in `.culmination/local/binary.json`, else `culmination` on PATH, else this launcher. `CULMINATION_BIN` overrides both, for a development build.


## Try it

In the project, ask for a review ("Run a Culmination review of HEAD") or to shape a feature ("Shape a login rate limit with Culmination"), then build it ("Build the login feature with Culmination") and, in a fresh session, evaluate it ("Evaluate the login build with Culmination"), and once you accepted that candidate, ship it ("Ship the login feature with Culmination"). Shape asks you questions as it drafts and stops at each checkpoint for your decision.

Culmination stays silent for TaskPlane 1.x, but 1.x's own PreToolUse hook still matches `culmination …` commands and refuses them ("Workflow store is not initialized"), which is why setup disables 1.x for the project. A `.claude/settings.local.json` that enables 1.x again overrides that, and setup warns about it.

`CULMINATION_HOME` points the binary at another folder with `lenses/` and `definitions/`; without it, a release build uses the folder beside itself and a source build its source tree.
