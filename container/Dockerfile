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
ARG GO_VERSION=1.27.5

# The Go scanners, compiled on the build machine for the image's platform:
# Go cross-compiles, so the arm64 image no longer builds them under
# emulation (that alone took over an hour).
FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-bookworm AS gotools
ARG TARGETOS
ARG TARGETARCH
ARG GOSEC_VERSION=v2.31.0
ARG GOVULNCHECK_VERSION=v1.11.0
ARG DUPL_VERSION=v1.1.0
# The same optional "ca" secret as below, for a build behind a TLS proxy.
RUN --mount=type=secret,id=ca,required=false \
    if [ -s /run/secrets/ca ]; then \
      cat /etc/ssl/certs/ca-certificates.crt /run/secrets/ca > /tmp/ca.pem && export SSL_CERT_FILE=/tmp/ca.pem; \
    fi \
    && mkdir -p /out \
    && for m in "github.com/securego/gosec/v2/cmd/gosec@${GOSEC_VERSION}" \
                "golang.org/x/vuln/cmd/govulncheck@${GOVULNCHECK_VERSION}" \
                "github.com/mibk/dupl@${DUPL_VERSION}"; do \
         GOBIN= GOPATH=/tmp/gp CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go install -trimpath "$m" || exit 1; \
       done \
    && find /tmp/gp/bin -type f -exec cp {} /out/ \; && ls /out

FROM mcr.microsoft.com/playwright:v1.66.1-noble

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# The month of the build. The toolchain and system layers below are cached
# between releases (issue 178); a new month rebuilds them, so the image
# picks up apt and rustup security updates at least monthly (the FROM
# images are fixed tags: bump them to take a new base).
ARG BASE_REFRESH=unset

ARG CLAUDE_CODE_VERSION=2.1.358
ARG CODEX_VERSION=0.180.0
ARG PLAYWRIGHT_VERSION=1.66.1
ARG UV_VERSION=0.14.0
ARG ESLINT_VERSION=10.17.0
ARG TYPESCRIPT_VERSION=7.1.2
ARG GO_VERSION
ARG TERRAFORM_VERSION=1.17.3
ARG TERRAFORM_SHA256_AMD64=c020da3e2b9e6ab1484119034bfe4233aa2b1669fc10e2455edded020ccd0510
ARG TERRAFORM_SHA256_ARM64=f776c79bfd8ab9c2ddef36a2a2c27b8b44f9cd0ab56f7e6ce1e39e5884a985db
ARG CARGO_AUDIT_VERSION=0.23.0
ARG CARGO_AUDIT_SHA256_AMD64=b77993532b253fcbf550996d7716465ec3d734d4e74e7f87bfb65a19add0fb59
ARG CARGO_AUDIT_SHA256_ARM64=00eff3158429b9629abe8748e971f29f99ee53d4cff54a25072cbb15167bdda8
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    PATH=/opt/venv/bin:/home/culmination/.culmination/bin:/home/culmination/.local/bin:/home/culmination/.npm-global/bin:/usr/local/go/bin:/opt/gopath/bin:/opt/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    NPM_CONFIG_PREFIX=/home/culmination/.npm-global \
    UV_PYTHON_INSTALL_DIR=/opt/python \
    GOPATH=/opt/gopath GOTOOLCHAIN=local CHECKPOINT_DISABLE=1 \
    CARGO_HOME=/opt/cargo RUSTUP_HOME=/opt/rustup \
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
# against, and the tools the harness and lenses call. gh claims backlog
# items and closes their issues; it signs in only from GH_TOKEN at start.
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
      git gh curl ca-certificates jq ripgrep unzip xz-utils less procps openssh-client \
      build-essential pkg-config libpq-dev default-libmysqlclient-dev libffi-dev libssl-dev \
      postgresql postgresql-contrib mysql-server \
    && rm -rf /var/lib/apt/lists/*

# The culmination user. Everything below is written world-writable
# (umask 0000): the entrypoint gives this user the uid of the project's
# owner, and nothing then has to be re-owned at start.
RUN useradd -m -u 2000 -s /bin/bash culmination \
    && chmod 0777 /home/culmination \
    && mkdir -p /opt/venv /opt/python /opt/gopath /opt/cargo /opt/rustup /etc/claude-code \
    && chmod 0777 /opt/venv /opt/python /opt/gopath /opt/cargo /opt/rustup

# uv, then Python 3.13 and one virtual environment first on PATH: python,
# python3, pip and the project's tools all mean that one.
RUN umask 0000 && arch=$(uname -m) \
    && curl -fsSL "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${arch}-unknown-linux-gnu.tar.gz" \
       | tar -xz -C /usr/local/bin --strip-components=1 \
    && uv python install 3.13 \
    && uv venv --python 3.13 --seed /opt/venv \
    && /opt/venv/bin/pip install -q --no-cache-dir "playwright==${PLAYWRIGHT_VERSION}" pytest mypy

# Go, Rust and Terraform: the toolchains the Go, Rust and infrastructure
# checks need. Go comes from the Go module proxy, Rust from rustup. Their
# scanners come ready-made: cargo-audit as its released binary (checksum
# checked), the Go ones from the gotools stage above, so the installer below
# finds them and compiles nothing.
RUN umask 0000 && case $(uname -m) in x86_64) a=amd64 r=x86_64 t=$TERRAFORM_SHA256_AMD64 c=$CARGO_AUDIT_SHA256_AMD64 ;; aarch64) a=arm64 r=aarch64 t=$TERRAFORM_SHA256_ARM64 c=$CARGO_AUDIT_SHA256_ARM64 ;; esac \
    && curl -fsSL -o /tmp/go.zip "https://proxy.golang.org/golang.org/toolchain/@v/v0.0.1-go${GO_VERSION}.linux-${a}.zip" \
    && mkdir -p /tmp/go && unzip -q /tmp/go.zip -d /tmp/go \
    && mv "/tmp/go/golang.org/toolchain@v0.0.1-go${GO_VERSION}.linux-${a}" /usr/local/go \
    && chmod -R a+rx /usr/local/go/bin /usr/local/go/pkg/tool && rm -rf /tmp/go /tmp/go.zip \
    && go version \
    && curl -fsSL -o /tmp/rustup-init "https://static.rust-lang.org/rustup/dist/${r}-unknown-linux-gnu/rustup-init" \
    && chmod +x /tmp/rustup-init && /tmp/rustup-init -y -q --profile minimal --default-toolchain stable --no-modify-path \
    && rm /tmp/rustup-init && cargo --version \
    && curl -fsSL -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${a}.zip" \
    && echo "$t  /tmp/tf.zip" | sha256sum -c - \
    && unzip -q /tmp/tf.zip terraform -d /usr/local/bin && rm /tmp/tf.zip && terraform version \
    && n="cargo-audit-${r}-unknown-linux-gnu-v${CARGO_AUDIT_VERSION}" \
    && curl -fsSL -o /tmp/ca.tgz "https://github.com/rustsec/rustsec/releases/download/cargo-audit%2Fv${CARGO_AUDIT_VERSION}/${n}.tgz" \
    && echo "$c  /tmp/ca.tgz" | sha256sum -c - \
    && tar -xzf /tmp/ca.tgz -C /tmp "${n}/cargo-audit" && install -m 0755 "/tmp/${n}/cargo-audit" /opt/cargo/bin/cargo-audit \
    && rm -rf /tmp/ca.tgz "/tmp/${n}" && cargo audit --version

COPY --from=gotools --chmod=0755 /out/ /opt/gopath/bin/
RUN command -v gosec govulncheck dupl

COPY --chmod=0755 entrypoint.sh /usr/local/bin/culmination-container
COPY --chmod=0755 deps.sh /usr/local/bin/culmination-deps

USER culmination
WORKDIR /home/culmination

# Claude Code and Codex, user-wide, with eslint and tsc for the JavaScript
# and TypeScript checks of a project that has none of its own. Claude Code runs with no permission
# prompts here: the container is the boundary, and Culmination's hooks still
# hold every run to its paths and its harness. It refuses that mode as root,
# which is why everything runs as the culmination user.
RUN umask 0000 && npm install -g --no-audit --no-fund "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" "@openai/codex@${CODEX_VERSION}" "eslint@${ESLINT_VERSION}" "typescript@${TYPESCRIPT_VERSION}" \
    && mkdir -p ~/.claude \
    && printf '%s\n' '{"permissions":{"defaultMode":"bypassPermissions"},"skipDangerousModePermissionPrompt":true}' > ~/.claude/settings.json \
    && printf '%s\n' '{"hasCompletedOnboarding":true,"bypassPermissionsModeAccepted":true}' > ~/.claude.json

# The public branch or tag the installer reads Culmination from. Kept in the
# image too, so a container sets up the same release at start instead of
# whatever main is then. Declared here, just before its one use: it changes
# with every release, and declared at the top it made every layer above
# (apt, toolchains, npm, the arm64 half under QEMU) rebuild each time
# (issue 178: 25 of a release's 58 minutes).
ARG CULMINATION_REF=main
ENV CULMINATION_REF=${CULMINATION_REF}

# Culmination through its public installer, in a throwaway project: that
# fetches the build into ~/.culmination/bin and installs every scanner, so a
# run never stops to install one. Each project gets its plugin when the
# container starts in it.
# The container runs as the project folder's owner, so the clones Claude Code
# keeps under ~/.claude belong to another uid: Git would refuse to refresh
# them ("dubious ownership"), quietly keeping the image's plugin.
RUN umask 0000 && git config --global --add safe.directory '*' \
    && git config --global user.name culmination \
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
