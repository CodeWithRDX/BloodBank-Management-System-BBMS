#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
# Nagios 4 Automated Installation & Configuration Script for BBMS (Ubuntu APT)
# Uses official Ubuntu `nagios4` & `monitoring-plugins` packages on Port 8080
# ══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

NAGIOS_USER="nagios"
NAGIOS_GROUP="nagios"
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
echo " Starting Nagios 4 (Ubuntu APT) Installation & Setup for BBMS"
echo "=========================================================================="

if [ "$EUID" -ne 0 ]; then
    echo "❌ Error: This script must be run as root (use sudo ./install-nagios.sh)" >&2
    exit 1
fi

echo "[1/6] Cleaning up any legacy source/container Nagios services..."
systemctl stop nagios >/dev/null 2>&1 || true
systemctl disable nagios >/dev/null 2>&1 || true
rm -f /etc/apache2/sites-enabled/nagios.conf
if command -v docker >/dev/null 2>&1; then
    docker rm -f bbms-nagios >/dev/null 2>&1 || true
fi

echo "[2/6] Installing nagios4, monitoring-plugins, and Apache2 via APT..."
apt-get update -y >> "$LOG_FILE" 2>&1
echo "postfix postfix/main_mailer_type string No configuration" | debconf-set-selections || true
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    nagios4 \
    nagios4-cgi \
    monitoring-plugins \
    apache2 \
    apache2-utils \
    php \
    libapache2-mod-php \
    curl \
    jq \
    netcat-openbsd >> "$LOG_FILE" 2>&1

echo "[3/6] Configuring nagios user permissions (docker group access)..."
if getent group docker >/dev/null 2>&1; then
    usermod -a -G docker "$NAGIOS_USER" || true
fi

echo "[4/6] Deploying BBMS Nagios object configs & custom plugins..."
mkdir -p /etc/nagios4/bbms
cp "$SCRIPT_DIR"/objects/*.cfg /etc/nagios4/bbms/
chown -R "$NAGIOS_USER:$NAGIOS_GROUP" /etc/nagios4/bbms

cp "$SCRIPT_DIR"/plugins/*.sh /usr/lib/nagios/plugins/
chmod +x /usr/lib/nagios/plugins/*.sh
chown "$NAGIOS_USER:$NAGIOS_GROUP" /usr/lib/nagios/plugins/*.sh

# Enable BBMS object directory in Ubuntu's /etc/nagios4/nagios.cfg
if ! grep -qE '^cfg_dir=/etc/nagios4/bbms$' /etc/nagios4/nagios.cfg; then
    echo "cfg_dir=/etc/nagios4/bbms" >> /etc/nagios4/nagios.cfg
fi

echo "[5/6] Configuring Apache2 on Port ${APACHE_PORT} with Basic Auth..."
if ! grep -q "Listen ${APACHE_PORT}" /etc/apache2/ports.conf; then
    echo "Listen ${APACHE_PORT}" >> /etc/apache2/ports.conf
fi
sed -i "s/^Listen 80$/# Listen 80/" /etc/apache2/ports.conf || true

a2dissite 000-default >/dev/null 2>&1 || true
a2enmod rewrite cgi >> "$LOG_FILE" 2>&1 || a2enmod rewrite cgid >> "$LOG_FILE" 2>&1

htpasswd -b -c /etc/nagios4/htpasswd.users "$NAGIOS_ADMIN_USER" "$NAGIOS_ADMIN_PASS" >> "$LOG_FILE" 2>&1
chown root:www-data /etc/nagios4/htpasswd.users
chmod 640 /etc/nagios4/htpasswd.users

cat <<EOF > /etc/nagios4/apache2.conf
# BBMS Nagios 4 Apache2 Configuration (Port ${APACHE_PORT})
ScriptAlias /cgi-bin/nagios4 /usr/lib/cgi-bin/nagios4
ScriptAlias /nagios4/cgi-bin /usr/lib/cgi-bin/nagios4
Alias /nagios4/stylesheets /etc/nagios4/stylesheets
Alias /nagios4 /usr/share/nagios4/htdocs

RedirectMatch ^/nagios$ /nagios4/
RedirectMatch ^/nagios/(.*)$ /nagios4/\$1

<DirectoryMatch (/usr/share/nagios4/htdocs|/usr/lib/cgi-bin/nagios4|/etc/nagios4/stylesheets)>
    Options FollowSymLinks
    DirectoryIndex index.php index.html
    AllowOverride AuthConfig
    AuthName "Nagios4 BBMS Monitoring"
    AuthType Basic
    AuthUserFile /etc/nagios4/htpasswd.users
    Require valid-user
</DirectoryMatch>
EOF

cat <<EOF > /etc/apache2/sites-available/nagios4-bbms.conf
<VirtualHost *:${APACHE_PORT}>
    ServerAdmin webmaster@localhost
    DocumentRoot /usr/share/nagios4/htdocs
    Include /etc/nagios4/apache2.conf
    ErrorLog \${APACHE_LOG_DIR}/nagios4-error.log
    CustomLog \${APACHE_LOG_DIR}/nagios4-access.log combined
</VirtualHost>
EOF

a2disconf nagios4-cgi >/dev/null 2>&1 || true
a2ensite nagios4-bbms >> "$LOG_FILE" 2>&1
apache2ctl configtest >> "$LOG_FILE" 2>&1

echo "[6/6] Validating Nagios4 config and restarting services..."
nagios4 -v /etc/nagios4/nagios.cfg

systemctl daemon-reload
systemctl restart apache2
systemctl restart nagios4
systemctl enable apache2 >> "$LOG_FILE" 2>&1
systemctl enable nagios4 >> "$LOG_FILE" 2>&1

PUBLIC_IP=$(curl -fsS --max-time 3 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')

echo "=========================================================================="
echo " 🎉 Nagios 4 Monitoring Setup Complete for BBMS!"
echo "=========================================================================="
echo " Dashboard URL : http://${PUBLIC_IP}:${APACHE_PORT}/nagios4"
echo " Username      : ${NAGIOS_ADMIN_USER}"
echo " Password      : ${NAGIOS_ADMIN_PASS}"
echo " Configuration : /etc/nagios4/nagios.cfg"
echo " BBMS Objects  : /etc/nagios4/bbms/"
echo " Custom Plugins: /usr/lib/nagios/plugins/"
echo " Verify Command: nagios4 -v /etc/nagios4/nagios.cfg"
echo "=========================================================================="
