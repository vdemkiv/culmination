# Culmination

Culmination takes a feature from idea to an evaluated, reviewed candidate inside Claude Code or Codex: Shape, Build, Evaluate and Engineering review, each held to its rules by one harness. It is for teams and product managers who want to build better and faster, with best practices built in and the review done before a pull request reaches a person.

This repository is where Culmination is installed from: its plugin marketplace, the plugin's skills and hooks, the installer, and the prebuilt downloads under [Releases](https://github.com/vdemkiv/culmination/releases). The first beta is available for macOS and Linux.

Multi-repository support is experimental. Start with a private project and review the proposed repositories, checks and changes at each decision. A passing check alone does not authorize delivery. Protected GitHub Actions deployment and cloud identity still need live validation.

**Upgrading from alpha.24** — Update all hosts that share a checkout before resuming work. Beta.1 upgrades local state to format 44. Older binaries cannot open upgraded state. Run `culmination state info` and `culmination state migrate --dry-run` to inspect the upgrade first. Start the end-to-end trial in a fresh project.

## Install

### Claude Code

Inside Claude Code (2.1.275 or later), in your project:

```text
/plugin marketplace add vdemkiv/culmination
/plugin install culmination@culmination
/plugin install culmination-progress@culmination
```

The second plugin is optional: it shows progress beside the chat. Then ask Claude to run `culmination setup` once. The first `culmination` command downloads the build for your machine (macOS and Linux, Apple silicon, arm64 and x86_64) and checks its SHA-256; `culmination setup` records the plugins in the project's `.claude/settings.json`, so teammates who open the project are offered them, prepares `.culmination/`, and installs the scanners the checks run.

Then ask: **Run a Culmination review of HEAD**.

### Claude desktop app

Open **Plugins**, then **Add > Add marketplace > Add from a repository**, enter `vdemkiv/culmination` and add the `culmination` plugin (and `culmination-progress` if you want progress beside the chat). Then open a new session on your project in the **Code** tab and ask Claude to run `culmination setup`. Culmination runs in the Code tab; it does nothing in a plain chat.

### Codex, CI, or everything in one line

From the Git project you want reviewed:

```sh
curl -fsSL https://raw.githubusercontent.com/vdemkiv/culmination/main/install.sh | sh
```

It sets up every host it finds (Claude Code, Codex), fetches the build, runs the setup and installs the scanners, never with `sudo`. Running it again is safe. For an unattended run, these answer everything it would ask:

| Variable | What it does |
|---|---|
| `CULMINATION_HOST=claude` or `codex` | Set up one host only |
| `CULMINATION_SHARING=private` or `shared` | Whether progress is shared through pull requests |
| `CULMINATION_MODELS=balanced`, `thorough`, `budget`, `careful-design` or `session` | Which models the phases' helpers run on (default `balanced`, Sonnet 5.5); `culmination models` changes it later, also per phase |
| `CULMINATION_NO_TOOLS=1` | Do not install scanners now (`culmination tools --install` does it later) |
| `CULMINATION_NO_LAUNCH=1` | Do not offer the first review at the end |

Set a variable on the `sh` side of the pipe: `curl ... | CULMINATION_NO_TOOLS=1 sh`.

### What the installer installs

| What | Where |
|---|---|
| The `culmination` plugin and its `culmination-progress` mod | Claude Code, for this project only |
| The same plugin, and a `culmination` link on your PATH | Codex, for your user |
| The prebuilt `culmination` for your machine | `~/.culmination/bin/<version>/` |
| The project's settings and its own folder | `.claude/settings.json`, `.culmination/` |
| The scanners the checks run (gitleaks, semgrep, shellcheck, ruff and others; `culmination tools` lists them) | Your package manager's usual place, or `~/.local/bin` |
### Or everything in a container

`ghcr.io/vdemkiv/culmination` holds Claude Code, Codex, Culmination, every
scanner, Python 3.13, Playwright with its browsers, PostgreSQL and MySQL. It
needs nothing else on your machine, and on a Mac no Docker Desktop
(Colima is enough). Claude Code signs in with a `CLAUDE_CODE_OAUTH_TOKEN`
given at start; Codex with a mounted ChatGPT sign-in folder or an API key.
See [container/README.md](container/README.md).

## Use it

In Claude Code the phases are `/culmination:shape`, `/culmination:build`, `/culmination:evaluate`, `/culmination:review` and `/culmination:ship`, or just ask in your own words. See [the Claude Code plugin](adapters/claude-code/README.md) for the hooks and the rules of a run, and [Codex](adapters/codex/README.md) for what differs there.

## What Culmination records

- `.culmination/features/` holds each feature's run records, meant to be committed: your requests, the requirements, the decisions and the notes you give with them, word for word. With sharing on, the same words go into the feature's pull request. Leave out names or private details you would not commit.
- `.culmination/local/` is never committed. Its `host.sqlite3` keeps, for the sessions that ran a phase, a digest of your latest prompts (never the words), the reasons a command was refused, subagent ids and where the host keeps each session's transcript. Nothing prunes it: delete the file whenever no run is active, and nothing a later run needs is lost.

## Problems and questions

Open an [issue](https://github.com/vdemkiv/culmination/issues).

## Terms

Culmination is a commercial product. Copyright Volodymyr Demkiv, all rights reserved. During the beta you may install and use it free of charge. The files here and the downloads are not open source. Its predecessor, [TaskPlane 1](https://github.com/vdemkiv/taskPlane), stays open source under its own name.
