FROM fedora:44

LABEL maintainer="steve0ro"
LABEL description="CAC-enabled Chromium browser with DoD CA certificates"

RUN dnf install -y \
        chromium \
        firefox \
        opensc \
        pcsc-lite \
        pcsc-lite-libs \
        pcsc-lite-ccid \
        nss-tools \
        p11-kit \
        p11-kit-trust \
        ca-certificates \
        unzip \
        curl \
        wget \
        dbus-x11 \
        mesa-dri-drivers \
        mesa-libGL \
        libXcomposite \
        libXdamage \
        libXrandr \
        libXScrnSaver \
        alsa-lib \
        at-spi2-atk \
        gtk3 \
        xdg-utils \
    && dnf clean all

RUN mkdir -p /tmp/cac-certs \
    && curl -fSL "https://militarycac.com/maccerts/AllCerts.zip" \
       -o /tmp/cac-certs/AllCerts.zip \
    && unzip /tmp/cac-certs/AllCerts.zip -d /tmp/cac-certs/extracted \
    && cp /tmp/cac-certs/extracted/*.cer /etc/pki/ca-trust/source/anchors/ 2>/dev/null || true \
    && cp /tmp/cac-certs/extracted/*.crt /etc/pki/ca-trust/source/anchors/ 2>/dev/null || true \
    && cp /tmp/cac-certs/extracted/*.pem /etc/pki/ca-trust/source/anchors/ 2>/dev/null || true \
    && update-ca-trust extract \
    && rm -rf /tmp/cac-certs

RUN useradd -m -s /bin/bash cacuser \
    && mkdir -p /home/cacuser/.pki/nssdb \
    && chown -R cacuser:cacuser /home/cacuser/.pki

USER cacuser
WORKDIR /home/cacuser

RUN certutil -d sql:/home/cacuser/.pki/nssdb -N --empty-password

USER root
RUN echo -e "module: /usr/lib64/opensc-pkcs11.so" \
    > /etc/pkcs11/modules/opensc.module

RUN mkdir -p /etc/opensc && printf 'app default {\n\
\treader_driver pcsc {\n\
\t\tmax_send_size = 65535;\n\
\t\tmax_recv_size = 65535;\n\
\t}\n\
}\n\
app opensc-pkcs11 {\n\
\treader_driver pcsc {\n\
\t\tmax_send_size = 65535;\n\
\t\tmax_recv_size = 65535;\n\
\t}\n\
}\n' > /etc/opensc/opensc.conf
USER cacuser

USER root
RUN mkdir -p /tmp/nss-import \
    && curl -fSL "https://militarycac.com/maccerts/AllCerts.zip" \
       -o /tmp/nss-import/AllCerts.zip \
    && unzip /tmp/nss-import/AllCerts.zip -d /tmp/nss-import/extracted \
    && for cert in /tmp/nss-import/extracted/*.cer; do \
         name=$(basename "$cert" .cer); \
         certutil -d sql:/home/cacuser/.pki/nssdb \
           -A -t "CT,CT,CT" -n "$name" -i "$cert" 2>/dev/null || true; \
       done \
    && for cert in /tmp/nss-import/extracted/*.crt; do \
         name=$(basename "$cert" .crt); \
         certutil -d sql:/home/cacuser/.pki/nssdb \
           -A -t "CT,CT,CT" -n "$name" -i "$cert" 2>/dev/null || true; \
       done \
    && chown -R cacuser:cacuser /home/cacuser/.pki \
    && rm -rf /tmp/nss-import

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

USER cacuser
WORKDIR /home/cacuser

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["chromium-browser"]
