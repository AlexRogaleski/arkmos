# Arkmos

Sistema operacional pessoal e reprodutível baseado em Fedora bootc, desenvolvido para facilitar instalações, reinstalações e manutenção de uma estação de trabalho Linux personalizada.

> **Status:** Em desenvolvimento
> **Versão atual:** 0.10.0
> **Base:** Universal Blue, Fedora 45 bootc
> **Compositor:** Niri
> **Shell do desktop:** Dux
> **Bootloader atual de testes:** GRUB
> **Filesystem:** Btrfs

Este documento registra arquitetura, decisões e estado. Para uso — construir, testar, instalar, atualizar — ver o [README.md](README.md).

---

# 1. Visão do Projeto

O Arkmos é uma imagem de sistema operacional Linux personalizada, baseada no Fedora bootc, criada para uso pessoal.

O objetivo principal não é criar uma distribuição Linux pública, mas manter uma definição declarativa e versionada da estação de trabalho, permitindo reconstruí-la de maneira previsível quando necessário.

A ideia central é:

```text
Código-fonte
     ↓
Containerfile
     ↓
Imagem Arkmos
     ↓
bootc install / bootc upgrade
     ↓
Sistema operacional
     ├── Niri
     ├── Dux
     ├── GTK/Qt
     ├── ferramentas de desenvolvimento
     ├── containers
     └── aplicações
```

O sistema deve ser versionado utilizando Git, permitindo acompanhar a evolução da configuração e reproduzir instalações futuras.

---

# 2. Objetivos

## 2.1 Objetivo principal

Criar uma estação de trabalho Linux pessoal baseada em Fedora bootc, com configuração reproduzível e personalizada.

## 2.2 Objetivos específicos

- Utilizar Fedora bootc como base, através das imagens do Universal Blue.
- Utilizar Btrfs como filesystem raiz.
- Utilizar Niri como compositor Wayland.
- Utilizar Dux como shell/desktop shell.
- Ter configuração personalizada do ambiente gráfico.
- Utilizar português do Brasil como locale padrão.
- Utilizar teclado brasileiro ABNT2.
- Utilizar `America/Sao_Paulo` como timezone.
- Disponibilizar ferramentas de desenvolvimento.
- Utilizar Podman como infraestrutura de containers.
- Manter Docker real para compatibilidade com Laravel Sail.
- Utilizar Distrobox para ambientes específicos.
- Separar sistema operacional de dados pessoais.
- Permitir reinstalação rápida e previsível.
- Manter a configuração versionada no Git.
- Publicar a imagem em registry, para que a atualização seja `bootc upgrade`.
- Testar as imagens em máquina virtual antes da instalação em hardware real.

---

# 3. Princípios do Projeto

## 3.1 Reprodutibilidade

A configuração do sistema deve estar declarada no código sempre que possível.

Alterações importantes devem ser versionadas através do Git.

## 3.2 Imutabilidade

O sistema operacional deve ser tratado como uma imagem.

Preferência:

```text
Alterar código
      ↓
Construir nova imagem
      ↓
Verificar
      ↓
Testar em VM
      ↓
Instalar/atualizar
```

Em vez de depender de dezenas de alterações manuais após a instalação.

## 3.3 Separação entre sistema e usuário

O sistema operacional pertence à imagem. Os dados pessoais pertencem ao usuário.

```text
Imagem Arkmos
├── Sistema
├── Serviços
├── Niri
├── Shell
└── Ferramentas

/home
├── Projetos
├── Documentos
├── Downloads
└── Configurações do usuário
```

## 3.4 O que está em `/usr`, e o que pode estar em `/etc`

Duas regras estruturais do modelo bootc, que valem para tudo em `files/`:

- **Nada em `/usr/local` nem `/opt`.** Ambos são symlink para `/var` neste tipo de imagem, e o bootc só popula `/var` na primeira instalação. Conteúdo colocado lá nunca mais seria atualizado por `bootc upgrade`.
- **Configuração em `/usr`, não em `/etc`.** `/etc` passa por merge de três vias e, uma vez modificado localmente, deixa de receber atualizações da imagem.

O que está em `/etc` está por exigência de quem lê o arquivo, e não por conveniência:

```text
/etc/locale.conf        locale.conf(5) só lê de /etc
/etc/vconsole.conf      vconsole.conf(5) só lê de /etc
/etc/localtime          localtime(5) só lê de /etc
/etc/hostname           lido pelo systemd em /etc
/etc/greetd/            o greetd procura sua configuração em /etc
/etc/xdg-desktop-portal/ caminho de configuração dos portais
```

Conteúdo destinado a `/var` não é assado na imagem: é declarado em `tmpfiles.d` e reconciliado a cada boot.

## 3.5 Testes antes do hardware real

Toda alteração significativa deve ser testada inicialmente em máquina virtual.

Ambiente atual de desenvolvimento/teste:

- Aurora (Universal Blue)
- Podman
- QEMU
- KVM
- OVMF/UEFI

---

# 4. Arquitetura

```text
        ┌─────────────────────────────────┐
        │  Universal Blue / Fedora bootc  │
        └────────────────┬────────────────┘
                         │
                         ▼
              ┌─────────────────────┐
              │        Btrfs        │
              └──────────┬──────────┘
                         │
                         ▼
              ┌─────────────────────┐
              │ Dux Greeter (greetd)│
              └──────────┬──────────┘
                         │
                         ▼
              ┌─────────────────────┐
              │        Niri         │
              └──────────┬──────────┘
                         │
                         ▼
              ┌─────────────────────┐
              │         Dux         │
              └──────────┬──────────┘
                         │
            ┌────────────┼────────────┐
            ▼            ▼            ▼
         GTK apps    Qt apps     Wayland apps
```

---

# 5. Base do Sistema

## 5.1 Universal Blue

O Arkmos parte das imagens do [Universal Blue](https://universal-blue.org), o projeto por trás de Bluefin, Aurora e Bazzite.

A parte mais cara de uma imagem Fedora bootc para desktop é a pilha de drivers — em especial os módulos NVIDIA compilados e **assinados**, sem os quais não existe Secure Boot com driver proprietário. O Universal Blue mantém essa engrenagem e a entrega pronta. Partir dela é o que torna este projeto viável para uma pessoa só.

Repositório da base: <https://github.com/ublue-os/main>

Os componentes `ublue-os-*` que vêm na imagem estão sob MIT (`akmods-addons`, `nvidia-addons`) e Apache-2.0 (`signing`, `update-services`, `just`, `luks`, `udev-rules`).

## 5.2 Uma imagem

A versão major do Fedora permanece explícita, e a base é parametrizada por `ARG BASE_IMAGE`:

```text
arkmos          ghcr.io/ublue-os/base-main:45      ~8,8 GB, sem pilha NVIDIA
```

Até 2026-12 havia também a `arkmos-nvidia`, sobre a `base-nvidia:45`, com a mesma árvore `files/` e o mesmo `Containerfile`. Foi descontinuada (seção 24).

## 5.3 Histórico da base

```text
0.1.0 – 0.7.0    quay.io/fedora/fedora-bootc:44
0.8.0 – 0.10.0   ghcr.io/ublue-os/base-main:44 (+ variante nvidia)
0.11.0 –         ghcr.io/ublue-os/base-main:45 (+ variante nvidia até 2026-12)
```

Motivo da saída do `fedora-bootc`: ele é o tier "standard", voltado a servidor headless — não é uma base mínima nem uma base de desktop, e a pilha gráfica e de drivers teria de ser construída inteira.

---

# 6. Filesystem

Filesystem raiz padrão:

```text
Btrfs
```

Configuração:

```text
files/usr/lib/bootc/install/00-arkmos.toml
```

Conteúdo:

```toml
[install.filesystem.root]
type = "btrfs"
```

A raiz em Btrfs é declarada em dois lugares, porque cada caminho de instalação lê um deles: este arquivo vale para o `bootc install to-disk` e para o kickstart que o builder gera; com o kickstart próprio da ISO, o builder deixa de gerar o particionamento, e quem declara o Btrfs é o `autopart --nohome --type=btrfs` do `iso-config.toml` (seção 31). O `--nohome` é o certo num sistema ostree: `/home` é link para `/var/home`, e um volume separado para `/home` ficaria órfão.

## O que o Btrfs acrescenta aqui — e o que não acrescenta

O snapshot, num sistema de pacotes como o Arch, é a única rede de segurança do sistema: uma atualização quebra e você **boota dentro de um snapshot** do subvolume raiz. É o que o Omarchy monta com o Snapper e o bootloader.

Aqui esse papel já está coberto, e por um mecanismo mais forte. Cada `bootc upgrade` cria uma deployment nova e deixa a anterior intacta no disco; `bootc rollback` volta em um reboot. Não é cópia de arquivos, é a própria unidade de instalação — e o `/usr` é read-only com composefs, então não existe o acúmulo de mudança local que o snapshot protege. Bootar dentro de um snapshot não faz sentido no Arkmos: quem manda no boot são as deployments do ostree, não subvolumes.

O que o rollback do bootc **não** cobre é o `/var`, que é compartilhado entre deployments e atravessa o rollback sem mudar. E é ali que ficam os dados: `/var/home`, `/var/lib/flatpak` (aplicativos e o estado deles), `/var/lib/docker` (volumes do Sail), `/var/lib/containers` (Distrobox). Esse é o recorte onde o snapshot ganha valor: uma pasta apagada por engano, um volume corrompido, uma atualização de Flatpak que estraga os dados do aplicativo.

Daí o escopo, nesta ordem de valor:

- **backup do `/var/home` para fora da máquina** — snapshot não sobrevive à morte do SSD, a um `mkfs` errado nem a roubo;
- **snapshots de `/var/home`**, com retenção curta, para desfazer engano em segundos;
- nada de integração snapshot↔bootloader, que é resposta para um problema que este sistema não tem.

A escolha do filesystem é a parte irreversível, e já está feita do lado certo: a imagem instala em Btrfs e traz o `btrfs-progs`. Os snapshots entram depois, na máquina, sem reinstalar.

**O layout, medido na instalação pela ISO em 2026-09-23:** um único subvolume.

```text
$ findmnt -no SOURCE,FSTYPE /sysroot
/dev/vda3[/root] btrfs

$ sudo btrfs subvolume list /sysroot
ID 256 gen 316 top level 5 path root
```

O `autopart --nohome --type=btrfs` do kickstart cria só o `root`, e o `/var/home` mora dentro dele. Um snapshot desse subvolume levaria o `/ostree` inteiro junto — as deployments, e não apenas os dados. Para o recorte da seção anterior (snapshots de `/var/home`), o `/var/home` precisa de subvolume próprio, o que dá para fazer depois movendo o conteúdo, ou no particionamento manual da instalação.

Note o alvo: `/sysroot`. A raiz de um sistema bootc é um overlay do composefs, e `btrfs subvolume list /` responde `not a btrfs filesystem` mesmo num disco Btrfs.

**No hardware, o subvolume se chamou `root00`**, e não `root`. O notebook tem um segundo NVMe com uma instalação Btrfs anterior, e o instalador deu um nome que não colidisse. Nada depende do nome, mas é ele que aparece no `rootflags=` — então não dá para assumir `subvol=root` em comando nenhum.

## Compressão: no `rootflags`, e não no fstab

O Anaconda grava no `/etc/fstab` uma linha para `/` com `subvol=...,compress=zstd:1,ro`. Num sistema bootc isso não funciona: o `/` é o overlay do composefs, o `systemd-remount-fs` tenta remontá-lo com opções de Btrfs, e o overlay recusa:

```text
mount: /: fsconfig() failed: overlay: No changes allowed in reconfigure.
```

A unit falha em todo boot, e o pior não é ela: a compressão só existia nessa linha, e por isso **nunca era aplicada**. O `/sysroot` e o `/var` montavam sem `compress`. Visto na primeira instalação em hardware, em 2026-09-24.

A correção tira a linha de `/` do fstab — o `bootc install to-disk` também não a grava — e leva a opção para o `rootflags=` do kernel, que é com o que o initramfs monta o `/sysroot`. No Btrfs, `compress` vale para o sistema de arquivos inteiro, então cobre o `/var` e o `/var/home` junto. O ostree carrega os argumentos de kernel de uma deployment para a seguinte, e a correção sobrevive ao `bootc upgrade`.

Nas mídias novas, quem faz isso é o `%post` do kickstart (seção 31). Numa máquina já instalada por ISO anterior:

```bash
sudo sed -i '\|^UUID=[^ ]* / btrfs |d' /etc/fstab
sudo rpm-ostree kargs --delete=rootflags=subvol=<subvol> \
    --append=rootflags=subvol=<subvol>,compress=zstd:1
```

com o `<subvol>` que aparece em `cat /proc/cmdline`. O `--replace` não serve aqui: ele aceita a forma `CHAVE=ANTIGO=NOVO`, e o `=` de dentro de `subvol=` faz ele procurar um `rootflags=subvol` que não existe. A compressão vale para o que for escrito depois; o que já está no disco fica como está.

---

# 7. Bootloader

```text
GRUB
```

É o bootloader da base, e é com ele que o bootc se integra: as entradas de deployment, o `bootc upgrade` e o `bootc rollback` passam por ele, e isso já está validado em VM (seção 35.2).

O Limine constou como objetivo futuro até 2026-09-22, quando saiu do plano. Trocar de bootloader num sistema em que o bootc cuida das entradas de boot é risco sem ganho: o GRUB da base vem configurado e testado, inclusive no caminho de rollback, e a única coisa que o Arkmos acrescenta é mascarar a `grub-boot-success`, que não faz sentido aqui (seção 33).

---

# 8. Ambiente Gráfico

## 8.1 Compositor

```text
Niri 26.04
```

Configuração:

```text
files/etc/niri/config.kdl
```

Personalizações em relação à configuração de exemplo:

- nenhum `spawn-at-startup` para o shell: o Dux sobe pelo `dms.service` (seção 8.2), e é ele também o agente polkit;
- `Mod+T` abre o Foot, e `Mod+E` o Dux Files (`dfiles open --new-window`) — o `E` de *explorer*, o mesmo atalho do Windows e de boa parte dos desktops Linux;
- `Mod+B` abre o Chrome, `Mod+N` as notificações do Dux e `Mod+A` a central de controle (Wi-Fi, Bluetooth, som). Até o Noctalia, o `Mod+N` abria a central, que lá incluía as notificações;
- `Mod+Shift+E` abre o menu de sessão do Dux (desligar, reiniciar, suspender, sair), no lugar do `quit` do niri, que continua no `Ctrl+Alt+Delete`;
- `Mod+D` e `Mod+Space` abrem o lançador do Dux, e `Super+Alt+L` bloqueia a tela pelo Dux. Os atalhos chamam o shell por IPC (`dms ipc call spotlight toggle`, `lock lock`, `control-center toggle`, `powermenu toggle`). A configuração de exemplo apontava para o fuzzel e o swaylock, dois programas à parte;
- `Super+Shift+3` anota a tela inteira e `Super+Shift+4` uma região, os atalhos do macOS (seção 25);
- `Mod+Shift+A` mostra o overlay de atalhos do niri. O padrão do niri é `Mod+Shift+/`, que continua, mas no ABNT2 do Galaxy Book não há tecla de barra (a `/` é `AltGr+Q`), e o atalho ficava inalcançável; o `A` é de *atalhos*;
- `Mod` + botões laterais do mouse (voltar/avançar) trocam de coluna, como `Mod+←`/`Mod+→`: dá para alternar entre os programas só com o mouse, segurando o Super. Ligados direto como botões do mouse no niri, e não remapeados para setas, então sem o Super continuam voltar/avançar no navegador. Testado com um Attack Shark R1 em 2026-10-13;
- anel de foco de 3 px, com gradiente do azul ao roxo de destaque do Tokyo Night, e cantos arredondados de 8 px em todas as janelas, com `clip-to-geometry` para o conteúdo ser recortado no mesmo raio — sem ele o arredondamento fica só na moldura e o conteúdo aparece quadrado nos cantos. A mesma regra tem `draw-border-with-background false`: por padrão o niri pinta o anel de foco como um retângulo sólido atrás da janela, e o terminal e o Nautilus, translúcidos, ficavam opacos justamente quando focados;
- `prefer-no-csd` ligado;
- assistentes pequenos abrem flutuando no centro, e não como coluna de meia tela: Conexões de rede, wdisplays, a janela do modo dos monitores (zenity), o assistente de impressão e a Calculadora. Os ids foram conferidos com `niri msg windows`, abrindo cada um — o do wdisplays e o do zenity não são os que o binário sugere (`wdisplays` e `zenity`, e não `network.cycles.wdisplays` e `org.gnome.Zenity`). Outro aplicativo entra com mais um `match`, na imagem ou no `~/.config/niri/local.kdl` da conta;
- programas de uso longo abrem com a coluna maximizada (`open-maximized`, o mesmo estado do `Mod+F`), e não em meia tela: Chrome, VS Code, OnlyOffice e Hylki. É a maximização com gaps e barra do Dux, e não tela cheia; o `Mod+F` volta a coluna para a largura padrão. O do OnlyOffice é `ONLYOFFICE`, e não o id do Flatpak. Ele roda pelo XWayland e, com a barra de título própria (`titlebar=custom`, o padrão), desenha uma moldura com margem transparente por dentro da coluna, mesmo maximizado até as bordas; com "usar barra de título do sistema" (`titlebar=system` no `DesktopEditors.conf` da conta, semeado pelo `/etc/skel`, seção 26.1) ele ocupa a coluna inteira. O Hylki fica na conta (seção 25), mas a regra está na imagem: sem o aplicativo, ela simplesmente não casa com nada. Diálogos com janela própria abrem flutuando pela heurística do niri, e o `open-maximized` não os alcança;
- as janelas do próprio Dux (`dev.duxlabs.shell`: a central de configurações e o bloco de notas) abrem flutuando, e o Satty (`com.gabm.satty`), da captura com anotação, também;
- dois `include optional=true` para a conta: `~/.config/niri/cursor.kdl`, que o `ujust arkmos-cursor` escreve, logo depois do bloco `cursor`, e `~/.config/niri/local.kdl` no fim, para ajustes próprios (atalhos, monitores) que vencem o resto. O `~/.config/niri/config.kdl` do skel inclui a configuração da imagem; um sem esse include a **substitui** inteira, e a conta deixa de receber as atualizações dela (seção 26.1).
- o mesmo `config.kdl` do skel inclui, depois da imagem, o que a central de configurações do Dux grava em `~/.config/niri/dms/` (telas, atalhos, layout, alt-tab, regras de janela, cursor, entrada, animações e o papel de parede desfocado), todos com `optional=true` e por caminho relativo, porque o Dux não expande o `~`. O `colors.kdl` dele fica de fora: o anel de foco é o do Arkmos. O `just check` valida o skel sem esses arquivos e com eles.

O terminal tem fundo levemente translúcido (`alpha=0.9` em `[colors-dark]`, declarado depois do include do tema para vencê-lo). A seção é `[colors-dark]`, e não `[colors]`: o foot 1.27 depreciou a segunda e abria imprimindo o aviso em cima do prompt; com `initial-color-theme=dark`, é a seção escura que vale. O `foot --check-config` sai com zero mesmo quando avisa de algo depreciado, então o `just check` reprova pela presença do aviso, e não pelo código de saída. O niri não desfoca o que está atrás, então o que aparece é o papel de parede; o `alpha-mode` fica no padrão, que aplica a translucidez só às células com a cor de fundo padrão, deixando texto selecionado e blocos coloridos sólidos.

O `prefer-no-csd` faz o niri anunciar decoração do lado do servidor e desenhar ele mesmo a borda e o anel de foco. Sem ele, cada aplicativo desenha a própria barra de título com o tema que conseguir adivinhar — ver seção 9.

O agente polkit é o próprio Dux, que registra o dele ao subir. O `mate-polkit`, que até o Noctalia subia pelo `spawn-at-startup` do niri, saiu: dois agentes disputariam o registro e um dos dois falharia. Sem agente nenhum, toda autorização falha sem mostrar janela nem erro; o `just check` confere que sobra um só.

Validação (roda no `just check` e no CI):

```bash
niri validate --config /etc/niri/config.kdl
```

## 8.2 Shell/Desktop Shell

```text
Dux 2.1.2 (DMS)          shell: barra, dock, lançador, central, notificações,
                         papel de parede, bloqueio, agente polkit
Dux Files 2.1.2          gerenciador de arquivos e seletor de arquivos (seção 25.1)
Dux Calendar 2.1.2       agenda
Dux Search 2.1.1         busca de arquivos do lançador
Dux Greeter 2.1.2        tela de login (seção 8.3)
quickshell 0.3.2, matugen 4.2.0
```

O Dux é o DankMaterialShell (DMS) com outro nome, escrito em QML sobre o Quickshell. Os pacotes vêm dos COPRs do projeto (`duxlabs/dms` e `duxlabs/dux-repo`), declarados com `enabled=0` e ligados só no `dnf install` do build, com a versão fixada: a tradução depende dela (seção 11.2). Substituiu o Noctalia 5.0.1 em 2026-12 — ver a seção 34 para o histórico, e a 35.2 para o que ainda precisa ser revalidado no hardware.

Sobe pelo `dms.service` (unit de usuário do pacote, `WantedBy=graphical-session.target`, `Restart=on-failure`), habilitado para todo usuário com `systemctl --global enable`, junto com o `dcal.service` (agenda); o `dsearch.service` entra como `Wants`. Não sobe pelo `spawn-at-startup` do niri pelo mesmo motivo que levou o Noctalia a virar serviço: iniciado pelo niri, o shell ficava num scope junto com todo app aberto pelo lançador, e quando o OOM do kernel matou um processo do VSCode o systemd parou o scope inteiro, levando o shell junto. Um drop-in (`dms.service.d/`) acrescenta `OOMPolicy=continue`.

O `dms` tem comandos que reescreveriam o `/etc` por cima da imagem e o tirariam do alcance das atualizações: `dms setup` e `dms greeter install`, `enable` e `uninstall`. A `/usr/share/dms/cli-policy.json` os bloqueia, com uma mensagem dizendo por quê, e o `just check` confere.

## 8.3 Login

```text
greetd 0.10.3  +  Dux Greeter 2.1.2 (dms-greeter), dentro de um niri próprio
```

O greetd continua sendo o gerenciador; o greeter é o do Dux, escrito para acompanhar o shell: a tela de login usa o tema, o papel de parede e o relógio do desktop, levados pelo `dms-greeter sync`. Ele roda dentro de um niri dedicado, e não de um compositor próprio:

```toml
# /etc/greetd/config.toml
[default_session]
command = "/usr/bin/dms-greeter --command niri -C /etc/greetd/niri.kdl -c /usr/share/arkmos/dux/greeter"
user = "greeter"
```

- `--command niri -C /etc/greetd/niri.kdl`: o niri da tela de login, com teclado `br` e Num Lock (sem isso o login nasce em `us`, e é a única tela do sistema onde não há retorno visual do que foi digitado), toque para clicar, o cursor Bibata e os cantos ativos desligados. O `dms-greeter` acrescenta a ele o comando que abre a interface. Como é o niri, a escala da tela de login é a que ele escolhe para o monitor, e não a do desktop;
- `-c /usr/share/arkmos/dux/greeter`: a interface traduzida (seção 11.2), no lugar da que vem embutida no binário.

`greetd-selinux` traz a política; sem ela o greetd esbarra no SELinux em modo enforcing.

### A conta é `greeter`, e precisa existir também em máquina já instalada

O Noctalia Greeter usava a conta `greetd`, a do pacote do Fedora. O Dux traz a dele, `greeter`, pelo `sysusers.d` do `dux-greeter`. Errar esse nome não produz erro de configuração: o greetd sobe, falha ao abrir a sessão, reinicia cinco vezes e termina em `start-limit-hit`. Como a unit tem `Conflicts=getty@tty1.service`, o getty já foi parado nesse ponto, e a vt1 fica preta com o cursor. O `just check` confere que a conta do `config.toml` existe.

Existir na imagem não basta. Quem troca para esta imagem com `bootc switch` já tem um `/etc/passwd`, que vence o dela, e o `systemd-sysusers.service` só roda quando o `/usr` é mais novo que o `/etc` (`ConditionNeedsUpdate`), o que num sistema ostree não acontece. O drop-in `systemd-sysusers.service.d/50-arkmos.conf` zera essa condição, e as contas de sistema que faltam são criadas a cada boot. O `just check` apaga a conta e confere que ela volta.

A `greetd` continua existindo: é a conta do tuigreet, o caminho de recuperação.

### Estado e aparência inicial

O greeter guarda o estado em `/var/cache/dms-greeter`, onde o `dms-greeter sync` grava o tema e o papel de parede de quem o rodou. A imagem semeia dois arquivos pelo `tmpfiles.d`, com `C`, que copia só o que falta:

```text
/usr/share/arkmos/dux/greeter-settings.json  →  /var/cache/dms-greeter/settings.json
/usr/share/arkmos/dux/greeter-session.json   →  /var/cache/dms-greeter/session.json
```

O primeiro traz o tema Tokyo Night da imagem, o relógio em 24 h, o cursor e o clima desligado na tela; o segundo, o papel de parede padrão e o modo escuro. Sem a semente, uma instalação nova abriria o login no tema padrão do Dux até alguém sincronizar. Um sync feito na máquina substitui os dois, e uma atualização da imagem não os desfaz.

**O rótulo SELinux.** O pacote declara para esse diretório o `cache_home_t`, que a política deixa o greeter gravar; criado por outro caminho, ele ficaria com o rótulo genérico, e a tela de login não conseguiria gravar o próprio estado — o mesmo problema que o Noctalia Greeter teve em `/var/lib` (seção 34). O build confere a regra do pacote com `matchpathcon`, e um `Z` no `tmpfiles.d` reaplica o rótulo a cada boot.

A conta do greeter tem o `xdg-desktop-portal` mascarado, reproduzindo o que o pacote do greetd faz para a `greetd`: um link para `/dev/null` em `~/.config/systemd/user/`, recriado pelo `tmpfiles.d` para sobreviver às atualizações.

### O PAM

O login passa pelo `/usr/lib/pam.d/greetd` do Fedora, que inclui o `system-auth`; nada a mudar. O chaveiro é destravado no login pelo `pam_gnome_keyring` (seção 10).

A digital no login é opção do Dux (Configurações → Greeter), desligada. Ligada, o `dms-greeter sync --auth` escreve o PAM do greetd com o `pam_fprintd`. Fica desligada porque o login pela digital não destrava o chaveiro (seção 10.1).

### Caminho de recuperação

Se o greeter gráfico falhar, o `OnFailure` entrega um login de texto na vt1. O drop-in e a `arkmos-login-fallback.service` só servem juntos: um `OnFailure` apontando para unit inexistente é aceito em silêncio pelo systemd, e o `just check` confere as duas peças. O tuigreet permanece instalado, com os argumentos em `/usr/libexec/arkmos-greeter`: trocar o `command` e o `user = "greetd"` no `config.toml` devolve um greeter que não depende de GPU nem de compositor.

## 8.4 Monitores

O niri não espelha uma tela na outra por conta própria; a wiki dele recomenda o `wl-mirror`, que mostra uma saída numa janela, posta em tela cheia na outra. Até 2026-09-28 a imagem não tinha nem isso nem um aplicativo de monitores, e o `Fn+F7` não fazia nada — o projetor da sala de aula ficou sem imagem (issue #3).

**Modo dos monitores, como o `Win+P`.** O `arkmos-display` abre uma janela (`zenity`) com **Duplicar**, **Estender**, **Só o monitor externo** e **Só o notebook**, ou aplica o modo passado como argumento (`arkmos-display duplicar`). A tela interna é a saída `eDP`/`LVDS`/`DSI`; a externa, a primeira outra conectada. Cada modo liga o que precisa antes de desligar o resto (`niri msg output <nome> on|off`), então em nenhum momento a sessão fica sem tela, e a mesma tecla reabre a janela mesmo com a tela do notebook apagada. Duplicar é o `wl-mirror --fullscreen-output <externo> <interno>`. Tudo vale até o próximo login: o `niri msg output` não grava nada.

Abre pelo `Super+P` e pelo `XF86Display` — o `Fn+F7` de notebook emite um ou outro, conforme o fabricante — e pelo item *Modo dos monitores* do menu.

**Resolução, posição, escala:** o `wdisplays`, gráfico, pelo protocolo wlr-output-management, que o niri implementa. Também não grava. O que for permanente vai num bloco `output "<nome>" { ... }` do `~/.config/niri/local.kdl` (seção 8.1), e os nomes saem de `niri msg outputs`.

---

# 9. Terminal

Terminal padrão:

```text
Foot 1.27.0
```

Atalho:

```text
Mod + T
```

Configuração de sistema:

```text
files/etc/xdg/foot/foot.ini
```

Fonte JetBrains Mono Nerd Font, paleta escura e barra de título desligada:

```ini
[csd]
preferred=none
size=0
```

Sem isso, o foot desenha a própria barra de título usando a cor de foreground padrão — **branca**, independentemente do esquema de cores. Era o que aparecia no primeiro teste em VM, e numa janela em tiling essa barra também não serve para nada. A correção principal é o `prefer-no-csd` do niri (seção 8.1); esta é a rede de segurança para o caso de o compositor pedir CSD assim mesmo.

A paleta é a `tokyonight-night`, um tema que o próprio pacote foot entrega, incluída pelo `foot.ini` — o Tokyo Night escolhido como identidade (seção 26.1). As cores do Zsh e do prompt são as cores nomeadas do terminal, então seguem o mesmo esquema sem configuração própria. Um `~/.config/foot/foot.ini` da conta substitui este arquivo por inteiro, porque o foot não mescla os dois: o do `/etc/skel` só tem um `include` dele (seção 26.1).

## 9.1 Neovim para uso geral

O Neovim da imagem vem configurado para editar de tudo sem montar nada: números de linha, mouse, a área de transferência do sistema, desfazer que sobrevive a fechar o arquivo, busca sem diferenciar maiúsculas, `:q` que pergunta se salva em vez de dar erro, o tema Tokyo Night do terminal, e o `mini.nvim` para o resto — explorador de arquivos, busca de arquivo e de texto, barra de status, autocompletar, pares de parênteses, e um painel que mostra as teclas possíveis depois de `Espaço`, `g`, `z` ou `Ctrl+W`. Os atalhos ficam na tecla `Espaço`: `e` explora, `f` busca arquivo, `/` busca texto, `r` abre os recentes, `w` salva; `Ctrl+S` salva em qualquer modo.

```text
files/etc/xdg/nvim/sysinit.vim           lido sempre, antes da conta
files/usr/share/nvim/site/lua/arkmos.lua a configuração em si
build_files/install-nvim-plugins.sh      tokyonight.nvim (Apache-2.0) e
                                         mini.nvim (MIT), fixados por commit
```

Mesmo modelo do zsh (seção 13.1): a imagem entrega o padrão e a conta tem a última palavra. O `sysinit.vim` de `/etc/xdg` é lido sempre, antes do `~/.config/nvim`; como o Neovim só lê o primeiro `sysinit.vim` que acha, o nosso carrega antes o do pacote do Fedora (que define o Python do Neovim), para não escondê-lo. As opções valem sempre; **plugins, tema e atalhos só entram quando a conta não tem `~/.config/nvim/init.lua`** (ou `init.vim`). Uma configuração própria — o LazyVim, por exemplo (`git clone https://github.com/LazyVim/starter ~/.config/nvim`) — assume sozinha, sem os plugins da imagem brigando com os dela. Por isso eles ficam em `pack/arkmos/opt`, e não em `start`: só carregam pelo `packadd` da configuração.

Plugins na imagem, e não baixados na primeira abertura, pela mesma regra dos plugins do zsh (seção 13.2): versão fixada, atualização junto com o sistema, e nada que dependa de rede para o editor abrir certo numa máquina recém-instalada. O `just check` confere, sem rede, a configuração carregada e a saída de cena com um `init.lua` na conta.

Escolhido em 2026-09-28 no lugar de uma configuração estilo IDE (LazyVim, AstroNvim): o editor de programação do projeto é o VS Code (seção 17.1), e para uso geral essas configurações pesam — dezenas de plugins baixados, atalhos próprios a aprender, mudanças a cada atualização. O Neovim continua modal: não substitui o Editor de Texto do GNOME para quem não usa os movimentos do Vim, e os dois ficam.

---

# 10. Portais e Secret Service

Componentes:

```text
xdg-desktop-portal
xdg-desktop-portal-gtk
xdg-desktop-portal-gnome
gnome-keyring
gnome-keyring-pam
```

O agente polkit é o do Dux (seção 8.1).

Configuração:

```text
files/etc/xdg-desktop-portal/niri-portals.conf
```

Objetivos:

- file chooser;
- clipboard;
- notificações;
- secrets;
- autenticação polkit;
- integração GTK/Wayland.

Os portais seguem listados explicitamente no `Containerfile` mesmo vindo da base: o Niri depende deles, e o Universal Blue vem podando imagens intermediárias. Se a base parar de trazê-los, é melhor o build continuar correto do que a sessão quebrar de forma confusa.

**Chaveiro destravado no login: `gnome-keyring-pam`.** É um pacote separado do `gnome-keyring` e entrega só o `pam_gnome_keyring.so`. O PAM do greetd já o referencia, mas com `-` na frente, a sintaxe que manda ignorar em silêncio quando o módulo não existe. Sem o pacote nada falha e nada avisa: o chaveiro não é destravado com a senha do login, e a sessão abre pedindo a mesma senha de novo, num prompt sem tema e em inglês — foi o que apareceu no teste em VM. O `just check` confere o módulo instalado e referenciado.

**O oo7 está instalado, e não é ele que responde.** O Fedora 45 trocou o Secret Service padrão para o oo7, e o `xdg-desktop-portal-gnome` 51 o puxa como dependência (`oo7-portal` → `oo7-daemon`). O Arkmos continua no `gnome-keyring`: o `oo7-daemon.service` vem desabilitado, a ativação do `org.freedesktop.secrets` pelo D-Bus é a do `gnome-keyring-daemon`, e o `niri-portals.conf` fixa `Secret=gnome-keyring`. Conferido na VM com a base 45, em 2026-11-13: o dono do barramento era o `gnome-keyring-daemon`, com a coleção `login` destravada pelo login. O `just check` reprova se o oo7 for habilitado ou se a ativação mudar de dono. Trocar para o oo7 fica para quando ele sair do beta (0.7.0 no lançamento do 45) e a migração do chaveiro existente estiver comprovada.

**Agente SSH: o do gcr.** O `gnome-keyring` deixou de ser agente SSH, e o papel passou para o `gcr-ssh-agent`, do pacote `gcr`. O socket é habilitado para todo usuário (`systemctl --global`) e define o `SSH_AUTH_SOCK` no `systemd --user`, de onde o niri e tudo o que ele abre herdam. A senha da chave fica no chaveiro, que o login já destrava. Sem agente nenhum, cada `git push` pedia a senha da chave, e o VS Code, que não tem onde perguntar, falhava.

**Claude Desktop: o Chromium não usa o chaveiro sob `niri`.** O Chromium escolhe onde guardar segredos pelo desktop que reconhece em `XDG_CURRENT_DESKTOP` (GNOME, KDE, XFCE e afins). `niri` não está na lista, e ele cai no `basic_text`, sem chaveiro: o Claude Desktop avisa que o login e os segredos das extensões não ficam criptografados. O Claude Desktop não é da imagem: desde 2026-12-14 ele é o `.deb` oficial da Anthropic, do repositório apt deles, num Distrobox `ubuntu-claude` da conta (seção 16), e o conserto também fica na conta, com `--password-store=gnome-libsecret` no `Exec` da entrada exportada. Até então era o Flatpak `com.anthropic.ClaudeDesktop`, de um repositório da comunidade, e a imagem trazia um override só para ele com `XDG_CURRENT_DESKTOP=niri:GNOME`; saiu junto com o Flatpak.

## 10.1 Leitor de digital

```text
fprintd, fprintd-pam                              do Fedora
/usr/lib64/libfprint-etu906/                      libfprint do leitor 1c7a:05d5, compilada no build
/usr/lib/udev/rules.d/70-arkmos-fprint-etu906.rules
/usr/lib/systemd/system/arkmos-fprint-etu906.service
/usr/lib/systemd/system/fprintd.service.d/50-arkmos-etu906.conf
/usr/share/arkmos/fprintd-etu906.env
/etc/pam.d/sudo                                   pam_fprintd antes da senha
```

O `fprintd` e o `pam_fprintd` são os do Fedora e servem a qualquer leitor que a libfprint do sistema conheça. O resto existe por causa do leitor do Galaxy Book6 Pro, o Egis ETU906Axx-E (`1c7a:05d5`, seção 35.2.5).

**A libfprint do Fedora não serve para ele, e não é por falta do ID.** O driver `egismoc` do upstream (1.94.100) não implementa SDCP, e este leitor exige. Funciona com o fork [azishio/libfprint-fmv-etu906axx-e](https://github.com/azishio/libfprint-fmv-etu906axx-e), que traz o SDCP da MR do upstream, mais um patch da comunidade para este firmware ([gist](https://gist.github.com/Anzeroth/6c48b26c390cef810d9142d710c9e063)). O patch acrescenta o ID, descarta as linhas de log que o firmware escreve no endpoint de interrupção (milhares por cadastro; sem o patch, a primeira vira erro de protocolo), aceita o bloco de 17 bytes que ele acrescenta às respostas de verificação e aumenta para 60 s a espera pelo dedo. O estágio `libfprint-builder` compila o fork no commit `7a1bfc4`, confere o SHA-256 do patch guardado em `build_files/libfprint-etu906/` e roda os testes do projeto, entre eles o `egismoc` e o `fpi-sdcp`. Só o driver `egismoc` é compilado.

**A biblioteca é privada, e só vale onde o leitor existe.** Trocar a libfprint do sistema por um fork baseado na 1.94.9 deixaria os outros leitores com drivers mais antigos, e esta tem só um driver. Por isso ela fica em `/usr/lib64/libfprint-etu906`, e a ligação é feita em três passos:

1. a regra de udev reconhece o `1c7a:05d5` e pede o `arkmos-fprint-etu906.service`;
2. a unit cria em `/run` um link para o `fprintd-etu906.env`;
3. o drop-in do `fprintd` lê esse arquivo como `EnvironmentFile`, com `-`, que o ignora quando ele não existe.

Numa máquina sem o leitor, o `fprintd` continua com a libfprint do Fedora.

**O certificado do sensor venceu.** O certificado de modelo gravado no chip (`CN=Secure BIO Sensor`, emitido pela `Windows Hello 2096ADCC CA 2021` da Microsoft) vale até 2026-01-24. O fork recusa certificado vencido, a menos que ele seja fixado pelo hash em `LIBFPRINT_SDCP_EXPIRED_MODEL_SHA256`. O hash (`6af78bfe…91bb`) é o mesmo no Book6 Pro daqui e no Book6 Ultra do gist: é do modelo, e não de cada aparelho. Ele está no `fprintd-etu906.env`. As assinaturas do modelo e do aparelho continuam sendo verificadas, e uma verificação boa termina em `SDCP AuthorizedIdentity verified successfully`.

**O SELinux esconde o erro.** No teste, a biblioteca copiada com `cp -a` manteve o rótulo do container de build, e o `fprintd_t` não pôde lê-la. O loader não falha: carrega a libfprint do sistema, e o leitor some com `No devices available`. Só o `avc: denied` no journal mostra a causa. Na imagem, os arquivos ficam com `lib_t` pelo caminho, e o `just check` confere.

**Onde a digital vale:**

- **`sudo`**: `auth sufficient pam_fprintd.so max-tries=3 timeout=15`, inserida pelo `Containerfile` logo depois do `#%PAM-1.0`. Com o dedo errado ou sem leitor, cai na senha.
- **Tela de bloqueio do Dux**: ela roda uma pilha PAM própria só para a digital (`pam_fprintd.so max-tries=1 timeout=90`, que vem no pacote), em paralelo à da senha. O Dux só trata como espera vencida a sessão que dura os 90 s do `timeout`; a que termina antes conta como falha do leitor, e ele some da tela atrás de um recuo de 1,5 s, 35 s e depois 60 s. O patch da comunidade deixa o driver esperar o dedo por 60 s e desistir com erro, então toda espera sem dedo virava falha. Por isso o build sobe essa espera para 120 s, e quem encerra a sessão passa a ser o `pam_fprintd`. O build também desliga, para este driver, o modelo de temperatura da libfprint (`temp_hot_seconds = -1`, como nos outros leitores *match-on-chip*). O modelo estima o aquecimento pelo tempo de uso, sem medir nada: com o bloqueio mantendo o leitor ativo, em uns três minutos ele passava de `WARM` para `HOT`, cancelava a leitura e recusava as seguintes até "esfriar", e o `sudo` logo depois de um bloqueio longo caía direto na senha. No journal isso aparece como `Could not verify integrity of the device, it cannot be trusted!`, que é o texto do erro de integridade do SDCP: no fork falta um `break` depois do caso `FP_DEVICE_ERROR_TOO_HOT`, e o erro de temperatura sai com a mensagem do caso seguinte. O SDCP não falha. Visto no notebook em 2026-12-23, com o `fprintd` em `G_MESSAGES_DEBUG=all`. No Dux a opção vem desligada (`enableFprint`), e o `settings.json` do skel a liga; o `just check` confere. Conta que já existia liga em Configurações → Tela de bloqueio.
- **Janelas de autorização do polkit**: o agente do Dux percebe o `pam_fprintd` na pilha do polkit e mostra o pedido do dedo. Como o `system-auth` não o tem, hoje elas pedem só a senha.
- **Login: não, por padrão.** O `with-fingerprint` do authselect poria a digital no `system-auth`, que o greetd usa. O login pela digital não destrava o chaveiro, que precisa da senha. O Dux Greeter tem a opção (Configurações → Greeter, `greeterEnableFprint`), desligada: ligada, o `dms-greeter sync --auth` copia o PAM do greetd para `/etc/pam.d/greetd` com `auth sufficient pam_fprintd.so max-tries=2 timeout=10` no topo, e o login aceita o dedo e, depois de duas tentativas ou dez segundos, a senha. Testada no notebook em 2026-12-12: o login pelo dedo funciona, e logo depois o chaveiro pede a senha numa janela própria (`gcr-prompter`), porque sem a senha o `pam_gnome_keyring` não tem com que destravá-lo. A cópia em `/etc` também deixa de acompanhar o PAM da imagem: desligar a opção não basta para voltar, é preciso apagar o `/etc/pam.d/greetd`. O `just check` confere que o `system-auth` continua sem o `pam_fprintd`.

O que este leitor exige está escrito, fora do Arkmos, em [docs/galaxy-book6-pro.md](docs/galaxy-book6-pro.md), para quem usa outro Fedora ou uma distribuição baseada no Ubuntu.

## 10.2 Câmera do Galaxy Book6

```text
/usr/lib/modules/<kernel>/updates/sc200pc.ko      driver do sensor, compilado e
/usr/lib/modules/<kernel>/updates/ipu-bridge.ko   assinado no build
/usr/share/libcamera/ipa/simple/sc200pc.yaml      ajuste de imagem do libcamera
/usr/share/arkmos/mok/arkmos-mok.der              certificado da chave de módulos
ujust arkmos-enroll-module-key                    registra a chave no firmware
```

A câmera do Book6 é um sensor SmartSens SC200PC (ACPI `SSLC2000`) no IPU7, o processador de câmera do Panther Lake. O kernel tem o driver do IPU7 (em staging) e o firmware dele, mas não o do sensor: sem ele, o `intel-ipu7` registra `no subdev found in graph` e nenhum aplicativo acha câmera.

**O driver é o da comunidade**, o [z4ziggy/galaxybook6-camera](https://github.com/z4ziggy/galaxybook6-camera) (GPL-2.0), no commit `bf3cc93`. São dois módulos: o `sc200pc`, cuja sequência de registradores veio do driver da Samsung para Windows, e o `ipu-bridge` do kernel com uma linha a mais, a do `SSLC2000`, sem a qual o IPU7 não liga o sensor. A imagem sai do sensor em RAW, e quem a processa é o *software ISP* do libcamera, na GPU; o PipeWire a entrega aos aplicativos como uma câmera comum. O mesmo autor mantém uma variante pelo processador de imagem da Intel, com imagem melhor em pouca luz, mas ela depende da HAL de câmera da Intel e de arquivos do driver da Samsung, e por isso não entra numa imagem pública. O outro driver da comunidade, o [Liukskywalkerr/sc200pc-linux](https://github.com/Liukskywalkerr/sc200pc-linux), segue o mesmo caminho; os dois substituem o `ipu-bridge`, então só um pode existir.

**Compilado no build, e não por DKMS.** O DKMS compila na máquina, a cada kernel novo, dentro de um `/usr` gravável, o que uma imagem bootc não tem. O estágio `camera-builder` do `Containerfile` roda o `build_files/build-camera-sc200pc.sh` contra o kernel da imagem:

1. instala o `kernel-devel` exatamente da versão do `kernel-core` da base, do espelho ou, se ele já não o tiver, do Koji;
2. baixa o driver no commit fixado;
3. monta o `ipu-bridge.c` a partir do **pacote-fonte do kernel do Fedora**, e não do kernel.org: o tarball, mais o patch do Fedora aplicado só aos dois arquivos do `ipu-bridge`. O Fedora modifica esse driver (três sensores a mais, `OVTI01AB`, `OVTI5693` e `OVTID858`, e um cabeçalho diferente, que o driver do IPU7 também usa). A primeira versão do build usava a fonte do kernel.org, como o projeto faz, e foi a verificação abaixo que mostrou a diferença. O script confere que o `ipu-bridge.h` resultante é idêntico ao do `kernel-devel`;
4. acrescenta o `SSLC2000`, compila os dois módulos e confere que o `ipu-bridge` novo conhece exatamente os sensores do original, mais o `SSLC2000`;
5. assina os dois, e os instala em `updates/`, que o `depmod` procura antes do diretório do kernel. O build confere que o `ipu_bridge` resolvido é o de `updates/`.

Quando o kernel ganhar o `SSLC2000` no `ipu-bridge`, o script avisa e usa o original; quando ganhar o driver do sensor, os dois saem.

**Assinatura: a chave de módulos do Arkmos.** Com Secure Boot, o kernel só carrega módulo assinado por uma chave que o firmware conheça, e o lockdown do Fedora não abre exceção. A base do Universal Blue tem a chave dela para os akmods, mas a parte privada é deles. O Arkmos tem a própria, criada em 2026-12-12 (`CN=Arkmos kernel module signing`, RSA 3072, válida até 2126, com o uso de assinatura de módulo do kernel):

- o certificado público fica no repositório e na imagem, em `/usr/share/arkmos/mok/arkmos-mok.der`;
- a chave privada **nunca** entra no repositório nem numa camada. Fica no secret `ARKMOS_MOK_KEY` do GitHub e, na máquina de quem constrói, em `~/.config/arkmos/mok/arkmos-mok.priv` (ou no caminho de `ARKMOS_MOK_KEY`). O `just build` e o CI a passam ao build como secret do `podman build` (`--secret id=arkmos_mok_key`), que só existe durante aquele `RUN`. O script confere que a chave é a do certificado;
- **sem a chave, o estágio não entrega nada**, com um aviso, e o `just check` reprova. Um `ipu-bridge` sem assinatura em `updates/` seria pior que nenhum: com Secure Boot, ele substituiria o original e não carregaria, e derrubaria a câmera de qualquer notebook com IPU, e não só a do Book6. No CI, a publicação nem começa sem o secret;
- cada máquina registra a chave uma vez no MOK: `ujust arkmos-enroll-module-key` faz o `mokutil --import`, e no reboot seguinte o MOK Manager pede a confirmação. A senha temporária deve ser só de letras e números: a tela usa teclado americano.

Perder a chave privada significa criar outra e registrá-la de novo em cada máquina. Vazá-la permitiria assinar módulos que essas máquinas carregariam: a cópia local fica só para o dono (`0600`) e deve ir para o backup.

**Os aplicativos.** O Chrome usa a câmera pelo PipeWire com *PipeWire Camera support* ligado em `chrome://flags`. O Snapshot (Câmera do GNOME) desenha linhas horizontais coloridas por cima da imagem com o renderizador padrão do GTK; com `GSK_RENDERER=gl` elas somem. A imagem em si está limpa: capturada pelo PipeWire no mesmo tamanho, sem defeito. O defeito é do renderizador do GTK com a GPU, e não do driver.

Testado no notebook em 2026-12-12, primeiro com `bootc usr-overlay` e depois a partir da imagem (seção 35.2.6). Os avisos do libcamera sobre o `sc200pc` (sem propriedades estáticas, sem *sensor helper*) são esperados: o banco de sensores dele não conhece este, e ele usa valores padrão. O caminho para outras distribuições, por DKMS, está em [docs/galaxy-book6-pro.md](docs/galaxy-book6-pro.md).

---

# 11. Localização

Padrões do Arkmos:

```text
Locale:    pt_BR.UTF-8
Teclado:   ABNT2
Timezone:  America/Sao_Paulo
Hostname:  arkmos
```

Declarados **na imagem**, não no primeiro boot:

```text
files/etc/locale.conf      LANG=pt_BR.UTF-8
files/etc/vconsole.conf    KEYMAP=br, XKBLAYOUT=br, XKBMODEL=pc105
files/etc/hostname         arkmos
/etc/localtime             symlink para zoneinfo/America/Sao_Paulo
```

Suporte ao locale:

```text
glibc-langpack-pt
```

**Não chamar `localectl` nem `timedatectl` na máquina.** Gravar esses arquivos em runtime os marca como modificados localmente e os congela contra futuras atualizações da imagem. Foi por isso que essa configuração saiu do firstboot na 0.8.0.

`/etc/localtime` tem de ser symlink: o nome da timezone é extraído do alvo do link.

Validação (no `just check` e no CI):

```bash
locale -a | grep -qx pt_BR.utf8
readlink /etc/localtime
grep -qx KEYMAP=br /etc/vconsole.conf
```

## 11.1 Pastas do usuário

O `xdg-user-dirs` cria as pastas do home no login, com o nome no idioma da sessão:

```text
Área de trabalho  Documentos  Downloads  Imagens  Modelos  Músicas  Público  Vídeos
```

Quem roda é a unit de usuário do pacote, `xdg-user-dirs.service`, ligada ao `graphical-session-pre.target` e habilitada pelo preset do Fedora; a entrada de autostart dele vem marcada para o systemd pular. O português depende do `LANG` do `systemd --user`, que vem de `/usr/lib/environment.d/10-arkmos-locale.conf` — o `/etc/locale.conf` não alcança o gerenciador de usuário.

Conta que já existe ganha as pastas no primeiro login depois da atualização.

## 11.2 O que continua em inglês

- **Overlay de atalhos do niri.** O niri não tem tradução. Cada linha aceita um `hotkey-overlay-title`, e as ações que ele lista têm título em português na `config.kdl` — o `just check` barra ação sem título. O cabeçalho "Important Hotkeys" é fixo no binário. O overlay não abre sozinho no login (`skip-at-startup`); `Mod+Shift+/` o mostra.
- **Nada do Dux, desde a troca.** O shell, a tela de login, o Dux Files e o Dux Calendar estão em português, mas não pelo pacote. Os três últimos trazem a interface embutida no binário, só com o catálogo em inglês, e o do shell na 2.1.2 cobre 47% dos textos. O `build_files/install-dux-i18n.sh` baixa a interface de cada um no mesmo commit do pacote, junta o catálogo em português de `build_files/dux-i18n/` e a instala em `/usr/share/arkmos/dux/`; quem a usa é o `-c` do `config.toml` do greetd (seção 8.3) e as variáveis `DMS_SHELL_DIR`, `DFILES_SHELL_DIR` e `DANKCAL_SHELL_DIR` do `environment.d/30-arkmos-dux.conf`. O catálogo do shell vem do master (`e473533`, 97%), com o SHA-256 conferido. Numa versão nova dos pacotes o build falha até as versões e os commits do script serem atualizados e os textos novos traduzidos: um texto sem tradução aparece em inglês, sem aviso, e o `just check` confere que nenhum falta.

Até a troca, o Noctalia Greeter ficava em inglês, por decisão (2026-09-15): não tinha mecanismo de tradução.

---

# 12. First Boot

Arquivos:

```text
files/usr/libexec/arkmos-firstboot
files/usr/lib/systemd/system/arkmos-firstboot.service
```

## 12.1 Escopo

O assistente faz **apenas o que não pode estar declarado na imagem**:

1. Solicitar nome de usuário e validar.
2. Solicitar nome completo.
3. Criar o usuário com UID/GID 1000 e shell Zsh.
4. Adicionar aos grupos `wheel` e `docker`.
5. Solicitar e confirmar a senha.
6. Marcar a instalação como inicializada.

Locale, teclado, timezone e hostname **não** passam por aqui — ver seção 11.

Estado:

```text
/var/lib/arkmos/initialized
```

O arquivo é gravado somente ao final, depois de conta, grupos e senha confirmados. Qualquer interrupção antes disso faz o assistente rodar de novo no próximo boot e retomar de onde parou: se já existe conta no UID 1000, ele retoma a partir da senha em vez de pedir um nome novo — pedir travaria o assistente para sempre, já que o nome original seria rejeitado por "usuário já existe".

### Rebase: a conta já existe

Quem chega ao Arkmos por `bootc switch` a partir de outro Fedora Atomic (Silverblue, Kinoite, Aurora…) já tem conta: foi criada pelo Anaconda do sistema de origem e atravessa a troca junto com o `/var/home`. Antes deste ajuste, o assistente via essa conta no UID 1000 sem a marca de inicializado, a tratava como cadastro interrompido e exigia uma senha nova antes de liberar a tela de login.

Agora, antes de escrever qualquer coisa no console, ele procura contas humanas (UID entre `UID_MIN` e `UID_MAX` do `login.defs`) com senha definida. Se encontra, alguém já consegue entrar e não há o que perguntar: ele grava a marca e sai em silêncio, registrando no journal.

O que o rebase não traz é o grupo `docker`, que é do Arkmos, e sem ele o Laravel Sail não fala com o daemon. O assistente o acrescenta só às contas que já estão no `wheel`: estar no `docker` equivale a ser root, e uma conta que não administrava o sistema de origem não passa a administrar este.

O cadastro que o próprio assistente interrompeu continua sendo retomado: a conta nasce sem senha, e a senha é o último passo antes da marca. O `just check` cobre os dois caminhos, com uma conta criada pelo assistente e com contas preexistentes, dentro e fora do `wheel`.

## 12.2 Senha

O assistente pede a senha com prompt próprio, e não chamando `passwd`.

O `passwd` fala em inglês no meio de um assistente em português, pede a senha duas vezes sem avisar que vai pedir, e intercala mensagens do pwquality (`BAD PASSWORD: The password is shorter than 8 characters`) que parecem erro grave quando são aviso — como root, ele aceita a senha depois de reclamar. O resultado é um passo confuso justamente onde não se pode errar.

No lugar disso: a regra é dita antes, o retorno é em português, e a senha só é aceita quando as duas digitações batem. A senha vai para o `chpasswd` por stdin — não passa por linha de comando, não aparece em `ps` — e o resultado é confirmado com `passwd -S` em vez de confiar no código de saída.

A conclusão tem prazo:

```text
Indo para a tela de login em 20s — ENTER para ir agora.
```

Sem o prazo, quem não viu a mensagem — porque a janela da VM rolou o texto para fora — fica preso numa tela parada, sem saber o que o sistema espera. O resumo final é curto pelo mesmo motivo, e a instrução é a última linha.

## 12.3 Ordenação e console

A unit é ordenada:

```ini
After=systemd-vconsole-setup.service
After=plymouth-quit-wait.service
Before=greetd.service
Before=getty@tty1.service
```

O `After=plymouth-quit-wait.service` existe por um motivo concreto: sem ele o assistente arrancava junto com o `sysinit.target`, com o splash do plymouth ainda na tela, e o prompt nascia disputando a vt1 — o splash cobria o texto e, ao sair, redesenhava a tela por cima do que já estava escrito.

O script também silencia o status do systemd no console antes de escrever:

```bash
kill -s RTMIN+21 1
```

`SIGRTMIN+21` desliga a impressão de status no console e `SIGRTMIN+20` religa (ver `systemd(1)`). Sem isso, as linhas "Started…", "Listening on…" e "Reached target…" dos serviços que ainda estão subindo caem no meio das perguntas. O estado não é restaurado ao final de propósito: o plymouth manda o mesmo sinal quando sai, então console silencioso já é o normal depois do boot.

### Consoles de texto: getty, e não kmscon

O Fedora 45 troca o console de texto do kernel pelo kmscon ([Changes/UseKmsconVTConsole](https://fedoraproject.org/wiki/Changes/UseKmsconVTConsole)), e a `base-main:45` já chega com ele ligado de dois jeitos: o `autovt@.service` aponta para o `kmsconvt@.service`, e o `kmsconvt@tty1` vem no `getty.target`, ao lado do `getty@tty1`. Tudo o que o Arkmos faz na vt1 conhece só o getty: o assistente é ordenado antes do `getty@tty1`, o greetd tem `Conflicts=getty@tty1`, e o login de recuperação sobe o `getty@tty1`.

No primeiro teste em VM com a base 45, em 2026-11-13, o assistente abriu na vt1 e, seis segundos depois, subiu o `kmsconvt@tty6`. Ele desenha direto no DRM, e a tela passou a mostrar o `arkmos login:` dele, com o assistente esperando resposta por baixo, sem conta para entrar. No boot seguinte não aconteceu: o defeito depende de corrida, e não aparece todo boot.

O `Containerfile` remove o kmscon e habilita o `getty@.service`, que devolve o alias `autovt@` ao getty. O `90-default.preset` do Fedora 45 desabilita o `getty@` em favor do kmscon, então o `10-arkmos.preset` o habilita de volta, para o caso de os presets serem reaplicados no primeiro boot. A proposta do Fedora prevê esse caminho: sem o kmscon, o padrão volta a ser fbcon com getty.

Não é recurso de segurança perdido. O argumento da mudança é tirar código antigo do kernel, mas o fbcon continua compilado no kernel do 45, com ou sem o kmscon, e no Arkmos o console de texto só serve ao assistente e à recuperação. Vale revisitar se o Fedora tirar o fbcon do kernel: aí o kmscon vira obrigatório, e o assistente, o greetd e o fallback precisam ser ordenados contra o `kmsconvt@tty1`.

### O teclado da sessão gráfica vem do vconsole.conf

Parece faltar declaração, e não falta. O bloco `xkb` do `/etc/niri/config.kdl` está vazio de propósito: nesse caso o niri busca as configurações no `org.freedesktop.locale1`, e o `systemd-localed` responde com o `XKBLAYOUT` e o `XKBMODEL` do `/etc/vconsole.conf` — mesmo sem existir `/etc/X11/xorg.conf.d/00-keyboard.conf`, que é onde a documentação mais antiga manda procurar.

Verificado na VM instalada pela ISO, em 2026-09-23:

```text
$ localectl status
System Locale: LANG=pt_BR.UTF-8
    VC Keymap: br
   X11 Layout: br
    X11 Model: pc105

$ ls /etc/X11/xorg.conf.d
(não existe)
```

E o `ç` e o `ã` funcionam na sessão. A man page do `vconsole.conf` do systemd 259 **não** documenta as variáveis `XKB*`, o que faz parecer que elas são resquício inerte de outro formato — não são. Um arquivo em `xorg.conf.d` seria duplicação, e declarar `layout "br"` no niri seria uma terceira fonte da mesma verdade.

## 12.4 Por que um assistente próprio

O Universal Blue **não** cria usuário no primeiro boot. Verificado no Aurora instalado: não há `gnome-initial-setup` nem `initial-setup`; a conta vem do **Anaconda, durante a instalação da ISO**.

Os mecanismos de firstboot presentes na imagem são do systemd e nenhum serve:

```text
systemd-firstboot          locale/keymap/timezone/senha de root — não cria usuário comum
systemd-homed-firstboot    criaria via homectl, mas exige systemd-homed (ausente)
                           e mudaria o modelo de home
```

Para mídia gerada com `bootc-image-builder` e para `bootc install to-disk` não existe caminho pronto. O assistente em TTY é a resposta.

**Com a ISO instalável (`just iso`, seção 31), a conta vem do Anaconda, como no Universal Blue** — desde que o kickstart passou a ser nosso (abaixo). O assistente continua na imagem, e faz diferença nos dois cenários:

- concede o grupo `docker`, que nenhum instalador concede — o Anaconda, quando cria a conta (como no sistema de origem de um rebase), oferece `wheel` e para aí, e sem `docker` o Laravel Sail não fala com o daemon;
- cobre a instalação em que ninguém criou conta: `bootc install to-disk` não tem instalador, e a tela de conta do Anaconda pode ser pulada. Sem ele, o resultado seria uma máquina sem conta e sem senha de root, ou seja, uma reinstalação.

**Quem cria a conta depende do kickstart, e as duas ISOs ensaiadas em VM mostraram os dois lados:**

- **2026-09-23, kickstart padrão do builder:** o Anaconda não criou conta. O kickstart dele é completo (`clearpart --all` incluído), a instalação corre sem nenhuma tela, e a conta de usuário fica sem perguntar. Quem a criou foi o assistente, no primeiro boot;
- **2026-09-24, kickstart nosso:** sem o `clearpart`, a instalação para nas telas que faltam — disco, rede e **conta**. A conta foi criada no Anaconda, marcada como administradora, e o assistente se dispensou no primeiro boot acrescentando o `docker`: `groups` mostrou `arm wheel docker`.

A ideia de encolher o assistente para só conceder o grupo `docker` continua descartada: ele é o que cria a conta quando ninguém criou, e o custo de mantê-lo é zero quando a conta já existe — no rebase e na ISO. Ao criar a conta no Anaconda, basta marcá-la como administradora: o `docker` vem do assistente, e não precisa ser acrescentado nas opções avançadas.

## 12.5 Segurança

Não armazenar na imagem:

- senhas;
- chaves SSH pessoais;
- tokens;
- credenciais;
- informações pessoais.

O `config.toml` do bootc-image-builder é deliberadamente **sem** bloco `[[customizations.user]]`: definir um usuário ali pularia justamente o fluxo que precisa ser testado.

---

# 13. Shell

Shell padrão:

```text
Zsh 5.9 + Starship
```

## 13.1 Configuração própria

A configuração é do Arkmos e vive versionada no repositório:

```text
files/usr/share/arkmos/zsh/
├── arkmos.zsh       ponto de entrada, carrega os módulos na ordem
├── history.zsh      histórico no state dir do usuário
├── completion.zsh   compinit com cache no cache dir do usuário
├── keybindings.zsh  modo emacs, busca por prefixo no histórico
├── aliases.zsh      eza, git, docker, sail, bootc
├── tools.zsh        starship, zoxide, fzf, EDITOR/PAGER
└── plugins.zsh      carregado por último

files/usr/share/arkmos/starship.toml
```

A ordem importa: `plugins.zsh` vem no fim porque o syntax-highlighting embrulha os widgets já definidos e o autosuggestions se apoia no histórico já configurado.

Tudo vive em `/usr`: read-only, igual para todo usuário, atualizado junto com a imagem. O que é dado de quem usa — histórico, cache do compinit — vai para os diretórios XDG do usuário, porque em `/usr` não poderia ser escrito. O `zsh` não cria o diretório do `HISTFILE` e falha em silêncio sem ele, então a configuração o cria.

Quem carrega o `arkmos.zsh` é o `/etc/zshrc`, numa linha que o Containerfile acrescenta ao do Fedora. O zsh lê os arquivos globais antes dos da conta, então a ordem num terminal é: `/etc/zshrc` do Fedora (que carrega os `/etc/profile.d`), a configuração do Arkmos, e por último o `~/.zshrc`, que é **da conta** e tem a última palavra. O `/etc/skel` entrega um `~/.zshrc` só com comentários no lugar do que vem no pacote do zsh, que rodava o `compinit` uma segunda vez.

**Por que não o `ZDOTDIR`.** Até 2026-09-25 a configuração era apontada por um `ZDOTDIR` no `/etc/zshenv`, com dois pontos de escape em `~/.config/zsh`. Funcionava, mas fazia o zsh ignorar o `~/.zshrc` e o `~/.zprofile` **em silêncio** — e muita coisa assume que o `~/.zshrc` é lido: os instaladores de lerd, nvm, rustup, bun e conda acrescentam linhas nele, e as instruções de quase toda ferramenta mandam editá-lo. No notebook, logo depois da troca para o zsh, o `lerd` e o `claude` sumiram do `PATH`, e a linha que os devolveria, posta no `~/.zshrc`, não tinha efeito. Pelo `/etc/zshrc`, a configuração continua em `/usr` e atualiza com a imagem, e o `~/.zshrc` volta a funcionar como em qualquer sistema. O custo é pequeno: os plugins carregam antes do `~/.zshrc`, então um widget definido lá não ganha o destaque de sintaxe; e quem instalar um framework como o oh-my-zsh roda o `compinit` duas vezes. O `just check` confere a ordem, com um alias do `~/.zshrc` vencendo o da imagem.

O modo vi fica deliberadamente fora: `bindkey -v` no `~/.zshrc` resolve, e é escolha de quem usa, não do sistema.

O zsh é o shell de toda conta, e não só da que o assistente do primeiro boot cria com `--shell`. A conta de quem instala pela ISO é criada pelo Anaconda, que chama o `useradd` sem `--shell`; com o padrão do Fedora ela nascia no bash, e nada desta configuração era usado — visto na instalação em hardware de 2026-09-24. O `/etc/default/useradd` da imagem troca só o `SHELL`. Uma conta que já existe continua com o shell que tem: `sudo usermod -s /usr/bin/zsh <usuário>` e um novo login.

O `tools.zsh` põe `~/.local/bin` e `~/bin` na frente do `PATH`. O Fedora faz isso no `~/.bashrc` para o bash, mas no zsh só no `~/.zprofile`, que é lido apenas em shell de login — e o foot não abre shell de login. Sem a linha, o que se instala na conta — Claude Code, pipx, scripts próprios — fica fora do `PATH` no terminal. Isso vale para o terminal; o que é aberto pela sessão gráfica (VS Code pelo lançador, os servidores MCP que ele sobe) herda o `PATH` do `systemd --user`, e um diretório a mais ali vai num `~/.config/environment.d/*.conf` da conta.

O `arkmos.zsh` também troca `/var/home/<usuário>` por `$HOME` no diretório inicial. A sessão herda o caminho resolvido do link `/home → /var/home`, e sem isso todo terminal abria fora do `~` aos olhos do prompt.

**PHP e Node no prompt só com o símbolo.** O starship mostrava a versão de cada um dentro de um projeto, e para isso roda `php --version` e `node --version` a **cada prompt**. Com o PHP e o Node do lerd, que são scripts que entram num container, isso custava 0,85 s e 0,33 s: o `php` estourava o limite de 500 ms do starship (o aviso `Executing command ... timed out` em todo terminal aberto, em 2026-10-08) e cada Enter num projeto Laravel levava meio segundo. Agora o PHP aparece só como símbolo, e o Node por um módulo `custom.node` que apenas procura o `package.json` — o `nodejs` nativo roda o `node` mesmo sem a versão no formato, para comparar com o `engines`. O prompt no mesmo projeto caiu para 0,06 s. A versão continua a um `php -v` de distância.

O `zoxide` substitui o `cd` (`zoxide init --cmd cd`): caminho normal continua funcionando, e um pedaço do nome de um diretório já visitado também — `cd ark` vai para `~/Projetos/arkmos`, e `cdi` escolhe entre os candidatos pelo fzf.

## 13.2 Plugins: RPM, não git clone

```text
zsh-autosuggestions        /usr/share/zsh-autosuggestions/
zsh-syntax-highlighting    /usr/share/zsh-syntax-highlighting/
```

Os dois vêm de RPM do Fedora. O dnf cuida de atualização e de licença, e nada é baixado na primeira abertura do shell — o que numa imagem imutável significaria shell quebrado em máquina recém-instalada e sem rede. Essa propriedade é verificada no CI, com a imagem rodando sem rede.

Busca no histórico por prefixo sai de widgets que o próprio zsh traz (`up-line-or-beginning-search`), e não de plugin.

## 13.3 A política

O que o Fedora empacota vem de RPM. O que não é empacotado vem do release upstream, com versão e checksum SHA256 fixados. Configuração é própria e fica versionada aqui.

Isso vale em especial para configuração de shell, que é tentador importar pronta:

- **Clone em tempo de build é código de terceiro entrando na imagem.** O Arkmos distribui a imagem, não só a constrói — e junto com o código vêm manutenção, licença e crédito.
- **Patch sobre código de outro depende de trechos exatos dele.** Qualquer mudança lá quebra o build ou, pior, aplica metade e produz um shell meio configurado.
- **Nada disso é o trecho difícil deste projeto.** Histórico, completion, teclas, aliases e três integrações: escrever e manter sai mais barato do que sincronizar com o upstream de outra pessoa.

---

# 14. Fontes

Duas fontes, com papéis separados:

```text
Google Sans Flex              interface: Dux, janelas GTK, tela de login
JetBrains Mono Nerd Font 3.5.1  monoespaçada: terminal, editor, prompt, arte
```

A **JetBrains Mono** cobre o que é monoespaçado: terminal e editor, os glifos do prompt e a arte do sistema (a logo do README, o splash do Plymouth e a arte de login, desenhados pelo `render-artwork.sh`).

A **Google Sans Flex** é a fonte da interface desde a troca para o Dux, que a usa no shell, na tela de login, no Dux Files e no Dux Calendar. O pacote do Dux a deixa dentro da pasta dele, onde só o shell a enxerga; o build a copia para `/usr/share/fonts/google-sans-flex/`, e os programas GTK passam a usar a mesma fonte. Ela é declarada no `font-name` e no `document-font-name` do dconf e nos dois `settings.ini`, e o `just check` confere que eles concordam e que o fontconfig resolve o nome para ela mesma, e não para uma substituta: nome errado não dá erro, o fontconfig troca em silêncio.

Até a troca era a **Adwaita Sans** (de 2026-09-24), escolhida para unificar o Noctalia, as janelas GTK e a tela de login, que até então usavam três fontes diferentes.

O `jetbrains-mono-fonts` do Fedora **não** é a versão patched; o `starship.toml` e o `eza --icons` dependem dos glifos Nerd Font, então a versão patched é baixada no build, com versão e checksum SHA256 fixados em `build_files/install-nerd-font.sh`.

**As ligaduras de código sobrevivem ao patch.** A família `JetBrainsMono Nerd Font` tem a tabela `calt`, que é como esta fonte implementa `!=` e `=>` — verificado com o fontTools no `.ttf` instalado. O `editor.fontLigatures` do VS Code fica ligado no `/etc/skel` por causa disso. O pacote traz ainda a família `JetBrainsMonoNL Nerd Font`, a mesma fonte **sem** ligaduras, então o nome na configuração importa, e não só a pasta. No `foot` não há ligaduras: o terminal não implementa isso.

A FiraCode foi considerada e descartada: a JetBrains Mono patched já tem as ligaduras, e duas fontes monoespaçadas na imagem seriam redundância.

Também instaladas: `google-noto-emoji-fonts`, e `google-carlito-fonts` e `google-crosextra-caladea-fonts`, que têm as mesmas medidas da Calibri e da Cambria, as fontes padrão do Word. Sem elas, um documento aberto aqui troca de fonte e desalinha. As Liberation, que cobrem Arial, Times e Courier, vêm da base.

---

# 15. Containers

```text
Podman 5.8
Docker CE 29.8 + compose
Distrobox 1.8
```

**Docker CE de verdade, não `podman-docker`.** O `podman-docker` é um shim que faz `docker` invocar o podman; é exatamente a substituição que este projeto proíbe, a origem clássica de atrito com Laravel Sail, e conflitaria com `docker-ce-cli`, já que ambos fornecem `/usr/bin/docker`. Sua ausência é verificada no CI.

O grupo `docker` é declarado em `files/usr/lib/sysusers.d/arkmos-docker.conf`, com GID dinâmico. Fixá-lo foi tentado e colidiu com o greetd, que recebeu o mesmo número por alocação dinâmica ao ser instalado antes; como socket, membros de grupo e permissões resolvem por nome em runtime, fixar o número traz colisão sem trazer benefício.

---

# 16. Ambientes Distrobox

A imagem entrega a ferramenta, e não os ambientes: `distrobox` e `podman`, que vêm da base, e o DistroShelf (Flatpak) para gerenciar os containers pela interface.

Os containers em si **não são declarados neste repositório**. Ficam num repositório privado do usuário, recriados a partir de lá com `distrobox assemble`. Três motivos:

- **São escolhas pessoais.** Quais ferramentas, de qual distribuição, em qual versão: nada disso é o sistema, e o repositório e a imagem são públicos.
- **Um deles guarda software que não pode ser redistribuído.** O Insync tem licença "non-transferable, without the right to sublicense", que proíbe distribuí-lo. Declarar o container publicamente não o redistribuiria, mas misturaria no repositório do sistema algo que só faz sentido na conta de uma pessoa.
- **Não moram na imagem de qualquer forma.** Um container Distrobox vive no storage do usuário, em `~/.local/share/containers`, e sobrevive a `bootc upgrade` e a rollback sem depender da imagem.

A regra vale além do Insync: software proprietário que a licença impede de redistribuir fica fora da imagem, mesmo que seja de uso diário.

## O que a imagem garante para esses ambientes

Os ambientes em uso hoje servem de referência do que a imagem precisa suportar:

| Container | Para |
| --- | --- |
| `fedora-app` | Insync |
| `ubuntu-db` | MySQL Workbench |
| `ubuntu-claude` | Claude Desktop, o `.deb` oficial da Anthropic (Ubuntu e Debian apenas) |

O que eles precisam do sistema, verificado na imagem: `distrobox-export --app` põe o aplicativo do container no lançador do Dux — com o caminho do `.desktop` quando o nome do container coincide com o do aplicativo, senão o export pega a entrada errada (visto com o Insync em 2026-09-25, e o motivo do nome `fedora-app`).

O Android Studio estava previsto aqui, num container `fedora-mobile`, e saiu em 2026-09-28: vai direto no `$HOME` (seção 17.4).

## Insync no `fedora-app`

Reinstalado em 2026-12-14, na imagem `fedora-toolbox:45`, com o `.rpm` `fc45` do site do Insync (3.9.11). O pacote não declara várias dependências que a imagem mínima do toolbox não traz, e cada uma falha de um jeito:

| Sintoma | Falta | Pacotes |
| --- | --- | --- |
| `%post` sai com 127: `update-mime-database: comando não encontrado` | MIME | `shared-mime-info` |
| `ImportError: libGL.so.1` em `~/.config/Insync/out.txt` | OpenGL | `libglvnd-glx` `libglvnd-egl` `mesa-dri-drivers` |
| `ImportError: libsmime3.so` e seguintes | Qt e QtWebEngine | `nss` `nss-util` `libthai` `libvorbis` `libwayland-server` `libxkbcommon-x11` `pulseaudio-libs` `pulseaudio-libs-glib2` `xcb-util` `xcb-util-image` `xcb-util-keysyms` `xcb-util-renderutil` `xcb-util-wm` |
| Ícone genérico na bandeja | tema de ícones | `hicolor-icon-theme` no container, e os ícones de status copiados para a conta |

A lista inteira saiu de um `ldd` em tudo de `/usr/lib/insync`, mapeado para pacotes com `dnf provides`. As `libQt5*` que o `ldd` também acusa são módulos do PySide que o Insync não carrega. O `pulseaudio-libs` é só a biblioteca cliente: o som vai para o PipeWire do host. No `distrobox.ini` do repositório privado:

```ini
[fedora-app]
image=registry.fedoraproject.org/fedora-toolbox:45
additional_packages="shared-mime-info hicolor-icon-theme libglvnd-glx libglvnd-egl mesa-dri-drivers nss nss-util libthai libvorbis libwayland-server libxkbcommon-x11 pulseaudio-libs pulseaudio-libs-glib2 xcb-util xcb-util-image xcb-util-keysyms xcb-util-renderutil xcb-util-wm"
```

Dois avisos do `%post` são inofensivos: `sysctl: permission denied on key "fs.inotify.max_user_watches"` (um container não muda o kernel; o limite do host, 272581, basta) e a verificação OpenPGP ignorada (instalado do arquivo, não do repositório deles).

Depois do `.rpm`, fora do container:

- `distrobox-enter -n fedora-app -- distrobox-export --app insync` põe o Insync no lançador.
- Os ícones de status da bandeja (`insync-normal`, `-syncing`, `-synced`, `-paused`, `-offline`, `-alert`) vêm do tema do container, que o Dux no host não enxerga. Copiados para `~/.local/share/icons/hicolor/48x48/status/`:

  ```bash
  mkdir -p ~/.local/share/icons/hicolor/48x48/status
  distrobox-enter -n fedora-app -- sh -c 'cd /usr/share/icons/hicolor/48x48/status && tar -cf - insync-*.png' \
    | tar -xf - -C ~/.local/share/icons/hicolor/48x48/status/
  ```

- **Início automático: não usar a opção do Insync.** Ela grava `~/.config/autostart/insync.desktop` com `Exec=insync start` e `TryExec=insync`, um comando que só existe no container; a sessão descarta a entrada sem aviso, e o Ignition a mostra como se valesse. A entrada que funciona fica na conta, `~/.config/autostart/fedora-app-insync.desktop`:

  ```ini
  [Desktop Entry]
  Type=Application
  Name=Insync (on fedora-app)
  Icon=insync
  Exec=/usr/bin/distrobox-enter -n fedora-app -- insync start --no-daemon
  Terminal=false
  X-GNOME-Autostart-Delay=5
  ```

- **Entrada nova em `~/.config/autostart` só vale depois de `systemctl --user daemon-reload` ou de reiniciar.** O autostart é feito pelo `systemd-xdg-autostart-generator`, que roda quando o `systemd --user` sobe. Com linger ativo, ele não reinicia no logout, e sair e entrar da sessão não basta: foi por isso que a primeira tentativa, em 2026-12-14, pareceu não funcionar.

---

# 17. Desenvolvimento

Ferramentas na imagem:

```text
Git
GitHub CLI (gh)
Curl / Wget
Neovim / Vim
Zsh
Python
OpenSSH (cliente)
eza / bat / fd / fzf / ripgrep / zoxide
tmux
git-delta
yazi 26.9.1
lazygit / lazydocker
mise 2026.9.10
VS Code 1.139
```

O `git-delta` é o pager do git: o `/etc/gitconfig` da imagem aponta `core.pager` e o `git add -p` para ele, e um `~/.gitconfig` da conta vence. O lazygit não lê esse arquivo e segue com o diff próprio. O tmux vem sem configuração da imagem. O yazi é o gerenciador de arquivos do terminal, com prévia de imagem pelo sixel do foot.

## 17.1 VS Code na imagem, não em Flatpak

No Flatpak o terminal integrado roda dentro do sandbox e não enxerga o docker do host — o que quebra o Laravel Sail, que é dirigido inteiramente por `docker compose` a partir desse terminal. A extensão Dev Containers também não funciona sob Flatpak.

Manter o VS Code numa imagem que é publicada tem uma questão de licença, tratada na seção 28.4. Os defaults dele são semeados por `/etc/skel` (seção 26.1).

## 17.2 Toolchains: mise no sistema, versões no `$HOME`

O `mise` está na imagem; as linguagens que ele gerencia, não.

A imutabilidade trava `/usr`, não o `$HOME` — e toolchain moderna (Go, Node,
Python, Rust) instala inteiramente no home do usuário, sem root. Declarar uma
delas na imagem amarraria a versão ao ciclo de build: trocar a versão do Go
passaria a custar rebuild e reboot. Com o mise, custa um comando, e a versão
fica declarada por projeto, no `.mise.toml` versionado junto do código.

**O compilador de C é do sistema** (desde 2026-12-15): `gcc`, `gcc-c++`, `glibc-devel`, `make` e `cmake`, mais `clang`, `ninja-build`, `gtk3-devel` e `xz-devel` para o Flutter desktop Linux (seção 17.4). Sem eles, o Rust do mise instala e não compila nem um hello world — o `rustc` liga o executável com o `cc` do sistema —, e crates com código C, wheels do Python sem binário pronto e módulos do `node-gyp` falham do mesmo jeito. Diferente das linguagens, o compilador de C não muda de versão por projeto: é base do sistema, como o `python3-devel`. Custa por volta de 350 MB; a alternativa era um Distrobox só para compilar, com o `cargo` da conta rodando lá dentro. O `just check` compila e roda um programa em C e outro em C++, com o gcc e com o clang.

É também o que dispensa container para desenvolver: o container continua
valendo para os **serviços** do projeto (`docker compose`, Sail) e para
ambientes fechados (Distrobox, seção 16), não para a linguagem.

A ativação do zsh fica em `files/usr/share/arkmos/zsh/tools.zsh`, junto das
outras integrações do shell; a do bash, em `files/etc/profile.d/mise.sh`. As
duas valem para shell **interativo**: `mise activate` instala um hook de prompt
que ajusta o PATH ao entrar num diretório com `.mise.toml`. Sem ativação o
binário está na imagem e não serve para nada, então o `just check` exige as
duas.

O arquivo do bash tem duas guardas, e nenhuma é decorativa. A primeira é
`BASH_VERSION`, porque `/etc/profile.d` **não** é exclusivo do bash: o
`/etc/zshrc` do Fedora também carrega esse diretório, e sem a guarda o zsh
receberia a ativação em dialeto de bash — antes da correta, ainda. É por isso
que a verificação do zsh exige `MISE_SHELL=zsh`: é ela que denuncia a guarda
quebrada. A segunda é shell interativo, pelo mesmo motivo da seção acima.

A verificação do bash usa `bash -l`, porque no Fedora o bash interativo que não é de login não lê o `/etc/bashrc` sozinho: quem faz essa ponte é o `~/.bashrc` do `/etc/skel`, e é ele que acaba carregando o `profile.d`. Em shell de login o `/etc/profile` carrega o diretório direto, o que prova o `mise.sh` sem depender de home; a ponte do skel é conferida à parte.

O arquivo também não usa `return`: o zsh faz o source dele de dentro de uma
função, e um `return` ali interromperia o laço, deixando os demais scripts de
`profile.d` sem carregar.

**O mise se atualiza com a imagem, não sozinho.** Ele está em `/usr/bin`,
somente leitura, com a versão fixada em `build_files/install-upstream-bins.sh`.
Do jeito que vem, ele avisava de versão nova e sugeria `mise self-update` — que
falharia ao tentar se substituir, e apontaria para uma atualização fora do
alcance de quem usa. Dois arquivos resolvem:

```text
files/etc/mise/config.toml                            disable_update_warning = true
files/usr/lib/mise/mise-self-update-instructions.toml "atualizado junto com o sistema"
```

O primeiro fica em `/etc` porque é de lá que o mise lê a configuração de
sistema, e desligar o aviso também elimina a consulta periódica ao GitHub. O
segundo é o mecanismo que o mise oferece a empacotadores: com ele presente, o
self-update fica indisponível, e onde o mise orienta a atualizar aparece a
mensagem do Arkmos. O mise procura esse arquivo em `<instalação>/lib/mise/`,
com `<instalação>` sendo o binário canonizado dois níveis acima — `/usr`.

Como o VS Code está na imagem e não em Flatpak (seção 17.1), a extensão da
linguagem enxerga o binário que o mise instalou sem configuração extra.
Atenção a um detalhe: o terminal integrado herda o PATH do zsh, mas o processo
do VS Code herda o de quem o lançou — se a extensão não achar a toolchain que
o terminal acha, o PATH dos shims precisa estar no `environment.d` do usuário,
e não só no shell.

## 17.3 Stack principal

```text
Laravel
PHP
Inertia
React
TypeScript
Vite
ShadCN
Node
Docker
Laravel Sail
PostgreSQL
Redis
```

## 17.4 Android e Flutter: no `$HOME`, sem container

Decidido em 2026-09-28, no lugar do container `fedora-mobile` que a seção 16 previa. Tudo fica na conta, sem root e sem nada na imagem:

```text
Android Studio   .tar.gz oficial em ~/.local/share/android-studio; traz o
                 próprio Java (JBR) e se atualiza sozinho, já que a pasta é
                 da conta. Tools → Create Desktop Entry põe o atalho no menu.
Android SDK      ~/Android/Sdk, pelo SDK Manager do Android Studio
FVM              mise use -g github:leoafarias/fvm  (release binário do GitHub;
                 testado com a 4.3.1)
Flutter          fvm install / fvm use, por projeto (.fvmrc)
```

**Por que sem container.** O Android Studio não depende de nada do sistema que a imagem não traga: o Java vem com ele, o Gradle se baixa sozinho, e o código nativo é compilado pelo NDK, com o clang dele — o compilador do sistema não entra (seção 17). Direto na conta, o Android Studio e o VS Code enxergam o mesmo Flutter, o emulador abre como qualquer janela, e não há exportação de aplicativo nem diferença de caminho entre container e host. O FVM entra pelos shims do mise, e por isso está no `PATH` do terminal, do VS Code e do Android Studio.

**Não o Flatpak do Android Studio**: o sandbox atrapalha o acesso ao SDK, ao emulador e ao Flutter da conta.

**O que o sistema garante**, verificado na imagem:

- **Emulador:** o `/dev/kvm` é liberado para todos (`MODE="0666"`, na regra padrão do udev do systemd).
- **Celular por USB para o `adb`:** o `70-uaccess.rules` do systemd libera dispositivos ADB e fastboot ao usuário logado, sem regra extra.

**Desktop Linux também sem container** (desde 2026-12-15): o `clang`, o `cmake`, o `ninja-build`, o `gtk3-devel` e o `xz-devel` que o Flutter pede para esse alvo estão na imagem, junto do compilador de C (seção 17.2). Antes a decisão era deixá-los num Distrobox; com o compilador entrando na imagem para o Rust, o resto é pouco e o `flutter run -d linux` funciona direto na conta.

---

# 18. Python

Python deve ser fornecido pelo Fedora.

Preferência:

```text
Python nativo
```

Projetos devem utilizar ambientes virtuais:

```bash
python -m venv .venv
```

Evitar modificar o Python do sistema com instalações globais via `pip`.

---

# 19. Banco de Dados

Principal:

```text
PostgreSQL
```

Infraestrutura atual/futura:

```text
Supabase
```

Na imagem vão só os clientes; os servidores ficam em container, por projeto:

- `postgresql`: `psql`, `pg_dump` e `pg_restore`;
- `mariadb`: `mariadb` e `mariadb-dump`, que também falam com MySQL — para os dumps dos projetos legados em migração para Laravel.

---

# 20. Áudio

Stack:

```text
PipeWire 1.6
WirePlumber 0.5
ALSA
PulseAudio compatibility
```

Vem da base. Objetivos: áudio moderno, compatibilidade PulseAudio, gerenciamento de dispositivos, integração Bluetooth.

---

# 21. Bluetooth

```text
BlueZ 5.87
```

---

# 22. Rede

```text
NetworkManager 1.56
firewalld, zona FedoraWorkstation
```

Objetivos: Ethernet, Wi-Fi, VPN, integração com desktop.

O painel do Dux conecta em Wi-Fi e cabo. O que ele não cobre (IP fixo, hotspot, VPN, Wi-Fi corporativo, MAC por rede) fica no `nm-connection-editor`, que aparece no menu como **Conexões de rede**. O pacote do Fedora 44 não traz `.desktop` nenhum, e o editor ficava instalado e invisível: a imagem entrega o `arkmos-network-connections.desktop`. Para o terminal:

- **nmtui** (`NetworkManager-tui`) — o TUI oficial do NetworkManager, que também **edita** a conexão, inclusive o MAC.

O TUI de Wi-Fi do Omarchy, o Impala, só fala com o `iwd`, que o Omarchy adotou no lugar do NetworkManager. O fork dele para NetworkManager, o wlctl, chegou a entrar e saiu em 2026-09-29: conectar já é o painel do shell, o MAC é o Conexões de rede, e ele não edita o MAC.

**MAC por rede: o padrão do Fedora, mantido.** O Fedora gera um MAC próprio para cada rede Wi-Fi (`wifi.cloned-mac-address=stable-ssid`, em `/usr/lib/NetworkManager/conf.d/22-wifi-mac-addr.conf`): o mesmo sempre naquela rede, outro em cada rede diferente, e nunca o da placa. É privacidade em Wi-Fi público, e é o que faz uma rede que libera por **MAC cadastrado** — a de uma faculdade, por exemplo — recusar o notebook: foi o que aconteceu na sala de aula em 2026-09-28 (issue #4). Decidido manter o padrão e trocar por rede, quando preciso, para `permanent` (o MAC da placa) ou um MAC digitado. Quatro caminhos para a mesma configuração:

```text
Conexões de rede   a rede → aba Wi-Fi → MAC clonado
nmtui              Editar conexão → a rede → MAC clonado
nmcli              nmcli connection modify "<rede>" wifi.cloned-mac-address permanent
arquivo            /etc/NetworkManager/system-connections/<rede>.nmconnection,
                   [wifi] cloned-mac-address=permanent   (root)
```

O MAC da placa aparece em `ethtool -P <interface>`; o que está em uso, em `ip link`.

**Sem Tailscale.** Esteve na imagem até 2026-10-02, com o `tailscaled` habilitado, e nunca chegou a ser usado: saiu. Quem precisar instala com `rpm-ostree install tailscale`, ou o volta para a lista do Containerfile.

**Firewall na zona FedoraWorkstation**, a mesma do Fedora Workstation: portas altas liberadas na rede local. A `public`, que vinha da base, bloqueava sem avisar o LocalSend (porta 53317) e um servidor de desenvolvimento acessado pelo celular.

**Servidor SSH desligado.** A base o habilita, e com a zona que o libera, num Wi-Fi público qualquer um tentaria entrar com senha. Desabilitar na imagem não bastava: o `/etc/machine-id` nasce vazio, o systemd trata o primeiro boot como tal e reaplica os presets, e o `90-default.preset` do Fedora o habilitaria de novo. O `10-arkmos.preset` vem antes e vence; o `just check` confere o estado e o preset. A VM de teste o liga pela linha de boot (seção 30).

---

# 23. Energia

```text
tuned 2.28
tuned-ppd
```

Objetivos: gerenciamento de performance, perfis de energia, autonomia em notebook.

Os diretórios que o tuned espera em `/var` são declarados em `tmpfiles.d` e não assados na imagem — ver seção 3.4.

**Bloqueio por inatividade.** O `settings.json` do skel liga o bloqueio em 10 minutos e a tela apagada em 11, na tomada e na bateria (`acLockTimeout`, `batteryLockTimeout`, `acMonitorTimeout`, `batteryMonitorTimeout`), e o bloqueio antes de suspender (`lockBeforeSuspend`). O Dux ignora em silêncio uma chave com nome errado e fica com o padrão dele, então o `just check` confere cada chave do skel contra a lista que o próprio Dux declara, e que os tempos não estão zerados. A suspensão por inatividade fica desligada, para não interromper um build ou um download longo. Como é skel, vale para conta nova; os tempos se mudam nas configurações do Dux. No Noctalia, o mesmo padrão exigiu declarar cada ação inteira, porque ele substituía o bloco em vez de mesclá-lo (seção 34).

**Num Lock depois da suspensão.** O niri liga o Num Lock ao subir (`numlock` no `config.kdl`), mas o kernel guarda um estado de LED próprio para cada console de texto, e o da vt1 — onde roda a sessão — nasce com o Num Lock desligado. Na volta da suspensão (tampa ou menu), o kernel copia esse estado para os LEDs de todos os teclados: a luz apagava, o teclado numérico continuava digitando números, e o niri não corrigia porque, para ele, nada tinha mudado. Só bloquear a tela não passa por esse caminho. A `arkmos-numlock.service` liga o Num Lock da vt1 no boot (`setleds -D +num`; o `-D` muda também o padrão, que o kernel reaplica quando o console é reiniciado), antes do assistente de primeiro boot e do greetd. O limite: quem desligar o Num Lock no desktop e suspender recebe o LED de volta aceso com o Num Lock desligado — o inverso, no caso menos comum; apertar a tecla ressincroniza. Diagnosticado num Lenovo 82MG em 2026-10-29, acompanhando `/sys/class/leds/*::numlock` durante a suspensão.

---

# 24. NVIDIA

A primeira máquina alvo era um notebook com gráficos Intel integrados e uma **dGPU NVIDIA alternável pela BIOS**, mantida desligada. Para ela existiu, até 2026-12, a variante `arkmos-nvidia`: a mesma imagem sobre a `base-nvidia` do Universal Blue, com o driver assinado, o container toolkit, um perfil de buffer para compositores Wayland e um drop-in que pulava o `nvidia-cdi-refresh.service` sem a GPU no barramento. A troca entre as duas era `ujust arkmos-variant`.

**Descontinuada em 2026-12.** A máquina seguinte não tem NVIDIA, e o GHCR não mostrava uso além do próprio CI e de uma máquina (3 downloads da última versão em 3 dias, contando o `skopeo inspect` do rechunk). Manter a variante custava um segundo job de ~11 GB em todo push e uma imagem a mais para verificar. Saíram com ela a matriz do workflow, o `variant=` do Justfile, o label `org.arkmos.variant`, a receita `arkmos-variant` e os arquivos de `files/` só dela.

O pacote `arkmos-nvidia` continua no GHCR com a última versão publicada, sem atualizações. Quem estiver nele volta para a imagem padrão com:

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/alexrogaleski/arkmos:45
```

Se uma máquina com NVIDIA voltar a ser alvo, o caminho é o mesmo de antes: `BASE_IMAGE` apontando para a `base-nvidia`, que traz o driver pronto. O que a variante acrescentava está no histórico do Git, antes da remoção.

---

# 25. Aplicações Gráficas

Estratégia por camada:

```text
Sistema base   →  componentes necessários e o que precisa do docker/PATH do host
Flatpak        →  aplicações gráficas
Distrobox      →  ambientes específicos
AppImage       →  aplicações independentes
```

Onde fica cada aplicativo em uso:

| Aplicativo | Camada |
| --- | --- |
| Podman, Distrobox, Docker CE | imagem |
| VS Code | imagem: precisa do docker do host (seção 17.1) |
| Dux Files, Dux Calendar, Discos, assistente de impressão | imagem: integração com o sistema (25.1, 25.2) |
| Chrome, Spotify, Discord, OnlyOffice, Inkscape, Switcheroo, AnyDesk | Flatpak |
| Conexões de rede (nm-connection-editor), nmtui, wdisplays, modo dos monitores | imagem: integração com o sistema (seções 22 e 8.4) |

**Galaxy Buds Client fora da lista, desde 2026-12-14.** Entrou porque o usuário usava os fones da Samsung, e saiu quando deixou de usá-los. A imagem não desinstala Flatpaks já instalados: em quem o tinha, ele fica até um `flatpak uninstall me.timschneeberger.GalaxyBudsClient`.

| Editor de Texto do GNOME, Papers (PDF), Loupe (imagens), Showtime (vídeo), Calculadora | Flatpak |
| Fedora Media Writer, LocalSend, Teclas (treino de digitação; era o Mecalin, renomeado no Flathub) | Flatpak |
| Monitor de sistema: btop, no lugar do htop da base | imagem |
| Flatseal, Ignition (aplicativos no login), Bazaar (loja), Embellish (Nerd Fonts), DistroShelf (Distrobox), Gear Lever (AppImages) | Flatpak |
| Insync, MySQL Workbench | Distrobox, declarado num repositório privado (seção 16) |
| Android Studio, Flutter via FVM | `$HOME`, sem container (seção 17.4) |
| Tolaria, Tabularis | AppImage, pelo Gear Lever |
| Captura de tela com anotação | Dux e Satty, no `Super+Shift+3` e `Super+Shift+4` |
| Gravação de tela | Kooha, Flatpak, pelo portal de captura |

Lista declarada de Flatpaks:

```text
files/usr/share/flatpak/preinstall.d/arkmos.preinstall
```

Ela substituiu a `flatpaks.list`, que era a captura crua do Aurora, com aplicações KDE que não faziam sentido sob o niri. A lista nova parte do que de fato é usado; dos extras do Aurora ficaram só os que não são do KDE e têm uso, e o Kontainer deu lugar ao DistroShelf, que faz o mesmo com interface GNOME.

### Como a lista é aplicada

Pelo `flatpak preinstall`, que existe desde o Flatpak 1.16 justamente para isto: o sistema declara os Flatpaks que o acompanham num arquivo em `/usr/share/flatpak/preinstall.d/`, e o comando sincroniza a instalação de sistema com ele. O `arkmos-flatpak-preinstall.service` o roda a cada boot, como o próprio Flatpak recomenda:

- instala o que está na lista e falta;
- desinstala o que saiu da lista numa imagem nova, se tinha sido instalado por ela;
- não reinstala o que a pessoa desinstalou por conta própria.

É o que faz um aplicativo acrescentado aqui chegar à máquina depois do `bootc upgrade`, e um retirado sair dela, sem script de reconciliação próprio.

O arquivo não diz de qual remoto instalar. O `preinstall` resolve pelos remotos ativos, e o único é o Flathub: a base o configura e deixa os repositórios do Fedora desativados. As atualizações também são da base, pelo `flatpak-system-update.timer`, uma vez por dia. O `just check` confere que o Flathub continua configurado, porque sem ele nada seria instalado e nada reclamaria, e que todo grupo é `Flatpak Preinstall <id>` com `Branch`: um grupo que o `flatpak preinstall` não entende é ignorado em silêncio.

O serviço é `Type=exec`, e não `oneshot`. Um oneshot seguraria o `multi-user.target` até o fim da instalação, que no primeiro boot são alguns GB. Assim o boot segue, e a instalação corre em segundo plano com prioridade baixa. Sem rede, ele tenta de novo a cada minuto, por até dez vezes; o que não der fica para o boot seguinte.

A lista também leva a extensão de tema `org.gtk.Gtk3theme.adw-gtk3-dark`, como runtime. O sandbox não vê o `/usr/share/themes` do host, e sem ela um Flatpak GTK3 cai no Adwaita do runtime (seção 26.1).

### Como o Universal Blue faz

Verificado nos repositórios deles, porque a pergunta "estamos fazendo igual?" merece resposta com fonte:

- **Bluefin** declara em `/usr/share/flatpak/preinstall.d/*.preinstall` e habilita um serviço que roda o `flatpak preinstall` — o mesmo mecanismo daqui. Eles ainda mantêm um teste no build para o arquivo não desaparecer da imagem, com a justificativa explícita de que, sem ele, o aplicativo **sai** das máquinas na atualização seguinte. É a confirmação de que a sincronização nos dois sentidos é comportamento esperado, e não efeito colateral.
- **Bazzite** instala por post-script do Anaconda (`install-flatpaks.ks`), no kickstart da ISO. Funciona, mas amarra os aplicativos à mídia: quem chega por rebase não recebe nada, e a lista não se reconcilia depois.

A única diferença em relação ao Bluefin é a unidade: eles habilitam um `flatpak-preinstall.service` que o Fedora 44 não entrega — o `flatpak` 1.18.2 traz o comando, e nenhum pacote do repositório instala essa unidade. Daí o `arkmos-flatpak-preinstall.service`, com a mesma função.

### Aplicativos padrão

`/etc/xdg/mimeapps.list` aponta PDF para o Papers, imagens para o Loupe e vídeo para o Showtime; pastas e arquivos compactados para o Dux Files, calendário (`.ics`, `webcal:`) para o Dux Calendar, e `http`/`https` para o Chrome. Sem ele, o clique duplo num PDF abriria o Chrome. Os padrões do Fedora apontam para Evince, Eye of GNOME e Totem, que não existem aqui, e o sistema então escolhe qualquer aplicativo que se declare capaz de abrir o tipo — e o Chrome se declara para PDF e imagens.

Arquivos de texto (`text/plain`, Markdown, JSON, YAML, TOML, scripts) abrem no VS Code. O padrão do Fedora para `text/plain` é o nvim, um programa de terminal: o clique duplo num `.txt` abria um terminal, ou nada.

Os tipos de mídia são os que cada aplicativo declara no próprio `.desktop`. O `just check` confere que todo padrão aponta para um aplicativo da lista de preinstall ou da imagem. O "Abrir com" do gerenciador de arquivos continua mudando o padrão da conta, porque `~/.config/mimeapps.list` vence o de `/etc/xdg`.

**O id do `.desktop` muda debaixo dos pés.** O pacote da Microsoft renomeou a entrada do VS Code de `code.desktop` para `com.microsoft.VSCode.desktop` na 1.139.0 (setembro de 2026), sem deixar link de compatibilidade — e com ela mudou também o `StartupWMClass`. Um padrão que aponta para um id que não existe não dá erro: o clique duplo simplesmente volta a não abrir nada. Duas defesas:

- no `mimeapps.list`, cada tipo de texto lista **os dois ids**, `com.microsoft.VSCode.desktop;code.desktop;`. O valor é uma lista, e vale o primeiro id instalado, então a imagem funciona antes e depois da renomeação — e funcionaria se a Microsoft voltasse atrás;
- o `just check` confere que **pelo menos um** id de cada tipo existe, e confere também os ícones fixados no dock do Dux, que são ids de `.desktop` e onde não cabe listar dois (cada item é um ícone, e o antigo apareceria morto ao lado do novo). Foi essa verificação que pegou a renomeação, no CI, antes de a imagem ser publicada.

### Os Flatpaks precisam estar no XDG_DATA_DIRS da sessão

O Fedora só acrescenta as pastas do Flatpak ao `XDG_DATA_DIRS` pelo `/etc/profile.d/flatpak.sh`, que roda em shell de login. O `systemd --user`, que inicia a sessão gráfica, não passa por lá: o niri e tudo o que ele abre nasciam com `XDG_DATA_DIRS=/usr/local/share:/usr/share`.

A consequência não dá erro em lugar nenhum. O gerenciador de arquivos não encontra aplicativo capaz de abrir o arquivo, e o clique duplo numa imagem, num PDF ou num vídeo não faz nada — com o Flatpak instalado e o padrão declarado no `mimeapps.list`. O lançador do shell não sofria com isso, porque procura os aplicativos por conta própria; foi assim que o sintoma apareceu como "abre pelo menu, não abre pelo arquivo".

O `files/usr/lib/environment.d/20-arkmos-flatpak.conf` declara a lista completa para o `systemd --user`, na mesma ordem do `flatpak.sh`. O `profile.d` continua valendo para os shells e não duplica o que já estiver lá.

### Menu de aplicativos

Algumas entradas aparecem no menu sem servir para nada, e recebem `NoDisplay=true` no build; o build falha se um pacote renomear o arquivo:
- o modo servidor e o cliente do foot, que o pacote traz junto do terminal;

As entradas do Dux Files e do Dux Calendar ganham nome em português (Arquivos, Agenda). A configuração do shell aparece como `dev.duxlabs.shell`, e abre flutuando (seção 8.1).

O **nvtop**, monitor de GPU que vem da base, é um programa de terminal. Sem uma GPU que ele reconheça, como na VM, ele mostra "No GPU to monitor." e fecha na hora, levando a janela do terminal junto, e parece que nada aconteceu. No notebook, com Intel e NVIDIA, funciona. Os programas de terminal abrem pelo lançador no foot, pelo `TERMINAL=foot` do `30-arkmos-dux.conf`: o lançador do Dux usa o terminal escolhido na central, depois o `$TERMINAL` e, sem nenhum dos dois, o `xterm`, que não está na imagem. Até 2026-12-14 a variável não existia, e abrir o nvtop ou o btop pelo lançador não fazia nada, sem erro — no Noctalia funcionava, e a troca para o Dux não foi notada.

### Captura de tela

O niri captura sozinho: `Print` para uma região, `Ctrl+Print` para a tela e `Alt+Print` para a janela. No Galaxy Book o `Print` divide a tecla com o `Insert` e pede `Fn`, e por isso a captura com anotação fica nos atalhos do macOS, que no Arkmos estavam livres (mover janela entre áreas é `Super+Ctrl+número`):

- `Super+Shift+3`: o `dms screenshot full` captura a tela inteira, e o Satty a abre **em tela cheia**, no mesmo lugar — é como desenhar direto na tela. O recorte do Satty deixa só o trecho que importa;
- `Super+Shift+4`: o `dms screenshot` congela a tela e deixa escolher a região, e o Satty a abre numa janela flutuante.

O Satty anota com seta, retângulo, elipse, texto, marca-texto, borrar, caneta e **marcadores numerados** (1, 2, 3… a cada clique). `Enter` copia para a área de transferência e fecha; salvar grava na pasta de capturas. A captura vai a um arquivo temporário antes de chegar ao Satty: com `Esc` na seleção o Dux não devolve imagem, e o Satty, se abrisse, mostraria um erro de imagem vazia.

**Por que o Satty.** Até 2026-12-14 era o swappy, no `Shift+Print`. No Noctalia a anotação era do próprio shell (`noctalia msg screenshot-annotate`), com numeração, e saiu com ele; o swappy não numera. O Satty não está no Fedora nem no Flathub: vem do release do GitHub, com versão e sha256 fixados em `build_files/install-upstream-bins.sh` (o checksum confere com o `digest` que a API da release publica). Usa o GTK 4 e o libadwaita da imagem. O `.desktop` dele já vem com `NoDisplay=true` e `Exec=satty -f %f`: fica fora do menu e aparece no "Abrir com" de uma imagem. Comparados e descartados: o Flameshot, que captura pelo portal e se encaixa mal no fluxo do Dux, já com histórico de problemas no Wayland; o Ksnip, Qt e com pouca atividade; e o Gradia, que embeleza mais do que anota.

Os dois salvam em `~/Imagens/Capturas de tela`, o nome que o GNOME usa. O padrão do niri era um caminho fixo em inglês, `~/Pictures/Screenshots`, que criaria um `~/Pictures` ao lado do `~/Imagens`; a do Dux vem da variável `DMS_SCREENSHOT_DIR` do `environment.d`, e a do Satty, do `--output-filename` do atalho, com o mesmo padrão de nome do niri. O atalho cria a pasta antes, porque o Satty não a cria.

### AppImage

Tolaria e Tabularis são AppImages, e ficam com quem usa: não entram na imagem nem na lista. Quem os integra é o **Gear Lever** (`it.mijorus.gearlever`), pré-instalado do Flathub: abrir um `.AppImage` com ele o move para `~/AppImages`, cria a entrada no menu com ícone, e ele atualiza e remove pela interface. Até 2026-12-14 a escolha registrada aqui era o [AppManager](https://github.com/kem-a/AppManager), um AppImage baixado do GitHub do autor; trocou porque o Gear Lever faz o mesmo e vem do Flathub, em que a imagem já confia, sem um segundo programa a baixar à parte.

A imagem traz a `fuse-libs`, que a base não tem. AppImages com o runtime clássico a carregam para se montar, e sem ela nem abrem: `dlopen(): error loading libfuse.so.2`.

### AnyDesk sob o niri

Usar esta máquina para controlar outra funciona. Esta máquina ser controlada não: o niri compartilha a tela, mas não implementa o controle remoto de entrada (`org.gnome.Mutter.RemoteDesktop`), e sem ele o outro lado não move mouse nem digita.

### Sites como aplicativos: `ujust arkmos-webapp`

```bash
ujust arkmos-webapp add "Google Agenda" https://calendar.google.com/calendar/r ~/icone.png
ujust arkmos-webapp list
ujust arkmos-webapp remove "Google Agenda"
```

Cria um atalho no menu que abre o site no **modo app** do Chrome (`--app=URL`), e não como webapp instalado. O webapp instalado sempre desenha a barra de ferramentas dele — título, extensões, menu —, e o Chrome não tem opção para escondê-la; o modo app não tem barra de ferramentas, e com o quadro do sistema ligado no Chrome (*Usar barra de título e bordas do sistema*) também não tem barra de título, já que o niri não desenha uma. Fica só o site, com a borda e o anel de foco do niri. Visto com o Google Agenda em 2026-10-07: o webapp instalado mostrava a barra; o modo app, nada.

O atalho declara o `StartupWMClass` que o Chrome dá à janela do modo app — `chrome-<host>_<caminho com / trocado por _>-Default`, conferido com `niri msg windows` —, que é o que deixa o dock associar a janela ao ícone. O ícone sai, nesta ordem, do argumento (arquivo ou endereço), do maior ícone do manifesto do site (o mesmo que o Chrome usa ao instalar um webapp), do `apple-touch-icon` ou de um favicon grande, e por fim do genérico do tema. Sites atrás de login, como os do Google, redirecionam para a página de entrada e não mostram ícone: para eles, o ícone vai como argumento. Tudo mora na conta (`~/.local/share/applications/arkmos-webapp-*.desktop` e `~/.local/share/icons/arkmos-webapps/`); a imagem só traz o script (`/usr/bin/arkmos-webapp`), e o `just check` o exercita sem rede.

## 25.1 Gerenciador de arquivos: Dux Files, na imagem

O gerenciador de arquivos fica na camada do sistema, não em Flatpak. Ele não é um aplicativo isolado, é integração: montar pendrive (udisks), falar MTP e SMB e ter lixeira (gvfs), e implementar `org.freedesktop.FileManager1` — a interface D-Bus que o "mostrar na pasta" do VS Code e do Firefox chama. No sandbox ele precisaria de `filesystem=host` para ser útil, e ainda assim ficaria sem o resto.

Desde a troca para o Dux é o **Dux Files** (`dfiles`, pacote `dux-files`, MIT), que segue o tema do shell, implementa o `FileManager1` e é também o **seletor de arquivos** dos aplicativos: `FileChooser=dfiles;gtk;` no `niri-portals.conf`, com o `gtk` como reserva. Abre pastas e arquivos compactados (`mimeapps.list`, seção 25) e mostra miniaturas de vídeo e PDF pelo `ffmpegthumbnailer` e pelo `poppler-utils`. O Nautilus, o `file-roller` e o `sushi` saíram com ele; o `just check` confere que o Nautilus não voltou, que o `FileManager1` tem dono, e o seletor e o `Mod+E`.

Antes do Dux, a escolha tinha sido o Nautilus, contra o Thunar (que puxa o `xfce4-panel` e o `xfconf`) e o Dolphin (85 pacotes do KDE).

**Os backends do gvfs que a base não traz** entram junto: `gvfs-mtp` faz o celular ligado por USB aparecer, `gvfs-smb` abre pastas compartilhadas na rede, e `gvfs-fuse` dá a esses locais um caminho de verdade (`/run/user/UID/gvfs`), sem o qual um Flatpak ou o VS Code não abrem um arquivo que está no celular. O `papers-thumbnailer` fica, porque o Papers da lista de Flatpaks não exporta o dele para o host.

**Programas de terminal.** O GLib descobre em qual terminal abrir um programa como o btop ou o nvim por uma lista embutida que não conhece o foot. O `xdg-terminal-exec` resolve, com o foot declarado em `/etc/xdg/xdg-terminals.list`.

**Discos.** O `gnome-disk-utility` traz o aplicativo Discos — formatar pendrive, gravar imagem, ver o SMART do disco — e o montador de imagem de disco.

Os formatos de compactação vêm da base: `7zip`, `zip`, `xz`, `zstd`, `bzip2` e a `libarchive`. O `7zip` do Fedora não traz o codec RAR, por licença, e quem lê RAR é a `libarchive`. Dois limites ficam: **criar** RAR não é possível (o formato de escrita é proprietário) e RAR **com senha** a `libarchive` não abre; isso exigiria o `unrar`, que só existe no RPM Fusion *nonfree*.

**Busca.** O lançador do Dux procura arquivos pelo Dux Search (`dsearch.service`, seção 8.2). O `localsearch` da base continua instalado e, como na época do Nautilus, é pulado na sessão: a unit exige `XDG_SESSION_CLASS=user` no ambiente do `systemd --user`, que o `niri-session` não importa. O drop-in que zerava essa condição saiu junto com o Nautilus, que era quem o usava.

## 25.2 Impressão

A base já traz o obrigatório do grupo `printing` do Fedora (`cups`, `cups-filters`, `ghostscript`) e quase todos os padrões dele: `hplip`, `gutenprint`, `ipp-usb`, `colord`, `nss-mdns`, `samba-client`, `system-config-printer-udev`, além do `sane-backends` para scanner. Faltava a parte que se usa — nenhum programa permitia **cadastrar** uma impressora.

Entram o `system-config-printer`, que é o assistente, e o `cups-pk-helper`, que o deixa cadastrar sem root, pedindo autorização ao polkit em vez de exigir `sudo`. O assistente puxa o `dbus-daemon` como dependência; o barramento do sistema continua no `dbus-broker`, e o `just check` afirma isso, porque essa troca não daria erro nenhum.

O `cups-browsed` segue desligado, como no preset do próprio Fedora, que só habilita `cups.socket` e `cups.path`.

O assistente recebe um ajuste no build. Ele põe o botão **Desbloquear** na linha do menu, ocupando a altura dela inteira: sob uma barra de título isso passa despercebido, mas com o `prefer-no-csd` do niri não há barra, e o botão encosta na borda da janela. Um `sed` acrescenta 6 px de margem em cima e embaixo, e o build confere o resultado: se o pacote mudar a linha, ele falha em vez de seguir sem o ajuste.

---

# 26. Identidade Visual

O Arkmos deve possuir identidade visual própria, não derivada de nenhum outro ambiente.

## 26.1 O que já existe

Não é identidade ainda — é o mínimo para o sistema não se apresentar com metade das janelas claras e metade escuras:

```text
prefer-no-csd no niri            decoração desenhada pelo compositor
/etc/xdg/foot/foot.ini           terminal escuro, sem barra de título
/etc/dconf/db/local.d/           tema escuro no GSettings
  10-arkmos-appearance           (color-scheme, gtk-theme, ícones, cursor, fontes)
/etc/xdg/gtk-3.0/settings.ini    o mesmo tema, por um caminho que não depende
/etc/xdg/gtk-4.0/settings.ini    de portal nem de D-Bus
/usr/share/icons/Papirus         ícones Papirus-Dark, pastas em violeta
/etc/xdg-desktop-portal/         backend gtk para a interface Settings
  niri-portals.conf
/etc/greetd/config.toml          tela de login do Dux, sobre o niri de
  + niri.kdl                     /etc/greetd/niri.kdl
/usr/share/plymouth/themes/      splash de boot com o nome do sistema
/etc/xdg/fastfetch/config.jsonc  fastfetch com a logo e as cores do sistema,
                                 chaves em português
  arkmos
/usr/share/backgrounds/arkmos    papéis de parede do projeto, mais o gerado
                                 no build; os do Fedora ficam ao lado
/etc/skel/.config/dms/           tema Tokyo Night, bloqueio por inatividade,
  settings.json                  digital, notificações, dock
/etc/skel/.local/state/dms/      papel de parede padrão e fixados do dock
  session.json
/etc/skel/.config/gtk-{3,4}.0/   cores e botões de janela do Dux nos programas GTK
```

### Por que três lugares para a mesma coisa

Não é redundância por descuido — são caminhos de leitura diferentes, e cada um cobre a falha do outro:

- **GSettings (dconf)** é onde o tema "oficialmente" mora. Fora de uma sessão GNOME não há daemon de configurações para distribuir esse valor, então quem quiser saber tem de ir buscar.
- **O portal de Settings** é como aplicativos sandboxed e não-GTK perguntam. Ele lê do GSettings e responde a quem perguntar — Firefox e aplicativos Electron perguntam por aqui. O detalhe que custou um teste: a interface Settings não estava declarada no `niri-portals.conf` e caía no `default=gnome;gtk;`, ou seja, no backend do GNOME, que pressupõe componentes de uma sessão GNOME inexistentes aqui. Ninguém respondia, e cada aplicativo usava o próprio default claro.
- **`/etc/xdg/gtk-*/settings.ini`** é lido direto pela biblioteca GTK, sem D-Bus e sem portal. É a rede de segurança: se o portal não subir, o GTK3 ainda encontra o tema aqui em vez de cair no Adwaita claro.

O `user-db` vem antes do `system-db` no profile do dconf, e um `~/.config/gtk-3.0/settings.ini` tem precedência sobre o de `/etc/xdg` — então isso é padrão, não imposição.

### O alcance: por classe, não por programa

Nada disso é configurado aplicativo por aplicativo. Cada camada atende uma forma de descobrir o tema, e um programa instalado depois já nasce escuro se usar uma delas:

| Classe | Como descobre o tema | Situação |
| --- | --- | --- |
| GTK3 nativo (Firefox, GIMP…) | `settings.ini` de `/etc/xdg`, GSettings e portal | coberto pelos três |
| GTK4 / libadwaita | GSettings e portal (`color-scheme`) | coberto |
| Qt 6.5+ | portal (`color-scheme`), nativamente | coberto pelo portal — não há aplicativo Qt na imagem para confirmar aqui |
| Electron / Chromium | portal, para a parte nativa | coberto; o tema interno do aplicativo é dele |
| Flatpak | portal | parcial — ver abaixo |
| Aplicativo com tema próprio | configuração dele | fora de alcance por natureza |

Vale notar que `qgnomeplatform` e `adwaita-qt`, que eram a resposta para Qt, **não existem mais no Fedora 44**. Não é regressão: o Qt passou a ler o portal direto, e o portal é justamente o que foi consertado aqui.

### Flatpak é o caso parcial

Um Flatpak não vê `/etc/xdg/gtk-3.0/settings.ini` nem o banco do dconf do host: o sandbox tem o próprio `/etc`. O que atravessa é o portal, e por isso `color-scheme` funciona — aplicativo moderno, sandboxed, escolhe escuro corretamente.

O que não atravessa é o **tema GTK3 em si**: para um Flatpak aplicar `adw-gtk3-dark`, o tema precisa estar instalado como extensão Flatpak (`org.gtk.Gtk3theme.adw-gtk3-dark`). Sem isso ele usa o Adwaita do runtime, que respeita claro/escuro mas não é o mesmo tema.

A extensão está na lista de preinstall (seção 25) e chega junto com os aplicativos.

### Aplicativo com tema próprio: /etc/skel

O VS Code tem sistema de temas próprio, e o `workbench.colorTheme` vive no `settings.json` do usuário — nenhum portal, variável de ambiente ou configuração de sistema alcança isso.

O que alcança é semear o arquivo:

```text
files/etc/skel/.config/Code/User/settings.json
```

O `useradd --create-home` copia `/etc/skel` para o home ao criar a conta, e o assistente do primeiro boot usa exatamente essa flag. O que fica semeado:

```json
"window.autoDetectColorScheme": true,   segue claro/escuro do sistema
"window.titleBarStyle": "custom",       barra desenhada com o tema do editor
"editor.fontFamily": "JetBrainsMono Nerd Font",
"update.mode": "none",                  ver abaixo
"telemetry.telemetryLevel": "off"
```

`update.mode: none` não é preferência: numa imagem read-only o VS Code não consegue se atualizar, e sem isso ele tenta e falha periodicamente. Atualização vem com a imagem.

Isto é um **default semeado**, não configuração imposta: a partir daí o arquivo é do usuário e nada o sobrescreve. Vale só para conta nova — `/etc/skel` não alcança quem já existe.

O `just check` verifica as duas pontas: que o arquivo está na imagem com os valores que importam, e que o assistente de primeiro boot realmente o entrega no home.

O OnlyOffice segue o mesmo caminho, por outro motivo: `titlebar=system` no `~/.var/app/org.onlyoffice.desktopeditors/config/onlyoffice/DesktopEditors.conf`, para ele ocupar a coluna maximizada sem a moldura própria (seção 8.1). O resto do arquivo o próprio OnlyOffice preenche no primeiro uso.

### Esquema de cores: Tokyo Night

Escolhido em 2026-09-21. No Dux ele é um tema personalizado, e não um embutido: o `settings.json` do skel aponta para `/usr/share/arkmos/dux/tokyo-night.json` (`currentThemeName: custom`, `customThemeFile`), o mesmo arquivo que a semente da tela de login usa (seção 8.3). O Dux ignora em silêncio chave com nome errado e um tema que não consegue ler, e abre no padrão dele; o `just check` confere as chaves do skel contra a lista do próprio Dux e que o arquivo do tema é o Tokyo Night.

É do tema que saem as cores do shell — barra, painéis, notificações, tela de bloqueio —, e o `dms-greeter sync` as leva para a tela de login. As cores da arte do build (`#16161e` de fundo, `#bb9af7` de destaque) já eram as do Tokyo Night, então splash e login combinam.

### O que segue a paleta, e o que é fixo

O Dux gera, pelo matugen, arquivos de cores para outros programas a cada troca de tema. Três templates vêm desligados no skel, porque escreveriam por cima da configuração da imagem: `matugenTemplateNiri` (o anel de foco e as bordas são do Arkmos; no Noctalia, o template do niri chegou a deixar a sessão sem atalhos, seção 34), `matugenTemplateFoot` (o terminal usa o tema `tokyonight-night` do próprio foot) e `matugenTemplateVscode` (o VS Code tem tema próprio).

Os programas GTK recebem as cores pelo `gtk.css` do skel (`~/.config/gtk-{3.0,4.0}/`), que define a paleta do libadwaita em Tokyo Night e desenha a barra de título com as medidas e os botões do Dux: fechar, maximizar e restaurar, com os ícones tirados da fonte dele, ao lado do css porque o Flatpak só enxerga essas pastas do home. O `button-layout` (`appmenu:maximize,close`) fica no dconf e nos `settings.ini`, sem o botão de minimizar, que o niri não tem. O `just check` confere os ícones e o layout.

O Dux Files e o Dux Calendar leem as cores do shell num arquivo que o Dux grava quando sobe; abertos antes disso, ficavam nas cores padrão. A interface traduzida deles ganha, no build, uma nova tentativa de leitura por até um minuto (seção 11.2), e o `just check` confere.

```text
segue o tema do Dux   shell (barra, painéis, notificações, bloqueio)
                      Dux Files e Dux Calendar
                      tela de login, pelo sync
fixo em Tokyo Night   programas GTK 3 e 4 (gtk.css do skel)
                      terminal (tema tokyonight-night, do próprio foot)
                      btop (tema tokyo-night, do pacote)
                      cor de destaque do libadwaita (accent-color='purple')
                      prompt (o starship usa cores nomeadas, que vêm do terminal)
                      anel de foco do niri
                      splash de boot e wallpaper gerados no build
```

### Flatpak e AppImage

Um **AppImage** não tem sandbox: ele lê o `$HOME` de verdade, então um AppImage GTK pega o `gtk.css` da conta e segue a paleta como qualquer aplicativo da imagem. AppImage Electron ou Qt segue só claro/escuro, pelo portal, porque as cores internas são do próprio aplicativo.

Um **Flatpak** tem o próprio `/etc` e o próprio `XDG_CONFIG_HOME` (`~/.var/app/<id>/config`), e por isso não vê o `gtk.css` da conta. O que atravessa, e o que não:

| | Como | Estado |
| --- | --- | --- |
| Claro/escuro | portal (`color-scheme`) | funciona |
| Tema GTK3 (`adw-gtk3-dark`) | extensão `org.gtk.Gtk3theme.adw-gtk3-dark`, na lista de preinstall | funciona |
| Paleta (o `gtk.css` da conta) | `filesystems=xdg-config/gtk-3.0:ro;xdg-config/gtk-4.0:ro;xdg-config/kdeglobals:ro` no override global | funciona |
| Cor de destaque do libadwaita | portal (`accent-color`) | **não** |

O override global vem de `files/usr/share/arkmos/flatpak-overrides/global` e o `tmpfiles.d` o **copia** para `/var/lib/flatpak/overrides/global` — cópia, e não symlink, para que `flatpak override` continue funcionando depois, e só quando o destino não existe, para não desfazer o que a pessoa mudar.

A cor de destaque é a exceção conhecida. O `accent-color='purple'` do dconf vale para os aplicativos libadwaita **da imagem**; um Flatpak pergunta ao portal, e o backend `gtk`, que é o nosso, não implementa essa chave (o do GNOME implementa, mas ele pressupõe uma sessão GNOME — foi por isso que a interface Settings ficou no backend `gtk`, seção 26.1). Então um Flatpak libadwaita fica com o azul padrão dele até o backend `gtk` ganhar a chave.

**Trocar de tema**, pelas configurações do Dux, muda o shell, os aplicativos do Dux e, depois de um sync, a tela de login — inclusive para uma paleta gerada a partir do papel de parede. O resto da segunda lista continua em Tokyo Night até ser editado. O que se escolhe vive em `~/.config/dms/settings.json`.

### Barra, dock e painéis

A barra e os painéis estão no padrão do Dux; a personalização que o Noctalia tinha (seção 34) não foi refeita. O que o skel muda:

- o **dock** fica oculto até o ponteiro chegar à borda (`autoHide`), com VS Code, Spotify, AnyDesk e Bazaar fixados no `session.json`. Cada item fixado é um id de `.desktop`, e um id que não existe vira ícone morto, sem aviso. A renomeação da entrada do VS Code (`code` → `com.microsoft.VSCode`, na 1.139.0) teria causado isso em silêncio; o `just check` confere os fixados contra a lista de Flatpaks e os `.desktop` da imagem;
- o **layout do niri** que a central do Dux escreve: gaps de 16 px, raio de 8 px e borda de 3 px, os mesmos da configuração da imagem;
- o **relógio** em 24 horas e a localização automática para o clima;
- **transparência e desfoque**, escolhidos no notebook em 2026-12-12: painéis e pop-ups a 50% (`popupTransparency`), a camada da frente a 35% (`foregroundLayerTransparency`), o dock a 25% e o desfoque ligado, com a borda (`blurEnabled`, `blurBorderEnabled`, `blurStrength` 157). O desfoque é do niri: o Dux o escreve no `~/.config/niri/dms/layout.kdl`, e o `wpblur.kdl` põe a camada do papel de parede desfocado do Dux no fundo do niri (`place-within-backdrop`). Os dois entram pelos includes do skel (seção 8.1).

Os cantos inferiores da tela trocavam de coluna no Noctalia (`[hot_corners]`, seção 34). Não foram refeitos, porque não fazem falta: clicar na lateral da tela, no pedaço da coluna vizinha que fica à mostra, foca essa coluna, e o niri rola a vista até ela. É comportamento do niri, e não do Dux — o Dux não tem ação de canto nem de borda para colunas. Os *hot corners* do niri (`gestures { hot-corners }`) só abrem a visão geral, e ficam no padrão: o canto superior esquerdo. Notado no notebook em 2026-12-14.

A regra das exportações do Noctalia continua valendo para o que entrar no skel: nada de papel de parede pessoal (arte de terceiro não entra no repositório, seção 28.4), nada de estado de máquina (último papel de parede, papel por monitor) e nada que grave nome de monitor ou coordenadas em pixels.

### Notificações

Quem implementa o `org.freedesktop.Notifications` é o próprio Dux (o `dms.service` é `BusName=org.freedesktop.Notifications`) — por isso a imagem **não** instala o mako: seriam dois daemons para o mesmo barramento, um deles parado. O `just check` confere que sobra um.

Há uma regra para o Spotify, que notifica a cada troca de música: ela é ignorada (`notificationRules`), porque a barra já mostra o que toca. O resto fica como vem do Dux.

### Papéis de parede

Nove imagens geradas por IA pelo autor do projeto, em WebP 1920x1081 de ~250 KB cada, mais o `arkmos.webp` que o `render-artwork.sh` desenha com o nome do sistema. Todas em:

```text
files/usr/share/backgrounds/arkmos/
```

O padrão é o `arkmos-default.webp`, declarado no `session.json` do skel e na semente da tela de login. O Dux desenha o papel de parede pelo Qt, e o `.webp` precisa do plugin `qt6-qtimageformats`: sem ele o fundo sobe preto, sem erro, e o `just check` confere.

Os do Fedora entram ao lado, para a escolha não se limitar aos do projeto: o da versão, dia e noite em JPEG XL (`f44-backgrounds-base`, em `f44/`), e o conjunto complementar do Workstation, doze imagens em versão clara e escura (`fedora-workstation-backgrounds`, em `fedora-workstation/`). O nome do primeiro sai do `rpm -E %fedora` no Containerfile, e acompanha a troca de versão sozinho. O `desktop-backgrounds-gnome` fica de fora: são texturas de ladrilho antigas, e ele traz overrides de gsettings para o GNOME.

O `just check` confere que o padrão existe e que cada coleção tem imagem num formato que o seletor lista.

São arte própria, e é isso que as deixa entrar num repositório público: arte de terceiro sem licença clara fica fora do repo e da imagem (seção 28.4).

### Ícones: Papirus-Dark, pastas em violeta

O tema de ícones é a **Papirus-Dark**, a variante da Papirus feita para tema escuro: os ícones pequenos de barra e de ferramenta vêm claros. Ela traz só o que difere e aponta, por symlink, para os diretórios da Papirus em todo o resto, por isso a imagem instala os dois pacotes (`papirus-icon-theme` e `papirus-icon-theme-dark`). Antes a imagem usava a Papirus comum, que é a variante para tema claro.

As pastas trocam o azul padrão pelo violeta, o tom de destaque do Arkmos. A Papirus traz cada pasta em todas as cores, e o nome sem cor é um symlink para a padrão (`folder.svg -> folder-blue.svg`). O `build_files/papirus-folders.sh` reponta esses symlinks, que é o que faz o `papirus-folders` do próprio projeto; o Fedora não o empacota. O script falha o build se trocar menos links do que o esperado, para que uma mudança de estrutura no tema não publique pastas azuis sem aviso.

A escolha saiu de uma comparação lado a lado com Adwaita, Yaru, Breeze, Numix, Pop e Colloid. O Colloid, que tem uma variante Dracula própria, ficou de fora por não estar nos repositórios do Fedora.

**Outros temas para escolher na central do Dux** (desde 2026-12-15). O padrão continua a Papirus-Dark violeta, e a imagem traz alternativas para trocar quando quiser, sem rebuild:

- **Papirus-Dark-`<cor>`**, nas cores blue, grey, bluegrey, teal, magenta, pink e indigo — as que conversam com o Tokyo Night e o Dracula, mais os cinzas. A Papirus só tem um `folder.svg`, então uma segunda cor não cabe dentro dela: o `build_files/papirus-variants.sh` cria, para cada cor, um tema mínimo que herda a Papirus-Dark e só traz os diretórios `places`, com os nomes padrão apontando, por symlink, para a cor dele no Papirus. São só links; não pesam;
- **Yaru**, os ícones do Ubuntu, do pacote `yaru-icon-theme` do Fedora (~58 MB), com as dez cores em clara e escura. Para o Arkmos, as que combinam são `Yaru-purple-dark`, `Yaru-magenta-dark` e `Yaru-blue-dark`. Ele herda o Humanity, que não está no Fedora: os poucos ícones que faltam caem no genérico.

Testados lado a lado no notebook, na mesma data, e deixados de fora: o Tela, e o MoreWaita com as pastas coloridas do Adwaita-colors, que vêm só do GitHub e somariam ~80 MB. O Colloid, que agradou pelas pastas, tem ícones de aplicativo quadrados, no estilo do Mint.

### Cursor: Bibata Modern Ice

Escolhido em 2026-09-24, no lugar do Adwaita. A variante Ice é a branca, de pontas arredondadas: é a que mais aparece contra o fundo escuro do Tokyo Night.

O Fedora não empacota o Bibata — os temas de cursor do repositório são Adwaita, Breeze, Oxygen e Bluecurve —, então ele vem do release upstream, como a Nerd Font: `build_files/install-cursor.sh`, versão 2.0.7 fixada, 1,7 MB. O release não publica checksum, e o SHA256 fixado foi calculado no download de 2026-09-24; dali em diante, qualquer mudança no arquivo servido falha o build. A licença é GPL-3.0, redistribuível.

**O preto também vem na imagem.** O Bibata Modern Classic, a variante preta, é instalado pelo mesmo script (checksum calculado em 2026-09-28), e a conta troca com `ujust arkmos-cursor preto` — ou `branco` para voltar. Não há aplicativo gráfico para isso: o `nwg-look`, o configurador de tema e cursor mais usado fora do GNOME, não está no Fedora, e nenhum deles escreveria a configuração do niri. A receita mexe nos dois lugares que a conta controla: o `cursor-theme` do dconf da conta, que vence o do sistema, e o `~/.config/niri/cursor.kdl`, que a configuração do niri inclui. A tela de login continua com o branco.

O nome do tema é declarado em vários lugares, e cada um alcança uma classe de programa:

```text
/etc/dconf/db/local.d/10-arkmos-appearance   GTK4 e libadwaita, pelo GSettings
/etc/xdg/gtk-{3.0,4.0}/settings.ini          GTK sem D-Bus nem portal
/etc/niri/config.kdl (cursor)                o desktop, e XCURSOR_THEME e
                                             XCURSOR_SIZE para Electron, Qt e XWayland
/etc/greetd/niri.kdl e a semente do greeter   a tela de login
```

Nome errado em qualquer um deles não dá erro: aquele programa cai no cursor padrão, e o sistema fica com dois cursores conforme a janela. O `just check` confere que eles concordam e que o tema está instalado.

### Arte gerada no build

O splash de boot e o wallpaper padrão não são imagens versionadas: saem de `build_files/render-artwork.sh`, a partir de fonte, cores e formas. O repositório e a imagem publicada são públicos, e arte tirada de site de wallpaper não tem autor nem licença identificáveis (seção 28.4).

A logo do README também sai desse script: `just logo` o roda com `ARTWORK_LOGO` e grava `.github/assets/logo.png` — mesma fonte e mesmas cores do splash, para o repositório não divergir do que a máquina mostra no boot. É o único produto do script que vai para o Git, porque o README precisa de um arquivo.

As cores são as que o Tokyo Night e o Dracula têm em comum — fundo índigo quase preto e lavanda como destaque (`#bb9af7` num, `#bd93f9` no outro) —, para que o boot e o desktop combinem com qualquer um dos dois. 

O Dux só lê configuração do home, então o wallpaper padrão chega pelo `/etc/skel` (`.local/state/dms/session.json`), como os defaults do VS Code. A tela de bloqueio usa o wallpaper do desktop.

A tela de login recebe tema e papel de parede pelo `dms-greeter sync`, que a pessoa roda pelas configurações do Dux (Configurações → Greeter) e que pede a senha de administrador: ele grava em `/var/cache/dms-greeter` e, com `--auth`, no PAM do greetd. Quem está no grupo `greeter` pode sincronizar só o próprio perfil, sem senha (`--profile`). O sync não é automático. Numa instalação nova, quem faz o papel do primeiro sync é a semente da imagem (seção 8.3). Um wallpaper pessoal é escolhido na conta, pela interface do Dux, e o sync o leva para o login. Ele não entra no repositório.

O que é **só da tela de login**, e por isso fica no `/etc/greetd/niri.kdl` e não no sync: o teclado, o Num Lock, o toque do touchpad e o cursor.

Até a troca, o login era o Noctalia Greeter, com sync automático, uma regra de polkit para dispensar a senha e uma semente própria (`noctalia-greeter-sync.toml`); o histórico está na seção 34.

## 26.2 O que falta

Já definidos: o esquema (Tokyo Night), os ícones (Papirus-Dark com pastas em violeta), os papéis de parede e o cursor (Bibata Modern Ice) — todos na seção 26.1 —, e a fonte da interface, Google Sans Flex (seção 14). O Zsh segue o esquema pelas cores do terminal (seção 9).

Falta:

- **barra e painéis do Dux**, que estão no padrão dele; a personalização do Noctalia (seção 34) não foi refeita; os cantos que trocavam de coluna não fazem falta, porque o clique na lateral faz o mesmo (seção 26.2);
- **cor de destaque em Flatpak libadwaita**, que depende do portal expor a chave (seção 26.1);
- **layout da tela de bloqueio**, que é estado de máquina, por decisão (seção 34).

Objetivo:

```text
Um ambiente coerente e reconhecível como Arkmos.
```

---

# 27. Boot e Console

O objetivo é um boot limpo, sem esconder erros reais.

## 27.1 Argumentos de kernel

```text
files/usr/lib/bootc/kargs.d/10-arkmos.toml
kargs = ["rhgb", "quiet", "loglevel=3", "rd.udev.log_level=3"]
```

## 27.2 Splash de boot

```text
files/etc/plymouth/plymouthd.conf          Theme=arkmos
files/usr/share/plymouth/themes/arkmos/    o .plymouth do tema
build_files/render-artwork.sh              a arte, gerada no build
```

O padrão do Fedora é o `bgrt`, que desenha o logo gravado no firmware — nesta máquina, o da Lenovo. O tema do Arkmos usa o plugin `two-step`, o mesmo do `spinner`: o nome `arkmos` em JetBrains Mono Light, a animação do spinner recolorida em lavanda, fundo índigo em degradê. Nos modos de atualização, o aviso em português vem como subtítulo, abaixo do nome.

**O nome é texto, e não imagem** (desde 2026-12-15). Até então era um PNG (`watermark.png`) gerado no build, e saía borrado no Galaxy Book: o `plymouth.debug` mostrou a tela em 2880x1800 nas duas fases do boot — a do firmware (`simpledrm`, a partir de 1 s) e a do `xe` (5 s) —, e o Plymouth em escala 2, trabalhando em 1440x900 e dobrando cada pixel das imagens. A resolução do firmware não era o problema. O `two-step` não tem imagem @2x; o `Title` de cada modo, que ele escreve com a fonte na escala da tela, tem. Por isso o nome é o `Title` de todos os modos, alinhado onde ficava a imagem, e a JetBrains Mono Light vai para o initramfs junto com o tema. Isso pediu um passo a mais: no initramfs o Plymouth escreve com o `label-freetype`, que ignora a família do `Font`/`TitleFont` — vê só se o nome tem "Mono" e o tamanho — e usa o arquivo que o `plymouth-populate-initrd` achou para `fc-match monospace`, a Noto Sans Mono do sistema. As mensagens do splash saíam nela desde o começo. O Containerfile roda o dracut com um `FONTCONFIG_FILE` próprio, em que `monospace` é a JetBrains Mono Light; o padrão do sistema não muda, e o build falha se a regra deixar de pegar. Perdeu-se o espaçamento extra entre as letras e a cor lavanda clara: o rótulo do Plymouth é branco, sem opção de cor. A animação, de 32 px, segue ampliada, mas é pequena e se move. Entre 3,7 s e 5 s a tela fica sem splash, enquanto o `xe` substitui o framebuffer do firmware.

**O tema só vale dentro do initramfs.** O `plymouthd` arranca do initramfs e continua, depois do switch-root, com o tema que carregou lá. O initramfs da base foi gerado com o `bgrt`: trocar o `plymouthd.conf` sem regerá-lo passa em qualquer verificação que olhe o sistema de arquivos, e o boot continua com o logo do fabricante.

Por isso o `Containerfile` roda o `dracut` com os mesmos argumentos que a base usou (visíveis no `lsinitrd`, linha "Arguments") e com os `dracut.conf.d` que ela instalou. Rodando depois de todo o `/etc`, o initramfs também passa a levar o teclado `br`, que é onde uma senha de LUKS seria digitada.

O `just check` confere o initramfs, e não só o `/usr`: tema, `plymouthd.conf`, teclado e o módulo `ostree` — sem ele o deployment não é montado e não há boot.

**Custo medido: 249 MB.** É o tamanho da camada com o initramfs regerado. O arquivo da base continua na camada dela, então é quanto a imagem cresce — e, como o initramfs já sai comprimido com zstd, o download cresce praticamente o mesmo. Comparado ao da base, o initramfs novo tem exatamente os mesmos módulos do dracut e os mesmos arquivos; muda o tema do Plymouth e entra o `vconsole.conf`. A comparação pegou uma diferença, já corrigida: sem `/var/roothome` no container de build — ele só nasce no boot —, o dracut não instalava o `/root`. O diretório é criado só durante o dracut.

**O kernel do initramfs é o do pacote, e não o único diretório de módulos.** O passo exigia exatamente um diretório em `/usr/lib/modules`, e a base `44-20261017.1` do Universal Blue veio com dois: o `7.2.10`, do `kernel-core` instalado, e um `7.2.11` com 11 arquivos e sem `vmlinuz`, resto de outro build. O build agendado de 2026-10-17 parou nas duas variantes; a base seguinte já não tinha o resto. Agora a versão sai de `rpm -q kernel-core`, com `vmlinuz` obrigatório, e um diretório que não seja dela só gera aviso — o `bootc container lint` aceita a base com o resto, conferido.

## 27.3 Resolvido na 0.8.0

- **Status do systemd por cima do assistente de firstboot** — seção 12.3.
- **`nvidia-cdi-refresh` falhando em todo boot** — seção 24 (variante já descontinuada).
- **`greetd` em loop de restart** — seção 8.3.
- **Pausa final do assistente sem prazo**, que em janela pequena parecia travamento — seção 12.2.
- **Config do greetd rejeitada pelo parser dele**, e o fallback de vt1 brigando com o `Restart=always` do greetd — seção 8.3. Foram as duas falhas do segundo teste em VM.
- **`grub-boot-success.service` falhando em toda sessão.** O preset do Fedora habilita essa unit de usuário; ela roda `grub2-set-bootflag boot_success` dois minutos depois do login e grava no `grubenv`, e no bootc o `/boot` é somente leitura ("Creating tmpfile failed: Read-only file system"). Ela serve ao menu automático do GRUB, que aqui não se usa — quem cuida das entradas de boot é o bootc. Mascarada no build.

## 27.4 Ruído conhecido e aceito

Dezenas de `Failed to resolve group 'audio' / 'utmp' / 'tty'…` do `systemd-tmpfiles` no initramfs. Comparado com o Aurora instalado: acontece igual lá (167 ocorrências no boot atual). É comportamento do Fedora no initrd, não do Arkmos, e não vale divergir da base por isso.

Duas linhas do `dbus-broker-launch` a cada sessão que sobe, no login e quando a tela de login volta no desligamento:

```text
Policy to allow eavesdropping in /usr/share/dbus-1/session.conf +31:
  Eavesdropping is deprecated and ignored
```

Vêm do `session.conf` do pacote `dbus` do Fedora, que ainda declara a política antiga de *eavesdropping*; o `dbus-broker` a ignora e avisa. É arquivo da distribuição, não do Arkmos, e mexer nele seria divergir da base para calar um aviso sem efeito.

O outro aviso obsoleto, esse **corrigido**, era o `Calling import-environment without a list of variable names is deprecated.`, que aparecia no console entre a senha e o desktop: vinha do `niri-session` do pacote chamando `systemctl --user import-environment` sem lista. O build passa a lista (ver Containerfile), porque a forma sem ela não é só feia — está deprecada, e quando deixar de funcionar a sessão nasceria sem o ambiente do login sem nada avisar.

A lista pede só as variáveis que existem, com `${VAR+VAR}`: a primeira versão listava todas, e o `systemctl` passou a imprimir `Environment variable $DISPLAY not set, ignoring.` uma vez por ausente — no login, `DISPLAY` e `WAYLAND_DISPLAY` ainda não existem, e um aviso virou vários.

É **remendo temporário**, e o problema é conhecido no upstream: a issue [niri-wm/niri#3572](https://github.com/niri-wm/niri/issues/3572) acompanha o aviso, a [#4624](https://github.com/niri-wm/niri/issues/4624) descreve exatamente este sintoma num setup greetd + noctalia-greeter (fechada como duplicata) e a [#3776](https://github.com/niri-wm/niri/pull/3776) é a correção em andamento — ela registra que o import sem lista sobrescreve o que o gerenciador já tem do `environment.d`, e é por isso que `LANG` e `XDG_DATA_DIRS` ficam fora da nossa lista. O `sed` confere a linha original antes de alterá-la: quando o pacote vier corrigido, o build falha de propósito e o remendo sai.

## 27.5 Nome no menu de boot

O título de cada entrada de boot sai do `PRETTY_NAME` do `/usr/lib/os-release` da deployment, e até 2026-09-29 era o do Fedora, com a data da base do Universal Blue — "Fedora Linux 44.20260928.0 (Forty Four)", nem a versão da imagem era. O Containerfile reescreve o arquivo no fim do build, onde a versão é conhecida, como o Aurora e o Bluefin fazem:

```text
NAME="Arkmos"
PRETTY_NAME="Arkmos 45.AAAAMMDD.N"
VERSION / OSTREE_VERSION                    a versão da imagem
DEFAULT_HOSTNAME, HOME_URL, BUG_REPORT_URL  do Arkmos
ID=fedora, VERSION_ID=44                    mantidos
```

O `ID` fica `fedora` de propósito: dnf, distrobox e os scripts do Universal Blue o consultam para saber em que sistema estão, e trocá-lo seria quebrar em silêncio o que depende dele. É o nome que aparece — no boot, no `hostnamectl`, no fastfetch —, não a identidade do sistema. As entradas de boot são escritas quando a deployment é criada: a atual continua com o título antigo até sair da lista, e a próxima atualização já nasce como Arkmos. Em build local a versão é `dev`.
---

# 28. Verificação e CI

## 28.1 Verificações

```text
tests/check-image.sh
```

Um script só, usado pelo `just check` e pelo CI. Antes as duas listas eram mantidas à mão em lugares separados e já divergiam, o que significa que uma verificação nova valia num fluxo e não no outro.

O critério para uma verificação entrar ali é ser **um erro que a imagem consegue esconder**: algo que constrói, passa no lint e só aparece como falha no boot da máquina.

Cobertura atual:

```text
bootc container lint
systemd-analyze verify das units do Arkmos
locale pt_BR.utf8, timezone, KEYMAP=br, hostname
conta do greeter referenciada em greetd/config.toml existe na imagem
sessão Wayland do Niri registrada, niri validate
systemd-tmpfiles --dry-run (resolve usuários e grupos de verdade)
pacotes essenciais e componentes herdados da base
ausência de podman-docker
serviços habilitados, greetd como display-manager
ausência da pilha NVIDIA
binários upstream instalados e executáveis, Nerd Font patched presente
config do zsh carregando inteira SEM REDE, com plugins e módulos
starship.toml lido e parseado (e não caindo no default em silêncio)
assistente do primeiro boot rodando de ponta a ponta em container
prefer-no-csd ativo, foot.ini válido, barra de título desligada
banco do dconf compilado e profile apontando para ele
opções do tuigreet conferidas contra o --help
greetd lendo o próprio config (o parser dele, não o do Python)
fallback de vt1 existindo e ligado ao greetd
```

Três desses merecem nota, porque cobrem erro que só apareceria com a máquina instalada:

- **o assistente do primeiro boot roda de verdade**, num container descartável, com as respostas vindas do stdin — ele executa uma única vez na vida de uma instalação, e um erro ali deixa a máquina sem conta para entrar;
- **as flags do tuigreet são conferidas contra o `--help`**, porque uma flag inexistente reproduz exatamente a tela preta da seção 8.3 — e rodar o tuigreet não denuncia isso: sem tty ele estoura no terminal antes de reclamar do argumento, e sai com código 0;
- **o banco do dconf é verificado compilado**, porque sem o `dconf update` os arquivos-fonte ficam na imagem sem efeito nenhum e nada indica o motivo;
- **o config do greetd é validado pelo greetd**, e não por um parser TOML qualquer: o do Python aceita o que o do greetd rejeita, e foi assim que um arquivo inválido chegou à VM.

Dois detalhes que a experiência impôs:

- `/etc/hostname` é lido com `podman cp` de um container criado, não com `podman run`: o podman faz bind-mount desse arquivo com o id do container, então dentro de um `run` ele sempre existe e a verificação passaria com a imagem vazia.
- `zsh -i` no container roda sem tty, então o zle não existe e o zsh-syntax-highlighting não instala os widgets: a verificação confere a variável dele (`ZSH_HIGHLIGHT_HIGHLIGHTERS`), e não a função.
- As verificações do zsh e do mise rodam com `HOME=/tmp`: o `/root` da imagem é link para `var/roothome`, que só nasce no boot, e sem home gravável a verificação mediria o container descartável em vez da imagem.
- O starship é conferido com `starship print-config`, procurando uma linha que só existe no arquivo da imagem: prova que ele achou o arquivo e que o TOML é válido — inválido, ele cai no padrão em silêncio. Não usar `starship config`, que abre o `$EDITOR` e pendura o build.
- O `bootc container lint` já roda como última camada do Containerfile; o `check-image.sh` o repete para a falha aparecer como passo próprio no log do CI.

## 28.2 CI

```text
.github/workflows/build.yml
```

O workflow tem duas funções, e elas entram em momentos diferentes do projeto.

**Verificar** vale agora. Cada push e cada pull request na `main` constrói a imagem e roda o mesmo `tests/check-image.sh` que o `just check` roda na máquina. É o que pega regressão enquanto o projeto muda rápido, sem depender de alguém lembrar de verificar antes de commitar.

**Publicar** é a peça que transforma o Arkmos de "reconstruir e reinstalar" em um sistema atualizável por `bootc upgrade`. Acontece de duas formas, e nunca num push — os pushes são muitos, e boa parte é documentação:

- **toda semana**, pelo `schedule` (sábado às 06:00 UTC), para a máquina instalada acompanhar a base do Universal Blue mesmo numa semana sem commit;
- **à mão**, pelo `workflow_dispatch` com a caixa `publish` marcada, quando uma mudança precisa chegar antes do sábado.

As tags seguem o esquema por data: `45.AAAAMMDD.N`, mais `45` e `latest`. A tag do Fedora fixa a versão major: quem segue `arkmos:44` continua no 44 até um `bootc switch` para a `45`, e a `44` deixa de receber publicações quando o `FEDORA_MAJOR` do workflow muda.

Detalhes do desenho:

- **Um job de build só.** Até 2026-12 havia uma matriz com a variante NVIDIA em job próprio, porque as duas imagens juntas não cabiam no disco do runner; com a variante descontinuada (seção 24), a matriz saiu.
- **`schedule` semanal, e não diário** (ligado em 2026-09-25, com o notebook instalado e recebendo atualização). As tags da base expiram em 4 semanas; a retenção guarda ~6 publicações, o que dá 6 semanas de histórico, contra 6 dias num cron diário; e cada publicação é um download na máquina. Os Flatpaks, que têm o navegador, se atualizam sozinhos todo dia. O horário, 03:00 em Brasília, deixa a meia hora de build terminar antes das 04:00, quando o `rpm-ostreed-automatic` prepara a versão nova para o próximo boot. O GitHub desliga workflows agendados depois de 60 dias sem atividade no repositório, com aviso por e-mail.
- **Uma publicação não é cancelada por um push.** O evento faz parte do grupo de `concurrency`, e só push e pull request cancelam o anterior: um push no meio de uma publicação a interromperia entre o push da imagem e a assinatura.
- **Assina com cosign** quando o secret `SIGNING_SECRET` existe.
- **Nome do registry em minúsculas.** O dono da conta é `AlexRogaleski`, e `github.repository_owner` vem com as maiúsculas; o podman recusa o nome ("repository name must be lowercase"). O workflow monta `ghcr.io/alexrogaleski` num passo de shell e passa o mesmo valor ao build, para a política de assinatura apontar para onde a imagem é publicada.
- **O digest assinado é o publicado.** O push recomprime as camadas, e o manifesto no registry tem outro digest que o da imagem local — que o `podman inspect` continua mostrando mesmo depois do push. O workflow assina o digest do `--digestfile` e para se as três tags saírem com digests diferentes.

- **O cosign faz login próprio.** Ele não lê o arquivo de autenticação do podman, e sim a configuração do Docker: sem `cosign login`, a assinatura falha com `UNAUTHORIZED` depois de o push ter dado certo. Foi assim que a primeira publicação terminou com a imagem no registry e sem assinatura.
- **O formato da assinatura importa.** No cosign 3, `--new-bundle-format` vem ligada: a assinatura vira um bundle Sigstore anexado pela API de referrers, que o GHCR não suporta — e o cosign cai numa tag de índice `sha256-<digest>`. O podman e o bootc leem a *sigstore attachment* clássica, na tag `sha256-<digest>.sig`, que nesse formato não existe. O CI assina **e** verifica com `--new-bundle-format=false` — e, ao assinar, também com `--use-signing-config=false`, que no cosign 3 vem ligada e exige o formato novo: sozinha, a primeira opção é recusada antes de assinar. Sem isso, a imagem é validada pelo cosign e recusada pela máquina.
- **O CI confere a assinatura publicada**, com a mesma chave pública que vai dentro da imagem. É a verificação que a máquina instalada vai exigir no `bootc upgrade`.
- **Um job de `lint` em paralelo**, com shellcheck, actionlint e a sintaxe do Justfile, pelas mesmas receitas que rodam na máquina. Job separado, e não um passo do build: responde em menos de um minuto e não segura a publicação, que leva meia hora.
- **Rechunk antes de verificar e publicar** (seção 28.5).
- **Ferramenta instalada depois da limpeza de disco.** O job de build apaga o `$AGENT_TOOLSDIRECTORY` para caber a imagem, e é justamente ali que a action do `just` guarda o binário. Instalado antes, o `PATH` apontava para um diretório que deixava de existir, e o passo do rechunk morria com `just: command not found` depois de nove minutos de build. Um `just --version` logo após a instalação transforma isso em falha de um segundo.
- **O `just` tem versão fixada** (1.57.0), a mesma da máquina: o formatador muda de uma versão para outra, e o `just --fmt --check` passava na máquina e falhava no CI, que instalava a mais recente. A action é a que o image-template do Universal Blue usa (`extractions/setup-just`), fixada por commit.
- **O lint roda com `ARKMOS_LINT_CONTAINER=1`**: o runner traz shellcheck 0.9.0, contra a 0.11.0 fixada no projeto, e versões diferentes acusam coisas diferentes (seção 29).
- **Espaço em disco.** O runner vem com pouco espaço livre: a imagem passa de 8 GB por causa dos codecs da base. O job apaga `/usr/share/dotnet`, `/usr/local/lib/android`, `/opt/ghc`, `/usr/local/share/boost` e o `$AGENT_TOOLSDIRECTORY` antes de construir.
- **O número da versão não é a rede de segurança.** O esquema `45.AAAAMMDD.N` segue Fedora e Universal Blue; quem desfaz uma versão ruim é o `bootc rollback`.

O digest assinado, o login do cosign e o formato da assinatura só apareceram ao publicar de verdade, porque é o único trecho que um push comum não executa.

### Como publicar

1. Na aba **Actions** do GitHub: workflow **build** → **Run workflow**, branch `main`, caixa **publish** marcada. Pela linha de comando, `gh workflow run build.yml -f publish=true`.
2. **Só na primeira vez:** pacote de conta pessoal nasce **privado**, e o `bootc switch` não baixa imagem privada sem login. Em *Packages → arkmos → Package settings → Change visibility*, marcar **Public**. **Não tem volta** — pacote público não pode voltar a ser privado.
3. Conferir a assinatura: `cosign verify --key files/etc/pki/containers/arkmos.pub ghcr.io/alexrogaleski/arkmos:latest`.

### Por que o repositório é público

Não é só preferência: é o que torna este workflow viável. Em conta gratuita do GitHub, repositório privado tem **500 MB** de cota no GitHub Packages, e a imagem ocupa cerca de 4 GB comprimida — a primeira publicação estouraria a cota por uma ordem de grandeza. Repositório público tem Actions ilimitado e registry sem cota.

O projeto já era construído com essa hipótese: nada pessoal é declarado na imagem, e a conta nasce no primeiro boot (seção 12.4).

### Retenção

Cada publicação cria **uma** versão (um digest) carregando três tags: `45.AAAAMMDD.N`, `45` e `latest`. Sem limpeza, nada remove as anteriores e cada uma ocupa ~4 GB. Em repositório público isso não custa cota, mas uma listagem com centenas de versões deixa de ser navegável — e com o `schedule` ligado ela cresce sozinha.

Dois passos, com critérios diferentes:

- **Versões sem tag são removidas todas.** Mover `44` e `latest` para a versão nova deixa a anterior sem nenhuma tag apontando para ela; não dá para referenciá-la por nome e ela não é alvo de rollback.
- **Doze versões de histórico são mantidas.** E a conta não é uma versão por publicação: cada publicação cria **duas** versões, a imagem e a assinatura do cosign, que no registry é um artefato próprio. Doze são portanto cerca de seis publicações. O valor era 5, o que deixava duas publicações — pouco o bastante para, durante os testes da 0.8.0, apagar no meio do caminho as versões que serviam de teste negativo. Isto é histórico de imagem, para reinstalar do zero uma versão que se sabe boa; o rollback do dia a dia é local e não depende do registry.

## 28.3 Assinatura

A imagem verifica a própria procedência quando existe um par de chaves cosign configurado. Enquanto não existe, o build segue e a imagem funciona — apenas sem verificar de onde veio.

### Como configurar

**Já configurado.** O par foi gerado com cosign v3.1.3 e a chave privada está cifrada com scrypt.

```text
~/.local/share/arkmos-signing/   (modo 700)
├── cosign.key        privada, cifrada          → secret SIGNING_SECRET
├── cosign.password   senha da chave            → secret COSIGN_PASSWORD
└── cosign.pub        pública                   → files/etc/pki/containers/arkmos.pub
```

Esse diretório é o único lugar onde a chave privada e a senha existem fora dos secrets do GitHub: **perder os dois significa não poder mais assinar com essa identidade**, e a saída seria gerar um par novo e atualizar a chave pública na imagem — o que invalida as assinaturas antigas.

O `.gitignore` bloqueia `cosign.key`, `cosign.password` e `*.key` como rede de segurança contra cópia acidental para dentro do repositório.

Para gerar de novo, se algum dia for preciso:

```bash
cosign generate-key-pair            # o cosign não é empacotado pelo Fedora
gh secret set SIGNING_SECRET  < cosign.key
gh secret set COSIGN_PASSWORD < cosign.password
cp cosign.pub files/etc/pki/containers/arkmos.pub
```

O `cosign` não é empacotado pelo Fedora; o binário vem do release upstream, como starship e lazygit.

`COSIGN_PASSWORD` não é opcional por capricho: sem a variável, o cosign tenta **pedir** a senha, e num runner sem terminal isso trava o job até o timeout. Vazia funciona para chave gerada sem senha.

### O que a imagem faz com a chave

```text
files/etc/pki/containers/arkmos.pub            chave pública (versionada)
files/etc/containers/registries.d/arkmos.yaml  onde procurar a assinatura
/etc/containers/policy.json                    entradas inseridas no build
```

A entrada é **inserida** na política que a base já traz, e não substitui por uma nossa. O `policy.json` do `ublue-os-signing` já confia nos registries do Fedora, da Red Hat e do Universal Blue — reescrever o arquivo significaria manter essa lista à mão e sair de sincronia com a base.

O escopo são os **dois repositórios** do Arkmos, não o namespace inteiro. O ublue pode usar `ghcr.io/ublue-os` porque tudo que vive lá é deles e é assinado; este namespace é uma conta pessoal, que pode publicar qualquer outra imagem — e com o escopo no namespace, cada uma delas passaria a precisar da assinatura do Arkmos para ser baixada nesta máquina.

Vale saber o que a política da base já faz, para não confundir o alcance disto:

```text
"default":  reject
docker "":  insecureAcceptAnything
```

O escopo vazio do transporte docker aceita qualquer coisa, então imagem de registry não listado continua sendo baixada sem verificação. A entrada do Arkmos é **aditiva e específica** — ela garante que uma imagem do Arkmos venha assinada, e não torna o sistema restritivo de forma geral.

O `registries.d` é necessário porque o cosign anexa a assinatura ao próprio registry, ligada ao digest ("sigstore attachment"), em vez de publicá-la num servidor separado. Sem essa declaração, o podman procura no lugar errado e a verificação falha mesmo com a assinatura presente.

`signedIdentity` é `matchRepository`, não `matchExact`: as tags `44` e `latest` se movem entre digests.

**A exigência fica gravada na deployment.** Depois de um `bootc switch --enforce-container-sigpolicy`, o `bootc status` mostra `signature: containerPolicy` na imagem — não é efeito momentâneo do comando. Um `bootc upgrade` seguinte continua verificando a assinatura sem repetir a flag.

O `just check` afirma a coerência das duas peças, que só funcionam juntas — chave sem entrada na política não verifica nada, e entrada apontando para chave ausente faz **todo** pull do Arkmos falhar.

---

## 28.4 Licenças e redistribuição

Publicar a imagem é **redistribuir** software de terceiros. O repositório é outra coisa: ele contém apenas configuração própria — nenhuma linha de código de terceiro é versionada aqui —, então a questão se aplica só à imagem.

### O levantamento

As licenças de todos os pacotes da imagem, por frequência:

```text
195  GPL-2.0-or-later        56  BSD-3-Clause
124  LGPL-2.1-or-later       50  GPL-3.0-or-later
119  MIT                     41  Apache-2.0
 67  OFL-1.1                 33  GPL-2.0-only
```

Todas permitem redistribuição. Dois grupos merecem nota:

**21 pacotes de firmware** sob `LicenseRef-Callaway-Redistributable-no-modification-permitted` (`linux-firmware`, `iwlwifi-*`, `intel-gpu-firmware`, `amd-*`, `atheros-firmware`…). Redistribuição é permitida; modificação, não — e nada aqui os modifica. São os mesmos que qualquer distribuição Linux redistribui.

**O driver NVIDIA**, enquanto existiu a variante `arkmos-nvidia` (até 2026-12, seção 24): `nvidia-driver` e `kmod-nvidia` são "NVIDIA License", proprietária. **Decisão de então: publicar a variante**, porque a licença permite e as condições dela eram cumpridas. Fica registrada para o caso de a variante voltar.

O texto que está dentro da imagem (`/usr/share/licenses/nvidia-driver/LICENSE`) concede, em 1.1(d):

```text
Distribute the SOFTWARE provided for use with operating system kernels
distributed under the terms of an OSI-approved open source license [...]
provided that (i) the binary files thereof are not modified in any way
(except for uncompressing of compressed files) and (ii) this Agreement is
provided to each SOFTWARE recipient.
```

E 2.7 fecha o resto: fora do que é expressamente concedido, não há distribuição. As três coisas que isso exige, no nosso caso:

- **kernel sob licença OSI** — Linux, GPL-2.0;
- **binários não modificados** — o driver vem inteiro da `base-nvidia` do Universal Blue; esta imagem só acrescenta configuração (`nvidia-cdi-refresh` e o perfil de buffer para compositores Wayland), sem tocar em binário do driver;
- **o acordo entregue a cada destinatário** — o `LICENSE` viaja dentro da imagem, no caminho acima, que é como quem faz `bootc switch` o recebe.

Vale lembrar que 2.8 limita o **uso** do software GeForce/Titan ao hardware que o usuário possui. É limitação para quem usa, não para quem distribui, e não muda a decisão.

**A libfprint do leitor de digital** (seção 10.1) é compilada no build a partir de um fork, e não vem de pacote. Ela é LGPL-2.1-or-later. A fonte é pública (o fork num commit fixado, mais o patch guardado neste repositório), e a imagem leva em `/usr/share/licenses/libfprint-etu906/` o `COPYING`, o patch e um `SOURCE` com o endereço e o commit.

**Os módulos da câmera do Book6** (seção 10.2) são GPL-2.0, compilados no build: o driver do sensor de um repositório público num commit fixado, e o `ipu-bridge` do pacote-fonte do kernel do Fedora, com uma linha a mais. A imagem leva em `/usr/share/licenses/galaxybook6-camera/` a licença e um `SOURCE` com o endereço, o commit e a versão do pacote-fonte.

### O caso do VS Code

É o único componente cuja licença trata de distribuição em termos restritivos. O EULA embarcado na própria imagem (`/usr/share/code/resources/app/LICENSE.rtf`) diz:

```text
SCOPE OF LICENSE
  You may not · share, publish, rent or lease the software,
  or provide the software as a stand-alone offering for others to use.
```

E, sobre o que é permitido:

```text
INSTALLATION AND USE RIGHTS
  You may use any number of copies of the software to develop and test
  your applications, including deployment within your internal
  corporate network.
```

**Decisão: manter o VS Code na imagem e publicar, seguindo o Universal Blue.**

O que sustenta a decisão:

- O `bluefin-dx` instala o VS Code na imagem — `dnf -y install --enablerepo=code code`, do repositório que a própria Microsoft mantém — e publica essas imagens abertamente no GHCR. Verificado no código deles e confirmado numa instalação de `aurora-dx-nvidia-open`, onde o `code` vem da imagem e não de pacote em camada.
- É prática estabelecida, em escala e visível, de um projeto com patrocínio institucional, usando o canal de distribuição oficial da Microsoft para Linux.
- Uma leitura possível é que o alvo da cláusula é oferecer o VS Code **isoladamente** — "as a stand-alone offering" — e não incluí-lo como uma ferramenta entre centenas num sistema operacional.

O que a decisão **não** é: um parecer de que a cláusula não se aplica. Ela diz o que diz, a leitura acima não foi confirmada por ninguém com competência para isso, e o risco é assumido conscientemente.

Se houver objeção algum dia, a correção é pequena e localizada — uma camada do Containerfile:

- trocar por **VSCodium** ou **code-oss**, que são MIT e redistribuíveis (custo: o marketplace da Microsoft não é acessível a eles, e a extensão Dev Containers não está no Open VSX);
- ou publicar a imagem sem o VS Code e derivá-la localmente com três linhas, que é o padrão para software não-redistribuível.

### Arte

A arte do Arkmos — splash de boot e wallpaper padrão — é gerada no build (seção 26.1) e pertence ao projeto. As formas da animação do splash vêm do tema `spinner` do próprio Plymouth (GPL-2.0-or-later), recoloridas; a fonte do wordmark é a JetBrains Mono (OFL-1.1).

**Imagem de terceiros não entra no repositório nem na imagem.** Sites de wallpaper republicam arte sem autor nem licença identificáveis, e publicar a imagem seria redistribuí-la. Um wallpaper pessoal fica na conta do usuário.

Um wallpaper definitivo gerado por IA é aceitável, com dois cuidados: registrar a ferramenta e conferir se os termos dela permitem redistribuir o resultado; e gerar a partir de descrição de estilo, sem usar como entrada as imagens de terceiros que serviram de referência — um resultado muito próximo delas continua sendo cópia.

### Marca

A imagem deriva do Fedora, mas não se chama Fedora nem usa a marca — que é o que as diretrizes de marca pedem de um derivado.

---

## 28.5 Rechunk: camadas por conteúdo

O CI reorganiza as camadas da imagem antes de publicar, com `just ostree-rechunk`. É o passo que Bluefin, Aurora e Bazzite dão, e que o `image-template` do Universal Blue traz com esse nome; por baixo é o `rpm-ostree compose build-chunked-oci`, que recebe o sistema de arquivos pronto e o reescreve em até 127 camadas decididas por **conteúdo**, e não pela ordem dos comandos do Containerfile.

Medido nesta imagem, em 2026-09-23:

| | Antes | Depois |
| --- | --- | --- |
| Camadas | 289 | 128 |
| Tamanho | 9,88 GB | 8,02 GB |

O 1,9 GB a menos vem dos objetos duplicados que o `rpm-ostree` unifica (11.363 nesta imagem). As 289 camadas também eram um problema por si: o próprio `rpm-ostree` avisa que runtimes mais antigos engasgam acima de 200.

As mesmas 289 camadas viram as mesmas 128 no runner do GitHub, nas duas variantes, com 11.469 e 11.580 objetos duplicados unificados. O custo é tempo: **6min06** na padrão e **6min37** na NVIDIA, sobre oito a nove minutos de build — mas execuções anteriores do mesmo passo levaram de 5min30 a 19min, porque o disco do runner é compartilhado e o gargalo é I/O. Na máquina, a padrão levou doze minutos. Hoje o rechunk roda em todo push, e não só ao publicar, porque o que a verificação examina tem de ser a imagem que iria ao registry.

O ganho maior, porém, é no `bootc upgrade` de quem usa. Camadas decididas por conteúdo são estáveis entre publicações: sem rechunk, um `dnf install` no começo do Containerfile invalida tudo o que vem depois e cada publicação obriga a baixar gigabytes.

### O delta, medido

Não precisa de máquina instalada para medir: o que um `bootc upgrade` baixa são exatamente as camadas que a versão nova tem e a antiga não, e isso sai dos manifests no registry.

| Atualização | Camadas | Download |
| --- | --- | --- |
| `.48 → .57`, as duas sem rechunk | 287 → 288 | 2.635 MB — 58% da imagem |
| `.57 → .69`, a primeira reorganizada | 288 → 128 | 3.459 MB — 100%, o plano inteiro muda |
| **`.69 → .75`, as duas reorganizadas** | 128 → 128, 5 novas | **559 MB — 16%** |
| `.69 → .75` na variante NVIDIA | 128 → 128, 5 novas | 668 MB — 15% |

De **2,6 GB para 559 MB** por atualização, e a publicação medida não era pequena: trocou o id de `.desktop` do VS Code, recortou o menu do ujust, acrescentou receitas e mexeu no `mimeapps.list`.

A linha do meio é o preço de entrada, e cobra uma vez: a primeira publicação reorganizada não compartilha camada nenhuma com a anterior. A partir dela, cada publicação herda o plano da última — é o `--previous-build`, e o log diz `plano de camadas herdado de ... (128 camadas)` quando ele entra.

Quatro detalhes que o caminho ensinou:

- **Os labels não sobrevivem sozinhos.** O `build-chunked-oci` monta uma imagem nova a partir do sistema de arquivos e não herda a configuração: dos 16 labels sobravam 3, e com eles ia a versão (que o `bootc status` mostra). A receita os repassa um a um, lidos da imagem de origem, então um label novo no Containerfile viaja sem ninguém editar o `Justfile`. A receita do image-template não faz isso, e por isso não serviu como está.
- **O `--from` não substitui o `--rootfs` aqui.** Ele espera a imagem no storage do próprio container, e o nosso está montado do host; a sintaxe de storage explícita, que o `--output` aceita, ele recusa. Ficaram perdidos `ENV` e `CMD`, que nesta imagem são o `PATH` padrão e `/usr/bin/bash` — os dois só afetam `podman run`, e o podman injeta o mesmo `PATH` quando não há nenhum.
- **`--previous-build` entra condicionado.** Ele mantém o plano de camadas da publicação anterior, e só faz sentido quando a imagem publicada já é reorganizada. Quem diz isso é a **contagem de camadas**, e não o label `ostree.final-diffid`: esse label vem da base do Universal Blue e é herdado por toda imagem derivada, então está presente também numa publicação de 288 camadas — o CI anunciou "plano herdado" para uma imagem que não tinha plano nenhum antes de o critério ser trocado.
- **O nome curto grava no lugar errado.** `podman build --tag arkmos:latest` cria `localhost/arkmos:latest`; o transporte `containers-storage` normaliza o mesmo nome curto para `docker.io/library/arkmos:latest`. Com o nome sem qualificação, o `rpm-ostree` gravava uma imagem nova sob o Docker Hub, imprimia `Pushed digest`, saía com zero — e a tag do build continuava apontando para a imagem de 289 camadas. O CI ficou verde duas vezes tendo verificado a imagem **não** reorganizada. A receita qualifica o alvo com `localhost/` quando ele vem sem registry, lê o driver do `podman info` em vez de fixar `overlay`, e no fim confere a contagem de camadas: mais de 128 na tag depois do rechunk é erro, não aviso.

A verificação roda **depois** do rechunk, de propósito: o que o `just check` examina é exatamente a imagem que vai ao registry. E o rechunk grava só na tag que recebeu, então as outras duas são reapontadas em seguida — sem isso, `44` e a versão do dia continuariam na imagem antiga.

---

# 29. Processo de Build

```bash
just build                  # localhost/arkmos:dev
just check                  # verificações sobre a imagem construída
just logo                   # logo do README, a partir da arte do boot
```

```bash
just lint                   # shellcheck, actionlint e a sintaxe do Justfile
just format                 # shfmt nos scripts, e o formatador do just
just ostree-rechunk         # reorganiza as camadas (seção 28.5)
```

Por baixo:

```bash
podman build \
    --build-arg BASE_IMAGE=... \
    --build-arg ARKMOS_VERSION=... \
    --build-arg ARKMOS_COMMIT=... \
    -t localhost/arkmos:dev .
```

**Os ARGs voláteis ficam no fim do Containerfile.** Um build-arg diferente invalida o cache de tudo o que vem depois dele, e `ARKMOS_VERSION` e `ARKMOS_COMMIT` mudam a cada commit: declarados no topo, cada build local refazia o `dnf install` e as camadas seguintes. Declarados junto dos labels, que é o único lugar onde são usados, um commit novo invalida só a camada de label. A ideia vem do `finpilot`, o template novo do projectbluefin, que documenta exatamente esse motivo.

**O `.containerignore` mantém o contexto limpo.** O `podman build .` passa o diretório inteiro como contexto, e aqui dentro há discos de VM de vários GB em `output/`. Nada os copia para a imagem hoje, mas fora do contexto eles não podem ser arrastados por um `COPY` futuro.

**Lint e formatação seguem as convenções do Universal Blue**: `lint` com shellcheck, `format` com shfmt, mais o actionlint do `finpilot` e a checagem de sintaxe do Justfile pelo próprio `just`. Duas adaptações: no template deles `check` é a sintaxe do Justfile, e aqui `check` já são as verificações da imagem, então a sintaxe entrou no `lint`; e o escopo do shellcheck sai do `git`, filtrado por shebang, porque metade dos nossos scripts não tem extensão `.sh`. O `.editorconfig` existe para o shfmt: sem ele, o padrão dele é tabulação, e ele reescreveria os nove scripts do projeto.

O `bootc container lint` roda como última camada do próprio `Containerfile`, então erros de `/var`, `/opt` e layout de kernel falham o build.

---

## 29.1 Trabalhar em outra máquina

Tudo o que o projeto é está versionado: 84 arquivos, 4,6 MB de repositório, incluindo os papéis de parede. Um `git clone` basta, e nada precisa ser copiado à mão de uma máquina para outra.

```bash
git clone https://github.com/AlexRogaleski/arkmos
cd arkmos
```

O que **não** atravessa, e não precisa: o par de chaves cosign (`~/.local/share/arkmos-signing/`). Quem assina é o CI, com os secrets do GitHub; localmente as chaves só serviriam para assinar à mão, o que o fluxo não faz. A chave **pública** está no repositório, porque é ela que vai dentro da imagem.

### O que instalar

| Para | Pacotes |
| --- | --- |
| construir, verificar, rechunk, lint | `podman` |
| gerar mídia (`just iso`, `just vm`) | `podman`, `sudo`, `p7zip` |
| subir VM pelo terminal (`just run-vm`, `just run-iso`) | `qemu-kvm`, `edk2-ovmf` |
| consultar o registry e o CI | `skopeo`, `jq`, `gh` |
| as receitas em si | `just` |

Em Fedora Workstation:

```bash
sudo dnf install just podman qemu-kvm edk2-ovmf p7zip skopeo jq git gh
```

Numa base atômica do Universal Blue, `podman`, `skopeo`, `jq`, `git` e `just` já vêm; o que falta (`qemu-kvm`, `edk2-ovmf`, `p7zip`) entra por `rpm-ostree install` ou, se preferir não empilhar pacote, pelo virt-manager em vez das receitas de QEMU.

No próprio Arkmos, `qemu-kvm` e `edk2-ovmf` já estão na imagem, com os módulos da janela GTK e do `virtio-vga-gl` que as receitas usam, e o `7z` vem do pacote `7zip`, que substituiu o `p7zip` no Fedora. Nada a instalar por fora. O libvirt e o virt-manager não entram.

O `just lint` não exige shellcheck, shfmt nem actionlint instalados: cada receita usa o binário local quando existe e cai num container com versão fixada quando não existe — na imagem do Arkmos os binários existem. Com `ARKMOS_LINT_CONTAINER=1` ele força o container, que é como o CI roda, porque o runner traz shellcheck 0.9.0 e a versão fixada é a 0.11.0. Os mounts usam `--security-opt label=disable`, e não `:Z`: o `:Z` relabela o diretório inteiro e falha no que pertence a outro usuário — a ISO que o builder gera fica como `qemu`, e o lint parava com `lsetxattr ... operation not permitted`. As ferramentas só leem o repositório.

### Três fluxos, e o que cada um exige

- **gerar mídia de instalação** — `just iso`. Não constrói nada: baixa a imagem publicada do GHCR e monta a ISO. Precisa de ~20 GB livres e de uns 15 minutos. É o caminho para instalar numa máquina nova sem passar por build;
- **desenvolver** — `just build` e `just check`. O primeiro build baixa a base do Universal Blue (~3 GB) e leva uns dez minutos; os seguintes aproveitam o cache (seção 29);
- **ensaiar a instalação** — `just run-iso` para o disco vazio com a ISO, ou o virt-manager com UEFI, Video Virtio com 3D e Display Spice com OpenGL (seção 30).

### Este documento é o ponto de retomada

O histórico de uma conversa não atravessa de máquina para máquina, e nem deve: o que precisa sobreviver está aqui. As decisões e o porquê de cada uma, o que já foi validado (seção 35), o que falta (seção 36) e as armadilhas que custaram tempo para achar — o `/etc` que congela, o nome curto de imagem que grava no lugar errado, o kickstart que apaga o primeiro disco. É por isso que este arquivo é longo: ele é o projeto, e o repositório é a sua execução.

# 30. Teste com QEMU

```bash
just vm       # gera output/qcow2/disk.qcow2
just run-vm   # sobe a VM
```

O `just vm` usa o [bootc-image-builder](https://github.com/osbuild/bootc-image-builder), que substituiu o antigo `truncate` + `losetup` + `bootc install to-disk`: um comando só, particionamento declarativo e rotulagem SELinux correta. Ele pede a senha do sudo duas vezes — roda privilegiado e só enxerga o storage do root, enquanto `just build` constrói sem privilégio; o `podman image scp` transfere a imagem entre os dois storages sem reconstruir.

**O builder roda com `--network=host`.** Ele resolve pacotes do Fedora durante a geração, e na rede bridge do podman rootful o DNS não sai quando o Docker está rodando: o Docker põe a chain `FORWARD` em `DROP`. Apareceu ao gerar a ISO no desktop, em 2026-09-24: o pull da imagem funcionava, porque é do host, e o builder falhava em `Could not resolve host: mirrors.fedoraproject.org`. O mesmo `getent hosts` falhava num container rootful pela bridge e resolvia no mesmo container com `--network=host`, e também num rootless. Como o Arkmos traz o Docker ligado, toda máquina Arkmos cairia nisso. O container já é `--privileged`, então a rede do host não abre nada novo.

Para o Niri, a VM precisa de aceleração 3D, e mais duas coisas que a experiência impôs:

```text
-device virtio-vga-gl,xres=1920,yres=1080
-display gtk,gl=on,grab-on-hover=on
```

O padrão do `virtio-vga-gl` é 1280x800, e nessa janela o assistente do primeiro boot rola para fora da tela — foi o que fez a pausa final parecer travamento.

O `grab-on-hover` captura o teclado quando o ponteiro está sobre a janela. Sem ele, atalhos com Super/Mod são interpretados pelo compositor do **host** e nunca chegam na VM, o que torna impossível testar os binds do Niri. `Ctrl+Alt+G` libera e recaptura a qualquer momento.

UEFI via `pflash`, não `-bios`: o firmware precisa de uma cópia **gravável** das variáveis EFI para guardar a entrada de boot que o bootc instala. As variáveis são descartadas ao gerar um disco novo — reaproveitá-las faz o firmware tentar uma entrada que não existe mais, e o sintoma é a VM não dar boot, indistinguível de imagem quebrada.

**Para ensaiar a instalação pela ISO**, e não o sistema já instalado:

```bash
just iso                  # gera output/bootiso/install.iso
just run-iso              # disco vazio de 60G + a ISO no cdrom
just run-iso-instalado    # o mesmo disco depois, sem a mídia
```

O Anaconda que roda aí é o mesmo que vai rodar no hardware, com as telas de disco, cifragem e conta — é o ensaio que responde se a conta nasce no instalador ou no assistente (seção 12.4) e que layout de subvolumes o Btrfs recebe (seção 6). Três diferenças em relação ao `run-vm`: o disco nasce vazio (criado pelo `qemu-img`, não pelo bootc-image-builder), o disco vem **primeiro** na ordem de boot (`bootindex=0`) e a ISO depois (`bootindex=1`), e a VM sobe com 8 GB de RAM, porque o instalador roda a partir de um squashfs em memória. Vazio, o disco não tem partição EFI e o firmware passa direto para a ISO; instalado, é ele que dá boot. Com a ISO na frente, o reboot do fim da instalação voltava para o instalador: o `reboot --eject` do kickstart não tem o que ejetar, porque a ISO entra como disco virtio, e não como cdrom. Depois de instalar, a VM reinicia sozinha no sistema instalado; o `run-iso-instalado` sobe o mesmo disco sem a ISO, para os boots seguintes.

**A VM nasce seguindo a imagem local.** O disco é gerado a partir de `localhost/arkmos:dev`, e é isso que fica gravado na deployment: um `bootc upgrade` ali tenta buscar em `localhost/v2/` e falha. Para a VM passar a seguir a imagem publicada, uma vez:

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/<owner>/arkmos:45
```

Depois disso o `bootc upgrade` funciona, com a assinatura verificada, e o `/var` não é tocado — os Flatpaks instalados e a conta continuam lá.

**Mudança em `/etc/skel` não chega a quem já tem conta.** O skel é copiado no momento em que a conta nasce, e nem `bootc upgrade` nem `bootc switch` tocam no `$HOME`. Ao testar um padrão semeado (Dux, VS Code, btop), a conta que já existe na VM continua com a versão antiga do arquivo — foi o que fez o bloqueio por inatividade continuar sem funcionar depois de um upgrade que trazia a correção. Para testar: copiar o arquivo (`cp /etc/skel/.config/... ~/.config/...`) ou gerar uma VM nova, com conta nova.

**A linha de boot da VM não é a da imagem.** O bootc-image-builder acrescenta `console=tty0 console=ttyS0` no qcow2; isso não vem do `kargs.d`. Com console serial o Plymouth alterna entre o splash e o modo texto de reserva (três pontos), e o que aparece muda de um boot para outro. Por isso o `config.toml` acrescenta `plymouth.ignore-serial-consoles` na mídia de teste: o Plymouth ignora o serial e desenha o splash na tela, como numa máquina real. É configuração da mídia, não da imagem publicada.

O builder roda sem `--local`, que esta versão dele não aceita mais: ele já lê o storage de containers montado. O `config.toml` também não tem flag — é lido de `/config.toml` dentro do container.

O mesmo `config.toml` acrescenta `systemd.wants=sshd.service`, que liga o servidor SSH só na VM: a imagem o deixa desligado (seção 22), e é por ele que o ssh na porta 2222 do host funciona. A porta escuta só em 127.0.0.1, e é o caminho para rodar um comando de fora e guardar a saída no host, já que a janela do QEMU não compartilha a área de transferência. Cada qcow2 novo tem chaves de host próprias, e o `known_hosts` acumula conflito nessa porta a ponto de o ssh bloquear até a senha:

```bash
ssh -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null usuario@127.0.0.1 'comando'
```

O mesmo console serial é útil quando a tela congela: na janela do QEMU, **View → serial0** mostra o console do sistema, e um `arkmos login:` ali significa que o sistema subiu e o problema é só a exibição.

---

# 31. Instalação e Atualização

Há três caminhos de instalação, e os três terminam no mesmo sistema.

**ISO instalável** — é o caminho para máquina de verdade:

```bash
just iso    # gera output/bootiso/install.iso
```

A ISO leva o Anaconda, em português e em ABNT2: escolha do disco, particionamento, cifragem se quiser, e a criação da conta, que o assistente do primeiro boot completa com o grupo `docker` (seção 12.4). Ela embute a imagem **comprimida** mais o ambiente do instalador: a gerada em 2026-09-23 ficou em 4,5 GB, abaixo das ISOs do Universal Blue (6 a 7 GB) — um pendrive de 8 GB serve. No host, reserve uns 20 GB: o osbuild descomprime a imagem em árvore intermediária antes de montar a mídia.

Para dimensionar, os tamanhos comprimidos no registry em 2026-09-23:

| Imagem | Comprimida |
| --- | --- |
| `base-main:44` (nossa base) | 3,12 GB |
| **`arkmos:44`** | **3,46 GB** |
| `arkmos-nvidia:44` | 4,37 GB |
| `bluefin:latest` | 3,32 GB |
| `bluefin-dx:latest` | 5,27 GB |
| `aurora-dx:latest` | 5,51 GB |

O Arkmos já traz VS Code e Docker, que no Universal Blue são o que separa a imagem básica da `-dx` — e mesmo assim fica 1,8 GB abaixo da `bluefin-dx`. O que mais ocupa, descomprimido: `code` 997 MB, `firefox` 289 MB (da base), `glibc-all-langpacks` 227 MB, `mesa-vulkan-drivers` 174 MB, `ibus` 149 MB, `cosign` 135 MB.

A origem é a imagem **publicada**, e não a local: a referência usada na geração é a que fica gravada na deployment, e uma instalação feita a partir de `localhost/arkmos:dev` nasce seguindo um registry que não existe (seção 30). Por isso a receita não depende do `just build`.

### O kickstart é nosso, e por dois motivos

O builder gera um kickstart próprio, e o README descreve o tipo `anaconda-iso` como *"an **unattended** Anaconda installer that installs to the **first disk found**"*. Com o `clearpart --all` que ele inclui, é exatamente isso: a mídia apaga o primeiro disco que encontrar, sem perguntar. Numa VM de teste é o comportamento desejado; num computador com mais de um disco é destruição silenciosa.

O segundo motivo é a assinatura. O `%post` dele aponta a deployment para o registry com `bootc switch --mutate-in-place --transport registry <imagem>`, **sem** `--enforce-container-sigpolicy` — e sem essa flag nenhum `bootc upgrade` posterior verifica assinatura (seção 28.3). Como o `--mutate-in-place` só grava a origin, a flag não custa download nenhum: é uma palavra no lugar certo.

Daí o `iso-config.toml`, versionado, que passa o kickstart inteiro. Ele não usa o `config.toml`, que descreve a mídia de **teste** (console serial, sshd ligado, disco de 40 GiB): numa instalação real quem particiona é o Anaconda, e ligar o sshd sem ninguém pedir seria o oposto do que a seção 22 decidiu. A imagem aparece como `@IMAGEM@`, que a receita `just iso` troca pela referência que está sendo instalada:

```text
rootpw --lock / lang pt_BR.UTF-8 / keyboard br / timezone America/Sao_Paulo
autopart --nohome --type=btrfs          ← esquema nosso, disco escolhido na tela
network --device=link --bootproto=dhcp --onboot=on --activate
%post: devolve locale.conf e vconsole.conf de /usr/etc (seção 35.2.2)
       tira a linha de / do fstab, compress=zstd:1 no rootflags (seção 6)
       tira o nomodeset que veio da linha de boot da mídia
       bootc switch --mutate-in-place --transport registry \
           --enforce-container-sigpolicy <imagem>
```

Ao receber um kickstart próprio, o builder deixa de gerar particionamento e rede, mas **não** se ausenta do `%post`. Conferido na ISO de 2026-09-24: ele grava um `osbuild-base.ks` com a linha `ostreecontainer` e um `%post` próprio, com o `bootc switch` **sem** a flag, e o nosso `osbuild.ks` o inclui na primeira linha. O Anaconda roda os `%post` na ordem em que aparecem, então os dois switches rodam, o dele primeiro, e o nosso, por ser o último a gravar a origin, é o que vale.

Por isso a receita `just iso` termina extraindo os kickstarts da ISO pronta (com o `7z`), montando o conteúdo na ordem de execução e conferindo: que o `%include` do builder está no topo, que o **último** `bootc switch` exige a assinatura, o `--type=btrfs`, a correção do fstab e da compressão, a linha `ostreecontainer` e uma única linha de `autopart`. Procurar a flag em qualquer lugar não bastaria: com a ordem invertida, ela estaria no kickstart e a deployment nasceria sem ela. É a única parte da instalação que o `just check` não alcança, e um erro aqui só apareceria com o disco da máquina já apagado.

O `autopart` fica, e o `clearpart` sai: sem ele o spoke de destino fica incompleto e o Anaconda para na tela de seleção de disco, que é onde essa decisão pertence — mantendo o esquema (Btrfs, sem `/home` separado) declarado por nós.

O `%post` também tira o `nomodeset` da entrada de boot. Quando a mídia só sobe com ele — foi o caso do Galaxy Book6 Pro (seção 35.2.5) —, o Anaconda o copia para o sistema instalado, como faz com outros argumentos da linha de boot do instalador. Instalado, o sistema chega à tela de login pelo framebuffer do firmware, mas a sessão do niri precisa do driver de vídeo, e a tela fica preta depois da senha. Sem KMS o desktop do Arkmos não funciona em máquina nenhuma, então tirá-lo sempre é seguro. Numa máquina já instalada com ele:

```bash
sudo rpm-ostree kargs --delete=nomodeset
```

O módulo de localização do Anaconda vem **desligado** no `anaconda-iso` do builder (ligados por padrão: Network, Payloads, Security, Services, Storage, Users). Sem ele, `lang` e `keyboard` não valem nem para o próprio instalador: ele abre em inglês, com teclado us, e o seletor de layout no topo não troca nada — por isso a instalação de 2026-09-23 não aplicou idioma, teclado e fuso. O `iso-config.toml` o liga em `[customizations.installer.modules]`, e o instalador abre em português e em ABNT2. O preço, que o `%post` corrige, está na seção 35.2.2.

### O que a instalação de 2026-09-23 mostrou

Com a mídia anterior, ainda com o kickstart padrão do builder:

- **o Btrfs é respeitado.** O builder lê o `[install.filesystem.root]` da imagem e o traduz para o `autopart`. O `--nohome` é o certo num sistema ostree, onde `/home` é link para `/var/home`. Para conferir depois, o alvo é `/sysroot`, e não `/`: a raiz de um sistema bootc é um overlay do composefs, e `btrfs subvolume list /` responde "not a btrfs filesystem" mesmo num disco Btrfs;
- **o `%post` já aponta a deployment para o registry**, o que faz o `bootc upgrade` funcionar sem nenhum passo extra — mas a instalação daquele dia saiu sem a exigência de assinatura, e o `bootc status` sem campo nenhum de assinatura. Numa máquina já instalada assim, o conserto é um `sudo bootc switch --enforce-container-sigpolicy ghcr.io/<dono>/arkmos:44`; nas mídias geradas a partir do `iso-config.toml` a flag já vai no kickstart;
- **o digest instalado não é o do registry.** A imagem viaja na ISO como OCI layout, e a conversão muda o digest do manifest: a máquina instalada mostrou `sha256:493bd810…` para a mesma `44.20260923.75` que no registry é `sha256:3d5fc5fc…`. Mesmo conteúdo, formato diferente — o primeiro `bootc upgrade` depois de instalar pela ISO pode, por isso, baixar mais do que o delta normal entre publicações (seção 28.5).

**Instalação direta**, num disco, a partir de qualquer Linux com podman (um pendrive live, por exemplo):

```bash
sudo podman run --rm --privileged --pid=host \
    -v /dev:/dev -v /var/lib/containers:/var/lib/containers \
    --security-opt label=type:unconfined_t \
    ghcr.io/<owner>/arkmos:45 \
    bootc install to-disk --wipe /dev/sdX
```

A imagem não tem conta nenhuma, e é o assistente do primeiro boot que a cria (seção 12). É o caminho que torna a imagem autossuficiente, e o que o `just vm` usa.

**Rebase**, a partir de um Fedora Atomic já instalado (Silverblue, Kinoite, Aurora…):

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/<owner>/arkmos:45
```

A conta e o `/var/home` vêm do sistema de origem, e o assistente se dispensa sozinho (seção 12.1).

**O que o rebase não traz é o `$HOME`.** Todo o resto chega igual, porque está declarado fora dele: pacotes, serviços habilitados, greetd, niri, Dux, firewall, docker, fontes, o tema do sistema (o dconf é banco de sistema), o `mimeapps.list` de `/etc/xdg` e os Flatpaks da lista, que são instalados por serviço de sistema. Fica de fora o que o `/etc/skel` semeia numa conta que já existia: a configuração do Dux (tema, dock, bloqueio, digital na tela de bloqueio), o zsh e o starship, o `settings.json` do VS Code e o tema do btop. Um `cp -rn /etc/skel/. ~/` cobre isso. Nos caminhos de instalação do zero o problema não existe: a conta nasce depois da imagem, e o `useradd` — do Anaconda ou do assistente — copia o skel.

**O assistente do primeiro boot continua necessário nos três caminhos.** Quando o instalador já cria a conta, ele se dispensa em silêncio e faz só o que falta, o grupo `docker` (seção 12.1). Quando não cria — o `install to-disk` não tem instalador nenhum, e uma tela de conta pode ser pulada — ele é o que faz a máquina nascer usável em vez de inacessível. Removê-lo amarraria o projeto a um instalador específico.

A flag é o que faz as atualizações seguintes serem verificadas: ela grava na deployment que o pull obedece à política de assinatura (`signature: containerPolicy` no `bootc status`). Sem ela, nenhum `bootc upgrade` posterior checaria nada.

Esse primeiro switch, porém, não verifica a assinatura do Arkmos. Quem decide é a política do sistema de origem, que não conhece a chave, e nela uma imagem sem regra própria cai no `insecureAcceptAnything`. A política do Arkmos chega com a nova deployment e vale a partir do upgrade seguinte, desde que o `/etc/containers/policy.json` do sistema de origem não tenha sido editado: arquivo alterado localmente em `/etc` prevalece sobre o da imagem. Para conferir antes da troca, o `cosign verify` com a chave pública do repositório (seção 28).

## 31.1 Atualização

Na mão:

```bash
sudo bootc upgrade     # busca e encena a imagem nova
bootc status           # o que está rodando, o que está encenado
sudo bootc rollback    # volta para a deployment anterior
```

O número da versão não é a rede de segurança — `bootc rollback` é.

**E já existe atualização automática, herdada da base do Universal Blue.** Ela não foi escolhida aqui, veio com a base, e é melhor saber disso do que descobrir num boot:

| Unidade | Estado | O que faz |
| --- | --- | --- |
| `rpm-ostreed-automatic.timer` | ligada | 1h depois do boot e a cada 24h: baixa a imagem nova e a **encena**, com `AutomaticUpdatePolicy=stage` em `/etc/rpm-ostreed.conf`. Um drop-in exige rede não tarifada. |
| `flatpak-system-update.timer` | ligada | atualiza os Flatpaks da instalação de sistema, às 4h com jitter de 10min |
| `bootc-fetch-apply-updates.timer` | **desligada** | este aplicaria e reiniciaria sozinho |

O desenho é o certo para uma máquina de trabalho: o download acontece sozinho, a imagem nova fica pronta no disco, e **reiniciar continua sendo decisão de quem usa** — nada troca debaixo de uma sessão aberta. O `just check` passou a afirmar esse estado, porque uma reconstrução da base pode mudá-lo em silêncio nos dois sentidos: máquina que deixa de receber imagem nova, ou máquina que passa a reiniciar em imagem que ninguém olhou.

A base também traz o `ujust`, do pacote `ublue-os-just`, com as receitas do Universal Blue:

```bash
ujust update           # rpm-ostree update + flatpak update + distrobox upgrade
ujust toggle-updates   # liga/desliga a atualização automática
ujust changelogs       # rpm-ostree db diff --changelogs
ujust update-firmware  # fwupdmgr
```

**O que o Arkmos não tem é o `uupd`**, o daemon de atualização do Universal Blue. O Bluefin o instala, desabilita o `rpm-ostreed-automatic.timer` e deixa o `uupd` coordenar sistema, Flatpaks e Distrobox num só lugar — o `ujust update` inclusive detecta se ele está ligado e delega. Aqui o ganho seria coordenação e log num lugar só, ao custo de uma dependência a mais fora do Fedora; com o `flatpak preinstall` já reconciliando a lista e o timer do Flatpak já atualizando versões, a conta não fechou. Fica registrado como alternativa, não como pendência.

## 31.2 O menu do ujust

O menu vem do pacote `ublue-os-just`, e o justfile dele termina com

```text
import? "/usr/share/ublue-os/just/60-custom.just"
```

A interrogação quer dizer opcional: é o gancho que o Universal Blue deixa para a imagem derivada acrescentar receitas sem tocar no justfile do pacote. As do Arkmos entram por ali (`files/usr/share/ublue-os/just/60-custom.just`):

| Receita | O que faz |
| --- | --- |
| `ujust arkmos-apply-defaults` | copia o `/etc/skel` para a conta, com `cp -rn` — nunca sobrescreve o que a pessoa editou. É a resposta ao caso do rebase e ao "atualizei a imagem e meu home continuou com o padrão antigo" (seção 30). |
| `ujust arkmos-diag` | o `arkmos-diag` que já existia, agora visível no menu. |

E quatro receitas do Universal Blue **saem** do menu, pelo `build_files/trim-ujust.sh`:

```text
toggle-nvk             faz rebase para '<imagem>-nvidia-open', que aqui não
                       existe
install-resolve        DaVinci Resolve num Distrobox dedicado
configure-broadcom-wl  Wi-Fi Broadcom
setup-distrobox-app    containers de aplicativo do Bluefin
```

O recorte é dentro dos arquivos, e não apagando cada um: os `.just` do pacote misturam receitas úteis com essas, e o justfile principal importa todos sem interrogação — arquivo ausente quebraria o menu. Os `alias` que apontavam para uma receita removida saem junto, senão o justfile fica com sintaxe inválida. Se o pacote renomear alguma delas, o script falha de propósito; e no fim ele monta o menu com o `just --list` e confere as duas listas, o que sai e o que tem de ficar.

O que fica é o que serve aqui, com destaque para três:

- `ujust bios` reinicia direto na UEFI;
- `ujust check-local-overrides` faz diff do `/etc` contra o `/usr/etc` da imagem: é o comando que mostra o que ficou congelado localmente contra as atualizações (seção 11);
- `ujust setup-luks-tpm-unlock` destrava o disco cifrado pelo TPM, se a instalação pela ISO for com cifragem.

Duas ressalvas sobre receitas que ficaram, porque o comportamento não é óbvio pelo nome:

- `ujust clean-system` roda `podman image prune -af`: remove **toda** imagem sem container associado, o que inclui as do Laravel Sail se nenhum container estiver criado naquele momento. Não toca em containers nem volumes, então o custo é re-download;
- `ujust enroll-secure-boot-key` só importaria com Secure Boot ligado e um módulo de kernel de fora do Fedora, o que esta imagem não tem desde que a variante NVIDIA saiu (seção 24); a senha `universalblue` que ele pede é a da chave do Universal Blue.

---

# 32. Git

O projeto é versionado em Git, com mensagens em inglês no formato convencional (`feat:`, `fix:`, `chore:`, `docs:`).

O que **não** entra no repositório:

```text
*.qcow2
*.raw
*.img
*.iso
*.log
result/
output/
```

Decisões arquiteturais devem vir acompanhadas de justificativa — no commit quando é pontual, neste documento quando muda o desenho.

---

# 33. Estrutura do Projeto

```text
arkmos/
├── Containerfile                  a imagem: base, pacotes, configuração
├── Justfile                       build, verificação, VM, lint, rechunk
├── .containerignore               o que não vai no contexto do build
├── .editorconfig                  estilo dos arquivos (o shfmt o lê)
├── config.toml                    bootc-image-builder (a MÍDIA, não a imagem)
├── iso-config.toml                kickstart da ISO: disco escolhido, assinatura
├── README.md                      uso
├── PROJECT.md                     arquitetura e decisões
├── .gitignore
│
├── docs/
│   └── galaxy-book6-pro.md        o que o Book6 exige, para outras distribuições
│
├── .github/
│   ├── workflows/build.yml        build, verificação, publicação, assinatura
│   └── assets/logo.png            logo do README, gerada por 'just logo'
│
├── tests/
│   └── check-image.sh             verificações, compartilhadas com o CI
│
├── build_files/                   rodam no build e NÃO ficam na imagem
│   ├── install-upstream-bins.sh   starship, lazygit, lazydocker, mise, satty, yazi (sha256)
│   ├── install-nerd-font.sh       JetBrains Mono patched (sha256)
│   ├── install-cursor.sh          cursores Bibata Modern Ice e Classic (sha256)
│   ├── install-nvim-plugins.sh    tokyonight.nvim e mini.nvim (commit)
│   ├── papirus-folders.sh         pastas do Papirus em violeta
│   ├── patch-niri-session.sh      lista de variáveis no import-environment
│   ├── trim-ujust.sh              recorta o menu do ujust
│   ├── render-artwork.sh          splash de boot e wallpaper padrão
│   ├── install-dux-i18n.sh        Dux em português (commits fixados)
│   ├── dux-i18n/                  catálogos de tradução do Dux
│   ├── build-camera-sc200pc.sh    módulos da câmera do Book6, compilados e assinados
│   └── libfprint-etu906/          patch do leitor de digital 1c7a:05d5 (sha256)
│
└── files/                         copiado para dentro da imagem
    ├── etc/
    │   ├── gitconfig              delta como pager do git
    │   ├── greetd/config.toml
    │   ├── greetd/niri.kdl        o niri da tela de login
    │   ├── hostname
    │   ├── locale.conf
    │   ├── vconsole.conf
    │   ├── niri/config.kdl
    │   ├── plymouth/plymouthd.conf
    │   ├── profile.d/mise.sh      ativação do mise no bash
    │   ├── skel/                  defaults de VS Code, Dux, GTK e btop; ~/.zshrc vazio
    │   ├── xdg/fastfetch/config.jsonc  fastfetch com a logo do Arkmos
    │   ├── xdg/mimeapps.list      aplicativos padrão por tipo de arquivo
    │   ├── xdg/xdg-terminals.list terminal padrão (foot)
    │   ├── xdg-desktop-portal/niri-portals.conf
    │   └── yum.repos.d/           docker-ce, vscode e os COPRs do Dux, enabled=0
    └── usr/
        ├── lib/
        │   ├── bootc/install/     filesystem raiz
        │   ├── environment.d/     locale, XDG_DATA_DIRS e interfaces do Dux do systemd --user
        │   ├── bootc/kargs.d/     argumentos de kernel
        │   ├── systemd/system/    firstboot, preinstall de Flatpaks, Num Lock, leitor de
        │   │                      digital, drop-ins
        │   ├── udev/rules.d/      leitor de digital 1c7a:05d5
        │   ├── systemd/system-preset/  sshd desligado
        │   ├── systemd/user/      drop-in do dms.service
        │   ├── sysusers.d/        grupo docker (a conta greeter vem do pacote)
        │   └── tmpfiles.d/        conteúdo de /var
        ├── libexec/
        │   ├── arkmos-firstboot
        │   └── arkmos-greeter
        ├── share/dms/cli-policy.json  comandos do dms bloqueados
        ├── share/ublue-os/just/     60-custom.just, receitas do ujust
        ├── share/flatpak/preinstall.d/
        │   └── arkmos.preinstall  Flatpaks que acompanham o sistema
        ├── share/arkmos/
        │   ├── dux/               tema Tokyo Night, semente da tela de login e as
        │   │                      interfaces traduzidas (geradas no build)
        │   ├── fastfetch/logo.txt logo em texto do fastfetch
        │   ├── flatpak-overrides/ permissões globais e por aplicativo
        │   ├── starship.toml      prompt
        │   ├── fprintd-etu906.env ambiente do fprintd para o leitor 1c7a:05d5
        │   └── zsh/               configuração do shell, em módulos
        └── share/plymouth/themes/arkmos/
                                   tema do splash (arte gerada no build)
```

Os repositórios de terceiros ficam com `enabled=0` e são habilitados pontualmente no `install` correspondente, para que o sistema em execução nunca dependa deles.

A configuração é copiada **depois** dos pacotes, de propósito: se vier antes, o RPM encontra o arquivo ocupado e grava o dele como `.rpmnew`, deixando qual das duas versões vale dependente da ordem de instalação.

---

# 34. Estratégia de Versionamento

## 0.1.0

Base Fedora bootc.

## 0.2.0

Infraestrutura: NetworkManager, Bluetooth, PipeWire, WirePlumber, TuneD, Podman, Docker compatibility, Distrobox.

## 0.3.0

Filesystem Btrfs e configuração declarativa do bootc.

## 0.4.0

Base gráfica: Niri, XWayland Satellite, Foot, XDG Desktop Portal, GNOME Keyring.

## 0.5.0

Configuração personalizada do Niri: remoção da dependência de Waybar, Foot como terminal, ajustes de atalhos, configuração versionada.

## 0.6.0

Configuração regional e firstboot: pt_BR, ABNT2, `America/Sao_Paulo`, cadastro inicial.

## 0.6.1

Correção do suporte ao locale português (`glibc-langpack-pt`).

## 0.7.0

Desktop completo e ferramentas:

- Noctalia Shell 5;
- login gráfico com greetd + tuigreet;
- ambiente de terminal (Zsh + Starship + Nerd Font);
- Docker CE real e VS Code na imagem;
- localização movida do firstboot para a imagem.

Primeiro teste em VM: firstboot completo, mas sessão não abriu — `user = "greeter"` inexistente no `greetd/config.toml`.

## 0.8.0

Base, distribuição e robustez:

- migração para as imagens do Universal Blue;
- duas variantes (`arkmos`, `arkmos-nvidia`) parametrizadas por `ARG BASE_IMAGE`;
- CI com publicação no GHCR e assinatura cosign;
- verificações unificadas em `tests/check-image.sh`, incluindo a que reproduz o bug do greeter;
- configuração própria do Zsh, substituindo a config de terceiro clonada no build (seção 13.3); plugins passam a vir de RPM;
- lazygit e lazydocker, com checksum SHA256 fixado, como todo download de build;
- primeira aparência coerente: `prefer-no-csd`, terminal escuro, tema GTK escuro por dconf, tela de login com nome e retorno ao digitar (seção 26.1);
- splash de boot próprio — tema `arkmos` do Plymouth, com o initramfs regerado — e wallpaper padrão, os dois gerados no build a partir de fonte e cores (seções 26.1 e 27.2);
- Nautilus como gerenciador de arquivos, na imagem (seção 25.1), e as pastas do usuário criadas em português (seção 11.1);
- títulos do overlay de atalhos do niri em português (seção 11.2);
- primeira imagem publicada no GHCR, assinada e com a assinatura verificada de ponta a ponta — inclusive a recusa de imagem sem assinatura (seções 28.2 e 28.3);
- greeter compilado para uma linha de base portátil: o `-march=native` do upstream deixava toda imagem publicada inutilizável fora do runner do CI (seção 8.3);
- correções: conta do greeter, ordenação do firstboot e ruído no console, hostname, `nvidia-cdi-refresh`, fallback de getty, cache do tuigreet, variáveis EFI da VM, prompt de senha do assistente, resolução e captura de teclado da VM;
- documentação: README e este documento.

## 0.9.0

Aplicações declaradas e identidade visual:

- lista de Flatpaks declarada na imagem e aplicada pelo `flatpak preinstall`, com um serviço que instala o que falta a cada boot e remove o que sair da lista (seção 25);
- atualização automática no modo encenado, com o timer do bootc que reiniciaria sozinho desligado (seção 31.1);
- menu do ujust sem as receitas que apontam para fora desta imagem e com as três do Arkmos (seção 31.2);
- aplicativos padrão por tipo de arquivo, com PDF, imagem e vídeo nos visualizadores do GNOME e texto no VS Code, mais o `XDG_DATA_DIRS` da sessão, sem o qual o clique duplo não abria nada (seções 25 e 26.1);
- o que o uso diário pedia e a base não trazia: celular e rede no Nautilus, miniaturas de PDF, terminal padrão para programas de terminal, Tailscale, agente SSH, firewall na zona do Fedora Workstation, servidor SSH desligado, btop no lugar do htop (seções 22 e 25);
- esquema **Tokyo Night** como identidade, com nove papéis de parede próprios, ícones Papirus-Dark com pastas em violeta e o anel de foco do niri no roxo do esquema (seção 26.1);
- a paleta seguida por GTK 3 e 4, btop, Qt e KDE — inclusive em Flatpak, pelo override que dá acesso ao tema da conta (seção 26.1);
- bloqueio de tela por inatividade, que o Noctalia não liga por padrão (seção 23);
- assistente de primeiro boot que se dispensa quando a conta já existe, para o caminho de rebase (seção 12.1);
- atalhos do Noctalia para lançador e bloqueio, menu sem as entradas que não abrem nada, e captura com anotação (seções 8.1 e 25).

## 0.10.0

Noctalia configurado e o ferramental alinhado ao Universal Blue:

- barra, dock e painéis declarados a partir de uma sessão de testes exportada com `noctalia config export`, com o que é específico de máquina deixado de fora (seção 26.1);
- notificações: limite de toasts na tela, retenção de histórico de sete dias e filtro para o Spotify; o mako saiu da imagem, porque quem implementa o barramento de notificações é o Noctalia (seção 26.1);
- arredondamento da interface em 1.25, que o sync leva ao login;
- tela de login com apagamento por inatividade, máscara de senha aleatória e sem a logo do Noctalia (seção 8.3);
- terminal com fundo translúcido e ligaduras da JetBrains Mono no VS Code (seções 9 e 14);
- `just lint` e `just format` nas convenções do `image-template`, com `.editorconfig` e `.containerignore`, e um job de lint no CI (seções 28.2 e 29);
- rechunk antes de publicar: 289 camadas e 9,88 GB viraram 128 e 8,02 GB, e o `bootc upgrade` passa a baixar só o que mudou (seção 28.5);
- ARGs voláteis no fim do Containerfile, devolvendo o cache aos builds locais (seção 29);
- remendo no `niri-session` para o aviso de obsolescência que aparecia entre a senha e o desktop (seção 27.4);
- Limine fora do plano: o bootc se integra ao GRUB da base, e trocar de bootloader seria risco sem ganho (seção 7).

**O layout da tela de bloqueio ficou fora da imagem, por decisão.** O identificador de cada widget carrega o nome do monitor (`lockscreen-login-box@eDP-1`), e a posição é em pixels: declarar isso na imagem produziria configuração morta em qualquer máquina com outro monitor. É estado de máquina, posicionado uma vez em cada instalação.

## 0.11.0 — em andamento

Instalação em hardware real, e o que o uso diário mostrou depois dela:

- mídia de instalação: `just iso` a partir da imagem publicada, com kickstart próprio que não apaga disco sem perguntar, exige a assinatura e abre o instalador em português; `just run-iso` para ensaiar em VM (seção 31);
- instalada no notebook em 2026-09-24; da instalação saíram a compressão do Btrfs no `rootflags` e a linha de `/` fora do fstab (seção 6);
- login em Tokyo Night desde o primeiro boot, cursor Bibata, Adwaita Sans como fonte única, e o cursor preto por conta com `ujust arkmos-cursor` (seções 8.3, 14 e 26.1);
- zsh como shell de toda conta, carregado pelo `/etc/zshrc` com o `~/.zshrc` da conta por último, `~/.local/bin` no PATH, e o terminal abrindo em `~` (seção 13.1);
- Neovim agradável para uso geral, com tokyonight e mini.nvim fixados, que sai do caminho diante de uma configuração própria (seção 9.1);
- atalhos: `Super+E` (Nautilus), `Super+B` (Chrome), `Super+N` (central de controle), `Super+Shift+E` (menu de sessão) e `Super+P`/`Fn+F7` (modo dos monitores), `Super` + botões laterais do mouse para trocar de coluna; `include` opcionais do niri para a conta (seção 8.1);
- monitores: escolha de modo como o `Win+P` — duplicar, estender, só um — com `wl-mirror`, e o `wdisplays` (seção 8.4, issue #3);
- rede: o editor de conexões no menu, para o MAC por rede, e o `nmtui` (seção 22, issue #4);
- assistentes pequenos flutuando no centro (seção 8.1);
- aplicativos: Editor de Texto do GNOME, Ignition, papéis de parede do Fedora, Warehouse e Thunderbird fora; sites como aplicativos sem barras, com `ujust arkmos-webapp`; `just check-flatpaks` (seção 25);
- publicação semanal no sábado e tentativas repetidas no push para o GHCR; comentários do código enxutos, com o raciocínio no PROJECT.md (seções 28.2 e 29).
- base no Fedora 45: o kmscon fora da imagem e o getty de volta nos consoles de texto (seção 12.3); o PAM do greetd, agora em `/usr/lib/pam.d`, conferido onde estiver (seção 10).

Galaxy Book6 Pro, depois da instalação (seção 35.2.6):

- o `%post` do kickstart tira o `nomodeset`, que o Anaconda copiava da linha de boot da mídia e que deixava a sessão com a tela preta (seção 31);
- leitor de digital `1c7a:05d5`, com uma libfprint própria só para ele, `fprintd` e a digital no `sudo` (seção 10.1);
- câmera: o driver do sensor SC200PC e o `ipu-bridge` com ele, compilados no build e assinados com a chave de módulos do Arkmos, mais o `ujust arkmos-enroll-module-key` (seção 10.2).

Troca do shell, do Noctalia 5.0.1 para o Dux 2.1.2 (seções 8.2 e 8.3), testada antes numa branch:

- o Dux sobe pelo `dms.service`, é o agente polkit (o `mate-polkit` saiu) e o daemon de notificações; os atalhos chamam o shell por IPC (seção 8.1);
- a tela de login é o Dux Greeter, sobre um niri próprio, com a conta `greeter`, o `sysusers` a cada boot para quem chega por `bootc switch`, e a aparência inicial semeada em `/var/cache/dms-greeter`. O Noctalia Greeter, compilado no build, saiu com o estágio de compilação dele;
- o Dux Files no lugar do Nautilus, como gerenciador e como seletor de arquivos; `file-roller`, `sushi` e o drop-in do `localsearch` saíram junto (seção 25.1);
- Dux Calendar e Dux Search como serviços de usuário;
- shell, login, arquivos e agenda em português por uma interface traduzida no build (seção 11.2);
- Google Sans Flex como fonte da interface, no lugar da Adwaita Sans (seção 14);
- os programas GTK com as cores Tokyo Night e os botões de janela do Dux, pelo `gtk.css` do skel (seção 26.1);
- captura com anotação pelo `dms screenshot` com o `swappy` (seção 25);
- digital na tela de bloqueio do Dux ligada no skel, e no login como opção do Dux, desligada (seção 10.1).

O que ficou para trás: a barra e o dock personalizados do Noctalia e o sync automático da aparência para o login (seção 26). Conta que já existia não recebe o skel do Dux, e abre no tema padrão dele até copiar `~/.config/dms/settings.json` e `~/.local/state/dms/session.json` do `/etc/skel` (seção 31).

Fecha com o teste na sala de aula: projetor pelo `Fn+F7` e a rede com o MAC cadastrado.
---

# 35. Estado Atual

Versão:

```text
0.10.0
```

## 35.1 Validado em container (`just check`)

```text
bootc container lint
units do Arkmos (systemd-analyze verify)
locale pt_BR, ABNT2, timezone, hostname
conta do greeter, display-manager, sessão do Niri, niri validate
tmpfiles.d resolvendo usuários e grupos
pacotes do Arkmos e componentes herdados da base
ausência de podman-docker
ausência da pilha NVIDIA
zsh funcionando sem rede
tema do Plymouth e conteúdo do initramfs (tema, ostree, ABNT2, /root)
wallpaper padrão e config do Dux semeados, com chaves que o Dux conhece
Dux Files atendendo org.freedesktop.FileManager1 e o seletor de arquivos
pastas do usuário em português e overlay do niri com títulos traduzidos
Discos e assistente de impressão; barramento do sistema ainda no dbus-broker
ícones Papirus-Dark nos três caminhos de leitura, pastas em violeta
tema Tokyo Night do Dux no skel e na semente do login; templates do matugen
  de foot, niri e VS Code fora; botões de janela do Dux nos programas GTK;
  cor de destaque roxa no dconf; override que deixa o Flatpak ler o tema da
  conta; WebP no Qt; papel de parede padrão, com as outras coleções ao lado
Flatpaks declarados legíveis pelo flatpak preinstall, padrões de aplicativo
  apontando para eles, libfuse.so.2 para AppImage, capturas em pt-BR
componentes de uso diário (gvfs-mtp/smb/fuse, miniaturas de PDF,
  Tailscale, gcr-ssh-agent, xdg-terminal-exec, btop, Carlito e Caladea)
sshd desligado também no preset, firewall na zona FedoraWorkstation
lançador, painel, sessão e bloqueio do Dux nos atalhos, bloqueio por
  inatividade e digital na tela de bloqueio ligados
Dux, busca e agenda como serviço; um só agente polkit e um só daemon de
  notificações; comandos do dms que reescreveriam o /etc bloqueados
Dux em português, sem texto faltando; Google Sans Flex declarada e resolvida
conta do greeter recriada pelo sysusers numa máquina já instalada; rótulo
  SELinux do estado do greeter
menu sem as entradas que não abrem nada
```

## 35.2 Validado em VM

```text
boot em UEFI/OVMF com Btrfs
assistente de firstboot completo: usuário, grupos wheel e docker, senha
/var/lib/arkmos/initialized gravado
login pelo Noctalia Greeter
sessão Niri + Noctalia subindo depois do login
splash de boot do Arkmos numa instalação completa (mídia com
  plymouth.ignore-serial-consoles; seção 30)
pastas do usuário criadas em português no login
overlay de atalhos do niri: não abre sozinho, títulos em português
teclado ABNT2 na sessão gráfica
clipboard entre terminal e VS Code, nos dois sentidos
wallpaper padrão aplicado no desktop
wallpaper escolhido na sessão levado às telas de bloqueio e de login (sync)
bootc switch para a imagem publicada no GHCR, com --enforce-container-sigpolicy
recusa de imagem sem assinatura: "A signature was required, but no signature
  exists", antes de baixar camada nenhuma
login e sessão a partir da imagem publicada, com o greeter compilado para
  linha de base portátil (seção 8.3)
bootc rollback devolvendo a deployment anterior: os papéis booted e rollback
  aparecem trocados no bootc status
bootc upgrade para uma versão publicada depois da instalada, verificando a
  assinatura sem repetir a flag (signature: containerPolicy na deployment)
portais, notificações e seletor de arquivos na sessão: arkmos-diag sem
  pendência, notify-send aparecendo, xdg-open abrindo o Nautilus e o "salvar
  como" do Firefox abrindo o seletor
mise ativado no zsh e no bash interativo (MISE_SHELL=zsh, MISE_SHELL=bash)
nenhuma unit de usuário falhada na sessão (grub-boot-success mascarada)
indexador do Nautilus (localsearch-3) ativo ao abrir o Nautilus
Nautilus em uso: busca, lixeira, "mostrar na pasta", e ISO montada pelo Discos
  no clique duplo
extração de RAR4 e RAR5 pelo gerenciador de compactação
assistente de impressão abrindo, com o Desbloquear afastado da borda
mise sem oferecer atualização que não consegue fazer
ícones Papirus-Dark com pastas violeta, e ícones de ferramenta claros
avatar trocado pelo Centro de controle do Noctalia
instalação dos 22 Flatpaks pelo preinstall no primeiro boot (o Papers exigiu o
  runtime GNOME 51, publicado no mesmo dia, e só abriu depois dele)
aplicativos padrão no clique duplo: imagem, PDF e vídeo, depois do
  XDG_DATA_DIRS da sessão
bloqueio de tela por inatividade, com o arkmos.toml atualizado na conta
atalhos do Noctalia: lançador no Mod+D, bloqueio no Super+Alt+L
menu sem as entradas que não abrem nada, com Configurações do Noctalia, e btop
  abrindo pelo menu (terminal padrão pelo xdg-terminal-exec)
Distrobox criando, entrando e removendo container; docker run sem sudo
firewall na zona FedoraWorkstation; sshd ativo só pela linha de boot da VM
  (enabled-runtime); SSH_AUTH_SOCK do gcr na sessão; tailscale instalado
bootc switch da imagem local (localhost/arkmos:dev) para a publicada
identidade visual em conta nova (useradd -m, que copia o /etc/skel): papel de
  parede padrão, barra e painéis do Noctalia no Tokyo Night, anel de foco
  roxo, Nautilus com pastas violeta e destaque roxo, btop nas cores do
  esquema, e um Flatpak Qt (Fedora Media Writer) seguindo a paleta
```

## 35.2.1 Instalação pela ISO, em VM (2026-09-23)

Ensaio do caminho que vai ao hardware, com a ISO de 4,5 GB gerada pelo `just iso` a partir da `44.20260923.75` e instalada numa VM do virt-manager (UEFI, Video Virtio com 3D, Display Spice com OpenGL).

```text
deployment seguindo ghcr.io/alexrogaleski/arkmos:44, versão 44.20260923.75
raiz em Btrfs (/dev/vda3[/root]), subvolume único 'root'
conta criada pelo assistente do primeiro boot, com wheel E docker
38 refs de Flatpak instaladas pelo preinstall, incluindo todos os declarados
greetd, docker, tailscaled e o preinstall habilitados; sshd desligado
rpm-ostreed-automatic e flatpak-system-update ligados, bootc-fetch desligado,
  AutomaticUpdatePolicy=stage
LANG=pt_BR.UTF-8, VC Keymap br, X11 Layout br (sem xorg.conf.d)
menu do ujust com as três receitas do Arkmos
/etc alterado localmente: só o inevitável — chaves de host do ssh, machine-id,
  passwd/shadow, fstab, crypttab, conexão do NetworkManager, estado do tuned e
  resíduos do Anaconda. Nada declarado pela imagem ficou congelado.
```

Duas coisas que o ensaio mostrou e que não são defeito:

- **a tela de login nasce com o tema padrão do Noctalia.** A aparência do greeter chega pelo sync a partir da conta (`[shell.greeter_sync] auto_sync = true`), e antes do primeiro login não existe conta de onde sincronizar. Corrigido com a semente do `sync.toml` (seção 26.1);
- **a área de transferência do SPICE não funciona na sessão.** O socket, o daemon e o `spice-vdagent.service` do usuário estavam todos ativos — o agente é que roda em modo X11 (`spice-vdagent -x`), e no niri, Wayland puro, não há ponte de área de transferência com o X11 como o mutter faz no GNOME. Para trazer saídas de dentro da VM, o caminho é o ssh: `sudo systemctl start sshd` na VM (a imagem o mantém desligado) e `ssh -t usuario@IP 'comando' | tee arquivo` no host.

## 35.2.2 Instalação pela ISO com o kickstart próprio, em VM (2026-09-24)

No desktop, com a ISO gerada a partir da mesma `44.20260923.75` e instalada pelo `just run-iso`.

```text
Anaconda em português, teclado ABNT2 (módulo de localização ligado)
disco, rede e conta escolhidos nas telas; root bloqueado
reboot do fim da instalação direto no sistema instalado
conta criada no Anaconda; groups: arm wheel docker
```

O que o ensaio mostrou, e já foi corrigido para a próxima ISO:

- **o módulo de localização reescreve o `/etc`.** O `ostree admin config-diff` mostrou `locale.conf` e `vconsole.conf` modificados, com os mesmos valores entre aspas, e um `/etc/X11/xorg.conf.d/00-keyboard.conf` novo, para onde o `systemd-localed` moveu o `XKBLAYOUT` e o `XKBMODEL`. O `%post` do kickstart passou a devolver os dois arquivos de `/usr/etc` e a apagar o do X11 — ensaiado na segunda instalação, abaixo;
- **o aviso `deprecated: foot: [colors]`** vem da imagem publicada, anterior à correção do `[colors-dark]` (seção 8.1): a ISO sai da imagem publicada, e não da local.

Segunda instalação no mesmo dia, com a ISO de 4,4 GB gerada da **`44.20260924.83`** (commit `a3844b4`), num disco novo:

```text
/etc sem locale.conf, vconsole.conf nem xorg.conf.d no config-diff: a
  restauração do %post funcionou, e o instalador continua em português
tela de login no Tokyo Night desde o primeiro boot, sem clique (semente do
  sync.toml, seção 26.1)
cursor Bibata Modern Ice no desktop e no login
Adwaita Sans na barra, nas janelas e no login
terminal sem o aviso de [colors] do foot
```

## 35.2.3 Primeira instalação em hardware real (2026-09-24)

O notebook alvo — i5-11300H (Tiger Lake) com Iris Xe, dGPU NVIDIA desligada na BIOS —, com a variante padrão instalada pela ISO da `44.20260924.83` no NVMe secundário (NXM-512). O outro NVMe, com a instalação anterior, não foi tocado: é a primeira vez que o kickstart sem `clearpart` protege um disco que existe de verdade.

```text
deployment ostree-image-signed:docker://ghcr.io/alexrogaleski/arkmos:44
login pelo Noctalia Greeter e sessão niri em Wayland
conta criada no Anaconda; groups: arm wheel docker
LANG=pt_BR.UTF-8, VC Keymap br, X11 Layout br
22 Flatpaks instalados pelo preinstall no primeiro boot, em 4min19s
AutomaticUpdatePolicy=stage
```

E o que o hardware mostrou que a VM não tinha mostrado — ou que ninguém tinha olhado:

- **`systemd-remount-fs` falhando, e o Btrfs sem compressão.** A linha de `/` do fstab do Anaconda. Corrigido na máquina, com a linha de boot, e no kickstart para as próximas mídias (seção 6). Depois do reboot: `compress=zstd:1` no `/sysroot` e no `/var`, e `systemctl --failed` vazio. As instalações por ISO na VM saíram do mesmo Anaconda e provavelmente tinham a mesma falha, mas isso não foi conferido;
- **subvolume `root00`**, por causa do Btrfs do outro disco (seção 6);
- **`rhgb quiet` duas vezes na linha do kernel**, uma dos `kargs.d` da imagem e outra do Anaconda. Só estética;
- no journal, só ruído que não é do Arkmos: o grupo `plugdev` das regras de U2F, o `docker-forwarding` já existente no firewalld e o HID de um dispositivo Bluetooth.

## 35.2.4 Validado em uso real, no notebook (até 2026-10-02)

```text
Laravel Sail rodando um projeto, com o Docker CE da imagem
git push por SSH com o agente do gcr, e o gh autenticado
bootc upgrade: o primeiro depois da ISO baixou 1,1 GB (23 camadas), como a
  conversão OCI da mídia fazia prever (seção 31); os seguintes, 551 a 562 MB
  (4 a 5 de 128 camadas), o mesmo que os 559 MB medidos no registry (28.5)
desktop inteiro (niri, Noctalia, Xwayland, portais, áudio) em ~280 MB de RAM
issues #3 (monitores) e #4 (MAC) fechadas depois do teste na sala de aula
celular por USB no Nautilus (MTP) e LocalSend recebendo arquivos
```

Remoção de Flatpak retirado da lista: não precisa de ensaio. O `flatpak preinstall` registra em `/var/lib/flatpak/repo/config` (`xa.preinstalled`) o que **ele** instalou, e só remove o que está ali e saiu da lista da imagem. O que a pessoa instala por conta própria nunca entra nesse registro e nunca é removido; e o que ela desinstala da lista não volta.

## 35.2.5 Galaxy Book6 Pro, em live (2026-12-11)

O novo alvo, antes de apagar o Windows: Samsung Galaxy Book6 Pro (NP960XJG-LG1BR, Core Ultra série 3 Panther Lake, Arc B390, BIOS `PAMB.2.6.76.376` no teste e `PAMB.2.7.77.377` na instalação, subsystem PCI `144d:c1de`). O teste foi feito no Fedora 45 Workstation Live, que tem a mesma base, o mesmo firmware e o mesmo PipeWire do Arkmos, mas que **precisa ser uma respin** (`dl.fedoraproject.org/pub/alt/live-respins/`). A ISO oficial fica no kernel do lançamento (7.2.11), que tem uma regressão no som deste notebook. A respin `F45-WORK-x86_64-LIVE-20261201` já vem com o 7.3.6, o mesmo kernel da imagem.

```text
som (kernel 7.3.6)      funciona: 4 alto-falantes (2 woofers + 2 tweeters), P2,
                        microfone interno, HDMI
câmera                  não funciona: o sensor não tem driver no kernel
leitor de digital       não funciona: não está no libfprint
```

- **Som.** SoundWire com codec Cirrus CS42L45 e quatro amplificadores CS35L57. A placa sobe como `Samsung-GalaxyBook6Pro`. O firmware dos amplificadores para este modelo (`cirrus/cs35l57-b2-dsp1-misc-144dc1de*`) já está no `linux-firmware`, e a calibração vem da NVRAM da BIOS, por isso sobrevive à remoção do Windows. O microfone interno (`hw:0,4`) grava, mas o perfil UCM só o expõe como "Jack Microphone". No 7.2.11 a placa não sobe e aparece `ASoC: CODEC DAI cs35l56-ot25 not registered`: uma regressão do stable, corrigida no 7.2.12 e no 7.3.0 ([thesofproject/linux#5984](https://github.com/thesofproject/linux/issues/5984));
- **Câmera.** O IPU7 carrega com o firmware `ipu7ptl_fw.bin`, mas o sensor é o SmartSens SC200PC (ACPI `SSLC2000`, status 15), e o kernel não tem driver para ele: `intel-ipu7: no subdev found in graph`, e a imagem sai preta. Os `OVTI08F4` que também aparecem no ACPI estão desligados (status 0). Existem drivers fora da árvore, feitos pela comunidade para o Book6 ([z4ziggy/galaxybook6-camera](https://github.com/z4ziggy/galaxybook6-camera), [Liukskywalkerr/sc200pc-linux](https://github.com/Liukskywalkerr/sc200pc-linux), [intel/ipu7-drivers#73](https://github.com/intel/ipu7-drivers/issues/73)). O lacre da câmera aparece como `Samsung Galaxy Book Camera Lens Cover`;
- **Digital.** Leitor Egis/LighTuning `1c7a:05d5` (ETU906Axx-E), match-on-chip, que não está no libfprint nem na lista de "conhecidos sem suporte" do hwdb. Um patch da comunidade acrescenta o ID ao driver `egismoc`, com as mesmas flags do `05b1`, e diz que funciona ([gist](https://gist.github.com/Anzeroth/6c48b26c390cef810d9142d710c9e063), [omarchy#12351](https://github.com/omacom/omarchy/issues/12351)). Isso não foi conferido. Além disso, a imagem não traz `fprintd`, `fprintd-pam` nem `libfprint`.

Antes de apagar o Windows: a BIOS foi atualizada (a Samsung só distribui pelo Windows), as digitais do Windows Hello foram removidas (ficam guardadas no chip do leitor) e os drivers foram exportados com `pnputil /export-driver` para um pendrive, caso algum driver da comunidade precise de arquivos do driver do Windows.

## 35.2.6 Galaxy Book6 Pro, instalado (2026-12-11)

Instalado pela ISO, com `nomodeset` na linha de boot do instalador. Imagem `45.20261205.154`, kernel 7.3.6.

```text
vídeo                  xe, eDP-1 em 2880x1800 a 120 Hz, depois de tirar o nomodeset
som                    placa Samsung-GalaxyBook6Pro, como na live
microfone interno      "Microphones" (hw:sofsoundwire,4), entrada padrão; gravação
                       pelo PipeWire com pico de -15 dBFS e média de -36 dBFS.
                       O nome certo já vem do alsa-ucm 1.2.16.1
leitor de digital      reconhecido, 21 etapas de cadastro, SDCP verificado,
                       dedo cadastrado aceito, outro dedo recusado, sudo pela
                       digital. Testado com usr-overlay, antes da imagem
câmera                 com o driver da comunidade, compilado e assinado com a
                       chave do Arkmos: sensor reconhecido (chip id 0x0b71),
                       imagem no Google Meet. Testado com usr-overlay e depois
                       a partir da imagem: módulos de updates/, assinados pela
                       chave do Arkmos, e a câmera no 'cam -l' sem nada
                       instalado à mão
```

- **O `nomodeset` ficou no sistema instalado.** O Anaconda o copia da linha de boot do instalador. O login aparece, pelo framebuffer do firmware, e a sessão do niri fica preta depois da senha. Corrigido aqui com `rpm-ostree kargs --delete=nomodeset` e, para as próximas mídias, no `%post` (seção 31). Ainda não se sabe por que o instalador não sobe sem ele.
- **Tela de login maior que o desktop.** Não é resolução: o greeter roda em 2880x1800, mas calcula a própria escala pela densidade da tela, limitada a 2, e o niri usa 1,5. Ele adota a escala do desktop pelo sync, que o Noctalia só dispara quando a aparência muda. Resolvido com o botão de sincronizar das configurações. É estado da máquina, como o layout da tela de bloqueio (seção 34, 0.10.0).
- **Riscos coloridos na tela no kernel 7.3.8, por causa do PSR.** Apareceram depois de trocar para a imagem local, que veio com o kernel 7.3.8 da base nova, contra o 7.3.6 da imagem publicada. Nada do que mudou na imagem mexe em vídeo. Os riscos surgem ao mexer o mouse e em qualquer atualização parcial da tela. O kernel registra `Selective fetch area calculation failed in pipe A` uma vez por boot, também no 7.3.6, mas lá sem efeito visível. Entre as duas versões, o código de PSR que o `xe` compartilha com o `i915` mudou: o 7.3.7 trouxe `drm/i915/psr: Flush on cursor update also when not using Selective Fetch`, e o 7.3.8, `Clear CFF state on flip flush` e `Re-arm PSR after flush`. Qual deles causou não foi isolado. Os testes:
  - desenhar o cursor sem o plano de hardware (`debug { disable-cursor-plane }` no niri) só diminuiu os riscos;
  - `xe.enable_psr2_sel_fetch=0` piorou: a tela de login ficou preta, só com o cursor, embora o greeter tivesse desenhado o primeiro quadro. É o PSR congelado no último quadro;
  - **`xe.enable_psr=0` resolveu.** Ficou nesta máquina com `rpm-ostree kargs --append=xe.enable_psr=0`, e não no `kargs.d`, que não sabe restringir um argumento a um modelo de hardware: desligaria o PSR, e a economia de energia da tela parada, em qualquer máquina. Sai com `--delete=xe.enable_psr=0` quando um kernel corrigir o PSR.

  Os milhares de `Failed to import buffer for scan-out` do compositor do greeter não têm relação: aparecem igual nos boots em que o login funcionou, nos dois kernels.
- **Splash de boot com cara de baixa resolução.** Resolvido em 2026-12-15: a tela já estava em 2880x1800; o borrado era o PNG do nome ampliado pela escala 2 do Plymouth. O nome passou a texto (seção 27.2).
- **Leitor de digital, o caminho do teste:** biblioteca compilada num container Fedora 45, o `fprintd` instalado com `bootc usr-overlay`, e o drop-in em `/run`. Três tropeços, que a imagem evita: o rótulo SELinux da cópia (seção 10.1), e o D-Bus e o polkit, que só enxergam o serviço e as ações do `fprintd` instalados com o sistema rodando depois de `ReloadConfig` e de reiniciar o `polkit`.
- **Suspensão:** 12 min 44 s em s2idle com a tampa fechada, 99,5% do tempo no estado de menor consumo (`last_hw_sleep`), bateria parada em 47%, e o leitor de digital funcionando na volta.
- **Dux, a partir da imagem local (2026-12-12):** login pelo Dux Greeter com o teclado `br`; sessão, lançador, central, notificações e `Super+E` (Dux Files); captura com anotação; tela de bloqueio pelo dedo e pela senha; `sudo` pelo dedo; suspensão pela tampa (55 s em s2idle, 52,6 s no estado de menor consumo) e desbloqueio pelo dedo na volta. Conferido por quem usa a máquina. A conta, criada com o Noctalia, recebeu o skel do Dux por cópia, com backup do que foi substituído. As transparências e o desfoque escolhidos ali foram para o skel (seção 26.1).
  - **O `bootc switch` para o mesmo nome não faz nada.** Com o sistema já em `localhost/arkmos:dev`, o switch terminou em um segundo sem erro, e o reboot voltou à imagem anterior. Para o mesmo nome com conteúdo novo, o comando é `bootc upgrade`.

## 35.3 Não validado ainda

```text
o Dux no hardware: uma noite suspenso; e conta nova
  criada já com o Dux (o notebook recebeu o skel por cópia)
ISO com a correção do fstab e da compressão no %post (seção 6): o kickstart
  foi conferido fora do Anaconda, mas a instalação não foi ensaiada
cadastro de uma impressora de verdade
travamento antes do assistente no primeiro boot em VM — visto uma vez em
  2026-09-15, com a janela GTK/GL; não reproduzido no boot seguinte
```

---

# 36. Próximos Passos

## Curto prazo

1. Se o travamento antes do assistente voltar num primeiro boot em VM, abrir **View → serial0** antes de fechar a janela (seção 30).
2. Gerar uma ISO nova e ensaiar em VM a correção do fstab e da compressão: depois de instalar, `findmnt -M /sysroot` com `compress=zstd:1` e `systemctl --failed` vazio.
3. **Galaxy Book6 Pro**: instalado em 2026-12-11 (seção 35.2.6). Cada item abaixo é testado primeiro com `bootc usr-overlay`, que dá um `/usr` gravável até o reboot, e só entra no `Containerfile` se funcionar. O que funcionar também vai para o [docs/galaxy-book6-pro.md](docs/galaxy-book6-pro.md), para quem não usa o Arkmos.
4. Book6, **câmera**: na imagem (seção 10.2), compilada e assinada no build. Conferida a partir da imagem local. Falta cadastrar o secret `ARKMOS_MOK_KEY` no GitHub antes da próxima publicação. Acompanhar o upstream: com o `SSLC2000` no `ipu-bridge` e um driver do sensor no kernel, os dois módulos saem.
5. Book6, **digital**: na imagem (seção 10.1), conferido no notebook a partir da imagem local: o leitor sem o `usr-overlay`, a tela de bloqueio do Noctalia pelo dedo e pela senha, o `sudo` pelo dedo e caindo na senha, e o leitor depois de suspender. Com o Dux, a tela de bloqueio foi refeita (seção 35.2.6); a opção de digital no login também foi testada, e pede a senha do chaveiro logo depois (seção 10.1). A economia de energia do leitor (`ID_AUTOSUSPEND`, que o patch põe no hwdb do upstream) ficou de fora até ser testada. Acompanhar a [issue #899](https://gitlab.freedesktop.org/libfprint/libfprint/-/work_items/899): com o leitor no upstream, a biblioteca própria sai.
6. Book6, **microfone interno**: resolvido pelo `alsa-ucm` 1.2.16.1 da base (seção 35.2.6). Nada a fazer.
7. Book6, **PSR no kernel 7.3.8** (seção 35.2.6): a cada kernel novo, testar sem o `xe.enable_psr=0` (no GRUB, `e`, e apagar o argumento só naquele boot). Sem riscos, o argumento sai da máquina.
8. **Dux no notebook**: validado na imagem local (seção 35.2.6). Falta o que a seção 35.3 lista, e refazer, se fizer falta, a barra (seção 26.2). Os cantos que trocavam de coluna não fazem falta: o clique na lateral da tela faz o mesmo.

## Longo prazo

7. Snapshots do `/var/home` e backup para fora da máquina — o rollback do sistema já vem do bootc (seção 6).
8. Documentar recuperação.
9. Revisar a política de atualização depois de um mês de uso real — hoje é o encenado automático herdado da base, documentado e verificado (seção 31.1).
10. Estabilizar a versão 1.0.0.

---

# 37. Critério para 1.0.0

O Arkmos somente deve ser considerado `1.0.0` quando:

- instalação for reproduzível;
- boot for confiável;
- firstboot estiver estável;
- usuário for criado corretamente;
- locale, teclado e timezone estiverem corretos;
- Niri estiver estável;
- Dux estiver integrado;
- aplicações essenciais estiverem definidas e declaradas;
- atualização via `bootc upgrade` estiver validada;
- rollback estiver validado;
- assinatura estiver verificada na instalação;
- Btrfs estiver funcionando corretamente;
- recuperação estiver documentada;
- instalação em hardware real tiver sido validada.

---

# 38. Decisões Arquiteturais

```text
Universal Blue como base        akmods NVIDIA assinados prontos (seção 5)
Uma imagem, sem NVIDIA          variante descontinuada em 2026-12 (seção 24)
Fedora bootc                    sistema como imagem, atualizável e reversível
Btrfs                           snapshots do /var, que o bootc não cobre
Niri                            compositor
Dux                             shell do desktop, arquivos, agenda (seção 8.2);
                                Noctalia até 2026-12
greetd + Dux Greeter            login sobre um niri próprio; tuigreet de
                                recuperação (seção 8.3)
Docker CE real                  Laravel Sail (seção 15)
VS Code na imagem               terminal integrado precisa do docker do host;
                                redistribuição assumida conscientemente (seção 28.4)
Podman + Distrobox              containers e ambientes
PipeWire / NetworkManager       vêm da base
GTK como preferência visual
JetBrains Mono Nerd Font
Zsh + Starship                  configuração própria, plugins de RPM (seção 13)
mise na imagem                  toolchain de linguagem no $HOME, por projeto,
                                fora do ciclo de build (seção 17.2)
Locale na imagem                não em runtime (seção 11)
Verificações compartilhadas     um script para just e CI (seção 28)
```

Alterações nessas decisões devem ser feitas conscientemente e, quando relevante, acompanhadas de justificativa no Git e aqui.

---

# 39. Créditos

O Arkmos é, em volume, quase inteiramente trabalho de outras pessoas. Ver a seção de créditos do [README.md](README.md).

Destaque para o [Universal Blue](https://universal-blue.org): sem a base que eles mantêm — e sobretudo sem os akmods NVIDIA assinados — este projeto não caberia numa pessoa só.

---

# 40. Filosofia do Arkmos

O Arkmos não pretende ser uma nova distribuição Linux tradicional.

É uma definição versionada de uma estação de trabalho pessoal.

A máquina física é substituível.

A instalação é descartável.

A configuração é o patrimônio.

```text
Hardware
    ↓
pode mudar

Sistema instalado
    ↓
pode ser destruído

Imagem Arkmos
    ↓
pode ser reconstruída

Git
    ↓
guarda a definição
```

O objetivo final é poder reinstalar o ambiente pessoal com o mínimo possível de configuração manual.

---

# Status

**Arkmos 0.10.0 — em desenvolvimento**

Marcos:

```text
0.8.0  → fechado: imagem publicada, assinada, instalável e atualizável
0.9.0  → fechado: aplicações declaradas e identidade visual
0.10.0 → fechado: Noctalia configurado e ferramental alinhado ao ublue
1.0.0  → instalado no hardware em 2026-09-24; falta uso real (seção 37)
```
