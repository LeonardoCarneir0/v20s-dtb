#!/bin/bash
# ==============================================================================
# Testar_RAM_Frequencia.sh — dArkOS4Clone Native (R36S-V20 2025-05-18 Lote 2549)
# Ajusta e testa ao vivo o clock da RAM Xinyuwei (768 MB) no Kernel 5.10.252:
#   328 MHz (Padrao), 450 MHz (+37%), 528 MHz (+61%) ou 666 MHz (+103%).
# Permite tambem salvar a frequencia escolhida para aplicar no boot (/boot/ram_freq.txt).
# ==============================================================================

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

export TERM=linux
CURR_TTY="/dev/tty1"
TMP_KEYS="/tmp/keys.gptk.$$"
GPTOKEYB_PID=""
DMC="/sys/class/devfreq/dmc"
BOOT_FREQ_FILE="/boot/ram_freq.txt"

Start_GPTKeyb() {
    pkill -9 -f gptokeyb 2>/dev/null || true
    sleep 0.1
    /opt/inttools/gptokeyb -1 "$0" -c "$TMP_KEYS" > /dev/null 2>&1 &
    GPTOKEYB_PID=$!
}

Stop_GPTKeyb() {
    [ -n "$GPTOKEYB_PID" ] && kill "$GPTOKEYB_PID" 2>/dev/null || true
    GPTOKEYB_PID=""
    pkill -9 -f gptokeyb 2>/dev/null || true
}

Exit_Menu() {
    trap - EXIT
    printf "\033[H\033[2J" > "$CURR_TTY"
    printf "\e[?25h" > "$CURR_TTY"
    Stop_GPTKeyb
    rm -f "$TMP_KEYS"
    exit 0
}

setfont /usr/share/consolefonts/Lat7-TerminusBold22x11.psf.gz 2>/dev/null || true
printf "\e[?25l" > "$CURR_TTY"

export SDL_GAMECONTROLLERCONFIG_FILE="/opt/inttools/gamecontrollerdb.txt"
chmod 666 /dev/uinput 2>/dev/null || true
cp /opt/inttools/keys.gptk "$TMP_KEYS" 2>/dev/null || true
if [ -f "$TMP_KEYS" ]; then
    sed -i 's/^b = .*/b = esc/' "$TMP_KEYS"
    sed -i 's/^a = .*/a = enter/' "$TMP_KEYS"
fi
Start_GPTKeyb
trap 'Exit_Menu' EXIT

if [ ! -d "$DMC" ]; then
    dialog --backtitle "dArkOS4Clone — Ajuste de Clock da RAM (DMC)" \
           --title "DMC Desabilitado" \
           --msgbox "O controlador dinamico DMC (/sys/class/devfreq/dmc) nao esta ativo.\n\nA RAM esta rodando fixa em 333 MHz pelo bootloader.\nPara destravar 328/450/528/666 MHz, aplique o bootloader PX30S-FSP com o script aplicar_boot_nativo.sh no PC." 12 54 < "$CURR_TTY" > "$CURR_TTY" 2>&1
    Exit_Menu
fi

test_freq() {
    local target="$1"
    local label="$2"
    dialog --backtitle "dArkOS4Clone — Ajuste de Clock da RAM (DMC)" \
           --title "Aplicando $label" \
           --infobox "\nMudando RAM para $label...\nSe travar, basta reiniciar (nao e permanente ate voce salvar).\n\nRodando teste de integridade SHA-256 (64 MB)..." 9 54 < "$CURR_TTY" > "$CURR_TTY" 2>&1

    echo "performance" > "$DMC/governor" 2>/dev/null || true
    if [ "$target" -ge "$(cat "$DMC/cur_freq" 2>/dev/null || echo 328000000)" ]; then
        echo "$target" > "$DMC/max_freq" 2>/dev/null || true
        echo "$target" > "$DMC/min_freq" 2>/dev/null || true
    else
        echo "$target" > "$DMC/min_freq" 2>/dev/null || true
        echo "$target" > "$DMC/max_freq" 2>/dev/null || true
    fi
    sleep 0.5
    local cur="$(cat "$DMC/cur_freq" 2>/dev/null || echo 0)"
    local cur_mhz=$((cur / 1000000))

    dd if=/dev/urandom of=/dev/shm/ramtest.bin bs=1M count=64 status=none 2>/dev/null
    local h1="$(sha256sum /dev/shm/ramtest.bin | awk '{print $1}')"
    cp /dev/shm/ramtest.bin /dev/shm/ramtest2.bin
    local h2="$(sha256sum /dev/shm/ramtest2.bin | awk '{print $1}')"
    rm -f /dev/shm/ramtest.bin /dev/shm/ramtest2.bin

    if [ "$h1" = "$h2" ] && [ -n "$h1" ]; then
        dialog --backtitle "dArkOS4Clone — Ajuste de Clock da RAM (DMC)" \
               --title "PASSOU!" \
               --msgbox "Frequencia real ativa: ${cur_mhz} MHz\nTeste de 64 MB SHA-256: 100% OK!\n\nA RAM agora esta rodando em ${cur_mhz} MHz.\nUse a opcao 5 se quiser fixar essa frequencia no boot!" 11 54 < "$CURR_TTY" > "$CURR_TTY" 2>&1
    else
        echo "194000000" > "$DMC/min_freq" 2>/dev/null || true
        echo "328000000" > "$DMC/max_freq" 2>/dev/null || true
        dialog --title "ERRO DE INTEGRIDADE" \
               --msgbox "Corrupcao detectada em ${cur_mhz} MHz!\nRevertido para 328 MHz." 8 48 < "$CURR_TTY" > "$CURR_TTY" 2>&1
    fi
}

while true; do
    [ -z "$(pgrep -f gptokeyb)" ] && Start_GPTKeyb
    CUR="$(cat "$DMC/cur_freq" 2>/dev/null || echo 0)"
    CUR_MHZ=$((CUR / 1000000))
    AVAIL="$(cat "$DMC/available_frequencies" 2>/dev/null | sed 's/000000/M/g')"
    if [ -f "$BOOT_FREQ_FILE" ]; then
        SAVED_HZ="$(tr -d '\r\n ' < "$BOOT_FREQ_FILE" 2>/dev/null)"
        SAVED_LABEL="$((SAVED_HZ / 1000000)) MHz (Salvo em /boot/ram_freq.txt)"
    else
        SAVED_LABEL="328 MHz (Padrao Seguro)"
    fi

    CHOICE=$(dialog \
        --clear \
        --no-collapse \
        --cancel-label "Sair" \
        --backtitle "dArkOS4Clone — Ajuste de Clock da RAM (DMC)" \
        --title "RAM Atual: ${CUR_MHZ} MHz | Boot: ${SAVED_LABEL}" \
        --menu "Disponiveis: ${AVAIL}\nEscolha a frequencia da RAM:" 18 58 8 \
        "1" "Aplicar 328 MHz (Padrao Seguro)" \
        "2" "Aplicar 450 MHz (+37% banda)" \
        "3" "Aplicar 528 MHz (+61% banda - Recomendado)" \
        "4" "Aplicar 666 MHz (+103% banda - Experimental)" \
        "5" "Salvar clock atual (${CUR_MHZ} MHz) no Boot" \
        "6" "Remover clock salvo (Voltar Boot para 328 MHz)" \
        "7" "Ver status detalhado (DMC + Voltagem)" \
        "8" "Sair" \
        2>&1 < "$CURR_TTY" > "$CURR_TTY")

    [[ $? -ne 0 ]] && Exit_Menu

    case "$CHOICE" in
        1) test_freq 328000000 "328 MHz" ;;
        2) test_freq 450000000 "450 MHz" ;;
        3) test_freq 528000000 "528 MHz" ;;
        4) test_freq 666000000 "666 MHz" ;;
        5)
            echo "$CUR" > "$BOOT_FREQ_FILE"
            sync
            dialog --msgbox "Clock de ${CUR_MHZ} MHz salvo em /boot/ram_freq.txt!\nEle sera aplicado automaticamente a cada boot.\n(Se quiser desfazer pelo PC, basta apagar ram_freq.txt da particao BOOT.)" 9 54 < "$CURR_TTY" > "$CURR_TTY" 2>&1
            ;;
        6)
            rm -f "$BOOT_FREQ_FILE"
            sync
            dialog --msgbox "Trava de boot removida! O console iniciara no padrao seguro de 328 MHz." 7 50 < "$CURR_TTY" > "$CURR_TTY" 2>&1
            ;;
        7)
            GOV="$(cat "$DMC/governor" 2>/dev/null || echo '?')"
            ZRAM_INFO="$(free -h | awk '/Swap:/ {print $2}')"
            dialog --title "Status DMC & Memoria" \
                   --msgbox "RAM Clock Atual: ${CUR_MHZ} MHz\nGovernor: ${GOV}\nBoot Salvo: ${SAVED_LABEL}\nZRAM Swap Ativo: ${ZRAM_INFO}\nTabela FSP: ${AVAIL}" 11 54 < "$CURR_TTY" > "$CURR_TTY" 2>&1
            ;;
        8|*) Exit_Menu ;;
    esac
done
