#!/bin/zsh
# 아이폰 6.9" 원본 캡처 — 1320×2868 을 docs/screenshots/raw/<앱 언어>/0N-….png 에 둔다(올라가지 않는다).
# 대시보드 · 아이 통장 두 장은 헤더 · 검색 결과 그림도 쓰므로 docs/screenshots/raw/creative/<앱 언어>/ 에도 같이 둔다.
# 찍은 뒤: python3 scripts/make_marketing_screenshots.py && python3 scripts/make_creative_assets.py
#
# 사용법: zsh scripts/capture_iphone.sh <iPhone 6.9" 시뮬레이터 UDID> [앱 언어 ...]   (언어를 안 주면 25개 모두)
#   - Debug 빌드가 build/dd/Build/Products/Debug-iphonesimulator/FamilyBank.app 에 있어야 한다(-ScreenshotDemo 는 DEBUG 전용, 켤 때마다 가상의 네 식구 장부를 그 언어로 새로 채운다).
#   - 일부만 다시: ONLY="market learn" zsh scripts/capture_iphone.sh <UDID> de
set -u
cd "$(dirname "$0")/.."

DEV=$1; shift
APP=build/dd/Build/Products/Debug-iphonesimulator/FamilyBank.app
BUNDLE=com.family.FamilyBank
ALL=(ko en en-GB ja zh-Hans zh-Hant ru es de fr it pt-BR th vi cs da el fi id nb nl pl sv tr ar)
if (( $# )); then LANGS=($@); else LANGS=($ALL); fi
SCENES=(dashboard child savings market actions learn)   # → ScreenshotDemo.swift 의 DemoScreen
CREATIVE=(dashboard child)

t() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # 시뮬레이터가 멈추면 기다리지 않는다

locale_of() {   # 아랍어는 앱 안 날짜도 그레고리력 · 0-9
  case $1 in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;;
    ja) echo ja_JP ;; ru) echo ru_RU ;; es) echo es_ES ;; de) echo de_DE ;; fr) echo fr_FR ;; it) echo it_IT ;;
    pt-BR) echo pt_BR ;; th) echo th_TH ;; vi) echo vi_VN ;; cs) echo cs_CZ ;; da) echo da_DK ;; el) echo el_GR ;;
    fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;; nl) echo nl_NL ;; pl) echo pl_PL ;; sv) echo sv_SE ;;
    tr) echo tr_TR ;; ar) echo "ar_SA@calendar=gregorian;numbers=latn" ;; *) echo en_US ;;
  esac
}

t 120 xcrun simctl boot $DEV 2>/dev/null
t 300 xcrun simctl bootstatus $DEV -b >/dev/null
t 30 xcrun simctl ui $DEV appearance light
t 60 xcrun simctl status_bar $DEV override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
t 300 xcrun simctl install $DEV $APP || { echo "설치 실패"; exit 1; }

for lang in $LANGS; do
  echo "── $lang"
  out=docs/screenshots/raw/$lang; mkdir -p $out
  n=0
  for scene in $SCENES; do
    n=$((n+1))
    [[ -n ${ONLY:-} && " $ONLY " != *" $scene "* ]] && continue
    file=$out/0$n-$scene.png
    ok=0
    for try in 1 2 3; do
      # 첫 실행 인사(LeeoKit 축하) · 할인 띠는 끈다
      t 180 xcrun simctl launch --terminate-running-process $DEV $BUNDLE \
        -ScreenshotDemo YES -DemoScreen $scene -AppleLanguages "($lang)" -AppleLocale "$(locale_of $lang)" \
        -leeo.celebration.done "(welcome)" -LeeoSaleOff YES >/dev/null 2>&1 || continue
      sleep 6
      tmp=${TMPDIR:-/tmp}/familybank-shot-$$.png
      t 90 xcrun simctl io $DEV screenshot $tmp >/dev/null 2>&1 && mv -f $tmp $file && { ok=1; break; }
    done
    if (( ok )); then
      echo "  $file"
      if [[ " $CREATIVE " == *" $scene "* ]]; then
        mkdir -p docs/screenshots/raw/creative/$lang && cp -f $file docs/screenshots/raw/creative/$lang/
      fi
    else
      echo "  ✗ $file"
    fi
  done
done
