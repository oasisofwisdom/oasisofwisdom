#!/usr/bin/env bash
set -euo pipefail
APK="${1:?APK required}"
OUT="${2:?Output directory required}"
PACKAGE=ng.com.oowbc.myoasis
mkdir -p "$OUT"
label=setup

# Capture the app state on failure, without exposing any member data: every
# layout is launched from a cleared, unsigned guest session.
cleanup() {
  local result=$?
  if (( result != 0 )); then
    adb exec-out screencap -p > "$OUT/$label-failure.png" || true
    adb logcat -d -b crash > "$OUT/$label-crash.log" || true
    adb shell dumpsys activity activities > "$OUT/$label-activities.txt" || true
  fi
  adb shell wm size reset >/dev/null 2>&1 || true
  adb shell wm density reset >/dev/null 2>&1 || true
  adb shell settings put system font_scale 1.0 >/dev/null 2>&1 || true
}
trap cleanup EXIT

dump_layout() {
  local dest="$1"
  timeout 15 adb shell uiautomator dump /sdcard/oasis-smoke.xml >/dev/null 2>&1 &&
    adb pull /sdcard/oasis-smoke.xml "$dest" >/dev/null 2>&1
}

# Match actual app accessibility nodes rather than generic text from another
# app or system dialog. Only dismiss the exact known non-mandatory OTA prompt.
inspect_layout() {
  python3 - "$1" "$2" "$PACKAGE" <<'PY'
import sys,re,xml.etree.ElementTree as E
p,mode,package=sys.argv[1:]
nodes=[n for n in E.parse(p).iter('node') if n.get('package')==package]
def names(n):
    return (n.get('text','').strip(),n.get('content-desc','').strip())
def has(text):
    return any(text in names(n) for n in nodes)
def coords(text):
    candidates=[]
    for n in nodes:
        if text not in names(n): continue
        b=list(map(int,re.findall(r'\d+',n.get('bounds',''))))
        if len(b)==4 and b[2]>b[0] and b[3]>b[1]:
            candidates.append((n.get('clickable')=='true',(b[2]-b[0])*(b[3]-b[1]),b))
    if candidates:
        b=max(candidates,key=lambda c:c[:2])[2]
        print((b[0]+b[2])//2,(b[1]+b[3])//2)
if mode=='dismiss':
    if has('My Oasis update ready'):
        coords('Later')
    elif has('My Oasis update available'):
        coords('Remind me later')
elif mode=='welcome':
    coords('Continue without signing in')
elif mode=='home':
    # Require the actual navigation tabs, not just a greeting or a modal.
    if has('Discover') and (has('Media') or has('Watch & Listen')) and has('Grow') and has('Church'):
        print('home')
PY
}

dismiss_update() {
  local file="$1" tap
  tap="$(inspect_layout "$file" dismiss)"
  if [[ -n "$tap" ]]; then
    echo "Dismissed optional update prompt on $label (testing embedded APK, not restarting into another bundle)"
    adb shell input tap $tap
    sleep 2
    return 0
  fi
  return 1
}

adb install -r "$APK"
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
for spec in 'compact:640x1136:320:1.15' 'standard:1080x2400:440:1.0' 'tablet:1600x2400:280:1.0'; do
  IFS=: read -r label size density font <<<"$spec"
  adb shell am force-stop "$PACKAGE"
  adb shell wm size "$size"
  adb shell wm density "$density"
  adb shell settings put system font_scale "$font"
  adb shell pm clear "$PACKAGE" >/dev/null
  adb logcat -c
  adb shell am start -W -n "$PACKAGE/.MainActivity"
  sleep 5
  adb shell pidof "$PACKAGE" >/dev/null
  adb exec-out screencap -p > "$OUT/$label-welcome.png"
  found=0
  for attempt in $(seq 1 10); do
    if dump_layout "$OUT/$label-welcome.xml"; then
      if dismiss_update "$OUT/$label-welcome.xml"; then continue; fi
      coords="$(inspect_layout "$OUT/$label-welcome.xml" welcome)"
      if [[ -n "$coords" ]]; then
        adb shell input tap $coords
        found=1
        break
      fi
      w="${size%x*}"; h="${size#*x}"
      adb shell input swipe "$((w/2))" "$((h*4/5))" "$((w/2))" "$((h/3))" 400
    fi
    sleep 2
  done
  if [[ "$found" != 1 ]]; then echo "::error::Guest entrance not reachable on $label layout"; exit 1; fi

  # The asynchronous OTA check can display a modal just after guest entry.
  # Wait for actual tabs and dismiss only the explicitly optional update.
  reached=0
  for attempt in $(seq 1 12); do
    adb shell pidof "$PACKAGE" >/dev/null
    if dump_layout "$OUT/$label-home.xml"; then
      if dismiss_update "$OUT/$label-home.xml"; then continue; fi
      if [[ "$(inspect_layout "$OUT/$label-home.xml" home)" == home ]]; then
        reached=1
        break
      fi
    fi
    sleep 2
  done
  adb exec-out screencap -p > "$OUT/$label-home.png"
  if [[ "$reached" != 1 ]]; then
    echo "::error::Home navigation not reached on $label layout"
    exit 1
  fi
  adb logcat -d -b crash > "$OUT/$label-crash.log"
  if grep -q "$PACKAGE" "$OUT/$label-crash.log"; then echo "::error::App crashed on $label layout"; exit 1; fi
  echo "PASS: $label $size density=$density font=$font"
done
