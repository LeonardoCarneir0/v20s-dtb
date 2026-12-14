#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# aplicar_boot_nativo.sh — dArkOS4Clone Native Boot + Audio Fix + RAM Clock FSP
# Placa: R36S-V20 2025-05-18 (Lote 2549) | SoC: RK3326-S | RAM: Xinyuwei 768 MB
# ==============================================================================

BOOT_MNT="${1:-/run/media/$USER/BOOT}"
KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -d "$BOOT_MNT" ]]; then
  echo "[ERRO] Partição BOOT não encontrada em: $BOOT_MNT"
  echo "Uso: $0 /caminho/para/BOOT"
  exit 1
fi

echo "=================================================================="
echo " Configurando dArkOS4Clone Nativo (Som + Clock RAM 328..666 MHz)"
echo "=================================================================="

# 1. Kernel 5.10.252-arkos4clone
if [[ -f "$BOOT_MNT/consoles/kernel/5.10/Image" ]]; then
  echo "[1/6] Garantindo Kernel 5.10.252-arkos4clone (Image)..."
  cp -f "$BOOT_MNT/consoles/kernel/5.10/Image" "$BOOT_MNT/Image"
fi

# 2. DTB 5.10 calibrado (Som corrigido + DMC FSP 328/450/528/666 MHz)
echo "[2/6] Copiando DTB 5.10 calibrado (Som OK + DMC FSP 328/450/528/666 MHz)..."
cp -f "$KIT_DIR/rk3326-r36s-type1-panel1-with-amp-linux.dtb" "$BOOT_MNT/rk3326-r36s-type1-panel1-with-amp-linux.dtb"
# U-Boot PX30S lê rf3536k4ka.dtb no boot inicial para inicializar a tabela FSP no ATF (bl31)
cp -f "$KIT_DIR/rk3326-r36s-type1-panel1-with-amp-linux.dtb" "$BOOT_MNT/rf3536k4ka.dtb"
if [[ -d "$BOOT_MNT/consoles/clone type1 panel1 amp/5.10" ]]; then
  cp -f "$KIT_DIR/rk3326-r36s-type1-panel1-with-amp-linux.dtb" \
        "$BOOT_MNT/consoles/clone type1 panel1 amp/5.10/rk3326-r36s-type1-panel1-with-amp-linux.dtb"
fi

# 3. boot.ini + extlinux/extlinux.conf (boot rápido sem initcall_debug + max_ddrfreq=666)
echo "[3/6] Configurando boot.ini e extlinux/extlinux.conf..."
cp -f "$KIT_DIR/boot.ini" "$BOOT_MNT/boot.ini"
mkdir -p "$BOOT_MNT/extlinux"
cp -f "$KIT_DIR/extlinux.conf" "$BOOT_MNT/extlinux/extlinux.conf"

# 4. Logos 640x480
if [[ -f "$BOOT_MNT/consoles/logo/640x480/logo.bmp" ]]; then
  echo "[4/6] Garantindo logo 640x480..."
  cp -f "$BOOT_MNT/consoles/logo/640x480/logo.bmp" "$BOOT_MNT/logo.bmp"
fi

# 5. Ferramentas de ajuste de clock da RAM (Options -> Tools -> Testar_RAM_Frequencia)
echo "[5/6] Instalando menu de ajuste de clock da RAM (Testar_RAM_Frequencia.sh)..."
mkdir -p "$BOOT_MNT/tools"
cp -f "$KIT_DIR/tools/Testar_RAM_Frequencia.sh" "$BOOT_MNT/tools/Testar_RAM_Frequencia.sh"
cp -f "$KIT_DIR/tools/Diagnostico_Hardware_Real.sh" "$BOOT_MNT/tools/Diagnostico_Hardware_Real.sh"

# Se a partição EASYROMS estiver montada no PC, já copia direto para EASYROMS/tools/ também
EASYROMS_MNT="$(dirname "$BOOT_MNT")/EASYROMS"
if [[ -d "$EASYROMS_MNT" ]]; then
  mkdir -p "$EASYROMS_MNT/tools"
  cp -f "$KIT_DIR/tools/Testar_RAM_Frequencia.sh" "$EASYROMS_MNT/tools/Testar_RAM_Frequencia.sh"
  cp -f "$KIT_DIR/tools/Diagnostico_Hardware_Real.sh" "$EASYROMS_MNT/tools/Diagnostico_Hardware_Real.sh"
  echo "      -> Copiado diretamente para $EASYROMS_MNT/tools/"
fi

# Injeta hook no script de boot do dArkOS4Clone (firstboot.sh ou clone.sh) para:
#  a) Copiar automaticamente /boot/tools/*.sh para /roms/tools/ e /opt/system/Tools/
#  b) Aplicar o clock salvo em /boot/ram_freq.txt (se existir)
for HOOK_TARGET in "$BOOT_MNT/firstboot.sh" "$BOOT_MNT/clone.sh"; do
  if [[ -f "$HOOK_TARGET" ]] && grep -q "setup_audio" "$HOOK_TARGET" && ! grep -q "setup_ram_clock_and_tools" "$HOOK_TARGET"; then
    cat << 'HOOK_EOF' >> "$HOOK_TARGET"

# ==================== RAM Clock FSP, Weak SD & Tools Hook ====================
setup_ram_clock_and_tools() {
  # 1. Otimizações para cartão MicroSD mais lento/fraco (menos escrita e sem engasgos de I/O)
  sudo mount -o remount,noatime,compress=lzo,ssd_spread,commit=120 / 2>/dev/null || true
  if grep -q "btrfs defaults,noatime,compress=lzo " /etc/fstab 2>/dev/null; then
    sudo sed -i 's/btrfs defaults,noatime,compress=lzo /btrfs defaults,noatime,compress=lzo,ssd_spread,commit=120 /' /etc/fstab 2>/dev/null || true
  fi
  for q in /sys/block/mmcblk*/queue; do
    [[ -d "$q" ]] || continue
    echo 512 | sudo tee "$q/read_ahead_kb" >/dev/null 2>&1 || true
    echo 64  | sudo tee "$q/nr_requests" >/dev/null 2>&1 || true
  done
  sudo sysctl -w vm.dirty_background_bytes=4194304 vm.dirty_bytes=16777216 vm.swappiness=100 >/dev/null 2>&1 || true
  if [[ -f /etc/systemd/journald.conf ]] && ! grep -q "^Storage=volatile" /etc/systemd/journald.conf 2>/dev/null; then
    printf "\n[Journal]\nStorage=volatile\nRuntimeMaxUse=8M\n" | sudo tee -a /etc/systemd/journald.conf >/dev/null 2>&1 || true
    sudo systemctl restart systemd-journald 2>/dev/null || true
  fi

  # 2. Instala ferramentas em /roms/tools e /opt/system/Tools
  for dst_dir in /roms/tools /roms2/tools /opt/system/Tools; do
    if [[ -d "$(dirname "$dst_dir")" ]]; then
      sudo mkdir -p "$dst_dir" 2>/dev/null || true
      for sh_file in /boot/tools/*.sh; do
        [[ -f "$sh_file" ]] || continue
        sudo cp -f "$sh_file" "$dst_dir/$(basename "$sh_file")" 2>/dev/null || true
        sudo chmod 0755 "$dst_dir/$(basename "$sh_file")" 2>/dev/null || true
      done
    fi
  done

  # 3. Aplica o clock da RAM salvo em /boot/ram_freq.txt (se existir)
  if [[ -f /boot/ram_freq.txt ]] && [[ -d /sys/class/devfreq/dmc ]]; then
    local target_hz
    target_hz="$(tr -d '\r\n ' < /boot/ram_freq.txt 2>/dev/null || true)"
    if [[ "$target_hz" =~ ^[0-9]+$ ]]; then
      echo "performance" | sudo tee /sys/class/devfreq/dmc/governor >/dev/null 2>&1 || true
      echo "$target_hz" | sudo tee /sys/class/devfreq/dmc/max_freq >/dev/null 2>&1 || true
      echo "$target_hz" | sudo tee /sys/class/devfreq/dmc/min_freq >/dev/null 2>&1 || true
    fi
  fi
}
setup_ram_clock_and_tools
HOOK_EOF
    echo "      -> Hook de clock de RAM e Tools instalado em $(basename "$HOOK_TARGET")"
  fi
done

# 6. Grava o bootloader PX30S-FSP (setores 64..32767) e ativa a flag bootable (0x80) na partição 1 do MBR
PART_DEV="$(findmnt -n -o SOURCE "$BOOT_MNT" 2>/dev/null || true)"
if [[ -n "$PART_DEV" && -b "$PART_DEV" ]]; then
  DISK_DEV="/dev/$(lsblk -no PKNAME "$PART_DEV" 2>/dev/null | head -n1)"
  if [[ -b "$DISK_DEV" && -f "$KIT_DIR/bootloader_px30s_fsp.bin" ]]; then
    echo "[6/6] Gravando bootloader PX30S-FSP (dmc_fsp_probe) em $DISK_DEV (setores 64..32767)..."
    echo "      (Pode pedir sua senha do sudo para gravar os setores de boot do cartão)"
    sudo dd if="$KIT_DIR/bootloader_px30s_fsp.bin" of="$DISK_DEV" bs=512 seek=64 conv=notrunc,fsync status=progress
    sudo sfdisk --no-reread -A "$DISK_DEV" 1 >/dev/null 2>&1 || true
    echo "      -> Bootloader PX30S-FSP e flag bootável da partição 1 aplicados em $DISK_DEV!"
  else
    echo "[AVISO] Não foi possível detectar o disco pai de $PART_DEV para gravar o bootloader PX30S-FSP."
  fi
else
  echo "[AVISO] Dispositivo de bloco de $BOOT_MNT não detectado. Grave bootloader_px30s_fsp.bin manualmente com dd seek=64."
fi

sync
echo "=================================================================="
echo "[OK] Tudo pronto em '$BOOT_MNT'!"
echo " -> No console, vá em: Options -> Tools -> Testar_RAM_Frequencia"
echo "    para alternar entre 328 MHz, 450 MHz, 528 MHz e 666 MHz!"
echo "=================================================================="
