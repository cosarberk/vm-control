# VM Yönetim Araçları

KVM/QEMU tabanlı sanal makine oluşturma ve yönetme araçları. libvirt altyapısını kullanarak Linux dağıtımlarını kolayca kurmanızı ve yönetmenizi sağlar.

## Gereksinimler

Scriptleri kullanmadan önce aşağıdaki paketlerin kurulu olması gerekir:

```bash
# Arch Linux
sudo pacman -S qemu-full libvirt virt-install virt-viewer dnsmasq bridge-utils acl wget

# Debian/Ubuntu
sudo apt install qemu-kvm libvirt-daemon-system virtinst virt-viewer dnsmasq-base acl wget

# libvirtd servisini başlat
sudo systemctl enable --now libvirtd
```

## Dosyalar

| Dosya | Açıklama |
|-------|----------|
| `setup.sh` | Yeni sanal makine oluşturur |
| `start.sh` | Mevcut VM'leri yönetir (interaktif menü) |

---

## setup.sh - VM Kurulum Scripti

Yeni bir sanal makine oluşturur, ISO indirir ve libvirt'e kaydeder.

### Kullanım

```bash
./setup.sh <vm-adı> [ram-mb] [cpu] [disk-gb]
```

### Parametreler

| Parametre | Varsayılan | Açıklama |
|-----------|------------|----------|
| `vm-adı` | **zorunlu** | Sanal makinenin adı |
| `ram-mb` | 2048 | RAM miktarı (MB cinsinden) |
| `cpu` | 2 | Sanal CPU sayısı |
| `disk-gb` | 20 | Disk boyutu (GB cinsinden) |

### Örnekler

```bash
# Varsayılan ayarlarla (2GB RAM, 2 CPU, 20GB disk)
./setup.sh web-server

# Özelleştirilmiş (4GB RAM, 4 CPU, 40GB disk)
./setup.sh database-server 4096 4 40

# Minimal VM (1GB RAM, 1 CPU, 10GB disk)
./setup.sh test-vm 1024 1 10
```

### Desteklenen Dağıtımlar

Script çalıştırıldığında interaktif olarak dağıtım seçimi yapılır:

| # | Dağıtım | Açıklama |
|---|---------|----------|
| 1 | **Debian 13 (Trixie)** | Stabil, güvenilir, apt paket yöneticisi. *Önerilen seçim.* |
| 2 | **Ubuntu Server 24.04 LTS** | Kolay kurulum, geniş topluluk, snap desteği. |
| 3 | **Alpine Linux 3.21** | Ultra minimal (~50MB), container/server için ideal. Kurulumu zor olabilir. |
| 4 | **Rocky Linux 9** | Enterprise-grade, RHEL uyumlu, dnf paket yöneticisi. |

### İşlem Akışı

1. Dağıtım seçimi yapılır
2. ISO dosyası yoksa otomatik indirilir
3. Dosya izinleri ayarlanır (ACL ile libvirt-qemu erişimi)
4. Default network kontrol edilir ve başlatılır
5. Aynı isimde VM varsa üzerine yazma seçeneği sunulur
6. qcow2 formatında disk oluşturulur
7. VM tanımlanır ve başlatılır
8. Dağıtıma özel kurulum talimatları gösterilir

### Oluşturulan Dosya Yapısı

```
~/.system/vm-data/
├── iso/
│   ├── setup.sh
│   ├── start.sh
│   └── debian-13.2.0-amd64-netinst.iso  (indirilen ISO'lar)
└── <vm-adı>/
    ├── disk.qcow2   (sanal disk)
    └── shared/      (host-guest dosya paylaşımı için)
```

---

## start.sh - VM Yönetim Scripti

Mevcut sanal makineleri yönetmek için interaktif menü arayüzü sunar.

### Kullanım

```bash
./start.sh
```

### Ana Menü

```
=== VM Yöneticisi ===

İşlemler:
  1) VM Seç ve Yönet
  2) Tüm VM'leri Listele
  3) Tüm VM'leri Kapat
  4) Yeni VM Oluştur (setup.sh)
  0) Çıkış
```

### VM İşlemleri

Bir VM seçildikten sonra aşağıdaki işlemler yapılabilir:

| # | İşlem | Açıklama |
|---|-------|----------|
| 1 | **Başlat** | VM'i başlatır. Normal veya kurulum modu (ISO'dan boot) seçilebilir. |
| 2 | **Kapat** | Nazik (shutdown) veya zorla (destroy) kapatma seçenekleri. |
| 3 | **Yeniden Başlat** | Soft (reboot) veya hard (reset) yeniden başlatma. |
| 4 | **Bağlan** | Grafiksel (virt-viewer) veya konsol (virsh console) bağlantısı. |
| 5 | **Bilgi Göster** | VM detayları: durum, IP, RAM, CPU, disk kullanımı. |
| 6 | **IP Sabitle** | DHCP reservation ile statik IP ataması (192.168.122.x). |
| 7 | **Sil** | VM'i ve disk dosyalarını tamamen siler. |

### Başlatma Modları

**Normal Başlatma:**
- Kurulu işletim sisteminden boot eder
- Günlük kullanım için

**Kurulum Modu (ISO'dan boot):**
- ISO dosyasını bağlar
- BIOS sistemlerde `--boot cdrom` ile başlatır
- UEFI sistemlerde NVRAM'ı sıfırlayarak başlatır
- Yeniden kurulum veya kurtarma için

### IP Sabitleme

VM'lere sabit IP adresi atamak için DHCP reservation kullanır:

```
Network: default (192.168.122.0/24)
Gateway: 192.168.122.1
DHCP Range: 192.168.122.2-254
```

Örnek: `192.168.122.100` için son oktet olarak `100` girilir.

---

## Kurulum Sonrası Notlar

### VM'e Bağlanma

```bash
# Grafiksel arayüz
virt-viewer --connect qemu:///system <vm-adı>

# Terminal konsol
sudo virsh console <vm-adı>

# SSH (IP öğrendikten sonra)
ssh kullanici@192.168.122.x
```

### Faydalı virsh Komutları

```bash
# VM listesi
sudo virsh list --all

# VM başlat/kapat
sudo virsh start <vm-adı>
sudo virsh shutdown <vm-adı>

# VM IP adresini öğren
sudo virsh domifaddr <vm-adı>

# VM bilgisi
sudo virsh dominfo <vm-adı>

# Network listesi
sudo virsh net-list --all

# Snapshot al
sudo virsh snapshot-create-as <vm-adı> <snapshot-adı>
```

### Guest Agent Kurulumu

VM içinde daha iyi entegrasyon için qemu-guest-agent kurun:

```bash
# Debian/Ubuntu
sudo apt install qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent

# Alpine
apk add qemu-guest-agent
rc-update add qemu-guest-agent
service qemu-guest-agent start
```

### Konsol Erişimi (Serial)

`virsh console` çalışması için VM içinde serial konsol etkinleştirilmelidir:

```bash
# Debian/Ubuntu - GRUB ayarı
sudo nano /etc/default/grub
# GRUB_CMDLINE_LINUX="console=tty0 console=ttyS0,115200"
sudo update-grub
```

---

## Sorun Giderme

### "Permission denied" Hatası

```bash
# ACL izinlerini yeniden ayarla
sudo setfacl -m u:libvirt-qemu:x ~
sudo setfacl -R -m u:libvirt-qemu:rwx ~/.system/vm-data
```

### Network Başlamıyor

```bash
# Default network'ü yeniden tanımla
sudo virsh net-define /usr/share/libvirt/networks/default.xml
sudo virsh net-start default
sudo virsh net-autostart default
```

### VM IP Alamıyor

```bash
# dnsmasq servisini kontrol et
sudo systemctl status libvirtd
sudo virsh net-info default
```

### ISO Boot Etmiyor

UEFI sistemlerde boot sırasını değiştirmek gerekebilir:
```bash
# VM XML'ini düzenle
sudo virsh edit <vm-adı>
# <boot dev='cdrom'/> satırını <boot dev='hd'/> üstüne taşı
```
