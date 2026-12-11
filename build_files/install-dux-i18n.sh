#!/usr/bin/env bash
#
# Tradução do Dux: greeter, Dux Files e Dux Calendar em português.
#
# Os três trazem a interface embutida no binário, sem o português. Aqui entra
# uma cópia dela, do mesmo commit do pacote, com o catálogo de dux-i18n/. Quem
# a usa: o '-c' do /etc/greetd/config.toml e o environment.d/30-arkmos-dux.conf.
#
# O shell tem a interface também em disco (DMS_SHELL_DIR, no environment.d): lá
# só se troca o catálogo pelo mais novo.
#
# Numa versão nova dos pacotes, o build falha até atualizar versão e commits
# abaixo e traduzir os textos que o script listar.

set -euo pipefail

ORIGEM="$(cd "$(dirname "$0")" && pwd)/dux-i18n"
DEST="/usr/share/arkmos/dux"
DMS="/usr/share/quickshell/dms"
GH="https://github.com/duxlabs-dev"

# nome | pacote | versão | commit | commit do dux-qml-common (submódulo)
FONTES=(
    "greeter|dux-greeter|2.1.2|c1e6a0352d56a4ef169edffedf04361d0b9d0550|b78c6fc861bcf1955d3db0c016779886add1f207"
    "files|dux-files|2.1.2|994e99772f78e52dc4b8cb9b947c95159252be10|2eb518fa47397d9b06d5ab1fd49bf045e16018e0"
    "calendar|dux-calendar|2.1.2|5f03927ebdd031026c327341ab89f8655c3f96a7|b78c6fc861bcf1955d3db0c016779886add1f207"
)

# Catálogo do shell, do master (97% em português; o da 2.1.2, 47%).
SHELL_COMMIT="e473533e8ac2c10780fd5e1397745d90ef22d3b4"
SHELL_PT_SHA256="d6292f83723b3f6700dd87e316eb92d4158f22e1ec0586feb22cbd6b1509be98"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT

# O commit confere o conteúdo: dispensa checksum.
baixar() {
    local repo="$1" commit="$2" dir="$3"
    git init --quiet "$dir"
    git -C "$dir" fetch --quiet --depth=1 "$GH/$repo.git" "$commit"
    git -C "$dir" checkout --quiet FETCH_HEAD
}

for fonte in "${FONTES[@]}"; do
    IFS='|' read -r nome pacote versao commit comum <<<"$fonte"
    echo "==> $pacote $versao em português"

    instalada="$(rpm -q --qf '%{VERSION}' "$pacote")"
    if [[ "$instalada" != "$versao" ]]; then
        echo "ERRO: $pacote instalado é $instalada, e a tradução é da $versao." >&2
        exit 1
    fi

    baixar "$pacote" "$commit" "$WORK/$nome"
    baixar dux-qml-common "$comum" "$WORK/$nome/dux-qml-common"

    # Como o 'sync-shell' do Makefile deles: o DCommon é um symlink. As fontes
    # são as do shell, para não repetir 23 MB em cada cópia.
    mkdir -p "$DEST/$nome"
    tar -C "$WORK/$nome/quickshell" --exclude=.qmlls.ini --exclude=./scripts \
        --exclude=./tests --exclude=DCommon/assets/fonts -chf - . |
        tar -C "$DEST/$nome" -xf -
    ln -s "$DMS/DCommon/assets/fonts" "$DEST/$nome/DCommon/assets/fonts"

    python3 -I - "$DEST/$nome/translations" "$ORIGEM/$nome.json" <<'PY'
import json, os, re, sys
pasta, catalogo = sys.argv[1:3]
pt = json.load(open(catalogo))
termos = [(e["context"] or e["term"], e["term"]) for e in json.load(open(pasta + "/en.json"))]
falta = [t for c, t in termos if not pt.get(c, {}).get(t)]
sobra = [t for c in pt for t in pt[c] if (c, t) not in termos]
ph = re.compile(r"%\d+")
difere = [t for c in pt for t, v in pt[c].items() if sorted(ph.findall(t)) != sorted(ph.findall(v))]
for rotulo, lista in (("sem tradução", falta), ("não existe mais", sobra), ("marcador %N diferente", difere)):
    for t in lista:
        print(f"ERRO: {rotulo}: {t!r}", file=sys.stderr)
if falta or sobra or difere:
    sys.exit(1)
os.makedirs(pasta + "/poexports", exist_ok=True)
json.dump(pt, open(pasta + "/poexports/pt.json", "w"), ensure_ascii=False)
print(f"    {len(termos)} textos")
PY
    test -f "$DEST/$nome/shell.qml"
    test -f "$DEST/$nome/DCommon/Widgets/DIcon.qml"
    test -d "$DEST/$nome/DCommon/assets/fonts/"
done

# Abertos antes de o shell gravar as cores, como no primeiro login, os dois
# passam a procurá-las numa pasta que não existe e ficam no roxo padrão até
# reiniciar. Aqui eles tentam de novo.
for nome in files calendar; do
    python3 -I - "$DEST/$nome/Common/Theme.qml" <<'PY'
import sys
arquivo = sys.argv[1]
qml = open(arquivo).read()
trocas = (
    ("""            if (!root.useLegacyDmsCache) {
                root.useLegacyDmsCache = true;
                return;
            }
""", """            if (dmsColorsRetry.tentativas++ < 60) {
                dmsColorsRetry.start();
                return;
            }
"""),
    ("""    FileView {
        id: dmsColorsView
""", """    Timer {
        id: dmsColorsRetry
        property int tentativas: 0
        interval: 2000
        onTriggered: dmsColorsView.reload()
    }

    FileView {
        id: dmsColorsView
"""),
)
for antes, depois in trocas:
    if qml.count(antes) != 1:
        sys.exit(f"ERRO: {arquivo} mudou; rever a correção das cores.")
    qml = qml.replace(antes, depois)
open(arquivo, "w").write(qml)
PY
done

echo "==> Catálogo do shell"
curl -fsSL --retry 5 --retry-delay 10 --retry-all-errors --connect-timeout 20 \
    -o "$WORK/pt.json" \
    "https://raw.githubusercontent.com/duxlabs-dev/dux-shell/$SHELL_COMMIT/quickshell/translations/poexports/pt.json"
echo "$SHELL_PT_SHA256  $WORK/pt.json" | sha256sum --check --quiet

# Por cima do catálogo de cada um, nesta ordem: o do master no shell, que tem
# textos a menos que o do pacote, e os nossos. O common.json é o do DCommon, a
# biblioteca que os quatro repetem.
mesclar() {
    python3 -I - "$@" <<'PY'
import json, sys
destino = sys.argv[1]
pt = json.load(open(destino))
for novo in sys.argv[2:]:
    for contexto, termos in json.load(open(novo)).items():
        pt.setdefault(contexto, {}).update({t: v for t, v in termos.items() if v})
json.dump(pt, open(destino, "w"), ensure_ascii=False)
PY
}
mesclar "$DMS/translations/poexports/pt.json" "$WORK/pt.json" "$ORIGEM/shell.json"
for dir in "$DMS" "$DEST"/{greeter,files,calendar}; do
    mesclar "$dir/DCommon/translations/poexports/pt.json" "$ORIGEM/common.json"
done

chmod -R u=rwX,go=rX "$DEST"
