#!/bin/bash

# ============================================================
# LumiC - Paquets qui dépendent du matériel de CETTE machine
# ============================================================
# Regarde le processeur, la carte graphique, le son et l'imprimante, puis
# installe seulement ce qui leur correspond. Appelé par download.sh.
#
#   ./materiel.sh           détecte et installe
#   ./materiel.sh --liste   montre ce qui serait installé, sans rien changer
#   ./materiel.sh --verif   contrôle que les pilotes sont bien utilisés
#   ./materiel.sh --aur     affiche les paquets AUR nécessaires (vieilles NVIDIA)
#   ./materiel.sh --ollama  affiche la variante d'Ollama pour cette carte
#   ./materiel.sh --filtre  recopie l'entrée sans les paquets liés au matériel
#
# Avec chwd (CachyOS), c'est lui qui choisit le pilote graphique : il connaît
# chaque génération de carte. Sinon (Arch), les règles plus bas s'appliquent.
# Noyau et chargeur de démarrage : laissés à l'installateur du système.
# ============================================================

set -uo pipefail

# Racine de /sys et /proc : modifiable pour simuler une autre machine
R="${MATERIEL_RACINE:-}"

# Noms jamais écrits dans les listes de paquets (voir export-paquet.sh)
MATERIEL_RE='nvidia|cuda|rocm|-ucode$|^(lib32-)?vulkan-(intel|radeon|nouveau|swrast|virtio)$'
MATERIEL_RE+='|^(lib32-)?opencl-|^(lib32-)?(libclc|clang|spirv-llvm-translator)$|^intel-(ucode|media|gpu|lpmd|compute|graphics)|^libva-.*-driver'
MATERIEL_RE+='|^xf86-video-|^vpl-gpu-rt$|^broadcom-wl|^switcheroo-control$|^(qemu-guest-agent|spice-vdagent|virtualbox-guest-utils|open-vm-tools|hyperv)$|^egl-wayland$|^gst-plugin-va$|^cachyos-drm-awaiter$'
MATERIEL_RE+='|^(sof|alsa)-firmware$|^hplip$|^bluez-hid2hci$'
MATERIEL_RE+='|^linux(-|$)|^limine|^grub|^refind|^efi(bootmgr|tools)$|^mkinitcpio$|^dracut$'

info()    { echo -e "\033[0;34m==>\033[0m $1"; }
success() { echo -e "\033[0;32m✓\033[0m $1"; }
warning() { echo -e "\033[1;33m!\033[0m $1"; }
error()   { echo -e "\033[0;31m✗\033[0m $1"; }

# ------------------------------------------------------------
# Détection
# ------------------------------------------------------------

CPU=""; VIRT=none; LAPTOP=0; HP_PRINTER=0
NVIDIA_GEN=""     # recent (Turing et plus) | 580 (Maxwell à Volta) | ancien
INTEL_GEN=""      # i965 (jusqu'à Haswell) | iHD (Broadwell et plus) | vpl (Tiger Lake et plus)
BROADCOM=0; MARVELL=0
declare -A GPU=() AUDIO=()

read_file() { cat "$1" 2>/dev/null || true; }

detect() {
    local dev class vendor id

    case "$(awk -F': *' '/^vendor_id/ { print $2; exit }' "$R/proc/cpuinfo" 2>/dev/null)" in
        GenuineIntel) CPU=intel ;;
        AuthenticAMD) CPU=amd ;;
    esac
    if grep -qsw hypervisor "$R/proc/cpuinfo"; then
        VIRT=autre
        [[ -z "$R" ]] && VIRT="$(systemd-detect-virt --vm 2>/dev/null || true)"
        # Windows avec Hyper-V actif, WSL... : « none » n'est pas une vraie VM
        : "${VIRT:=none}"
    fi

    for dev in "$R"/sys/bus/pci/devices/*; do
        [[ -r "$dev/class" && -r "$dev/vendor" ]] || continue
        class="$(<"$dev/class")"; vendor="$(<"$dev/vendor")"
        id="$(read_file "$dev/device")"
        [[ "$id" =~ ^0x[0-9a-fA-F]{4}$ ]] || id=0x0000
        id="${id,,}"
        case "$class" in
            0x03*)
                case "$vendor" in
                    0x10de)
                        GPU[nvidia]=1
                        # Deux cartes NVIDIA : la plus récente décide
                        if   (( id >= 0x1e00 )); then NVIDIA_GEN=recent
                        elif (( id >= 0x1340 )); then [[ "$NVIDIA_GEN" == recent ]] || NVIDIA_GEN=580
                        else NVIDIA_GEN="${NVIDIA_GEN:-ancien}"
                        fi ;;
                    0x1002) GPU[amd]=1 ;;
                    0x8086)
                        GPU[intel]=1
                        case "$id" in
                            0x00*|0x01*|0x04*|0x0a*|0x0c*|0x0d*|0x0f*|0x22b*|0x2*|0xa001|0xa011)
                                INTEL_GEN="${INTEL_GEN:-i965}" ;;
                            0x46*|0x49*|0x4c*|0x4f*|0x56*|0x64*|0x7d*|0x9a*|0xa7*|0xb0*|0xb6*|0xe2*|0xfd*)
                                INTEL_GEN=vpl ;;
                            *)  [[ "$INTEL_GEN" == vpl ]] || INTEL_GEN=iHD ;;
                        esac ;;
                    *)      GPU[autre]=1 ;;
                esac ;;
            0x0401*|0x0403*) AUDIO[$vendor]=1 ;;
            0x02*)
                # Wi-Fi Broadcom sans pilote correct dans le noyau (liste de chwd)
                [[ "$vendor:$id" =~ ^0x14e4:0x(43(11|12|15|28|29|2a|2b|2c|2d|53|57|58|59|65|31|b1|a0|60)|4727|0576)$ ]] && BROADCOM=1
                [[ "$vendor" == 0x11ab ]] && MARVELL=1 ;;
        esac
    done

    case "$(read_file "$R/sys/class/dmi/id/chassis_type")" in
        8|9|10|11|14|30|31|32) LAPTOP=1 ;;
    esac
    # Châssis mal renseigné : une batterie de PC suffit
    for dev in "$R"/sys/class/power_supply/{BAT*,CMB*}; do
        [[ "$(read_file "$dev/type")" == Battery ]] && LAPTOP=1
    done

    # Imprimante HP branchée en USB (interface de classe 07)
    for dev in "$R"/sys/bus/usb/devices/*/bInterfaceClass; do
        [[ "$(read_file "$dev")" == 07 ]] || continue
        id="${dev%/bInterfaceClass}"; id="${id%:*}"
        [[ "$(read_file "$id/idVendor")" == 03f0 ]] && HP_PRINTER=1
    done
    return 0
}

is_vm()  { [[ "$VIRT" != none ]]; }
hybrid() { [[ -n "${GPU[nvidia]:-}" && -n "${GPU[amd]:-}${GPU[intel]:-}" && $LAPTOP -eq 1 ]]; }

# Noyaux installés (linux, linux-lts, linux-cachyos...)
kernels() {
    local base
    for base in "$R"/usr/lib/modules/*/pkgbase; do
        [[ -r "$base" ]] && echo "$(<"$base")"
    done | sort -u
}

# ------------------------------------------------------------
# Choix des paquets
# ------------------------------------------------------------

PACKAGES=()
AUR=()
SERVICES=()
NOTES=()
REPLACE=()   # --ask 4 : accepte de remplacer un paquet en conflit

# add32 : paquet 32 bits (Steam, Wine), seulement si multilib est activé
MULTILIB=0
add()     { PACKAGES+=("$@"); }
add32()   { [[ $MULTILIB -eq 0 ]] || PACKAGES+=("$@"); }
# En-têtes de chaque noyau, pour dkms ; ceux d'un noyau de l'AUR ne sont pas
# dans les dépôts, et les demander ferait échouer toute l'installation.
headers() {
    local k
    for k in $(kernels); do
        if pacman -Si "$k-headers" &>/dev/null || pacman -Qq "$k-headers" &>/dev/null; then
            add "$k-headers"
        else
            NOTES+=("Noyau $k : en-têtes absents des dépôts. Installe $k-headers toi-même, sinon ce noyau n'aura pas les pilotes.")
        fi
    done
}

choose_nvidia() {
    local k dkms=0
    case "$NVIDIA_GEN" in
        recent)
            add nvidia-utils nvidia-settings libva-nvidia-driver egl-wayland opencl-nvidia
            add32 lib32-nvidia-utils
            # Module déjà compilé pour les noyaux d'Arch ; les autres noyaux
            # (zen, hardened...) le compilent ici avec dkms.
            # Chaque noyau est vérifié : nvidia-utils bloque nouveau, donc un
            # noyau sans module démarrerait sans affichage.
            for k in $(kernels); do
                [[ "$k" == linux || "$k" == linux-lts ]] && continue
                pacman -Qq "$k-nvidia-open" &>/dev/null || dkms=1
            done
            pacman -Qq nvidia-open-dkms &>/dev/null && dkms=1
            if [[ $dkms -eq 1 || -z "$(kernels)" ]]; then
                add nvidia-open-dkms; headers
                # Remplace la version précompilée, dans la même transaction
                pacman -Qq nvidia-open &>/dev/null || pacman -Qq nvidia-open-lts &>/dev/null && REPLACE=(--ask 4)
            else
                for k in $(kernels); do
                    [[ "$k" == linux || "$k" == linux-lts ]] && add "nvidia-open${k#linux}"
                done
            fi ;;
        580)
            add vulkan-nouveau libva-nvidia-driver; add32 lib32-vulkan-nouveau
            headers
            AUR+=(nvidia-580xx-utils nvidia-580xx-dkms)
            [[ $MULTILIB -eq 0 ]] || AUR+=(lib32-nvidia-580xx-utils)
            NOTES+=("NVIDIA GTX 750 à 1080 : le pilote actuel ne gère plus ces cartes. Il faut nvidia-580xx (AUR) ; en attendant, nouveau affiche l'image.") ;;
        *)
            add vulkan-nouveau; add32 lib32-vulkan-nouveau
            NOTES+=("NVIDIA d'avant 2014 : plus de pilote NVIDIA à jour, nouveau est utilisé.") ;;
    esac
    if hybrid && [[ "$NVIDIA_GEN" == recent ]]; then
        add nvidia-prime switcheroo-control
        SERVICES+=(switcheroo-control)
    fi
}

choose_gpu() {
    add mesa; add32 lib32-mesa

    if [[ -n "${GPU[amd]:-}" ]]; then
        add vulkan-radeon; add32 lib32-vulkan-radeon
    fi
    if [[ -n "${GPU[intel]:-}" ]]; then
        add vulkan-intel; add32 lib32-vulkan-intel
        case "$INTEL_GEN" in
            i965) add libva-intel-driver ;;
            iHD)  add intel-media-driver ;;
            vpl)  add intel-media-driver vpl-gpu-rt ;;
        esac
    fi
    if [[ -n "${GPU[nvidia]:-}" ]]; then
        # nvidia-utils fourni par un autre paquet (nvidia-580xx-utils...)
        if ! pacman -Qq 2>/dev/null | grep -qx nvidia-utils && pacman -T nvidia-utils &>/dev/null; then
            NOTES+=("Une autre version du pilote NVIDIA est déjà installée : elle est gardée.")
        else
            choose_nvidia
        fi
    fi
    # Machine virtuelle ou carte inconnue : rendu par le processeur
    if [[ -z "${GPU[amd]:-}${GPU[intel]:-}${GPU[nvidia]:-}" ]]; then
        add vulkan-swrast; add32 lib32-vulkan-swrast
    fi

    # Outils d'invité : résolution automatique, presse-papiers partagé
    case "$VIRT" in
        kvm|qemu)  add qemu-guest-agent spice-vdagent vulkan-virtio ;;
        oracle)    add virtualbox-guest-utils; SERVICES+=(vboxservice) ;;
        vmware)    add open-vm-tools; SERVICES+=(vmtoolsd) ;;
        microsoft) add hyperv ;;
    esac

    if [[ $BROADCOM -eq 1 ]]; then add broadcom-wl-dkms; headers; fi
}

choose() {
    pacman-conf --repo-list 2>/dev/null | grep -qx multilib && MULTILIB=1

    [[ $USE_CHWD -eq 1 ]] || choose_gpu

    if ! is_vm; then
        add linux-firmware
        [[ -n "$CPU" ]] && add "$CPU-ucode"
        # Pas dans le lot de base de linux-firmware
        [[ $MARVELL -eq 1 ]] && add linux-firmware-marvell
        # Charge du GPU Intel dans la barre (intel_gpu_top)
        [[ -n "${GPU[intel]:-}" ]] && add intel-gpu-tools
        # Son des portables récents
        [[ $LAPTOP -eq 1 && -n "${AUDIO[0x8086]:-}${AUDIO[0x1022]:-}" ]] && add sof-firmware
        [[ $HP_PRINTER -eq 1 ]] && add cups hplip
    fi
    [[ ${#PACKAGES[@]} -eq 0 ]] || mapfile -t PACKAGES < <(printf '%s\n' "${PACKAGES[@]}" | awk '!seen[$0]++')

    if [[ -z "${GPU[nvidia]:-}" ]] && pacman -Qq 2>/dev/null | grep -qxE 'nvidia-(open|open-dkms|utils)|linux-.*-nvidia-open'; then
        NOTES+=("Des paquets NVIDIA sont installés, mais aucune carte NVIDIA n'est visible (disque venu d'un autre PC ?). Rien n'est retiré.")
    fi
    return 0
}

# ------------------------------------------------------------
# Contrôle : ce que le noyau et les bibliothèques utilisent vraiment
# ------------------------------------------------------------

BAD=0
good() { success "$1"; }
bad()  { error "$1"; BAD=$((BAD + 1)); }

verify() {
    local dev driver name count
    for dev in "$R"/sys/bus/pci/devices/*; do
        [[ "$(read_file "$dev/class")" == 0x03* ]] || continue
        driver="$(basename "$(readlink "$dev/driver" 2>/dev/null)")"
        name="$(lspci -s "${dev##*/}" 2>/dev/null | cut -d: -f3- | sed 's/^ *//')"
        name="${name:-${dev##*/}}"
        case "$driver" in
            "")      bad "$name : aucun pilote chargé" ;;
            nouveau) if [[ "$NVIDIA_GEN" == recent ]]; then bad "$name : nouveau au lieu du pilote NVIDIA (redémarrage à faire ?)"
                     else warning "$name : nouveau (performances limitées)"; fi ;;
            *)       good "$name : pilote $driver" ;;
        esac
    done
    if [[ "$(read_file "$R/sys/module/nvidia_drm/parameters/modeset")" == N ]]; then
        bad "nvidia_drm.modeset est désactivé : Wayland ne marchera pas."
    fi

    count="$(find "$R"/usr/share/vulkan/icd.d "$R"/etc/vulkan/icd.d -name '*.json' ! -name '*i686*' 2>/dev/null | wc -l)"
    if [[ $count -gt 0 ]]; then good "Vulkan : $count pilote(s)"; else bad "Vulkan : aucun pilote (les jeux ne démarreront pas)"; fi
    if compgen -G "$R/usr/lib/dri/*_drv_video.so" >/dev/null; then good "Décodage vidéo (VA-API) installé"
    else warning "Pas de décodage vidéo par la carte graphique"; fi

    if ! is_vm && [[ -n "$CPU" ]]; then
        if pacman -Qq "$CPU-ucode" &>/dev/null; then good "Microcode $CPU"; else bad "Microcode absent : $CPU-ucode"; fi
    fi
    if [[ -z "$R" && ! -d "/usr/lib/modules/$(uname -r)" ]]; then
        warning "Noyau mis à jour : redémarre pour charger les pilotes."
    fi
    [[ $BAD -eq 0 ]]
}

# ------------------------------------------------------------

MODE="${1:-installer}"
case "$MODE" in
    --filtre)
        grep -vE "$MATERIEL_RE" || true
        exit 0 ;;
    --ollama)
        detect
        # CUDA et ROCm récents : pas pour les vieilles NVIDIA
        if   [[ "$NVIDIA_GEN" == recent ]]; then echo ollama-cuda
        elif [[ -n "${GPU[amd]:-}" && -z "${GPU[nvidia]:-}" ]]; then echo ollama-rocm
        fi
        exit 0 ;;
    installer|--liste|--verif|--aur) ;;
    -h|--help) sed -n '6,16s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) sed -n '6,16s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac

[[ $EUID -ne 0 ]] || { error "À lancer en utilisateur normal (sudo est demandé au besoin)."; exit 1; }
command -v pacman &>/dev/null || { error "pacman est introuvable."; exit 1; }

USE_CHWD=0
command -v chwd &>/dev/null && [[ -z "${MATERIEL_SANS_CHWD:-}" ]] && USE_CHWD=1

detect
[[ "$MODE" == --verif ]] && { verify; exit; }
choose
if [[ "$MODE" == --aur ]]; then
    [[ ${#AUR[@]} -eq 0 ]] || printf '%s\n' "${AUR[@]}"
    exit 0
fi

gpus="${!GPU[*]}"
info "Processeur : ${CPU:-inconnu} · carte graphique : ${gpus:-aucune} · $(if is_vm; then echo "machine virtuelle ($VIRT)"; elif [[ $LAPTOP -eq 1 ]]; then echo portable; else echo 'PC fixe'; fi)"
[[ $USE_CHWD -eq 1 ]] && info "Pilote graphique : choisi par chwd (CachyOS)."
info "Paquets : ${PACKAGES[*]:-aucun}"
[[ ${#AUR[@]} -gt 0 ]] && info "AUR : ${AUR[*]}"
for note in "${NOTES[@]}"; do warning "$note"; done

[[ "$MODE" == --liste ]] && exit 0

STATUS=0
if [[ $USE_CHWD -eq 1 ]] && ! sudo chwd --autoconfigure; then
    error "chwd n'a pas pu configurer le pilote graphique."
    STATUS=1
fi
if [[ ${#PACKAGES[@]} -gt 0 ]] && ! sudo pacman -S --needed --noconfirm "${REPLACE[@]}" "${PACKAGES[@]}"; then
    # Un seul paquet en défaut ne doit pas priver la machine de tous les autres.
    # Les pilotes NVIDIA vont ensemble : le module et sa bibliothèque doivent
    # avoir la même version.
    warning "Installation groupée impossible : nouvel essai, paquet par paquet."
    TOGETHER=(); FAILED=()
    for package in "${PACKAGES[@]}"; do
        case "$package" in
            *nvidia*|*-headers) TOGETHER+=("$package") ;;
            *) sudo pacman -S --needed --noconfirm "$package" || FAILED+=("$package") ;;
        esac
    done
    if [[ ${#TOGETHER[@]} -gt 0 ]] && ! sudo pacman -S --needed --noconfirm "${REPLACE[@]}" "${TOGETHER[@]}"; then
        FAILED+=("${TOGETHER[@]}")
    fi
    if [[ ${#FAILED[@]} -gt 0 ]]; then
        error "Non installés : ${FAILED[*]}"
        STATUS=1
    fi
fi
# intel_gpu_top (charge du GPU dans la barre) lit les compteurs du noyau : ce
# droit-là seulement, sans root. Le hook le remet après chaque mise à jour.
if [[ " ${PACKAGES[*]} " == *" intel-gpu-tools "* && -x /usr/bin/intel_gpu_top ]]; then
    sudo install -d -m 755 /etc/pacman.d/hooks
    sudo tee /etc/pacman.d/hooks/lumic-intel-gpu-top.hook >/dev/null <<'HOOK'
[Trigger]
Operation = Install
Operation = Upgrade
Type = Path
Target = usr/bin/intel_gpu_top

[Action]
Description = LumiC : droit de lire la charge du GPU Intel...
When = PostTransaction
Exec = /usr/bin/setcap cap_perfmon+ep /usr/bin/intel_gpu_top
HOOK
    sudo setcap cap_perfmon+ep /usr/bin/intel_gpu_top \
        || warning "Charge du GPU Intel non lisible par la barre (setcap a échoué)."
fi
for service in "${SERVICES[@]}"; do
    sudo systemctl enable "$service.service" || { error "Service non activé : $service"; STATUS=1; }
done
[[ $STATUS -eq 0 ]] && success "Matériel configuré."
exit "$STATUS"
