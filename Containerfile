# ---------------------------------------------------------------------------
# Base
#
# ghcr.io/ublue-os/base-main:45, sem a pilha NVIDIA (ver PROJECT.md §5.2).
# ---------------------------------------------------------------------------
ARG BASE_IMAGE="ghcr.io/ublue-os/base-main:45"

# ---------------------------------------------------------------------------
# Estágio de compilação: libfprint para o leitor de digital 1c7a:05d5
# (Galaxy Book6; §10.1)
#
# O libfprint do Fedora não tem SDCP no driver egismoc, e este leitor exige.
# Compila o fork com SDCP no commit testado, mais o patch da comunidade para
# este firmware, conferido por SHA-256. Só o driver egismoc: a biblioteca
# fica privada, carregada pelo fprintd apenas nas máquinas com o leitor.
#
# O sed sobe de 60 s para 120 s a espera do driver pelo dedo. Ela precisa ser
# maior que o timeout=90 do pam_fprintd na tela de bloqueio do Dux: com 60 s o
# driver desistia antes, com erro, e o Dux contava cada espera sem dedo como
# falha do leitor e o tirava da tela (§10.1).
#
# O outro sed desliga o modelo de temperatura da libfprint para este driver,
# como fazem os outros leitores match-on-chip. Ele é uma estimativa por tempo
# de uso, e não uma medida: com a tela de bloqueio mantendo o leitor ativo, em
# uns três minutos ele dava o sensor por quente, cancelava a leitura e
# recusava as seguintes, no bloqueio e no sudo. O fork ainda mostra esse erro
# com o texto do erro de integridade, por um 'break' que falta (§10.1).
#
# O build falha se uma das duas linhas mudar.
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS libfprint-builder

ARG LIBFPRINT_ETU906_COMMIT="7a1bfc4b208c2f34a0a60ebe10edf5ddfffe235b"
ARG LIBFPRINT_ETU906_PATCH_SHA256="66a572785e666c7f5969578521dafad7c9f4d6f04b191135513972ec0fcfc598"

RUN dnf -y --setopt=install_weak_deps=False install \
        meson gcc gcc-c++ git \
        glib2-devel libgusb-devel openssl-devel json-glib-devel \
        pixman-devel cairo-devel libgudev-devel systemd-devel

COPY build_files/libfprint-etu906/galaxybook6-05d5.patch /tmp/galaxybook6-05d5.patch

RUN echo "${LIBFPRINT_ETU906_PATCH_SHA256}  /tmp/galaxybook6-05d5.patch" | sha256sum -c - \
    && git init --quiet /tmp/libfprint \
    && git -C /tmp/libfprint remote add origin \
        https://github.com/azishio/libfprint-fmv-etu906axx-e.git \
    && git -C /tmp/libfprint fetch --quiet --depth=1 origin "${LIBFPRINT_ETU906_COMMIT}" \
    && git -C /tmp/libfprint checkout --quiet FETCH_HEAD \
    && cd /tmp/libfprint \
    && git apply /tmp/galaxybook6-05d5.patch \
    && sed -i 's/^#define EGISMOC_FINGER_ON_SENSOR_TIMEOUT_USEC (60 \* G_USEC_PER_SEC)$/#define EGISMOC_FINGER_ON_SENSOR_TIMEOUT_USEC (120 * G_USEC_PER_SEC)/' \
        libfprint/drivers/egismoc/egismoc.h \
    && grep -qx '#define EGISMOC_FINGER_ON_SENSOR_TIMEOUT_USEC (120 \* G_USEC_PER_SEC)' \
        libfprint/drivers/egismoc/egismoc.h \
    && sed -i 's/^  dev_class->temp_hot_seconds = 0;$/  dev_class->temp_hot_seconds = -1;/' \
        libfprint/drivers/egismoc/egismoc.c \
    && grep -qx '  dev_class->temp_hot_seconds = -1;' libfprint/drivers/egismoc/egismoc.c \
    && meson setup build --prefix=/usr --buildtype=release \
        -Ddrivers=egismoc -Dintrospection=false -Ddoc=false \
        -Dudev_rules=disabled -Dudev_hwdb=disabled \
    && meson compile -C build \
    && meson test -C build --print-errorlogs \
    && install -D -m 0755 build/libfprint/libfprint-2.so.2.0.0 \
        /tmp/libfprint-root/usr/lib64/libfprint-etu906/libfprint-2.so.2.0.0 \
    && ln -s libfprint-2.so.2.0.0 /tmp/libfprint-root/usr/lib64/libfprint-etu906/libfprint-2.so.2 \
    && install -D -m 0644 COPYING /tmp/libfprint-root/usr/share/licenses/libfprint-etu906/COPYING \
    && install -D -m 0644 /tmp/galaxybook6-05d5.patch \
        /tmp/libfprint-root/usr/share/licenses/libfprint-etu906/galaxybook6-05d5.patch \
    && printf 'https://github.com/azishio/libfprint-fmv-etu906axx-e\ncommit %s\n+ galaxybook6-05d5.patch\n' \
        "${LIBFPRINT_ETU906_COMMIT}" > /tmp/libfprint-root/usr/share/licenses/libfprint-etu906/SOURCE

# ---------------------------------------------------------------------------
# Estágio de compilação: câmera do Galaxy Book6 (sensor SC200PC no IPU7; §10.2)
#
# O driver do sensor da comunidade, no commit testado, e o ipu-bridge do kernel
# com o sensor acrescentado, compilados contra o kernel da imagem e assinados
# com a chave de módulos do Arkmos, que chega como secret do build. Sem a
# chave, o estágio não entrega nada (ver o script).
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS camera-builder

ARG SC200PC_COMMIT="bf3cc93b86b628ca13144ab7df8773564adb4036"

COPY files/usr/share/arkmos/mok/arkmos-mok.der /tmp/arkmos-mok.der
COPY build_files/build-camera-sc200pc.sh /tmp/build-camera-sc200pc.sh
RUN --mount=type=secret,id=arkmos_mok_key \
    SC200PC_COMMIT="${SC200PC_COMMIT}" bash /tmp/build-camera-sc200pc.sh

FROM ${BASE_IMAGE}

# Onde as imagens são publicadas, para a política de assinatura. Em
# minúsculas: o GHCR exige.
ARG ARKMOS_REGISTRY="ghcr.io/alexrogaleski"

# ---------------------------------------------------------------------------
# Repositórios de terceiros: antes dos pacotes, com enabled=0, habilitados só
# no install correspondente.
# ---------------------------------------------------------------------------
COPY files/etc/yum.repos.d/ /etc/yum.repos.d/

# ---------------------------------------------------------------------------
# Pacotes (o porquê de cada um: §10, §14, §25, §26.1)
#
# A base já entrega podman, distrobox, NetworkManager, pipewire, bluez, just,
# wl-clipboard e os portais GTK. Os portais seguem listados de propósito:
# o niri depende deles, e a base vem sendo podada.
#
# 'gnome-keyring-pam': o PAM do greetd o referencia com '-', que ignora em
# silêncio o módulo ausente — sem o pacote, o chaveiro não destrava no login.
#
# O kmscon sai (§12.3): no Fedora 45 ele assume os consoles de texto e disputa
# a vt1 com o assistente do primeiro boot, o greetd e o login de recuperação.
#
# 'postgresql' e 'mariadb' são só os clientes (psql e pg_dump; mariadb e
# mariadb-dump, que também falam com MySQL); os servidores são outros pacotes
# e ficam em container (§19). O 'fastfetch' vem da base e segue listado pelo
# mesmo motivo dos portais. O 'git-delta' é o pager do git, ligado no
# /etc/gitconfig.
#
# O papel de parede da versão tem o número do Fedora no nome do pacote, que
# por isso sai do 'rpm -E %fedora'.
# ---------------------------------------------------------------------------
RUN dnf -y --setopt=install_weak_deps=False install \
        git \
        gh \
        wget \
        zsh \
        zsh-autosuggestions \
        zsh-syntax-highlighting \
        python3-pip \
        python3-devel \
        gcc \
        gcc-c++ \
        glibc-devel \
        make \
        cmake \
        clang \
        ninja-build \
        gtk3-devel \
        xz-devel \
        glibc-langpack-pt \
        fuse-libs \
        openssh-clients \
        tuned \
        tuned-ppd \
        niri \
        xwayland-satellite \
        foot \
        xdg-desktop-portal \
        xdg-desktop-portal-gtk \
        xdg-desktop-portal-gnome \
        gnome-keyring \
        gnome-keyring-pam \
        brightnessctl \
        playerctl \
        cliphist \
        jetbrains-mono-fonts \
        google-noto-emoji-fonts \
        google-carlito-fonts \
        google-crosextra-caladea-fonts \
        papirus-icon-theme \
        papirus-icon-theme-dark \
        yaru-icon-theme \
        adw-gtk3-theme \
        neovim \
        tmux \
        git-delta \
        postgresql \
        mariadb \
        fastfetch \
        cava \
        eza \
        bat \
        fd-find \
        fzf \
        ripgrep \
        zoxide \
        btop \
        fedora-workstation-backgrounds \
        "f$(rpm -E %fedora)-backgrounds-base" \
    && dnf -y remove htop kmscon \
    && dnf clean all

# Ambiente de terminal: só o que o Fedora não empacota (starship, lazygit,
# lazydocker, Nerd Font, cursores, plugins do Neovim), com versão e checksum
# ou commit fixados. Os scripts são removidos na mesma camada.
COPY build_files/ /tmp/build_files/
RUN /tmp/build_files/install-upstream-bins.sh \
    && /tmp/build_files/install-nerd-font.sh \
    && /tmp/build_files/install-cursor.sh \
    && /tmp/build_files/install-nvim-plugins.sh \
    && rm -rf /tmp/build_files

# Ícones Papirus-Dark com pastas em violeta (§26.1). O script falha o build
# se a troca não pegar.
COPY build_files/papirus-folders.sh /tmp/papirus-folders.sh
RUN bash /tmp/papirus-folders.sh violet && rm -f /tmp/papirus-folders.sh

# Outras cores de pasta como temas Papirus-Dark-<cor>, para escolher na
# central do Dux (§26.1). Depois do papirus-folders.sh, que ele usa de base.
COPY build_files/papirus-variants.sh /tmp/papirus-variants.sh
RUN bash /tmp/papirus-variants.sh blue grey bluegrey teal magenta pink indigo \
    && rm -f /tmp/papirus-variants.sh

# Login: greetd + greetd-selinux (a política; sem ela o SELinux barra). Antes
# do Dux, para o pacote do greeter já achar o PAM dele.
RUN dnf -y --setopt=install_weak_deps=False install \
        greetd \
        greetd-selinux \
        tuigreet \
    && dnf clean all

# Dux, o shell do desktop, com o gerenciador de arquivos, a agenda e a tela de
# login (§8.2). Do COPR do projeto, com a versão fixada: a tradução depende
# dela. Ele mesmo é o agente polkit. O pacote do greeter guarda uma cópia do
# config.toml, que não serve aqui.
#
# O qt6-qtimageformats é o WebP do papel de parede; ffmpegthumbnailer e
# poppler-utils, as miniaturas do Dux Files.
RUN dnf -y --setopt=install_weak_deps=False \
        --enablerepo=duxlabs-dms --enablerepo=duxlabs-dux-repo install \
        dms-2.1.2 \
        dms-cli-2.1.2 \
        dux-greeter-2.1.2 \
        dux-files-2.1.2 \
        dux-calendar-2.1.2 \
        dux-search-2.1.1 \
        quickshell-0.3.2 \
        matugen-4.2.0 \
        qt6-qtmultimedia \
        qt6-qtimageformats \
        ffmpegthumbnailer \
        poppler-utils \
    && rm -f /etc/greetd/config.toml.backup-* \
    && dnf clean all

# A Google Sans Flex, fonte do Dux, para o resto do sistema: o pacote a deixa
# onde só o shell enxerga.
RUN mkdir -p /usr/share/fonts/google-sans-flex \
    && cp /usr/share/quickshell/dms/DCommon/assets/fonts/google-sans-flex/* \
        /usr/share/fonts/google-sans-flex/ \
    && fc-cache -s

# O Dux em português: ver o script.
COPY build_files/dux-i18n/ /tmp/dux/dux-i18n/
COPY build_files/install-dux-i18n.sh /tmp/dux/
RUN bash /tmp/dux/install-dux-i18n.sh && rm -rf /tmp/dux

# O estado do greeter com o rótulo que o pacote declara: sem ele, o SELinux
# impede a tela de login de gravar.
RUN matchpathcon -n /var/cache/dms-greeter/settings.json | grep -q ':cache_home_t:'

# VS Code na imagem, não em Flatpak: o terminal dele precisa do docker do
# host para o Laravel Sail (§17.1).
RUN dnf -y --setopt=install_weak_deps=False --enablerepo=code install \
        code \
    && dnf clean all

# Arquivos: o que o Dux Files usa do sistema — pendrive, MTP, SMB, lixeira
# (§25.1).
RUN dnf -y --setopt=install_weak_deps=False install \
        xdg-user-dirs \
        gnome-disk-utility \
        gvfs-mtp \
        gvfs-smb \
        gvfs-fuse \
        papers-thumbnailer \
    && dnf clean all

# Impressão: o assistente e o cups-pk-helper, que o deixa cadastrar
# impressora sem root (§25.2). O sed afasta o botão Desbloquear da borda da
# janela sem CSD; é conferido, e o build falha se o pacote mudar a linha.
RUN dnf -y --setopt=install_weak_deps=False install \
        system-config-printer \
        cups-pk-helper \
    && dnf clean all \
    && sed -i 's/^\( *\)self\.hboxMenuBar\.pack_start (self\.unlock_button, False, False, 12)$/&\n\1self.unlock_button.set_margin_top (6)\n\1self.unlock_button.set_margin_bottom (6)/' \
        /usr/share/system-config-printer/system-config-printer.py \
    && test "$(grep -c '^ *self\.unlock_button\.set_margin_\(top\|bottom\) (6)$' \
        /usr/share/system-config-printer/system-config-printer.py)" = 2 \
    && python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' \
        /usr/share/system-config-printer/system-config-printer.py

# Rede e sessão (§10, §22, §8.4): nm-connection-editor e nmtui (o
# que o painel do Dux não configura, como o MAC por rede), gcr (agente
# SSH), xdg-terminal-exec (sem ele o GLib não acha o foot para abrir programas
# de terminal), e para monitores wl-mirror, wdisplays e zenity (a janela do
# arkmos-display).
RUN dnf -y --setopt=install_weak_deps=False install \
        nm-connection-editor \
        NetworkManager-tui \
        gcr \
        xdg-terminal-exec \
        wl-mirror \
        wdisplays \
        zenity \
    && dnf clean all

# QEMU para as receitas 'just run-vm' e 'just run-iso' (§29, §30): UEFI pelo
# edk2-ovmf, e a janela GTK com virtio-vga-gl listada módulo a módulo, porque
# sem dependências fracas o qemu-kvm pode não trazê-los. Sem libvirt nem
# virt-manager. O '7zip' é o 7z que o 'just iso' usa para conferir a ISO: já
# vem da base, e segue listado porque ela vem sendo podada. O emulador do
# Android Studio não usa nada daqui: traz o próprio QEMU e só precisa do
# /dev/kvm (§17).
RUN dnf -y --setopt=install_weak_deps=False install \
        qemu-kvm \
        qemu-ui-gtk \
        qemu-ui-opengl \
        qemu-device-display-virtio-vga-gl \
        edk2-ovmf \
        7zip \
    && dnf clean all

# Lista de variáveis no import-environment do niri-session (§27.4). O script
# falha de propósito quando o pacote vier corrigido, e aí o remendo sai.
COPY build_files/patch-niri-session.sh /tmp/patch-niri-session.sh
RUN bash /tmp/patch-niri-session.sh && rm -f /tmp/patch-niri-session.sh

# Leitor de digital (§10.1): fprintd e o módulo PAM do Fedora, e a libfprint
# privada do leitor 1c7a:05d5, que o fprintd só carrega onde ele existe (a
# regra de udev e o drop-in estão em files/). O sudo aceita a digital antes
# da senha. A tela de bloqueio do Dux tem pilha PAM própria para a digital, e
# o login pela digital é opção do Dux (Configurações → Greeter), desligada:
# o chaveiro só destrava com a senha.
RUN dnf -y --setopt=install_weak_deps=False install \
        fprintd \
        fprintd-pam \
    && dnf clean all

COPY --from=libfprint-builder /tmp/libfprint-root/ /

RUN sed -i '1a auth       sufficient   pam_fprintd.so max-tries=3 timeout=15' /etc/pam.d/sudo \
    && test "$(sed -n 2p /etc/pam.d/sudo)" = 'auth       sufficient   pam_fprintd.so max-tries=3 timeout=15' \
    && test "$(grep -c pam_fprintd /etc/pam.d/sudo)" = 1

# Câmera do Galaxy Book6 (§10.2): o driver do sensor e o ipu-bridge com ele, em
# updates/, que o depmod prefere ao diretório do kernel. Os módulos são
# assinados com a chave do Arkmos; o certificado vai em
# /usr/share/arkmos/mok/, para o 'ujust arkmos-enroll-module-key'.
COPY --from=camera-builder /tmp/camera-root/ /
RUN kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core)" \
    && depmod -a "$kver" \
    && if [ -e "/usr/lib/modules/$kver/updates/sc200pc.ko" ]; then \
           modinfo -k "$kver" -n ipu_bridge | grep -q '/updates/ipu-bridge.ko$'; \
       fi

# Docker CE de verdade, não podman-docker (§15). O grupo docker vem de
# /usr/lib/sysusers.d/arkmos-docker.conf, com GID dinâmico.
RUN dnf -y --setopt=install_weak_deps=False --enablerepo=docker-ce-stable install \
        docker-ce \
        docker-ce-cli \
        containerd.io \
        docker-buildx-plugin \
        docker-compose-plugin \
    && dnf clean all

# ---------------------------------------------------------------------------
# Configuração do Arkmos
#
# DEPOIS dos pacotes: antes, o RPM gravaria a versão dele como .rpmnew. Nada
# em /usr/local nem /opt, que apontam para /var (§3.4).
# ---------------------------------------------------------------------------
COPY files/ /

# Localização na imagem (§11). Não usar localectl/timedatectl na máquina:
# congela os arquivos contra atualizações da imagem.
RUN ln -sf ../usr/share/zoneinfo/America/Sao_Paulo /etc/localtime

# zsh: a config do Arkmos entra pelo /etc/zshrc, antes do ~/.zshrc da conta
# (§13.1). Acrescentada ao arquivo do Fedora, em vez de substituí-lo.
RUN printf '\n%s\n%s\n' \
        '# Arkmos: configuração do zsh da imagem, antes do ~/.zshrc da conta.' \
        '[[ -r /usr/share/arkmos/zsh/arkmos.zsh ]] && source /usr/share/arkmos/zsh/arkmos.zsh' \
        >> /etc/zshrc \
    && grep -qx '.*source /usr/share/arkmos/zsh/arkmos.zsh' /etc/zshrc

# Tira do menu as entradas que não servem (§25). O build falha se um pacote
# renomear o arquivo.
RUN for f in foot-server footclient; do \
        sed -i '/^\[Desktop Entry\]$/a NoDisplay=true' "/usr/share/applications/$f.desktop" \
        && grep -qx 'NoDisplay=true' "/usr/share/applications/$f.desktop" \
        || exit 1; \
    done \
    && sed -i '/^Name=Files$/a Name[pt_BR]=Arquivos\nComment[pt_BR]=Gerenciador de arquivos' \
        /usr/share/applications/dev.duxlabs.files.desktop \
    && sed -i '/^Name=Dux Calendar$/a Name[pt_BR]=Agenda\nComment[pt_BR]=Eventos, lembretes e agendas do Google' \
        /usr/share/applications/dev.duxlabs.calendar.desktop \
    && desktop-file-validate /usr/share/applications/arkmos-network-connections.desktop \
        /usr/share/applications/arkmos-display.desktop

# Menu do ujust sem as receitas que não se aplicam aqui (§31.2).
COPY build_files/trim-ujust.sh /tmp/trim-ujust.sh
RUN bash /tmp/trim-ujust.sh && rm -f /tmp/trim-ujust.sh

# Compila o banco do dconf; sem isto, os arquivos de local.d não têm efeito.
RUN dconf update

# Verificação de assinatura da própria imagem (§28.3), só com a chave pública
# em files/etc/pki/containers/arkmos.pub. A entrada é INSERIDA na política da
# base, e cobre o repositório do Arkmos, não o namespace da conta.
RUN if [ -f /etc/pki/containers/arkmos.pub ]; then \
        python3 -c 'import json, sys; \
p = "/etc/containers/policy.json"; \
d = json.load(open(p)); \
regra = [{"type": "sigstoreSigned", "keyPath": "/etc/pki/containers/arkmos.pub", "signedIdentity": {"type": "matchRepository"}}]; \
d["transports"]["docker"][f"{sys.argv[1]}/arkmos"] = regra; \
json.dump(d, open(p, "w"), indent=4)' "$ARKMOS_REGISTRY" \
        && echo "verificação de assinatura ativada para $ARKMOS_REGISTRY/arkmos"; \
    else \
        echo "sem chave pública: a imagem não verificará a própria assinatura"; \
        rm -f /etc/containers/registries.d/arkmos.yaml; \
    fi

# Serviços (§7, §22): sshd desligado (o 10-arkmos.preset impede que o preset
# do Fedora o religue no primeiro boot), firewall na zona FedoraWorkstation,
# agente SSH do gcr e Dux (§8.2) para todo usuário, e grub-boot-success
# mascarada — ela escreveria no /boot, que aqui é somente leitura. O getty@
# volta a ser o autovt@, papel que o preset do Fedora deu ao kmscon.
RUN chmod 0755 /usr/libexec/arkmos-firstboot /usr/libexec/arkmos-greeter \
                /usr/bin/arkmos-diag /usr/bin/arkmos-display /usr/bin/arkmos-webapp \
    && systemctl enable arkmos-firstboot.service \
    && systemctl enable arkmos-flatpak-preinstall.service \
    && systemctl enable arkmos-numlock.service \
    && systemctl enable getty@.service \
    && systemctl disable sshd.service \
    && systemctl --global enable gcr-ssh-agent.socket \
    && systemctl --global enable dms.service dcal.service \
    && systemctl --global add-wants graphical-session.target dsearch.service \
    && firewall-offline-cmd --set-default-zone=FedoraWorkstation \
    && systemctl enable docker.service \
    && systemctl enable greetd.service \
    && systemctl --global mask grub-boot-success.timer grub-boot-success.service

# Splash de boot e wallpaper padrão, gerados no build (§27.2). Depois do
# COPY files/, que traz o tema do Plymouth.
COPY build_files/render-artwork.sh /tmp/render-artwork.sh
RUN bash /tmp/render-artwork.sh && rm -f /tmp/render-artwork.sh

# Initramfs regerado, porque o tema do Plymouth só vale lá dentro (§27.2).
# Mesmos argumentos da base (lsinitrd). O kernel é o do pacote kernel-core, e
# não o único diretório em /usr/lib/modules: a base já veio com um diretório
# de módulos a mais, sem vmlinuz (§27.2). O /var/roothome existe só durante o
# dracut, que sem ele não instala o /root no initramfs.
#
# O FONTCONFIG_FILE vale só para o dracut. No initramfs o Plymouth escreve com
# o label-freetype, que ignora a família do Font/TitleFont: vê só "Mono" e o
# tamanho, e usa o arquivo que o plymouth-populate-initrd achou para
# "fc-match monospace" — a Noto Sans Mono do sistema. A regra aponta esse
# monospace para a JetBrains Mono Light sem mudar o padrão do sistema (§27.2).
RUN printf '%s\n' '<?xml version="1.0"?>' '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">' \
        '<fontconfig><include>/etc/fonts/fonts.conf</include>' \
        '<match target="pattern"><test name="family"><string>monospace</string></test>' \
        '<edit name="family" mode="prepend" binding="strong"><string>JetBrains Mono</string></edit>' \
        '<edit name="weight" mode="assign" binding="strong"><const>light</const></edit></match>' \
        '</fontconfig>' > /tmp/fonts-plymouth.conf \
    && f="$(FONTCONFIG_FILE=/tmp/fonts-plymouth.conf fc-match -f '%{file}' monospace)" \
    && case "$f" in */JetBrainsMono-Light.*) ;; *) echo "monospace do Plymouth é $f"; exit 1 ;; esac
RUN kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core)"; \
    [ "$(printf '%s\n' "$kver" | wc -l)" -eq 1 ] && [ -e "/usr/lib/modules/$kver/vmlinuz" ] \
        || { echo "esperado um único kernel-core com vmlinuz: $kver"; exit 1; }; \
    for d in /usr/lib/modules/*; do \
        [ "${d##*/}" = "$kver" ] || echo "aviso: /usr/lib/modules/${d##*/} não é do kernel instalado"; \
    done; \
    criado=; [ -d /var/roothome ] || { mkdir -m 0700 /var/roothome; criado=1; }; \
    DRACUT_NO_XATTR=1 FONTCONFIG_FILE=/tmp/fonts-plymouth.conf dracut --no-hostonly --kver "$kver" --reproducible \
        --add ostree -f "/usr/lib/modules/$kver/initramfs.img" || exit 1; \
    [ -z "$criado" ] || rmdir /var/roothome; \
    rm -f /tmp/fonts-plymouth.conf

# /var só é populado na primeira instalação: cache e log do build ficariam
# congelados. Caminhos um a um porque /run/secrets e /run/systemd estão
# montados durante o build.
RUN rm -rf /var/cache/libdnf5 /var/cache/dnf /var/lib/dnf \
           /var/lib/tuned /var/log/tuned \
           /run/dnf /run/tuned /run/selinux-policy /tmp/* \
    && find /var/log -type f -delete \
    && rm -f /var/cache/ldconfig/aux-cache

# Metadados. Os ARGs voláteis ficam aqui, e não no topo, para um commit novo
# não invalidar o cache das camadas de pacotes (§29).
ARG ARKMOS_VERSION="dev"
ARG ARKMOS_COMMIT="unknown"

LABEL org.opencontainers.image.title="Arkmos"
LABEL org.opencontainers.image.description="Estação de trabalho pessoal baseada em Fedora bootc"
LABEL org.opencontainers.image.source="https://github.com/AlexRogaleski/arkmos"
LABEL org.opencontainers.image.version="${ARKMOS_VERSION}"
LABEL org.opencontainers.image.revision="${ARKMOS_COMMIT}"

# Nome do sistema: é do PRETTY_NAME que saem o título da entrada de boot e o
# que hostnamectl e fastfetch mostram. O ID continua 'fedora' — dnf, distrobox
# e os scripts do Universal Blue o usam para saber onde estão (§27.5).
RUN sed -i \
        -e 's|^NAME=.*|NAME="Arkmos"|' \
        -e "s|^VERSION=.*|VERSION=\"${ARKMOS_VERSION}\"|" \
        -e "s|^PRETTY_NAME=.*|PRETTY_NAME=\"Arkmos ${ARKMOS_VERSION}\"|" \
        -e "s|^OSTREE_VERSION=.*|OSTREE_VERSION='${ARKMOS_VERSION}'|" \
        -e 's|^DEFAULT_HOSTNAME=.*|DEFAULT_HOSTNAME="arkmos"|' \
        -e 's|^HOME_URL=.*|HOME_URL="https://github.com/AlexRogaleski/arkmos"|' \
        -e 's|^BUG_REPORT_URL=.*|BUG_REPORT_URL="https://github.com/AlexRogaleski/arkmos/issues"|' \
        /usr/lib/os-release \
    && grep -qx "PRETTY_NAME=\"Arkmos ${ARKMOS_VERSION}\"" /usr/lib/os-release \
    && grep -qx 'ID=fedora' /usr/lib/os-release

# Pega erros de /var, /opt e layout de kernel em tempo de build.
RUN ["bootc", "container", "lint"]
