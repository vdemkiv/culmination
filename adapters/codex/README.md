# Culmination for Codex

Codex is the second host. It runs the same phases (Shape, Build, Evaluate, Engineering review) on the same harness as Claude Code, and it loads the same plugin folder: [`adapters/claude-code`](../claude-code/README.md). Nothing is copied. That folder carries a second manifest and a second hooks file for Codex, and the skills, the `culmination` launcher and the hook wrapper are shared:

| File | What it is |
| --- | --- |
| `.agents/plugins/marketplace.json` (repository root) | The marketplace Codex reads. It offers one plugin, `culmination`, from `./adapters/claude-code`. |
| `adapters/claude-code/.codex-plugin/plugin.json` | The Codex manifest: the shared `skills/` and `hooks/codex.json`. Its version equals the Claude Code manifest's (a test checks). |
| `adapters/claude-code/hooks/codex.json` | The Codex hooks. Each event calls `launcher/culmination-hook <event> codex`, which runs `culmination hook <event> --host codex`. |
| `crates/culmination-cli/src/codex.rs` | The only host-specific code: what Codex does differently, below. |

## Install it

Culmination is not in the Codex plugin directory (it does not accept plugins with hooks), so the one-line installer is the route for Codex. From the Git project:

```bash
curl -fsSL https://raw.githubusercontent.com/vdemkiv/culmination/main/install.sh | sh
```

It sets up every host it finds (`CULMINATION_HOST=codex` picks Codex alone). For Codex it adds the marketplace, installs the plugin, fetches the prebuilt `culmination`, links it into a folder on your PATH (Codex does not add a plugin's `bin/`), and prepares the project's `.culmination/` folder (its own `.gitignore` keeps the local run state in `.culmination/local/` out of Git). By hand: `codex plugin marketplace add vdemkiv/culmination --ref main`, then `codex plugin add culmination@culmination`.

Three things differ from Claude Code:

- **Plugins are per user.** Codex keeps them in `~/.codex/config.toml`, so the plugin is on in all your projects. Its hooks govern sessions that start or adopt a run, and in a project without `.culmination/local/state.sqlite3` the wrapper does not run the binary at all. Each teammate runs the install command once.
- **Hooks need your trust.** Codex asks you once to review a plugin's hooks before it runs them. Until then Culmination's rules do not apply.
- **The sandbox protects `.git`, and no phase writes there.** Culmination keeps what the runs commit in its own repository, `.culmination/local/repo.git`, which borrows the project's objects: Shape's snapshots, a Build run's branch `culmination/<run>` and its worktree, and the clone each review reads. So Shape, Build, Evaluate and a review all run start to finish inside Codex's `workspace-write` sandbox, with nothing to approve. A Build run's branch is copied into your repository whenever a Culmination command can write `.git`; inside the sandbox it cannot, so the Build checkpoint says the branch is not in your repository yet and gives the one command that fetches it (`git fetch .culmination/local/repo.git +refs/heads/culmination/<run>:refs/heads/culmination/<run>`). Ship reaches GitHub and still needs the network.
- **A browser may not start in the sandbox.** On macOS, Codex's `workspace-write` sandbox stops Chromium from starting even when it is installed. `culmination browser` shows whether one starts here. A check that hits this is recorded as unknown, with a result that opens "this host could not start a browser", never as a fail. Run that check, or `culmination phase verify`, again with approval to run outside the sandbox; if this host cannot run a browser at all, the user waives the check after verify (`culmination phase waive <run> '<check>' --task <task>`), and its criterion stays unproven for Evaluate. Running Codex in the Culmination Docker image avoids it: the image has its browsers and no host sandbox.
- **A new Shape after Evaluate starts from the candidate.** The candidate's branch is only in Culmination's own repository while `.git` is read-only. For one repository, Evaluate's accept-report reply (`next.shape_start.command`, also in `culmination phase status`) starts the Shape at the candidate's commit with no `.git` write. For a product, the reply lists each repository's `git fetch` and `git switch` commands: the user runs them once outside the sandbox, then the Shape starts.
- **Scanners have no network in the sandbox.** semgrep reads its rules from `~/.culmination/cache`, which the installer and `culmination tools --install` fill and a check refreshes weekly when it can.

## What Codex does differently

Seen live in Codex CLI 0.171. Its hook payloads carry the same fields as Claude Code's: `session_id` is the main thread, also on a subagent's calls, which add `agent_id` (the subagent's thread). So ownership, isolation and every rule in [the Claude Code adapter](../claude-code/README.md#hooks) apply unchanged.

- **Owner.** Codex sets `CODEX_THREAD_ID` in the commands it runs, the id its hooks send as `session_id`. `phase start` records it as the run's owner. When one host was started from inside the other, both ids are set and Codex's wins; `--session <id>` overrides.
- **File edits.** Codex changes files with one tool, `apply_patch`, whose input is the patch text. Every file the patch adds, updates, deletes or moves to is judged as a file write; one file outside the allowed paths refuses the whole patch. Result files are written the same way.
- **Your choices.** A Codex hook cannot ask: it ignores `ask` and runs the call. So `culmination phase decide`, `dispose`, `amend`, `waive`, `allow-run` and `correct-check` are refused the first time, with the exact choice quoted for the agent to show you. Reply with just `yes`, `approve` or `allow` to authorize that exact command once. A different command, a negative or ambiguous answer, or a second message requires fresh confirmation.
- **Helper commands.** The hook adds `--agent <agent_id>` to a helper's `submit`, `check` and `claim`. Codex honours a rewritten command only together with `allow`, so that one command is also allowed.
- **Waiting.** Run `culmination phase wait <run> --launched <active attempt IDs>` with a ten-minute shell timeout. On Codex set `yield_time_ms` to 600000 on both the outer `functions.exec` (first line `// @exec: {"yield_time_ms": 600000}`) and inner `tools.exec_command`. If the host yields early, resume the same cell with `functions.wait` or the same shell session with `write_stdin` and an empty input, using the longest supported wait. A cell or session ID means the wait is still running. Never launch a duplicate wait or switch to polling agents.
- **Fresh helpers.** Without `fork_turns: "none"` a spawned helper inherits the lead's history: in the alpha.22 Terra chain the median helper's first request held 307K cached tokens. The skills tell the lead to spawn helpers with no history.
- **Helpers.** Codex does not load the plugin's agent types (`agents/` is Claude Code's format), so a phase starts a plain Codex subagent and has it run `culmination helper lens-helper` or `culmination helper task-helper` first: the same instructions, printed by the binary. Every assignment names that command in `helper.instructions`. The hooks hold such a helper by the session's run, as before; the lens helper's read-only-by-type rule needs the agent type and so applies on Claude Code only. Not yet seen live in Codex.
- **Governed tools.** PreToolUse runs for `Bash`, `apply_patch` and every `mcp__` tool. PostToolUse records successful index and code map lookups through `Bash`. Codex's reading, planning and agent tools never start either hook.
- **No phase agent.** Codex does not load plugin agent types, so the session follows each phase skill itself and goes on to the next phase in the same session when `decide` returns `handoff`; the user does nothing between phases.
- **Resuming a run.** After `/clear` a new thread owns no run. Use `culmination phase list` to find it. Resume with `codex resume <owner>` or have the new main thread run `culmination phase adopt <run>` for any active run, including one at a checkpoint or awaiting verification. Show the held choice and repeat it unchanged only after the user types `yes`. The new thread becomes the sole owner and keeps the completed reviews. A checkpoint decision needs a separate `yes`.
- **Reading files.** Codex reads through the shell. While a review is in progress the shell is held to plain inspection (`cat`, `head`, `tail`, `nl`, `rg`, `git` reads and the like). Of `sed`, only printing a line range is allowed (`sed -n '10,40p' file`), since Codex reads files that way; every other `sed` is refused.
- **Models.** The same choice applies (`culmination models`): an assignment's `helper.model` names the Codex model of its phase (`gpt-6.2-astra` for thorough; balanced and budget name no Codex model, so those phases stay on the model the Codex session was started on, because only Astra has a measured run). Codex's hooks do not see a helper start, so the lead passes the model on where Codex lets a subagent run on another model; whether it does is not yet seen live. `phase start` says in one line when the session runs another model than the phase's.
- **Cost and usage.** `culmination cost` reads Codex's rollout files under `$CODEX_HOME/sessions` (default `~/.codex/sessions`): the running token totals Codex writes there, with the cached share and the reasoning tokens Codex reports, priced at OpenAI's list prices. A model missing from `definitions/prices.json` is counted in tokens and has no cost estimate.

There is no progress pane for Codex; the `culmination-progress` mod is Claude Code only.

## Working on it

`codex plugin marketplace add <this checkout>` uses the local folder as the marketplace; run `codex plugin remove culmination@culmination` and `codex plugin add culmination@culmination` after a change, since Codex copies the plugin into its cache. `CULMINATION_BIN` points the hooks at a development build. For a scripted run, `codex exec --dangerously-bypass-hook-trust` runs the hooks without the trust question.
