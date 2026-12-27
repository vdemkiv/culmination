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

## Sign in once

The container cannot read your Mac's keychain. Make a long-lived token on
the Mac once, and keep it in a file only you can read, outside every project:

```sh
curl -fsSLo ~/.local/bin/culmination-docker https://raw.githubusercontent.com/vdemkiv/culmination/main/container/culmination-docker
chmod +x ~/.local/bin/culmination-docker
claude setup-token                       # opens the browser once; prints the token
culmination-docker --init                # paste it; saved to ~/.culmination/docker.env, mode 600
```

For Codex, add an OpenAI API key to the same file once:

```sh
culmination-docker --init codex          # paste the key; saved as OPENAI_API_KEY
```

Or keep the tokens in environment variables instead of the file (for
example from your password manager or a CI secret): `culmination-docker`
passes `CLAUDE_CODE_OAUTH_TOKEN`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` and
`CODEX_API_KEY` on by name when they are exported, so the values appear on no
command line. File and variables can be mixed:

```sh
export CLAUDE_CODE_OAUTH_TOKEN=...       # Claude Code
export OPENAI_API_KEY=...                # Codex
culmination-docker                       # either host, no token file needed
```

`CULMINATION_DOCKER_ENV` names another file. It holds `NAME=value` lines,
so the same file can carry `ANTHROPIC_API_KEY` (API billing) and your Git
identity (`GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`,
`GIT_COMMITTER_EMAIL`). `culmination-docker` refuses a file that others can
read or that sits inside the project.

The token goes in only when a container starts (`--env-file`), never into
an image: the image holds no token, and its build takes none. Never pass
one with `--build-arg`, `ENV` or `COPY` in a Dockerfile built from this
image, and never `docker commit` or push a container that has run: a
sign-in made inside it (`/login`) is stored in that container's files.

## Run

In the project folder:

```sh
cd ~/code/my-project
culmination-docker                       # Claude Code; or culmination-docker bash
culmination-docker codex                 # Codex: the container sets Culmination up for Codex
```

`codex` as the command sets the container up for Codex (signed in from
`OPENAI_API_KEY`, its sign-in kept only in that container); `CULMINATION_HOST=both`
sets up both hosts.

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
