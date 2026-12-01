ARG BASE_IMAGE=ghcr.io/schartrand77/arch-int-vpn:dev
FROM ${BASE_IMAGE}
LABEL org.opencontainers.image.authors="schartrand77; original work by binhex"
LABEL org.opencontainers.image.source="https://github.com/schartrand77/arch-qbittorrentvpn"

# app name from buildx arg
ARG APPNAME=qbittorrentvpn

# release tag name from buildx arg
ARG RELEASETAG=dev

# arch from buildx --platform, e.g. amd64
ARG TARGETARCH

# additional files
##################

# add supervisor conf file for app
ADD build/*.conf /etc/supervisor/conf.d/

# add bash scripts to install app
ADD build/root/*.sh /root/

# add run bash scripts
ADD run/nobody/*.sh /home/nobody/

# add pre-configured config files for nobody
ADD config/nobody/ /home/nobody/

# install app
#############

# make executable and run bash scripts to install app
RUN chmod +x /root/*.sh /home/nobody/*.sh && \
	/bin/bash /root/install.sh "${APPNAME}" "${RELEASETAG}" "${TARGETARCH}"

# set permissions
#################

# run script to set uid, gid and permissions
CMD ["/bin/bash", "init.sh"]
COPY tests/healthcheck.sh /usr/local/bin/maintenance-healthcheck.sh
RUN chmod +x /usr/local/bin/maintenance-healthcheck.sh
HEALTHCHECK --interval=30s --timeout=10s --start-period=120s --retries=3 CMD ["/usr/local/bin/maintenance-healthcheck.sh"]
