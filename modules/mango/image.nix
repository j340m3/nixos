# OpenWrt ImageBuilder package for the GL.iNet GL-MT300N-V2 ("Mango").
#
# This is a fixed-output derivation: OpenWrt's ImageBuilder downloads the
# target package set from downloads.openwrt.org while it assembles the image.
# The output hash pins the exact bytes, so a repository change or a different
# package resolution fails the build instead of silently changing the image.
#
# The image is the first bench proof-of-concept for the travel-router effort
# (`.scratch/mango-travel-router/`). It is deliberately small: OpenWrt 25.12.6
# for ramips/mt76x8, travelmate, WireGuard, cryptsetup/LUKS userspace plus the
# dm-crypt kernel modules, USB storage and mwan3. LuCI is omitted for size.
_: {
  perSystem =
    { pkgs, lib, ... }:
    let
      version = "25.12.6";
      target = "ramips/mt76x8";
      profile = "glinet_gl-mt300n-v2";
      imagePrefix = "openwrt-${version}-ramips-mt76x8-${profile}";
      # Timestamp baked into the image. Without this the ImageBuilder derives
      # SOURCE_DATE_EPOCH from a script mtime that postPatch has just changed, so
      # every build produced different bytes. 1792273538 is the 25.12.6 target
      # archive date.
      sourceDateEpoch = "1792273538";

      imageBuilder = pkgs.fetchurl {
        url = "https://downloads.openwrt.org/releases/${version}/targets/${target}/openwrt-imagebuilder-${version}-ramips-mt76x8.Linux-x86_64.tar.zst";
        hash = "sha256-fybFBEDK3YM2LERHePgPSiFO5288GS74XvB08sVtiew=";
      };

      # Keep this list in sync with the ticket-09 acceptance criteria and the
      # package/size notes in docs/wiki/syntheses/mango-poc-image.md.
      packages = [
        "travelmate"
        "wpad-basic-mbedtls"
        "wireguard-tools"
        "kmod-wireguard"
        "curl"
        "ca-bundle"
        "cryptsetup"
        "kmod-dm"
        "kmod-crypto-xts"
        "kmod-crypto-essiv"
        "kmod-crypto-cbc"
        "kmod-crypto-sha256"
        "kmod-usb-storage"
        "kmod-usb-storage-uas"
        "kmod-fs-ext4"
        "mwan3"
      ];
      packageList = lib.concatStringsSep " " packages;
    in
    {
      packages.mango-image = pkgs.stdenv.mkDerivation {
        pname = "mango-image";
        inherit version;

        src = imageBuilder;
        sourceRoot = "openwrt-imagebuilder-${version}-ramips-mt76x8.Linux-x86_64";

        nativeBuildInputs = with pkgs; [
          bash
          bzip2
          cacert
          coreutils
          cpio
          diffutils
          file
          findutils
          gawk
          gnugrep
          gnused
          gzip
          patch
          perl
          (python3.withPackages (ps: [ ps.setuptools ]))
          unzip
          util-linux
          wget
          which
          xz
          zstd
        ];

        # Fixed-output derivation: see the header comment. The hash is the NAR
        # hash of the output directory, not the upstream ImageBuilder tarball.
        outputHashMode = "recursive";
        outputHash = "sha256-iqH4ONRuH+e3r7h0DLFWD6oNZQ91KJBn4AwoYqlarHg=";

        dontStrip = true;
        dontPatchELF = true;
        dontFixup = true;

        unpackPhase = ''
          runHook preUnpack
          tar --zstd -xf "$src"
          runHook postUnpack
        '';

        postPatch = ''
              # The ImageBuilder's host wrappers and helper scripts use
              # `#!/usr/bin/env ...`, which does not exist in the build sandbox.
              # patchShebangs only rewrites executable files; several helpers under
              # scripts/ are invoked explicitly by path and do not carry the exec bit,
              # so grant it to every script with a shebang first.
              grep -rIl --exclude-dir=.git '^#!' . | xargs -r chmod +x
              patchShebangs .
              rm -f staging_dir/host/bin/wget

              # rules.mk hard-codes `/usr/bin/env bash` as make's SHELL, so every
              # recipe line fails in the sandbox. Point it at the Nix bash instead.
              substituteInPlace rules.mk \
                --replace-fail 'export SHELL:=/usr/bin/env bash' \
                'export SHELL:=${pkgs.bash}/bin/bash' \
                --replace-fail '/usr/bin/env gtrue' 'true' \
                --replace-fail '/usr/bin/env gfalse' 'false' \
                --replace-fail '/usr/bin/env true' 'true' \
                --replace-fail '/usr/bin/env false' 'false'

              substituteInPlace include/toplevel.mk \
            --replace-fail 'SOURCE_DATE_EPOCH:=$(shell $(TOPDIR)/scripts/get_source_date_epoch.sh)' \
            'SOURCE_DATE_EPOCH?=$(shell $(TOPDIR)/scripts/get_source_date_epoch.sh)'

          # The build runs as an unprivileged Nix user, so apk cannot chown the
              # installed files and counts every failure as an error (exit 99).
              # Ownership is irrelevant here: mksquashfs later runs under fakeroot
              # with unknown-is-root, so the image is written with root ownership.
              substituteInPlace Makefile \
                --replace-fail '$(APK) add --arch $(ARCH_PACKAGES) --no-scripts $(BUILD_PACKAGES)' \
                '$(APK) add --arch $(ARCH_PACKAGES) --no-scripts --no-chown $(BUILD_PACKAGES)'
        '';

        buildPhase = ''
          runHook preBuild

          # The ImageBuilder ships a broken /usr/bin/wget symlink; its prerequisite
          # check insists on GNU wget. The Nix-provided wget is on PATH, so remove
          # the stale entry instead of patching it.
          mkdir -p tmp
          rm -f staging_dir/host/bin/wget
          export HOME="$TMPDIR"
          export SOURCE_DATE_EPOCH=${sourceDateEpoch}

          make image \
            PROFILE=${profile} \
            PACKAGES=${lib.escapeShellArg packageList} \
            FILES=${lib.escapeShellArg "${./files}"}

          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          mkdir -p "$out"
          cp "bin/targets/${target}/${imagePrefix}-squashfs-sysupgrade.bin" "$out/mango-sysupgrade.bin"
          cp "bin/targets/${target}/${imagePrefix}.manifest" "$out/mango.manifest"
          # Generate our own checksum instead of copying the upstream
          # sha256sums: that file also hashes the BOM, whose cdx.json embeds a
          # build timestamp and therefore changes on every build.
          (cd "$out" && sha256sum mango-sysupgrade.bin > sha256sums)
          runHook postInstall
        '';

        meta = {
          description = "OpenWrt 25.12.6 bench image for the GL.iNet GL-MT300N-V2 (Mango)";
          longDescription = ''
            Flake-built OpenWrt sysupgrade image for the Mango travel-router
            proof-of-concept. Includes travelmate, WireGuard, cryptsetup/LUKS
            userspace and dm-crypt kmods, USB storage and mwan3. The root
            filesystem is squashfs with a forced tmpfs overlay; no configuration
            or log is written to the 16 MiB NOR.
          '';
          platforms = [ "x86_64-linux" ];
        };
      };
    };
}
