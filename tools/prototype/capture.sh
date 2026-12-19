#!/usr/bin/env bash
# Review-03 evidence: per-role EN/AM screenshots of the BULA-103 prototype
# on an Android emulator. Demo build only (uses `as=<staff id>` deep links).
# Usage: SERIAL=emulator-5554 OUT=docs/qa/review03_screens bash tools/prototype/capture.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1
S=${SERIAL:-emulator-5554}
OUT=${OUT:-docs/qa/review03_screens}
PKG=et.bula.bula_prototype
mkdir -p "$OUT"

shot() { # name route [wait]
  adb -s "$S" shell am force-stop $PKG
  adb -s "$S" shell am start -n $PKG/.MainActivity --es route "$2" >/dev/null
  sleep "${3:-5}"
  adb -s "$S" exec-out screencap -p > "$OUT/$1.png"
  echo "$1 <- $2"
}

form() { # phone | tablet
  if [ "$1" = tablet ]; then
    adb -s "$S" shell wm size 2560x1600; adb -s "$S" shell wm density 320
  else
    adb -s "$S" shell wm size reset; adb -s "$S" shell wm density reset
  fi
  sleep 2
}

form phone
shot phone_en_00_coldstart_splash "/login" 0.4
for L in en am; do
  shot phone_${L}_02_login            "/login?lang=$L"
  shot phone_${L}_03_waiter_abebe     "/waiter?lang=$L&as=s-abebe"
  shot phone_${L}_05_kitchen_tigist   "/kitchen?lang=$L&as=s-tigist"
  shot phone_${L}_06_cashier_meron    "/cashier?lang=$L&as=s-meron"
  shot phone_${L}_09_owner_selam      "/owner?lang=$L&as=s-selam"
  shot phone_${L}_D1_waiter_to_cashier_denied "/cashier?lang=$L&as=s-abebe"
  shot phone_${L}_D2_kitchen_to_owner_denied  "/owner?lang=$L&as=s-tigist"
  shot phone_${L}_D3_signed_out_admin "/admin?lang=$L"
done
shot phone_en_07_tips_abebe "/tips?as=s-abebe"
shot phone_en_01_onboarding "/onboarding"

form tablet
for L in en am; do
  shot tablet_${L}_05_kitchen_tigist "/kitchen?lang=$L&as=s-tigist"
  for sec in rolesNav devicesNav backupNav settings; do
    shot tablet_${L}_11_admin_$sec "/admin?lang=$L&as=s-selam&section=$sec"
  done
  shot tablet_${L}_09_owner_selam "/owner?lang=$L&as=s-selam"
done
form phone
