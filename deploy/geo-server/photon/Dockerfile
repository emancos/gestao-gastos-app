# Nativo para ARM64 (Oracle Ampere A1) e AMD64
FROM eclipse-temurin:21-jre-jammy

RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    pbzip2 \
    tar \
    ca-certificates \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /photon

# Photon 1.3.0 (OpenSearch 3.5+, compatível com o extrato semanal 1.0 do Brasil)
ARG PHOTON_VERSION=1.3.0
RUN curl -fSL -o /photon/photon.jar \
  "https://github.com/komoot/photon/releases/download/${PHOTON_VERSION}/photon-${PHOTON_VERSION}.jar"

COPY entrypoint.sh /photon/entrypoint.sh
RUN chmod +x /photon/entrypoint.sh

EXPOSE 2322

ENTRYPOINT ["/photon/entrypoint.sh"]
