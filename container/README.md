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
the Mac and pass it in:

```sh
claude setup-token                       # opens the browser once; prints the token
export CLAUDE_CODE_OAUTH_TOKEN=<token>   # or ANTHROPIC_API_KEY for API billing
```

The token goes in only when a container starts (`-e`), never into an image:
the image holds no token, and its build takes none. Never pass one with
`--build-arg`, `ENV` or `COPY` in a Dockerfile built from this image, and
never `docker commit` or push a container that has run: a sign-in made inside
it (`/login`) is stored in that container's files.

## Run

Start it in the project folder, mounted at the same path so paths in
`.culmination/` stay true on both sides:

```sh
cd ~/code/my-project
docker run -it --rm -v "$PWD":"$PWD" -w "$PWD" \
  -e CLAUDE_CODE_OAUTH_TOKEN \
  -e GIT_AUTHOR_NAME="Your Name" -e GIT_AUTHOR_EMAIL=you@example.com \
  -e GIT_COMMITTER_NAME="Your Name" -e GIT_COMMITTER_EMAIL=you@example.com \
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
