#!/usr/bin/env bash
# Collect all Indie Atelier macOS app logs, crash reports (.ips), Gatekeeper status,
# and Unified Log entries, then copy them to a USB drive (or Desktop).
# Usage:
#   bash collect_mac_logs.sh                 # auto-detects first external USB in /Volumes, or uses ~/Desktop
#   bash collect_mac_logs.sh /Volumes/MYUSB  # writes directly to the specified folder
set -u

TS="$(date +%Y%m%d_%H%M%S)"
DEST_BASE="${1:-}"

if [ -z "$DEST_BASE" ]; then
  # Pick the first mounted volume in /Volumes that is not the boot volume ("Macintosh HD" / symlink to /)
  for v in /Volumes/*; do
    [ -d "$v" ] || continue
    [ -L "$v" ] && continue
    [ "$(basename "$v")" = "Macintosh HD" ] && continue
    if [ -w "$v" ]; then
      DEST_BASE="$v"
      break
    fi
  done
fi
[ -z "$DEST_BASE" ] && DEST_BASE="$HOME/Desktop"

OUT="$DEST_BASE/indieatelier_mac_logs_$TS"
mkdir -p "$OUT"
echo "Collecting macOS diagnostics into: $OUT"

# 1. System & Hardware info
{
  echo "=== TIMESTAMP ==="
  date
  echo "=== sw_vers ==="
  sw_vers
  echo "=== uname ==="
  uname -a
  echo "=== hw.model / cpu ==="
  sysctl -n hw.model 2>/dev/null || true
  sysctl -n machdep.cpu.brand_string 2>/dev/null || true
  echo "=== Rosetta ==="
  sysctl -n sysctl.proc_translated 2>/dev/null || echo "0"
  echo "=== /Applications IndieAtelier apps ==="
  ls -la /Applications | grep -iE "Aji|EasyStrings|Linguae|SingNote|Tiradia" || true
} > "$OUT/system_info.txt" 2>&1

# 2. App logs (~/Library/Logs/IndieAtelier)
if [ -d "$HOME/Library/Logs/IndieAtelier" ]; then
  mkdir -p "$OUT/app_logs"
  cp -R "$HOME/Library/Logs/IndieAtelier/"* "$OUT/app_logs/" 2>/dev/null || true
fi

# Legacy / fallback app support log dirs
for d in "$HOME/Library/Application Support/Aji" \
         "$HOME/Library/Application Support/EasyStrings/logs" \
         "$HOME/Library/Application Support/SingNote/logs" \
         "$HOME/Library/Application Support/Tiradia/logs" \
         "$HOME/.linguae/logs"; do
  if [ -d "$d" ]; then
    sub="$OUT/legacy_logs/$(basename "$(dirname "$d")")_$(basename "$d")"
    mkdir -p "$sub"
    cp -R "$d/"*.log "$d/"*.txt "$sub/" 2>/dev/null || true
  fi
done

# 3. macOS DiagnosticReports (.ips / .crash) for our 5 apps
mkdir -p "$OUT/DiagnosticReports"
for dir in "$HOME/Library/Logs/DiagnosticReports" "/Library/Logs/DiagnosticReports"; do
  [ -d "$dir" ] || continue
  find "$dir" -maxdepth 2 -type f \( -iname "*Aji*" -o -iname "*EasyStrings*" -o -iname "*Linguae*" -o -iname "*SingNote*" -o -iname "*Tiradia*" -o -iname "*katago*" \) \
    -exec cp {} "$OUT/DiagnosticReports/" \; 2>/dev/null || true
done

# 4. Gatekeeper / codesign / quarantine status on /Applications/*.app
{
  for app in Aji EasyStrings Linguae SingNote Tiradia; do
    p="/Applications/$app.app"
    echo "=== $p ==="
    if [ -d "$p" ]; then
      xattr -l "$p" 2>&1 || true
      codesign -dvv "$p" 2>&1 | head -n 20 || true
      spctl -a -vv "$p" 2>&1 || true
    else
      echo "Not installed in /Applications"
    fi
    echo ""
  done
} > "$OUT/gatekeeper_codesign.txt" 2>&1

# 5. macOS Unified Log (last 30 minutes) for app launches, dyld, and Gatekeeper
{
  echo "=== Unified Log (last 30m) ==="
  /usr/bin/log show --last 30m --style compact \
    --predicate 'process CONTAINS[c] "Aji" OR process CONTAINS[c] "EasyStrings" OR process CONTAINS[c] "Linguae" OR process CONTAINS[c] "SingNote" OR process CONTAINS[c] "Tiradia" OR process == "syspolicyd" OR eventMessage CONTAINS[c] "dyld"' \
    2>&1 | tail -n 500 || true
} > "$OUT/macos_unified_log.txt" 2>&1

echo ""
echo "DONE! Logs saved to:"
echo "  $OUT"
ls -lh "$OUT"
