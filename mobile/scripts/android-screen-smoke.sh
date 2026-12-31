#!/usr/bin/env bash
set -euo pipefail
APK="${1:?APK required}"
OUT="${2:?Output directory required}"
mkdir -p "$OUT"
adb install -r "$APK"
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
# Use a clean guest session, without signing in or accessing church member data.
adb shell pm clear ng.com.oowbc.myoasis >/dev/null
for spec in 'compact:640x1136:320:1.15' 'standard:1080x2400:440:1.0' 'tablet:1600x2400:280:1.0'; do
  IFS=: read -r label size density font <<<"$spec"
  adb shell am force-stop ng.com.oowbc.myoasis
  adb shell wm size "$size"
  adb shell wm density "$density"
  adb shell settings put system font_scale "$font"
  adb logcat -c
  adb shell am start -W -n ng.com.oowbc.myoasis/.MainActivity
  sleep 10
  adb shell pidof ng.com.oowbc.myoasis >/dev/null
  adb exec-out screencap -p > "$OUT/$label-welcome.png"
  # Locate the welcome action from Android's accessibility tree. If the short
  # viewport requires scrolling, swipe upward and retry.
  found=0
  for attempt in 1 2 3; do
    if timeout 12 adb shell uiautomator dump /sdcard/oasis-smoke.xml >/dev/null 2>&1; then
      adb pull /sdcard/oasis-smoke.xml "$OUT/$label-welcome.xml" >/dev/null
      coords="$(python3 - "$OUT/$label-welcome.xml" <<'PY'
import sys,re,xml.etree.ElementTree as E
for node in E.parse(sys.argv[1]).iter('node'):
  if 'Continue without signing in' in (node.get('text','')+' '+node.get('content-desc','')):
    bounds=list(map(int,re.findall(r'\d+',node.get('bounds',''))))
    if len(bounds)==4 and bounds[2]>bounds[0] and bounds[3]>bounds[1]:
      print((bounds[0]+bounds[2])//2,(bounds[1]+bounds[3])//2); break
PY
)"
      if [ -n "$coords" ]; then
        adb shell input tap $coords
        found=1
        break
      fi
    fi
    w="${size%x*}"; h="${size#*x}"
    adb shell input swipe "$((w/2))" "$((h*4/5))" "$((w/2))" "$((h/3))" 400
    sleep 1
  done
  if [ "$found" -ne 1 ]; then echo "::error::Guest entrance not reachable on $label layout"; exit 1; fi
  sleep 8
  adb shell pidof ng.com.oowbc.myoasis >/dev/null
  adb exec-out screencap -p > "$OUT/$label-home.png"
  timeout 15 adb shell uiautomator dump /sdcard/oasis-smoke.xml >/dev/null
  adb pull /sdcard/oasis-smoke.xml "$OUT/$label-home.xml" >/dev/null
  if ! grep -Eq 'Discover|Good morning|Good afternoon|Good evening' "$OUT/$label-home.xml"; then
     echo "::error::Home not reached on $label layout"; exit 1
  fi
  adb logcat -d -b crash > "$OUT/$label-crash.log"
  if grep -q 'ng.com.oowbc.myoasis' "$OUT/$label-crash.log"; then echo "::error::App crashed on $label layout"; exit 1; fi
  echo "PASS: $label $size density=$density font=$font"
done
adb shell wm size reset
adb shell wm density reset
adb shell settings put system font_scale 1.0
