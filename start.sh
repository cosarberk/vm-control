#!/bin/bash

# VM Yönetim Scripti - Tam kapsamlı VM yönetimi
# Kullanım: ./start.sh

# Renk kodları
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# VM listesini güncelle
refresh_vms() {
    mapfile -t VMS < <(sudo virsh list --all --name | grep -v '^$')
}

# VM durumunu al
get_status() {
    sudo virsh domstate "$1" 2>/dev/null
}

# VM listele
list_vms() {
    echo ""
    if [ ${#VMS[@]} -eq 0 ]; then
        echo -e "${RED}Hiç VM bulunamadı.${NC}"
        echo "Yeni VM oluşturmak için: ./setup.sh <vm-adı>"
        return 1
    fi

    echo -e "${YELLOW}Mevcut VM'ler:${NC}"
    echo ""
    for i in "${!VMS[@]}"; do
        VM="${VMS[$i]}"
        STATUS=$(get_status "$VM")
        if [ "$STATUS" == "running" ]; then
            echo -e "  $((i+1))) ${GREEN}●${NC} $VM ${GREEN}(çalışıyor)${NC}"
        else
            echo -e "  $((i+1))) ${RED}○${NC} $VM ${RED}(kapalı)${NC}"
        fi
    done
    echo ""
    return 0
}

# VM seç
select_vm() {
    list_vms || return 1

    read -p "VM seçin (1-${#VMS[@]}) veya 0 ile çık: " VM_CHOICE

    if [ "$VM_CHOICE" == "0" ]; then
        return 1
    fi

    if ! [[ "$VM_CHOICE" =~ ^[0-9]+$ ]] || [ "$VM_CHOICE" -lt 1 ] || [ "$VM_CHOICE" -gt ${#VMS[@]} ]; then
        echo -e "${RED}Geçersiz seçim.${NC}"
        return 1
    fi

    SELECTED_VM="${VMS[$((VM_CHOICE-1))]}"
    return 0
}

# VM başlat
start_vm() {
    local vm="$1"
    local status=$(get_status "$vm")

    if [ "$status" == "running" ]; then
        echo -e "${YELLOW}VM zaten çalışıyor.${NC}"
        return 0
    fi

    echo ""
    echo -e "${YELLOW}Başlatma modu:${NC}"
    echo "  1) Normal başlat"
    echo "  2) Kurulum modu (ISO'dan boot)"
    echo ""
    read -p "Seçin [1]: " BOOT_MODE
    BOOT_MODE="${BOOT_MODE:-1}"

    if [ "$BOOT_MODE" == "2" ]; then
        # ISO bul
        ISO_FILE=$(ls "$SCRIPT_DIR"/*.iso 2>/dev/null | head -1)

        if [ -n "$ISO_FILE" ]; then
            echo -e "${YELLOW}ISO kontrol ediliyor...${NC}"
            CURRENT_CDROM=$(sudo virsh domblklist "$vm" | grep -E "\.iso" | awk '{print $2}')

            if [ "$CURRENT_CDROM" != "$ISO_FILE" ]; then
                echo -e "${YELLOW}ISO bağlanıyor: $(basename "$ISO_FILE")${NC}"
                CDROM_DEV=$(sudo virsh domblklist "$vm" | grep cdrom | awk '{print $1}')
                if [ -n "$CDROM_DEV" ]; then
                    sudo virsh change-media "$vm" "$CDROM_DEV" "$ISO_FILE" --config 2>/dev/null || true
                else
                    sudo virsh attach-disk "$vm" "$ISO_FILE" sda --type cdrom --mode readonly --config 2>/dev/null || true
                fi
            else
                echo -e "${GREEN}ISO zaten bağlı.${NC}"
            fi
        else
            echo -e "${RED}Uyarı: ISO bulunamadı!${NC}"
        fi

        # UEFI mi BIOS mu kontrol et
        if sudo virsh dumpxml "$vm" | grep -q "OVMF\|nvram"; then
            echo -e "${YELLOW}VM başlatılıyor (UEFI - NVRAM sıfırlanıyor)...${NC}"
            sudo virsh start "$vm" --reset-nvram
        else
            echo -e "${YELLOW}VM başlatılıyor (BIOS - ISO'dan boot)...${NC}"
            sudo virsh start "$vm" --boot cdrom
        fi
    else
        echo -e "${YELLOW}VM başlatılıyor...${NC}"
        sudo virsh start "$vm"
    fi

    sleep 1
    echo -e "${GREEN}VM başlatıldı.${NC}"
}

# VM kapat
stop_vm() {
    local vm="$1"
    local status=$(get_status "$vm")

    if [ "$status" != "running" ]; then
        echo -e "${YELLOW}VM zaten kapalı.${NC}"
        return 0
    fi

    echo ""
    echo -e "${YELLOW}Kapatma modu:${NC}"
    echo "  1) Nazik kapat (shutdown - OS'a sinyal gönder)"
    echo "  2) Zorla kapat (destroy - fişi çek)"
    echo ""
    read -p "Seçin [1]: " STOP_MODE
    STOP_MODE="${STOP_MODE:-1}"

    if [ "$STOP_MODE" == "2" ]; then
        echo -e "${YELLOW}VM zorla kapatılıyor...${NC}"
        sudo virsh destroy "$vm"
    else
        echo -e "${YELLOW}VM kapatılıyor...${NC}"
        sudo virsh shutdown "$vm"
        echo -e "${CYAN}Not: Kapanması biraz zaman alabilir.${NC}"
    fi

    echo -e "${GREEN}Tamam.${NC}"
}

# VM yeniden başlat
restart_vm() {
    local vm="$1"
    local status=$(get_status "$vm")

    if [ "$status" != "running" ]; then
        echo -e "${YELLOW}VM kapalı, başlatılıyor...${NC}"
        start_vm "$vm"
        return
    fi

    echo ""
    echo -e "${YELLOW}Yeniden başlatma modu:${NC}"
    echo "  1) Nazik yeniden başlat (reboot)"
    echo "  2) Zorla yeniden başlat (reset)"
    echo ""
    read -p "Seçin [1]: " RESTART_MODE
    RESTART_MODE="${RESTART_MODE:-1}"

    if [ "$RESTART_MODE" == "2" ]; then
        echo -e "${YELLOW}VM zorla yeniden başlatılıyor...${NC}"
        sudo virsh reset "$vm"
    else
        echo -e "${YELLOW}VM yeniden başlatılıyor...${NC}"
        sudo virsh reboot "$vm"
    fi

    echo -e "${GREEN}Tamam.${NC}"
}

# VM sil
delete_vm() {
    local vm="$1"
    local vm_data_dir="$(dirname "$SCRIPT_DIR")"
    local vm_dir="$vm_data_dir/$vm"

    echo ""
    echo -e "${RED}${BOLD}UYARI: Bu işlem geri alınamaz!${NC}"
    echo -e "Silinecek VM: ${CYAN}$vm${NC}"

    if [ -d "$vm_dir" ]; then
        local disk_size=$(du -sh "$vm_dir" 2>/dev/null | cut -f1)
        echo -e "Disk kullanımı: ${YELLOW}$disk_size${NC}"
    fi

    echo ""
    read -p "VM'i silmek istediğinize emin misiniz? [e/H]: " confirm

    if [[ ! "$confirm" =~ ^[eE]$ ]]; then
        echo "İptal edildi."
        return
    fi

    # Çalışıyorsa kapat
    local status=$(get_status "$vm")
    if [ "$status" == "running" ]; then
        echo -e "${YELLOW}VM kapatılıyor...${NC}"
        sudo virsh destroy "$vm" 2>/dev/null
    fi

    # VM'i kaldır
    echo -e "${YELLOW}VM tanımı kaldırılıyor...${NC}"
    sudo virsh undefine "$vm" --nvram --remove-all-storage 2>/dev/null || \
    sudo virsh undefine "$vm" --nvram 2>/dev/null || \
    sudo virsh undefine "$vm" 2>/dev/null

    # Disk klasörünü sil
    if [ -d "$vm_dir" ]; then
        echo -e "${YELLOW}Disk dosyaları siliniyor...${NC}"
        rm -rf "$vm_dir"
    fi

    echo -e "${GREEN}VM silindi: $vm${NC}"
    refresh_vms
}

# VM'e bağlan
connect_vm() {
    local vm="$1"
    local status=$(get_status "$vm")

    if [ "$status" != "running" ]; then
        echo -e "${RED}VM çalışmıyor. Önce başlatın.${NC}"
        return
    fi

    echo ""
    echo -e "${YELLOW}Bağlantı tipi:${NC}"
    echo "  1) Grafiksel (virt-viewer)"
    echo "  2) Konsol (terminal)"
    echo ""
    read -p "Seçin [1]: " CONN_TYPE
    CONN_TYPE="${CONN_TYPE:-1}"

    case $CONN_TYPE in
        1)
            echo -e "${GREEN}Grafiksel bağlantı açılıyor...${NC}"
            virt-viewer --connect qemu:///system "$vm" &
            ;;
        2)
            echo -e "${GREEN}Konsol bağlantısı açılıyor...${NC}"
            echo -e "${YELLOW}Çıkmak için: Ctrl+] ${NC}"
            sudo virsh console "$vm"
            ;;
        *)
            echo -e "${RED}Geçersiz seçim.${NC}"
            ;;
    esac
}

# IP Sabitle (DHCP Reservation)
set_static_ip() {
    local vm="$1"

    # MAC adresini al
    local mac=$(sudo virsh domiflist "$vm" 2>/dev/null | grep -oE '([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | head -1)

    if [ -z "$mac" ]; then
        echo -e "${RED}MAC adresi bulunamadı!${NC}"
        return 1
    fi

    # Network adını bul
    local network=$(sudo virsh domiflist "$vm" 2>/dev/null | awk 'NR>2 && $3!="" {print $3}' | head -1)
    network="${network:-default}"

    # Mevcut IP reservation var mı kontrol et
    local existing=$(sudo virsh net-dumpxml "$network" 2>/dev/null | grep -i "$mac")

    echo ""
    echo -e "${CYAN}VM: $vm${NC}"
    echo -e "MAC: ${YELLOW}$mac${NC}"
    echo -e "Network: ${YELLOW}$network${NC}"

    if [ -n "$existing" ]; then
        echo -e "${YELLOW}Bu VM için zaten IP reservation var.${NC}"
        read -p "Üzerine yazmak ister misiniz? [e/H]: " overwrite
        if [[ ! "$overwrite" =~ ^[eE]$ ]]; then
            return 0
        fi
        # Eskiyi sil
        sudo virsh net-update "$network" delete ip-dhcp-host "<host mac='$mac'/>" --live --config 2>/dev/null
    fi

    echo ""
    echo -e "${YELLOW}IP adresi: 192.168.122.XXX${NC}"
    read -p "Son 3 haneyi girin (örn: 100): " last_octet

    # Doğrulama
    if ! [[ "$last_octet" =~ ^[0-9]+$ ]] || [ "$last_octet" -lt 2 ] || [ "$last_octet" -gt 254 ]; then
        echo -e "${RED}Geçersiz değer! 2-254 arası olmalı.${NC}"
        return 1
    fi

    local full_ip="192.168.122.$last_octet"

    echo -e "${YELLOW}IP ayarlanıyor: $full_ip${NC}"

    if sudo virsh net-update "$network" add ip-dhcp-host "<host mac='$mac' ip='$full_ip'/>" --live --config 2>/dev/null; then
        echo -e "${GREEN}IP sabitleme başarılı!${NC}"
        echo -e "${CYAN}VM'i yeniden başlattığınızda IP: $full_ip olacak.${NC}"
    else
        echo -e "${RED}Hata oluştu. Network aktif olmayabilir.${NC}"
        echo -e "${YELLOW}Manuel komut: sudo virsh net-update $network add ip-dhcp-host \"<host mac='$mac' ip='$full_ip'/>\" --live --config${NC}"
    fi
}

# VM detay bilgisi
show_vm_info() {
    local vm="$1"
    local status=$(get_status "$vm")
    local vm_data_dir="$(dirname "$SCRIPT_DIR")"
    local vm_dir="$vm_data_dir/$vm"

    echo ""
    echo -e "${CYAN}${BOLD}=== $vm ===${NC}"
    echo ""

    # Durum
    if [ "$status" == "running" ]; then
        echo -e "Durum:     ${GREEN}Çalışıyor${NC}"

        # IP adresi
        local ip=$(sudo virsh domifaddr "$vm" 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1)
        if [ -n "$ip" ]; then
            echo -e "IP:        ${GREEN}$ip${NC}"
        fi
    else
        echo -e "Durum:     ${RED}Kapalı${NC}"
    fi

    # RAM ve CPU
    local vcpus=$(sudo virsh vcpucount "$vm" --current 2>/dev/null | head -1)
    local maxmem=$(sudo virsh dominfo "$vm" 2>/dev/null | grep "Max memory" | awk '{print $3}')
    if [ -n "$maxmem" ]; then
        local ram_mb=$((maxmem / 1024))
        echo "RAM:       ${ram_mb}MB"
    fi
    if [ -n "$vcpus" ]; then
        echo "CPU:       $vcpus vCPU"
    fi

    # Disk
    if [ -d "$vm_dir" ]; then
        local disk_size=$(du -sh "$vm_dir" 2>/dev/null | cut -f1)
        echo "Disk:      $disk_size"
    fi

    # Diskler listele
    echo ""
    echo -e "${YELLOW}Bağlı diskler:${NC}"
    sudo virsh domblklist "$vm" 2>/dev/null | tail -n +3 | grep -v '^$' | while read line; do
        echo "  $line"
    done

    echo ""
}

# Tüm VM'leri kapat
stop_all_vms() {
    echo ""
    echo -e "${YELLOW}Tüm çalışan VM'ler kapatılacak.${NC}"
    read -p "Emin misiniz? [e/H]: " confirm

    if [[ ! "$confirm" =~ ^[eE]$ ]]; then
        echo "İptal edildi."
        return
    fi

    for vm in "${VMS[@]}"; do
        local status=$(get_status "$vm")
        if [ "$status" == "running" ]; then
            echo -e "${YELLOW}Kapatılıyor: $vm${NC}"
            sudo virsh shutdown "$vm" 2>/dev/null
        fi
    done

    echo -e "${GREEN}Tüm VM'lere kapatma sinyali gönderildi.${NC}"
}

# VM işlem menüsü
vm_menu() {
    local vm="$1"

    while true; do
        local status=$(get_status "$vm")

        echo ""
        echo -e "${CYAN}${BOLD}=== $vm ===${NC}"
        if [ "$status" == "running" ]; then
            echo -e "Durum: ${GREEN}Çalışıyor${NC}"
        else
            echo -e "Durum: ${RED}Kapalı${NC}"
        fi
        echo ""
        echo -e "${YELLOW}İşlemler:${NC}"
        echo "  1) Başlat"
        echo "  2) Kapat"
        echo "  3) Yeniden başlat"
        echo "  4) Bağlan"
        echo "  5) Bilgi göster"
        echo "  6) IP Sabitle"
        echo "  7) Sil"
        echo "  0) Geri"
        echo ""
        read -p "Seçin: " action

        case $action in
            1) start_vm "$vm" ;;
            2) stop_vm "$vm" ;;
            3) restart_vm "$vm" ;;
            4) connect_vm "$vm" ;;
            5) show_vm_info "$vm" ;;
            6) set_static_ip "$vm" ;;
            7)
                delete_vm "$vm"
                return
                ;;
            0) return ;;
            *) echo -e "${RED}Geçersiz seçim.${NC}" ;;
        esac
    done
}

# Ana menü
main_menu() {
    while true; do
        refresh_vms

        echo ""
        echo -e "${GREEN}${BOLD}=== VM Yöneticisi ===${NC}"
        echo ""
        echo -e "${YELLOW}İşlemler:${NC}"
        echo "  1) VM Seç ve Yönet"
        echo "  2) Tüm VM'leri Listele"
        echo "  3) Tüm VM'leri Kapat"
        echo "  4) Yeni VM Oluştur (setup.sh)"
        echo "  0) Çıkış"
        echo ""
        read -p "Seçin: " choice

        case $choice in
            1)
                if select_vm; then
                    vm_menu "$SELECTED_VM"
                fi
                ;;
            2)
                list_vms
                read -p "Devam etmek için Enter'a basın..."
                ;;
            3)
                stop_all_vms
                ;;
            4)
                echo ""
                echo -e "${CYAN}Kullanım: ./setup.sh <vm-adı> [ram-mb] [cpu] [disk-gb]${NC}"
                echo -e "${CYAN}Örnek:   ./setup.sh my-server 2048 2 20${NC}"
                echo ""
                read -p "VM adı: " new_vm_name
                if [ -n "$new_vm_name" ]; then
                    read -p "RAM (MB) [2048]: " new_ram
                    read -p "CPU [2]: " new_cpu
                    read -p "Disk (GB) [20]: " new_disk
                    new_ram="${new_ram:-2048}"
                    new_cpu="${new_cpu:-2}"
                    new_disk="${new_disk:-20}"
                    "$SCRIPT_DIR/setup.sh" "$new_vm_name" "$new_ram" "$new_cpu" "$new_disk"
                fi
                ;;
            0)
                echo -e "${GREEN}Görüşürüz!${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}Geçersiz seçim.${NC}"
                ;;
        esac
    done
}

# Başlat
main_menu
