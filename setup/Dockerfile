# syntax=docker/dockerfile:1

# -----------------------------------------------------------------------------
# Builder: instala o Fluig com a JDK empacotada e prepara o overlay de runtime.
# O instalador permanece neste estágio e não entra na imagem final.
# -----------------------------------------------------------------------------
FROM ubuntu:26.04 AS builder

ARG TZ=America/Bahia
ARG INSTALL_NODE
ARG INSTALL_SOLR
ARG SOLR_JDK
ARG JAVA_XMS
ARG JAVA_XMX
ARG FLUIG_DB_USER
ARG FLUIG_DB_PASS
ARG FLUIG_DB_HOST
ARG FLUIG_DB_PORT
ARG FLUIG_DB_NAME
ARG LS_HOST
ARG LS_PORT

ENV FLUIG_URL="https://download.totvs.com/DownloadCentral/DownloadCentral?file=%2FFTPTOTVSTECNOLOGIA%2FTECNOLOGIA%2FMIDIA%2FFLUIG%2FFLUIG-2.0.0-261208-LINUX64.ZIP&bro=true" \
    DEBIAN_FRONTEND=noninteractive \
    TZ=$TZ \
    INSTALL_NODE=$INSTALL_NODE \
    INSTALL_SOLR=$INSTALL_SOLR \
    SOLR_JDK=$SOLR_JDK \
    JAVA_XMS=$JAVA_XMS \
    JAVA_XMX=$JAVA_XMX \
    FLUIG_DB_USER=$FLUIG_DB_USER \
    FLUIG_DB_PASS=$FLUIG_DB_PASS \
    FLUIG_DB_HOST=$FLUIG_DB_HOST \
    FLUIG_DB_PORT=$FLUIG_DB_PORT \
    FLUIG_DB_NAME=$FLUIG_DB_NAME \
    LS_HOST=$LS_HOST \
    LS_PORT=$LS_PORT \
    LANG=pt_BR.UTF-8 \
    LANGUAGE=pt_BR:pt:en \
    LC_ALL=pt_BR.UTF-8 \
    JAVA_TOOL_OPTIONS="-Duser.timezone=$TZ"

WORKDIR /tmp/build

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        unzip \
        tzdata \
        locales \
        gettext-base && \
    ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && \
    echo "$TZ" > /etc/timezone && \
    locale-gen pt_BR.UTF-8 && \
    rm -rf /var/lib/apt/lists/*

RUN mkdir -p /usr/share/java && \
    curl -fsSL \
      https://repo1.maven.org/maven2/com/mysql/mysql-connector-j/8.4.0/mysql-connector-j-8.4.0.jar \
      -o /usr/share/java/mysql-connector-j-8.4.0.jar && \
    chmod 644 /usr/share/java/mysql-connector-j-8.4.0.jar

COPY installer/ /tmp/build/installer/
COPY config/ /tmp/build/config/

RUN set -eu; \
    if [ ! -f /tmp/build/installer/fluig-installer.jar ]; then \
        echo "Instalador local não encontrado. Baixando da URL..."; \
        mkdir -p /tmp/build/installer; \
        curl -k -A "Mozilla/5.0" -L "${FLUIG_URL}" -o /tmp/build/fluig.zip; \
        unzip -q /tmp/build/fluig.zip -d /tmp/build/installer; \
        rm -f /tmp/build/fluig.zip; \
    else \
        echo "Instalador local encontrado! Pulando o download."; \
    fi; \
    test -x /tmp/build/installer/jdk-64/bin/java || chmod +x /tmp/build/installer/jdk-64/bin/java; \
    envsubst < /tmp/build/config/install.conf.template > /tmp/build/install.conf; \
    cd /tmp/build/installer; \
    ./jdk-64/bin/java -cp fluig-installer.jar com.fluig.install.ExecuteInstall /tmp/build/install.conf | tee /tmp/install.log; \
    test -x /opt/fluig/jdk-64/bin/java; \
    test -f /opt/fluig/appserver/standalone/configuration/standalone.xml; \
    sed -i 's#<inet-address .*#<any-address/>#g' /opt/fluig/appserver/standalone/configuration/standalone.xml; \
    if [ ! -f /etc/init.d/fluig ]; then \
        cp /opt/fluig/appserver/bin/service/wildfly-init-debian.sh /etc/init.d/fluig; \
    fi; \
    chmod 755 /etc/init.d/fluig; \
    if [ "${INSTALL_NODE}" = "true" ]; then \
        if [ ! -f /etc/init.d/fluig_RealTime ] && [ -f /opt/fluig/node/fluig_RealTime ]; then \
            cp /opt/fluig/node/fluig_RealTime /etc/init.d/fluig_RealTime; \
        fi; \
        chmod 755 /etc/init.d/fluig_RealTime /opt/fluig/node/bin/node /opt/fluig/node/bin/npm; \
    fi; \
    if [ -f /etc/init.d/fluig_Indexer ]; then \
        chmod 755 /etc/init.d/fluig_Indexer; \
    fi; \
    rm -f /opt/fluig/solr.zip /opt/fluig/apache-cxf.zip /opt/fluig/openoffice.zip; \
    find /opt/fluig -maxdepth 1 -type f -name '*.zip' -delete; \
    rm -rf /opt/fluig/jdk-64/jmods /opt/fluig/jdk-64/man /opt/fluig/jdk-64/lib/src.zip; \
    rm -rf /opt/fluig/node/include; \
    rm -rf /opt/fluig/appserver/docs; \
    rm -rf /opt/fluig/apache-cxf/docs /opt/fluig/apache-cxf/samples; \
    if [ -d /opt/fluig/OpenOffice-linux-64 ]; then \
        find /opt/fluig/OpenOffice-linux-64 -type d -name help -prune -exec rm -rf {} +; \
        rm -rf /opt/fluig/OpenOffice-linux-64/readmes \
               /opt/fluig/OpenOffice-linux-64/licenses \
               /opt/fluig/OpenOffice-linux-64/uninstalldata; \
    fi; \
    mkdir -p /runtime-fs/etc/init.d /runtime-fs/etc/default /runtime-fs/etc/systemd/system /runtime-fs/usr/share/java; \
    cp -a /etc/init.d/fluig* /runtime-fs/etc/init.d/ 2>/dev/null || true; \
    cp -a /etc/default/fluig* /runtime-fs/etc/default/ 2>/dev/null || true; \
    cp -a /etc/systemd/system/fluig* /runtime-fs/etc/systemd/system/ 2>/dev/null || true; \
    cp -a /usr/share/java/mysql-connector-j-8.4.0.jar /runtime-fs/usr/share/java/; \
    rm -rf /tmp/build /tmp/install.log

# -----------------------------------------------------------------------------
# Runtime: Ubuntu enxuto + Fluig instalado. Sem instalador, sem OpenJDK do apt.
# -----------------------------------------------------------------------------
FROM ubuntu:26.04

ARG TZ=America/Bahia

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=$TZ \
    LANG=pt_BR.UTF-8 \
    LANGUAGE=pt_BR:pt:en \
    LC_ALL=pt_BR.UTF-8 \
    JAVA_HOME=/opt/fluig/jdk-64 \
    PATH="/opt/fluig/jdk-64/bin:${PATH}" \
    JAVA_TOOL_OPTIONS="-Duser.timezone=$TZ"

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        tzdata \
        locales \
        fontconfig \
        fonts-dejavu-core \
        libfreetype6 \
        libaio1t64 \
        init-system-helpers \
        lsb-base \
        lsof \
        procps \
        psmisc \
        libx11-6 \
        libxext6 \
        libsm6 \
        libice6 \
        libcups2t64 && \
    ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && \
    echo "$TZ" > /etc/timezone && \
    locale-gen pt_BR.UTF-8 && \
    rm -rf /var/lib/apt/lists/*

COPY --from=builder /opt/fluig /opt/fluig
COPY --from=builder /runtime-fs/ /
COPY --chmod=755 ./start-fluig.sh /usr/local/bin/start-fluig

RUN mkdir -p /opt/fluig-volume && \
    chmod 777 /opt/fluig-volume && \
    echo "alias log='tail -f /opt/fluig/appserver/standalone/log/server.log'" >> /root/.bashrc && \
    chmod 755 /etc/init.d/fluig && \
    if [ -f /etc/init.d/fluig_Indexer ]; then chmod 755 /etc/init.d/fluig_Indexer; fi && \
    if [ -f /etc/init.d/fluig_RealTime ]; then chmod 755 /etc/init.d/fluig_RealTime; fi && \
    test -x /opt/fluig/jdk-64/bin/java && \
    test -f /opt/fluig/appserver/standalone/configuration/standalone.xml

WORKDIR /opt/fluig

CMD ["start-fluig"]
