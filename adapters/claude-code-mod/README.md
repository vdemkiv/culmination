# Culmination progress mod

Shows Culmination progress where you already work, inside Claude Code:

- **A pane beside the chat** (`/culmination` opens it; it opens by itself when a run is active): each run's phase, stage, tasks accepted out of total, reviews still to go, open and stalled attempts, and a highlighted line when a checkpoint waits for your decision.
- **The status line:** one line for the run that needs you, or the active run.
- **A band above the prompt** only when a checkpoint waits on you.

It reads only what `culmination phase list` and `culmination phase status` print, every 3 seconds, and keeps no state of its own.

## Install it

The Culmination installer (see [the plugin's README](../claude-code/README.md#install-it-per-project)) installs it with the plugin. By hand, it needs Claude Code 2.1.275 or later and the `culmination` marketplace added first (`claude plugin marketplace add vdemkiv/culmination`). Then, from the project:

```bash
claude plugin install culmination-progress@culmination --scope project
```

or, inside Claude Code: `/plugin install culmination-progress@culmination`.

## Which culmination it runs

It runs `culmination phase list` and `phase status`, read-only, in the project, choosing the build in the hook wrapper's order, so it always reads a project with the build its runs were started with: `CULMINATION_BIN` when set; else the build recorded in the project's `.culmination/local/binary.json`, while it is executable; else `culmination` on PATH; else `~/.culmination/bin/culmination` (under `CULMINATION_INSTALL_DIR` when set), the link to the build the installer last installed. Nothing needs to be on PATH. These reads never create or upgrade a project's state.

The mod runs that program on a timer without a permission prompt, as any installed mod's `$.process.run` does, so install it only from a marketplace you trust, and know that `CULMINATION_BIN` or a project's `binary.json` decides what it runs.

When it cannot read, the pane says why: Culmination is not installed yet (nothing found), the build found cannot be run, `culmination` timed out, printed no JSON, failed with an exit code and its first error line, or refused, with its reason. A run whose status cannot be read keeps its last view, marked "Status unavailable", and the other runs stay. In a project with no Culmination runs, the pane says so and the status line stays empty.

Open attempts are shown as open, and as stalled when their helper stopped and left them open (from `phase status`'s `open_attempts`); the pane never claims work is in progress that nobody is doing. Ended runs, abandoned ones included, are listed under "Ended".

## Try it from a checkout

```bash
claude --plugin-dir adapters/claude-code --plugin-dir adapters/claude-code-mod
```

## Check it

```bash
claude plugin validate adapters/claude-code-mod
claude plugin test adapters/claude-code-mod
```
