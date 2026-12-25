#!/bin/sh
# Install the dependencies of each project folder named (default: the
# current one) into the image's Python environment and the folder's own
# node_modules, so the project's checks and tests run as they do in its CI.
#
#   culmination-deps [<folder>...]
#
# Python: every requirements*.txt at the folder's top and in requirements/,
# or else the folder itself when it has a pyproject.toml or setup.py.
# Node: npm ci where a package-lock.json is (npm install where only a
# package.json is). Running it again installs only what is missing.
set -eu
[ $# -gt 0 ] || set -- "$PWD"
for dir in "$@"; do
  [ -d "$dir" ] || { echo "culmination-deps: $dir is not a folder" >&2; exit 1; }
  reqs=$(find "$dir" -maxdepth 2 \( -path "$dir/requirements*.txt" -o -path "$dir/requirements/*.txt" \) -type f 2>/dev/null | sort)
  if [ -n "$reqs" ]; then
    for r in $reqs; do
      echo "culmination-deps: pip install -r $r"
      uv pip install -q --python /opt/venv/bin/python -r "$r"
    done
  elif [ -f "$dir/pyproject.toml" ] || [ -f "$dir/setup.py" ]; then
    echo "culmination-deps: pip install -e $dir"
    uv pip install -q --python /opt/venv/bin/python -e "$dir"
  fi
  if [ -f "$dir/package-lock.json" ]; then
    echo "culmination-deps: npm ci in $dir"
    (cd "$dir" && npm ci --no-audit --no-fund -s)
  elif [ -f "$dir/package.json" ]; then
    echo "culmination-deps: npm install in $dir"
    (cd "$dir" && npm install --no-audit --no-fund -s)
  fi
done
