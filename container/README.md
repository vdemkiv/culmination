# Culmination in a container

One image with everything a Culmination run needs, so nothing but a container
engine is installed on your machine:

- Claude Code and Codex, with the culmination plugin and build;
- every scanner a lens check runs, 17 of 17 (`culmination tools`), so a run
  never stops to install one;
- the toolchains the checks need: Python 3.13 (`python`, `pip` and the
  project's tools are one virtual environment, with pytest and mypy), Node
  with eslint and tsc, Go, Rust with cargo, Terraform, Git;
- Playwright with Chromium, Firefox and WebKit, for Python and Node;
- PostgreSQL and MySQL, started with the container, so Evaluate can prove a
  database or a browser criterion by running it.

Claude Code runs in it with no permission prompts: the container is the
boundary, and Culmination's hooks still hold every run to its paths and its
harness. Only mount the projects you want worked on, never your home folder.

## Get a container engine (Mac without Docker)

Colima runs containers on a Mac with no Docker Desktop and no sudo:

```sh
brew install colima docker
colima start --cpu 6 --memory 12 --disk 100 --vm-type vz --mount-type virtiofs
```

Colima shares your home folder with the containers; keep the projects under
it. `colima stop` stops it, `colima start` starts it again.

## Get the image

```sh
docker pull ghcr.io/vdemkiv/culmination:latest     # or :<version>, e.g. :2.0.0-beta.26
```

or build it here (about 10 minutes, the same image):

```sh
docker build -t ghcr.io/vdemkiv/culmination:latest https://github.com/vdemkiv/culmination.git#main:container
```

## Sign in

The container has no sign-in of its own and cannot read your Mac's
keychain. It signs in each time it starts, from what you hand it at
`docker run`. The image never holds a token or a sign-in, and its build
takes none.

| Host | What it needs | How it gets in |
| --- | --- | --- |
| Claude Code | `CLAUDE_CODE_OAUTH_TOKEN` (from `claude setup-token`), or `ANTHROPIC_API_KEY` for API billing | an environment variable at `docker run`: from the token file (`--env-file`) or exported in your shell (`-e NAME`) |
| Codex, signed in with ChatGPT | no variable: a Codex home folder holding `auth.json` | that folder mounted, writable, as `/home/culmination/.codex` |
| Codex, with an API key | `OPENAI_API_KEY` or `CODEX_API_KEY` | an environment variable, like Claude's; the container signs Codex in with it at start |
| GitHub (optional: backlog claims, closing issues) | `GH_TOKEN` (`gh auth token` prints yours) | exported in your shell only (`export GH_TOKEN=$(gh auth token)`), never saved to the token file; `gh` reads it, git pushes use `gh` as their credential helper, and dependency installs never see it |

### Claude Code: a token at start

Make a long-lived token on the Mac once, and keep it in a file only you can
read, outside every project:

```sh
curl -fsSLo ~/.local/bin/culmination-docker https://raw.githubusercontent.com/vdemkiv/culmination/main/container/culmination-docker
chmod +x ~/.local/bin/culmination-docker
claude setup-token                       # opens the browser once; prints the token
culmination-docker --init                # paste it; saved to ~/.culmination/docker.env, mode 600
```

`culmination-docker` refuses to start Claude Code without
`CLAUDE_CODE_OAUTH_TOKEN` or `ANTHROPIC_API_KEY`.

### Codex signed in with ChatGPT: mount a sign-in folder

Codex needs no environment variable for this. It reads its sign-in from
`auth.json` in its home folder (`~/.codex`, which is
`/home/culmination/.codex` in the container), so you mount a folder that
holds one. Three rules for that folder:

- **Use a separate test folder, not your own `~/.codex`.** Setting up
  Culmination for Codex in the container writes into the folder it is given
  (`config.toml`, the plugin, hook trust), and the runs write their sessions
  there. A separate folder keeps all of that, and your own Codex settings,
  apart.
- **Mount it writable.** Codex refreshes the ChatGPT token by itself and
  writes the new one back to `auth.json`; a read-only folder stops working
  once the token expires. Do not mount the file alone: mount the folder.
- **Keep it like a password.** `auth.json` is your ChatGPT sign-in. Keep the
  folder outside every project (mode 700), and never copy it into an image.

Make the folder once on the Mac, signed in with ChatGPT:

```sh
mkdir -p ~/.culmination/codex-home && chmod 700 ~/.culmination/codex-home
printf 'cli_auth_credentials_store = "file"\n' > ~/.culmination/codex-home/config.toml
CODEX_HOME=~/.culmination/codex-home codex login          # ChatGPT sign-in in the browser
CODEX_HOME=~/.culmination/codex-home codex login status   # "Logged in using ChatGPT"
```

The `config.toml` line makes Codex write `auth.json` into the folder rather
than into the keychain, which the container cannot read. With no Codex on
the Mac, sign the folder in from the container instead (a code to enter in
the browser, where your ChatGPT account allows device sign-in):

```sh
docker run -it --rm -v ~/.culmination/codex-home:/home/culmination/.codex \
  -w /home/culmination/.codex ghcr.io/vdemkiv/culmination:latest codex login --device-auth
```

Then start a run with the folder mounted (from the project folder):

```sh
docker run -it --rm -v "$PWD":"$PWD" -w "$PWD" \
  -v ~/.culmination/codex-home:/home/culmination/.codex \
  -e CULMINATION_HOST=codex \
  ghcr.io/vdemkiv/culmination:latest codex
```

`culmination-docker` does not mount a Codex folder: `culmination-docker codex`
asks for an API key (below), so use `docker run` as above for a ChatGPT
sign-in. The folder must belong to the same user as the project folder (on a
Mac with Colima both are yours), since the container works as the owner of
the project folder. Pass no `OPENAI_API_KEY` or `CODEX_API_KEY` to a
container with the folder mounted: with a key the container signs Codex in
with it and overwrites the ChatGPT sign-in in `auth.json`. For
`CULMINATION_HOST=both`, add `--env-file ~/.culmination/docker.env` for
Claude's token.

### Codex with an API key

`culmination-docker` supports an OpenAI API key (API billing) instead of a
ChatGPT sign-in. Add it to the token file once:

```sh
culmination-docker --init codex          # paste the key; saved as OPENAI_API_KEY
culmination-docker codex                 # signs Codex in with the key at start
```

At start the container runs `codex login --with-api-key` with
`OPENAI_API_KEY` (or `CODEX_API_KEY`). That sign-in lives only in that
container's home, which `--rm` deletes: never in the image or the project.

### Variables instead of the file

Keep the tokens in environment variables instead of the file (for example
from your password manager or a CI secret): `culmination-docker` passes
`CLAUDE_CODE_OAUTH_TOKEN`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` and
`CODEX_API_KEY` on by name when they are exported, so the values appear on no
command line. File and variables can be mixed:

```sh
export CLAUDE_CODE_OAUTH_TOKEN=...       # Claude Code
export OPENAI_API_KEY=...                # Codex with an API key
culmination-docker                       # either host, no token file needed
```

`CULMINATION_DOCKER_ENV` names another file. It holds `NAME=value` lines,
so the same file can carry `ANTHROPIC_API_KEY` (API billing) and your Git
identity (`GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`,
`GIT_COMMITTER_EMAIL`). `culmination-docker` refuses a file that others can
read or that sits inside the project.

### Never in an image

Tokens go in only when a container starts (`--env-file`, `-e`) and the Codex
sign-in only as a mounted folder (`-v`), never into an image: the image
holds no token, and its build takes none. Never pass one with `--build-arg`,
`ENV` or `COPY` in a Dockerfile built from this image, never copy a Codex
home into one, and never `docker commit` or push a container that has run: a
sign-in made inside it (`/login`, `codex login`) is stored in that
container's files.

## Run

In the project folder:

```sh
cd ~/code/my-project
culmination-docker                       # Claude Code; or culmination-docker bash
culmination-docker codex                 # Codex: the container sets Culmination up for Codex
```

`codex` as the command sets the container up for Codex, signed in with the
API key from the token file (for a ChatGPT sign-in, use the `docker run`
command in [Codex signed in with ChatGPT](#codex-signed-in-with-chatgpt-mount-a-sign-in-folder));
`CULMINATION_HOST=both` sets up both hosts.

It mounts the folder at the same path, so paths in `.culmination/` stay
true on both sides. Without the script, the same run is:

```sh
docker run -it --rm -v "$PWD":"$PWD" -w "$PWD" \
  --env-file ~/.culmination/docker.env \
  ghcr.io/vdemkiv/culmination:latest claude
```

At start it:

1. starts PostgreSQL and MySQL: user `culmination`, password `culmination`,
   database `culmination` (PostgreSQL superuser, every MySQL privilege), on
   127.0.0.1:5432 and :3306. `PGHOST`, `PGUSER`, `PGPASSWORD`, `PGDATABASE`,
   `DATABASE_URL`, `MYSQL_HOST`, `MYSQL_USER`, `MYSQL_PWD` and `MYSQL_URL` are
   set; pass the project's own variables with `-e` (for example
   `-e DB=postgres -e DB_HOST=127.0.0.1 -e DB_USER=culmination -e DB_PASSWORD=culmination -e DB_NAME=culmination`).
   `-e PGPORT=` and `-e MYSQL_TCP_PORT=` move them;
2. installs the project's dependencies (`culmination-deps`): each
   `requirements*.txt` (or the package itself from `pyproject.toml`), and
   `npm ci` where there is a `package-lock.json`;
3. sets up Culmination in the project (the installer, without the scanners,
   which are in the image).

A product of several repositories: start it in the folder that holds them
(or in the product root, with the repositories inside it); each Git
repository directly inside is set up the same way.

Files it writes are yours: it works as the owner of the folder it starts in.
`-e CULMINATION_SKIP_DEPS=1` and `-e CULMINATION_SKIP_SETUP=1` skip steps 2
and 3. Keep the dependencies between runs with
`-v culmination-venv:/opt/venv`.

## Bake a project's dependencies into an image

```dockerfile
FROM ghcr.io/vdemkiv/culmination:latest
COPY requirements*.txt /deps/
RUN culmination-deps /deps
```
