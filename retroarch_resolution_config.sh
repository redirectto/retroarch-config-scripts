#!/bin/bash
# echo "" > '/home/deck/Documents/ra_res_conf.log'
# exec &>>'/home/deck/Documents/ra_res_conf.log'
# exec 2>&1
# echo "" > '/tmp/ra_res_conf.log'
# exec &>>'/tmp/ra_res_conf.log'
# exec 2>&1

set -x

ZENITY=$(which zenity)

# Carpetas base
RETROARCH_DIR="/home/deck/.var/app/org.libretro.RetroArch/config/retroarch"
ROMS_DIR="/run/media/deck/3886ce52-b6d7-4ab4-b3c6-7c2c9a03391e/Games/roms"

# Ubicacion del script
SCRIPT_DIR="$(dirname "$0")"

# Resoluciones
DISPLAY_RESOLUTIONS=(720p 800p 1080p)

# Lista de plataformas
PLATFORMS=(
  arcade gb gbc gbdx gba nes fds snes virtualboy n64 gamegear mastersystem
  genesis segacd sega32x saturn pcenginecd pc98 ngp ngpc neogeo wonderswan
  wonderswancolor msx
)

# Ventana de seleccion de resoluciones
resolution_folder=$(${ZENITY} --list \
  --title="Selecciona la resolucion" \
  --column="Resoluciones" \
  "${DISPLAY_RESOLUTIONS[@]}" \
  --width=400 --height=300) || exit 0

# Si se cancela
[ -z "$resolution_folder" ] && exit 0

echo "Resolucion seleccionada: $resolution_folder"

# Ventana de seleccion de plataforma
game_folder=$(${ZENITY} --list \
  --title="Selecciona la plataforma" \
  --column="Plataformas" \
  "${PLATFORMS[@]}" \
  --width=400 --height=700) || exit 0

# Si se cancela
[ -z "$game_folder" ] && exit 0

echo "Plataforma seleccionada: $game_folder"
GAME_DIR="$ROMS_DIR/$game_folder"

# Determinar nucleos segun la plataforma seleccionada
CORES=()
case "$game_folder" in
  arcade) CORES=("MAME" "FinalBurn Neo") ;;
  fds|nes) CORES=("Mesen" "Nestopia") ;;
  gamegear|mastersystem|genesis|segacd) CORES=("Genesis Plus GX" "PicoDrive" "Genesis Plus GX Wide") ;;
  gb|gbc|gbdx) CORES=("Gambatte" "SameBoy" "mGBA" "VBA-M") ;;
  gba) CORES=("mGBA" "VBA-M") ;;
  sega32x) CORES=("PicoDrive") ;;
  snes) CORES=("Mesen-S" "bsnes-hd beta" "Snes9x" "bsnes-mercury") ;;
  msx) CORES=("blueMSX") ;;
  neogeo) CORES=("FinalBurn Neo") ;;
  ngp|ngpc) CORES=("Beetle NeoPop") ;;
  n64) CORES=("Mupen64Plus-Next" "ParaLLEl N64") ;;
  pc98) CORES=("Neko Project II kai") ;;
  pcenginecd) CORES=("Beetle PCE" "Beetle PCE Fast") ;;
  saturn) CORES=("YabaSanshiro" "Yabause") ;;
  virtualboy) CORES=("Beetle VB") ;;
  wonderswan|wonderswancolor) CORES=("Beetle WonderSwan") ;;
  *) exit 0 ;;
esac

# Ventana de seleccion de nucleo
core_selected=$(${ZENITY} --list \
  --title="Selecciona nucleo para $game_folder" \
  --column="Nucleos disponibles" \
  "${CORES[@]}" \
  --width=400 --height=300) || exit 0

# Si se cancela
[ -z "$core_selected" ] && exit 0

echo "Nucleo seleccionado: $core_selected"
PATCH_CONFIG_DIR="$SCRIPT_DIR/patch/$resolution_folder/$core_selected"
CORE_CONFIG_DIR="$RETROARCH_DIR/config/$core_selected"

# Buscar archivos dentro de la carpeta del juego (no subcarpetas)
game_files=()
while IFS= read -r -d '' f; do
  nombre="$(basename "$f")"

  # Filtrado:
  [[ "$nombre" == $core_selected.* ]] && continue
  [[ "$nombre" == $game_folder.* ]] && continue
  [[ "$nombre" == "media" ]] && continue
  [[ "$nombre" == ".directory" ]] && continue
  [[ "$nombre" == *.txt ]] && continue
  [[ "$nombre" == *.bak ]] && continue
  [[ "$nombre" == *.bkp ]] && continue
  [[ "$nombre" != *.* ]] && continue  # sin extension → saltar

  # Quitar extension (parte despues del ultimo punto)
  base_name="${nombre%.*}"

  game_files+=("$base_name")
done < <(find "$GAME_DIR" -maxdepth 1 -mindepth 1 -type f -print0)
# done < <(find "$CORE_CONFIG_DIR" -maxdepth 1 -mindepth 1 -type f -print0)

# Eliminar duplicados y ordenar
# usamos printf '%s\n' para mantener espacios y sort -u para eliminar duplicados
mapfile -t game_files < <(printf '%s\n' "${game_files[@]}" | sort -u)

# Agregar opciones adicionales
CONFIG_FILE_OPTIONS=("$core_selected" "$game_folder" "Parchear todo" "${game_files[@]}")

# Ventana de seleccion de archivo a editar
file_selected=$(${ZENITY} --list \
  --title="Selecciona archivo de configuracion a editar en $core_selected" \
  --column="Archivos disponibles" \
  "${CONFIG_FILE_OPTIONS[@]}" \
  --width=600 --height=700) || exit 0

# Si se cancela
[ -z "$file_selected" ] && exit 0

echo "Archivo seleccionado: $file_selected"

# Dependiendo de la seleccion del usuario
case "$file_selected" in
  "$core_selected"|"$game_folder")
    SRC_CFG_FILE="$PATCH_CONFIG_DIR/$file_selected.cfg"
    SRC_OPT_FILE="$PATCH_CONFIG_DIR/$file_selected.opt"
    if [[ -f "$SRC_CFG_FILE" ]]; then
        "$SCRIPT_DIR/patch_ra_cfg_auto.sh" "$SRC_CFG_FILE" "$core_selected" "$game_folder"
    fi
    if [[ -f "$SRC_OPT_FILE" ]]; then
        "$SCRIPT_DIR/patch_ra_cfg_auto.sh" "$SRC_OPT_FILE" "$core_selected" "$game_folder"
    fi
    ;;

  "Parchear todo")
#     if [[ -f "$SRC_CFG_FILE" ]]; then
#         "$SCRIPT_DIR/patch_ra_cfg_all.sh" "$PATCH_CONFIG_DIR" "$core_selected" "$game_folder" "$file_selected.cfg"
#     fi
#     if [[ -f "$SRC_OPT_FILE" ]]; then
#         "$SCRIPT_DIR/patch_ra_cfg_all.sh" "$PATCH_CONFIG_DIR" "$core_selected" "$game_folder" "$file_selected.opt"
#     fi
    ;;

  *)
    SRC_CFG_FILE="$PATCH_CONFIG_DIR/$game_folder.cfg"
    SRC_OPT_FILE="$PATCH_CONFIG_DIR/$game_folder.opt"
    if [[ -f "$SRC_CFG_FILE" ]]; then
        "$SCRIPT_DIR/patch_ra_cfg_auto.sh" "$SRC_CFG_FILE" "$core_selected" "$game_folder" "$file_selected.cfg"
    fi
    if [[ -f "$SRC_OPT_FILE" ]]; then
        "$SCRIPT_DIR/patch_ra_cfg_auto.sh" "$SRC_OPT_FILE" "$core_selected" "$game_folder" "$file_selected.opt"
    fi
    ;;
esac

# script_folder="/home/deck/.local/share/scripts/retroarch"
# resolution="1080p"
# patch_folder="$script_folder/$resolution"
# retroarch_folder="/home/deck/.var/app/org.libretro.RetroArch/config/retroarch"
# 
# $script_folder/set_ra_cfg.sh $retroarch_folder/retroarch.cfg custom_viewport_height 800 custom_viewport_width 1280 video_fullscreen true video_windowed_position_height 800 video_windowed_position_width 1280
# $script_folder/set_ra_cfg.sh $retroarch_folder/retroarch.cfg video_fullscreen true
# 
# $script_folder/patch_ra_cfg.sh $patch_folder/nes.cfg $retroarch_folder/config/Mesen/nes.cfg
# $script_folder/patch_ra_cfg.sh $patch_folder/nes.cfg $retroarch_folder/config/Nestopia/nes.cfg
# 
# $script_folder/patch_ra_cfg.sh $patch_folder/fds.cfg $retroarch_folder/config/Mesen/fds.cfg
# $script_folder/patch_ra_cfg.sh $patch_folder/fds.cfg $retroarch_folder/config/Nestopia/fds.cfg
# 
# $script_folder/patch_ra_cfg.sh $patch_folder/snes.cfg $retroarch_folder/config/Mesen-S/snes.cfg
# $script_folder/patch_ra_cfg.sh $patch_folder/snes.cfg $retroarch_folder/config/Snes9x/snes.cfg
# $script_folder/patch_ra_cfg.sh $patch_folder/snes.cfg $retroarch_folder/config/bsnes/snes.cfg
# 
# $script_folder/patch_ra_cfg.sh "$patch_folder/bsnes-hd beta.cfg" "$retroarch_folder/config/bsnes-hd beta/bsnes-hd beta.cfg"
# hacer un for para los elementos opt dentro de bsnes-hd beta (en 800p pasar los juegos a 16:10, en 720p/1080p pasar a 16:9, solo los que estan por defecto en 16:9 como 3*metroid o smw-ultrawide)
# 
# $script_folder/patch_ra_cfg.sh $patch_folder/gba.cfg $retroarch_folder/config/mGBA/gba.cfg
# $script_folder/patch_ra_cfg.sh $patch_folder/gba.cfg $retroarch_folder/config/VBA-M/gba.cfg
# 
# $script_folder/patch_ra_cfg.sh "$patch_folder/snes.cfg" "$retroarch_folder/config/Mesen-S/snes.cfg" "/home/deck/.var/app/org.libretro.RetroArch/config/retroarch/retroarch.cfg"
# $script_folder/patch_ra_cfg_auto.sh "$patch_folder/snes.cfg" "Mesen-S" "snes"
# bash -x $script_folder/patch_ra_cfg.sh "$patch_folder/snes.cfg" "$retroarch_folder/config/Mesen-S/snes.cfg" "/home/deck/.var/app/org.libretro.RetroArch/config/retroarch/retroarch.cfg"
# bash -x $script_folder/patch_ra_cfg_auto.sh "$patch_folder/snes.cfg" "Mesen-S" "snes"
