#!/usr/bin/env bash
# Arkmos — temas Papirus-Dark-<cor>, para trocar a cor das pastas pela central
# do Dux sem rebuild (§26.1).
#
# O papirus-folders.sh fixa a cor padrão, o violeta, repontando os symlinks
# dentro do próprio Papirus. Uma segunda cor não cabe ali: o tema só tem um
# folder.svg. Cada variante aqui é um tema mínimo, que herda a Papirus-Dark e
# só traz os diretórios "places", com os mesmos nomes padrão (folder.svg,
# user-home.svg...) apontando para a cor dela no Papirus. Ocupa quase nada:
# são só symlinks.
#
# Roda depois do papirus-folders.sh: os nomes padrão são achados pelo violeta.
set -euo pipefail

padrao=violet
papirus=/usr/share/icons/Papirus
cores=("$@")
[[ ${#cores[@]} -gt 0 ]] || { echo "uso: papirus-variants.sh <cor>..." >&2; exit 1; }

# Os diretórios de pastas coloridas: os "places" que não são simbólicos. Os
# @2x são symlinks para o tamanho base, no Papirus e aqui.
mapfile -t dirs < <(grep -oP '^\[\K[0-9]+x[0-9]+/places(?=\])' "$papirus/index.theme")
[[ ${#dirs[@]} -ge 8 ]] || { echo "papirus-variants: só ${#dirs[@]} diretórios places; o Papirus mudou?" >&2; exit 1; }

for cor in "${cores[@]}"; do
    tema="/usr/share/icons/Papirus-Dark-$cor"
    rm -rf "$tema"
    criados=0
    for d in "${dirs[@]}"; do
        mkdir -p "$tema/$d"
        while IFS= read -r -d '' link; do
            alvo="$(readlink "$link")"
            [[ $alvo =~ ^(folder|user)-$padrao(-.+)?\.svg$ ]] || continue
            [[ "$(basename "$link")" == "${alvo/-$padrao/}" ]] || continue
            novo="${alvo/-$padrao/-$cor}"
            if [[ ! -e "$papirus/$d/$novo" ]]; then
                echo "papirus-variants: $papirus/$d/$novo não existe" >&2
                exit 1
            fi
            ln -s "../../../Papirus/$d/$novo" "$tema/$d/$(basename "$link")"
            criados=$((criados + 1))
        done < <(find "$papirus/$d" -maxdepth 1 -type l -print0)
        base="${d%%/*}"
        [[ -e "$tema/${base}@2x" ]] || ln -s "$base" "$tema/${base}@2x"
    done

    # Mesmo limite do papirus-folders.sh: bem menos links quer dizer que a
    # estrutura do Papirus mudou.
    if ((criados < 300)); then
        echo "papirus-variants: só $criados links em $cor; o Papirus mudou?" >&2
        exit 1
    fi

    {
        echo "[Icon Theme]"
        echo "Name=Papirus-Dark-$cor"
        echo "Comment=Papirus-Dark com as pastas em $cor (Arkmos)"
        echo "Inherits=Papirus-Dark,breeze-dark,hicolor"
        echo "Example=folder"
        echo "FollowsColorScheme=true"
        echo
        printf 'Directories=%s\n' "$(IFS=,; echo "${dirs[*]}")"
        printf 'ScaledDirectories=%s\n' "$(printf '%s\n' "${dirs[@]}" | sed 's#/#@2x/#' | paste -sd,)"
        for d in "${dirs[@]}"; do
            echo
            sed -n "/^\[${d//\//\\/}\]$/,/^$/p" "$papirus/index.theme" | sed '/^$/d'
        done
        for d in "${dirs[@]}"; do
            s="${d/\//@2x/}"
            echo
            sed -n "/^\[${s//\//\\/}\]$/,/^$/p" "$papirus/index.theme" | sed '/^$/d'
        done
    } > "$tema/index.theme"

    gtk-update-icon-cache --quiet --force "$tema"
    echo "papirus-variants: Papirus-Dark-$cor com $criados links"
done
