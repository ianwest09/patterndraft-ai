#!/data/data/com.termux/files/usr/bin/bash
#
# Upload patterndraft-full-history-2026-11-17.bundle from Google Drive
# to https://github.com/ianwest09/patterndraft-ai (branch: main, repo root)
#
# HOW TO RUN (Termux): paste the heredoc block from the instructions to
# create this file, then run:  bash ~/upload-bundle.sh
# (Do NOT paste-and-run all at once: the script asks questions and you
#  must type the answers yourself.)
#
# Needs once: "Anyone with the link" sharing in Drive (option 1),
# or the file already in Downloads (option 2). No root needed.

set -euo pipefail

REPO="ianwest09/patterndraft-ai"
FILE_NAME="patterndraft-full-history-2026-11-17.bundle"
WORK_DIR="$HOME/patterndraft-upload"
CLONE_DIR="$HOME/patterndraft-ai"
DOWNLOADED="$WORK_DIR/$FILE_NAME"

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# Keep the phone awake during a long download/upload (needs the Termux:API
# app; harmless if absent).
have termux-wake-lock && termux-wake-lock || true
trap 'have termux-wake-lock && termux-wake-unlock || true' EXIT

file_size() { stat -c%s "$1" 2>/dev/null || stat -f%z "$1"; }

drive_id_from() {
  local s="$1" id=""
  local re_file=$'(drive|docs)\\.google\\.com/(file|document)/d/([^/?&\"]+)'
  local re_id=$'[?&]id=([^&\"]+)'
  if [[ "$s" =~ $re_file ]]; then
    id="${BASH_REMATCH[3]}"
  elif [[ "$s" =~ $re_id ]]; then
    id="${BASH_REMATCH[1]}"
  elif [[ "$s" =~ ^[A-Za-z0-9_-]{20,}$ ]]; then
    id="$s"
  fi
  printf '%s' "$id"
}

say "1/5 Installing tools (git, gh, curl, python3) - skipped if already installed"
missing=""
for c in git gh curl python3; do
  have "$c" || missing="$missing $c"
done
if [ -n "$missing" ]; then
  pkg update -y
  # shellcheck disable=SC2086
  pkg install -y $missing
fi
have gdown || python3 -m pip install -U gdown >/dev/null 2>&1 \
  || echo "Note: could not install gdown; will use curl to download from Drive."

mkdir -p "$WORK_DIR"

say "2/5 Getting $FILE_NAME from Google Drive"
reuse=0
if [ -s "$DOWNLOADED" ]; then
  ls -lh "$DOWNLOADED"
  read -r -p "Use this already-downloaded copy? [Y/n] " ans
  case "${ans:-Y}" in
    [Yy]*) reuse=1 ;;
  esac
fi

if [ "$reuse" -eq 0 ]; then
  echo ""
  echo "Choose how to get the file:"
  echo "  1) Google Drive link  (easiest: in Drive tap Share > 'Anyone with the link' > Copy link)"
  echo "  2) File already on this phone (Downloads folder)"
  echo "  3) rclone, if you already connected Drive as remote 'gdrive:'"
  read -r -p "Enter 1, 2 or 3 [1]: " choice
  choice="${choice:-1}"

  rm -f "$DOWNLOADED.tmp"
  case "$choice" in
    1)
      read -r -p "Paste the Google Drive link (or file ID): " link
      [ -n "$link" ] || die "No link entered."
      file_id="$(drive_id_from "$link")"
      [ -n "$file_id" ] || die "Could not find a file ID in that. Copy the link for the file itself (not a folder): in Drive, Share > 'Anyone with the link' > Copy link."
      echo "File ID: $file_id"
      ok=0
      if have gdown; then
        echo "Downloading with gdown..."
        if gdown "$file_id" -O "$DOWNLOADED.tmp"; then ok=1; fi
      fi
      if [ "$ok" -eq 0 ]; then
        echo "Downloading with curl..."
        curl -L --fail --retry 3 -o "$DOWNLOADED.tmp" \
          "https://drive.usercontent.google.com/download?id=$file_id&export=download&confirm=t&authuser=0" \
          || die "Download failed. Is sharing set to 'Anyone with the link'?"
      fi
      # A failed Drive download is usually a small HTML page, not the bundle.
      first="$(head -c 200 "$DOWNLOADED.tmp" 2>/dev/null || true)"
      case "$first" in
        *'<html'*|*'<HTML'*|*'<!DOCTYPE'*|*'<!doctype'*)
          die "Downloaded a web page instead of the file. In Drive set sharing to 'Anyone with the link', copy the link again, and re-run." ;;
      esac
      mv "$DOWNLOADED.tmp" "$DOWNLOADED"
      ;;
    2)
      termux-setup-storage >/dev/null 2>&1 || true
      found=""
      for cand in "$HOME/storage/downloads/$FILE_NAME" \
                  "$HOME/storage/shared/Download/$FILE_NAME" \
                  "$HOME/storage/shared/Downloads/$FILE_NAME" \
                  "/sdcard/Download/$FILE_NAME" \
                  "/sdcard/$FILE_NAME"; do
        if [ -f "$cand" ]; then found="$cand"; break; fi
      done
      if [ -z "$found" ]; then
        read -r -p "Type full path to the file (e.g. /sdcard/Download/$FILE_NAME): " found
      fi
      [ -f "$found" ] || die "File not found: $found"
      cp -f "$found" "$DOWNLOADED"
      ;;
    3)
      have rclone || pkg install -y rclone
      rclone listremotes 2>/dev/null | grep -qx 'gdrive:' \
        || die "No rclone remote named 'gdrive:'. Run: rclone config  (name it gdrive, type Google Drive, follow the browser login), then re-run this script."
      echo "Searching your Drive for $FILE_NAME ..."
      rclone copy "gdrive:" "$WORK_DIR" --include "$FILE_NAME" --drive-shared-with-me || true
      found="$(find "$WORK_DIR" -name "$FILE_NAME" ! -path "$DOWNLOADED" 2>/dev/null | head -n 1 || true)"
      [ -n "$found" ] || die "rclone did not find $FILE_NAME in Drive."
      if [ "$found" != "$DOWNLOADED" ]; then mv -f "$found" "$DOWNLOADED"; fi
      ;;
    *)
      die "Please enter 1, 2 or 3."
      ;;
  esac
fi

[ -s "$DOWNLOADED" ] || die "Download failed: $DOWNLOADED is missing or empty."
hdr="$(head -n 1 "$DOWNLOADED" | tr -d '\r')"
case "$hdr" in
  "# v2 git bundle"*|"# v3 git bundle"*)
    echo "Looks like a real git bundle. Good." ;;
  *)
    echo "WARNING: file does not start with a git-bundle header (got: $hdr). Continuing anyway." ;;
esac
bytes="$(file_size "$DOWNLOADED")"
echo "Size: $(du -h "$DOWNLOADED" | cut -f1)  ($bytes bytes)"
echo "SHA256: $(sha256sum "$DOWNLOADED" | cut -d' ' -f1)"

say "3/5 Signing in to GitHub"
if ! gh auth status >/dev/null 2>&1; then
  echo "Not signed in yet. A browser login will open - approve GitHub, then come back here."
  gh auth login --hostname github.com --git-protocol https --web \
    || gh auth login --hostname github.com --git-protocol https \
    || die "GitHub login failed. Alternative: create a token at https://github.com/settings/tokens (tick 'repo'), then run: echo YOUR_TOKEN | gh auth login --with-token"
fi
gh auth setup-git >/dev/null 2>&1 || true
export GIT_TERMINAL_PROMPT=0

if [ -z "$(git config --global user.name 2>/dev/null || true)" ]; then
  gh_login="$(gh api user -q .login 2>/dev/null || true)"
  git config --global user.name "${gh_login:-ianwest09}"
fi
if [ -z "$(git config --global user.email 2>/dev/null || true)" ]; then
  read -r -p "Git email for the commit (Enter = use your GitHub noreply address): " email
  if [ -z "$email" ]; then
    gh_login="$(gh api user -q .login 2>/dev/null || echo ianwest09)"
    email="${gh_login}@users.noreply.github.com"
  fi
  git config --global user.email "$email"
fi

say "4/5 Copying the file into a local clone of $REPO"
if [ -d "$CLONE_DIR/.git" ]; then
  cd "$CLONE_DIR"
  origin_url="$(git remote get-url origin 2>/dev/null || true)"
  case "$origin_url" in
    *"$REPO"*) ;;
    *) die "$CLONE_DIR already exists but is not $REPO. Move it aside (mv $CLONE_DIR $CLONE_DIR.bak) and re-run." ;;
  esac
  git checkout main
  git pull --ff-only origin main
else
  gh repo clone "$REPO" "$CLONE_DIR"
  cd "$CLONE_DIR"
fi
cp -f "$DOWNLOADED" "./$FILE_NAME"

use_lfs=0
if [ "$bytes" -gt $((95 * 1024 * 1024)) ]; then
  if [ "$bytes" -gt $((2 * 1024 * 1024 * 1024)) ]; then
    die "This file is over 2 GB - too big for a repo commit. Upload it as a Release instead: gh release create backup-2026-11-17 \"$DOWNLOADED\" --repo $REPO --title 'Full-history backup 2026-11-17'"
  fi
  echo "WARNING: file is over GitHub's 100 MB per-file limit, so it will be stored with Git LFS (free allowance: 1 GB)."
  have git-lfs || pkg install -y git-lfs
  git lfs install --local >/dev/null
  if [ ! -f .gitattributes ]; then
    printf '*.bundle filter=lfs diff=lfs merge=lfs -text\n' > .gitattributes
  elif ! grep -q '\*\.bundle' .gitattributes; then
    printf '*.bundle filter=lfs diff=lfs merge=lfs -text\n' >> .gitattributes
  fi
  use_lfs=1
fi

say "5/5 Committing and pushing to GitHub (can take a while on a big file - keep Termux open)"
git add -f -- "$FILE_NAME"
if [ "$use_lfs" -eq 1 ]; then git add -- .gitattributes; fi
if git diff --cached --quiet; then
  echo "Nothing new to commit - this exact file is already on GitHub."
else
  git commit -m "Add $FILE_NAME backup"
  git push origin main
fi

say "Done"
git log --oneline -1
ls -lh "./$FILE_NAME"
echo ""
echo "Uploaded to: https://github.com/$REPO/blob/main/$FILE_NAME"
gh api "repos/$REPO/contents/$FILE_NAME" -q '"GitHub size: " + (.size|tostring) + " bytes"' 2>/dev/null || true
echo "Keep $DOWNLOADED on your phone as a spare copy."
