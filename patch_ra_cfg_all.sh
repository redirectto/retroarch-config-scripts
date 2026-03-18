#!/bin/bash
# patch_ra_cfg_all.sh
# Aplica parches desde PATCH_CONFIG_DIR a los archivos existentes en CORE_CONFIG_DIR
# (soporta .cfg y .opt). Luego elimina redundancias usando listas acumuladas.
set -euo pipefail
set -x

# -------------------------
# Configurables / Defaults
# -------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
RETROARCH_DIR="/home/deck/.var/app/org.libretro.RetroArch/config/retroarch"
ROMS_DIR="/run/media/deck/3886ce52-b6d7-4ab4-b3c6-7c2c9a03391e/Games/roms"  # ajusta si hace falta
TMP_ROOT="/dev/shm"
[ ! -d "$TMP_ROOT" ] && TMP_ROOT="/tmp"
LAYER_MAIN_PATH="$RETROARCH_DIR/retroarch.cfg"

# -------------------------
# Uso / argumentos
# -------------------------
if [[ $# -lt 2 ]]; then
    echo "Uso: $0 <resolution_folder> <core_selected>"
    echo "Ejemplo: $0 1080p Mesen"
    exit 1
fi

resolution_folder="$1"
core_selected="$2"

PATCH_CONFIG_DIR="$SCRIPT_DIR/patch/$resolution_folder/$core_selected"
CORE_CONFIG_DIR="$RETROARCH_DIR/config/$core_selected"

if [[ ! -d "$PATCH_CONFIG_DIR" ]]; then
    echo "Error: PATCH_CONFIG_DIR no existe: $PATCH_CONFIG_DIR"
    exit 1
fi
if [[ ! -d "$CORE_CONFIG_DIR" ]]; then
    echo "Aviso: CORE_CONFIG_DIR no existe, se creará: $CORE_CONFIG_DIR"
    mkdir -p "$CORE_CONFIG_DIR"
fi
if [[ ! -d "$ROMS_DIR" ]]; then
    echo "Aviso: ROMS_DIR no existe: $ROMS_DIR (continuamos, detección de juegos puede fallar)"
fi

# -------------------------
# Funciones utilitarias
# -------------------------
parchear() {
    local config_file="$1" patch_file="$2"
    # Aplica patch_file sobre config_file (preserva formato del patch en cada línea)
    while IFS= read -r line || [ -n "$line" ]; do
        [[ -z "$line" ]] && continue
        if [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=[[:space:]]*(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            full_line="$line"
            if grep -Eq "^[[:space:]]*$key[[:space:]]*=" "$config_file"; then
                sed -i "s|^[[:space:]]*$key[[:space:]]*=.*|$full_line|" "$config_file"
            else
                echo "$full_line" >> "$config_file"
            fi
        else
            # líneas no clave=valor se añaden (comentarios, secciones)
            echo "$line" >> "$config_file"
        fi
    done < "$patch_file"
}

merge_cfgs() {
    local base="$1" overlay="$2" output="$3"
    declare -A merged
    # Leer base (si existe)
    if [[ -f "$base" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=[[:space:]]*(.*)$ ]] || continue
            merged["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
        done < "$base"
    fi
    # Leer overlay
    if [[ -f "$overlay" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=[[:space:]]*(.*)$ ]] || continue
            merged["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
        done < "$overlay"
    fi
    # Guardar resultado (formato ordenado key = value)
    : > "$output"
    for k in "${!merged[@]}"; do
        echo "$k = ${merged[$k]}" >> "$output"
    done
}

eliminar_redundancias() {
    local config_file="$1" reference_file="$2"
    [[ ! -f "$reference_file" ]] && return
    # eliminar en config_file las claves cuyo valor coincide con reference_file
    # lee config_file y para cada clave consulta reference_file
    while IFS= read -r line || [ -n "$line" ]; do
        [[ -z "$line" ]] && continue
        if [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            current_value="$(echo "$line" | cut -d '=' -f 2- | xargs)"
            reference_value="$(grep -E "^[[:space:]]*$key[[:space:]]*=" "$reference_file" | head -n1 | cut -d '=' -f 2- | xargs || true)"
            if [[ -n "$reference_value" && "$current_value" == "$reference_value" ]]; then
                sed -i "/^[[:space:]]*$key[[:space:]]*=/d" "$config_file"
            fi
        fi
    done < "$config_file"
}

ordenar() {
    local config_file="$1"
    grep -v '^[[:space:]]*$' "$config_file" | LC_ALL=C sort -u > "$config_file.tmp"
    mv "$config_file.tmp" "$config_file"
}

limpiar_lineas_vacias() {
    local config_file="$1"
    sed -i '/^[[:space:]]*$/d' "$config_file"
    # Asegurar una línea vacía final
    echo "" >> "$config_file"
}

# Detecta si dos rutas reales coinciden (evita enlaces simbólicos duplicados)
detectar_rutas_reales_global() {
    local paths=( "$@" )
    local n=${#paths[@]}
    local real
    declare -A real_map
    for ((i=0;i<n;i++)); do
        if [[ -n "${paths[$i]}" && -e "${paths[$i]}" ]]; then
            real="$(readlink -f "${paths[$i]}")"
            if [[ -n "$real" ]]; then
                if [[ -n "${real_map[$real]:-}" ]]; then
                    echo "Error: rutas redundantes apuntan al mismo destino:"
                    echo "  ${paths[$i]} -> $real"
                    echo "  ${real_map[$real]} -> $real"
                    exit 1
                else
                    real_map[$real]="${paths[$i]}"
                fi
            fi
        fi
    done
}

# Devuelve las posibles GAME_FOLDER (espacio sep) para un core dado
get_game_folders_from_core() {
    local core="$1"
    case "$core" in
        "MAME"|"FinalBurn Neo") echo "arcade" ;;
        "Mesen"|"Nestopia") echo "fds nes" ;;
        "Genesis Plus GX"|"PicoDrive"|"Genesis Plus GX Wide") echo "gamegear mastersystem genesis segacd" ;;
        "Gambatte"|"SameBoy"|"mGBA"|"VBA-M") echo "gb gbc gbdx gba" ;;
        "mGBA"|"VBA-M") echo "gba" ;; # redundante con linea anterior, pero OK
        "PicoDrive") echo "sega32x" ;;
        "Mesen-S"|"bsnes-hd beta"|"Snes9x"|"bsnes-mercury") echo "snes" ;;
        "blueMSX") echo "msx" ;;
        "FinalBurn Neo") echo "neogeo" ;;
        "Beetle NeoPop") echo "ngp ngpc" ;;
        "Mupen64Plus-Next"|"ParaLLEl N64") echo "n64" ;;
        "Neko Project II kai") echo "pc98" ;;
        "Beetle PCE"|"Beetle PCE Fast") echo "pcenginecd" ;;
        "YabaSanshiro"|"Yabause") echo "saturn" ;;
        "Beetle VB") echo "virtualboy" ;;
        "Beetle WonderSwan") echo "wonderswan wonderswancolor" ;;
        *) echo "" ;;
    esac
}

# -------------------------
# 1) Recolectar archivos de PATCH_CONFIG_DIR
# -------------------------
shopt -s nullglob
cfg_patches=()
opt_patches=()
for f in "$PATCH_CONFIG_DIR"/*; do
    [[ -f "$f" ]] || continue
    ext="${f##*.}"
    if [[ "$ext" == "cfg" ]]; then
        cfg_patches+=("$f")
    elif [[ "$ext" == "opt" ]]; then
        opt_patches+=("$f")
    fi
done
shopt -u nullglob

if [[ ${#cfg_patches[@]} -eq 0 && ${#opt_patches[@]} -eq 0 ]]; then
    echo "No hay parches en $PATCH_CONFIG_DIR"
    exit 0
fi

# -------------------------
# 2) Validaciones globales de rutas (evita duplicados reales)
# -------------------------
# detectamos todas las rutas que vamos a tocar: PATCH_CONFIG_DIR entries + CORE_CONFIG_DIR files (si existen)
paths_to_check=()
for p in "${cfg_patches[@]}" "${opt_patches[@]}"; do paths_to_check+=("$p"); done

# Añadir archivos en CORE_CONFIG_DIR que podrían entrar en colisión (solo nombres que coincidan)
shopt -s nullglob
for p in "${cfg_patches[@]}"; do
    base="$(basename "$p")"
    if [[ -f "$CORE_CONFIG_DIR/$base" ]]; then paths_to_check+=("$CORE_CONFIG_DIR/$base"); fi
done
for p in "${opt_patches[@]}"; do
    base="$(basename "$p")"
    if [[ -f "$CORE_CONFIG_DIR/$base" ]]; then paths_to_check+=("$CORE_CONFIG_DIR/$base"); fi
done
shopt -u nullglob

# Detectar duplicados por ruta real
detectar_rutas_reales_global "${paths_to_check[@]}"

# -------------------------
# 3) Aplicar parches (primera fase): por cada parche en PATCH_CONFIG_DIR aplicar
#    sobre el archivo del mismo nombre+ext en CORE_CONFIG_DIR (crearlo si falta)
# -------------------------
apply_patch_set() {
    local -n patches_ref=$1  # recibe el array por nombre (cfg_patches o opt_patches)
    local ext="$2"

    for patch in "${patches_ref[@]}"; do
        fname="$(basename "$patch")"             # ej. SuperMarioBros.cfg
        target="$CORE_CONFIG_DIR/$fname"
        if [[ ! -f "$target" ]]; then
            # crear vacío si no existía y parchear
            touch "$target"
            echo "[INFO] creado archivo: $target"
        fi
        echo "[PATCH] Aplicando $patch → $target"
        parchear "$target" "$patch"
    done
}

# Aplica .cfg y .opt según existan
if [[ ${#cfg_patches[@]} -gt 0 ]]; then
    apply_patch_set cfg_patches "cfg"
fi
if [[ ${#opt_patches[@]} -gt 0 ]]; then
    apply_patch_set opt_patches "opt"
fi

# -------------------------
# 4) Generar listas acumuladas (merged) para .cfg y .opt
#    - Para cfg: Lista_Main_cfg, Lista_Core_cfg, Lista_GameFolder_cfg[] (uno por game_folder existente)
#    - Para opt: Lista_Core_opt, Lista_GameFolder_opt[]
# -------------------------
TMPDIR="$(mktemp -d "${TMP_ROOT}/patch_ra_all_XXXX")"
trap 'rm -rf "$TMPDIR"' EXIT

# helpers
mktmpfile() { mktemp "$TMPDIR/tmp.XXXX"; }

# CFG lists (solo si hay .cfg en patches o en CORE_CONFIG_DIR)
have_cfg=false
shopt -s nullglob
for f in "$PATCH_CONFIG_DIR"/*.cfg "$CORE_CONFIG_DIR"/*.cfg; do have_cfg=true; break; done
shopt -u nullglob

if $have_cfg; then
    LIST_MAIN_CFG=""
    if [[ -f "$LAYER_MAIN_PATH" ]]; then
        LIST_MAIN_CFG="$(mktmpfile)"
        cp "$LAYER_MAIN_PATH" "$LIST_MAIN_CFG"
    fi

    # Lista core cfg: merge(Main, core.cfg) where core.cfg may be CORE_CONFIG_DIR/<core>.cfg or <core_selected>.cfg
    CORE_CFG_PATH="$CORE_CONFIG_DIR/$core_selected.cfg"
    LIST_CORE_CFG="$(mktmpfile)"
    if [[ -f "$CORE_CFG_PATH" ]]; then
        if [[ -n "$LIST_MAIN_CFG" ]]; then merge_cfgs "$LIST_MAIN_CFG" "$CORE_CFG_PATH" "$LIST_CORE_CFG"
        else cp "$CORE_CFG_PATH" "$LIST_CORE_CFG"; fi
    else
        # si no existe core.cfg, Lista_Core = Lista_Main (si existe) o vacío
        if [[ -n "$LIST_MAIN_CFG" ]]; then cp "$LIST_MAIN_CFG" "$LIST_CORE_CFG"; else : > "$LIST_CORE_CFG"; fi
    fi

    # Game folders posibles según core
    GAME_FOLDERS_STR="$(get_game_folders_from_core "$core_selected")"
    mapfile -t GAME_FOLDERS_ARR < <(printf "%s\n" $GAME_FOLDERS_STR)

    # Generar lista por cada game_folder si existe su cfg en CORE_CONFIG_DIR
    declare -A LIST_GAMEFOLDER_CFG   # key: game_folder -> tmpfile
    for gf in "${GAME_FOLDERS_ARR[@]}"; do
        gf_path="$CORE_CONFIG_DIR/$gf.cfg"
        tmp="$(mktmpfile)"
        if [[ -f "$gf_path" ]]; then
            merge_cfgs "$LIST_CORE_CFG" "$gf_path" "$tmp"
            LIST_GAMEFOLDER_CFG["$gf"]="$tmp"
        else
            # si no existe gf.cfg, copia Lista_Core (para referencia)
            cp "$LIST_CORE_CFG" "$tmp"
            LIST_GAMEFOLDER_CFG["$gf"]="$tmp"
        fi
    done
fi

# OPT lists (similar, sin main)
have_opt=false
shopt -s nullglob
for f in "$PATCH_CONFIG_DIR"/*.opt "$CORE_CONFIG_DIR"/*.opt; do have_opt=true; break; done
shopt -u nullglob

if $have_opt; then
    CORE_OPT_PATH="$CORE_CONFIG_DIR/$core_selected.opt"
    LIST_CORE_OPT="$(mktmpfile)"
    if [[ -f "$CORE_OPT_PATH" ]]; then
        cp "$CORE_OPT_PATH" "$LIST_CORE_OPT"
    else
        : > "$LIST_CORE_OPT"
    fi
    # game_folder.opt lists
    declare -A LIST_GAMEFOLDER_OPT
    mapfile -t GAME_FOLDERS_ARR < <(printf "%s\n" "$(get_game_folders_from_core "$core_selected")")
    for gf in "${GAME_FOLDERS_ARR[@]}"; do
        gf_path="$CORE_CONFIG_DIR/$gf.opt"
        tmp="$(mktmpfile)"
        if [[ -f "$gf_path" ]]; then
            merge_cfgs "$LIST_CORE_OPT" "$gf_path" "$tmp"
            LIST_GAMEFOLDER_OPT["$gf"]="$tmp"
        else
            cp "$LIST_CORE_OPT" "$tmp"
            LIST_GAMEFOLDER_OPT["$gf"]="$tmp"
        fi
    done
fi

# -------------------------
# 5) Eliminar redundancias entre capas generales
#    (cfg): eliminar redundancias consecutivas: core vs main, game_folder vs core
#    (opt): game_folder vs core
# -------------------------
if $have_cfg; then
    # core vs main
    if [[ -n "${LIST_MAIN_CFG-}" && -f "${LIST_MAIN_CFG-}" ]]; then
        eliminar_redundancias "$CORE_CFG_PATH" "$LIST_MAIN_CFG" || true
    fi
    # each game_folder cfg vs Lista_Core
    for gf in "${!LIST_GAMEFOLDER_CFG[@]}"; do
        gf_cfg="$CORE_CONFIG_DIR/$gf.cfg"
        if [[ -f "$gf_cfg" ]]; then
            eliminar_redundancias "$gf_cfg" "${LIST_CORE_CFG}" || true
        fi
    done
fi

if $have_opt; then
    for gf in "${!LIST_GAMEFOLDER_OPT[@]}"; do
        gf_opt="$CORE_CONFIG_DIR/$gf.opt"
        if [[ -f "$gf_opt" ]]; then
            eliminar_redundancias "$gf_opt" "$LIST_CORE_OPT" || true
        fi
    done
fi

# -------------------------
# 6) Limpieza por juego: para cada archivo game.* en CORE_CONFIG_DIR
#    Determinar a qué GAME_FOLDER pertenece el juego (buscando ROM en cada GAME_DIR)
#    y usar la lista adecuada como referencia. Si no se encuentra, usar Lista_Core (o Lista_Core_opt).
# -------------------------
# Construir lista de game files en CORE_CONFIG_DIR
shopt -s nullglob
mapfile -t CORE_GAME_FILES < <(find "$CORE_CONFIG_DIR" -maxdepth 1 -type f \( -name "*.cfg" -o -name "*.opt" \) -printf "%f\n")
shopt -u nullglob

# Función que determina el game_folder para un juego basename (sin extensión)
determine_game_folder_for_game() {
    local basename_noext="$1"
    # Si hay sólo una GAME_FOLDER posible, retorna esa
    if (( ${#GAME_FOLDERS_ARR[@]} == 1 )); then
        echo "${GAME_FOLDERS_ARR[0]}"
        return
    fi
    # si ROMS_DIR absent, fallback empty
    if [[ ! -d "$ROMS_DIR" ]]; then
        echo ""
        return
    fi
    # buscar en cada game_folder dir si existe algún fichero cuyo basename coincide
    for gf in "${GAME_FOLDERS_ARR[@]}"; do
        dir="$ROMS_DIR/$gf"
        if [[ -d "$dir" ]]; then
            shopt -s nullglob
            for f in "$dir/$basename_noext".*; do
                # si existe cualquier fichero con ese basename, consideramos que pertenece a gf
                if [[ -f "$f" ]]; then
                    shopt -u nullglob
                    echo "$gf"
                    return
                fi
            done
            shopt -u nullglob
        fi
    done
    # si no encontrado
    echo ""
}

for file in "${CORE_GAME_FILES[@]}"; do
    full="$CORE_CONFIG_DIR/$file"
    ext="${file##*.}"
    base_noext="${file%.*}"

    # ignorar core.cfg / core.opt / game_folder.cfg if we want to
    # if the file looks like a core config (name == core_selected.cfg/opt) or game_folder.*, skip here
    if [[ "$file" == "$core_selected.$ext" ]]; then
        # ya tratadas en capas generales
        continue
    fi

    # determine game_folder
    gf="$(determine_game_folder_for_game "$base_noext")"

    # elegir lista referencia según ext y gf
    if [[ "$ext" == "cfg" ]]; then
        if [[ -n "$gf" && -n "${LIST_GAMEFOLDER_CFG[$gf]:-}" ]]; then
            ref="${LIST_GAMEFOLDER_CFG[$gf]}"
        else
            ref="${LIST_CORE_CFG}"
        fi
    else  # opt
        if [[ -n "$gf" && -n "${LIST_GAMEFOLDER_OPT[$gf]:-}" ]]; then
            ref="${LIST_GAMEFOLDER_OPT[$gf]}"
        else
            ref="${LIST_CORE_OPT}"
        fi
    fi

    # eliminar redundancias del archivo de juego usando la referencia
    if [[ -n "$ref" && -f "$ref" ]]; then
        eliminar_redundancias "$full" "$ref" || true
    fi

    # ordenar y limpiar
    ordenar "$full"
    limpiar_lineas_vacias "$full"

    # borrar si no contiene claves key=value (es decir, quedó vacío de configuración)
    if ! grep -Eq '^[[:space:]]*[^#;[:space:]]+[[:space:]]*=' "$full"; then
        echo "[INFO] Eliminando archivo vacío: $full"
        rm -f "$full"
    fi
done

# -------------------------
# 7) Ordenar y limpiar archivos de capas generales restantes (core, game_folder, main)
# -------------------------
# core
if [[ -f "$CORE_CFG_PATH" ]]; then
    ordenar "$CORE_CFG_PATH"
    limpiar_lineas_vacias "$CORE_CFG_PATH"
fi
if [[ -f "$CORE_OPT_PATH" ]]; then
    ordenar "$CORE_OPT_PATH"
    limpiar_lineas_vacias "$CORE_OPT_PATH"
fi
# game_folder files
for gf in "${GAME_FOLDERS_ARR[@]}"; do
    gf_cfg="$CORE_CONFIG_DIR/$gf.cfg"
    gf_opt="$CORE_CONFIG_DIR/$gf.opt"
    if [[ -f "$gf_cfg" ]]; then ordenar "$gf_cfg"; limpiar_lineas_vacias "$gf_cfg"; fi
    if [[ -f "$gf_opt" ]]; then ordenar "$gf_opt"; limpiar_lineas_vacias "$gf_opt"; fi
done

# main (no tocar retroarch.cfg salvo ordenarlo si existe)
if [[ -f "$LAYER_MAIN_PATH" ]]; then
    ordenar "$LAYER_MAIN_PATH"
    limpiar_lineas_vacias "$LAYER_MAIN_PATH"
fi

# -------------------------
# 8) Resumen y limpieza temporal
# -------------------------
echo "[OK] Parcheo masivo completado para core: $core_selected (res $resolution_folder)."
# trap se encargará de rm -rf $TMPDIR
exit 0
