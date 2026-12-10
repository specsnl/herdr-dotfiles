# A fresh herdr box as far as the dotfiles can tell: the dev_user role's packages,
# user and bare mise binary, and the chezmoi role's .deb. Keep the versions and
# checksums in step with specsnl/specsops-ansible-collection.
FROM ubuntu:26.04

ARG TARGETARCH
ARG MISE_VERSION=2026.11.15
ARG MISE_SHA256_AMD64=e73c31d180fce11e0852f354f112b1b0d7412f666d725fe3fbb39d1dfb147676
ARG MISE_SHA256_ARM64=db26d03190c2b49d6f625f95dce2ce637f534fb50b4aff2ad8432cce6ae3d411
ARG CHEZMOI_VERSION=2.74.2

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      zsh sudo git gnupg mosh tmux curl unzip ca-certificates \
 && rm -rf /var/lib/apt/lists/*

RUN case "$TARGETARCH" in \
      amd64) asset=linux-x64;   sum=$MISE_SHA256_AMD64 ;; \
      arm64) asset=linux-arm64; sum=$MISE_SHA256_ARM64 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac \
 && curl -fsSLo /usr/local/bin/mise "https://github.com/jdx/mise/releases/download/v${MISE_VERSION}/mise-v${MISE_VERSION}-${asset}" \
 && echo "$sum  /usr/local/bin/mise" | sha256sum -c - \
 && chmod 0755 /usr/local/bin/mise

RUN curl -fsSLo /tmp/chezmoi.deb "https://github.com/twpayne/chezmoi/releases/download/v${CHEZMOI_VERSION}/chezmoi_${CHEZMOI_VERSION}_linux_${TARGETARCH}.deb" \
 && dpkg -i /tmp/chezmoi.deb \
 && rm /tmp/chezmoi.deb

RUN groupadd -g 2000 code \
 && useradd -m -u 2000 -g 2000 -s /usr/bin/zsh code

USER code
WORKDIR /home/code
