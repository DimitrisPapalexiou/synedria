#!/bin/bash
# Push work that is only on this PC to transfer branches on GitHub.
# Never touches main/master on GitHub, the working trees, the real index or the current branch.
# Uncommitted files of each working folder go as ONE snapshot commit made through a temporary index.
# Uncommitted .env files are left out of a snapshot (also when .gitignore misses them). A branch whose
# commits that GitHub does not have contain a .env file is NOT pushed at all (RESULT blocked), and the
# same holds for a snapshot on top of such commits. Files over 50 MB are skipped.
# Usage: bash push-transfer-branches.sh --root <folder of the projects> [--execute] [--tag transfer/<computer>-YYYYMMDD] [project ...]
#   Windows (Git Bash): --root C:/dev   Mac: --root ~/dev (use the full path; bash 3.2 of macOS is enough)
#   --root is required (there is no default folder; without it the script stops with exit code 2).
#   no --execute = dry run; no project = every git folder directly under --root.
# Output lines for programs (the Synedria app, scripts/mac/move-to-server.py):
#   RESULT pushed|kept|failed <branch>      only with --execute
#   RESULT blocked <branch>                 a .env file is inside commits that GitHub does not have
#   RESULT skipped nogit|stash|detached|big <what>   work that this script does NOT upload
#   LIST<TAB><project><TAB><branch><TAB><file>       a file that goes (or would go) to GitHub
#   LIST<TAB><project><TAB><branch><TAB>+<N>         N more files (the list stops at 200 per branch)
#   ENV<TAB><project><TAB><branch><TAB><file>        the .env file that blocks the branch
TAG=transfer/manual-$(date +%Y%m%d-%H%M)
EXEC=0
ROOT=""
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
SCR="${TMP:-/tmp}"
MAXBYTES=50000000
MAXLIST=200
ENVRX='(^|/)\.env($|\.)'

# list_files <project> <branch>: prints LIST lines for the file names on stdin (at most MAXLIST).
list_files() {
  local k=0 f
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    k=$((k + 1))
    [ $k -le $MAXLIST ] && printf 'LIST\t%s\t%s\t%s\n' "$1" "$2" "$f"
  done
  [ $k -gt $MAXLIST ] && printf 'LIST\t%s\t%s\t+%d\n' "$1" "$2" $((k - MAXLIST))
  return 0
}

# env_in_commits <folder> <rev>: the .env files inside the commits of <rev> that origin does not have.
env_in_commits() {
  git -c core.quotepath=off -C "$1" log --name-only --format= "$2" --not --remotes=origin 2>/dev/null | grep -E "$ENVRX" | sort -u
}

for p in "${PROJECTS[@]}"; do
  R="$ROOT/$p"
  echo "=== $p"
  if ! git -C "$R" rev-parse --git-dir >/dev/null 2>&1; then
    echo "  not a git folder, nothing to push"
    echo "RESULT skipped nogit $p"
    continue
  fi
  # 0. work in "git stash": this script never uploads it
  st=$(git -C "$R" stash list 2>/dev/null | wc -l | tr -d ' ')
  if [ "$st" -gt 0 ]; then
    echo "  stash: $st entries are NOT uploaded (git stash list)"
    echo "RESULT skipped stash $p $st"
  fi
  # 1. local branches with commits that origin does not have
  for b in $(git -C "$R" for-each-ref --format='%(refname:short)' refs/heads); do
    c=$(git -C "$R" rev-list --count "$b" --not --remotes=origin)
    [ "$c" -gt 0 ] || continue
    envs=$(env_in_commits "$R" "$b")
    if [ -n "$envs" ]; then
      echo "  BLOCKED branch $b: $c commits, a .env file is inside them; this branch is not uploaded"
      printf '%s\n' "$envs" | while IFS= read -r f; do printf 'ENV\t%s\t%s\t%s\n' "$p" "$b" "$f"; done
      echo "RESULT blocked $TAG/$b"
      continue
    fi
    echo "  branch $b: $c commits -> $TAG/$b"
    git -c core.quotepath=off -C "$R" log --name-only --format= "$b" --not --remotes=origin 2>/dev/null | sort -u | list_files "$p" "$b"
    [ $EXEC = 1 ] || continue
    if git -C "$R" push -q origin "refs/heads/$b:refs/heads/$TAG/$b" 2>&1 | sed 's/^/    /'; [ "${PIPESTATUS[0]}" = 0 ]; then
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
    ex=(':(exclude)video-work' ':(exclude).claude/worktrees' ':(exclude,glob)**/.env' ':(exclude,glob)**/.env.*')
    while IFS= read -r -d '' f; do
      [ -z "$f" ] && continue
      # GNU stat (Linux, Git Bash) takes -c %s, the stat of macOS takes -f %z
      s=$(stat -c %s "$w/$f" 2>/dev/null || stat -f %z "$w/$f" 2>/dev/null || echo 0)
      if [ "$s" -gt $MAXBYTES ]; then
        ex+=(":(exclude,literal)$f")
        echo "  skip big file ($s bytes): $name/$f"
        echo "RESULT skipped big $p/$name/$f"
      fi
    done < <(git -C "$w" ls-files -z --others --exclude-standard -- . ':(exclude)video-work' ':(exclude).claude/worktrees')
    files=$( (git -c core.quotepath=off -C "$w" diff --name-only HEAD -- . "${ex[@]}" 2>/dev/null; \
              git -c core.quotepath=off -C "$w" ls-files --others --exclude-standard -- . "${ex[@]}" 2>/dev/null) | sort -u)
    n=0
    [ -n "$files" ] && n=$(printf '%s\n' "$files" | wc -l | tr -d ' ')
    if [ "$n" -eq 0 ]; then
      # A detached worktree with commits that no branch and no remote has: nothing carries them.
      if [ "$det" = 1 ]; then
        dc=$(git -C "$w" rev-list --count HEAD --not --remotes=origin --branches 2>/dev/null || echo 0)
        if [ "$dc" -gt 0 ]; then
          echo "  worktree $name: $dc commits without a branch (detached) are NOT uploaded"
          echo "RESULT skipped detached $p/$name $dc"
        fi
      fi
      continue
    fi
    # The snapshot has HEAD as parent: the commits of HEAD that origin lacks go up with it.
    envs=$(env_in_commits "$w" HEAD)
    if [ -n "$envs" ]; then
      echo "  BLOCKED snapshot $name: $n changed files, but a .env file is inside the commits below it; not uploaded"
      printf '%s\n' "$envs" | while IFS= read -r f; do printf 'ENV\t%s\t%s\t%s\n' "$p" "wip/$name" "$f"; done
      echo "RESULT blocked $TAG/wip/$name"
      continue
    fi
    echo "  snapshot $name: $n changed files -> $TAG/wip/$name"
    printf '%s\n' "$files" | list_files "$p" "wip/$name"
    [ $EXEC = 1 ] || continue
    if [ -n "$(git -C "$w" ls-remote origin "refs/heads/$TAG/wip/$name" 2>/dev/null)" ]; then
      echo "    already on GitHub from an earlier run of this tag: kept as it is (use a new --tag for a new snapshot)"
      echo "RESULT kept $TAG/wip/$name"
      continue
    fi
    idx="$SCR/idx-$p-$name"
    rm -f "$idx"
    (cd "$w" && export GIT_INDEX_FILE="$idx" && git read-tree HEAD && git add -A -- . "${ex[@]}" \
      && t=$(git write-tree) && cm=$(git commit-tree "$t" -p HEAD -m "Snapshot of uncommitted work, $name (Synedria transfer; working folder unchanged)") \
      && git push -q origin "$cm:refs/heads/$TAG/wip/$name" && echo "    pushed $cm") && echo "RESULT pushed $TAG/wip/$name" || echo "RESULT failed $TAG/wip/$name"
    rm -f "$idx"
  done
done
