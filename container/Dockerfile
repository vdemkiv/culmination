# Culmination in one image: Claude Code (and Codex) with the culmination
# plugin and build, every scanner a lens runs, Python 3.13, Node, Playwright
# with its browsers, PostgreSQL and MySQL. A run inside it needs nothing
# installed on the machine but a container engine, and Evaluate can prove a
# database or a browser criterion by running it. See README.md beside this
# file for how to run it.
#
#   docker build -t culmination container/
#
# The browsers come with the base image; the Python Playwright below is the
# same version, so it uses them.
# hadolint global ignore=DL3008,DL3003,DL3002,DL3064,DL3066
# Packages follow the base image's Ubuntu release; the last USER is root
# because the entrypoint starts the databases, then drops to the project
# owner; the database password in ENV is the throwaway local one.
FROM mcr.microsoft.com/playwright:v1.66.1-noble

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG CLAUDE_CODE_VERSION=2.1.358
ARG CODEX_VERSION=0.180.0
ARG PLAYWRIGHT_VERSION=1.66.1
ARG UV_VERSION=0.14.0
# The public branch or tag the installer reads Culmination from.
ARG CULMINATION_REF=main

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    PATH=/opt/venv/bin:/home/culmination/.culmination/bin:/home/culmination/.local/bin:/home/culmination/.npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    NPM_CONFIG_PREFIX=/home/culmination/.npm-global \
    UV_PYTHON_INSTALL_DIR=/opt/python \
    UV_PYTHON_INSTALL_MIRROR=https://github.com/astral-sh/python-build-standalone/releases/download \
    UV_SYSTEM_CERTS=1 \
    DISABLE_AUTOUPDATER=1 \
    NODE_USE_SYSTEM_CA=1 \
    PGHOST=127.0.0.1 PGPORT=5432 PGUSER=culmination PGPASSWORD=culmination PGDATABASE=culmination \
    MYSQL_HOST=127.0.0.1 MYSQL_TCP_PORT=3306 MYSQL_USER=culmination MYSQL_PWD=culmination MYSQL_DATABASE=culmination \
    DATABASE_URL=postgres://culmination:culmination@127.0.0.1:5432/culmination \
    MYSQL_URL=mysql://culmination:culmination@127.0.0.1:3306/culmination

# A build behind a TLS-inspecting proxy can hand its CA in as the secret
# "ca"; without it this step does nothing.
RUN --mount=type=secret,id=ca,required=false \
    if [ -s /run/secrets/ca ]; then \
      awk '/BEGIN CERT/{n++} {print > ("/usr/local/share/ca-certificates/build-ca-" n ".crt")}' /run/secrets/ca \
      && update-ca-certificates >/dev/null; \
    fi

# Databases, build headers the usual Python database drivers compile
# against, and the tools the harness and lenses call.
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
      git curl ca-certificates jq ripgrep unzip xz-utils less procps openssh-client \
      build-essential pkg-config libpq-dev default-libmysqlclient-dev libffi-dev libssl-dev \
      postgresql postgresql-contrib mysql-server \
    && rm -rf /var/lib/apt/lists/*

# uv, then Python 3.13 and one virtual environment first on PATH: python,
# python3, pip and the project's tools all mean that one.
RUN arch=$(uname -m) \
    && curl -fsSL "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${arch}-unknown-linux-gnu.tar.gz" \
       | tar -xz -C /usr/local/bin --strip-components=1 \
    && uv python install 3.13 \
    && uv venv --python 3.13 --seed /opt/venv \
    && /opt/venv/bin/pip install -q --no-cache-dir "playwright==${PLAYWRIGHT_VERSION}" pytest

RUN useradd -m -u 2000 -s /bin/bash culmination \
    && chown -R culmination:culmination /opt/venv /opt/python \
    && mkdir -p /etc/claude-code

COPY --chmod=0755 entrypoint.sh /usr/local/bin/culmination-container
COPY --chmod=0755 deps.sh /usr/local/bin/culmination-deps

USER culmination
WORKDIR /home/culmination

# Claude Code and Codex, user-wide. Claude Code runs with no permission
# prompts here: the container is the boundary, and Culmination's hooks still
# hold every run to its paths and its harness. It refuses that mode as root,
# which is why everything runs as the culmination user.
RUN npm install -g --no-audit --no-fund "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" "@openai/codex@${CODEX_VERSION}" \
    && mkdir -p ~/.claude \
    && printf '%s\n' '{"permissions":{"defaultMode":"bypassPermissions"},"skipDangerousModePermissionPrompt":true}' > ~/.claude/settings.json \
    && printf '%s\n' '{"hasCompletedOnboarding":true,"bypassPermissionsModeAccepted":true}' > ~/.claude.json

# Culmination through its public installer, in a throwaway project: that
# fetches the build into ~/.culmination/bin and installs every scanner, so a
# run never stops to install one. Each project gets its plugin when the
# container starts in it.
RUN git config --global user.name culmination \
    && git config --global user.email culmination@localhost \
    && git config --global init.defaultBranch main \
    && mkdir /tmp/seed && cd /tmp/seed && git init -q && git commit -q --allow-empty -m seed \
    && curl -fsSL "https://raw.githubusercontent.com/vdemkiv/culmination/${CULMINATION_REF}/install.sh" \
       | CULMINATION_REF=${CULMINATION_REF} CULMINATION_HOST=claude CULMINATION_SHARING=private CULMINATION_MODELS=balanced CULMINATION_NO_LAUNCH=1 sh \
    && cd / && rm -rf /tmp/seed \
    && culmination --version && culmination tools --format lines | tail -n 3

USER root
ENTRYPOINT ["/usr/local/bin/culmination-container"]
CMD ["bash"]
