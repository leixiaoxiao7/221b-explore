#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

clone_into() {
  local dir="$1"
  local url="$2"
  if [ -d "$dir/.git" ]; then
    echo "$dir already has its own git repository, skip"
    return
  fi
  if [ -d "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    echo "$dir exists and is not empty, skip"
    return
  fi
  git clone "$url" "$dir"
}

clone_into 221b-go git@github.com:leixiaoxiao7/221b-go.git
clone_into 221b-web git@github.com:leixiaoxiao7/221b-web.git
clone_into 221b-ai-agent git@github.com:leixiaoxiao7/221b-ai-agent.git
