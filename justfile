INSTALL_PREFIX := `realpath ../sail-riscv-tests-install`

ARCH := shell('arch')
OS := shell('uname')

# NOTE: Not every release of this toolchain comes with the vector extension enabled.
# This must be manually verified for each release.
TOOLCHAIN_RELEASE_DATE := "2026.10.29"
SPIKE_COMMIT_HASH := "8d3aef65b44e34d5c34c44ad01ab8cab033cbcbe"
# Either a release or a weekly pre-release tag.
SAIL_RISCV_RELEASE := "0.17.1"

TOOLCHAIN_URL := "https://github.com/riscv-collab/riscv-gnu-toolchain/releases/download/" + TOOLCHAIN_RELEASE_DATE + "/riscv64-elf-ubuntu-22.04-gcc.tar.xz"
SAIL_RISCV_DOWNLOAD_URL := "https://github.com/riscv/sail-riscv/releases/download/" + SAIL_RISCV_RELEASE + "/sail-riscv-" + OS + "-" + ARCH + ".tar.gz"

RISCV_TESTS_ARCHIVE := "riscv-tests.tar.gz"
# There is no way to extend the riscv-tests GCC flags, so override it completely here.
# This is the default options from the upstream Makefile plus debug flags (-g -ffile-prefix-map).
# The prefix map makes the source paths in the debug info relative to src/ in the archive.
RISCV_TESTS_GCC_OPTS := "-g -ffile-prefix-map=" + justfile_directory() + "/riscv-tests=src -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles"
VECTOR_TESTS_ARCHIVE_PREFIX := "riscv-vector-tests-"
ARCH_TESTS_ARCHIVE := "riscv-arch-tests.tar.gz"
DAMO_TESTS_ARCHIVE := "damo-tests.tar.gz"
DAMO_EXTS := "Sv39x4 Sv48x4 Sv57x4 \
Sv39x4_Sv39 Sv39x4_Sv48 Sv39x4_Sv57 \
Sv48x4_Sv39 Sv48x4_Sv48 Sv48x4_Sv57 \
Sv57x4_Sv39 Sv57x4_Sv48 Sv57x4_Sv57 \
Hypervisor_CSR Hypervisor_Interrupts Hypervisor_Exceptions \
Hypervisor_Smstateen Hypervisor_Ssccptr Hypervisor_Ssstateen \
Hypervisor_Sstc Hypervisor_Sstvala Hypervisor_Svadu \
Hypervisor_Svinval Hypervisor_Svnapot Hypervisor_Svpbmt \
Sha Shgatpa Shcounterenw Shlcofideleg \
Shtvala Shvsatpa Shvstvala Shvstvecd \
Hypervisor_Smmpm Hypervisor_Smnpm Hypervisor_Ssnpm \
Hypervisor_Smcntrpmf Hypervisor_Ssqosid \
Hypervisor_Zicbom Hypervisor_Zicbop Hypervisor_Zicboz \
Hypervisor_Zicfilp Hypervisor_Zicfiss \
Hypervisor_PMP Hypervisor_Ssccfg Hypervisor_Sscofpmf \
Hypervisor_Vector Hypervisor_Zaamo Hypervisor_Zabha \
Hypervisor_Zacas Hypervisor_Zalasr Hypervisor_Zalrsc \
Hypervisor_Zawrs Hypervisor_Zca Hypervisor_Zicntr \
Hypervisor_Zihintntl Hypervisor_Zihpm"
# Hypervisor_Zkr is excluded for now due to build issues until fixed, see:
# https://github.com/XUANTIE-RV/damo-rv-priv-ats/pull/41
RELEASE_DOWNLOAD_URL := "https://github.com/riscv-software-src/sail-riscv-tests/releases/download"

default:
    @just --unstable --list

### Version recipes

show-spike-hash:
    @echo {{SPIKE_COMMIT_HASH}}

show-toolchain-release:
    @echo {{TOOLCHAIN_RELEASE_DATE}}

show-sail-riscv-release:
    @echo {{SAIL_RISCV_RELEASE}}

### Toolchain recipe

install-toolchain prefix=INSTALL_PREFIX:
    wget -O- -q {{TOOLCHAIN_URL}} | tar -C {{prefix}} -xJf -
    # Save some space
    rm -rf {{prefix}}/riscv/share/info {{prefix}}/riscv/share/man

### riscv-tests recipes

# The below recipes require the toolchain installed above to be in the
# path.  `just` version 1.47.0 and later allows setting environment
# variables using the `[env(ENV_VAR, VALUE)]` attribute, but this version
# is too new to assume as installed.  Instead, we rely on the path to be
# set externally for now (see run.sh).

[working-directory: 'riscv-tests']
prepare-riscv-tests prefix=INSTALL_PREFIX:
    git submodule update --init --recursive
    autoconf
    ./configure --prefix={{prefix}}/riscv-tests

[working-directory: 'riscv-tests']
build-riscv-tests prefix=INSTALL_PREFIX: (prepare-riscv-tests prefix)
    # Copy the sources for source-level debugging before the build adds its outputs to isa/.
    mkdir -p {{prefix}}/riscv-tests/share/riscv-tests/isa/src
    cp -r LICENSE env isa {{prefix}}/riscv-tests/share/riscv-tests/isa/src
    make isa XLEN=32 RISCV_GCC_OPTS="{{RISCV_TESTS_GCC_OPTS}}"
    make isa XLEN=64 RISCV_GCC_OPTS="{{RISCV_TESTS_GCC_OPTS}}"
    make install

[working-directory: 'riscv-tests']
riscv-tests-tgz prefix=INSTALL_PREFIX: (build-riscv-tests prefix)
    tar -cvzf ../{{RISCV_TESTS_ARCHIVE}} --exclude='*.dump' --exclude-vcs -C {{prefix}}/riscv-tests/share/riscv-tests/isa .

[working-directory: 'riscv-tests']
clean-riscv-tests:
    make clean

### Spike recipes

[script("/usr/bin/bash")]
prepare-spike:
    set -euxo pipefail
    if [ ! -d riscv-isa-sim ]; then
      git clone https://github.com/riscv-software-src/riscv-isa-sim.git
      mkdir riscv-isa-sim/build
    fi
    git -C riscv-isa-sim fetch -p
    git -C riscv-isa-sim reset --hard {{SPIKE_COMMIT_HASH}}
    git -C riscv-isa-sim submodule update --init --recursive

[working-directory: 'riscv-isa-sim/build']
build-spike prefix=INSTALL_PREFIX: prepare-spike
    ../configure --prefix={{prefix}}/riscv --without-boost --without-boost-asio --without-boost-regex
    make -j$(nproc)
    make install

[working-directory: 'riscv-isa-sim/build']
clean-spike:
    make clean

### riscv-vector-tests recipes

[working-directory: 'riscv-vector-tests']
prepare-vector-tests prefix=INSTALL_PREFIX:
    git submodule update --init --recursive
    # Makefrag gets removed during the build and regenerated; if the build is interrupted
    # this file may not yet be regenerated, breaking the build.
    git checkout Makefrag

# The two stage make below is due to a bug in the upstream Makefile; this is the approach they use in their CI.
[doc]
[working-directory: 'riscv-vector-tests']
build-vector-tests VLEN XLEN prefix=INSTALL_PREFIX: (prepare-vector-tests prefix)
    make generate-stage1 --environment-overrides VLEN={{VLEN}} XLEN={{XLEN}}
    make all -j$(nproc)  --environment-overrides VLEN={{VLEN}} XLEN={{XLEN}}

[working-directory: 'riscv-vector-tests']
vector-tests-tgz VLEN XLEN prefix=INSTALL_PREFIX: (build-vector-tests VLEN XLEN prefix)
    tar -czf ../{{VECTOR_TESTS_ARCHIVE_PREFIX}}v{{VLEN}}x{{XLEN}}.tar.gz --transform='s,^./,rv{{XLEN}},' --verbose --show-transformed-names -C out/v{{VLEN}}x{{XLEN}}machine/bin/stage2 .

[script("/usr/bin/bash")]
all-vector-tests-tgz prefix=INSTALL_PREFIX:
    set -eux
    for vlen in 64 128 256; do
      for xlen in 32 64; do
        just --unstable vector-tests-tgz ${vlen} ${xlen}
      done
    done
    just --unstable vector-tests-tgz 512 64

# Without a specified VLEN and XLEN, the clean target only cleans the build
# for the default VLEN/XLEN.  This makes sure all the combinations used
# in this build are cleaned.
[doc]
[working-directory: 'riscv-vector-tests']
[script("/usr/bin/bash")]
clean-vector-tests:
    for vlen in 64 128 256 512; do
      for xlen in 32 64; do
        make VLEN=${vlen} XLEN=${xlen} clean
      done
    done

### ACT4 riscv-arch-tests recipes

# ACT4 has other dependencies (e.g. `mise`) ; this script does not handle those.

install-sail-riscv prefix=INSTALL_PREFIX:
    mkdir -p {{prefix}}/sail-riscv
    wget -O- -q {{SAIL_RISCV_DOWNLOAD_URL}} | tar -C {{prefix}}/sail-riscv -xzf - --strip-components=1

[working-directory: 'riscv-arch-test']
prepare-arch-tests prefix=INSTALL_PREFIX:
    git submodule update --init --recursive
    mise trust .mise.toml

# The below recipes for ACT4 require the Sail RISC-V simulator in the path.  See above
# comment about setting environment variables.

[working-directory: 'riscv-arch-test']
build-arch-tests prefix=INSTALL_PREFIX: (prepare-arch-tests prefix)
    ACT_ALLOW_ANY_SAIL_VERSION=1 CONFIG_FILES="config/sail/sail-rv64-max/test_config.yaml config/sail/sail-rv32-max/test_config.yaml" make elfs

[working-directory: 'riscv-arch-test']
arch-tests-tgz prefix=INSTALL_PREFIX: (build-arch-tests prefix)
    tar -cvzf ../{{ARCH_TESTS_ARCHIVE}} --exclude='*.objdump' --dereference -C work sail-rv32-max/elfs sail-rv64-max/elfs

[working-directory: 'riscv-arch-test']
clean-arch-tests:
    make clean

### damo-rv-priv-ats hypervisor test recipes

# These recipes require the toolchain in the path. See the note above about
# setting environment variables. Unlike the tgz suites above, each damo suite is
# one self checking ELF per extension, built with the sail-rv64-max config, so
# build-damo-tests only builds and never runs the Sail simulator.
# These tests are for RV64 only.

[script("/usr/bin/bash")]
[working-directory: 'damo-rv-priv-ats']
build-damo-tests:
    set -euo pipefail
    for ext in {{DAMO_EXTS}}; do
      echo "===== ${ext} ====="
      make -C "${ext}" CONFIG=sail-rv64-max CROSS_COMPILER=riscv64-unknown-elf-
    done

[script("/usr/bin/bash")]
[working-directory: 'damo-rv-priv-ats']
damo-tests-tgz: build-damo-tests
    set -euo pipefail
    for ext in {{DAMO_EXTS}}; do
      find "${ext}" -maxdepth 1 -name '*.elf'
    done | tar -czvf ../{{DAMO_TESTS_ARCHIVE}} --dereference -T -

[script("/usr/bin/bash")]
[working-directory: 'damo-rv-priv-ats']
clean-damo-tests:
    set -euo pipefail
    for ext in {{DAMO_EXTS}}; do
      make -C "${ext}" clean
    done

### Release management

[script("/usr/bin/bash")]
download-release release:
    set -eux
    mkdir -p releases/{{release}}
    if [ ! -f releases/{{release}}/{{RISCV_TESTS_ARCHIVE}} ]; then
      wget -O releases/{{release}}/{{RISCV_TESTS_ARCHIVE}} {{RELEASE_DOWNLOAD_URL}}/{{release}}/{{RISCV_TESTS_ARCHIVE}}
    fi
    if [ ! -f releases/{{release}}/{{ARCH_TESTS_ARCHIVE}} ]; then
      wget -O releases/{{release}}/{{ARCH_TESTS_ARCHIVE}} {{RELEASE_DOWNLOAD_URL}}/{{release}}/{{ARCH_TESTS_ARCHIVE}}
    fi
    if [ ! -f releases/{{release}}/{{DAMO_TESTS_ARCHIVE}} ]; then
      wget -O releases/{{release}}/{{DAMO_TESTS_ARCHIVE}} {{RELEASE_DOWNLOAD_URL}}/{{release}}/{{DAMO_TESTS_ARCHIVE}}
    fi
    for vlen in 64 128 256; do
      for xlen in 32 64; do
        if [ ! -f releases/{{release}}/{{VECTOR_TESTS_ARCHIVE_PREFIX}}v${vlen}x${xlen}.tar.gz ]; then
          wget -O releases/{{release}}/{{VECTOR_TESTS_ARCHIVE_PREFIX}}v${vlen}x${xlen}.tar.gz {{RELEASE_DOWNLOAD_URL}}/{{release}}/{{VECTOR_TESTS_ARCHIVE_PREFIX}}v${vlen}x${xlen}.tar.gz
        fi
      done
    done
    vlen=512
    xlen=64
    if [ ! -f releases/{{release}}/{{VECTOR_TESTS_ARCHIVE_PREFIX}}v${vlen}x${xlen}.tar.gz ]; then
      wget -O releases/{{release}}/{{VECTOR_TESTS_ARCHIVE_PREFIX}}v${vlen}x${xlen}.tar.gz {{RELEASE_DOWNLOAD_URL}}/{{release}}/{{VECTOR_TESTS_ARCHIVE_PREFIX}}v${vlen}x${xlen}.tar.gz
    fi

# This provides only a summary. For detailed differences, run `compare-releases.py` directly with `-v`.
[doc]
compare-releases previous current: (download-release previous) (download-release current)
    ./compare-releases.py -p releases/{{previous}} -c releases/{{current}}

### Miscellaneous

show-default-install-prefix:
    @echo {{INSTALL_PREFIX}}

clean: clean-riscv-tests clean-vector-tests clean-spike clean-arch-tests clean-damo-tests
