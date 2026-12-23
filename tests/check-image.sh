#!/usr/bin/env bash
#
# Verificações da imagem do Arkmos: ./tests/check-image.sh localhost/arkmos:dev
#
# Usado pelo 'just check' e pelo CI (§28.1). Entra aqui o erro que a imagem
# consegue esconder: constrói, passa no lint e só falha no boot da máquina.

# SC2016: o código vai para DENTRO do container, em aspas simples, de propósito.
# SC2329 (shellcheck 0.11) e SC2317 (0.9, o do runner): as funções de
# verificação são chamadas indiretamente, pelo 'check'.
# shellcheck disable=SC2016,SC2329,SC2317

set -uo pipefail

IMAGE="${1:-localhost/arkmos:dev}"
FAILED=0

run() { podman run --rm "$IMAGE" "$@"; }

# Lê um arquivo da camada da imagem, sem os bind-mounts que o podman injeta
# em tempo de execução (/etc/hostname, /etc/resolv.conf, /etc/hosts).
image_file_matches() {
    local path="$1" expected="$2" cid content rc=0
    cid="$(podman create "$IMAGE" true)" || return 1
    content="$(podman cp "$cid:$path" - 2>/dev/null | tar -xO 2>/dev/null)" || rc=1
    podman rm "$cid" >/dev/null 2>&1
    [[ "$rc" -eq 0 ]] || {
        echo "$path nao existe na imagem"
        return 1
    }
    if [[ "$(tr -d '[:space:]' <<<"$content")" != "$expected" ]]; then
        echo "$path contem \"$content\", esperado \"$expected\""
        return 1
    fi
}

check() {
    local desc="$1"
    shift
    printf '  %-52s' "$desc"
    local out
    if out="$("$@" 2>&1)"; then
        echo "ok"
    else
        echo "FALHOU"
        # shellcheck disable=SC2001  # indentar cada linha é trabalho de sed
        [[ -n "$out" ]] && sed 's/^/      /' <<<"$out"
        FAILED=1
    fi
}

# O assistente roda de verdade, com as respostas no stdin: um erro nele só
# apareceria com a máquina instalada e sem conta para entrar.
firstboot_e2e() {
    printf 'arkteste\nTeste Arkmos\nsenha-de-teste-longa\nsenha-de-teste-longa\n' |
        podman run --rm -i "$IMAGE" bash -c '
            bash /usr/libexec/arkmos-firstboot >/dev/null 2>&1

            id arkteste >/dev/null 2>&1 \
                || { echo "a conta não foi criada"; exit 1; }
            [ "$(id -u arkteste)" = 1000 ] \
                || { echo "UID é $(id -u arkteste), esperado 1000"; exit 1; }
            [ "$(getent passwd arkteste | cut -d: -f7)" = /usr/bin/zsh ] \
                || { echo "shell não é o zsh"; exit 1; }
            id -nG arkteste | grep -qw wheel \
                || { echo "não entrou no grupo wheel"; exit 1; }
            id -nG arkteste | grep -qw docker \
                || { echo "não entrou no grupo docker"; exit 1; }
            [ "$(passwd -S arkteste | awk "{print \$2}")" = P ] \
                || { echo "a senha não ficou definida"; exit 1; }
            test -f /var/lib/arkmos/initialized \
                || { echo "não gravou a marca de inicializado"; exit 1; }

            # O skel só é copiado por useradd --create-home: sem a flag,
            # os defaults somem sem erro.
            test -s /var/home/arkteste/.config/Code/User/settings.json \
                || { echo "o /etc/skel não foi copiado para o home"; exit 1; }
            test -s /var/home/arkteste/.config/dms/settings.json \
                || { echo "os padrões do Dux não chegaram ao home"; exit 1; }
        '
}

# Rebase de outro Fedora Atomic, com a conta já existente: o assistente sai
# sozinho e calado, e dá o grupo docker só a quem está no wheel (§12.1).
firstboot_rebase() {
    podman run --rm "$IMAGE" bash -c '
        useradd -u 1000 -m -G wheel ana >/dev/null 2>&1
        echo "ana:senha-de-teste-longa" | chpasswd
        useradd -u 1001 -m beto >/dev/null 2>&1
        echo "beto:senha-de-teste-longa" | chpasswd

        saida=$(timeout 10 bash /usr/libexec/arkmos-firstboot </dev/null 2>&1) \
            || { echo "o assistente não terminou sozinho: $saida"; exit 1; }
        [ -z "$saida" ] \
            || { echo "escreveu no console: $saida"; exit 1; }
        test -f /var/lib/arkmos/initialized \
            || { echo "não gravou a marca de inicializado"; exit 1; }
        id -nG ana | grep -qw docker \
            || { echo "a conta administradora não entrou no grupo docker"; exit 1; }
        if id -nG beto | grep -qw docker; then
            echo "uma conta fora do wheel ganhou o grupo docker"; exit 1
        fi
        [ "$(passwd -S ana | awk "{print \$2}")" = P ] \
            || { echo "a senha da conta existente mudou de estado"; exit 1; }
    '
}

echo "Verificando ${IMAGE}"
echo

# --- Estrutura da imagem ---------------------------------------------------

check "bootc container lint" run bootc container lint

# Sintaxe e ordenação das units do Arkmos, inclusive o drop-in do greetd.
check "systemd-analyze verify (units do Arkmos)" \
    run systemd-analyze verify \
    /usr/lib/systemd/system/arkmos-firstboot.service \
    /usr/lib/systemd/system/arkmos-login-fallback.service \
    /usr/lib/systemd/system/arkmos-flatpak-preinstall.service \
    /usr/lib/systemd/system/arkmos-numlock.service \
    /usr/lib/systemd/system/arkmos-fprint-etu906.service \
    /usr/lib/systemd/system/fprintd.service \
    /usr/lib/systemd/system/greetd.service

# --- Localização -----------------------------------------------------------

check "locale pt_BR.utf8 presente" \
    run sh -c 'locale -a | grep -qx pt_BR.utf8'

check "timezone America/Sao_Paulo" \
    run sh -c 'readlink /etc/localtime | grep -q "zoneinfo/America/Sao_Paulo$"'

check "teclado ABNT2 (KEYMAP=br)" \
    run sh -c 'grep -qx "KEYMAP=br" /etc/vconsole.conf'

# Sem isto a máquina se chama "fedora". Com 'podman cp': num 'run' o podman
# monta um /etc/hostname próprio, e a verificação sempre passaria.
check "hostname declarado na imagem" image_file_matches /etc/hostname arkmos

# --- Login -----------------------------------------------------------------

# A conta do greeter muda de nome entre distribuições, e errá-la não dá erro de
# configuração: o greetd falha cinco vezes, desiste e a vt1 fica preta (§8.3).
check "conta do greeter do greetd existe" \
    run sh -c '
        u=$(sed -n "s/^[[:space:]]*user[[:space:]]*=[[:space:]]*\"\([^\"]*\)\".*/\1/p" \
            /etc/greetd/config.toml | head -1)
        test -n "$u" || { echo "nao achei user= em /etc/greetd/config.toml"; exit 1; }
        getent passwd "$u" >/dev/null || { echo "a conta \"$u\" nao existe na imagem"; exit 1; }
    '

check "sessão Wayland do Niri registrada" \
    run test -s /usr/share/wayland-sessions/niri.desktop

check "niri validate" \
    run niri validate --config /etc/niri/config.kdl

# --- Primeiro boot ---------------------------------------------------------

check "assistente do primeiro boot cria a conta" firstboot_e2e
check "assistente dispensado em rebase (conta existente)" firstboot_rebase

# --- Sessão: autenticação e localização -------------------------------------

# O PAM do greetd referencia o módulo com '-', que ignora se ele faltar: sem o
# pacote -pam, o chaveiro não abre com o login e a sessão pede a senha de novo.
# Vale o de /etc, se existir; desde o Fedora 45 o pacote o entrega em /usr/lib.
check "pam_gnome_keyring presente e referenciado" \
    run sh -c 'test -e /usr/lib64/security/pam_gnome_keyring.so \
        || { echo "o módulo não está instalado (falta gnome-keyring-pam)"; exit 1; }
      pam=/etc/pam.d/greetd; [ -e "$pam" ] || pam=/usr/lib/pam.d/greetd
      grep -q pam_gnome_keyring "$pam" \
        || { echo "o PAM do greetd não referencia o módulo"; exit 1; }'

# O xdg-desktop-portal-gnome 51 puxa o oo7 (§10). Ele fica instalado, mas o
# org.freedesktop.secrets é do gnome-keyring: o oo7-daemon desligado e a
# ativação pelo D-Bus apontando para o gnome-keyring-daemon.
check "Secret Service do gnome-keyring, oo7 desligado" \
    run sh -c '[ "$(systemctl --global is-enabled oo7-daemon.service 2>/dev/null)" != enabled ] \
        || { echo "oo7-daemon habilitado"; exit 1; }
      for f in /usr/share/dbus-1/services/*.service; do
          grep -qx "Name=org.freedesktop.secrets" "$f" || continue
          grep -q "^Exec=/usr/bin/gnome-keyring-daemon" "$f" \
              || { echo "$f ativa outro Secret Service"; exit 1; }
          achou=1
      done
      [ -n "${achou:-}" ] || { echo "nada ativa o org.freedesktop.secrets"; exit 1; }'

# O agente é o do Dux; um segundo disputaria o registro e um dos dois falharia.
check "um só agente polkit" \
    run sh -c '! rpm -q mate-polkit >/dev/null 2>&1 || { echo "o mate-polkit voltou"; exit 1; }
               ! grep -q "^spawn-at-startup.*polkit" /etc/niri/config.kdl'

# Quem troca para esta imagem já tem um /etc/passwd, que vence o dela: a conta
# da tela de login só nasce se o sysusers rodar no boot.
check "conta do greeter criada também em máquina já instalada" \
    run sh -c 'grep -qx "ConditionNeedsUpdate=" /usr/lib/systemd/system/systemd-sysusers.service.d/50-arkmos.conf \
        || { echo "o sysusers não roda a cada boot"; exit 1; }
      userdel greeter 2>/dev/null; ! getent passwd greeter >/dev/null || { echo "teste inválido"; exit 1; }
      systemd-sysusers >/dev/null 2>&1; getent passwd greeter >/dev/null \
        || { echo "o sysusers não cria a conta greeter"; exit 1; }'

# --- Leitor de digital (§10.1) ----------------------------------------------

# A libfprint privada precisa ser a do fork, com o ID do Galaxy Book6 e o
# patch do firmware; a do sistema não pode ter sido trocada por ela.
check "libfprint do leitor 1c7a:05d5 privada e com o patch" \
    run python3 -c '
import struct, sys
d = open("/usr/lib64/libfprint-etu906/libfprint-2.so.2", "rb").read()
if d.count(struct.pack("<II", 0x05d5, 0x1c7a)) != 1: sys.exit("sem o ID 1c7a:05d5")
if b"Ignoring firmware log message" not in d: sys.exit("sem o patch do firmware ETU906")
if b"LIBFPRINT_SDCP_EXPIRED_MODEL_SHA256" not in d: sys.exit("sem o SDCP do fork")
s = open("/usr/lib64/libfprint-2.so.2", "rb").read()
if b"Ignoring firmware log message" in s: sys.exit("a libfprint do sistema foi substituída")
'

# O SELinux nega ao fprintd_t ler o que não for lib_t, e o loader cai em
# silêncio na libfprint do sistema: o leitor some sem erro nenhum.
check "libfprint privada com o rótulo lib_t" \
    run sh -c 'for f in /usr/lib64/libfprint-etu906 /usr/lib64/libfprint-etu906/libfprint-2.so.2.0.0; do
        matchpathcon -n "$f" | grep -q ":lib_t:" || { echo "$f não é lib_t"; exit 1; }
    done'

# A cadeia: udev acha o leitor, a unit cria o link em /run e o drop-in do
# fprintd o lê. O ambiente aponta para a libfprint e fixa o hash do certificado.
check "fprintd liga a libfprint privada com o leitor" \
    run sh -c 'rpm -q fprintd fprintd-pam >/dev/null || { echo "falta fprintd ou fprintd-pam"; exit 1; }
      grep -q "ATTR{idProduct}==\"05d5\"" /usr/lib/udev/rules.d/70-arkmos-fprint-etu906.rules \
        && grep -q "SYSTEMD_WANTS}+=\"arkmos-fprint-etu906.service\"" /usr/lib/udev/rules.d/70-arkmos-fprint-etu906.rules \
        || { echo "a regra de udev não pede a unit"; exit 1; }
      grep -q "/run/arkmos-fprintd-etu906.env" /usr/lib/systemd/system/arkmos-fprint-etu906.service \
        || { echo "a unit não cria o link do ambiente"; exit 1; }
      systemctl cat fprintd.service | grep -qx "EnvironmentFile=-/run/arkmos-fprintd-etu906.env" \
        || { echo "o drop-in do fprintd não está ativo"; exit 1; }
      env -i sh -c "set -a; . /usr/share/arkmos/fprintd-etu906.env; ldd /usr/libexec/fprintd" \
        | grep -q "libfprint-2.so.2 => /usr/lib64/libfprint-etu906/" \
        || { echo "com o ambiente, o fprintd não carrega a libfprint privada"; exit 1; }
      grep -qx "LIBFPRINT_SDCP_EXPIRED_MODEL_SHA256=6af78bfe06cb6ab4ed18eac6d19c4b7d960663052d40fb2541dfba3a575591bb" \
        /usr/share/arkmos/fprintd-etu906.env || { echo "hash do certificado ausente ou diferente"; exit 1; }'

# Digital antes da senha só no sudo. O system-auth fica sem ela: o greetd o
# usa, e o login precisa da senha para o chaveiro. A digital no login é opção
# do Dux, que escreve o PAM do greetd quando ligada.
check "digital no sudo, e fora do system-auth" \
    run sh -c 'test "$(sed -n 2p /etc/pam.d/sudo)" = "auth       sufficient   pam_fprintd.so max-tries=3 timeout=15" \
        || { echo "o sudo não tem a linha do pam_fprintd"; exit 1; }
      test -e /usr/lib64/security/pam_fprintd.so || { echo "falta pam_fprintd.so"; exit 1; }
      ! grep -q pam_fprintd /etc/authselect/system-auth \
        || { echo "o system-auth passou a pedir a digital"; exit 1; }'

# --- Câmera do Galaxy Book6 (§10.2) -----------------------------------------

# Sem a chave de módulos no build, os módulos não entram: o aviso é este.
# Assinatura de outra chave, ou nenhuma, e o Secure Boot recusa o módulo em
# silêncio; o ipu-bridge do Fedora tem de ficar para trás, ou o sensor não liga.
check "módulos da câmera assinados, para o kernel da imagem" \
    run sh -c 'k=$(rpm -q --qf "%{VERSION}-%{RELEASE}.%{ARCH}" kernel-core)
      d=/usr/lib/modules/$k/updates
      test -e $d/sc200pc.ko || { echo "sem os módulos da câmera: a imagem foi construída sem a chave de módulos"; exit 1; }
      serial=$(openssl x509 -inform DER -in /usr/share/arkmos/mok/arkmos-mok.der -noout -serial | cut -d= -f2)
      for m in sc200pc ipu-bridge; do
          test "$(modinfo -F vermagic $d/$m.ko | cut -d" " -f1)" = "$k" || { echo "$m.ko não é do kernel $k"; exit 1; }
          test "$(modinfo -F sig_key $d/$m.ko | tr -d ":")" = "$serial" || { echo "$m.ko não é assinado pela chave do Arkmos"; exit 1; }
      done
      test "$(realpath "$(modinfo -k $k -n ipu_bridge)")" = "$d/ipu-bridge.ko" || { echo "o ipu_bridge carregado seria o do Fedora"; exit 1; }
      modinfo -F alias $d/sc200pc.ko | grep -q SSLC2000 || { echo "o sc200pc não se liga ao SSLC2000"; exit 1; }
      grep -aq SSLC2000 $d/ipu-bridge.ko || { echo "o ipu-bridge não conhece o SSLC2000"; exit 1; }'

# A imagem sai do sensor em RAW; quem a processa é o libcamera, e quem a leva
# aos aplicativos é o PipeWire.
check "libcamera com o ajuste do sensor e o plugin do PipeWire" \
    run sh -c 'rpm -q libcamera-ipa pipewire-plugin-libcamera >/dev/null || { echo "falta libcamera-ipa ou o plugin do PipeWire"; exit 1; }
      grep -q blackLevel /usr/share/libcamera/ipa/simple/sc200pc.yaml || { echo "sem o ajuste do sc200pc"; exit 1; }
      grep -q "^arkmos-enroll-module-key" /usr/share/ublue-os/just/60-custom.just || { echo "sem a receita que registra a chave"; exit 1; }'

# O systemd --user arranca antes de qualquer login shell e é quem inicia os
# serviços da sessão. /etc/locale.conf não o alcança; environment.d sim.
check "LANG declarado para o systemd --user" \
    run sh -c 'grep -qx "LANG=pt_BR.UTF-8" /usr/lib/environment.d/10-arkmos-locale.conf'

check "arkmos-diag disponível e válido" \
    run sh -c 'test -x /usr/bin/arkmos-diag && bash -n /usr/bin/arkmos-diag'

# --- Aparência -------------------------------------------------------------

# Sem ela cada cliente desenha a própria decoração, e o foot ganha uma barra de
# título branca.
check "niri com prefer-no-csd ativo" \
    run grep -qE '^prefer-no-csd$' /etc/niri/config.kdl

check "foot.ini válido" run foot --check-config

check "foot com titlebar desligada" \
    run sh -c 'grep -qx "preferred=none" /etc/xdg/foot/foot.ini'

# As strings do banco compilado são legíveis: prova que o 'dconf update' rodou
# e que o valor entrou.
check "banco do dconf compilado com tema escuro" \
    run sh -c 'test -s /etc/dconf/db/local &&
               grep -q prefer-dark /etc/dconf/db/local &&
               grep -q adw-gtk3-dark /etc/dconf/db/local'

# Sem o profile, o banco compilado é simplesmente ignorado pelo dconf.
check "profile do dconf inclui o banco do sistema" \
    run sh -c 'grep -qx "system-db:local" /etc/dconf/profile/user'

# Legível, e não só compilado: ilegível é o mesmo que ausente.
check "valores do dconf legíveis" \
    run sh -c 'DCONF_PROFILE=user dconf read /org/gnome/desktop/interface/color-scheme 2>/dev/null | grep -q prefer-dark'

# Firefox e Electron perguntam pelo tema neste backend; no do GNOME, sem sessão
# GNOME, ninguém responde e todos caem no claro.
check "portal de Settings apontado para o backend gtk" \
    run sh -c 'grep -qx "org.freedesktop.impl.portal.Settings=gtk;" /etc/xdg-desktop-portal/niri-portals.conf'

# O tema do VS Code não é alcançado por portal nem variável: o settings.json é
# semeado pelo /etc/skel.
check "defaults do VS Code semeados no /etc/skel" \
    run python3 -c '
import json
c = json.load(open("/etc/skel/.config/Code/User/settings.json"))
assert c.get("window.autoDetectColorScheme") is True, "não segue o tema do sistema"
assert c.get("update.mode") == "none", "auto-update ligado numa imagem read-only"
'

# Com a barra própria, o OnlyOffice deixa uma margem dentro da coluna do niri.
check "OnlyOffice semeado com a barra de título do sistema" \
    run grep -qx "titlebar=system" /etc/skel/.var/app/org.onlyoffice.desktopeditors/config/onlyoffice/DesktopEditors.conf

# Caminho sem portal nem D-Bus: se o portal não subir, o GTK3 acha o tema aqui.
check "tema GTK declarado também fora do dconf" \
    run sh -c 'grep -qx "gtk-theme-name=adw-gtk3-dark" /etc/xdg/gtk-3.0/settings.ini && grep -qx "gtk-application-prefer-dark-theme=1" /etc/xdg/gtk-3.0/settings.ini'

# Nome de tema inexistente não dá erro, o GTK cai no fallback. As pastas em
# violeta são symlinks repontados no build.
check "ícones Papirus-Dark, com as pastas em violeta" \
    run sh -c 'test -f /usr/share/icons/Papirus-Dark/index.theme &&
               grep -qx "gtk-icon-theme-name=Papirus-Dark" /etc/xdg/gtk-3.0/settings.ini &&
               grep -qx "gtk-icon-theme-name=Papirus-Dark" /etc/xdg/gtk-4.0/settings.ini &&
               DCONF_PROFILE=user dconf read /org/gnome/desktop/interface/icon-theme | grep -q "Papirus-Dark" &&
               test "$(readlink /usr/share/icons/Papirus/64x64/places/folder.svg)" = folder-violet.svg &&
               test "$(readlink /usr/share/icons/Papirus/48x48/places/user-home.svg)" = user-violet-home.svg'

# As outras cores de pasta e o Yaru, para trocar pela central do Dux.
check "ícones alternativos: Papirus-Dark-<cor> e Yaru" \
    run sh -c '
        for c in blue grey bluegrey teal magenta pink indigo; do
            t=/usr/share/icons/Papirus-Dark-$c
            grep -qx "Inherits=Papirus-Dark,breeze-dark,hicolor" $t/index.theme \
                || { echo "Papirus-Dark-$c sem index.theme"; exit 1; }
            case "$(readlink -f $t/48x48/places/folder.svg)" in
                */Papirus/48x48/places/folder-$c.svg) ;;
                *) echo "Papirus-Dark-$c: folder.svg não aponta para $c"; exit 1 ;;
            esac
            test -e $t/48x48@2x/places/user-home.svg || { echo "Papirus-Dark-$c sem @2x"; exit 1; }
        done
        for y in Yaru-purple-dark Yaru-blue-dark Yaru-magenta-dark; do
            test -f /usr/share/icons/$y/index.theme || { echo "$y ausente"; exit 1; }
        done
    '

# Cada lugar alcança uma classe de programa. Nome inexistente não dá erro: o
# programa cai no cursor padrão, e o sistema fica com dois cursores.
check "cursor Bibata-Modern-Ice instalado e declarado nos cinco lugares" \
    run sh -c 'c=Bibata-Modern-Ice
               test -f /usr/share/icons/$c/index.theme && test -e /usr/share/icons/$c/cursors/left_ptr ||
                   { echo "tema $c não instalado"; exit 1; }
               grep -qx "gtk-cursor-theme-name=$c" /etc/xdg/gtk-3.0/settings.ini || { echo "gtk-3.0"; exit 1; }
               grep -qx "gtk-cursor-theme-name=$c" /etc/xdg/gtk-4.0/settings.ini || { echo "gtk-4.0"; exit 1; }
               DCONF_PROFILE=user dconf read /org/gnome/desktop/interface/cursor-theme | grep -qx "'"'"'$c'"'"'" ||
                   { echo "dconf"; exit 1; }
               grep -qx "    xcursor-theme \"$c\"" /etc/niri/config.kdl || { echo "niri"; exit 1; }
               grep -qx "    xcursor-theme \"$c\"" /etc/greetd/niri.kdl || { echo "greeter"; exit 1; }'

# O Fedora (44 e 45) não traz .desktop do nm-connection-editor: sem o nosso, o editor
# de MAC por rede fica invisível no menu (§22). Monitores: §8.4.
check "rede e monitores: ferramentas e atalhos no menu" \
    run sh -c 'for c in nmtui nm-connection-editor wl-mirror wdisplays zenity; do
                   command -v $c >/dev/null || { echo "falta $c"; exit 1; }
               done
               test -x /usr/bin/arkmos-display || { echo "arkmos-display não executável"; exit 1; }
               for d in arkmos-network-connections arkmos-display; do
                   test -f /usr/share/applications/$d.desktop || { echo "falta $d.desktop"; exit 1; }
               done
               grep -q "spawn \"arkmos-display\"" /etc/niri/config.kdl || { echo "sem tecla no niri"; exit 1; }'

# O nome vai para o título da entrada de boot; o ID fica 'fedora', que dnf,
# distrobox e os scripts do Universal Blue consultam (§27.5).
check "os-release: nome Arkmos, ID e versão do Fedora" \
    run sh -c '. /usr/lib/os-release
               case "$PRETTY_NAME" in Arkmos*) ;; *) echo "PRETTY_NAME=$PRETTY_NAME"; exit 1 ;; esac
               [ "$ID" = fedora ] && [ "$VERSION_ID" = 45 ] || { echo "ID=$ID VERSION_ID=$VERSION_ID"; exit 1; }'

# Com o rótulo genérico, o SELinux impede o greeter de gravar o próprio estado.
check "estado do greeter com o rótulo SELinux do pacote" \
    run sh -c 'matchpathcon -n /var/cache/dms-greeter/settings.json | grep -q ":cache_home_t:" &&
               grep -qx "Z /var/cache/dms-greeter - - - -" /usr/lib/tmpfiles.d/arkmos.conf'

# Webapps: sem rede, com ícone local. A classe da janela tem de bater com a
# que o Chrome dá ao modo app, ou o dock não associa o atalho (§25).
check "arkmos-webapp cria, lista e remove" \
    sh -c 'podman run --rm --network=none -e HOME=/tmp "'"$IMAGE"'" sh -c "
        arkmos-webapp add \"Teste App\" https://example.org/a/b /usr/share/icons/Papirus/64x64/apps/web-browser.svg >/dev/null
        d=/tmp/.local/share/applications/arkmos-webapp-teste-app.desktop
        desktop-file-validate \$d
        grep -qx StartupWMClass=chrome-example.org__a_b-Default \$d || { echo classe; exit 1; }
        arkmos-webapp list | grep -q \"Teste App\"
        arkmos-webapp remove \"Teste App\" >/dev/null && test ! -e \$d
    " 2>&1'

# O preto do 'ujust arkmos-cursor', e o gancho do niri por onde ele entra.
check "cursor preto e include do niri para a troca por conta" \
    run sh -c 'test -e /usr/share/icons/Bibata-Modern-Classic/cursors/left_ptr &&
               grep -q "^include optional=true \"~/.config/niri/cursor.kdl\"" /etc/niri/config.kdl &&
               grep -q "^arkmos-cursor " /usr/share/ublue-os/just/60-custom.just'

# O parser do greetd recusa o que o tomllib aceita (string multilinha com barra
# no fim, por exemplo), então quem valida é o greetd. Sem VT ele falha ao abrir
# o terminal, e chegar até ali prova que o config foi lido.
check "greetd consegue ler o próprio config" \
    run sh -c '
        saida=$(greetd --config /etc/greetd/config.toml 2>&1)
        case "$saida" in
            *"unable to open"*|*"unable to reset VT"*) exit 0 ;;
            *) echo "$saida" | head -3; exit 1 ;;
        esac
    '

check "script da tela de login é executável" \
    run test -x /usr/libexec/arkmos-greeter

# OnFailure apontando para unit inexistente é aceito em silêncio.
check "fallback de login ligado ao greetd" \
    run sh -c '
        grep -q "^OnFailure=arkmos-login-fallback.service$" \
            /usr/lib/systemd/system/greetd.service.d/50-arkmos-fallback.conf \
            || { echo "o drop-in do greetd não aponta para o fallback"; exit 1; }
        test -e /usr/lib/systemd/system/arkmos-login-fallback.service \
            || { echo "a unit de fallback não existe"; exit 1; }
    '

# Sem tty o tuigreet estoura antes de reclamar da flag, e sai com 0: as flags
# são conferidas contra o --help.
check "opções do tuigreet existem nesta versão" \
    run python3 -c '
import re, subprocess, sys
script = open("/usr/libexec/arkmos-greeter").read()
corpo = script.split("exec tuigreet", 1)[1]   # ignora o cabeçalho de comentários
usadas = set(re.findall(r"(?<!\S)--[a-z][a-z0-9-]*", corpo))
ajuda = subprocess.run(["tuigreet", "--help"], capture_output=True, text=True)
conhecidas = ajuda.stdout + ajuda.stderr
faltando = sorted(f for f in usadas if f not in conhecidas)
if faltando:
    sys.exit("tuigreet nao reconhece: " + ", ".join(faltando))
'

# --- Tela de login gráfica ---------------------------------------------------

# O greetd só descobre no boot que o comando não existe, e a vt1 fica preta.
check "comando da tela de login aponta para o que existe" \
    run sh -c '
        grep -qx "command = \"/usr/bin/dms-greeter --command niri -C /etc/greetd/niri.kdl -c /usr/share/arkmos/dux/greeter\"" /etc/greetd/config.toml \
            || { echo "comando inesperado em /etc/greetd/config.toml"; exit 1; }
        test -x /usr/bin/dms-greeter && test -x /usr/bin/qs && test -f /usr/share/arkmos/dux/greeter/shell.qml \
            || { echo "falta o dms-greeter, o qs ou a interface"; exit 1; }
        ! ls /etc/greetd/config.toml.backup-* >/dev/null 2>&1 || { echo "sobrou a cópia do config.toml"; exit 1; }'

# Na senha não há retorno visual do que foi digitado: o teclado importa.
check "niri da tela de login válido e com teclado br" \
    run sh -c 'niri validate -c /etc/greetd/niri.kdl >/dev/null 2>&1 || { niri validate -c /etc/greetd/niri.kdl; exit 1; }
               grep -qx "            layout \"br\"" /etc/greetd/niri.kdl'

check "aparência inicial do login semeada" \
    run python3 -c '
import json, os, re
tmp = open("/usr/lib/tmpfiles.d/arkmos.conf").read()
for n in ("settings", "session"):
    assert re.search(rf"^C /var/cache/dms-greeter/{n}.json .* /usr/share/arkmos/dux/greeter-{n}.json$", tmp, re.M), n
s = json.load(open("/usr/share/arkmos/dux/greeter-settings.json"))
json.load(open(s["customThemeFile"]))["dark"]["primary"]
w = json.load(open("/usr/share/arkmos/dux/greeter-session.json"))["wallpaperPath"]
assert os.path.isfile(w), "papel de parede do login não existe: " + w
'

# --- Dux ---------------------------------------------------------------------

# A interface copiada tem de ser a do binário instalado, e nenhum texto pode
# faltar: o que falta aparece em inglês, sem aviso.
check "Dux em português: greeter, arquivos e agenda" \
    run python3 -c '
import json, os
D = "/usr/share/arkmos/dux"
for nome in ("greeter", "files", "calendar"):
    d = f"{D}/{nome}"
    pt = json.load(open(d + "/translations/poexports/pt.json"))
    en = json.load(open(d + "/translations/en.json"))
    falta = [e["term"] for e in en if not pt.get(e["context"] or e["term"], {}).get(e["term"])]
    assert en and not falta, f"{nome}: sem tradução: {falta}"
    comum = json.load(open(d + "/DCommon/translations/poexports/pt.json"))
    vazios = [t for c in comum.values() for t, v in c.items() if not v]
    assert comum and not vazios, f"{nome}: DCommon sem tradução: {vazios}"
    assert os.path.exists(d + "/DCommon/assets/fonts/google-sans-flex/GoogleSansFlex.ttf"), nome + ": sem fontes"
d = "/usr/share/quickshell/dms/"
pt = [json.load(open(d + p + "translations/poexports/pt.json")) for p in ("", "DCommon/")]
tem = {t for cat in pt for c in cat.values() for t, v in c.items() if v}
falta = [e["term"] for e in json.load(open(d + "translations/en.json")) if e["term"] not in tem]
assert not falta, f"shell: sem tradução: {falta}"
'

# O gerador do systemd é quem lê o environment.d na sessão.
check "sessão aponta para as interfaces traduzidas" \
    run sh -c '
        e=$(HOME=/tmp/h /usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator)
        for v in DMS_SHELL_DIR DFILES_SHELL_DIR DANKCAL_SHELL_DIR; do
            d=$(echo "$e" | sed -n "s/^$v=//p")
            test -f "$d/shell.qml" || { echo "$v=$d não tem interface"; exit 1; }
        done
        echo "$e" | grep -q "^DMS_SCREENSHOT_DIR=.*/tmp/h/Imagens/Capturas" || { echo "$e"; exit 1; }'

check "nada do Noctalia na imagem" \
    run sh -c '! rpm -qa | grep -i noctalia && ! command -v noctalia &&
               ! grep -rliE "noctalia (msg|-)|/usr/bin/noctalia" /etc/niri /etc/greetd /etc/skel /usr/share/applications /usr/lib/systemd/user'

# Reescreveriam o /etc por cima do que vem da imagem.
check "dms setup e greeter install bloqueados" \
    run python3 -c '
import json
b = json.load(open("/usr/share/dms/cli-policy.json"))["blocked_commands"]
assert {"setup", "greeter install", "greeter enable"} <= set(b), b
'

# Recuperação: uma linha no config do greetd devolve o login pelo tuigreet.
check "greeter de console mantido como recuperação" \
    run sh -c 'test -x /usr/libexec/arkmos-greeter && rpm -q tuigreet >/dev/null'

# --- Boot ------------------------------------------------------------------

check "tema padrão do Plymouth é o do Arkmos" \
    run sh -c 't=$(plymouth-set-default-theme); [ "$t" = arkmos ] || { echo "tema padrão é $t"; exit 1; }'

# Render pela metade não quebra nada: o two-step desenha só o fundo.
check "tema do Plymouth completo" \
    run sh -c '
        d=/usr/share/plymouth/themes/arkmos
        grep -qx "ImageDir=$d" "$d/arkmos.plymouth" \
            || { echo "ImageDir não aponta para $d"; exit 1; }
        grep -A2 -x "\[boot-up\]" "$d/arkmos.plymouth" | grep -qx "Title=arkmos" \
            || { echo "o nome não é o título do boot"; exit 1; }
        for f in throbber-0001.png animation-0001.png entry.png bullet.png lock.png; do
            test -s "$d/$f" || { echo "falta $d/$f"; exit 1; }
        done
    '

# O plymouthd usa o tema do initramfs, não o de /usr (§27.2). Regerar troca um
# arquivo da base: sem o módulo ostree não há boot, e o /root precisa do
# var/roothome que o Containerfile cria para o dracut.
check "initramfs regerado com o tema, o ostree e o ABNT2" \
    run sh -c '
        img=$(ls /usr/lib/modules/*/initramfs.img)
        lista=$(lsinitrd "$img" 2>/dev/null)
        printf "%s\n" "$lista" | grep -q "usr/share/plymouth/themes/arkmos/arkmos.plymouth$" \
            || { echo "tema do Arkmos fora do initramfs"; exit 1; }
        printf "%s\n" "$lista" | grep -qi "JetBrainsMono.*Light" \
            || { echo "a fonte do título não está no initramfs"; exit 1; }
        printf "%s\n" "$lista" | grep -q " var/roothome$" \
            || { echo "o /root do initramfs ficou sem destino (var/roothome)"; exit 1; }
        lsinitrd -f etc/plymouth/plymouthd.conf "$img" 2>/dev/null | grep -qx "Theme=arkmos" \
            || { echo "o plymouthd.conf do initramfs não aponta para o arkmos"; exit 1; }
        lsinitrd -m "$img" 2>/dev/null | grep -qx ostree \
            || { echo "módulo ostree ausente do initramfs"; exit 1; }
        lsinitrd -f etc/vconsole.conf "$img" 2>/dev/null | grep -q "^KEYMAP=br" \
            || { echo "teclado do initramfs não é br"; exit 1; }
    '

# --- Wallpaper ---------------------------------------------------------------

# A central de configurações grava em ~/.config/niri/dms: os includes do skel
# têm de valer sem os arquivos e com eles, e sem apagar a config da imagem.
niri_skel() {
    podman run --rm -i --network=none "$IMAGE" sh -s <<'SCRIPT'
set -e
export HOME=/tmp/h XDG_CONFIG_HOME=/tmp/h/.config
mkdir -p /tmp/h && cp -r /etc/skel/.config /tmp/h/
c=$HOME/.config/niri/config.kdl
grep -qx 'include "/etc/niri/config.kdl"' "$c"
niri validate -c "$c" >/dev/null 2>&1 || { echo "não valida sem os arquivos do Dux"; niri validate -c "$c"; exit 1; }
mkdir -p $HOME/.config/niri/dms
for f in outputs binds layout alttab windowrules cursor input animations wpblur; do
    grep -q "\"dms/$f.kdl\"" "$c" || { echo "a config não inclui dms/$f.kdl"; exit 1; }
    : > "$HOME/.config/niri/dms/$f.kdl"
done
echo 'binds { Mod+F12 { quit; }; }' > $HOME/.config/niri/dms/binds.kdl
niri validate -c "$c" >/dev/null 2>&1 || { echo "não valida com os arquivos do Dux"; exit 1; }
echo 'lixo {' > $HOME/.config/niri/dms/binds.kdl
! niri validate -c "$c" >/dev/null 2>&1 || { echo "o include relativo não é lido"; exit 1; }
SCRIPT
}
check "config do niri aceita o que a central do Dux grava" niri_skel

# Chave errada não dá erro: o Dux ignora, e o padrão dele vale.
# Os SVG ficam ao lado do css porque o Flatpak só enxerga essas pastas do home.
check "programas GTK com os botões de janela do Dux" \
    run bash -c '
for v in 3 4; do
    cd /etc/skel/.config/gtk-$v.0 || exit 1
    for f in $(grep -o "arkmos-[a-z]*\.svg" gtk.css); do test -s "$f" || { echo "falta $f em gtk-$v.0"; exit 1; }; done
    grep -qx "gtk-decoration-layout=appmenu:maximize,close" /etc/xdg/gtk-$v.0/settings.ini || exit 1
done
grep -qx "button-layout=.appmenu:maximize,close." /etc/dconf/db/local.d/10-arkmos-appearance'

check "Dux Files e Dux Calendar tentam de novo ler as cores" \
    run bash -c 'for n in files calendar; do grep -q dmsColorsRetry.start /usr/share/arkmos/dux/$n/Common/Theme.qml || exit 1; done'

check "padrões do Dux para conta nova" \
    run python3 -c '
import json, os, re
D = "/usr/share/quickshell/dms/"
def chaves(*arqs):
    return {m for a in arqs for m in re.findall(r"^\s+(\w+): \{$", open(D + a).read(), re.M)}
cfg = chaves("Common/settings/SettingsSpec.js", "DCommon/Common/settings/SharedSettingsSpec.js")
ses = chaves("Common/settings/SessionSpec.js", "DCommon/Common/settings/SharedSessionSpec.js")
c = json.load(open("/etc/skel/.config/dms/settings.json"))
s = json.load(open("/etc/skel/.local/state/dms/session.json"))
fora = (set(c) - cfg - {"settingsConfigVersion", "configVersion"}) | (set(s) - ses)
assert not fora, "chave que o Dux não conhece: " + ", ".join(sorted(fora))
assert json.load(open(c["customThemeFile"]))["dark"]["surface"] == "#1a1b26", "tema não é o Tokyo Night"
for k in ("acLockTimeout", "batteryLockTimeout", "acMonitorTimeout", "batteryMonitorTimeout"):
    assert c[k] > 0, k + " zerado: a tela não bloqueia nem apaga"
assert c["lockBeforeSuspend"] is True, "suspende sem bloquear"
assert c["enableFprint"] is True, "a tela de bloqueio não aceita a digital"
assert not any(c[k] for k in ("matugenTemplateNiri", "matugenTemplateFoot")), "tema por cima da config da imagem"
assert any(r["pattern"] == "spotify" and r["action"] == "ignore" for r in c["notificationRules"]), "o Spotify notifica cada música"
assert os.path.getsize(s["wallpaperPath"]) > 0
ext = (".jpg", ".jpeg", ".png", ".webp", ".jxl")
versao = "f" + open("/etc/os-release").read().split("VERSION_ID=")[1].split()[0].strip("\"")
for sub, minimo in (("arkmos", 2), ("fedora-workstation", 2), (versao, 1)):
    n = sum(f.lower().endswith(ext) for _, _, fs in os.walk("/usr/share/backgrounds/" + sub) for f in fs)
    assert n >= minimo, f"só {n} imagem(ns) em {sub}"
'

# Sem o plugin do Qt, o papel de parede .webp sobe preto.
check "Qt lê o WebP do papel de parede" \
    run sh -c 'ls /usr/lib64/qt6/plugins/imageformats/libqwebp.so >/dev/null'

# O daemon de notificações é o Dux; o mako seria um segundo, parado.
check "um só daemon de notificações" \
    run sh -c '
        grep -qx "BusName=org.freedesktop.Notifications" /usr/lib/systemd/user/dms.service \
            || { echo "o dms.service não declara o barramento de notificações"; exit 1; }
        ! rpm -q mako >/dev/null 2>&1 || { echo "o mako voltou para a imagem"; exit 1; }
    '

# Sem a permissão o sandbox não vê o gtk.css da conta, e o Flatpak fica com as
# cores do runtime.
check "Flatpaks podem ler o tema da conta" \
    run sh -c '
        grep -q "^filesystems=.*xdg-config/gtk-3.0:ro" /usr/share/arkmos/flatpak-overrides/global \
            && grep -q "^filesystems=.*xdg-config/gtk-4.0:ro" /usr/share/arkmos/flatpak-overrides/global \
            && grep -q "^filesystems=.*xdg-config/kdeglobals:ro" /usr/share/arkmos/flatpak-overrides/global \
            || { echo "override sem acesso a gtk-3.0, gtk-4.0 ou kdeglobals"; exit 1; }
        grep -q "^C /var/lib/flatpak/overrides/global .* /usr/share/arkmos/flatpak-overrides/global$" \
            /usr/lib/tmpfiles.d/arkmos.conf \
            || { echo "o tmpfiles não copia o override para /var"; exit 1; }
    '

# Sem ela os aplicativos libadwaita ficam no azul padrão.
check "cor de destaque roxa no dconf" \
    run sh -c 'grep -q "purple" /etc/dconf/db/local && DCONF_PROFILE=user dconf read /org/gnome/desktop/interface/accent-color | grep -q purple'

# O padrão do niri é um azul claro de esquema nenhum.
check "anel de foco do niri no roxo do Tokyo Night" \
    run sh -c '
        grep -q "^ *active-gradient .*to=\"#bb9af7\"" /etc/niri/config.kdl \
            || { echo "o gradiente do anel de foco não termina no roxo do esquema"; exit 1; }
        grep -q "^ *active-color \"#bb9af7\"" /etc/niri/config.kdl \
            || { echo "sem a cor de reserva do anel de foco"; exit 1; }
    '

# O clip-to-geometry é o par do geometry-corner-radius: sem ele o arredondamento
# fica só na moldura, e o conteúdo da janela aparece quadrado nos cantos.
check "cantos arredondados com recorte" \
    run sh -c '
        grep -q "^ *geometry-corner-radius " /etc/niri/config.kdl \
            || { echo "sem geometry-corner-radius"; exit 1; }
        grep -q "^ *clip-to-geometry true" /etc/niri/config.kdl \
            || { echo "sem clip-to-geometry"; exit 1; }
    '

# --- Arquivos ----------------------------------------------------------------

# "Mostrar na pasta" do VS Code e do Firefox chama org.freedesktop.FileManager1
# por D-Bus. Sem quem implemente a interface, o clique não faz nada e não dá erro.
check "gerenciador de arquivos atende FileManager1" \
    run sh -c 'rpm -q dux-files gvfs >/dev/null && ! rpm -q nautilus >/dev/null &&
               grep -rqx "Name=org.freedesktop.FileManager1" /usr/share/dbus-1/services/'

# O id do portal ausente faria o seletor cair no do GTK sem aviso.
check "Dux Files é o padrão de pastas e o seletor de arquivos" \
    run sh -c 'grep -qx "org.freedesktop.impl.portal.FileChooser=dfiles;gtk;" /etc/xdg-desktop-portal/niri-portals.conf &&
               test -f /usr/share/xdg-desktop-portal/portals/dfiles.portal &&
               grep -qx "inode/directory=dev.duxlabs.files.desktop" /etc/xdg/mimeapps.list &&
               grep -q "Mod+E .*spawn \"dfiles\"" /etc/niri/config.kdl'

# Escreve no grubenv, e o /boot do bootc é somente leitura: falhava em toda
# sessão.
check "grub-boot-success mascarada" \
    run sh -c '
        for u in grub-boot-success.timer grub-boot-success.service; do
            [ "$(readlink /etc/systemd/user/$u)" = /dev/null ] \
                || { echo "$u não está mascarada"; exit 1; }
        done
    '

# Montar .iso no clique duplo.
check "Discos" \
    run sh -c '
        for f in gnome-disk-image-mounter org.gnome.DiskUtility; do
            test -e "/usr/share/applications/$f.desktop" || { echo "falta $f.desktop"; exit 1; }
        done
    '

# Sem o cups-pk-helper o assistente abre, mas não cadastra impressora sem root.
check "impressão: assistente, cups-pk-helper e CUPS" \
    run sh -c '
        rpm -q system-config-printer cups-pk-helper >/dev/null \
            || { echo "assistente ou cups-pk-helper ausente"; exit 1; }
        [ "$(systemctl is-enabled cups.socket 2>&1)" = enabled ] \
            || { echo "cups.socket não está habilitado"; exit 1; }
    '

# O assistente de impressão puxa o dbus-daemon, e a troca de barramento não
# daria erro nenhum (§25.2).
check "barramento D-Bus continua no dbus-broker" \
    run sh -c 'readlink -f /etc/systemd/system/dbus.service | grep -q "/dbus-broker.service$" \
        || { echo "dbus.service aponta para $(readlink -f /etc/systemd/system/dbus.service)"; exit 1; }'

# Documentos, Downloads, Imagens… só nascem com a unit habilitada, e em
# português só com o LANG certo.
check "pastas do usuário criadas em português" \
    run sh -c '
        [ "$(systemctl --global is-enabled xdg-user-dirs.service 2>&1)" = enabled ] \
            || { echo "xdg-user-dirs.service não está habilitada para as sessões"; exit 1; }
        mkdir -p /tmp/h
        HOME=/tmp/h LANG=pt_BR.UTF-8 xdg-user-dirs-update \
            && test -d /tmp/h/Documentos && test -d /tmp/h/Imagens \
            || { echo "pastas criadas:"; ls /tmp/h; exit 1; }
    '

# O niri não tem tradução, mas cada linha do overlay de atalhos aceita um
# título próprio. Um bind novo sem título volta a aparecer em inglês.
check "títulos do overlay do niri em português" \
    run python3 -c '
import re
t = open("/etc/niri/config.kdl").read()
acoes = ["show-hotkey-overlay", "quit", "close-window", "focus-column-left", "focus-column-right",
         "move-column-left", "move-column-right", "focus-workspace-down", "focus-workspace-up",
         "move-column-to-workspace-down", "move-column-to-workspace-up", "switch-preset-column-width",
         "maximize-column", "consume-or-expel-window-left", "consume-or-expel-window-right",
         "toggle-window-floating", "switch-focus-between-floating-and-tiling", "toggle-overview", "screenshot"]
binds = [l for l in t.splitlines() if not l.strip().startswith("//")]
faltando = [a for a in acoes if not any(re.search(r"hotkey-overlay-title=\"[^\"]+\".*\{ *" + re.escape(a) + r";", l) for l in binds)]
assert not faltando, "sem título: " + ", ".join(faltando)
'

# --- Aplicativos -----------------------------------------------------------

# O preinstall ignora em silêncio grupo que não entende, e só instala do
# Flathub que a base configura. Cada padrão do mimeapps.list tem de apontar
# para um aplicativo que existe.
check "Flatpaks declarados e padrões coerentes" \
    run python3 -c '
import configparser, os
p = configparser.ConfigParser(interpolation=None)
p.read("/usr/share/flatpak/preinstall.d/arkmos.preinstall")
apps = {}
for s in p.sections():
    assert s.startswith("Flatpak Preinstall "), "grupo inesperado: " + s
    assert p[s].get("branch"), "sem Branch: " + s
    apps[s.split(" ", 2)[2]] = p[s]
assert len(apps) >= 10, "lista curta demais: %d" % len(apps)
tema = apps.get("org.gtk.Gtk3theme.adw-gtk3-dark")
assert tema and tema.get("isruntime") == "true", "sem a extensão de tema GTK3 como runtime"
assert os.path.exists("/etc/flatpak/remotes.d/flathub.flatpakrepo"), "Flathub não configurado pela base"
m = configparser.ConfigParser(interpolation=None, delimiters=("=",))
m.read("/etc/xdg/mimeapps.list")
def existe(a):
    return a in apps or os.path.exists("/usr/share/applications/%s.desktop" % a)
fora = set()
for tipo, valor in m["Default Applications"].items():
    ids = [i.removesuffix(".desktop") for i in valor.split(";") if i]
    assert ids, "tipo sem padrão: " + tipo
    if not any(existe(i) for i in ids):
        fora.add(tipo + "=" + valor)
assert not fora, "padrão que não está nem na lista nem na imagem: " + ", ".join(sorted(fora))
'

# O Dux não avisa quando um id fixado no dock não existe.
check "dock fixa só apps que existem" \
    run python3 -c '
import configparser, json, os
p = configparser.ConfigParser(interpolation=None)
p.read("/usr/share/flatpak/preinstall.d/arkmos.preinstall")
apps = {s.split(" ", 2)[2] for s in p.sections()}
fixados = json.load(open("/etc/skel/.local/state/dms/session.json"))["dockPins"]["dock"]
dock = json.load(open("/etc/skel/.config/dms/settings.json"))["dockConfigs"][0]
assert dock["id"] == "dock" and dock["enabled"], "dock desligado ou com outro id"
assert fixados, "dock sem nada fixado"
fora = [a for a in fixados
        if a not in apps and not os.path.exists("/usr/share/applications/%s.desktop" % a)]
assert not fora, "dock fixa app que não existe: " + ", ".join(fora)
'

# A libfuse.so.2 não vem da base. Sem ela, um AppImage de runtime clássico
# morre com "dlopen(): error loading libfuse.so.2" antes de abrir.
check "AppImage: libfuse.so.2 presente" \
    run sh -c 'test -e /usr/lib64/libfuse.so.2'

# Com os padrões de cada um, as capturas se dividiriam em duas pastas.
check "capturas de tela na mesma pasta, em português" \
    run sh -c '
        grep -q "^screenshot-path \"~/Imagens/Capturas de tela/" /etc/niri/config.kdl \
            || { echo "screenshot-path do niri fora de ~/Imagens/Capturas de tela"; exit 1; }
        grep -qx "DMS_SCREENSHOT_DIR=\${HOME}/Imagens/Capturas de tela" /usr/lib/environment.d/30-arkmos-dux.conf \
            || { echo "pasta de capturas do Dux diferente da do niri"; exit 1; }
        for b in "Mod+Shift+3|dms screenshot full --stdout" "Mod+Shift+4|dms screenshot --stdout"; do
            l=$(grep "^ *${b%%|*} " /etc/niri/config.kdl)
            echo "$l" | grep -qF "${b#*|}" && echo "$l" | grep -qF "satty --filename" \
                && echo "$l" | grep -qF "DMS_SCREENSHOT_DIR/Captura de tela de" \
                || { echo "atalho de captura com anotação ausente: ${b%%|*}"; exit 1; }
        done
        satty --version >/dev/null || { echo "satty não executa"; exit 1; }
        ! rpm -q swappy >/dev/null 2>&1 || { echo "o swappy deveria ter saído"; exit 1; }
    '

# O lançador do Dux abre programas de terminal no $TERMINAL e, sem ele, no
# xterm, que não está na imagem: btop e nvtop não abririam (§25).
check "programas de terminal do lançador abrem no foot" \
    run sh -c '
        grep -qx "TERMINAL=foot" /usr/lib/environment.d/30-arkmos-dux.conf \
            || { echo "sem TERMINAL=foot no environment.d"; exit 1; }
        command -v foot >/dev/null || { echo "foot ausente"; exit 1; }
    '

# O que o uso diário pede e a base não traz (§22, §25); cada falta passa em
# silêncio.
check "componentes de uso diário presentes" \
    run sh -c '
        rpm -q gvfs-mtp gvfs-smb gvfs-fuse papers-thumbnailer \
               nm-connection-editor gcr xdg-terminal-exec btop \
               google-carlito-fonts google-crosextra-caladea-fonts >/dev/null \
            || { rpm -q gvfs-mtp gvfs-smb gvfs-fuse papers-thumbnailer \
                        nm-connection-editor gcr xdg-terminal-exec btop \
                        google-carlito-fonts google-crosextra-caladea-fonts | grep "not installed"; exit 1; }
        ! rpm -q htop >/dev/null 2>&1 || { echo "o htop deveria ter saído"; exit 1; }
        grep -qx foot.desktop /etc/xdg/xdg-terminals.list || { echo "foot não é o terminal padrão"; exit 1; }
    '

# A config de exemplo do niri apontava para fuzzel e swaylock.
check "lançador, painel, sessão e bloqueio nos atalhos do Dux" \
    run sh -c '
        dms="spawn \"dms\" \"ipc\" \"call\""
        for b in "Mod+D|spotlight\" \"toggle" "Mod+N|notifications\" \"toggle" "Mod+A|control-center\" \"toggle" \
                 "Mod+Shift+E|powermenu\" \"toggle" "Super+Alt+L|lock\" \"lock"; do
            grep -F "    ${b%%|*} " /etc/niri/config.kdl | grep -qF "$dms \"${b#*|}\"" \
                || { echo "${b%%|*} não chama o Dux"; exit 1; }
        done
        ! grep -q "^ *[^/]*spawn \"fuzzel\"" /etc/niri/config.kdl || { echo "ainda há atalho para o fuzzel"; exit 1; }
    '

# Servidor e cliente do foot, e o Satty, que sozinho não tem o que abrir.
check "menu sem entradas que não abrem nada" \
    run sh -c '
        for f in foot-server footclient satty; do
            grep -qx "NoDisplay=true" "/usr/share/applications/$f.desktop" \
                || { echo "$f.desktop continua no menu"; exit 1; }
        done
        for f in files calendar; do
            grep -q "^Name\[pt_BR\]=" /usr/share/applications/dev.duxlabs.$f.desktop \
                || { echo "$f sem nome em português"; exit 1; }
        done
    '

# A sessão não lê o /etc/profile.d: sem isto o clique duplo num arquivo aberto
# por Flatpak não faz nada (§25).
check "sessão enxerga os Flatpaks (XDG_DATA_DIRS)" \
    run sh -c '
        v=$(sed -n "s/^XDG_DATA_DIRS=//p" /usr/lib/environment.d/20-arkmos-flatpak.conf)
        case "$v" in
            *"/var/lib/flatpak/exports/share"*) ;;
            *) echo "sem a instalação de sistema do Flatpak: $v"; exit 1 ;;
        esac
        case "$v" in
            *"flatpak/exports/share:"*"/usr/share") ;;
            *) echo "XDG_DATA_DIRS não termina nos diretórios padrão: $v"; exit 1 ;;
        esac
    '

# --- tmpfiles --------------------------------------------------------------

# O dry-run resolve usuários e grupos de verdade.
check "tmpfiles.d do Arkmos resolve usuários e grupos" \
    run systemd-tmpfiles --dry-run --create /usr/lib/tmpfiles.d/arkmos.conf

# --- Pacotes ---------------------------------------------------------------

check "pacotes essenciais instalados" \
    run rpm -q docker-ce docker-compose-plugin niri dms dms-cli dux-greeter dux-files dux-calendar greetd tuigreet code zsh gh

# Vêm da base, que o ublue vem podando: afirmar aqui faz a falta virar build
# vermelho, e não sessão quebrada na máquina.
check "componentes herdados da base presentes" \
    run rpm -q podman distrobox NetworkManager pipewire wireplumber bluez \
    flatpak plymouth wl-clipboard

# Shim de 'docker' para o podman: proibido (§15).
check "podman-docker ausente" \
    sh -c '! podman run --rm "'"$IMAGE"'" rpm -q podman-docker >/dev/null 2>&1'

# O kmscon disputa a vt1 com o assistente, o greetd e o fallback (§12.3): fora
# da imagem, e o autovt@ de volta ao getty. Confere de novo depois de reaplicar
# os presets, como o primeiro boot faz: o do Fedora 45 desabilita o getty@.
check "consoles de texto com o getty, sem kmscon" \
    run sh -c '! rpm -q kmscon >/dev/null 2>&1 || { echo "kmscon instalado"; exit 1; }
      getty_ok() {
          [ "$(readlink -f /etc/systemd/system/autovt@.service)" = /usr/lib/systemd/system/getty@.service ] \
            && [ "$(systemctl is-enabled getty@tty1.service)" = enabled ]
      }
      getty_ok || { echo "autovt@ ou getty@tty1 fora do getty na imagem"; exit 1; }
      systemctl preset-all >/dev/null 2>&1
      getty_ok || { echo "os presets desligam o getty@"; exit 1; }'

# --- Serviços --------------------------------------------------------------

check "serviços habilitados" \
    run sh -c '
        for u in arkmos-firstboot.service arkmos-flatpak-preinstall.service docker.service greetd.service; do
            state=$(systemctl is-enabled "$u" 2>&1)
            [ "$state" = enabled ] || { echo "$u esta \"$state\""; exit 1; }
        done
    '

# Um aviso de depreciação sai em cima do prompt de todo terminal, e o
# --check-config sai com 0 mesmo avisando: reprova a saída. O de locale é do
# container.
check "configuração do foot sem avisos" \
    run sh -c '
        saida=$(foot --check-config -c /etc/xdg/foot/foot.ini 2>&1 | grep -v "is not a UTF-8 locale")
        if [ -n "$saida" ]; then
            echo "$saida"
            exit 1
        fi
    '

# Receita que aponta para fora desta imagem não dá erro de build, dá erro na mão
# de quem usa (§31.2).
check "menu do ujust recortado e com as receitas do Arkmos" \
    run sh -c '
        menu=$(JUST_JUSTFILE=/usr/share/ublue-os/justfile just --list)
        for r in arkmos-diag arkmos-apply-defaults; do
            echo "$menu" | grep -qE "^ *$r( |$)" \
                || { echo "$r não está no menu"; exit 1; }
        done
        for r in toggle-nvk install-resolve configure-broadcom-wl setup-distrobox-app; do
            if echo "$menu" | grep -qE "^ *$r( |$)"; then
                echo "$r continua no menu"; exit 1
            fi
        done
        for r in update bios check-local-overrides enroll-secure-boot-key; do
            echo "$menu" | grep -qE "^ *$r( |$)" \
                || { echo "o recorte levou $r junto"; exit 1; }
        done
    '

# Vem da base, não do Arkmos (§31.1): uma reconstrução dela poderia parar as
# atualizações, ou passar a reiniciar sozinha (bootc-fetch-apply).
check "atualização automática no modo encenado" \
    run sh -c '
        grep -qx "AutomaticUpdatePolicy=stage" /etc/rpm-ostreed.conf \
            || { echo "política de atualização não é \"stage\":"; \
                 grep -v "^#" /etc/rpm-ostreed.conf; exit 1; }
        for u in rpm-ostreed-automatic.timer flatpak-system-update.timer; do
            state=$(systemctl is-enabled "$u" 2>&1)
            [ "$state" = enabled ] || { echo "$u esta \"$state\""; exit 1; }
        done
        state=$(systemctl is-enabled bootc-fetch-apply-updates.timer 2>&1)
        [ "$state" = disabled ] \
            || { echo "bootc-fetch-apply-updates.timer esta \"$state\": reiniciaria sozinho"; exit 1; }
    '

# Chave sem entrada na política não verifica nada; entrada sem chave faz TODO
# pull falhar.
check "política de assinatura coerente" \
    run sh -c '
        if [ -f /etc/pki/containers/arkmos.pub ]; then
            grep -q arkmos.pub /etc/containers/policy.json \
                || { echo "chave presente, mas sem entrada na política"; exit 1; }
            test -f /etc/containers/registries.d/arkmos.yaml \
                || { echo "chave presente, mas sem registries.d"; exit 1; }
        else
            grep -q arkmos.pub /etc/containers/policy.json \
                && { echo "política aponta para uma chave que não existe"; exit 1; }
            test ! -e /etc/containers/registries.d/arkmos.yaml \
                || { echo "registries.d sobrou sem chave"; exit 1; }
        fi
        exit 0
    '

# O primeiro boot reaplica os presets: a coluna PRESET é o que vale (§22).
check "servidor SSH desligado, também no preset" \
    run sh -c '
        estado=$(systemctl list-unit-files --no-legend sshd.service | awk "{print \$2, \$3}")
        [ "$estado" = "disabled disabled" ] || { echo "sshd.service: estado e preset = $estado"; exit 1; }
    '

# A 'public' da base bloqueia o LocalSend e servidor de dev, sem avisar.
check "firewall na zona FedoraWorkstation" \
    run sh -c '[ "$(firewall-offline-cmd --get-default-zone 2>/dev/null)" = FedoraWorkstation ]'

# Sem agente SSH, cada 'git push' pede a senha da chave e o VS Code falha.
check "agente SSH do gcr habilitado para as sessões" \
    run sh -c '[ "$(systemctl --global is-enabled gcr-ssh-agent.socket 2>&1)" = enabled ]'

# Pelo spawn do niri, o shell morreria junto com um app que o OOM matasse; o
# serviço o reinicia (§8.2).
check "Dux, busca e agenda sobem como serviço" \
    run sh -c 'for u in dms dsearch dcal; do
          test -L /etc/systemd/user/graphical-session.target.wants/$u.service || { echo "$u.service não habilitado"; exit 1; }
      done
      grep -qx "OOMPolicy=continue" /usr/lib/systemd/user/dms.service.d/50-arkmos.conf'

check "greetd é o display-manager" \
    run sh -c 'readlink /etc/systemd/system/display-manager.service | grep -q greetd'

# --- Sem NVIDIA ------------------------------------------------------------
#
# A base é a base-main; um BASE_IMAGE trocado traria o driver de volta.

check "sem pilha NVIDIA" \
    sh -c '! podman run --rm "'"$IMAGE"'" rpm -q kmod-nvidia >/dev/null 2>&1'

# --- Terminal --------------------------------------------------------------

# O stderr do mise é aviso de home não gravável, do container.
check "binários upstream instalados e executáveis" \
    run sh -c 'starship --version >/dev/null &&
               lazygit --version >/dev/null &&
               lazydocker --version >/dev/null &&
               yazi --version >/dev/null &&
               ya --version >/dev/null &&
               mise --version >/dev/null 2>/dev/null'

# Só os clientes: os servidores de banco não entram na imagem (§19).
check "tmux, delta, cava e clientes de banco instalados, sem os servidores" \
    run sh -c 'tmux -V >/dev/null &&
               delta --version >/dev/null &&
               cava -v >/dev/null &&
               psql --version >/dev/null &&
               mariadb --version >/dev/null &&
               ! command -v postgres >/dev/null &&
               ! command -v mariadbd >/dev/null'

# Sem conta nem ~/.config: o que aparece é a configuração de /etc/xdg (§26.1).
check "fastfetch com a configuração e a logo do Arkmos" \
    run sh -c 'test -s /usr/share/arkmos/fastfetch/logo.txt &&
               fastfetch --pipe 2>/dev/null | grep -q "Sistema.*Arkmos"'

check "Kooha na lista de Flatpaks" \
    run grep -qx "\[Flatpak Preinstall io.github.seadve.Kooha\]" \
        /usr/share/flatpak/preinstall.d/arkmos.preinstall

# O que as receitas run-vm e run-iso do Justfile pedem ao QEMU (§29).
check "QEMU com UEFI, janela GTK e virtio-vga-gl" \
    run sh -c 'test -f /usr/share/edk2/ovmf/OVMF_CODE.fd &&
               test -f /usr/share/edk2/ovmf/OVMF_VARS.fd &&
               qemu-system-x86_64 -display help | grep -qx gtk &&
               qemu-system-x86_64 -device help | grep -q "\"virtio-vga-gl\""'

# O 'just iso' confere a ISO gerada com o 7z (§29).
check "7z presente" run sh -c 'command -v 7z >/dev/null'

check "git pagina pelo delta" \
    run sh -c 'test "$(git config --system core.pager)" = delta'

# O mise atualiza com a imagem (§17.2): sem aviso de versão nova nem
# self-update, que falharia em /usr.
check "mise sem self-update nem aviso de versão nova" \
    run sh -c '
        export HOME=/tmp
        [ "$(mise settings get disable_update_warning 2>/dev/null)" = true ] \
            || { echo "o aviso de versão nova continua ligado"; exit 1; }
        mise self-update --yes 2>&1 | grep -q "package manager, cannot update" \
            || { echo "o self-update continua disponível"; exit 1; }
    '

# Nome inexistente não dá erro: o fontconfig troca em silêncio, e cada parte
# fica com uma fonte (§14).
check "fonte da interface Google Sans Flex, instalada e declarada" \
    run sh -c 'f="Google Sans Flex"
               fc-match "$f" | grep -q "\"$f\"" || { echo "$f não está instalada"; exit 1; }
               grep -qx "gtk-font-name=$f 11" /etc/xdg/gtk-3.0/settings.ini || { echo "gtk-3.0"; exit 1; }
               grep -qx "gtk-font-name=$f 11" /etc/xdg/gtk-4.0/settings.ini || { echo "gtk-4.0"; exit 1; }
               DCONF_PROFILE=user dconf read /org/gnome/desktop/interface/font-name | grep -qx "'"'"'$f 11'"'"'" ||
                   { echo "dconf"; exit 1; }'

check "Nerd Font patched presente" \
    run sh -c '
        fc-list | grep -q "JetBrainsMono Nerd Font" \
            || { echo "JetBrainsMono Nerd Font ausente"; exit 1; }
        grep -qx "font=JetBrainsMono Nerd Font:size=11" /etc/xdg/foot/foot.ini \
            || { echo "o terminal não está na JetBrainsMono Nerd Font"; exit 1; }
        grep -qx "alpha=0.9" /etc/xdg/foot/foot.ini \
            || { echo "o terminal perdeu a translucidez"; exit 1; }
        grep -q "JetBrainsMono Nerd Font" /etc/dconf/db/local \
            || { echo "monospace-font-name não chegou ao banco do dconf"; exit 1; }
        python3 -c "
import json
c = json.load(open(\"/etc/skel/.config/Code/User/settings.json\"))
assert c[\"editor.fontLigatures\"] is True, \"ligaduras desligadas no VS Code\"
assert \"JetBrainsMonoNL\" not in c[\"editor.fontFamily\"], \"a família NL não tem ligaduras\"
"
    '

# Sem rede de propósito (§13.2). Sem tty não há zle, e o syntax-highlighting é
# conferido pela variável, não pelos widgets.
check "config do zsh carrega inteira sem rede" \
    sh -c 'podman run --rm --network=none "'"$IMAGE"'" zsh -ic "
        (( \$+functions[_zsh_autosuggest_start] )) || { print -u2 \"zsh-autosuggestions não carregou\"; exit 1; }
        [[ -n \$ZSH_HIGHLIGHT_HIGHLIGHTERS ]]      || { print -u2 \"zsh-syntax-highlighting não carregou\"; exit 1; }
        alias ll >/dev/null                        || { print -u2 \"aliases.zsh não carregou\"; exit 1; }
        (( \$+functions[compdef] ))                || { print -u2 \"completion.zsh não carregou\"; exit 1; }
        [[ -n \$STARSHIP_CONFIG ]]                 || { print -u2 \"tools.zsh não carregou\"; exit 1; }
        [[ \$HISTSIZE -ge 10000 ]]                 || { print -u2 \"history.zsh não carregou\"; exit 1; }
        [[ \$EDITOR == *nvim ]]                     || { print -u2 \"EDITOR é \$EDITOR, esperado nvim\"; exit 1; }
    " 2>&1'

# No zsh o Fedora só põe ~/.local/bin no PATH pelo ~/.zprofile, que o foot não
# lê (§13.1).
check "zsh põe ~/.local/bin no PATH" \
    sh -c 'podman run --rm --network=none -e HOME=/tmp "'"$IMAGE"'" zsh -ic "
        [[ \":\$PATH:\" == *:/tmp/.local/bin:* ]] || { print -u2 \"sem ~/.local/bin: \$PATH\"; exit 1; }
    " 2>&1'

# O Neovim da imagem: tema, plugins e atalhos sem rede, e fora do caminho
# quando a conta tem configuração própria (§9.1).
check "nvim: config da imagem, e nada dela com ~/.config/nvim" \
    sh -c 'podman run --rm --network=none -e HOME=/tmp "'"$IMAGE"'" sh -c "
        nvim --headless -c \"lua if vim.g.colors_name ~= [[tokyonight-night]] or not MiniFiles or not MiniClue then vim.cmd.cquit() end\" -c qa || { echo sem-config-da-imagem; exit 1; }
        mkdir -p /tmp/.config/nvim && touch /tmp/.config/nvim/init.lua
        nvim --headless -c \"lua if MiniFiles or vim.g.colors_name then vim.cmd.cquit() end\" -c qa || { echo nao-saiu-do-caminho; exit 1; }
    " 2>&1'

# Uma linha só no tools.zsh, fácil de perder. HOME=/tmp porque o /root da
# imagem só nasce no boot.
check "zsh ativa o mise" \
    sh -c 'podman run --rm --network=none -e HOME=/tmp "'"$IMAGE"'" zsh -ic "
        [[ \$MISE_SHELL == zsh ]]             || { print -u2 \"MISE_SHELL=\$MISE_SHELL, esperado zsh\"; exit 1; }
        (( \$+functions[mise] ))              || { print -u2 \"a função mise não foi definida\"; exit 1; }
        (( \$+functions[_mise_hook_precmd] )) || { print -u2 \"hook de precmd do mise ausente\"; exit 1; }
        [[ \$PATH == *mise/shims* ]]          || { print -u2 \"shims do mise fora do PATH\"; exit 1; }
    " 2>&1'

# A outra ponta do MISE_SHELL=zsh acima (§17.2). Com -l: o bash não-login só
# chega ao profile.d pelo ~/.bashrc do skel, afirmado a seguir.
check "bash ativa o mise" \
    sh -c 'podman run --rm --network=none -e HOME=/tmp "'"$IMAGE"'" bash -lic "
        [[ \$MISE_SHELL == bash ]] || { echo \"MISE_SHELL=\$MISE_SHELL, esperado bash\" >&2; exit 1; }
        declare -F mise >/dev/null || { echo \"a função mise não foi definida\" >&2; exit 1; }
        [[ \$(declare -p PROMPT_COMMAND 2>/dev/null) == *_mise_hook* ]] \
            || { echo \"hook do mise fora do PROMPT_COMMAND\" >&2; exit 1; }
    " 2>&1'

# Sem esta linha, um bash aberto no terminal fica sem o mise.
check "skel liga o bash ao profile.d" \
    run sh -c 'grep -q "\. /etc/bashrc" /etc/skel/.bashrc'

# A conta do Anaconda não passa --shell e cai neste padrão.
check "useradd sem --shell cria a conta no zsh" \
    run sh -c 'useradd -D | grep -qx SHELL=/usr/bin/zsh'

# O ~/.zshrc da conta é lido depois da config da imagem, e vence (§13.1).
zsh_zshrc_da_conta() {
    podman run --rm -i --network=none -e HOME=/tmp "$IMAGE" sh -s <<'SCRIPT'
if grep -q ZDOTDIR /etc/zshenv; then echo "/etc/zshenv ainda define ZDOTDIR"; exit 1; fi
cp /etc/skel/.zshrc /tmp/.zshrc
echo 'alias ll="echo da-conta"' >> /tmp/.zshrc
cd /tmp
zsh -ic '
    (( $+functions[_zsh_autosuggest_start] )) || { print -u2 "a config da imagem não carregou"; exit 1; }
    [[ $(ll) == da-conta ]]                   || { print -u2 "o ~/.zshrc da conta não venceu"; exit 1; }
'
SCRIPT
}
check "zsh lê a config da imagem e depois o ~/.zshrc" zsh_zshrc_da_conta

# Compilador do sistema (§17.2): o Rust do mise usa o cc para ligar até um
# hello world, e o Flutter para desktop Linux pede clang, cmake, ninja e GTK.
check "compiladores C/C++ e dependências do Flutter para Linux" \
    run sh -c '
        cd "$(mktemp -d)"
        printf "int main(void){return 0;}\n" > a.c
        printf "#include <string>\nint main(){std::string s; return (int)s.size();}\n" > a.cpp
        cc a.c -o a && ./a || { echo "cc não gera executável"; exit 1; }
        c++ a.cpp -o b && ./b || { echo "c++ não gera executável"; exit 1; }
        clang++ a.cpp -o c && ./c || { echo "clang++ não gera executável"; exit 1; }
        for t in make cmake ninja pkg-config; do
            command -v $t >/dev/null || { echo "falta $t"; exit 1; }
        done
        pkg-config --exists gtk+-3.0 liblzma || { echo "falta gtk3-devel ou xz-devel"; exit 1; }
    '

# Prova que o starship achou o arquivo e que o TOML é válido: inválido, ele cai
# no default em silêncio. ('starship config' abre o $EDITOR e pendura.)
check "starship.toml da imagem é lido e parseado" \
    run sh -c "STARSHIP_CONFIG=/usr/share/arkmos/starship.toml starship print-config 2>/dev/null | grep -qF '\$directory\$git_branch\$git_state\$git_status'"

echo
if [[ "$FAILED" -eq 0 ]]; then
    echo "Todas as verificações passaram."
else
    echo "Há verificações falhando." >&2
fi
exit "$FAILED"
