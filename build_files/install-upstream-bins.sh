#!/usr/bin/env bash
#
# Instala em /usr/bin os binários que o Fedora não empacota.
#
# Cada entrada fixa versão E checksum. Baixar de release upstream direto para
# /usr/bin sem verificar o conteúdo seria confiar em qualquer coisa que
# estivesse naquela URL no momento do build — inclusive numa conta de release
# comprometida.
#
# Para atualizar: trocar a versão e o sha256 correspondente. Os checksums
# oficiais estão publicados junto de cada release:
#
#   starship     <tag>/starship-x86_64-unknown-linux-musl.tar.gz.sha256
#   lazygit      <tag>/checksums.txt
#   lazydocker   <tag>/checksums.txt
#   mise         <tag>/SHASUMS256.txt
#   satty        sem arquivo de checksums; o GitHub mostra o sha256 de cada
#                asset na API da release (campo 'digest')
#   yazi         idem: o 'digest' do asset na API da release

set -euo pipefail

STARSHIP_VERSION="1.26.0"
STARSHIP_SHA256="b7c232b0e8249d8e55a40beb79c5c43a7d370f3f9408bd215deb0170daeaadf3"

LAZYGIT_VERSION="0.65.0"
LAZYGIT_SHA256="44d8e7dd1484b4a66e191bd4ab25a71e8b4b3a65ab122f838e65677ef58c5506"

LAZYDOCKER_VERSION="0.25.2"
LAZYDOCKER_SHA256="0d9dbfc26068b218e7ed84b104748cadc6e3cf733c0afd35465306fb39b9523c"

MISE_VERSION="2026.9.10"
MISE_SHA256="cf6c0d4713932cf47da67f4f753348bc1ccf9a22d4d1e3c76d3c23a6187a853c"

SATTY_VERSION="0.23.0"
SATTY_SHA256="96bb0951186a86544d6815db88d89895a0f90927431b0a54dbc3d2da2785c1c2"

YAZI_VERSION="26.9.1"
YAZI_SHA256="9b9c39decccf8cb0ff53a7d637d38f8a79d93bbd0099f4ea9c619ef6bb392f5d"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fetch() {
    local url="$1" dest="$2" want="$3" got
    echo "    ${url##*/}"
    # Espera de 10s entre tentativas, e não o backoff de 1s do curl: uma
    # indisponibilidade de release do GitHub dura mais que os 8 segundos que
    # três tentativas somam (ver install-nerd-font.sh).
    curl -fsSL --retry 5 --retry-delay 10 --retry-all-errors \
        --connect-timeout 20 -o "$dest" "$url"
    got="$(sha256sum "$dest" | cut -d' ' -f1)"
    if [[ "$got" != "$want" ]]; then
        echo "ERRO: checksum de ${url##*/} não confere." >&2
        echo "  esperado: $want" >&2
        echo "  obtido:   $got" >&2
        echo "Se a versão foi atualizada de propósito, atualize o sha256." >&2
        exit 1
    fi
}

echo "==> starship ${STARSHIP_VERSION}"
fetch "https://github.com/starship/starship/releases/download/v${STARSHIP_VERSION}/starship-x86_64-unknown-linux-musl.tar.gz" \
    "$WORK/starship.tar.gz" "$STARSHIP_SHA256"
tar -xzf "$WORK/starship.tar.gz" -C /usr/bin starship

# Atenção à capitalização: o lazygit publica 'linux' e o lazydocker 'Linux' na
# mesma posição do nome do arquivo. Trocar um pelo outro dá 404 no build.
echo "==> lazygit ${LAZYGIT_VERSION}"
fetch "https://github.com/jesseduffield/lazygit/releases/download/v${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION}_linux_x86_64.tar.gz" \
    "$WORK/lazygit.tar.gz" "$LAZYGIT_SHA256"
tar -xzf "$WORK/lazygit.tar.gz" -C /usr/bin lazygit

echo "==> lazydocker ${LAZYDOCKER_VERSION}"
fetch "https://github.com/jesseduffield/lazydocker/releases/download/v${LAZYDOCKER_VERSION}/lazydocker_${LAZYDOCKER_VERSION}_Linux_x86_64.tar.gz" \
    "$WORK/lazydocker.tar.gz" "$LAZYDOCKER_SHA256"
tar -xzf "$WORK/lazydocker.tar.gz" -C /usr/bin lazydocker

# mise — gerenciador de versões de linguagens (Go, Node, Python, Ruby...).
#
# Entra na imagem porque é ferramenta de sistema; as versões de linguagem que
# ele instala ficam no $HOME, por projeto. É essa divisão que evita ter de
# reconstruir a imagem para trocar a versão de uma toolchain — e que dispensa
# container para desenvolver numa linguagem que o Fedora não empacota na
# versão desejada.
#
# Artefato gnu, e não musl: o instalador oficial do mise só escolhe o musl
# quando a libc do próprio sistema é musl — ele decide testando
# 'ldd /bin/ls | grep musl'. Numa Fedora, o caminho testado upstream é este.
#
# Único dos quatro tarballs que não traz o binário na raiz: o conteúdo vem
# todo sob 'mise/', daí o --strip-components. E o alvo é o arquivo exato, não
# 'mise/bin': o diretório carrega junto um 'mise.d' de 359 KiB que é o arquivo
# de dependências do build em Rust vazado no release, cheio de caminhos de
# /home/runner e sem uso nenhum aqui.
#
# ~127 MiB instalados, de longe o maior binário da imagem — o mise embute o
# registro de ferramentas que consulta. É o custo de não precisar de container
# para toolchain nenhuma.
echo "==> mise ${MISE_VERSION}"
fetch "https://github.com/jdx/mise/releases/download/v${MISE_VERSION}/mise-v${MISE_VERSION}-linux-x64.tar.gz" \
    "$WORK/mise.tar.gz" "$MISE_SHA256"
tar -xzf "$WORK/mise.tar.gz" -C /usr/bin --strip-components=2 mise/bin/mise

# Satty — editor de capturas de tela (§25): seta, texto, borrar, recorte e
# marcadores numerados. Recebe a imagem do 'dms screenshot'. Fora do Fedora e
# do Flathub. Usa o GTK 4 e o libadwaita da imagem. O .desktop vem com
# NoDisplay=true e 'Exec=satty -f %f': fora do menu, mas no "Abrir com".
echo "==> satty ${SATTY_VERSION}"
fetch "https://github.com/gabm/Satty/releases/download/v${SATTY_VERSION}/satty-x86_64-unknown-linux-gnu.tar.gz" \
    "$WORK/satty.tar.gz" "$SATTY_SHA256"
mkdir -p "$WORK/satty"
tar -xzf "$WORK/satty.tar.gz" -C "$WORK/satty"
install -Dm0755 "$WORK/satty/satty" /usr/bin/satty
install -Dm0644 "$WORK/satty/satty.desktop" /usr/share/applications/satty.desktop
install -Dm0644 "$WORK/satty/assets/satty.svg" /usr/share/icons/hicolor/scalable/apps/satty.svg
install -Dm0644 "$WORK/satty/man/satty.1" /usr/share/man/man1/satty.1
install -Dm0644 "$WORK/satty/LICENSE" /usr/share/licenses/satty/LICENSE

# yazi — gerenciador de arquivos no terminal, com prévia de imagem pelo sixel
# do foot. Fora do Fedora. Artefato musl, estático. É um zip, extraído pelo
# python, que a imagem já tem; o 'ya' é o gerenciador de plugins dele. O
# checksum é o campo 'digest' do asset na API da release, como o do Satty.
echo "==> yazi ${YAZI_VERSION}"
fetch "https://github.com/sxyazi/yazi/releases/download/v${YAZI_VERSION}/yazi-x86_64-unknown-linux-musl.zip" \
    "$WORK/yazi.zip" "$YAZI_SHA256"
python3 -m zipfile -e "$WORK/yazi.zip" "$WORK"
YAZI_DIR="$WORK/yazi-x86_64-unknown-linux-musl"
install -Dm0755 "$YAZI_DIR/yazi" /usr/bin/yazi
install -Dm0755 "$YAZI_DIR/ya" /usr/bin/ya
install -Dm0644 "$YAZI_DIR/completions/_yazi" /usr/share/zsh/site-functions/_yazi
install -Dm0644 "$YAZI_DIR/completions/_ya" /usr/share/zsh/site-functions/_ya
install -Dm0644 "$YAZI_DIR/LICENSE" /usr/share/licenses/yazi/LICENSE

chmod 0755 /usr/bin/starship /usr/bin/lazygit /usr/bin/lazydocker /usr/bin/mise

# Executar cada um fecha o que o checksum não cobre: um tarball da arquitetura
# errada extrai sem erro nenhum e só falha na máquina de quem instalou.
echo "==> verificando"
/usr/bin/starship --version | head -1
/usr/bin/lazygit --version | head -1
/usr/bin/lazydocker --version | head -1
/usr/bin/mise --version | head -1
/usr/bin/satty --version | head -1
/usr/bin/yazi --version | head -1
/usr/bin/ya --version | head -1
