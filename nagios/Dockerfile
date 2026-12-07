FROM jasonrivers/nagios:latest

# Install CLI utilities used by BBMS custom Nagios plugins
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    jq \
    netcat-openbsd \
    && rm -rf /var/lib/apt/lists/*

# Install custom BBMS Nagios check plugins
COPY plugins/*.sh /opt/Custom-Nagios-Plugins/
RUN chmod +x /opt/Custom-Nagios-Plugins/*.sh

# Install BBMS Nagios object definitions (hosts, services, commands, contacts)
COPY docker/conf.d/*.cfg /opt/nagios/etc/conf.d/

# Ensure Nagios Core loads /opt/nagios/etc/conf.d
RUN grep -qE '^cfg_dir=/opt/nagios/etc/conf\.d$' /opt/nagios/etc/nagios.cfg \
    || echo 'cfg_dir=/opt/nagios/etc/conf.d' >> /opt/nagios/etc/nagios.cfg

# Validate Nagios configuration syntax at image build time
RUN /opt/nagios/bin/nagios -v /opt/nagios/etc/nagios.cfg

