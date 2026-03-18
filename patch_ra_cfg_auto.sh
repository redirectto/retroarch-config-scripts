#!/bin/bash
# Envuelve patch_ra_cfg para trabajar con varias capas (.cfg y .opt)
set -x

if [[ $# -lt 1 ]]; then
    echo "Uso: $0 SRC [CORE] [GAME_FOLDER] [DST]"
    exit 1
fi

# --- CONFIGURACIÓN ---
RETROARCH_DIR="/home/deck/.var/app/org.libretro.RetroArch/config/retroarch"
LAYER_MAIN_FILE="retroarch.cfg"

if [[ ! -f "$RETROARCH_DIR/$LAYER_MAIN_FILE" ]]; then
    echo "Error: retroarch.cfg no existe"
    exit 1
fi

SCRIPT_DIR="$(dirname "$0")"

# --- ARGUMENTOS ---
SRC="$1"          # Archivo de parche con extensión .cfg u .opt
CORE="$2"         # Núcleo (opcional)
GAME_FOLDER="$3"  # Carpeta del juego (opcional)
DST="$4"          # Archivo destino (opcional)

[[ -n "$GAME_FOLDER" ]] && GAME_FOLDER=$(basename "$GAME_FOLDER") # Recorta el resto de la ruta
if [[ "$DST" == *"/"* ]]; then
    WORKING_DIR="$(dirname "$DST")"
    DST="$(basename "$DST")"
fi

if [[ -z "$SRC" ]]; then
    echo "Error: no se ha introducido archivo de parche como argumento"
    exit 1
fi

if [[ ! -f "$SRC" ]]; then
    echo "Error: el archivo de parche $SRC no existe"
    exit 1
fi

# Si no se pasa DST, usar el mismo nombre base que el parche
if [[ -z "$DST" ]]; then
    DST="$(basename "$SRC")"
fi

# Extensión obtenida a partir del destino
FILE_EXT="${DST##*.}"
BASENAME_SRC="$(basename "$SRC")"
BASENAME_DST="$(basename "$DST")"

# --- CASO 1: destino es retroarch.cfg ---
if [[ "$BASENAME_DST" == "$LAYER_MAIN_FILE" ]]; then
    DST_LAYER="main"
    if [[ -z "$WORKING_DIR" ]]; then
        WORKING_DIR="$RETROARCH_DIR"
    fi
    TARGETS=("$WORKING_DIR/$LAYER_MAIN_FILE")
    echo "[INFO] Capa principal detectada"
    echo "[INFO] Capas: ${TARGETS[*]}"
    "$SCRIPT_DIR/patch_ra_cfg.sh" "$SRC" "${TARGETS[@]}"
    exit 0
fi

# --- CASO 2: falta CORE ---
if [[ -z "$CORE" ]]; then
    echo "Error: falta CORE"
    exit 1
fi

# --- CASO 3: se ha declarado CORE ---
if [[ -z "$WORKING_DIR" ]]; then
    WORKING_DIR="$RETROARCH_DIR/config/$CORE"
fi

# Asegurar que WORKING_DIR exista
mkdir -p "$WORKING_DIR"

LAYER_CORE_FILE="$CORE.$FILE_EXT"
LAYER_GAME_FOLDER_FILE="$GAME_FOLDER.$FILE_EXT"

# --- DETERMINAR CAPA DESTINO ---
if [[ "$BASENAME_DST" == "$LAYER_CORE_FILE" ]]; then
    # Si el nombre del archivo coincide con la capa núcleo
    DST_LAYER="core"
elif [[ -n "$GAME_FOLDER" ]]; then
    # Si se ha introducido GAME_FOLDER
    if [[ "$BASENAME_DST" == "$LAYER_GAME_FOLDER_FILE" ]]; then
    # Si el nombre del archivo coincide con la capa carpeta del juego
        DST_LAYER="folder"
    else
    # Si el nombre del archivo no coincide ni con la capa carpeta del juego ni con la capa núcleo
        DST_LAYER="game"
    fi
else
    echo "archivo no válido. Debe coincidir con capa núcleo o pasar GAME_FOLDER"
    exit 1
fi

DST_PATH="$WORKING_DIR/$BASENAME_DST"
[[ ! -f "$DST_PATH" ]] && touch "$DST_PATH"

# --- DETECTAR CAPAS Y CONSTRUIR ORDEN ---
case "$DST_LAYER" in
    "core")
        TARGETS=("$WORKING_DIR/$LAYER_CORE_FILE")
        [[ "$FILE_EXT" == "cfg" ]] && TARGETS+=("$RETROARCH_DIR/$LAYER_MAIN_FILE")
        ;;
    "folder")
        TARGETS=("$WORKING_DIR/$LAYER_GAME_FOLDER_FILE")
        [[ -f "$WORKING_DIR/$LAYER_CORE_FILE" ]] && TARGETS+=("$WORKING_DIR/$LAYER_CORE_FILE")
        [[ "$FILE_EXT" == "cfg" ]] && TARGETS+=("$RETROARCH_DIR/$LAYER_MAIN_FILE")
        ;;
    "game")
        TARGETS=("$WORKING_DIR/$BASENAME_DST")
        [[ -f "$WORKING_DIR/$LAYER_GAME_FOLDER_FILE" ]] && TARGETS+=("$WORKING_DIR/$LAYER_GAME_FOLDER_FILE")
        [[ -f "$WORKING_DIR/$LAYER_CORE_FILE" ]] && TARGETS+=("$WORKING_DIR/$LAYER_CORE_FILE")
        [[ "$FILE_EXT" == "cfg" ]] && TARGETS+=("$RETROARCH_DIR/$LAYER_MAIN_FILE")
        ;;
esac

# --- DEPURACIÓN ---
echo "[INFO] SRC: $SRC"
echo "[INFO] DST: $DST"
echo "[INFO] CORE: $CORE"
echo "[INFO] GAME_FOLDER: $GAME_FOLDER"
echo "[INFO] Capa destino: $DST_LAYER"
echo "[INFO] Capas detectadas (orden inferior→superior):"
for t in "${TARGETS[@]}"; do
    echo "  - $t"
done

# --- EJECUTAR PATCH ---
"$SCRIPT_DIR/patch_ra_cfg.sh" "$SRC" "${TARGETS[@]}"
