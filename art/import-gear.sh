#!/bin/zsh
# Copies the owner's cabinet, microphone and studio pictures into art/images/gear under the pedal's ids.
# Usage: art/import-gear.sh <folder>. The result is in the repository while that is private; without it the app draws its own renders.
set -e
src="${1:?folder with the pictures}"; out="${0:A:h}/images/gear"
typeset -A cabs=(
  1x10_black_cha 1x10_Black_Cha          1x12_black_gb30 1x12_Black_GB30       1x12_black_lux 1x12_Black_Lux
  1x12_redHK_JBLG125 1x12_redHK_JBLG125  1x12_tweed_bluc15 1x12_Bluec15        1x12_tweed_gb25 1x12_GB25
  1x12_tweed_jp12 1x12_Tweed_JP12        2x10_vibrolux 2x10_Black_Vibrolux     2x12_ace_top 2x12_Ace_Top
  2x12_alnico_50 2x12_Alnico_50          2x12_black_8 2x12_Black_8             2x12_boutique_d65 2x12_Boutique_D65
  2x12_silver_double 2x12_Silver_Double  2x12_twin_JBLD120 2x12_twin_JBLD120   4x10_tweed_bman 4x10_Bman
  4x12_mar_GB30 4x12_mar_GB30            4x12_mar_V30 4x12_mar_V30             4x12_mesa_V30 4x12_mesa_V30
  4x12_super_80 4x12_Super_80            4x12_vin_25_air 4x12_GB25_Air         4x12_vin_25_mids 4x12_GB25_Mids
  4x12_white_75 4x12_White_75)
typeset -A close=(421 dyn421 57 dyn57 414 cond414 160 rib160 121 rib121 67 cond67)
typeset -A front=(421 dyn_421 57 dyn_57 414 con_414 160 rib_160 121 rib_121 67 con_67 84 rib_84 man conman direct direct_box)
mkdir -p "$out"
cp "$src/background_2x.png" "$out/studio.png"
if [[ -f "$src/studio_610_damp@2x.png" ]]; then cp "$src/studio_610_damp@2x.png" "$out/rug.png"; fi # shown while the room is damped
for id file in ${(kv)cabs}; do cp "$src/$file@2x.png" "$out/cab_$id.png"; done
for id file in ${(kv)close}; do for n in 1 2; do
  cp "$src/mic_${n}_$file@2x.png" "$out/set${n}_$id.png"; cp "$src/mic_${n}_${file}_off_axis@2x.png" "$out/set${n}_${id}_off.png"
done; done
for id file in ${(kv)front}; do cp "$src/mic_front_$file@2x.png" "$out/front_$id.png"; done
for id in con rib; do cp "$src/mic_stereo_$id@2x.png" "$out/front_stereo_$id.png"; done
echo "$(ls "$out" | wc -l | tr -d ' ') pictures in $out"
