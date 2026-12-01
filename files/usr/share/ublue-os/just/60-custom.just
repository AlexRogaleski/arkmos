# vim: set ft=make :
#
# Arkmos — receitas próprias no menu do ujust.
#
# O justfile do ublue-os-just termina com
#
#     import? "/usr/share/ublue-os/just/60-custom.just"
#
# e é este o arquivo. A interrogação quer dizer opcional: é o gancho que eles
# deixaram para a imagem derivada acrescentar suas receitas sem tocar no
# justfile do pacote, e é por isso que o nome não é '60-arkmos.just'.
#
# Nomes em inglês, como as receitas do ublue ao lado; as descrições, que são o
# que aparece no menu, em português, como o resto do que o sistema fala.

# Mostra imagem, deployment e serviços do Arkmos
arkmos-diag:
    /usr/bin/arkmos-diag

# Copia para esta conta os padrões da imagem, sem sobrescrever o que você editou
arkmos-apply-defaults:
    #!/usr/bin/bash
    set -euo pipefail
    # O /etc/skel é copiado no instante em que a conta nasce, e nem
    # 'bootc upgrade' nem 'bootc switch' tocam no home. Então uma conta criada
    # antes de um padrão novo — ou vinda de outro sistema, por rebase — não
    # recebe esse padrão sozinha.
    #
    # O -n é o ponto: nunca sobrescreve arquivo que já existe. Quem mexeu na
    # configuração do Noctalia ou no .zshrc continua com a sua versão.
    cp -rn /etc/skel/. "$HOME"/ 2>/dev/null || true
    echo "Padrões da imagem copiados para $HOME."
    echo "O que você já tinha editado ficou como estava."
    echo "Saia da sessão e entre de novo para o shell reler a configuração."

# Cria, lista ou remove sites como aplicativos, sem barras (add NOME URL [ICONE] | remove NOME | list)
[positional-arguments]
arkmos-webapp *ARGS:
    @arkmos-webapp "$@"

# Troca o cursor desta conta: branco (Ice, o padrão) ou preto (Classic)
arkmos-cursor COR="prompt":
    #!/usr/bin/bash
    set -euo pipefail
    case "{{ COR }}" in
        branco) tema=Bibata-Modern-Ice ;;
        preto) tema=Bibata-Modern-Classic ;;
        prompt | "")
            echo "Cursor atual: $(gsettings get org.gnome.desktop.interface cursor-theme)"
            echo
            echo "  ujust arkmos-cursor branco   → Bibata Modern Ice (padrão)"
            echo "  ujust arkmos-cursor preto    → Bibata Modern Classic"
            exit 0
            ;;
        *)
            echo "Cor desconhecida: {{ COR }} (use 'branco' ou 'preto')" >&2
            exit 1
            ;;
    esac
    # Dois lugares: o dconf, que os aplicativos GTK e Flatpak seguem, e o
    # niri, que desenha o cursor no desktop e o exporta ao resto (§26.1).
    gsettings set org.gnome.desktop.interface cursor-theme "$tema"
    mkdir -p "$HOME/.config/niri"
    printf 'cursor {\n    xcursor-theme "%s"\n    xcursor-size 24\n}\n' "$tema" \
        > "$HOME/.config/niri/cursor.kdl"
    echo "Cursor trocado para $tema."
    echo "Aplicativos já abertos podem manter o anterior até serem reabertos."
