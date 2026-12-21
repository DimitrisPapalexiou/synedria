#!/bin/bash
# Push work that is only on this PC to transfer branches on GitHub.
# Never touches main/master on GitHub, the working trees, the real index or the current branch.
# Uncommitted files of each working folder go as ONE snapshot commit made through a temporary index.
# .env files are never included (also when .gitignore misses them); files over 50 MB are skipped.
# Usage: bash push-transfer-branches.sh --root <folder of the projects> [--execute] [--tag transfer/<computer>-YYYYMMDD] [project ...]
#   Windows (Git Bash): --root C:/dev   Mac: --root ~/dev (use the full path; bash 3.2 of macOS is enough)
#   --root is required (there is no default folder; without it the script stops with exit code 2).
#   no --execute = dry run; no project = every git folder directly under --root.
# The Synedria app runs it in the prepare step of a move to the server (app/tools/server-job.ps1) and counts the
# lines that start with RESULT: pushed / kept / failed, followed by the branch name.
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
      # GNU stat (Linux, Git Bash) takes -c %s, the stat of macOS takes -f %z
      s=$(stat -c %s "$w/$f" 2>/dev/null || stat -f %z "$w/$f" 2>/dev/null || echo 0)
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
