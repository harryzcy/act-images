#!/bin/bash

set -o errexit
set -o pipefail

echo "Loading package versions for build"
source /versions.env

echo "PYTHON_VERSION: $PYTHON_VERSION"
echo "RUST_VERSION: $RUST_VERSION"

echo "PIP_VERSION: $PIP_VERSION"
echo "GIT_VERSION: $GIT_VERSION"
echo "RUSTUP_VERSION: $RUSTUP_VERSION"

BASEDIR=$(dirname $0)
# shellcheck source=utility.sh
source "$BASEDIR/utility.sh"

# shellcheck disable=SC2034
IFS='.' read -r PYTHON_MAJOR PYTHON_MINOR PYTHON_PATCH <<<"$PYTHON_VERSION"
PYTHON_VERSION_MAJOR_MINOR="${PYTHON_MAJOR}.${PYTHON_MINOR}"

packages=(
  ca-certificates
  curl
  # verifies the git tarball checksums
  gpg
  # required by python
  # based on doc: https://devguide.python.org/getting-started/setup-building/#build-dependencies
  build-essential
  gdb
  lcov
  pkg-config
  libbz2-dev
  libffi-dev
  libgdbm-dev
  libgdbm-compat-dev
  liblzma-dev
  libncurses5-dev
  libreadline6-dev
  libsqlite3-dev
  libssl-dev
  lzma
  # lzma-dev # TODO: not available in 26.04, revisit this
  tk-dev
  uuid-dev
  zlib1g-dev
  # required by git
  install-info
  dh-autoreconf
  libexpat1-dev
  gettext
  libz-dev
  libcurl4-openssl-dev
  # end
)

export DEBIAN_FRONTEND=noninteractive
apt-get -qq update
apt-get-retry -qq -y upgrade
apt-get-retry -qq -y install --no-install-recommends --no-install-suggests "${packages[@]}"

# Rust
echo "Installing Rust"
curl-retry -sS https://raw.githubusercontent.com/rust-lang/rustup/$RUSTUP_VERSION/rustup-init.sh | sh -s -- -y --default-toolchain=$RUST_VERSION --profile=minimal
export PATH="${PATH}:/root/.cargo/bin"
echo "Rust installed: $(rustc --version) at $(which rustc)"
# End Rust

# git (build from source)
# requre Rust to be installed
echo "Installing git"
pushd /tmp || exit >/dev/null
# fall back to GitHub's tag archive when kernel.org is unavailable
if curl-retry --connect-timeout 30 -o git-$GIT_VERSION.tar.gz https://cdn.kernel.org/pub/software/scm/git/git-$GIT_VERSION.tar.gz; then
  # verify against kernel.org's signed checksum list
  curl-retry -sS -o git-sha256sums.asc https://cdn.kernel.org/pub/software/scm/git/sha256sums.asc
  gpg --dearmor <"$BASEDIR/kernel-org-autosigner.asc" >kernel-org-autosigner.gpg
  gpgv --keyring ./kernel-org-autosigner.gpg --output git-sha256sums.txt git-sha256sums.asc
  awk -v f="git-$GIT_VERSION.tar.gz" '$2 == f' git-sha256sums.txt | sha256sum -c -
  rm git-sha256sums.asc git-sha256sums.txt kernel-org-autosigner.gpg
else
  echo "kernel.org unavailable; using GitHub's tag archive, which has no published checksum"
  curl-retry -o git-$GIT_VERSION.tar.gz https://github.com/git/git/archive/refs/tags/v$GIT_VERSION.tar.gz
fi
tar -xzvf git-$GIT_VERSION.tar.gz >/dev/null
pushd git-$GIT_VERSION/ || exit
make -j "$(nproc)" configure
./configure --prefix=/usr/local
make -j "$(nproc)" all
make -j "$(nproc)" install
popd || exit
popd || exit
rm -rf /tmp/git-$GIT_VERSION
echo "git installed: $(git --version)"
# End git

# Python
echo "Installing Python $PYTHON_VERSION"
pushd /tmp || exit >/dev/null
curl-retry -sSO https://www.python.org/ftp/python/$PYTHON_VERSION/Python-$PYTHON_VERSION.tgz
tar -xzvf Python-$PYTHON_VERSION.tgz >/dev/null
pushd Python-$PYTHON_VERSION/ || exit

./configure --enable-optimizations >/dev/null
make -j "$(nproc)" && make -j "$(nproc)" altinstall

ln -s "/usr/local/bin/python$PYTHON_VERSION_MAJOR_MINOR" /usr/local/bin/python
ln -s "/usr/local/bin/python$PYTHON_VERSION_MAJOR_MINOR" /usr/local/bin/python3
ln -s "/usr/local/bin/pip$PYTHON_VERSION_MAJOR_MINOR" /usr/local/bin/pip
ln -s "/usr/local/bin/pip$PYTHON_VERSION_MAJOR_MINOR" /usr/local/bin/pip3

# Upgrade pip
pip install --require-hashes -r "$BASEDIR/requirements-pip.txt"

popd || exit
popd || exit
rm -rf /tmp/Python-$PYTHON_VERSION
echo "Python installed: $(python --version) at $(which python)"
# End Python
