# Local copy of the CI environment for the Windows build (ubuntu-latest + apt):
#   docker build -t wow-addons-win-build tools/addon-updater/installer
#   docker run --rm -v "$PWD/tools/addon-updater:/src" -v <out>:/out -e OUT=/out \
#     -e CARGO_TARGET_DIR=/target wow-addons-win-build installer/build-windows.sh
# (it needs the host gcc too, for build scripts; the CI runner already has it)
# Same checks as the CI job "Instalador" (Linux build needs libfontconfig-dev):
#   docker run --rm -v "$PWD/tools/addon-updater:/src" -e CARGO_TARGET_DIR=/target \
#     -e RUSTFLAGS=-Dwarnings wow-addons-win-build sh -c 'cargo clippy --locked --all-targets && cargo test --locked'
FROM ubuntu:24.04
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends ca-certificates curl gcc libc6-dev pkg-config libfontconfig-dev gcc-mingw-w64-x86-64 nsis \
 && rm -rf /var/lib/apt/lists/*
ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none
WORKDIR /src
