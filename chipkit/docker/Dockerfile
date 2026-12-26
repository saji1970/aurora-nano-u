# ChipKit image: every tool the flow needs, at pinned versions.
#   OpenROAD-flow-scripts (Yosys, OpenROAD, STA) from the pinned upstream image
#   KLayout 0.30.14 from nixpkgs (IHP's DRC/LVS decks need >= 0.30.5;
#     Ubuntu ships 0.30.0)
#   Icarus Verilog + cocotb (simulation against Python reference models)
#   IHP-Open-PDK at a pinned commit (DRC/LVS decks, fill macros, seal ring PCell)
# Build:  docker build -t chipkit chipkit/docker
# Behind a TLS-inspecting proxy, drop its CA certificate (*.crt) into extra-ca/.
ARG ORFS_IMAGE=openroad/orfs@sha256:f9aecc32b6c4557b4744998ac249704057c9962327a0437b569736573cb001a3

FROM nixos/nix:2.28.3 AS klayout
COPY extra-ca/ /extra-ca/
RUN cat /extra-ca/*.crt >> /etc/ssl/certs/ca-bundle.crt 2>/dev/null || true; \
    export NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt; \
    nix-env -f https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz -iA klayout && \
    mkdir -p /out/nix/store && cp -a $(nix-store -qR /root/.nix-profile) /out/nix/store/ && \
    ln -s $(readlink -f /root/.nix-profile/bin/klayout) /out/klayout

FROM ${ORFS_IMAGE}
ARG PDK_COMMIT=e73adb4045731ddec21634146d536380057f6a26
COPY extra-ca/ /usr/local/share/ca-certificates/extra/
RUN update-ca-certificates >/dev/null 2>&1 || true
ENV PIP_CERT=/etc/ssl/certs/ca-certificates.crt
COPY --from=klayout /out/nix /nix
COPY --from=klayout /out/klayout /usr/local/bin/klayout
RUN apt-get update -qq || true; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      iverilog git ca-certificates make && rm -rf /var/lib/apt/lists/*
RUN /opt/orfs-python/bin/python3 -m pip install -q --no-cache-dir cocotb==2.1.0 pyyaml klayout==0.30.5
RUN git clone -q https://github.com/IHP-GmbH/IHP-Open-PDK /opt/IHP-Open-PDK && \
    cd /opt/IHP-Open-PDK && git checkout -q ${PDK_COMMIT} && \
    git submodule update --init --recursive -q && rm -rf .git && \
    chmod -R a+w /opt/IHP-Open-PDK/ihp-sg13g2/libs.tech/klayout/tech
ENV PDK_ROOT=/opt/IHP-Open-PDK \
    KLAYOUT_PATH=/opt/IHP-Open-PDK/ihp-sg13g2/libs.tech/klayout \
    KLAYOUT_HOME=/opt/IHP-Open-PDK/ihp-sg13g2/libs.tech/klayout \
    ORFS=/OpenROAD-flow-scripts \
    HOME=/tmp \
    PATH=/OpenROAD-flow-scripts/tools/install/OpenROAD/bin:/OpenROAD-flow-scripts/tools/install/yosys/bin:/opt/orfs-python/bin:${PATH}
WORKDIR /work
