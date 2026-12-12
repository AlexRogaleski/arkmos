#!/usr/bin/env bash
#
# Câmera do Galaxy Book6 (sensor SmartSens SC200PC, ACPI SSLC2000, no IPU7):
# compila e assina os dois módulos do driver da comunidade (PROJECT.md §10.2).
#
#   sc200pc.ko     o driver do sensor, do z4ziggy/galaxybook6-camera
#   ipu-bridge.ko  o do kernel do Fedora, com uma linha a mais: a que liga o
#                  SSLC2000
#
# Os dois vão para /usr/lib/modules/<kernel>/updates/, que o depmod procura
# antes do diretório do kernel: o ipu-bridge daqui substitui o do Fedora.
#
# Com Secure Boot, o kernel só carrega módulo assinado por chave que o firmware
# conheça. A chave privada chega como secret do build (nunca numa camada); sem
# ela, nada é instalado: um ipu-bridge sem assinatura no lugar do original
# derrubaria a câmera de qualquer notebook com IPU, e não só a deste.
#
# Saída: /tmp/camera-root, copiada para a imagem pelo Containerfile.

set -euo pipefail

COMMIT="${SC200PC_COMMIT:?}"
CERT=/tmp/arkmos-mok.der
CHAVE=/run/secrets/arkmos_mok_key
SAIDA=/tmp/camera-root
KOJI=https://kojipkgs.fedoraproject.org/packages/kernel

mkdir -p "$SAIDA"

if [ ! -s "$CHAVE" ]; then
    echo "AVISO: sem a chave de módulos (secret arkmos_mok_key): a câmera do Galaxy Book6 fica de fora." >&2
    exit 0
fi

kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core)"
[ "$(printf '%s\n' "$kver" | wc -l)" -eq 1 ] || { echo "mais de um kernel-core: $kver"; exit 1; }
versao="${kver%%-*}"                       # 7.3.8
rel="${kver#*-}"; rel="${rel%.*}"          # 300.fc45

# kernel-devel exatamente da versão do kernel da imagem. Se o espelho já não o
# tiver (saiu um kernel mais novo e a base ainda não), vem do Koji.
if ! dnf -y -q --setopt=install_weak_deps=False install "kernel-devel-$kver" gcc make openssl git cpio xz diffutils; then
    dnf -y -q --setopt=install_weak_deps=False install gcc make openssl git cpio xz diffutils \
        "$KOJI/$versao/$rel/x86_64/kernel-devel-$kver.rpm"
fi
kdir="/usr/src/kernels/$kver"

# A chave privada tem de ser a do certificado que a imagem entrega.
[ "$(openssl x509 -inform DER -in "$CERT" -noout -pubkey | sha256sum)" = \
  "$(openssl pkey -in "$CHAVE" -pubout | sha256sum)" ] \
    || { echo "a chave do secret não é a do certificado $CERT"; exit 1; }

src=/tmp/sc200pc
git init --quiet "$src"
git -C "$src" fetch --quiet --depth=1 https://github.com/z4ziggy/galaxybook6-camera.git "$COMMIT"
git -C "$src" checkout --quiet FETCH_HEAD
cd "$src"

# O ipu-bridge.c não vem no kernel-devel, e o do kernel.org não serve: o Fedora
# o modifica (sensores a mais e um cabeçalho diferente, que o driver do IPU7
# usa). Vem do pacote-fonte do kernel desta versão: o tarball, mais o patch do
# Fedora só nos dois arquivos do ipu-bridge. O cabeçalho que resulta tem de ser
# o do kernel-devel, ou a fonte não é a do kernel da imagem.
fonte=/tmp/kernel-src
mkdir -p "$fonte" && cd "$fonte"
curl -fsSL --retry 3 -o kernel.src.rpm "$KOJI/$versao/$rel/src/kernel-$versao-$rel.src.rpm"
rpm2cpio kernel.src.rpm | cpio -id --quiet './linux-*.tar.xz' './patch-*-redhat.patch'
rm -f kernel.src.rpm
tarball="$(ls linux-*.tar.xz)"; raiz="${tarball%.tar.xz}"
tar -xf "$tarball" "$raiz/drivers/media/pci/intel/ipu-bridge.c" "$raiz/include/media/ipu-bridge.h"
git -C "$raiz" apply -p1 --include='*ipu-bridge.[ch]' "$fonte"/patch-*-redhat.patch
cmp "$raiz/include/media/ipu-bridge.h" "$kdir/include/media/ipu-bridge.h" \
    || { echo "o ipu-bridge.h do pacote-fonte não é o do kernel-devel $kver"; exit 1; }
cd "$src"

ipu="$fonte/$raiz/drivers/media/pci/intel/ipu-bridge.c"
if grep -q '"SSLC2000"' "$ipu"; then
    echo "o ipu-bridge do kernel $kver já conhece o SSLC2000: o substituto pode sair (PROJECT.md §10.2)"
    cp "$ipu" ipu-bridge.c
else
    sed 's|\(ipu_supported_sensors\[\] = {\)|\1\n\t/* SmartSens SC200PC (Samsung Galaxy Book6) */\n\tIPU_SENSOR_CONFIG("SSLC2000", 1, 390000000),|' \
        "$ipu" > ipu-bridge.c
    [ "$(diff "$ipu" ipu-bridge.c | grep -c '^>')" -eq 2 ] \
        || { echo "o sed não acrescentou o SSLC2000 ao ipu-bridge.c"; exit 1; }
fi

make -C "$kdir" M="$src" modules

# Os sensores que cada módulo conhece têm de ser os mesmos, fora o SSLC2000.
ids() { grep -aoE '\b[A-Z]{4}[0-9A-F]{4}\b' | sort -u; }
fedora_ko="$(find "/usr/lib/modules/$kver/kernel" -name 'ipu-bridge.ko*')"
diferenca="$(diff <(xz -dcf "$fedora_ko" | ids) <(ids < ipu-bridge.ko) | grep '^[<>]' || true)"
[ "$diferenca" = "> SSLC2000" ] || [ -z "$diferenca" ] \
    || { echo "o ipu-bridge compilado difere do do Fedora além do SSLC2000:"; echo "$diferenca"; exit 1; }

for m in sc200pc ipu-bridge; do
    [ "$(modinfo -F vermagic "$m.ko" | cut -d' ' -f1)" = "$kver" ] || { echo "$m.ko não é do kernel $kver"; exit 1; }
    "$kdir/scripts/sign-file" sha256 "$CHAVE" "$CERT" "$m.ko"
    [ "$(modinfo -F signer "$m.ko")" = "Arkmos kernel module signing" ] || { echo "$m.ko sem assinatura"; exit 1; }
    install -D -m 0644 "$m.ko" "$SAIDA/usr/lib/modules/$kver/updates/$m.ko"
done

install -D -m 0644 libcamera/sc200pc.yaml "$SAIDA/usr/share/libcamera/ipa/simple/sc200pc.yaml"
lic="$SAIDA/usr/share/licenses/galaxybook6-camera"
install -D -m 0644 LICENSE "$lic/LICENSE"
printf 'https://github.com/z4ziggy/galaxybook6-camera\ncommit %s\nipu-bridge.c: kernel-%s-%s.src.rpm (Fedora), + SSLC2000\n' \
    "$COMMIT" "$versao" "$rel" > "$lic/SOURCE"
