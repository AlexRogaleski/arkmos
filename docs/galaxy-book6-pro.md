# Samsung Galaxy Book6 Pro no Linux

Guia do que foi testado e funcionou no Galaxy Book6 Pro, escrito para quem **não** usa o Arkmos: Fedora (Workstation, KDE ou outra edição) e distribuições baseadas no Ubuntu. No Arkmos, tudo isto já vem na imagem (ver [PROJECT.md](../PROJECT.md) §10.1 e §35.2.5).

Cada item diz em que versões foi testado. Os comandos para Ubuntu não foram testados nesta máquina: são a tradução direta dos que funcionaram no Fedora e seguem o relato de quem testou num Book6 Ultra com Debian.

| Item | Situação | Seção |
|---|---|---|
| Vídeo (Arc B390, driver `xe`) | funciona, mas o instalador pode precisar de `nomodeset` | [1](#1-vídeo-e-o-nomodeset-da-instalação) |
| Riscos coloridos na tela (kernel 7.3.8) | resolvido com `xe.enable_psr=0` | [1.1](#11-riscos-coloridos-na-tela-psr) |
| Som: alto-falantes, P2, HDMI | funciona com kernel ≥ 7.2.12 ou ≥ 7.3 | [2](#2-som) |
| Microfone interno | funciona | [2](#2-som) |
| Leitor de digital | funciona com uma libfprint compilada à parte | [3](#3-leitor-de-digital) |
| Câmera | **não funciona ainda**: falta driver para o sensor | [4](#4-câmera) |

## Máquina testada

```text
Modelo        Samsung Galaxy Book6 Pro, NP960XJG-LG1BR
CPU/GPU       Intel Core Ultra série 3 (Panther Lake), Arc B390
BIOS          PAMB.2.7.77.377
Kernel        7.3.6 e 7.3.8 (Fedora 45)
linux-firmware 20261124
alsa-ucm      1.2.16.1
PipeWire      1.6.12
```

Para comparar com a sua máquina:

```bash
uname -r
cat /sys/class/dmi/id/product_name /sys/class/dmi/id/bios_version
lsusb | grep 1c7a        # leitor de digital
```

## Antes de apagar o Windows

- **Atualize a BIOS pelo Windows.** A Samsung só distribui a atualização por ele.
- **Apague as digitais do Windows Hello.** Elas ficam guardadas no chip do leitor, e não no disco.
- **Exporte os drivers**, num terminal do Windows como administrador, para um pendrive: `pnputil /export-driver * D:\drivers`. Algum driver da comunidade pode precisar de arquivos deles no futuro.

## 1. Vídeo e o `nomodeset` da instalação

O instalador pode não mostrar imagem sem `nomodeset` na linha de boot. Instalado, o sistema funciona normalmente com o driver `xe`, mas **o instalador copia o `nomodeset` para o sistema instalado**. Com ele, o login aparece e o desktop fica com a tela preta depois da senha.

Se você precisou do `nomodeset` para instalar, tire-o depois:

```bash
# Fedora (Workstation, KDE e outras edições tradicionais)
sudo grubby --update-kernel=ALL --remove-args=nomodeset

# Fedora Atomic (Silverblue, Kinoite, Bazzite, Aurora...)
sudo rpm-ostree kargs --delete=nomodeset

# Ubuntu e derivados: tire 'nomodeset' da linha GRUB_CMDLINE_LINUX_DEFAULT
sudoedit /etc/default/grub
sudo update-grub
```

Confira depois do reboot: `cat /proc/cmdline` não deve ter `nomodeset`, e `ls -l /sys/class/drm/card*/device/driver` deve apontar para `xe`.

### 1.1 Riscos coloridos na tela (PSR)

No kernel **7.3.8** aparecem riscos horizontais coloridos ao mexer o mouse e em qualquer atualização da tela. No 7.3.6 isso não acontecia. A causa é o PSR (*Panel Self Refresh*), em que o painel guarda o último quadro e atualiza só o que mudou. O código de PSR do driver mudou no 7.3.7 e no 7.3.8. Nos dois kernels, o `dmesg` mostra `Selective fetch area calculation failed in pipe A`.

O que resolve é desligar o PSR:

```bash
# Fedora (Workstation, KDE e outras edições tradicionais)
sudo grubby --update-kernel=ALL --args=xe.enable_psr=0

# Fedora Atomic
sudo rpm-ostree kargs --append=xe.enable_psr=0

# Ubuntu e derivados: acrescente xe.enable_psr=0 em GRUB_CMDLINE_LINUX_DEFAULT
sudoedit /etc/default/grub
sudo update-grub
```

O custo é um pouco mais de bateria com a tela parada. Para testar antes de gravar, no menu do GRUB aperte `e`, acrescente o argumento no fim da linha `linux` e inicie com `Ctrl+X`: vale só para aquele boot.

**Não use `xe.enable_psr2_sel_fetch=0`.** Ele parece a opção mais suave, porque desliga só a atualização parcial, mas aqui deixou a tela de login preta, só com o cursor: o PSR congelou no último quadro. `Ctrl+Alt+F2` abre um console para desfazer.

A cada kernel novo, vale testar sem o argumento, pelo GRUB. Se os riscos não voltarem, tire-o de vez (`--remove-args` no `grubby`, `--delete` no `rpm-ostree`).

## 2. Som

Controladora SoundWire, codec Cirrus CS42L45 e quatro amplificadores CS35L57 (dois woofers e dois tweeters). A placa aparece como `Samsung-GalaxyBook6Pro`.

O que precisa:

- **Kernel ≥ 7.2.12, ou ≥ 7.3.0.** O 7.2.11 tem uma regressão em que a placa de som não sobe, com `ASoC: CODEC DAI cs35l56-ot25 not registered` no `dmesg` ([thesofproject/linux#5984](https://github.com/thesofproject/linux/issues/5984)). A ISO oficial do Fedora 45 vem com o 7.2.11. Use uma *respin* ([dl.fedoraproject.org/pub/alt/live-respins/](https://dl.fedoraproject.org/pub/alt/live-respins/)) ou atualize logo depois de instalar.
- **linux-firmware com os arquivos `cirrus/cs35l57-b2-dsp1-misc-144dc1de*`.** O de 2026-11-24 já tem. A calibração dos alto-falantes vem da NVRAM da BIOS, e por isso sobrevive à remoção do Windows.
- **alsa-ucm-conf 1.2.16.1** ou mais novo. Versões antigas só mostravam o microfone interno como "Jack Microphone" ([alsa-ucm-conf#934](https://github.com/alsa-project/alsa-ucm-conf/issues/934)). Na 1.2.16.1 ele aparece como "Microphones" e já vem como entrada padrão.

Para conferir:

```bash
ls /lib/firmware/cirrus/ | grep 144dc1de     # firmware dos amplificadores
cat /proc/asound/cards                        # Samsung-GalaxyBook6Pro
wpctl status                                  # "Microphones" em Sources
pw-record --channels 2 /tmp/teste.wav         # fale algo, Ctrl+C, e ouça:
pw-play /tmp/teste.wav
```

Num Ubuntu com kernel mais antigo que 7.2.12, o caminho é um kernel mais novo (HWE ou mainline) antes de investigar outra coisa.

## 3. Leitor de digital

Leitor Egis/LighTuning **ETU906Axx-E, USB `1c7a:05d5`**, no botão de ligar. Ele faz *match-on-chip* com SDCP: a digital fica no chip, e o chip assina o resultado.

**Por que não funciona direto:** a libfprint oficial (1.94.100) não conhece o ID, e o driver `egismoc` dela não implementa SDCP, que este leitor exige. O pedido no upstream é a [issue #899](https://gitlab.freedesktop.org/libfprint/libfprint/-/work_items/899). O que funciona é:

- o fork com SDCP [azishio/libfprint-fmv-etu906axx-e](https://github.com/azishio/libfprint-fmv-etu906axx-e), no commit `7a1bfc4`;
- mais o patch da comunidade para este firmware ([gist](https://gist.github.com/Anzeroth/6c48b26c390cef810d9142d710c9e063)), também guardado no repositório do Arkmos em [`build_files/libfprint-etu906/galaxybook6-05d5.patch`](../build_files/libfprint-etu906/galaxybook6-05d5.patch). O SHA-256 dele é `66a572785e666c7f5969578521dafad7c9f4d6f04b191135513972ec0fcfc598`.

A biblioteca compilada fica **privada**: só o `fprintd` a usa, e a libfprint da distribuição continua no lugar.

Testado em: Fedora 45, fprintd 1.94.5, kernel 7.3.6. Cadastro com 21 toques, verificação aceitando o dedo cadastrado e recusando outro, `sudo` com a digital.

### 3.1 Instalar o fprintd

```bash
# Fedora
sudo dnf install fprintd fprintd-pam

# Ubuntu e derivados
sudo apt install fprintd libpam-fprintd
```

### 3.2 Compilar a libfprint

```bash
# Dependências — Fedora
sudo dnf install git meson gcc gcc-c++ glib2-devel libgusb-devel openssl-devel \
    json-glib-devel pixman-devel cairo-devel libgudev-devel systemd-devel

# Dependências — Ubuntu e derivados
sudo apt install git curl meson ninja-build pkgconf build-essential \
    libglib2.0-dev libgusb-dev libssl-dev libjson-glib-dev

git clone https://github.com/azishio/libfprint-fmv-etu906axx-e.git
cd libfprint-fmv-etu906axx-e
git checkout 7a1bfc4b208c2f34a0a60ebe10edf5ddfffe235b
curl -LO https://gist.githubusercontent.com/Anzeroth/6c48b26c390cef810d9142d710c9e063/raw/fmv-etu906-05d5-galaxybook6.patch
sha256sum fmv-etu906-05d5-galaxybook6.patch     # tem que dar 66a57278...c598
git apply fmv-etu906-05d5-galaxybook6.patch

meson setup build --prefix=/usr --buildtype=release -Ddrivers=egismoc \
    -Dintrospection=false -Ddoc=false -Dudev_rules=disabled -Dudev_hwdb=disabled
meson compile -C build
meson test -C build        # egismoc e fpi-sdcp têm que passar
```

### 3.3 Instalar como biblioteca privada do fprintd

```bash
sudo install -D -m 0755 build/libfprint/libfprint-2.so.2.0.0 \
    /usr/local/lib/libfprint-etu906/libfprint-2.so.2.0.0
sudo ln -sf libfprint-2.so.2.0.0 /usr/local/lib/libfprint-etu906/libfprint-2.so.2

sudo mkdir -p /etc/systemd/system/fprintd.service.d
printf '[Service]\nEnvironment=LD_LIBRARY_PATH=/usr/local/lib/libfprint-etu906\n' |
    sudo tee /etc/systemd/system/fprintd.service.d/etu906.conf
```

**No Fedora, ajuste o rótulo do SELinux.** Use `install`, e não `cp -a`, para copiar a biblioteca. Mesmo assim, rode:

```bash
sudo semanage fcontext -a -t lib_t '/usr/local/lib/libfprint-etu906(/.*)?'
sudo restorecon -Rv /usr/local/lib/libfprint-etu906
ls -Z /usr/local/lib/libfprint-etu906      # os dois arquivos com lib_t
```

Sem isso, o SELinux nega a leitura ao `fprintd`, e o sistema carrega **em silêncio** a libfprint da distribuição. O sintoma é `No devices available`, e só o `journalctl -b | grep 'avc:.*fprintd'` mostra a causa. No Ubuntu não há SELinux, e esse passo não existe.

Depois:

```bash
sudo systemctl daemon-reload
sudo systemctl restart fprintd
journalctl -u fprintd -b | grep 'libfprint version'   # tem que ser 1.94.9, a do fork
```

Se ainda aparecer a versão da distribuição, ou se o `fprintd-list` der erro de polkit ("Action net.reactivated.fprint.device.verify is not registered"), o polkit e o D-Bus ainda não leram os arquivos recém-instalados. Um reboot resolve.

### 3.4 O certificado vencido do sensor

O primeiro cadastro falha com:

```text
OpenSSL error verifying model certificate: certificate has expired [...
notAfter=Jan 24 19:27:43 2026 GMT; SHA256=6af78bfe06cb6ab4ed18eac6d19c4b7d960663052d40fb2541dfba3a575591bb;
subject=CN=Secure BIO Sensor; issuer=CN=Windows Hello 2096ADCC CA 2021,O=Microsoft Corporation,C=US]
```

O certificado de modelo gravado no sensor venceu em janeiro de 2026. Todo o resto da cadeia é válido. O fork aceita um certificado vencido **só se ele for fixado pelo hash**. Confira se o `SHA256=` da sua mensagem é exatamente `6af78bfe06cb6ab4ed18eac6d19c4b7d960663052d40fb2541dfba3a575591bb`: foi o mesmo no Book6 Pro e no Book6 Ultra. Só então rode:

```bash
printf '[Service]\nEnvironment=LIBFPRINT_SDCP_EXPIRED_MODEL_SHA256=6af78bfe06cb6ab4ed18eac6d19c4b7d960663052d40fb2541dfba3a575591bb\n' |
    sudo tee /etc/systemd/system/fprintd.service.d/etu906-expired-model.conf
sudo systemctl daemon-reload
sudo systemctl restart fprintd
```

Se o hash for outro, **não** fixe: é outro certificado, e vale investigar antes.

### 3.5 Cadastrar e verificar

```bash
fprintd-enroll -f right-index-finger    # 21 toques; até 60 s entre um e outro
fprintd-list "$USER"
fprintd-verify -f right-index-finger    # com o dedo cadastrado: verify-match
fprintd-verify -f right-index-finger    # com outro dedo: verify-no-match
```

Encostar só metade do dedo no botão dá `verify-no-match`. No log (`journalctl -u fprintd -b`), uma verificação boa mostra `SDCP AuthorizedIdentity verified successfully`: o resultado veio assinado pelo chip.

O firmware escreve milhares de linhas de log no mesmo canal do aviso de dedo no sensor. É isso que o patch trata, e o `Ignoring firmware log message` no journal é esperado.

### 3.6 Usar a digital no sistema

```bash
# Fedora (inclusive KDE): sudo, login e telas de bloqueio que usam o system-auth
sudo authselect enable-feature with-fingerprint

# Ubuntu e derivados
sudo pam-auth-update --enable fprintd
```

Isso liga a digital em tudo o que usa a pilha padrão do PAM. Duas consequências:

- **Login pela digital não destrava o chaveiro** (GNOME Keyring ou KWallet), porque o chaveiro é aberto com a senha. Muita gente deixa o login por senha e usa a digital no `sudo` e na tela de bloqueio.
- **Telas que pedem só a senha** podem ficar esperando o dedo antes de aceitar a senha. O GDM (GNOME) e a tela de bloqueio do KDE costumam ter um fluxo separado para a digital. Em gerenciadores de login mais simples, teste antes de depender disso.

O Arkmos usa a digital só no `sudo`, com esta linha logo depois do `#%PAM-1.0` do `/etc/pam.d/sudo`:

```text
auth       sufficient   pam_fprintd.so max-tries=3 timeout=15
```

### 3.7 Para desfazer

```bash
sudo rm -r /usr/local/lib/libfprint-etu906 /etc/systemd/system/fprintd.service.d/etu906*.conf
sudo systemctl daemon-reload
sudo systemctl restart fprintd
# e, se ligou: sudo authselect disable-feature with-fingerprint   (Fedora)
#              sudo pam-auth-update --disable fprintd              (Ubuntu)
```

Atualizações da distribuição não mexem nessa biblioteca privada. Se um dia o upstream aceitar o leitor ([issue #899](https://gitlab.freedesktop.org/libfprint/libfprint/-/work_items/899)), é só desfazer e usar a da distribuição.

## 4. Câmera

**Ainda não funciona.** O IPU7 carrega com o firmware certo (`intel/ipu/ipu7ptl_fw.bin`), mas o sensor é o SmartSens SC200PC (ACPI `SSLC2000`), e o kernel não tem driver para ele. O `dmesg` mostra `intel-ipu7: no subdev found in graph`, e a imagem fica preta. Os dispositivos `OVTI08F4` que aparecem no ACPI estão desligados (status 0) e não são a câmera.

Existem drivers da comunidade, ainda não testados aqui:

- [z4ziggy/galaxybook6-camera](https://github.com/z4ziggy/galaxybook6-camera): o mais ativo, com instruções para Fedora;
- [Liukskywalkerr/sc200pc-linux](https://github.com/Liukskywalkerr/sc200pc-linux);
- [intel/ipu7-drivers#73](https://github.com/intel/ipu7-drivers/issues/73).

Os dois instalam um `ipu-bridge.ko` próprio por DKMS. Só um deles pode estar instalado de cada vez. Este guia será atualizado quando um deles for testado.

## 5. Tela

O painel é 2880x1800 a 120 Hz, com 340x220 mm. Os ambientes gráficos escolhem escala entre 1,5 e 2. Se a tela de login aparecer maior que o desktop, é a escala do gerenciador de login, e não resolução baixa.
