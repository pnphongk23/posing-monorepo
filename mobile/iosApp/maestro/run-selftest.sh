#!/usr/bin/env bash
# Dry-runs run.sh with stub `maestro`/`xcrun` (no simulator) to prove the manual-ax gate reads the size each flow needs
# and that the XCTest attachment purge touches only the selected simulator's Attachments (fake HOME).
# Not called from check-traceability.sh: run.sh calls that script, so the two would recurse.
set -uo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
printf '#!/bin/sh\necho "MAESTRO-RAN $*"\n' > "$work/bin/maestro"
cat > "$work/bin/xcrun" <<'S'
#!/bin/sh
[ "$1 $2" = "simctl ui" ] || exit 0
case "$4" in appearance) echo "${STUB_APPEARANCE:-light}" ;; content_size) echo "${STUB_SIZE:-large}" ;; esac
S
chmod +x "$work/bin/"*
printf 'REVENUECAT_PUBLIC_SDK_KEY = stub-not-a-key\n' > "$work/secrets.xcconfig"
fails=0
# case <name> <expected rc> <expect maestro ran: yes|no> <appearance> <size> <flow...>
case_() {
  local name=$1 rc_want=$2 ran_want=$3 app=$4 size=$5; shift 5
  local out rc ran=no
  out=$(PATH="$work/bin:$PATH" RUN_MIN_FREE_GB=0 SECRETS_FILE="$work/secrets.xcconfig" RUN_MANUAL_AX=1 STUB_APPEARANCE=$app STUB_SIZE=$size \
        ./run.sh STUB-UDID "$@" 2>&1); rc=$?
  case "$out" in *MAESTRO-RAN*) ran=yes ;; esac
  if [ "$rc" = "$rc_want" ] && [ "$ran" = "$ran_want" ]; then echo "ok    $name"; else echo "WRONG $name: rc=$rc (want $rc_want), maestro ran=$ran (want $ran_want)"; fails=$((fails + 1)); fi
}
ax5=accessibility-extra-extra-extra-large; ax3=accessibility-extra-large; ax1=accessibility-medium
pay=flows/TC-PAY-017-ax3-dark.yaml; sav=flows/TC-SAV-013-ax3-dark.yaml
case_ "PAY-017 at AX5"                     0 yes dark  $ax5  $pay
case_ "PAY-017 at AX1 is refused"          5 no  dark  $ax1  $pay
case_ "PAY-017 at AX3 is refused"          5 no  dark  $ax3  $pay
case_ "PAY-017 at AX5 but light is refused" 5 no light $ax5  $pay
case_ "SAV-013 at AX3"                     0 yes dark  $ax3  $sav
case_ "SAV-013 at AX5 is refused"          5 no  dark  $ax5  $sav
case_ "PAY-017 + SAV-013 together need two sizes" 6 no dark $ax5 $pay $sav
case_ "whole folder needs two sizes"       6 no  dark  $ax5
# --- XCTest attachment purge: only <udid>'s Attachments, only files older than 10 minutes, before and after a run ---
fake_home="$work/home"; devices="$fake_home/Library/Developer/CoreSimulator/Devices"
sim=7CC9393C-0000-0000-0000-000000000001; other=AAAAAAAA-0000-0000-0000-000000000002
att="$devices/$sim/data/Containers/Data/InternalDaemon/XYZ/Attachments"
media="$devices/$sim/data/Media/DCIM/100APPLE"; appdata="$devices/$sim/data/Containers/Data/Application/APP/Documents"
other_att="$devices/$other/data/Containers/Data/InternalDaemon/XYZ/Attachments"
mkdir -p "$att/nested" "$media" "$appdata" "$other_att"
old=202001010000
mk() { : > "$1"; [ "${2:-}" = old ] && touch -t $old "$1"; return 0; }
mk "$att/old.png" old; mk "$att/nested/old2.png" old; mk "$att/new.png"
mk "$media/old.jpg" old; mk "$appdata/old.db" old; mk "$other_att/old.png" old
# the stub maestro drops one more old attachment while the "run" is in progress, which only the post-run purge can remove
cat > "$work/bin/maestro" <<S
#!/bin/sh
echo "MAESTRO-RAN \$*"
: > "$att/during-run.png"; touch -t $old "$att/during-run.png"
S
HOME="$fake_home" PATH="$work/bin:$PATH" RUN_MIN_FREE_GB=0 SECRETS_FILE="$work/secrets.xcconfig" ./run.sh "$sim" flows/TC-CAM-016-zoom-pills.yaml >/dev/null 2>&1
chk() { # <name> <path> <exists: yes|no>
  local have=no; [ -e "$2" ] && have=yes
  if [ "$have" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: exists=$have (want $3)"; fails=$((fails + 1)); fi
}
chk "attachment older than 10 min is purged before the run" "$att/old.png" no
chk "nested old attachment is purged"                       "$att/nested/old2.png" no
chk "attachment written during the run is purged after it"  "$att/during-run.png" no
chk "recent attachment is kept"                             "$att/new.png" yes
chk "Media is never touched"                                "$media/old.jpg" yes
chk "app data is never touched"                             "$appdata/old.db" yes
chk "another simulator's attachments are never touched"     "$other_att/old.png" yes
chk "the Attachments directory itself stays"                "$att" yes
[ $fails -eq 0 ] && echo "run.sh selftest OK" || { echo "$fails case(s) wrong"; exit 1; }
