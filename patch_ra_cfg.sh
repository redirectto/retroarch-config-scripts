#!/bin/bash
set -x

# Variables de entrada
patch="$1"          # Archivo de parche con configuraciones nuevas
layer1="$2"         # Archivo de configuración a modificar (Capa 1)
layer2="$3"         # Capa 2 (opcional)
layer3="$4"         # Capa 3 (opcional)
layer4="$5"         # Capa 4 (opcional)

# Ruta de configuración por defecto de RetroArch
LAYER_MAIN_PATH="/home/deck/.var/app/org.libretro.RetroArch/config/retroarch/retroarch.cfg"

# Validaciones iniciales
# 1. Se deben proporcionar al menos un archivo de parche y un archivo a parchear.
if [[ -z "$patch" || -z "$layer1" ]]; then
    echo "Error: se debe proporcionar archivo de parche y archivo config (Capa 1)."
    exit 1
fi

# 2. El archivo de parche no puede estar vacío
if [[ ! -s "$patch" ]]; then
    echo "Error: el archivo de parche está vacío o no existe."
    exit 1
fi

# Extensión del archivo de entrada
FILE_EXT="${patch##*.}"

# 3. Validar orden y continuidad de capas
# Si hay huecos (por ejemplo layer3 sin layer2 o layer4 sin layer3), se considera error.
if { [[ -z "$layer2" && ( -n "$layer3" || -n "$layer4" ) ]] \
   || [[ -z "$layer3" && -n "$layer4" ]]; }; then
    echo "Error: falta una capa intermedia (las capas deben ser consecutivas)."
    echo "Ejemplo válido: layer1, layer2, layer3, layer4"
    exit 1
fi

# Función que compara las rutas reales de los archivos y detiene el script si alguna coincide
detectar_rutas_reales() {
    local patch="$1" layer1="$2" layer2="$3" layer3="$4" layer4="$5"
    local true_paths=() nombres=("patch" "layer1" "layer2" "layer3" "layer4")

    local true_paths=()
    local nombres=("patch" "layer1" "layer2" "layer3" "layer4")

    # Recorremos todos los argumentos
    for var in "$patch" "$layer1" "$layer2" "$layer3" "$layer4"; do
        if [[ -n "$var" && -e "$var" ]]; then
            true_paths+=("$(readlink -f "$var")")
        else
            true_paths+=("")
        fi
    done

    # Comprobamos duplicados
    for (( i=0; i<${#true_paths[@]}; i++ )); do
        [[ -z "${true_paths[$i]}" ]] && continue
        for (( j=i+1; j<${#true_paths[@]}; j++ )); do
            [[ -z "${true_paths[$j]}" ]] && continue
            if [[ "${true_paths[$i]}" == "${true_paths[$j]}" ]]; then
                echo "Error: las capas ${nombres[$i]} y ${nombres[$j]} apuntan al mismo archivo real:"
                echo "       ${true_paths[$i]}"
                exit 1
            fi
        done
    done
}

# Función para aplicar el parche al archivo de configuración (clave valor)
parchear() {
    local config_file="$1" patch_file="$2"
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
            echo "$line" >> "$config_file"
        fi
    done < "$patch_file"
}

# Función para combinar dos archivos clave valor en otro archivo externo
merge_cfgs() {
    local base="$1" overlay="$2" output="$3"
    declare -A merged
    # Leer base
    [[ -f "$base" ]] && while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=[[:space:]]*(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]}"
        merged["$key"]="$value"
    done < "$base"
    # Leer overlay
    [[ -f "$overlay" ]] && while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=[[:space:]]*(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]}"
        merged["$key"]="$value"  # sobrescribe clave existente
    done < "$overlay"
    # Guardar
    > "$output"
    for k in "${!merged[@]}"; do
        echo "$k = ${merged[$k]}" >> "$output"
    done
}

# Función para eliminar redundancias exactas contra referencia
eliminar_redundancias() {
    local config_file="$1" reference_file="$2"
    [[ ! -f "$reference_file" ]] && return
    while IFS= read -r line || [ -n "$line" ]; do
        [[ -z "$line" ]] && continue
        if [[ "$line" =~ ^([^#;[:space:]]+)[[:space:]]*=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            current_value=$(echo "$line" | cut -d '=' -f 2- | xargs)
            reference_value=$(grep -E "^[[:space:]]*$key[[:space:]]*=" "$reference_file" \
                | head -n1 | cut -d '=' -f 2- | xargs)
            if [[ -n "$reference_value" && "$current_value" == "$reference_value" ]]; then
                sed -i "/^[[:space:]]*$key[[:space:]]*=/d" "$config_file"
            fi
        fi
    done < "$config_file"
}

# Función para ordenar claves alfabéticamente (ASCII puro)
ordenar() {
    local config_file="$1"
    grep -v '^[[:space:]]*$' "$config_file" | LC_ALL=C sort -u > "$config_file.tmp"
    mv "$config_file.tmp" "$config_file"
}

# Función para limpiar líneas vacías y dejar solo una al final
limpiar_lineas_vacias() {
    local config_file="$1"
    sed -i '/^[[:space:]]*$/d' "$config_file"
    echo "" >> "$config_file"
}

# Ejecutar detección de rutas reales duplicadas antes de cualquier modificación
detectar_rutas_reales "$patch" "$layer1" "$layer2" "$layer3" "$layer4"

# Crear config (Capa 1) si no existe
[[ ! -f "$layer1" ]] && touch "$layer1"

# Aplicar parche
parchear "$layer1" "$patch"

# Crear lista de capas
layer_list=("$layer1")
for layer in "$layer2" "$layer3" "$layer4"; do
    [[ -n "$layer" ]] && layer_list+=("$layer")
done
last_layer_index=$(( ${#layer_list[@]} - 1 ))

# Generar listas acumuladas
merged_files=()
prev_merged=""

# for (( i=${#layer_list[@]}-1; i>=0; i-- )); do
for (( i=${#layer_list[@]}-1; i>=1; i-- )); do
    current="${layer_list[$i]}"
    merged_temp="$(mktemp /tmp/merged_layer_XXXX.cfg)"
    if [[ -n "$prev_merged" && -s "$prev_merged" ]]; then
        merge_cfgs "$prev_merged" "$current" "$merged_temp"
    else
        cp "$current" "$merged_temp" 2>/dev/null || touch "$merged_temp"
    fi
    merged_files+=("$merged_temp")
    prev_merged="$merged_temp"
done

# # Invertir orden para alinearlo con layer_list
merged_files=($(printf '%s\n' "${merged_files[@]}" | tac))

# Eliminar redundancias consecutivas
for (( i=0; i<last_layer_index; i++ )); do
#     eliminar_redundancias "${layer_list[$i]}" "${merged_files[$((i+1))]}"
    eliminar_redundancias "${layer_list[$i]}" "${merged_files[$i]}"
done

# Ordenar y limpiar cada capa
for cfg in "${layer_list[@]}"; do
    ordenar "$cfg"
    limpiar_lineas_vacias "$cfg"
done

# Limpieza final
rm -f "${merged_files[@]}"
echo "El script ha terminado con éxito."
