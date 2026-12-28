#!/bin/sh
# Start the databases, set up Culmination and the dependencies of the
# project the container was started in, then run the command (default: a
# shell) as the culmination user.
#
# The project is the working folder (docker run -w): it, when it is a Git
# repository, and each Git repository directly inside it are set up (a
# product: its root and its repositories).
#
# CULMINATION_SKIP_DEPS=1 skips the dependencies, CULMINATION_SKIP_SETUP=1
# skips the per-project Culmination setup.
set -eu
# Files in the project must stay the owner's: the culmination user takes
# the uid and gid of the working folder. A folder root owns (a root Docker
# on Linux) is worked on as root; Claude Code allows its no-prompt mode
# there only with IS_SANDBOX=1, which this container is.
as_user() {
  if [ "$uid" = 0 ]; then
    env HOME=/home/culmination USER=root IS_SANDBOX=1 "$@"
  else
    setpriv --reuid=culmination --regid=culmination --init-groups -- env HOME=/home/culmination USER=culmination LOGNAME=culmination "$@"
  fi
}

if [ "$(id -u)" != 0 ]; then
  echo "culmination-container: start the container as root (the default); it drops to the culmination user itself" >&2
  exit 1
fi
work=$PWD
uid=$(stat -c %u "$work")
gid=$(stat -c %g "$work")
if [ "$uid" != 0 ] && [ "$uid" != "$(id -u culmination)" ]; then
  # Only the ids change: what the image installed is world-writable, so
  # nothing is re-owned (which would copy gigabytes on every start).
  sed -i "s/^culmination:x:[0-9]*:[0-9]*:/culmination:x:$uid:$gid:/" /etc/passwd
  sed -i "s/^culmination:x:[0-9]*:/culmination:x:$gid:/" /etc/group
fi

# PGPORT and MYSQL_TCP_PORT move the databases off their usual ports.
# PostgreSQL: a superuser culmination/culmination and its database, so tests
# can create and drop their own.
pg=$(find /etc/postgresql -mindepth 1 -maxdepth 1 -printf "%f\n" | sort -V | tail -n 1)
sed -i "s/^port = .*/port = ${PGPORT:-5432}/" "/etc/postgresql/$pg/main/postgresql.conf"
pg_ctlcluster "$pg" main start
env -i PATH="$PATH" su postgres -c "psql -p ${PGPORT:-5432} -q -tAc \"SELECT 1 FROM pg_roles WHERE rolname='culmination'\"" | grep -q 1 ||
  env -i PATH="$PATH" su postgres -c "psql -p ${PGPORT:-5432} -q -c \"CREATE ROLE culmination LOGIN SUPERUSER PASSWORD 'culmination'\" -c 'CREATE DATABASE culmination OWNER culmination'"

# MySQL: the same user with every privilege.
mkdir -p /var/run/mysqld && chown mysql:mysql /var/run/mysqld
mysqld_safe --user=mysql --port="${MYSQL_TCP_PORT:-3306}" --mysqlx=OFF >/tmp/mysqld.log 2>&1 &
i=0
until env -i PATH="$PATH" mysqladmin --protocol=socket --user=root ping >/dev/null 2>&1; do
  i=$((i + 1)); [ $i -lt 60 ] || { echo "culmination-container: MySQL did not start (/tmp/mysqld.log)" >&2; break; }
  sleep 1
done
env -i PATH="$PATH" mysql --protocol=socket --user=root -e "CREATE USER IF NOT EXISTS 'culmination'@'%' IDENTIFIED BY 'culmination';
  CREATE USER IF NOT EXISTS 'culmination'@'localhost' IDENTIFIED BY 'culmination';
  GRANT ALL ON *.* TO 'culmination'@'%' WITH GRANT OPTION; GRANT ALL ON *.* TO 'culmination'@'localhost' WITH GRANT OPTION;
  CREATE DATABASE IF NOT EXISTS culmination;" ||
  echo "culmination-container: the MySQL user was not created (above)" >&2

# The project and every Git repository directly inside the folder: a
# product's root and its repositories, or a folder that holds them.
projects=
[ -e "$work/.git" ] && projects=$work
for d in "$work"/*/; do
  [ -e "$d.git" ] && projects="$projects ${d%/}"
done
for p in $projects; do
  as_user git config --global --add safe.directory "$p"
done
if [ -z "${CULMINATION_SKIP_DEPS:-}" ] && [ -n "$projects" ]; then
  # shellcheck disable=SC2086 # one word per repository
  # The project's own install scripts never see a token (an npm postinstall
  # could read and leak it).
  as_user env -u GH_TOKEN -u GITHUB_TOKEN -u CLAUDE_CODE_OAUTH_TOKEN -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u CODEX_API_KEY \
    culmination-deps $projects || echo "culmination-container: some dependencies did not install (above); the run can still start" >&2
fi
# The host the runs use: Claude Code (default), Codex, or both
# (CULMINATION_HOST, which `culmination-docker codex` sets).
host=${CULMINATION_HOST:-claude}
case $host in
  claude | codex | both) ;;
  *) echo "culmination-container: CULMINATION_HOST is $host; use claude, codex or both" >&2; exit 1 ;;
esac
# Codex signs in from the API key in the environment (the token file of
# culmination-docker). Its auth file is written in this container's home
# only, which `docker run --rm` deletes; never into the image or the project.
# With no key, Codex uses the auth.json of a Codex home mounted as
# /home/culmination/.codex (a ChatGPT sign-in); a key given here would
# replace that sign-in, so pass none with such a mount.
if [ "$host" != claude ] && [ -n "${OPENAI_API_KEY:-${CODEX_API_KEY:-}}" ]; then
  as_user sh -c 'printf "%s\n" "${OPENAI_API_KEY:-$CODEX_API_KEY}" | codex login --with-api-key >/dev/null' ||
    echo "culmination-container: codex could not sign in with the key given (above)" >&2
fi
# GitHub: gh reads GH_TOKEN from the environment, and git pushes (backlog
# claims) go through gh as its credential helper. Only the helper's name is
# written to this container's ~/.gitconfig; the token stays in the
# environment and is never written to a file.
if [ -n "${GH_TOKEN:-}" ]; then
  as_user gh auth setup-git >/dev/null 2>&1 ||
    echo "culmination-container: gh could not be set up as git's credential helper" >&2
fi
if [ -z "${CULMINATION_SKIP_SETUP:-}" ]; then
  for p in $projects; do
    (cd "$p" && curl -fsSL "https://raw.githubusercontent.com/vdemkiv/culmination/${CULMINATION_REF:-main}/install.sh" |
      as_user env CULMINATION_HOST="$host" CULMINATION_NO_TOOLS=1 CULMINATION_NO_LAUNCH=1 \
        CULMINATION_SHARING="${CULMINATION_SHARING:-private}" CULMINATION_MODELS="${CULMINATION_MODELS:-balanced}" sh) ||
      echo "culmination-container: Culmination setup failed in $p (above)" >&2
  done
fi

cd "$work"
exec_user() { if [ "$uid" = 0 ]; then exec env HOME=/home/culmination USER=root IS_SANDBOX=1 "$@"; else exec setpriv --reuid=culmination --regid=culmination --init-groups -- env HOME=/home/culmination USER=culmination LOGNAME=culmination "$@"; fi; }
exec_user "$@"
