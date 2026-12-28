#!/bin/sh
# One-command Culmination setup for the Git project in the current folder.
# Run it from the project you want reviewed:
#
#   curl -fsSL https://raw.githubusercontent.com/vdemkiv/culmination/main/install.sh | sh
#
# It needs Claude Code (`claude`) or Codex (`codex`), git and curl. Everything
# it fetches is public (the marketplace and the release downloads of
# vdemkiv/culmination), so no GitHub account is needed. It sets up every
# host it finds; CULMINATION_HOST=claude or CULMINATION_HOST=codex picks one. It then:
#
# 1. Claude Code: adds the Culmination marketplace (or refreshes it) and
#    installs, or updates, the culmination plugin and its culmination-progress
#    mod for this project only (your user settings and other projects are
#    untouched);
# 2. fetches the prebuilt culmination binary for this machine, once, into
#    ~/.culmination/bin/<version>/;
# 3. runs `culmination setup`: enables the plugin and its progress mod and
#    disables TaskPlane 1 in the project's .claude/settings.json, and prepares
#    .culmination/ (its own .gitignore keeps .culmination/local/ out of Git);
# 4. Codex: adds the marketplace, installs the same culmination plugin and
#    trusts its hooks, so Codex runs them without asking first. Codex keeps
#    plugins per user, not per project; the plugin's hooks stay silent in
#    every session that starts no Culmination run. It also links `culmination`
#    into a folder on your PATH, since Codex does not add a plugin's launcher;
# 5. installs every scanner a lens check can run and that is missing
#    (gitleaks, semgrep, jscpd, shellcheck, actionlint, zizmor, hadolint,
#    ruff, ...: `culmination tools` is the full list), so no review finds one
#    missing later. `culmination tools --install` does it, each with the first
#    package manager present: Homebrew, pipx or uv, npm -g, cargo install,
#    go install. Never with sudo. It reports each one installed, and names
#    each one it could not install with the command to run; that never fails
#    the setup. Languages and build systems (cargo, go, npm, ...) are
#    reported, never installed, and a scanner only one language uses
#    (cargo-audit, gosec) waits until that language is on the machine;
# 6. offers to open the host on a first Engineering review of HEAD.
#
# Running it again is safe. CULMINATION_REPO and CULMINATION_REF pick another
# public repository or branch; CULMINATION_NO_TOOLS=1 skips step 5 and
# CULMINATION_NO_LAUNCH=1 skips step 6. Step 3 asks two questions, only in a
# terminal and only of a project that has not answered yet: whether progress
# is shared through pull requests (CULMINATION_SHARING=private or shared
# answers it), and which models to use (CULMINATION_MODELS=balanced, thorough,
# budget, careful-design or session answers it; balanced, Sonnet 5.5, is the
# default). `culmination models` changes the models later, also per phase.
#
# The product was TaskPlane 2.0 before, and running this in a project set up
# under that name switches it over: the taskplane2 plugins and marketplace are
# taken out, a culmination marketplace that still points at the private
# source repository (where it lived until 2.0.0-alpha.6) is pointed at the
# public one, ~/.taskplane2 moves to ~/.culmination (a link stays under the old
# name), and `taskplane` keeps working as another name for `culmination` for
# one release. A TASKPLANE_<NAME> variable is still read where
# CULMINATION_<NAME> is not set. Runs and their state are untouched.

set -eu

for old_name in $(env | sed -n 's/^TASKPLANE_\([A-Z_][A-Z_]*\)=.*/\1/p'); do
  eval "[ -n \"\${CULMINATION_$old_name:-}\" ] || { CULMINATION_$old_name=\$TASKPLANE_$old_name; export CULMINATION_$old_name; }"
done

REPO=${CULMINATION_REPO:-vdemkiv/culmination}
REF=${CULMINATION_REF:-main}
# Where the marketplace lived through 2.0.0-alpha.6: the private source
# repository. An install that still points there is moved to $REPO.
OLD_REPO=vdemkiv/taskPlane_2.0

say() { printf '%s\n' "$*"; }
die() { printf 'Culmination setup stopped: %s\n' "$*" >&2; exit 1; }

command -v git >/dev/null 2>&1 || die "git is not installed"
root=$(git rev-parse --show-toplevel 2>/dev/null) || die "run this inside the Git repository you want reviewed"
cd "$root"

# The hosts to set up: each one found, or the one CULMINATION_HOST names. The
# Codex desktop app ships its CLI inside the app when `codex` is not on PATH.
codex=
if command -v codex >/dev/null 2>&1; then
  codex=codex
elif [ -x "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" ]; then
  codex="/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"
fi
use_claude=
use_codex=
case ${CULMINATION_HOST:-} in
  claude | claude-code) use_claude=1 ;;
  codex) use_codex=1 ;;
  "" | both)
    command -v claude >/dev/null 2>&1 && use_claude=1
    [ -n "$codex" ] && use_codex=1
    ;;
  *) die "CULMINATION_HOST is ${CULMINATION_HOST}; use claude, codex or both" ;;
esac
[ -n "$use_claude$use_codex" ] || die "neither Claude Code nor Codex was found; install Claude Code (https://code.claude.com) or Codex, then run this again"
# A host that is not on this machine is named, so it is clear why it was left out.
missing_host=
if [ -z "${CULMINATION_HOST:-}" ] || [ "${CULMINATION_HOST:-}" = both ]; then
  [ -n "$use_claude" ] || missing_host="Claude Code"
  [ -n "$use_codex" ] || missing_host=Codex
fi
if [ -n "$use_claude" ]; then
  command -v claude >/dev/null 2>&1 || die "Claude Code is not on PATH; install it from https://code.claude.com, then run this again"
fi
if [ -n "$use_codex" ]; then
  [ -n "$codex" ] || die "Codex is not on PATH; install it, then run this again"
fi
command -v curl >/dev/null 2>&1 || die "curl is needed to fetch Culmination; install it, then run this again"

say "Setting up Culmination in $root"

setup_flags=
# Culmination synced from the claude.ai account (a Claude Project thread, the
# desktop app): a project copy would take precedence over it, and in a
# session already open neither would run. Only the build is installed then.
account_plugin=
for d in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/synced/*/culmination; do
  [ -f "$d/.claude-plugin/plugin.json" ] && account_plugin=$d
done
if [ -n "$use_claude" ] && [ -n "$account_plugin" ]; then
  say "  Culmination comes from your claude.ai account here; the project's own plugin is left off"
elif [ -n "$use_claude" ]; then
  # An install from before the rename: its two plugins leave this project,
  # or their hooks would run beside the new ones. Its marketplace goes too
  # when it is this repository's, where it no longer has a plugin to offer; a
  # marketplace of that name from anywhere else is yours and stays.
  markets=$(claude plugin marketplace list --json 2>/dev/null | tr -d '\n')
  old_market=$(printf '%s' "$markets" | sed -n 's/.*\({[^{}]*"name"[[:space:]]*:[[:space:]]*"taskplane2"[^{}]*}\).*/\1/p')
  if [ -n "$old_market" ]; then
    claude plugin uninstall taskplane2-progress@taskplane2 --scope project >/dev/null 2>&1 || true
    claude plugin uninstall taskplane2@taskplane2 --scope project >/dev/null 2>&1 || true
    case $old_market in
      *"$REPO"*)
        claude plugin marketplace remove taskplane2 >/dev/null 2>&1 || true
        say "  removed the taskplane2 plugins and marketplace (the product's earlier name)"
        ;;
      *) say "  removed the taskplane2 plugins (the product's earlier name) from this project" ;;
    esac
  fi

  # 1. Marketplace and plugin, for this project only. Marketplace names are
  # shared by all your projects, so an existing culmination marketplace (a local
  # checkout, say) is kept as it is rather than repointed.
  existing=$(printf '%s' "$markets" | sed -n 's/.*\({[^{}]*"name"[[:space:]]*:[[:space:]]*"culmination"[^{}]*}\).*/\1/p')
  case $existing in
    *"$OLD_REPO"*)
      # Removing a marketplace takes its plugins with it; both come back below.
      claude plugin marketplace remove culmination >/dev/null 2>&1 || true
      existing=
      say "  moved the Culmination marketplace from $OLD_REPO (private) to its public home"
      ;;
  esac
  if [ -z "$existing" ]; then
    claude plugin marketplace add "$REPO#$REF" --scope project >/dev/null ||
      die "cannot add the marketplace $REPO#$REF; run claude plugin marketplace add $REPO#$REF to see why"
    say "  added the Culmination marketplace ($REPO, branch $REF)"
  else
    case $existing in
      *"$REPO"*) ;;
      *)
        setup_flags=--skip-marketplace
        say "  kept your existing culmination marketplace: $(printf '%s' "$existing" | sed -E -n 's/.*"(path|repo|url)"[[:space:]]*:[[:space:]]*"([^"]*)".*/\2/p' | head -n 1)"
        ;;
    esac
    case $existing in
      *"$REPO"*)
        # Point it at this release: adding it again with the ref re-points it
        # and clones it afresh. A refresh alone keeps an older pinned ref, and
        # fails quietly on a clone another user owns (a container image), so
        # the old plugin stayed loaded (beta.29 and beta.30 Docker runs loaded
        # 2.0.0-beta.28 while setup said the new version was ready).
        claude plugin marketplace add "$REPO#$REF" --scope project >/dev/null 2>&1 ||
          claude plugin marketplace update culmination >/dev/null 2>&1 || true
        ;;
      *)
        # Refresh it from its own source, so new plugins and versions are seen.
        claude plugin marketplace update culmination >/dev/null 2>&1 || true
        ;;
    esac
  fi

  # Install a plugin for this project, or bring an installed one up to the
  # marketplace's version. Fails only when it is neither installed nor installable.
  install_plugin() {
    if claude plugin install "$1" --scope project >/dev/null 2>&1; then
      claude plugin update "$1" --scope project >/dev/null 2>&1 || true
      return 0
    fi
    claude plugin list --json 2>/dev/null | tr -d '\n' | grep -q "\"$1\"[^}]*\"projectPath\"[[:space:]]*:[[:space:]]*\"$root\"" || return 1
    claude plugin update "$1" --scope project >/dev/null 2>&1 || true
  }
  install_plugin culmination@culmination ||
    die "cannot install the culmination plugin; run claude plugin install culmination@culmination --scope project to see why"
  # The plugin this project loads must be the release set up here: its
  # skills and agents are what the models read, and they must match the build.
  if [ -z "$setup_flags" ]; then
    want=$(curl -fsSL --retry 2 "${CULMINATION_RAW_URL:-https://raw.githubusercontent.com/$REPO/$REF}/adapters/claude-code/.claude-plugin/plugin.json" |
      sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    have=$(claude plugin list --json 2>/dev/null | tr -d '\n' | tr '}' '\n' |
      grep '"culmination@culmination"' | grep -F "\"$root\"" |
      sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    if [ -n "$want" ] && [ -n "$have" ] && [ "$have" != "$want" ]; then
      die "this project loads the culmination plugin $have, not $want: its skills and agents would not match the build. Run claude plugin marketplace add $REPO#$REF --scope project and claude plugin update culmination@culmination --scope project to see why"
    fi
  fi
  say "  installed the culmination plugin for this project"
  # The progress pane is a convenience: without it Culmination still works.
  if install_plugin culmination-progress@culmination; then
    say "  installed the culmination-progress mod (progress beside the chat) for this project"
  else
    say "  warning: cannot install the culmination-progress mod; Culmination works without it. Run claude plugin install culmination-progress@culmination --scope project to see why"
  fi
fi

# 2 and 3. The plugin's own launcher fetches the build and runs setup, so the
# version always matches the plugin.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM
mkdir -p "$tmp/bin" "$tmp/.claude-plugin"
raw() { curl -fsSL --retry 2 "${CULMINATION_RAW_URL:-https://raw.githubusercontent.com/$REPO/$REF}/$1"; }
raw adapters/claude-code/launcher/culmination >"$tmp/bin/culmination" || die "cannot read the launcher from $REPO#$REF"
raw adapters/claude-code/.claude-plugin/plugin.json >"$tmp/.claude-plugin/plugin.json" || die "cannot read the plugin manifest from $REPO#$REF"
chmod +x "$tmp/bin/culmination"
# Installing is what moves the user-wide link to this version.
CULMINATION_SET_LINK=1 CULMINATION_REPO=$REPO "$tmp/bin/culmination" --version >/dev/null ||
  die "cannot install the culmination build (see above)"
# The JSON lists of what changed and what to look at, one per line.
list() {
  printf '%s' "$out" | sed -n "s/.*\"$1\":\\[\\([^]]*\\)\\].*/\\1/p" |
    awk -v p="$2" -F'","' '{ for (i = 1; i <= NF; i++) { v = $i; gsub(/^"|"$/, "", v); if (v != "") print p v } }'
}
# Private or shared, asked once: only for a project that has not chosen yet,
# has a remote to share through, and with a terminal to answer on.
# CULMINATION_SHARING=private or shared answers it. Without an answer a new
# project is private, and a project that chose keeps its choice.
# The terminal a question is asked on: the real device behind stderr or
# stdout, or nothing when there is none.
ask=$(tty <&2 2>/dev/null) || ask=$(tty <&1 2>/dev/null) || ask=
case $ask in
  /dev/tty) ask= ;;
  /dev/*) [ -r "$ask" ] || ask= ;;
  *) ask= ;;
esac
sharing_flag=
case ${CULMINATION_SHARING:-} in
  private | shared) sharing_flag="--sharing $CULMINATION_SHARING" ;;
  "")
    if [ ! -f .culmination/config.json ] && git remote get-url origin >/dev/null 2>&1; then
      if [ -n "$ask" ]; then
        say "Private: progress stays on this machine. Shared: each feature gets a branch and a draft"
        say "pull request that Culmination keeps up to date for your team (needs gh, signed in)."
        say "Either way your requests and decision notes are kept word for word in .culmination/features;"
        say "shared also puts them in the pull request."
        printf 'Share this project'"'"'s progress through pull requests? [y/N] '
        answer=
        read -r answer <"$ask" || answer=
        case $answer in
          y | Y | yes | Yes | YES) sharing_flag="--sharing shared" ;;
          *) sharing_flag="--sharing private" ;;
        esac
      fi
    fi
    ;;
  *) die "CULMINATION_SHARING is ${CULMINATION_SHARING}; use private or shared" ;;
esac
# Which models, asked once: only for a project that has not chosen yet, with
# a terminal to answer on. CULMINATION_MODELS answers it. Without an answer a
# new project gets balanced, and a project that chose keeps its choice.
# Figures: one full run (Shape, Build, Evaluate) of a mid-size feature
# (Healthchecks maintenance windows), measured on 22 December 2026 at list
# prices. Opus stopped in Build at $145, so its figure is a floor; Haiku's
# is from its 6 December chain (alpha.17).
models_flag=
case ${CULMINATION_MODELS:-} in
  balanced | thorough | budget | careful-design | session) models_flag="--models $CULMINATION_MODELS" ;;
  "")
    if [ -n "$ask" ] && ! grep -q '"models"' .culmination/config.json 2>/dev/null; then
      say "Which models should Culmination use? (one full run of a mid-size feature, measured December 2026)"
      say "  1. Balanced   Sonnet 5.6   about \$60   [default]"
      say "  2. Thorough   Opus 5.6     \$150 or more"
      say "  3. Budget     Haiku 5.5    about \$13, slower, needs more of your help"
      say "  4. Keep whatever my session uses"
      printf 'Choice [1]: '
      answer=
      read -r answer <"$ask" || answer=
      case $answer in
        2) models_flag="--models thorough" ;;
        3) models_flag="--models budget" ;;
        4) models_flag="--models session" ;;
        *) models_flag="--models balanced" ;;
      esac
    fi
    ;;
  *) die "CULMINATION_MODELS is ${CULMINATION_MODELS}; use balanced, thorough, budget, careful-design or session" ;;
esac
if [ -n "$use_claude" ]; then
  # shellcheck disable=SC2086
  out=$(CULMINATION_NO_TOOLS=1 CULMINATION_REPO=$REPO "$tmp/bin/culmination" setup --repo "$REPO" --ref "$REF" $setup_flags $sharing_flag $models_flag) ||
    die "culmination setup refused: $out"
  list changed "  "
  list warnings "  warning: "
fi

# 4. Codex: the same plugin, from the same marketplace. Codex keeps plugins in
# your own configuration (~/.codex/config.toml), for all your projects.
codex_notes=
if [ -n "$use_codex" ]; then
  # Containers can mount the same Codex home. Hold one lock from marketplace
  # lookup through hook trust. The kernel releases it when fd 9 closes, even
  # if the container stops. Keep the file so waiters lock the same inode.
  codex_home=${CODEX_HOME:-$HOME/.codex}
  (umask 077 && mkdir -p "$codex_home") || die "cannot create the Codex home $codex_home"
  exec 9>>"$codex_home/.culmination-install.lock"
  if command -v flock >/dev/null 2>&1; then
    flock -w 300 9
  elif command -v perl >/dev/null 2>&1; then
    # macOS ships Perl with the same flock system call but no flock command.
    perl -MFcntl=:flock -e 'open(my $fd, ">&=9") or die $!; alarm 300; flock($fd, LOCK_EX) or die $!'
  else
    die "locking the Codex home needs flock or perl"
  fi || die "cannot lock $codex_home for the Codex plugin install; try again when other installs finish"

  codex_markets=$("$codex" plugin marketplace list 2>/dev/null || true)
  # An install from before the rename leaves Codex the same way.
  if printf '%s\n' "$codex_markets" | grep -q '^taskplane2[[:space:]]'; then
    "$codex" plugin remove taskplane2@taskplane2 >/dev/null 2>&1 || true
    "$codex" plugin marketplace remove taskplane2 >/dev/null 2>&1 || true
    say "  removed the taskplane2 plugin and marketplace (the product's earlier name) from Codex"
  fi
  # Where Codex's culmination marketplace comes from, and at which ref: its
  # list shows neither, its configuration does.
  codex_config=$codex_home/config.toml
  codex_source=$(awk '/^\[/{in_m=($0=="[marketplaces.culmination]")} in_m && /^source *=/{print}' "$codex_config" 2>/dev/null | sed 's/^[^"]*"//; s/".*//')
  codex_ref=$(awk '/^\[/{in_m=($0=="[marketplaces.culmination]")} in_m && /^ref *=/{print}' "$codex_config" 2>/dev/null | sed 's/^[^"]*"//; s/".*//')
  case $codex_source in
    *"$OLD_REPO"*)
      "$codex" plugin marketplace remove culmination >/dev/null 2>&1 || true
      codex_markets=
      say "  moved Codex's Culmination marketplace from $OLD_REPO (private) to its public home"
      ;;
    *"$REPO"*)
      # Pinned to another release: upgrading keeps the old ref, and Codex
      # refuses to add the same source at a new one, so the marketplace is
      # added again at this ref (the plugin stays enabled meanwhile). The
      # beta.30 review found Codex still loading the beta.28 skills.
      if [ "$codex_ref" != "$REF" ]; then
        "$codex" plugin marketplace remove culmination >/dev/null 2>&1 || true
        codex_markets=
        say "  moved Codex's Culmination marketplace from ${codex_ref:-its default branch} to $REF"
      fi
      ;;
  esac
  if printf '%s\n' "$codex_markets" | grep -q '^culmination[[:space:]]'; then
    # A marketplace of that name (a local checkout, say) is kept as it is.
    "$codex" plugin marketplace upgrade culmination >/dev/null 2>&1 || true
  else
    "$codex" plugin marketplace add "$REPO" --ref "$REF" >/dev/null ||
      die "cannot add the marketplace $REPO ($REF) to Codex; run codex plugin marketplace add $REPO --ref $REF to see why"
    say "  added the Culmination marketplace to Codex ($REPO, branch $REF)"
  fi
  "$codex" plugin add culmination@culmination >/dev/null ||
    die "cannot install the culmination plugin in Codex; run codex plugin add culmination@culmination to see why"
  # Codex must load this release's skills, not an earlier one's.
  case $codex_source in
    "" | *"$REPO"* | *"$OLD_REPO"*)
      want=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$tmp/.claude-plugin/plugin.json" | head -n 1)
      have=$("$codex" plugin list 2>/dev/null | awk '$1=="culmination@culmination"{for(i=2;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+/){print $i; exit}}')
      if [ -n "$want" ] && [ -n "$have" ] && [ "$have" != "$want" ]; then
        die "Codex loads the culmination plugin $have, not $want: its skills would not match the build. Run $codex plugin marketplace remove culmination, then this again"
      fi
      ;;
  esac
  say "  installed the culmination plugin in Codex"
  # Setup also trusts the plugin's hooks through Codex itself, so its first
  # session runs them without a review prompt.
  # shellcheck disable=SC2086
  out=$(CULMINATION_NO_TOOLS=1 CULMINATION_REPO=$REPO "$tmp/bin/culmination" setup --host codex --codex "$codex" $sharing_flag $models_flag) ||
    die "culmination setup refused: $out"
  exec 9>&-
  list changed "  "
  list warnings "  warning: "
  # Codex does not put a plugin's bin/ on PATH, so link the build there. The
  # install above pointed ~/.culmination/bin/culmination at this build.
  stable=${CULMINATION_INSTALL_DIR:-$HOME/.culmination/bin}/culmination
  found=$(command -v culmination 2>/dev/null || true)
  if [ -z "$found" ]; then
    for dir in "$HOME/.local/bin" "$HOME/bin" /usr/local/bin /opt/homebrew/bin; do
      case ":$PATH:" in *":$dir:"*) ;; *) continue ;; esac
      [ -d "$dir" ] && [ -w "$dir" ] || continue
      ln -s "$stable" "$dir/culmination" 2>/dev/null || continue
      found=$dir/culmination
      say "  linked culmination into $dir"
      break
    done
    [ -n "$found" ] ||
      codex_notes="Note: no writable folder on your PATH for the culmination command. Add $(dirname "$stable") to PATH, or link $stable into a folder that is on it."
  elif ! [ "$found" -ef "$stable" ]; then
    # A link an earlier install made (it points at a culmination build) is
    # moved to this build; anything else is the user's, and only named.
    # The beta.30 review found a Mac still running a beta.25 link.
    target=
    [ -L "$found" ] && target=$(readlink "$found" 2>/dev/null || true)
    case $target in
      */.culmination/*/culmination | */culmination-*/culmination | */.culmination/bin/culmination)
        if [ -w "$(dirname "$found")" ] && ln -sf "$stable" "$found" 2>/dev/null; then
          say "  pointed $found at this build (it pointed at $target)"
        else
          codex_notes="Note: culmination on your PATH is $found, a link to $target, not this build ($stable). Codex runs the one on PATH; point it at $stable."
        fi
        ;;
      *)
        codex_notes="Note: culmination on your PATH is $found, not this build ($stable). Codex runs the one on PATH; replace it or put $(dirname "$stable") first."
        ;;
    esac
  fi
fi

# For a build from before `culmination tools --install` (2.0.0-alpha.4 and
# older) only: it lists this project's missing scanners as
# `install <tool> <brew> <pipx> <npm> <cargo>` and this script installs them.
has() { command -v "$1" >/dev/null 2>&1; }
# Run one install command quietly (stdin is this script when piped into sh).
attempt() {
  tried="$*"
  "$@" </dev/null >"$tmp/tool.log" 2>&1
}
# install_tool <tool> <brew> <pipx> <npm> <cargo>: `-` where a manager has no
# package. Tries each manager present, in that order, until one succeeds.
install_tool() {
  tried=
  if [ "$2" != - ] && has brew && attempt brew install "$2"; then return 0; fi
  if [ "$3" != - ]; then
    if has pipx && attempt pipx install "$3"; then return 0; fi
    if has uv && attempt uv tool install "$3"; then return 0; fi
  fi
  if [ "$4" != - ] && has npm && attempt npm install -g "$4"; then return 0; fi
  if [ "$5" != - ] && has cargo && attempt cargo install --locked "$5"; then return 0; fi
  return 1
}
# The command to hand the user: the first one the tool has.
first_command() {
  if [ "$2" != - ]; then printf 'brew install %s' "$2"
  elif [ "$3" != - ]; then printf 'pipx install %s' "$3"
  elif [ "$4" != - ]; then printf 'npm install -g %s' "$4"
  else printf 'cargo install --locked %s' "$5"; fi
}
legacy_tools() {
  if ! CULMINATION_REPO=$REPO "$tmp/bin/culmination" tools --format lines >"$tmp/tools" 2>/dev/null; then
    say "  warning: cannot tell which scanners this project needs (it may have no commit yet); run culmination tools later"
    return 0
  fi
  while read -r kind a b c d e; do
    case $kind in
      install)
        if install_tool "$a" "$b" "$c" "$d" "$e"; then
          say "  installed $a ($tried)"
        elif [ -n "$tried" ]; then
          why=$(grep -v '^[[:space:]]*$' "$tmp/tool.log" | tail -n 1 | cut -c1-200)
          say "  warning: cannot install $a: $tried failed${why:+ ($why)}. Its checks stay unknown until you run it yourself"
        else
          say "  warning: cannot install $a: no package manager for it here. Its checks stay unknown until you run: $(first_command "$a" "$b" "$c" "$d" "$e")"
        fi
        ;;
      manual)
        say "  note: check $a needs one of: $(printf '%s' "$b" | sed 's/,/, /g') (a language toolchain; Culmination does not install those)"
        ;;
    esac
  done <"$tmp/tools"
}

# 5. Every scanner a lens check can run. A check whose tool is missing comes
# back unknown, and a review session cannot install anything, so install
# them all now. Nothing here stops the setup.
if [ -n "${CULMINATION_NO_TOOLS:-}" ]; then
  say "  skipped installing scanners (CULMINATION_NO_TOOLS is set); culmination tools --install does it later"
elif CULMINATION_REPO=$REPO "$tmp/bin/culmination" tools --help 2>/dev/null | grep -q -e '--install'; then
  say "  installing the scanners the checks run (culmination tools lists them); the first time can take a few minutes"
  # One line per scanner as it finishes, then what is ready and what is not.
  CULMINATION_REPO=$REPO "$tmp/bin/culmination" tools --install --format lines </dev/null 2>&1 | sed 's/^/  /' ||
    say "  warning: cannot check the scanners; run culmination tools --install later"
else
  legacy_tools
fi

say ""
version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$tmp/.claude-plugin/plugin.json" | head -n 1)
say "Culmination $version is ready here. Restart any Claude Code or Codex session already open in this project to load it."
if [ -n "$use_claude" ]; then
  say "Share it with your team: commit .claude/settings.json and .culmination/. Teammates who open"
  say "the project in Claude Code are offered the plugin, and its first command fetches the build."
fi
if [ -n "$use_codex" ]; then
  say "In Codex every phase runs inside its sandbox: Culmination commits in its own repository"
  say "under .culmination/local, and a Build branch is copied into yours when .git can be written."
  [ -z "$codex_notes" ] || say "$codex_notes"
fi
[ -z "$missing_host" ] ||
  say "$missing_host is not on this machine, so it was not set up. Install it and run this again to add Culmination there too."
say ""

# 6. First review, right away. stdin is the pipe this script came through, so
# Claude Code gets the terminal from the real device behind stderr or stdout
# (/dev/ttysNNN). Never /dev/tty itself: macOS kqueue refuses it (EINVAL), and
# Claude Code watches its stdin with kqueue.
term=$(tty <&2 2>/dev/null) || term=$(tty <&1 2>/dev/null) || term=
case $term in
  /dev/tty) term= ;;
  /dev/*) [ -r "$term" ] || term= ;;
  *) term= ;;
esac
if [ -n "$use_claude" ]; then
  host_name="Claude Code"
else
  host_name=Codex
fi
if [ -z "${CULMINATION_NO_LAUNCH:-}" ] && [ -n "$term" ]; then
  printf 'Press Enter to open %s on a first Engineering review of HEAD, or Ctrl-C to stop: ' "$host_name"
  read -r _ <"$term" || exit 0
  if [ -n "$use_claude" ]; then
    exec claude "Run a Culmination review of HEAD" <"$term"
  fi
  exec "$codex" "Run a Culmination review of HEAD" <"$term"
fi
say "Next: open $host_name here and ask: Run a Culmination review of HEAD"
