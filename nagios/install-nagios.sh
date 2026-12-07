#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
# Nagios 4 Automated Installation & Configuration Script for BBMS
# Compatible with Ubuntu 20.04, 22.04, 24.04 LTS
# ══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

NAGIOS_VER="4.4.14"
PLUGINS_VER="2.4.6"
NAGIOS_USER="nagios"
NAGIOS_GROUP="nagios"
NAGCMD_GROUP="nagcmd"
NAGIOS_ADMIN_USER="nagiosadmin"
NAGIOS_ADMIN_PASS="${1:-AdminBBMS@2026}"
APACHE_PORT="8080"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="/var/log/bbms-nagios-install.log"

: > "$LOG_FILE"
on_error() {
    local rc=$?
    local line=${1:-unknown}
    echo "❌ Nagios installation failed at line ${line} (exit ${rc}). Last 50 log lines:" >&2
    tail -n 50 "$LOG_FILE" >&2 || true
    exit "$rc"
}
trap 'on_error $LINENO' ERR

echo "=========================================================================="
echo " Starting Nagios 4 Core and Plugins Installation for BBMS"
echo "=========================================================================="

if [ "$EUID" -ne 0 ]; then
    echo "❌ Error: This script must be run as root (use sudo ./install-nagios.sh)" >&2
    exit 1
fi

echo "[1/8] Installing build dependencies, Apache2, and PHP..."
apt-get update -y >> "$LOG_FILE" 2>&1
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    autoconf \
    gcc \
    libc6 \
    make \
    apache2 \
    apache2-utils \
    php \
    libapache2-mod-php \
    libgd-dev \
    libssl-dev \
    bc \
    gawk \
    dc \
    build-essential \
    snmp \
    libnet-snmp-perl \
    gettext \
    unzip \
    curl \
    jq \
    netcat-openbsd \
    net-tools >> "$LOG_FILE" 2>&1

echo "[2/8] Creating Nagios users and group permissions..."
if ! id -u "$NAGIOS_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash "$NAGIOS_USER"
fi

if ! getent group "$NAGCMD_GROUP" >/dev/null 2>&1; then
    groupadd "$NAGCMD_GROUP"
fi

usermod -a -G "$NAGCMD_GROUP" "$NAGIOS_USER"
usermod -a -G "$NAGCMD_GROUP" www-data
if getent group docker >/dev/null 2>&1; then
    usermod -a -G docker "$NAGIOS_USER" || true
fi

BUILD_DIR="/tmp/nagios-build"

if [ ! -x /usr/local/nagios/bin/nagios ]; then
    echo "[3/8] Downloading and compiling Nagios Core ${NAGIOS_VER}..."
    rm -rf "$BUILD_DIR"
    mkdir -p "$BUILD_DIR"
    cd "$BUILD_DIR"

    curl -fsSL "https://github.com/NagiosEnterprises/nagioscore/releases/download/nagios-${NAGIOS_VER}/nagios-${NAGIOS_VER}.tar.gz" -o nagios.tar.gz >> "$LOG_FILE" 2>&1
    tar -xzf nagios.tar.gz
    cd "nagios-${NAGIOS_VER}"

    ./configure --with-httpd-conf=/etc/apache2/sites-enabled --with-command-group="$NAGCMD_GROUP" >> "$LOG_FILE" 2>&1
    make -j"$(nproc)" all >> "$LOG_FILE" 2>&1
    make install-groups-users >> "$LOG_FILE" 2>&1
    make install >> "$LOG_FILE" 2>&1
    make install-daemoninit >> "$LOG_FILE" 2>&1
    make install-commandmode >> "$LOG_FILE" 2>&1
    make install-config >> "$LOG_FILE" 2>&1
    make install-webconf >> "$LOG_FILE" 2>&1
else
    echo "[3/8] Nagios Core already compiled — skipping source build."
fi

echo "[4/8] Configuring Apache2 for Nagios on dedicated Port ${APACHE_PORT}..."
if ! grep -q "Listen ${APACHE_PORT}" /etc/apache2/ports.conf; then
    echo "Listen ${APACHE_PORT}" >> /etc/apache2/ports.conf
fi
sed -i "s/^Listen 80$/# Listen 80/" /etc/apache2/ports.conf || true

if [ -f /etc/apache2/sites-enabled/nagios.conf ]; then
    sed -i "s/<VirtualHost \*:80>/<VirtualHost \*:${APACHE_PORT}>/g" /etc/apache2/sites-enabled/nagios.conf || true
fi
a2dissite 000-default >/dev/null 2>&1 || true

a2enmod rewrite cgi >> "$LOG_FILE" 2>&1 || a2enmod rewrite cgid >> "$LOG_FILE" 2>&1
htpasswd -b -c /usr/local/nagios/etc/htpasswd.users "$NAGIOS_ADMIN_USER" "$NAGIOS_ADMIN_PASS" >> "$LOG_FILE" 2>&1
chown www-data:www-data /usr/local/nagios/etc/htpasswd.users
apache2ctl configtest >> "$LOG_FILE" 2>&1

if [ ! -x /usr/local/nagios/libexec/check_http ]; then
    echo "[5/8] Downloading and compiling official Nagios Plugins ${PLUGINS_VER}..."
    mkdir -p "$BUILD_DIR"
    cd "$BUILD_DIR"
    curl -fsSL "https://github.com/nagios-plugins/nagios-plugins/releases/download/release-${PLUGINS_VER}/nagios-plugins-${PLUGINS_VER}.tar.gz" -o plugins.tar.gz >> "$LOG_FILE" 2>&1
    tar -xzf plugins.tar.gz
    cd "nagios-plugins-${PLUGINS_VER}"

    ./configure --with-nagios-user="$NAGIOS_USER" --with-nagios-group="$NAGIOS_GROUP" --with-openssl >> "$LOG_FILE" 2>&1
    make -j"$(nproc)" >> "$LOG_FILE" 2>&1
    make install >> "$LOG_FILE" 2>&1
else
    echo "[5/8] Nagios Plugins already installed — skipping build."
fi

echo "[6/8] Deploying BBMS object definitions and custom check plugins..."
mkdir -p /usr/local/nagios/etc/objects/bbms /usr/local/nagios/var/spool/checkresults /usr/local/nagios/var/archives
cp "$SCRIPT_DIR"/objects/*.cfg /usr/local/nagios/etc/objects/bbms/
chown -R nagios:nagios /usr/local/nagios/etc/objects/bbms /usr/local/nagios/var/spool/checkresults /usr/local/nagios/var/archives

cp "$SCRIPT_DIR"/plugins/*.sh /usr/local/nagios/libexec/
chmod +x /usr/local/nagios/libexec/*.sh
chown nagios:nagios /usr/local/nagios/libexec/*.sh

if [ -f "$SCRIPT_DIR/nagios.cfg" ]; then
    cp "$SCRIPT_DIR/nagios.cfg" /usr/local/nagios/etc/nagios.cfg
    chown nagios:nagios /usr/local/nagios/etc/nagios.cfg
fi

echo "[7/8] Validating Nagios configuration..."
/usr/local/nagios/bin/nagios -v /usr/local/nagios/etc/nagios.cfg

echo "[8/8] Starting and enabling Apache2 and Nagios services..."
systemctl daemon-reload
systemctl restart apache2
systemctl restart nagios
systemctl enable apache2 >> "$LOG_FILE" 2>&1
systemctl enable nagios >> "$LOG_FILE" 2>&1

PUBLIC_IP=$(curl -fsS --max-time 3 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')

echo "=========================================================================="
echo " 🎉 Nagios 4 Monitoring Setup Complete for BBMS!"
echo "=========================================================================="
echo " Dashboard URL : http://${PUBLIC_IP}:${APACHE_PORT}/nagios"
echo " Username      : ${NAGIOS_ADMIN_USER}"
echo " Password      : ${NAGIOS_ADMIN_PASS}"
echo " Configuration : /usr/local/nagios/etc/nagios.cfg"
echo " BBMS Objects  : /usr/local/nagios/etc/objects/bbms/"
echo " Custom Plugins: /usr/local/nagios/libexec/"
echo " Verify Command: /usr/local/nagios/bin/nagios -v /usr/local/nagios/etc/nagios.cfg"
echo "=========================================================================="
