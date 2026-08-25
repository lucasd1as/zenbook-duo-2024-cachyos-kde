#!/usr/bin/env bash
# Feature verification for duo (KDE port) against mocked KDE/sysfs environment
TESTDIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
export PATH="$TESTDIR/mocks:$PATH"
export DUO_BACKLIGHT_DIR=$TESTDIR/sys/class/backlight
export DUO_BAT_THRESHOLD=$TESTDIR/sys/class/power_supply/BAT0/charge_control_end_threshold
export DUO_INPUT_DEVICES=$TESTDIR/input-devices
export DUO_USB_WATCH=$TESTDIR/sys
export DUO_TEST_LOG=/tmp/duo-test.log
export DUO_TEST_KSCREEN=$TESTDIR/kscreen-both.json
DUO="$TESTDIR/../duo"
PASS=0; FAIL=0
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
clearlog() { : > "$DUO_TEST_LOG"; }

echo "================ 1. BRIGHTNESS SYNC ================"
clearlog
echo 240 > "$DUO_BACKLIGHT_DIR/intel_backlight/brightness"
echo 0   > "$DUO_BACKLIGHT_DIR/card1-eDP-2-backlight/brightness"
"$DUO" sync-backlight
v=$(cat "$DUO_BACKLIGHT_DIR/card1-eDP-2-backlight/brightness")
[ "$v" = "240" ] && ok "equal-range copy: bottom=240" || bad "expected 240 got $v"

# differing max ranges -> scaled
echo 800 > "$DUO_BACKLIGHT_DIR/card1-eDP-2-backlight/max_brightness"
"$DUO" sync-backlight
v=$(cat "$DUO_BACKLIGHT_DIR/card1-eDP-2-backlight/brightness")
[ "$v" = "480" ] && ok "scaled copy 240*(800/400)=480" || bad "expected 480 got $v"
echo 400 > "$DUO_BACKLIGHT_DIR/card1-eDP-2-backlight/max_brightness"

# watch loop: 2 inotify events then stop; change source between events is moot
# (mock fires immediately) - just verify it syncs on start and loops without error
echo 2 > /tmp/duo-inotify-count
export DUO_TEST_INOTIFY_COUNT=/tmp/duo-inotify-count
echo 111 > "$DUO_BACKLIGHT_DIR/intel_backlight/brightness"
"$DUO" watch-backlight
v=$(cat "$DUO_BACKLIGHT_DIR/card1-eDP-2-backlight/brightness")
[ "$v" = "111" ] && ok "watch-backlight loop syncs (final=111)" || bad "watch loop, got $v"

echo "================ 2. BATTERY LIMITER ================"
"$DUO" bat-limit
[ "$(cat $DUO_BAT_THRESHOLD)" = "80" ] && ok "default 80" || bad "default"
"$DUO" bat-limit 75
[ "$(cat $DUO_BAT_THRESHOLD)" = "75" ] && ok "custom 75" || bad "custom"

echo "================ 3. TOUCH/PEN PANEL MAPPING ================"
clearlog
out=$("$DUO" set-tablet-mapping)
echo "$out" | sed 's/^/    /'
grep -q -- '--group 1267 --group 16987 --group ELAN9008:00 04F3:425B --key OutputName eDP-1' "$DUO_TEST_LOG" \
  && ok "top touchscreen 04f3:425b -> eDP-1" || bad "top touchscreen mapping"
grep -q -- '--group 1267 --group 16987 --group ELAN9008:00 04F3:425B Stylus --key OutputName eDP-1' "$DUO_TEST_LOG" \
  && ok "top stylus -> eDP-1" || bad "top stylus mapping"
grep -q -- '--group 1267 --group 16986 --group ELAN9009:00 04F3:425A --key OutputName eDP-2' "$DUO_TEST_LOG" \
  && ok "bottom touchscreen 04f3:425a -> eDP-2" || bad "bottom touchscreen mapping"
grep -q -- '--group 1267 --group 16986 --group ELAN9009:00 04F3:425A Stylus --key OutputName eDP-2' "$DUO_TEST_LOG" \
  && ok "bottom stylus -> eDP-2" || bad "bottom stylus mapping"
grep -q 'qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure' "$DUO_TEST_LOG" \
  && ok "KWin live reconfigure called" || bad "kwin reconfigure"
# keyboard (0b05:1b2c) must NOT be touch-mapped
grep -q 'Zenbook Duo Keyboard' "$DUO_TEST_LOG" && bad "keyboard wrongly mapped" || ok "keyboard not touch-mapped"

echo "================ 4. AUTO BOTTOM SCREEN ON/OFF ================"
# keyboard attached -> top only
clearlog; export DUO_TEST_KB=1 DUO_TEST_ORIENTATION=normal
"$DUO" apply-orientation
grep -q 'output.eDP-2.disable' "$DUO_TEST_LOG" && grep -q 'output.eDP-1.enable' "$DUO_TEST_LOG" \
  && ok "keyboard docked -> eDP-2 off, eDP-1 on" || { bad "docked case"; cat "$DUO_TEST_LOG"; }

# keyboard detached -> both, correct y offset from KScreen logical size (1029)
clearlog; export DUO_TEST_KB=0
"$DUO" apply-orientation
grep -q 'output.eDP-2.enable' "$DUO_TEST_LOG" && grep -q 'output.eDP-2.position.0,1029' "$DUO_TEST_LOG" \
  && ok "keyboard removed -> both on, eDP-2 at y=1029 (computed from mode/scale)" || { bad "detached case"; cat "$DUO_TEST_LOG"; }

# y-offset fallback path: kscreen JSON without logical .size -> compute round(1800/1.75)=1029
clearlog; export DUO_TEST_KSCREEN=$TESTDIR/kscreen-nosize.json
"$DUO" both
grep -q 'output.eDP-2.position.0,1029' "$DUO_TEST_LOG" \
  && ok "computed y = round(1800/1.75) = 1029 (kscreen without .size field)" || { bad "fallback y"; grep position "$DUO_TEST_LOG"; }

# last-resort fallback: kscreen query fails entirely -> y derived from configured
# mode/scale (non-OLED defaults: 1200/1 = 1200)
clearlog; export DUO_TEST_KSCREEN=$TESTDIR/does-not-exist.json
"$DUO" both
grep -q 'output.eDP-2.position.0,1200' "$DUO_TEST_LOG" \
  && ok "fallback y from config defaults (1920x1200 @ scale 1 -> 1200)" || { bad "config fallback y"; grep position "$DUO_TEST_LOG"; }
export DUO_TEST_KSCREEN=$TESTDIR/kscreen-both.json

# external display connected -> auto management must NOT touch layout
clearlog; export DUO_TEST_KSCREEN=$TESTDIR/kscreen-ext.json
"$DUO" set-displays
[ ! -s "$DUO_TEST_LOG" ] && ok "external monitor present -> no auto reconfigure" || { bad "external monitor case"; cat "$DUO_TEST_LOG"; }
export DUO_TEST_KSCREEN=$TESTDIR/kscreen-both.json

# watch-displays: initial apply + 1 usb event -> reapplies
clearlog; echo 1 > /tmp/duo-inotify-count; export DUO_TEST_KB=1
"$DUO" watch-displays
c=$(grep -c 'output.eDP-2.disable' "$DUO_TEST_LOG")
[ "$c" -ge 2 ] && ok "watch-displays: applied on start + on USB event ($c times)" || { bad "watch-displays"; cat "$DUO_TEST_LOG"; }

# toggle: eDP-2 currently on -> go top; eDP-2 off -> go both
clearlog
"$DUO" toggle
grep -q 'output.eDP-2.disable' "$DUO_TEST_LOG" && ok "toggle from both -> top" || bad "toggle both->top"
clearlog; export DUO_TEST_KSCREEN=$TESTDIR/kscreen-top.json
"$DUO" toggle
grep -q 'output.eDP-2.enable' "$DUO_TEST_LOG" && ok "toggle from top -> both" || bad "toggle top->both"
export DUO_TEST_KSCREEN=$TESTDIR/kscreen-both.json

echo "================ 5. AUTOMATIC ROTATION ================"
# orientation left-up with keyboard removed -> portrait side-by-side, eDP-2 first, rotation left, eDP-1 at x=1029
clearlog; export DUO_TEST_KB=0 DUO_TEST_ORIENTATION=left-up
"$DUO" apply-orientation
grep -q 'output.eDP-2.rotation.left' "$DUO_TEST_LOG" && grep -q 'output.eDP-1.position.1029,0' "$DUO_TEST_LOG" \
  && ok "left-up: both rotated left, eDP-1 at x=1029" || { bad "left-up"; cat "$DUO_TEST_LOG"; }

clearlog; export DUO_TEST_ORIENTATION=right-up
"$DUO" apply-orientation
grep -q 'output.eDP-1.rotation.right' "$DUO_TEST_LOG" && grep -q 'output.eDP-2.position.1029,0' "$DUO_TEST_LOG" \
  && ok "right-up: both rotated right, eDP-2 at x=1029" || { bad "right-up"; cat "$DUO_TEST_LOG"; }

# undefined orientation -> falls back to set-displays (no crash, sane layout)
clearlog; export DUO_TEST_ORIENTATION=undefined DUO_TEST_KB=1
"$DUO" apply-orientation
grep -q 'output.eDP-1.enable' "$DUO_TEST_LOG" && ok "undefined orientation -> safe fallback layout" || bad "undefined orientation"

# watch-rotation: stream from monitor-sensor mock (left-up then normal) drives layouts
clearlog; export DUO_TEST_KB=1
"$DUO" watch-rotation
grep -q 'output.eDP-2.rotation.left' "$DUO_TEST_LOG" && grep -q 'output.eDP-2.disable' "$DUO_TEST_LOG" \
  && ok "watch-rotation pipeline: left-up then normal both applied" || { bad "watch-rotation"; cat "$DUO_TEST_LOG"; }
# the noise line '=== Has accelerometer (orientation: normal)' must not double-fire beyond parse
grep -q 'Hasaccelerometer' "$DUO_TEST_LOG" && bad "garbage orientation leaked" || ok "sensor noise lines filtered"

echo
echo "======================================================"
echo "RESULTS: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
