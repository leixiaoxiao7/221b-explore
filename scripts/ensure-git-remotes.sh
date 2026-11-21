#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

fix_repo() {
  local dir="$1"
  local url="$2"
  if [[ ! -d "$dir/.git" ]]; then
    echo "SKIP $dir (no .git — run ./scripts/clone-repos.sh)"
    return
  fi
  (
    cd "$dir"
    current="$(git remote get-url origin 2>/dev/null || true)"
    if [[ "$current" != "$url" ]]; then
      git remote remove origin 2>/dev/null || true
      git remote add origin "$url"
      echo "FIXED $dir origin -> $url"
    else
      echo "OK    $dir -> $url"
    fi
    branch="$(git branch --show-current)"
    git remote set-head origin -a 2>/dev/null || true
    if git rev-parse --verify "origin/$branch" >/dev/null 2>&1; then
      git branch -u "origin/$branch" "$branch" 2>/dev/null || true
    fi
  )
}

fix_repo . git@github.com:leixiaoxiao7/221b-explore.git
fix_repo 221b-go git@github.com:leixiaoxiao7/221b-go.git
fix_repo 221b-web git@github.com:leixiaoxiao7/221b-web.git
fix_repo 221b-ai-agent git@github.com:leixiaoxiao7/221b-ai-agent.git

echo ""
echo "Push Go backend only:"
echo "  cd 221b-go && git status && git push -u origin \$(git branch --show-current)"