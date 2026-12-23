#!/bin/bash
# Push work that is only on this PC to transfer branches on GitHub.
# Never touches main/master on GitHub, the working trees, the real index or the current branch.
# Uncommitted files of each working folder go as ONE snapshot commit made through a temporary index.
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
#   RESULT skipped nogit|nocommit|stash|detached|big <what>   work that this script does NOT upload
#   LIST<TAB><project><TAB><branch><TAB><file>       a file that goes (or would go) to GitHub
#   ENV<TAB><project><TAB><branch><TAB><file>        the .env file that blocks the branch
#   NEW<TAB><project><TAB><branch><TAB><file>        a file that the approved list does not have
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
# .env, .env.<anything>, and everything in a folder with such a name; not the templates.
ENVRX='(^|/)\.env($|[./])'
TPLRX='(^|/)\.env\.(example|sample|template|dist)$'
KEEP=(':(exclude)video-work' ':(exclude).claude/worktrees')
NOENV=(':(exclude,glob,icase)**/.env' ':(exclude,glob,icase)**/.env/**' ':(exclude,glob,icase)**/.env.*' ':(exclude,glob,icase)**/.env.*/**')
TPLS=(':(glob,icase)**/.env.example' ':(glob,icase)**/.env.sample' ':(glob,icase)**/.env.template' ':(glob,icase)**/.env.dist')

# NUL-separated names on stdin -> one plain name per line, sorted.
plain_names() { LC_ALL=C tr '\n\r\t\000' '???\n' | LC_ALL=C sed -e 's:/$::' -e '/^$/d' | LC_ALL=C sort -u; }
# The names on stdin that are .env files (exit 0 also when there is none).
only_env() { LC_ALL=C grep -Ei "$ENVRX" | LC_ALL=C grep -Eiv "$TPLRX"; return 0; }

# commit_files <folder> <commit>: every file of the commits that origin does not have. -c: a merge commit
# shows the files that differ from ALL its parents (what the merge itself added); the rest is in the
# commits of the parents, which are here too, or on origin already. Fails when git fails.
commit_files() {
  ( set -o pipefail
    git -C "$1" rev-list "$2" --not --remotes=origin \
      | git -C "$1" diff-tree --stdin -r -c --root --no-commit-id --no-renames --name-only -z | plain_names )
}
# tree_files <folder> <commit> <tree>: the files in which the tree differs from the commit.
tree_files() { ( set -o pipefail; git -C "$1" diff-tree -r --no-renames --name-only -z "$2" "$3" | plain_names ); }

# rows <word> <project> <branch>: one line for programs per name on stdin.
rows() { local f; while IFS= read -r f; do printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$f"; done; }

# not_in <file with names>: the names on stdin that the file does not have.
not_in() { SYN_KNOWN="$1" LC_ALL=C awk 'BEGIN { while ((getline l < ENVIRON["SYN_KNOWN"]) > 0) known[l] = 1 } !($0 in known)'; }

# unapproved <project> <branch>: NEW lines for the names on stdin that the person did not see. True when there are some.
unapproved() {
  [ -n "$APPROVED" ] || return 1
  local new
  new=$(not_in "$SCR/approved")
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
    SYN_P="$p" LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") } $1 == "LIST" && $2 == ENVIRON["SYN_P"] { print $4 }' "$APPROVED" > "$SCR/approved"
  fi
  # 0. work in "git stash": this script never uploads it
  st=$(git -C "$R" stash list 2>/dev/null | wc -l | tr -d ' ')
  if [ "$st" -gt 0 ]; then
    echo "  stash: $st entries are NOT uploaded (git stash list)"
    echo "RESULT skipped stash $p $st"
  fi
  # 1. local branches with commits that origin does not have
  for b in $(git -C "$R" for-each-ref --format='%(refname:short)' refs/heads); do
    # One fixed commit for the list and for the push: a commit made in between does not slip in.
    h=$(git -C "$R" rev-parse --verify -q "refs/heads/$b^{commit}") || continue
    c=$(git -C "$R" rev-list --count "$h" --not --remotes=origin)
    [ "$c" -gt 0 ] || continue
    if ! names=$(commit_files "$R" "$h"); then
      echo "  branch $b: git could not list the files of its commits; not uploaded"
      echo "RESULT failed $TAG/$b"
      continue
    fi
    envs=$(printf '%s\n' "$names" | only_env)
    if [ -n "$envs" ]; then
      echo "  BLOCKED branch $b: $c commits, a .env file is inside them; this branch is not uploaded"
      printf '%s\n' "$envs" | rows ENV "$p" "$b"
      echo "RESULT blocked $TAG/$b"
      continue
    fi
    if [ -n "$names" ] && printf '%s\n' "$names" | unapproved "$p" "$b"; then continue; fi
    echo "  branch $b: $c commits -> $TAG/$b"
    [ -z "$names" ] || printf '%s\n' "$names" | rows LIST "$p" "$b"
    [ $EXEC = 1 ] || continue
    if git -C "$R" push -q --no-follow-tags --recurse-submodules=no origin "$h:refs/heads/$TAG/$b" 2>&1 | sed 's/^/    /'; [ "${PIPESTATUS[0]}" = 0 ]; then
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
    # Every changed or new file, without the .env files; then the templates of them.
    { git -C "$w" diff --name-only --no-renames -z HEAD -- . "${KEEP[@]}" "${NOENV[@]}"
      git -C "$w" ls-files -z --others --exclude-standard -- . "${KEEP[@]}" "${NOENV[@]}"; } > "$SCR/all" 2>/dev/null
    { git -C "$w" diff --name-only --no-renames -z HEAD -- "${TPLS[@]}" "${KEEP[@]}"
      git -C "$w" ls-files -z --others --exclude-standard -- "${TPLS[@]}" "${KEEP[@]}"; } > "$SCR/tpl" 2>/dev/null
    ex=("${KEEP[@]}" "${NOENV[@]}")
    tpl=()
    : > "$SCR/keep"
    while IFS= read -r -d '' f; do
      # GNU stat (Linux, Git Bash) takes -c %s, the stat of macOS takes -f %z
      s=$(stat -c %s "$w/$f" 2>/dev/null || stat -f %z "$w/$f" 2>/dev/null || echo 0)
      if [ "$s" -gt $MAXBYTES ]; then
        ex+=(":(exclude,literal)$f")
        echo "  skip big file ($s bytes): $name/$f"
        echo "RESULT skipped big $p/$name/$f"
      else
        printf '%s\0' "$f" >> "$SCR/keep"
      fi
    done < "$SCR/all"
    while IFS= read -r -d '' f; do
      tpl+=(":(literal)$f")
      printf '%s\0' "$f" >> "$SCR/keep"
    done < "$SCR/tpl"
    files=$(plain_names < "$SCR/keep")
    if [ -z "$files" ]; then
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
    n=$(printf '%s\n' "$files" | wc -l | tr -d ' ')
    # The snapshot has HEAD as parent: the commits of HEAD that origin lacks go up with it.
    if ! base=$(git -C "$w" rev-parse --verify -q 'HEAD^{commit}'); then
      echo "  $name: no commit yet, a snapshot is not possible: NOT uploaded"
      echo "RESULT skipped nocommit $p/$name"
      continue
    fi
    if ! below=$(commit_files "$w" "$base"); then
      echo "  snapshot $name: git could not list the commits below it; not uploaded"
      echo "RESULT failed $TAG/wip/$name"
      continue
    fi
    envs=$(printf '%s\n' "$below" | only_env)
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
    if [ -n "$(git -C "$w" ls-remote origin "refs/heads/$TAG/wip/$name" 2>/dev/null)" ]; then
      echo "    already on GitHub from an earlier run of this tag: kept as it is (use a new --tag for a new snapshot)"
      echo "RESULT kept $TAG/wip/$name"
      continue
    fi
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
    late=$(printf '%s\n' "$got" | sed '/^$/d' | not_in "$SCR/listed")
    if [ -n "$late" ]; then
      echo "  CHANGED wip/$name: files appeared after the list was made; not uploaded"
      printf '%s\n' "$late" | rows NEW "$p" "wip/$name"
      echo "RESULT changed $TAG/wip/$name"
      continue
    fi
    if cm=$(git -C "$w" commit-tree "$t" -p "$base" -m "Snapshot of uncommitted work, $name (Synedria transfer; working folder unchanged)") \
      && git -C "$w" push -q --no-follow-tags --recurse-submodules=no origin "$cm:refs/heads/$TAG/wip/$name"; then
      echo "    pushed $cm"
      echo "RESULT pushed $TAG/wip/$name"
    else
      echo "RESULT failed $TAG/wip/$name"
    fi
  done
done
