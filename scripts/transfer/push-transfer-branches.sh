#!/bin/bash
# Push work that is only on this PC to transfer branches on GitHub.
# Never touches main/master on GitHub, the working trees, the real index or the current branch.
# Uncommitted files of each working folder go as ONE snapshot commit made through a temporary index.
# .env files are never included (also when .gitignore misses them); files over 50 MB are skipped.
# Usage (Git Bash): bash push-transfer-branches.sh [--execute] [--tag transfer/<computer>-YYYYMMDD] [--root C:/dev] [project ...]
#   no --execute = dry run; no project = every git folder directly under --root; --root = folder of the projects.
# The Synedria app runs it in the prepare step of a move to the server (app/tools/server-job.ps1) and counts the
# lines that start with RESULT: pushed / kept / failed, followed by the branch name.
TAG=transfer/manual-$(date +%Y%m%d-%H%M)
EXEC=0
ROOT=/c/dev
PROJECTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --execute) EXEC=1 ;;
    --tag) TAG="$2"; shift ;;
    --root) ROOT="${2%/}"; shift ;;
    *) PROJECTS+=("$1") ;;
  esac
  shift
done
if [ ${#PROJECTS[@]} -eq 0 ]; then for d in "$ROOT"/*/; do [ -e "$d.git" ] && PROJECTS+=("$(basename "$d")"); done; fi
echo "tag: $TAG   execute: $EXEC   projects: ${PROJECTS[*]}"
SCR="${TMP:-/tmp}"
MAXBYTES=50000000
for p in "${PROJECTS[@]}"; do
  R="$ROOT/$p"
  echo "=== $p"
  # 1. local branches with commits that origin does not have
  if ! git -C "$R" rev-parse --git-dir >/dev/null 2>&1; then echo "  not a git folder, nothing to push"; continue; fi
  for b in $(git -C "$R" for-each-ref --format='%(refname:short)' refs/heads); do
    c=$(git -C "$R" rev-list --count "$b" --not --remotes=origin)
    [ "$c" -gt 0 ] || continue
    echo "  branch $b: $c commits -> $TAG/$b"
    [ $EXEC = 1 ] || continue
    if git -C "$R" push -q origin "refs/heads/$b:refs/heads/$TAG/$b" 2>&1 | sed 's/^/    /'; [ "${PIPESTATUS[0]}" = 0 ]; then
      echo "RESULT pushed $TAG/$b"
    else
      echo "RESULT failed $TAG/$b"
    fi
  done
  # 2. uncommitted changes, one snapshot commit per working folder
  first=1
  git -C "$R" worktree list --porcelain | grep '^worktree ' | cut -d' ' -f2- | while read w; do
    # The first entry of the list is always the main working folder of the project.
    if [ $first = 1 ]; then name=main; first=0; else name=$(basename "$w"); fi
    n=$(git -C "$w" status --porcelain -- . ':(exclude)video-work' ':(exclude).claude/worktrees' | wc -l)
    [ "$n" -gt 0 ] || continue
    ex=(':(exclude)video-work' ':(exclude).claude/worktrees' ':(exclude,glob)**/.env' ':(exclude,glob)**/.env.*')
    while IFS= read -r -d '' f; do
      [ -z "$f" ] && continue
      s=$(stat -c %s "$w/$f" 2>/dev/null || echo 0)
      if [ "$s" -gt $MAXBYTES ]; then ex+=(":(exclude,literal)$f"); echo "  skip big file ($s bytes): $name/$f"; fi
    done < <(git -C "$w" ls-files -z --others --exclude-standard -- . ':(exclude)video-work' ':(exclude).claude/worktrees')
    echo "  snapshot $name: $n changed entries -> $TAG/wip/$name"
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
