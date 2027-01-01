#!/bin/bash
# Push work that is only on this PC to transfer branches on GitHub.
# Never touches main/master on GitHub, the working trees, the real index or the current branch.
# Uncommitted files of each working folder go as ONE snapshot commit made through a temporary index.
# "GitHub has it" means what the server answers NOW (git ls-remote to the address that git pushes to), never
# refs/remotes/origin/...: these stay on this computer after a branch is deleted on GitHub, or when origin
# points to another repository. When the server has commits that this computer does not know (another
# computer pushed), their objects are downloaded (git fetch by address), so that the list has only the work
# of this computer. That changes no branch, tag, remote ref, FETCH_HEAD, setting or file: only .git/objects
# gets commits that git removes by itself later. A shallow or partial clone is not touched (RESULT behind).
# When the server does not answer within SYN_ASK_SECONDS (30), or the commits do not arrive within
# SYN_FETCH_SECONDS (120), nothing of that project is listed or uploaded. Needs git 2.29 or newer.
# RULE: nothing goes up that the list (the LIST lines) does not show. The list holds every file of every
# commit that GitHub does not have (also files that a merge commit adds, and the commits below the
# snapshot of a worktree without a branch) and every file of a snapshot.
# Uncommitted .env files are left out of a snapshot (also when .gitignore misses them). A branch whose
# commits that GitHub does not have contain a .env file is NOT pushed at all (RESULT blocked), and the
# same holds for a snapshot on top of such commits. Capital letters do not matter (.ENV). The templates
# .env.example, .env.sample, .env.template and .env.dist hold no passwords: they are listed and go up.
# Files over 50 MB without a commit are skipped.
# Usage: bash push-transfer-branches.sh --root <folder of the projects> [--execute] [--approved <file>]
#                                       [--tag transfer/<computer>-YYYYMMDD] [project ...]
#   Windows (Git Bash): --root C:/dev   Mac: --root ~/dev (use the full path; bash 3.2 of macOS is enough)
#   --root is required (there is no default folder; without it the script stops with exit code 2).
#   no --execute = dry run; no project = every git folder directly under --root.
#   --approved: the output of the dry run that the person saw. A branch or snapshot with a file that is not
#   in its LIST lines (same project) is not pushed: RESULT changed, and NEW lines name the files.
# Output lines for programs (the Synedria app, scripts/mac/move-to-server.py):
#   RESULT pushed|kept|failed <branch>      with --execute (failed also when the list cannot be made)
#   RESULT blocked <branch>                 a .env file is inside commits that GitHub does not have
#   RESULT changed <branch>                 it has files that the approved list does not have
#   RESULT unreachable <project>            the server did not answer: nothing listed, nothing uploaded
#   RESULT behind <project>                 the server has newer commits and they could not be downloaded:
#                                           nothing listed, nothing uploaded
#   RESULT skipped nogit|noorigin|pushoff|nocommit|stash|detached|big <what>   work that this script does NOT upload
#   COUNT<TAB><project><TAB><commits>       commits that the server does not have
#   LIST<TAB><project><TAB><branch><TAB><file>       a file that goes (or would go) to GitHub
#   ENV<TAB><project><TAB><branch><TAB><file>        the .env file that blocks the branch
#   NEW<TAB><project><TAB><branch><TAB><file>        a file that the approved list does not have
# A branch with only empty commits has one LIST line: "(commits without files)".
# A snapshot whose branch name is taken by another one (two copies of a repository, two worktrees with the
# same folder name) gets a longer name; "kept" means that the same content is there already.
# In these lines a tab or a line end inside a file name is written as "?".
TAG=transfer/manual-$(date +%Y%m%d-%H%M)
EXEC=0
ROOT=""
APPROVED=""
PROJECTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --execute) EXEC=1 ;;
    --tag) TAG="$2"; shift ;;
    --root)
      if [ $# -lt 2 ] || [ -z "$2" ]; then echo "ERROR: --root needs a folder (the folder of the projects)." >&2; exit 2; fi
      ROOT="$2"
      while [ "${ROOT%/}" != "$ROOT" ]; do ROOT="${ROOT%/}"; done
      if [ -z "$ROOT" ]; then echo "ERROR: --root must be the folder of the projects, not the root of the disk (/)." >&2; exit 2; fi
      shift ;;
    --approved)
      if [ $# -lt 2 ] || [ ! -f "$2" ]; then echo "ERROR: --approved needs a file (the output of the dry run)." >&2; exit 2; fi
      APPROVED="$2"; shift ;;
    --*) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    *) PROJECTS+=("$1") ;;
  esac
  shift
done
if [ -z "$ROOT" ]; then
  echo "ERROR: --root is required: give the folder of the projects, for example --root ~/dev (Mac) or --root C:/dev (Git Bash)." >&2
  exit 2
fi
if [ ! -d "$ROOT" ]; then
  echo "ERROR: --root is not a folder: $ROOT" >&2
  exit 2
fi
if [ ${#PROJECTS[@]} -eq 0 ]; then for d in "$ROOT"/*/; do [ -e "$d.git" ] && PROJECTS+=("$(basename "$d")"); done; fi
echo "tag: $TAG   execute: $EXEC   projects: ${PROJECTS[*]}"
MAXBYTES=50000000
SCR=$(mktemp -d "${TMP:-/tmp}/synpush.XXXXXX") || { echo "ERROR: no temporary folder." >&2; exit 2; }
trap 'rm -rf "$SCR"' EXIT
export GIT_NO_REPLACE_OBJECTS=1
# No question and no window: a server that needs a password fails at once.
export GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never GIT_ASKPASS=true SSH_ASKPASS=true
ASK=${SYN_ASK_SECONDS:-30}
LOAD=${SYN_FETCH_SECONDS:-120}
SLOW=" "
EMPTY='(commits without files)'
# .env, .env.<anything>, and everything in a folder with such a name; not the templates.
ENVRX='(^|/)\.env($|[./])'
TPLRX='(^|/)\.env\.(example|sample|template|dist)$'
KEEP=(':(exclude).claude/worktrees')
NOENV=(':(exclude,glob,icase)**/.env' ':(exclude,glob,icase)**/.env/**' ':(exclude,glob,icase)**/.env.*' ':(exclude,glob,icase)**/.env.*/**')
TPLS=(':(glob,icase)**/.env.example' ':(glob,icase)**/.env.sample' ':(glob,icase)**/.env.template' ':(glob,icase)**/.env.dist')

# git in folder $1. The snapshot is a commit, and a commit needs a name: where git has none (user.name and
# user.email were never set), this one command gets one. No setting changes.
snapshot_git() {
  if git -C "$1" var GIT_AUTHOR_IDENT >/dev/null 2>&1 && git -C "$1" var GIT_COMMITTER_IDENT >/dev/null 2>&1; then git -C "$@"
  else GIT_AUTHOR_NAME='Synedria transfer' GIT_AUTHOR_EMAIL='synedria@localhost' GIT_COMMITTER_NAME='Synedria transfer' GIT_COMMITTER_EMAIL='synedria@localhost' git -C "$@"; fi
}

# NUL-separated names on stdin -> one plain name per line, sorted.
plain_names() { LC_ALL=C tr '\n\r\t\000' '???\n' | LC_ALL=C sed -e 's:/$::' -e '/^$/d' | LC_ALL=C sort -u; }
# The names on stdin that are .env files. No match is fine; it fails only when grep itself fails.
only_env() {
  local a
  a=$(LC_ALL=C grep -Ei "$ENVRX"); [ $? -le 1 ] || return 1
  [ -n "$a" ] || return 0
  printf '%s\n' "$a" | LC_ALL=C grep -Eiv "$TPLRX"; [ $? -le 1 ]
}

# limited <seconds> <file for stdin> <command ...>: fails with 124 when the command does not end in time. The
# command gets its own process group (set -m), so that the ssh or https program below git ends with it.
limited() {
  local pid end in="$2"
  end=$((SECONDS + $1)); shift 2
  set -m
  "$@" < "$in" &
  pid=$!
  set +m
  while kill -0 "$pid" 2>/dev/null; do
    if [ $SECONDS -ge $end ]; then
      kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      echo "no answer in time: $*" >&2
      return 124
    fi
    sleep 0.2
  done
  wait "$pid"
}

# ask_server <folder> <address>: what the server has now -> $SCR/refs (<commit><TAB><ref>). Fails when it does
# not answer in time; the next project with the same server is then not asked again.
ask_server() {
  local host rc
  host=${2#*://}; host=${host#*@}; host=${host%%[/:]*}
  if [ -n "$host" ]; then case "$SLOW" in *" $host "*) echo "$host did not answer before" >&2; return 1 ;; esac; fi
  limited "$ASK" /dev/null git -C "$1" ls-remote --heads --tags -- "$2" > "$SCR/refs"
  rc=$?
  [ $rc != 124 ] || [ -z "$host" ] || SLOW="$SLOW$host "
  return $rc
}

# load_newer <folder> <address>: downloads the commits of the branches in $SCR/newer, only into .git/objects.
# Every option that could write a ref, prune, run maintenance or go into submodules is turned off, also when
# the settings of the person turn it on. Fails for a shallow or partial clone: a fetch could change these.
load_newer() {
  [ "$(git -C "$1" rev-parse --is-shallow-repository)" = false ] || { echo "shallow clone: not fetched" >&2; return 1; }
  if git -C "$1" config --get-regexp '^(extensions\.partialclone|remote\..*\.(promisor|partialclonefilter))$' >/dev/null; then
    echo "partial clone: not fetched" >&2
    return 1
  fi
  limited "$LOAD" "$SCR/newer" git -C "$1" -c gc.auto=0 -c maintenance.auto=false -c fetch.writeCommitGraph=false \
    fetch -q --no-tags --no-prune --no-prune-tags --no-write-fetch-head --recurse-submodules=no --refmap= --stdin "$2"
}

# known_commits <folder>: $SCR/known = "^<commit>" for everything the server has and this computer knows too.
# $SCR/newer = the branches of the server whose last commit this computer does not know (not transfer/...:
# these are uploads of this script from other computers). Fails when git fails.
known_commits() {
  local a b c
  while read -r a b; do [ -z "$a" ] || printf '%s\n' "$a"; done < "$SCR/refs" > "$SCR/ids"
  GIT_NO_LAZY_FETCH=1 git -C "$1" cat-file --batch-check='%(objectname) %(objecttype)' < "$SCR/ids" > "$SCR/have" || return 1
  : > "$SCR/known"
  : > "$SCR/away"
  while read -r a b c; do
    case "$b" in
      commit) printf '^%s\n' "$a" >> "$SCR/known" ;;
      missing) printf '%s\n' "$a" >> "$SCR/away" ;;
    esac
  done < "$SCR/have"
  : > "$SCR/newer"
  [ -s "$SCR/away" ] || return 0
  while read -r a b; do
    case "$b" in
      refs/heads/transfer/*) ;;
      refs/heads/*) while read -r c; do [ "$a" != "$c" ] || { printf '%s\n' "$b" >> "$SCR/newer"; break; }; done < "$SCR/away" ;;
    esac
  done < "$SCR/refs"
  return 0
}
# count_new <folder> <commit>: how many commits the server does not have.
count_new() { git -C "$1" rev-list --count "$2" --stdin < "$SCR/known"; }

# commit_files <folder> <commit>: every file of the commits that the server does not have. -c: a merge commit
# shows the files that differ from ALL its parents (what the merge itself added); the rest is in the
# commits of the parents, which are here too, or on the server already. Fails when git fails.
commit_files() {
  ( set -o pipefail
    git -C "$1" rev-list "$2" --stdin < "$SCR/known" \
      | git -C "$1" diff-tree --stdin -r -c --root --no-commit-id --no-renames --name-only -z | plain_names )
}
NL='
'
# GNU stat (Linux, Git Bash) takes -c %s, the stat of macOS takes -f %z
if stat -c %s / >/dev/null 2>&1; then STAT=(-c '%s %n'); else STAT=(-f '%z %N'); fi
# big_files <folder>: the names in $SCR/all that are over the limit, one per line.
big_files() {
  [ -s "$SCR/all" ] || return 0
  ( cd "$1" && xargs -0 stat "${STAT[@]}" -- < "$SCR/all" 2>/dev/null ) \
    | while read -r a b; do [ "$a" -le $MAXBYTES ] 2>/dev/null || printf '%s\n' "$b"; done
}
# tree_files <folder> <commit> <tree>: the files in which the tree differs from the commit.
tree_files() { ( set -o pipefail; git -C "$1" diff-tree -r --no-renames --name-only -z "$2" "$3" | plain_names ); }

# rows <word> <project> <branch>: one line for programs per name on stdin.
rows() { local f; while IFS= read -r f; do printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$f"; done; }

# not_in <file with names>: the names on stdin that the file does not have.
not_in() { SYN_KNOWN="$1" LC_ALL=C awk 'BEGIN { while ((getline l < ENVIRON["SYN_KNOWN"]) > 0) known[l] = 1 } !($0 in known)'; }

# unapproved <project> <branch>: NEW lines for the names on stdin that the person did not see. True (do not
# upload) when there are some, and also when the comparison itself fails.
unapproved() {
  [ -n "$APPROVED" ] || return 1
  local new
  if ! new=$(not_in "$SCR/approved"); then
    echo "  $2: the comparison with the approved list failed; not uploaded"
    echo "RESULT failed $TAG/$2"
    return 0
  fi
  [ -n "$new" ] || return 1
  echo "  CHANGED $2: it has files that the list did not show; not uploaded"
  printf '%s\n' "$new" | rows NEW "$1" "$2"
  echo "RESULT changed $TAG/$2"
}

for p in "${PROJECTS[@]}"; do
  R="$ROOT/$p"
  echo "=== $p"
  if ! git -C "$R" rev-parse --git-dir >/dev/null 2>&1; then
    echo "  not a git folder, nothing to push"
    echo "RESULT skipped nogit $p"
    continue
  fi
  if [ -n "$APPROVED" ]; then
    # When this fails the file is empty or short: more is refused, never less.
    SYN_P="$p" LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") } $1 == "LIST" && $2 == ENVIRON["SYN_P"] { print $4 }' "$APPROVED" > "$SCR/approved"
  fi
  # 0. work in "git stash": this script never uploads it
  st=$(git -C "$R" stash list 2>/dev/null | wc -l | tr -d ' ')
  if [ "$st" -gt 0 ]; then
    echo "  stash: $st entries are NOT uploaded (git stash list)"
    echo "RESULT skipped stash $p $st"
  fi
  # The address that a push goes to; asked now, and used for every push below.
  if ! url=$(git -C "$R" remote get-url --push origin 2>/dev/null) || [ -z "$url" ]; then
    echo "  no origin address: NOT uploaded"
    echo "RESULT skipped noorigin $p"
    continue
  fi
  url=$(printf '%s\n' "$url" | sed -n 1p)
  # "no_push" and the like: not an address and not a folder, the usual way to turn pushing off.
  case "$url" in *[/:\\]*) ;; *) [ -e "$R/$url" ] || { echo "  uploading is turned off (pushurl): NOT uploaded"; echo "RESULT skipped pushoff $p"; continue; } ;; esac
  if ! ask_server "$R" "$url" || ! known_commits "$R"; then
    echo "  the server of origin did not answer: nothing listed, NOT uploaded"
    echo "RESULT unreachable $p"
    continue
  fi
  if [ -s "$SCR/newer" ]; then
    echo "  the server has newer commits: downloading their objects (no branch and no file here changes)"
    if ! load_newer "$R" "$url" || ! known_commits "$R" || [ -s "$SCR/newer" ]; then
      echo "  the newer commits could not be downloaded: nothing listed, NOT uploaded"
      echo "RESULT behind $p"
      continue
    fi
  fi
  # 1. local branches with commits that the server does not have
  # lstrip and not :short, which writes "heads/x" for a branch x when a tag x exists
  for b in $(git -C "$R" for-each-ref --format='%(refname:lstrip=2)' refs/heads); do
    # One fixed commit for the list and for the push: a commit made in between does not slip in.
    if ! h=$(git -C "$R" rev-parse --verify -q "refs/heads/$b^{commit}") || ! c=$(count_new "$R" "$h"); then
      echo "  branch $b: git could not read it; not uploaded"
      echo "RESULT failed $TAG/$b"
      continue
    fi
    [ "$c" -gt 0 ] || continue
    if ! names=$(commit_files "$R" "$h"); then
      echo "  branch $b: git could not list the files of its commits; not uploaded"
      echo "RESULT failed $TAG/$b"
      continue
    fi
    [ -n "$names" ] || names="$EMPTY"
    if ! envs=$(printf '%s\n' "$names" | only_env); then
      echo "  branch $b: the search for .env files failed; not uploaded"
      echo "RESULT failed $TAG/$b"
      continue
    fi
    if [ -n "$envs" ]; then
      echo "  BLOCKED branch $b: $c commits, a .env file is inside them; this branch is not uploaded"
      printf '%s\n' "$envs" | rows ENV "$p" "$b"
      echo "RESULT blocked $TAG/$b"
      continue
    fi
    if printf '%s\n' "$names" | unapproved "$p" "$b"; then continue; fi
    echo "  branch $b: $c commits -> $TAG/$b"
    printf '%s\n' "$names" | rows LIST "$p" "$b"
    [ $EXEC = 1 ] || continue
    if git -C "$R" push -q --no-follow-tags --recurse-submodules=no "$url" "$h:refs/heads/$TAG/$b" 2>&1 | sed 's/^/    /'; [ "${PIPESTATUS[0]}" = 0 ]; then
      printf '^%s\n' "$h" >> "$SCR/known"
      echo "RESULT pushed $TAG/$b"
    else
      echo "RESULT failed $TAG/$b"
    fi
  done
  # 2. uncommitted changes, one snapshot commit per working folder
  first=1
  wts=()
  dets=()
  w=""
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) w="${line#worktree }"; wts+=("$w"); dets+=(0) ;;
      detached) [ ${#dets[@]} -gt 0 ] && dets[$((${#dets[@]} - 1))]=1 ;;
    esac
  done < <(git -C "$R" worktree list --porcelain)
  i=0
  while [ $i -lt ${#wts[@]} ]; do
    w="${wts[$i]}"
    det="${dets[$i]}"
    i=$((i + 1))
    # The first entry of the list is always the main working folder of the project.
    if [ $first = 1 ]; then name=main; first=0; else name=$(basename "$w"); fi
    [ -d "$w" ] || continue
    if ! base=$(git -C "$w" rev-parse --verify -q 'HEAD^{commit}'); then
      # No commit yet: also files that are only staged (git diff HEAD cannot show them).
      if [ -n "$(git -C "$w" ls-files --cached --others --exclude-standard -- . "${KEEP[@]}" | sed -n 1p)" ]; then
        echo "  $name: no commit yet, a snapshot is not possible: NOT uploaded"
        echo "RESULT skipped nocommit $p/$name"
      fi
      continue
    fi
    # Every changed or new file, without the .env files; then the templates of them.
    if ! { git -C "$w" diff --name-only --no-renames -z "$base" -- . "${KEEP[@]}" "${NOENV[@]}" \
      && git -C "$w" ls-files -z --others --exclude-standard -- . "${KEEP[@]}" "${NOENV[@]}"; } > "$SCR/all" \
      || ! { git -C "$w" diff --name-only --no-renames -z "$base" -- "${TPLS[@]}" "${KEEP[@]}" \
      && git -C "$w" ls-files -z --others --exclude-standard -- "${TPLS[@]}" "${KEEP[@]}"; } > "$SCR/tpl"; then
      echo "  snapshot $name: git could not list the changed files; not uploaded"
      echo "RESULT failed $TAG/wip/$name"
      continue
    fi
    ex=("${KEEP[@]}" "${NOENV[@]}")
    tpl=()
    # The sizes in few calls of stat (one call per file takes many minutes on Windows with a long list).
    bigs=$(big_files "$w")
    if [ -z "$bigs" ]; then cp "$SCR/all" "$SCR/keep"; else
      : > "$SCR/keep"
      while IFS= read -r -d '' f; do
        case "$NL$bigs$NL" in
          *"$NL$f$NL"*)
            ex+=(":(exclude,literal)$f")
            echo "  skip big file (over $MAXBYTES bytes): $name/$f"
            echo "RESULT skipped big $p/$name/$f" ;;
          *) printf '%s\0' "$f" >> "$SCR/keep" ;;
        esac
      done < "$SCR/all"
    fi
    while IFS= read -r -d '' f; do
      tpl+=(":(literal)$f")
      printf '%s\0' "$f" >> "$SCR/keep"
    done < "$SCR/tpl"
    files=$(plain_names < "$SCR/keep")
    if [ -z "$files" ]; then
      # A detached worktree with commits that no branch and no remote has: nothing carries them.
      if [ "$det" = 1 ]; then
        { cat "$SCR/known"; git -C "$R" for-each-ref --format='^%(objectname)' refs/heads; } > "$SCR/known2"
        dc=$(git -C "$w" rev-list --count "$base" --stdin < "$SCR/known2" || echo 0)
        if [ "$dc" -gt 0 ]; then
          echo "  worktree $name: $dc commits without a branch (detached) are NOT uploaded"
          echo "RESULT skipped detached $p/$name $dc"
        fi
      fi
      continue
    fi
    n=$(printf '%s\n' "$files" | wc -l | tr -d ' ')
    # The snapshot has HEAD as parent: the commits of HEAD that the server lacks go up with it.
    if ! below=$(commit_files "$w" "$base"); then
      echo "  snapshot $name: git could not list the commits below it; not uploaded"
      echo "RESULT failed $TAG/wip/$name"
      continue
    fi
    if ! envs=$(printf '%s\n' "$below" | only_env); then
      echo "  snapshot $name: the search for .env files failed; not uploaded"
      echo "RESULT failed $TAG/wip/$name"
      continue
    fi
    if [ -n "$envs" ]; then
      echo "  BLOCKED snapshot $name: $n changed files, but a .env file is inside the commits below it; not uploaded"
      printf '%s\n' "$envs" | rows ENV "$p" "wip/$name"
      echo "RESULT blocked $TAG/wip/$name"
      continue
    fi
    # What goes up with this snapshot. The commits of a branch are in the list under that branch; a
    # detached worktree has no branch, so its commits are listed here.
    all=$(printf '%s\n%s\n' "$files" "$below" | sed '/^$/d' | LC_ALL=C sort -u)
    if printf '%s\n' "$all" | unapproved "$p" "wip/$name"; then continue; fi
    if [ "$det" = 1 ]; then shown="$all"; else shown="$files"; fi
    echo "  snapshot $name: $n changed files -> $TAG/wip/$name"
    printf '%s\n' "$shown" | rows LIST "$p" "wip/$name"
    [ $EXEC = 1 ] || continue
    idx="$SCR/idx"
    rm -f "$idx" "$idx.lock"
    t=$(cd "$w" && export GIT_INDEX_FILE="$idx" && git read-tree "$base" && git add -A -- . "${ex[@]}" \
      && { [ ${#tpl[@]} -eq 0 ] || git add -A -- "${tpl[@]}"; } && git write-tree) || t=""
    # The last check, on the finished tree: a file that appeared after the list was made stops this snapshot.
    printf '%s\n' "$files" > "$SCR/listed"
    if [ -z "$t" ] || ! got=$(tree_files "$w" "$base" "$t"); then
      echo "RESULT failed $TAG/wip/$name"
      continue
    fi
    if ! late=$(printf '%s\n' "$got" | sed '/^$/d' | not_in "$SCR/listed"); then
      echo "RESULT failed $TAG/wip/$name"
      continue
    fi
    if [ -n "$late" ]; then
      echo "  CHANGED wip/$name: files appeared after the list was made; not uploaded"
      printf '%s\n' "$late" | rows NEW "$p" "wip/$name"
      echo "RESULT changed $TAG/wip/$name"
      continue
    fi
    # The branch name: free, or taken by exactly this content (an earlier run: kept), or taken by another
    # working folder with the same name: then a second name made of the content.
    state=""
    for to in "wip/$name" "wip/$name-$(printf %.7s "$base")-$(printf %.10s "$t")"; do
      there=""
      while read -r a b; do [ "$b" != "refs/heads/$TAG/$to" ] || there="$a"; done < "$SCR/refs"
      if [ -z "$there" ]; then state=free; break; fi
      if [ "$(git -C "$w" rev-parse -q --verify "$there^{tree}" 2>/dev/null)" = "$t" ] \
        && [ "$(git -C "$w" rev-parse -q --verify "$there^" 2>/dev/null)" = "$base" ]; then state=same; break; fi
    done
    if [ "$state" = same ]; then
      echo "    already on GitHub with the same content, from an earlier run of this tag"
      echo "RESULT kept $TAG/$to"
      continue
    fi
    if [ "$state" = free ] && cm=$(snapshot_git "$w" commit-tree "$t" -p "$base" -m "Snapshot of uncommitted work, $name (Synedria transfer; working folder unchanged)") \
      && git -C "$R" push -q --no-follow-tags --recurse-submodules=no "$url" "$cm:refs/heads/$TAG/$to"; then
      printf '^%s\n' "$cm" >> "$SCR/known"
      printf '%s\trefs/heads/%s\n' "$cm" "$TAG/$to" >> "$SCR/refs"
      echo "    pushed $cm"
      echo "RESULT pushed $TAG/$to"
    else
      echo "RESULT failed $TAG/$to"
    fi
  done
  if [ $EXEC = 0 ]; then
    # The number for the page, by the same rule as the list: every branch and every worktree without a branch.
    git -C "$R" for-each-ref --format='%(objectname)' refs/heads > "$SCR/tips"
    i=0
    while [ $i -lt ${#wts[@]} ]; do
      [ "${dets[$i]}" = 1 ] && git -C "${wts[$i]}" rev-parse --verify -q 'HEAD^{commit}' >> "$SCR/tips" 2>/dev/null
      i=$((i + 1))
    done
    total=0
    [ ! -s "$SCR/tips" ] || total=$(cat "$SCR/tips" "$SCR/known" | git -C "$R" rev-list --count --stdin) || total=""
    [ -z "$total" ] || printf 'COUNT\t%s\t%s\n' "$p" "$total"
  fi
done
