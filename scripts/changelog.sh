#!/usr/bin/env bash
# usage: changelog.sh check <base> | release <version> | notes <version>
set -euo pipefail
dir=changelog.d
repo_url=${REPO_URL:-https://github.com/lightningdocfd/ci-playbook-test}

die() { echo "changelog: $*" >&2; exit 1; }
clean() { tr -d '\r' <"$1"; } # accept Windows line endings
field() { clean "$1" | sed -n "s/^$2:[[:space:]]*//p"; }
body() { clean "$1" | grep -vE '^(by|issue|pr):|^[[:space:]]*$' | paste -sd' ' - || true; }
names() { field "$1" by | tr ',' '\n' | sed 's/^ *//; s/ *$//; /^$/d'; }

validate() {
  case "${1##*/}" in
    added-*.md | changed-*.md | fixed-*.md | other-*.md) ;;
    *) die "$1: name must start with added-, changed-, fixed- or other-" ;;
  esac
  [ -n "$(body "$1")" ] || die "$1: describe the change"
  [ -n "$(names "$1")" ] || die "$1: add a 'by:' line"
}

link() { # <number or URL> <issues|pull>
  case $1 in
    https://*) echo "[#${1##*/}]($1)" ;;
    *) echo "[#${1#\#}]($repo_url/$2/${1#\#})" ;;
  esac
}

entry() {
  local refs="" credits="" n name
  for n in $(field "$1" pr | tr ',' ' '); do refs+="${refs:+, }$(link "$n" pull)"; done
  for n in $(field "$1" issue | tr ',' ' '); do refs+="${refs:+, }$(link "$n" issues)"; done
  while IFS= read -r name; do
    case $name in
      @*) credits+=" \\[[$name](https://github.com/${name#@})\\]" ;;
      *) credits+=" \\[$name\\]" ;;
    esac
  done < <(names "$1")
  printf -- '- %s%s%s\n' "$(body "$1")" "${refs:+ ($refs)}" "$credits"
}

# A Dependabot update writes no entry. Both the author and the files must match.
dependency_only() { # <range for git log> <changed files>
  local authors
  authors=$(git log --no-merges --format=%ae "$1")
  [ -n "$authors" ] || return 1
  if grep -qvE '^([0-9]+\+)?dependabot\[bot\]@users\.noreply\.github\.com$' <<<"$authors"; then return 1; fi
  ! grep -qvE '(^|/)(Cargo\.(toml|lock)|Package\.(swift|resolved)|go\.(mod|sum))$|^\.(github|gitea)/workflows/' <<<"$2"
}

check() {
  local base range changed added deleted listed n f
  if git rev-parse -q --verify "$1^{commit}" >/dev/null; then
    base=$(git merge-base "$1" HEAD)
  else
    # first push or force push: use where the branch left main, else everything
    base=$(git merge-base origin/main HEAD 2>/dev/null || true)
    if [ "$base" = "$(git rev-parse HEAD)" ]; then base=""; fi
  fi
  if [ -n "$base" ]; then
    range="$base..HEAD"
  else
    range=HEAD
    base=$(git hash-object -t tree /dev/null)
  fi
  changed=$(git -c core.quotepath=off diff --name-only "$base" HEAD)
  [ -n "$changed" ] || return 0
  if dependency_only "$range" "$changed"; then return 0; fi
  # only new files directly in changelog.d count; editing an old entry does not
  added=$(git -c core.quotepath=off diff --name-only --diff-filter=A "$base" HEAD -- ":(glob)$dir/*.md" |
    grep -v '/README\.md$' || true)
  if [ -z "$added" ]; then
    # a release removes entries and changes nothing but the changelog and version files
    deleted=$(git diff --name-only --diff-filter=D "$base" HEAD -- "$dir")
    if [ -n "$deleted" ] && grep -qx CHANGELOG.md <<<"$changed" &&
      ! grep -qvE "^(CHANGELOG\.md|$dir/.*|(.*/)?Cargo\.(toml|lock)|info\.plist)$" <<<"$changed"; then
      return 0
    fi
    die "add an entry in $dir/"
  fi
  listed=""
  while IFS= read -r f; do
    validate "$f"
    listed+=" $(field "$f" issue | grep -oE '[0-9]+' | paste -sd' ' - || true)"
  done <<<"$added"
  for n in $(git log --format=%B "$range" |
    grep -oiE '(^|[^[:alnum:]_])(close[sd]?|fix(es|ed)?|resolve[sd]?):? +#[0-9]+' |
    grep -oE '#[0-9]+' | tr -d '#' || true); do
    [[ " $listed " == *" $n "* ]] || die "a commit closes #$n: add 'issue: $n' to an entry"
  done
}

release() {
  local version=$1 pair f heading out people
  shopt -s nullglob
  local all=("$dir"/{added,changed,fixed,other}-*.md)
  [ ${#all[@]} -gt 0 ] || die "nothing to release"
  for f in "${all[@]}"; do validate "$f"; done
  out=$(mktemp)
  {
    echo "## $version"
    for pair in added:Added changed:Changed fixed:Fixed other:Other; do
      heading=1
      for f in "$dir/${pair%:*}"-*.md; do
        if [ $heading = 1 ]; then printf '\n### %s\n\n' "${pair#*:}"; heading=0; fi
        entry "$f"
      done
    done
    people=$(for f in "${all[@]}"; do names "$f"; done | sort -u)
    printf '\n### Contributors\n\n%s\n\n' "$(paste -sd, - <<<"$people" | sed 's/,/, /g')"
  } >"$out"
  if [ ! -f CHANGELOG.md ]; then
    { printf '# Changelog\n\n'; cat "$out"; } >CHANGELOG.md
  elif [[ $(head -n1 CHANGELOG.md) == '# '* ]]; then
    # keep the title on top
    { head -n1 CHANGELOG.md; echo; cat "$out"; tail -n +2 CHANGELOG.md | sed '/./,$!d'; } >"$out.new"
    cat "$out.new" >CHANGELOG.md
    rm "$out.new"
  else
    cat CHANGELOG.md >>"$out"
    cat "$out" >CHANGELOG.md
  fi
  rm "$out" "${all[@]}"
}

case "${1:-}" in
  check) check "${2:?base ref}" ;;
  release) release "${2:?version}" ;;
  notes) awk -v h="## ${2:?version}" '$0 == h { on = 1; next } /^## / || /^### v?[0-9]/ { on = 0 } on' CHANGELOG.md ;;
  *) die "usage: changelog.sh check <base> | release <version> | notes <version>" ;;
esac
