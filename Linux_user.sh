#!/bin/bash
# =============================================================================
#  Configuración de equipos de USUARIO - Ubuntu Desktop 24.04 LTS
#  Autor original: JMMB ☺☺☺        Versión 2.0 (2026-12-30)
#
#  Uso:
#    sudo ./configurar-equipo-usuario.sh                 Instalación completa
#    sudo ./configurar-equipo-usuario.sh --solo PASO     Repite un solo paso
#    ./configurar-equipo-usuario.sh --lista              Muestra los pasos
#
#  Cada instalador se baja de la web oficial a una carpeta temporal propia y se
#  borra en cuanto termina de instalarse.
# =============================================================================
set -uo pipefail

# ██████  CONFIGURACIÓN GLOBAL  ██████
readonly DOMAIN="corp.atg"
readonly REALM="CORP.ATG"
readonly AD_SERVER_PRIMARY="aIT-OMDC-001.corp.atg"
readonly AD_SERVER_BACKUP="AWS-TI-DC.corp.atg"
readonly CUENTA_LOCAL="aynitech"

readonly GRUPOS_SUDO_BASE=(IT)
readonly GRUPOS_SUDO_AY=(KRIPTOME MARKETING DEV_DEVELOPMENT TandT Tiger
    DATA_SCIENCE ISC_DEVELOPMENT ISC_GERENCIA ISOCIALCUBE)

readonly URL_CHROME="https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
readonly URL_LIBREOFFICE="https://download.documentfoundation.org/libreoffice/stable"
# Se mantiene la 4.3.89 a propósito: la 5.x es un producto con licencia.
readonly URL_MASTERPDF="https://code-industry.net/public/master-pdf-editor-4.3.89_qt5.amd64.deb"
readonly URL_TRUESYNC="https://files-accl.zohopublic.com/public/tslin/download/0cccf643c495386ea31ec748cde6baf9"
readonly URL_1PASSWORD="https://downloads.1password.com/linux/debian/amd64/stable/1password-latest.deb"
readonly URL_NORDLAYER="https://downloads.nordlayer.com/linux/latest/debian/latest/nordlayer_latest_amd64.deb"
readonly URL_INSYNC_KEY="https://apt.insync.io/insynchq.gpg"
readonly HUELLA_INSYNC="AEEB94E9C5A3B54ECFA4A66AA684470CACCAF35C"

# Rama de LibreOffice: vacío = la más nueva; o por ejemplo "26.2"
readonly LIBREOFFICE_RAMA=""

readonly LOG="/var/log/configurar-equipo.log"
readonly HASHES="/var/log/hash_generados.txt"

empresa=""; hostname_final=""; TMP=""
declare -a RESULTADOS=()
FALLOS=0

export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a

# ██████  UTILIDADES  ██████
titulo() { echo -e "\n\033[1;34m==== $* ====\033[0m"; }
info()   { echo -e "\033[0;36m$*\033[0m"; }
ok()     { echo -e "\033[1;32m✔ $*\033[0m"; }
aviso()  { echo -e "\033[1;33m⚠ $*\033[0m"; }
error()  { echo -e "\033[1;31m✘ $*\033[0m" >&2; }

# Solo borra carpetas creadas por este script
limpiar_temporales() {
    [[ "$TMP" == /var/tmp/configurar-equipo.?* && -d "$TMP" ]] && rm -rf -- "${TMP:?}"
}

apt_() {
    apt-get -y -o DPkg::Lock::Timeout=600 \
        -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
}

instalado() { [[ "$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null)" == installed ]]; }

registrar_hash() {
    { echo "[$(date +'%F %T')] $2"; (cd "$(dirname "$1")" && sha256sum "$(basename "$1")"); } >> "$HASHES"
}

# descargar URL NOMBRE -> deja el archivo en $TMP/NOMBRE
descargar() {
    local url="$1" destino="${TMP:?}/${2:?}"
    info "Descargando: $url"
    if ! curl -fL --progress-bar --proto '=https' --proto-redir '=https' \
            --retry 5 --retry-all-errors --retry-delay 5 --connect-timeout 20 \
            --speed-limit 1024 --speed-time 60 -o "$destino" "$url"; then
        error "No se pudo descargar $url"
        return 1
    fi
    registrar_hash "$destino" "$url"
}

# Descarga un .deb oficial, lo instala con sus dependencias y borra el instalador
instalar_deb() {
    local url="$1" archivo="$2" rc=0
    descargar "$url" "$archivo" || return 1
    if ! dpkg-deb --info "$TMP/$archivo" >/dev/null 2>&1; then
        error "Lo descargado no es un .deb válido: $url"
        rc=1
    else
        apt_ install "$TMP/$archivo" || rc=1
    fi
    rm -f -- "${TMP:?}/${archivo:?}"
    return "$rc"
}

preguntar() {   # preguntar "texto" "regex" variable
    local respuesta_
    while true; do
        read -rp "$1" respuesta_ || { error "Entrada cerrada."; exit 1; }
        [[ "$respuesta_" =~ $2 ]] && { printf -v "$3" '%s' "${respuesta_^^}"; return 0; }
        error "Valor no válido."
    done
}

pedir_empresa() {
    [[ -n "$empresa" ]] || preguntar "¿Aynitech (AY) o ZenBusiness (ZB)? [AY/ZB]: " '^([aA][yY]|[zZ][bB])$' empresa
}

usuarios_reales() {   # cuentas locales normales
    getent passwd | awk -F: '$3>=1000 && $3<60000 && $6 ~ /^\/home\// {print $1}'
}

# ██████  DATOS DEL EQUIPO  ██████
paso_nombre() {
    local tipo codigo serie conf=""
    pedir_empresa
    while [[ "$conf" != S ]]; do
        preguntar "¿PC (P) o Laptop (L)? [P/L]: " '^[pPlL]$' tipo
        if [[ "$tipo" == L ]]; then
            serie=$(dmidecode -s system-serial-number 2>/dev/null | grep -v '^#' | tr -cd '[:alnum:]-' | tr '[:lower:]' '[:upper:]')
            if [[ -z "$serie" || "$serie" =~ ^(TOBEFILLED|DEFAULT|SYSTEMSERIAL|NONE|NOTSPECIFIED|0+$) ]]; then
                aviso "La BIOS no tiene un número de serie válido; escríbelo a mano."
                preguntar "Número de serie: " '^[a-zA-Z0-9-]+$' serie
            fi
            hostname_final="${empresa}L-LI-${serie}"
        else
            preguntar "Código de la PC: " '^[a-zA-Z0-9-]+$' codigo
            hostname_final="${empresa}P-LI-${codigo}"
        fi
        (( ${#hostname_final} > 15 )) && aviso "$hostname_final pasa de 15 caracteres: en AD el nombre se recorta a '${hostname_final:0:15}'. Verifica que no exista otro equipo así."
        preguntar "El equipo se llamará $hostname_final ¿De acuerdo? [S/N]: " '^[sSnN]$' conf
    done
    hostnamectl set-hostname "$hostname_final" || return 1
    if grep -q '^127\.0\.1\.1' /etc/hosts; then
        sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t${hostname_final}.${DOMAIN} ${hostname_final}/" /etc/hosts
    else
        printf '127.0.1.1\t%s.%s %s\n' "$hostname_final" "$DOMAIN" "$hostname_final" >> /etc/hosts
    fi
}

# ██████  LIMPIEZA DE LO QUE DEJÓ LA VERSIÓN 1  ██████
paso_limpieza_v1() {
    local f
    # Binarios que quedaron con setuid root: cualquier usuario podía volverse root
    for f in /usr/sbin/openvpn /usr/bin/nordlayer; do
        [[ -u "$f" ]] && { chmod u-s "$f" && ok "Quitado setuid de $f"; }
    done
    if [[ -e /usr/local/lib/limpiar_cache_helper ]]; then
        chattr -i /usr/local/lib/limpiar_cache_helper 2>/dev/null
        rm -f /usr/local/lib/limpiar_cache_helper
    fi
    # Repositorio antiguo de NordLayer: su clave caducó (2026-07-07) y rompe "apt update"
    if dpkg -s nordlayer-latest &>/dev/null; then dpkg --purge nordlayer-latest; fi
    # Enganches PAM antiguos (no llegaban a funcionar)
    sed -i -e '\#pam_exec\.so /usr/local/bin/zohodrive_firstlogin\.sh#d' \
           -e '\#pam_exec\.so /usr/local/bin/limpiar_cache_firstlogin\.sh#d' \
           -e '\#^session required pam_mkhomedir\.so skel=/etc/skel/ umask=077$#d' /etc/pam.d/common-session
    rm -f /usr/local/bin/zohodrive_firstlogin.sh /usr/local/bin/limpiar_cache_firstlogin.sh
    rm -f /etc/skel/Escritorio/Zoho_Drive.sh /etc/skel/Desktop/Zoho_Drive.sh
    rm -f /etc/skel/Escritorio/Limpiar_Memoria_RAM /etc/skel/Desktop/Limpiar_Memoria_RAM
    return 0
}

# ██████  SISTEMA BASE  ██████
paso_base() {
    dpkg --configure -a
    apt_ update || aviso "Algún repositorio no respondió bien (ver arriba); se continúa."
    apt_ --fix-broken install || return 1
    apt_ full-upgrade || return 1
    apt_ install curl ca-certificates gnupg wget openssh-server dmidecode \
        realmd sssd sssd-tools libnss-sss libpam-sss libnss-mdns adcli krb5-user \
        samba-common-bin packagekit dnsutils xdg-utils zenity libnotify-bin gnome-screenshot \
        gnome-online-accounts evolution-data-server ubuntu-drivers-common || return 1
    # Ocultar la cuenta local en la pantalla de inicio de sesión
    local f="/var/lib/AccountsService/users/$CUENTA_LOCAL"
    if id "$CUENTA_LOCAL" &>/dev/null; then
        mkdir -p "$(dirname "$f")"
        if grep -q '^SystemAccount=' "$f" 2>/dev/null; then
            sed -i 's/^SystemAccount=.*/SystemAccount=true/' "$f"
        elif grep -q '^\[User\]' "$f" 2>/dev/null; then
            sed -i '/^\[User\]/a SystemAccount=true' "$f"
        else
            printf '[User]\nSystemAccount=true\n' >> "$f"
        fi
    fi
}

# ██████  RETIRAR WAZUH Y CROWDSTRIKE FALCON  ██████
paso_retirar_agentes() {
    local rc=0 token
    if instalado wazuh-manager; then
        aviso "Este equipo es un SERVIDOR Wazuh (wazuh-manager): no se toca."
    else
        if dpkg -s wazuh-agent &>/dev/null; then
            info "Desinstalando Wazuh..."
            systemctl disable --now wazuh-agent 2>/dev/null
            apt_ purge wazuh-agent || rc=1
        fi
        if ! instalado wazuh-agent; then
            [[ -d /var/ossec ]] && rm -rf /var/ossec
            rm -f /etc/apt/sources.list.d/wazuh.list /usr/share/keyrings/wazuh.gpg
            ok "Wazuh no está en el equipo"
        fi
    fi

    if dpkg -s falcon-sensor &>/dev/null; then
        info "Desinstalando CrowdStrike Falcon Sensor..."
        if ! apt_ purge falcon-sensor; then
            aviso "Falcon no se dejó desinstalar: puede tener protección contra desinstalación."
            echo "Consigue el token de mantenimiento de este equipo en la consola de CrowdStrike."
            read -rsp "Token de mantenimiento (Enter para omitir): " token; echo
            if [[ -n "$token" ]]; then
                /opt/CrowdStrike/falconctl -s -f --maintenance-token="$token" && apt_ purge falcon-sensor
            fi
            unset token
        fi
    fi
    if instalado falcon-sensor; then
        error "Falcon Sensor sigue instalado."
        rc=1
    else
        ok "Falcon Sensor no está en el equipo"
    fi
    return "$rc"
}

# ██████  NAVEGADOR Y SLACK  ██████
paso_chrome() { instalar_deb "$URL_CHROME" chrome.deb; }

paso_snaps() {
    snap refresh snap-store || aviso "No se pudo actualizar snap-store (pasa si está abierto)."
    snap list slack &>/dev/null || snap install slack
}

# ██████  LIBREOFFICE  ██████
version_libreoffice() {
    curl -fsSL "$URL_LIBREOFFICE/" | grep -oE 'href="[0-9]+\.[0-9]+\.[0-9]+/"' | grep -oE '[0-9.]+[0-9]' \
        | awk -v r="$LIBREOFFICE_RAMA" 'r=="" || index($0, r ".")==1' | sort -V | tail -1
}

paso_libreoffice() {
    local version rama base f esperado viejos
    version=$(version_libreoffice)
    [[ -n "$version" ]] || { error "No se pudo averiguar la versión de LibreOffice"; return 1; }
    rama="${version%.*}"
    if [[ "$(dpkg-query -W -f='${Version}' "libreoffice${rama}" 2>/dev/null)" == "$version"* ]]; then
        info "LibreOffice $version ya está instalado."; return 0
    fi
    info "Instalando LibreOffice $version (con español)"
    base="$URL_LIBREOFFICE/$version/deb/x86_64"
    mkdir -p "$TMP/lo"
    for f in "LibreOffice_${version}_Linux_x86-64_deb" \
             "LibreOffice_${version}_Linux_x86-64_deb_langpack_es" \
             "LibreOffice_${version}_Linux_x86-64_deb_helppack_es"; do
        descargar "$base/$f.tar.gz" "lo/$f.tar.gz" || return 1
        esperado=$(curl -fsSL "$base/$f.tar.gz.sha256" | awk '{print $1; exit}')
        if [[ -z "$esperado" || "$(sha256sum "$TMP/lo/$f.tar.gz" | cut -d' ' -f1)" != "$esperado" ]]; then
            error "La suma SHA-256 de $f no coincide con la oficial"; return 1
        fi
        tar -xzf "$TMP/lo/$f.tar.gz" -C "$TMP/lo" || return 1
    done
    # libnss3 y compañía: el paquete oficial las necesita pero no las declara
    apt_ install libgtk-3-0t64 libnss3 libxinerama1 libcups2t64 libxrandr2 libsm6 libx11-xcb1 "$TMP"/lo/*/DEBS/*.deb || return 1
    rm -rf -- "${TMP:?}/lo"
    # Quitar ramas anteriores bajadas de la web (p. ej. 25.2)
    mapfile -t viejos < <(dpkg-query -W -f='${Package}\n' 'libreoffice[0-9]*' 'libobasis[0-9]*' 2>/dev/null \
        | grep -vE "^(libreoffice|libobasis)${rama//./\\.}(-|\$)")
    (( ${#viejos[@]} == 0 )) || apt_ purge "${viejos[@]}"
}

paso_masterpdf() { instalar_deb "$URL_MASTERPDF" masterpdf.deb; }

# ██████  DOMINIO  ██████
paso_dominio() {
    local usuario clave i unido=0
    if grep -qix "$DOMAIN" <<<"$(realm list --name-only 2>/dev/null)"; then
        ok "El equipo ya está unido a $DOMAIN"
    else
        if [[ -z "$(realm discover --name-only "$DOMAIN" 2>/dev/null)" ]]; then
            error "No se encuentra $DOMAIN. Revisa que la red/VPN y el DNS sean los de la empresa."
            return 1
        fi
        read -rp "Usuario de AD con permiso para unir equipos: " usuario
        for i in 1 2 3; do
            read -rsp "Contraseña de $usuario (intento $i de 3): " clave; echo
            if printf '%s\n' "$clave" | realm join --membership-software=adcli -U "$usuario" "$DOMAIN"; then
                unido=1; break
            fi
            error "No se pudo unir al dominio."
        done
        unset clave
        (( unido )) || return 1
        ok "Unido a $DOMAIN"
    fi

    [[ -f /etc/sssd/sssd.conf ]] && cp -p /etc/sssd/sssd.conf "/etc/sssd/sssd.conf.bak_$(date +%Y%m%d%H%M%S)"
    escribir_sssd || return 1
    sssctl config-check || { error "sssd.conf tiene errores"; return 1; }
    pam-auth-update --enable mkhomedir || return 1
    systemctl enable sssd
    systemctl restart sssd || return 1
    info "Prueba con: id usuarioAD"
}

escribir_sssd() {
    mkdir -p /etc/sssd
    ( umask 077; cat > /etc/sssd/sssd.conf <<EOF
[sssd]
domains = ${DOMAIN}
config_file_version = 2
services = nss, pam

[domain/${DOMAIN}]
ad_domain = ${DOMAIN}
krb5_realm = ${REALM}
id_provider = ad
auth_provider = ad
access_provider = ad
chpass_provider = ad
ldap_id_mapping = True

# Servidores AD (primario y respaldo)
ad_server = ${AD_SERVER_PRIMARY}
ad_backup_server = ${AD_SERVER_BACKUP}

# Permite iniciar sesión sin conexión (laptops)
cache_credentials = True

fallback_homedir = /home/%u
use_fully_qualified_names = False
default_shell = /bin/bash
EOF
    ) && chmod 600 /etc/sssd/sssd.conf
}

# ██████  SUDO  ██████
paso_sudo() {
    local g f="$TMP/ad_sudoers" grupos=("${GRUPOS_SUDO_BASE[@]}")
    pedir_empresa
    [[ "$empresa" == AY ]] && grupos+=("${GRUPOS_SUDO_AY[@]}")
    echo "# Generado por configurar-equipo-usuario.sh" > "$f"
    for g in "${grupos[@]}"; do echo "%${g} ALL=(ALL:ALL) ALL" >> "$f"; done
    # Se valida ANTES de instalarlo: un sudoers roto deja el equipo sin sudo
    visudo -cf "$f" || return 1
    install -o root -g root -m 440 "$f" /etc/sudoers.d/ad_sudoers
}

# ██████  AYNITECH  ██████
paso_openvpn() {
    # NetworkManager permite al usuario conectar la VPN sin ser root
    apt_ install openvpn network-manager-openvpn-gnome || return 1
    info "Importar perfil: Configuración > Red > VPN > + > Importar desde archivo (.ovpn)"
}

paso_truesync() {
    local dir=/opt/ZohoWorkDriveTS
    mkdir -p "$TMP/ts"
    descargar "$URL_TRUESYNC" ts/truesync.tar.gz || return 1
    tar -xzf "$TMP/ts/truesync.tar.gz" -C "$TMP/ts" --no-same-owner || return 1
    [[ -f "$TMP/ts/ZohoWorkDriveTS/installer" ]] || { error "Paquete de TrueSync inesperado"; return 1; }
    # Zoho lo instala por usuario y sin root: el instalador queda disponible para todos
    install -d -m 755 "$dir"
    install -m 755 "$TMP/ts/ZohoWorkDriveTS/installer" "$dir/installer" || return 1
    rm -rf -- "${TMP:?}/ts"

    cat > /usr/local/bin/instalar-truesync <<'EOF'
#!/bin/bash
# Lanza el instalador oficial de Zoho WorkDrive TrueSync para el usuario actual
marca="${XDG_CONFIG_HOME:-$HOME/.config}/truesync-ofrecido"
[ "$(id -u)" -ge 1000 ] || exit 0
if [ "$1" = "--primer-inicio" ]; then
    [ -e "$marca" ] && exit 0
    mkdir -p "$(dirname "$marca")" && touch "$marca"
    zenity --question --title="Zoho WorkDrive" --width=380 \
        --text="¿Instalar Zoho WorkDrive TrueSync en tu cuenta?\n\nTambién puedes hacerlo después desde el menú de aplicaciones." || exit 0
fi
cd /opt/ZohoWorkDriveTS && exec ./installer
EOF
    chmod 755 /usr/local/bin/instalar-truesync
    cat > /usr/share/applications/instalar-truesync.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Instalar Zoho WorkDrive TrueSync
Comment=Instala Zoho WorkDrive en tu cuenta
Exec=/usr/local/bin/instalar-truesync
Icon=folder-remote
Categories=Network;
EOF
    cat > /etc/xdg/autostart/instalar-truesync.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Zoho WorkDrive TrueSync (primer inicio)
Exec=/usr/local/bin/instalar-truesync --primer-inicio
NoDisplay=true
EOF
    [[ -d /opt/ZohoWorkDrive ]] && aviso "Sigue instalado el WorkDrive Sync antiguo: desinstálalo cuando cada usuario haya pasado a TrueSync."
    return 0
}

# ██████  ZENBUSINESS  ██████
paso_1password() {
    snap list 1password &>/dev/null && aviso "Ya existe 1Password como snap. Cuando compruebes la versión nueva, quítalo con: snap remove 1password"
    instalar_deb "$URL_1PASSWORD" 1password.deb
}

paso_insync() {
    local llavero=/etc/apt/trusted.gpg.d/insynchq.gpg codename
    codename=$(. /etc/os-release && echo "$VERSION_CODENAME")
    descargar "$URL_INSYNC_KEY" insync.asc || return 1
    if ! grep -q "^fpr:.*:${HUELLA_INSYNC}:" <<<"$(gpg --batch --show-keys --with-colons "$TMP/insync.asc" 2>/dev/null)"; then
        error "La clave de Insync no es la oficial"; return 1
    fi
    gpg --batch --yes --dearmor -o "$llavero" "$TMP/insync.asc" && chmod 644 "$llavero" || return 1
    echo "deb [signed-by=$llavero] http://apt.insync.io/ubuntu $codename non-free contrib" > /etc/apt/sources.list.d/insync.list
    apt_ update && apt_ install insync
}

paso_nordlayer() {
    instalar_deb "$URL_NORDLAYER" nordlayer.deb || return 1
    if instalado nordlayer-tray; then apt_ purge nordlayer-tray; fi
    getent group nordlayer >/dev/null || { error "No existe el grupo nordlayer"; return 1; }
    # Da acceso por grupo (también a usuarios de AD) en lugar de setuid root
    cat > /usr/local/sbin/nordlayer-grupo <<'EOF'
#!/bin/bash
[ "$PAM_TYPE" = "open_session" ] || exit 0
uid=$(id -u "$PAM_USER" 2>/dev/null) || exit 0
[ "$uid" -ge 1000 ] && [ "$uid" -ne 65534 ] || exit 0
id -nG "$PAM_USER" | tr ' ' '\n' | grep -qx nordlayer || gpasswd -a "$PAM_USER" nordlayer >/dev/null
exit 0
EOF
    chmod 755 /usr/local/sbin/nordlayer-grupo
    grep -q 'nordlayer-grupo' /etc/pam.d/common-session ||
        echo 'session optional pam_exec.so quiet /usr/local/sbin/nordlayer-grupo' >> /etc/pam.d/common-session
    local u
    while read -r u; do gpasswd -a "$u" nordlayer >/dev/null; done < <(usuarios_reales)
    info "El acceso a NordLayer se activa al cerrar sesión y volver a entrar."
}

paso_limpiadores() {
    # --- RAM: la parte con privilegios es un script fijo, sin argumentos, vía sudo ---
    cat > /usr/local/sbin/liberar-cache-ram <<'EOF'
#!/bin/bash
sync
echo 3 > /proc/sys/vm/drop_caches || exit 1
logger -t LimpiadorRAM "Caché liberada por ${SUDO_USER:-root}"
exit 0
EOF
    chmod 755 /usr/local/sbin/liberar-cache-ram
    echo 'ALL ALL=(root) NOPASSWD: /usr/local/sbin/liberar-cache-ram ""' > "$TMP/limpiar_ram"
    visudo -cf "$TMP/limpiar_ram" || return 1
    install -o root -g root -m 440 "$TMP/limpiar_ram" /etc/sudoers.d/limpiar_ram

    cat > /usr/local/bin/limpiar_Cache_Ram.sh <<'EOF'
#!/bin/bash
if sudo -n /usr/local/sbin/liberar-cache-ram; then m="Memoria caché liberada"; else m="No se pudo liberar la memoria"; fi
notify-send "Limpiar RAM" "$m" 2>/dev/null || echo "$m"
EOF
    # --- Chrome: solo borra la caché; no toca contraseñas, historial ni marcadores ---
    cat > /usr/local/bin/limpiar-cache-chrome <<'EOF'
#!/bin/bash
if pgrep -u "$(id -u)" -x chrome >/dev/null; then
    zenity --info --title="Limpiar Chrome" --text="Cierra Chrome y vuelve a intentarlo." 2>/dev/null || echo "Cierra Chrome y vuelve a intentarlo."
    exit 1
fi
rm -rf -- "${HOME:?}/.cache/google-chrome"
notify-send "Limpiar Chrome" "Caché de Chrome borrada" 2>/dev/null || echo "Caché de Chrome borrada"
EOF
    chmod 755 /usr/local/bin/limpiar_Cache_Ram.sh /usr/local/bin/limpiar-cache-chrome
    acceso_menu "Limpiar memoria RAM" /usr/local/bin/limpiar_Cache_Ram.sh limpiar-ram
    acceso_menu "Limpiar caché de Chrome" /usr/local/bin/limpiar-cache-chrome limpiar-chrome
}

acceso_menu() {   # nombre, ejecutable, archivo
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=edit-clear-all\nCategories=Utility;\n' \
        "$1" "$2" > "/usr/share/applications/$3.desktop"
}

# ██████  CIERRE  ██████
paso_drivers() { ubuntu-drivers install; }

paso_xorg() {   # Desactiva Wayland, igual que la versión 1
    local f=/etc/gdm3/custom.conf
    [[ -f "$f" ]] || { error "No existe $f"; return 1; }
    grep -q '^WaylandEnable=false' "$f" && return 0
    cp -p "$f" "$f.bak_$(date +%Y%m%d%H%M%S)" || return 1
    if grep -q '^#* *WaylandEnable=' "$f"; then
        sed -i 's/^#* *WaylandEnable=.*/WaylandEnable=false/' "$f"
    else
        sed -i '/^\[daemon\]/a WaylandEnable=false' "$f"
    fi
    grep -q '^WaylandEnable=false' "$f"
}

paso_final() { apt_ --fix-broken install && apt_ full-upgrade && apt_ autoremove && apt_ clean; }

# ██████  MOTOR  ██████
readonly PASOS_COMUNES=(nombre limpieza_v1 base retirar_agentes chrome snaps
    libreoffice masterpdf dominio sudo)
readonly PASOS_AY=(openvpn truesync)
readonly PASOS_ZB=(1password insync nordlayer limpiadores)
readonly PASOS_FIN=(drivers xorg final)

ejecutar() {
    titulo "${1//_/ }"
    if "paso_$1"; then
        ok "$1"; RESULTADOS+=("OK     $1")
    else
        error "$1 falló; se continúa con lo demás"; RESULTADOS+=("FALLÓ  $1"); FALLOS=$((FALLOS+1))
    fi
}

main() {
    local solo="" p r
    case "${1:-}" in
        --lista) printf '%s\n' "${PASOS_COMUNES[@]}" "${PASOS_AY[@]}" "${PASOS_ZB[@]}" "${PASOS_FIN[@]}"; exit 0 ;;
        --solo)  solo="${2:-}"
                 declare -F "paso_$solo" >/dev/null || { error "Paso desconocido: '$solo'. Usa --lista"; exit 1; } ;;
        "") ;;
        *) error "Opción desconocida: $1"; exit 1 ;;
    esac
    (( EUID == 0 )) || { error "Ejecuta como root: sudo $0"; exit 1; }
    [[ "$(dpkg --print-architecture)" == amd64 ]] || { error "Solo para equipos de 64 bits (amd64)"; exit 1; }
    ( . /etc/os-release; [[ "$ID $VERSION_ID" == "ubuntu 24.04" ]] ) || aviso "Este script está pensado para Ubuntu 24.04."

    touch "$LOG" "$HASHES"; chown root:adm "$LOG" "$HASHES"; chmod 640 "$LOG" "$HASHES"
    exec > >(tee -a "$LOG") 2>&1
    # /var/tmp y no /tmp: /tmp puede ser pequeño. 755 para que apt pueda leer los .deb
    TMP=$(mktemp -d /var/tmp/configurar-equipo.XXXXXX) || exit 1
    chmod 755 "$TMP"
    trap limpiar_temporales EXIT
    trap 'exit 130' INT TERM
    echo "Inicio: $(date)"

    if [[ -n "$solo" ]]; then
        command -v curl >/dev/null || { apt_ update; apt_ install curl ca-certificates; }
        ejecutar "$solo"
    else
        (( $(df --output=avail -BG /var/tmp | tail -1 | tr -dc 0-9) >= 15 )) || { error "Se necesitan 15 GB libres"; exit 1; }
        pedir_empresa
        for p in "${PASOS_COMUNES[@]}"; do ejecutar "$p"; done
        if [[ "$empresa" == AY ]]; then
            for p in "${PASOS_AY[@]}"; do ejecutar "$p"; done
        else
            for p in "${PASOS_ZB[@]}"; do ejecutar "$p"; done
        fi
        for p in "${PASOS_FIN[@]}"; do ejecutar "$p"; done
    fi

    titulo "RESUMEN"
    printf '  %s\n' "${RESULTADOS[@]}"
    (( FALLOS )) && aviso "Para repetir un paso: sudo $0 --solo PASO"
    echo "Registro: $LOG"
    [[ -n "$solo" ]] && exit $(( FALLOS > 0 ))
    preguntar "¿Reiniciar ahora? [S/N]: " '^[sSnN]$' r
    [[ "$r" == S ]] && shutdown -r now
    exit $(( FALLOS > 0 ))
}

# Permite cargar las funciones para pruebas sin ejecutar nada
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
