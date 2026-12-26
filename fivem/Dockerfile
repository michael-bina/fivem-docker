# FXServer (x86_64). Auf ARM64 laeuft er ueber FEX-Emu, auf x86-Rechnern direkt.
# Die drei FXSERVER_*-Werte pflegt tools/update_lock.py.

FROM ubuntu:24.04 AS artifact
ARG FXSERVER_BUILD=38435
ARG FXSERVER_URL=https://cfx-downloads.akamaized.net/prod/01a23105-a67f-78e3-9b08-b9484342f464/fx.tar.xz
ARG FXSERVER_SHA256=1b58507f68086ca3578c187f31e7b4a2259b7192d76b0c80cfc1af682fdf2be9
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl xz-utils \
 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL --retry 5 -o /tmp/fx.tar.xz "$FXSERVER_URL" \
 && echo "$FXSERVER_SHA256  /tmp/fx.tar.xz" | sha256sum -c - \
 && mkdir -p /opt/cfx \
 && tar -xJf /tmp/fx.tar.xz -C /opt/cfx --no-same-owner \
      --exclude='alpine/dev/*' --exclude='alpine/proc/*' --exclude='alpine/sys/*' \
 && echo "$FXSERVER_BUILD" > /opt/cfx/BUILD \
# Das mitgelieferte Alpine dient FEX als x86-Root. FEX sucht Dateien zuerst dort,
# deshalb muessen Netzwerk- und Benutzerdateien weg, sonst greift Dockers DNS nicht.
 && rm -f /opt/cfx/alpine/etc/resolv.conf /opt/cfx/alpine/etc/hosts* \
          /opt/cfx/alpine/etc/hostname /opt/cfx/alpine/etc/passwd* /opt/cfx/alpine/etc/group* \
 && chmod -R a+rX /opt/cfx

FROM ubuntu:24.04
COPY fivem/fex-ppa.asc /etc/apt/keyrings/fex-ppa.asc
# Das armv8.0-Paket laeuft auf Pi 4 und Pi 5, neuere CPU-Funktionen erkennt FEX selbst
RUN fex= \
 && if [ "$(dpkg --print-architecture)" = arm64 ]; then \
      fex=fex-emu-armv8.0; \
      chmod 644 /etc/apt/keyrings/fex-ppa.asc; \
      echo "deb [arch=arm64 signed-by=/etc/apt/keyrings/fex-ppa.asc] http://ppa.launchpadcontent.net/fex-emu/fex/ubuntu noble main" \
        > /etc/apt/sources.list.d/fex.list; \
    fi \
 && apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl unzip tzdata mariadb-client $fex \
 && rm -rf /var/lib/apt/lists/*
COPY --from=artifact /opt/cfx /opt/cfx
COPY fivem/resources.lock /opt/fivem/resources.lock
COPY fivem/qbox-schema.txt /opt/fivem/qbox-schema.txt
COPY fivem/graceful-stop /opt/fivem/graceful-stop
COPY --chmod=755 fivem/entrypoint.sh fivem/install-resources.sh /opt/fivem/
# Beliebige PUID aus der .env: Home muss fuer jeden Benutzer beschreibbar sein
RUN mkdir -p /home/fivem && chmod 1777 /home/fivem
ENV HOME=/home/fivem \
    FEX_ROOTFS=/opt/cfx/alpine
WORKDIR /data
ENTRYPOINT ["/opt/fivem/entrypoint.sh"]
