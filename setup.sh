#!/bin/bash

# VM Setup Script - Çoklu distro ve VM desteği
# Kullanım: ./setup.sh <vm-adı> [ram-mb] [cpu] [disk-gb]
# Örnek:   ./setup.sh plane-server 2048 2 20

set -e

VM_NAME="${1:-}"
RAM="${2:-2048}"
VCPUS="${3:-2}"
DISK_SIZE="${4:-20}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VM_DATA_DIR="$(dirname "$SCRIPT_DIR")"
HOME_DIR="$(eval echo ~$SUDO_USER)"
[ -z "$HOME_DIR" ] && HOME_DIR="$HOME"

# Renk kodları
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# Distro tanımları
declare -A DISTROS
DISTROS=(
    [1,name]="Debian 13 (Trixie)"
    [1,iso]="debian-13.2.0-amd64-netinst.iso"
    [1,url]="https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-13.2.0-amd64-netinst.iso"
    [1,variant]="debian12"
    [1,info]="Stabil, güvenilir, apt paket yöneticisi. Önerilen seçim."

    [2,name]="Ubuntu Server 24.04 LTS"
    [2,iso]="ubuntu-24.04-server-amd64.iso"
    [2,url]="https://releases.ubuntu.com/24.04/ubuntu-24.04.1-live-server-amd64.iso"
    [2,variant]="ubuntu24.04"
    [2,info]="Kolay kurulum, geniş topluluk, snap desteği."

    [3,name]="Alpine Linux 3.21"
    [3,iso]="alpine-virt-3.21.2-x86_64.iso"
    [3,url]="https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/x86_64/alpine-virt-3.21.2-x86_64.iso"
    [3,variant]="alpinelinux3.19"
    [3,info]="Ultra minimal (~50MB), container/server için. Zor olabilir."

    [4,name]="Rocky Linux 9"
    [4,iso]="rocky-9-minimal-x86_64.iso"
    [4,url]="https://download.rockylinux.org/pub/rocky/9/isos/x86_64/Rocky-9.5-x86_64-minimal.iso"
    [4,variant]="rocky9"
    [4,info]="Enterprise-grade, RHEL uyumlu, dnf paket yöneticisi."
)

print_usage() {
    echo -e "${YELLOW}Kullanım:${NC}"
    echo "  ./setup.sh <vm-adı> [ram-mb] [cpu] [disk-gb]"
    echo ""
    echo -e "${YELLOW}Örnekler:${NC}"
    echo "  ./setup.sh plane-server          # Varsayılan: 2GB RAM, 2 CPU, 20GB disk"
    echo "  ./setup.sh dev-server 4096 4 40  # 4GB RAM, 4 CPU, 40GB disk"
    echo ""
    echo -e "${YELLOW}Mevcut VM'ler:${NC}"
    for dir in "$VM_DATA_DIR"/*/; do
        [ -d "$dir" ] && [ "$(basename "$dir")" != "iso" ] && echo "  - $(basename "$dir")"
    done
}

select_distro() {
    echo ""
    echo -e "${CYAN}${BOLD}=== Distro Seçimi ===${NC}"
    echo ""

    for i in 1 2 3 4; do
        echo -e "  ${GREEN}$i)${NC} ${BOLD}${DISTROS[$i,name]}${NC}"
        echo -e "     ${DISTROS[$i,info]}"
        echo ""
    done

    read -p "Distro seçin [1]: " DISTRO_CHOICE
    DISTRO_CHOICE="${DISTRO_CHOICE:-1}"

    if [[ ! "$DISTRO_CHOICE" =~ ^[1-4]$ ]]; then
        echo -e "${RED}Geçersiz seçim, Debian kullanılıyor.${NC}"
        DISTRO_CHOICE=1
    fi

    DISTRO_NAME="${DISTROS[$DISTRO_CHOICE,name]}"
    ISO_FILENAME="${DISTROS[$DISTRO_CHOICE,iso]}"
    ISO_URL="${DISTROS[$DISTRO_CHOICE,url]}"
    OS_VARIANT="${DISTROS[$DISTRO_CHOICE,variant]}"
    ISO_FILE="$SCRIPT_DIR/$ISO_FILENAME"
}

print_post_install() {
    echo ""
    echo -e "${GREEN}=== VM Oluşturuldu ===${NC}"
    echo "Bağlanmak için: virt-viewer --connect qemu:///system $VM_NAME"
    echo "Konsol için:    sudo virsh console $VM_NAME"
    echo "Shared klasör:  $SHARED_DIR"
    echo ""

    case $DISTRO_CHOICE in
        1)
            echo -e "${YELLOW}Debian kurulumu için:${NC}"
            echo "  1. Graphical Install veya Install seç"
            echo "  2. Dil, klavye, ağ ayarlarını yap"
            echo "  3. Disk bölümleme: Guided - use entire disk"
            echo "  4. Yazılım seçimi: SSH server + standard system utilities"
            echo "  5. GRUB'ı /dev/vda'ya kur"
            ;;
        2)
            echo -e "${YELLOW}Ubuntu kurulumu için:${NC}"
            echo "  1. Try or Install Ubuntu Server seç"
            echo "  2. Dil ve klavye ayarlarını yap"
            echo "  3. Ubuntu Server (minimized) seçebilirsin"
            echo "  4. Disk: Use an entire disk"
            echo "  5. Kullanıcı oluştur ve bekle"
            ;;
        3)
            echo -e "${YELLOW}Alpine kurulumu için:${NC}"
            echo "  1. root olarak gir (şifresiz)"
            echo "  2. setup-alpine çalıştır"
            echo "  3. Disk: vda, mod: sys"
            echo "  4. 'Erase disk?' sorusuna 'y' de!"
            ;;
        4)
            echo -e "${YELLOW}Rocky Linux kurulumu için:${NC}"
            echo "  1. Install Rocky Linux 9 seç"
            echo "  2. Dil seç, Installation Destination'a gir"
            echo "  3. Automatic partitioning seç"
            echo "  4. Root şifresi veya kullanıcı oluştur"
            echo "  5. Begin Installation"
            ;;
    esac
}

# VM adı kontrolü
if [ -z "$VM_NAME" ]; then
    echo -e "${RED}Hata: VM adı gerekli${NC}"
    print_usage
    exit 1
fi

VM_DIR="$VM_DATA_DIR/$VM_NAME"
DISK_PATH="$VM_DIR/disk.qcow2"
SHARED_DIR="$VM_DIR/shared"

echo -e "${GREEN}${BOLD}=== VM Kurulum Scripti ===${NC}"
echo ""

# Distro seç
select_distro

echo ""
echo -e "${CYAN}VM Bilgileri:${NC}"
echo "  VM Adı:     $VM_NAME"
echo "  Distro:     $DISTRO_NAME"
echo "  RAM:        ${RAM}MB"
echo "  CPU:        $VCPUS"
echo "  Disk:       ${DISK_SIZE}GB"
echo "  Konum:      $VM_DIR"
echo ""

# ISO kontrolü ve indirme
if [ ! -f "$ISO_FILE" ]; then
    echo -e "${YELLOW}ISO bulunamadı: $ISO_FILENAME${NC}"
    echo -e "${YELLOW}İndiriliyor... (bu biraz sürebilir)${NC}"
    echo ""
    wget --show-progress -O "$ISO_FILE" "$ISO_URL"
    echo ""
fi

echo -e "${GREEN}ISO hazır: $ISO_FILENAME${NC}"

# ACL izinleri - libvirt-qemu kullanıcısına erişim ver
echo -e "${YELLOW}Dosya izinleri ayarlanıyor...${NC}"
if command -v setfacl &>/dev/null; then
    sudo setfacl -m u:libvirt-qemu:x "$HOME_DIR" 2>/dev/null || true
    sudo setfacl -R -m u:libvirt-qemu:rwx "$VM_DATA_DIR" 2>/dev/null || true
    sudo setfacl -R -d -m u:libvirt-qemu:rwx "$VM_DATA_DIR" 2>/dev/null || true
else
    echo -e "${YELLOW}setfacl bulunamadı, chmod kullanılıyor...${NC}"
    chmod 711 "$HOME_DIR"
    chmod -R 755 "$VM_DATA_DIR"
fi

# Network kontrolü ve kurulumu
echo -e "${YELLOW}Network kontrol ediliyor...${NC}"
if ! sudo virsh net-info default &>/dev/null; then
    echo "Default network tanımlanıyor..."
    sudo virsh net-define /usr/share/libvirt/networks/default.xml 2>/dev/null || true
fi

if ! sudo virsh net-list --name | grep -q "^default$"; then
    echo "Default network başlatılıyor..."
    sudo virsh net-start default 2>/dev/null || true
fi

sudo virsh net-autostart default 2>/dev/null || true
echo -e "${GREEN}Network hazır.${NC}"

# VM zaten var mı?
if sudo virsh list --all --name | grep -q "^${VM_NAME}$"; then
    echo -e "${YELLOW}VM '$VM_NAME' zaten mevcut.${NC}"
    read -p "Silip yeniden oluşturulsun mu? [e/H]: " confirm
    if [[ "$confirm" =~ ^[eE]$ ]]; then
        sudo virsh destroy "$VM_NAME" 2>/dev/null || true
        sudo virsh undefine "$VM_NAME" --nvram 2>/dev/null || sudo virsh undefine "$VM_NAME" 2>/dev/null || true
        rm -f "$DISK_PATH"
    else
        echo "İptal edildi."
        exit 0
    fi
fi

# Klasörleri oluştur
mkdir -p "$VM_DIR" "$SHARED_DIR"

# Yeni klasöre de izin ver
sudo setfacl -R -m u:libvirt-qemu:rwx "$VM_DIR" 2>/dev/null || true

echo -e "${GREEN}VM oluşturuluyor...${NC}"

# VM oluştur
sudo virt-install \
    --name "$VM_NAME" \
    --ram "$RAM" \
    --vcpus "$VCPUS" \
    --disk path="$DISK_PATH",size="$DISK_SIZE",format=qcow2 \
    --cdrom "$ISO_FILE" \
    --os-variant "$OS_VARIANT" \
    --network network=default \
    --graphics spice \
    --noautoconsole

print_post_install
