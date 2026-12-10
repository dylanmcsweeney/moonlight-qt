# Versioned integration builds

The test series starts at **7.1.1.1**, followed by **7.1.1.2**. These are cumulative integrations: each build includes the preceding build's changes. Related changes are integrated, reviewed and checked in separate steps before the final MSI is produced. A successful automated gate permits the next build without waiting for interactive testing of the preceding one.

Each version has a committed change record under `docs/releases`, a committed `app/version.txt`, an annotated Git tag, and an MSI archived in the project root. The adjacent JSON manifest records the source revision, executable hash, MSI hash and installer identity. MSI binaries remain local artifacts rather than Git contents. Archives are never overwritten; a correction receives a new version and is carried forward.

The MSI's executable and dependencies come from the same release build and a new deployment directory. Build and test logs remain under `build`. Existing portable settings and installed copies are not used as packaging inputs. Preparing a build does not install it or push commits to GitHub.

## Universal EXE installer

Build the same release for x64 and ARM64 to create the WiX EXE. On x64 Windows, use the x64-to-ARM64 MSVC tools and the ARM64 Qt kit's `host-qmake.bat` for the ARM64 build. Package each architecture with `package-versioned-msi.ps1`. The script defaults to x64 and accepts `-Architecture arm64` for the cross-build.

Run the bundle script with the two MSIs and their adjacent JSON manifests. It reuses the exact MSI bytes and archives the versioned EXE and its own manifest alongside them.

```powershell
./scripts/package-versioned-bundle.ps1 -Version 7.1.1.11 -X64Msi MoonlightSetup-x64-7.1.1.11.msi -Arm64Msi MoonlightSetup-arm64-7.1.1.11.msi
```

The universal EXE selects the Windows architecture and can download Microsoft's Visual C++ runtime when required. The standalone MSI remains available for direct or offline installation.

## Qt Creator installer tools

Copy the three [external tool XML files](../scripts/qtcreator) into `%APPDATA%\QtProject\qtcreator\externaltools` and start Qt Creator. With Moonlight as the active project, the tools appear under **Tools → External → Moonlight Installers**.

1. Run **Build x64 MSI and Portable ZIP**. WiX writes `build\build-x64-release\Moonlight.msi` and the script writes the ZIP under `build\installer-x64-release`.
2. Run **Build ARM64 MSI and Portable ZIP**. Its MSI and ZIP go in the corresponding `build-arm64-release` and `installer-arm64-release` directories.
3. Run **Build Universal EXE**. It checks that both MSI architectures and version numbers match this checkout, then writes `build\installer-release\MoonlightSetup-<version>.exe`.

The two named architecture tools use the active Qt version and select the matching x64 or ARM64 kit from that version's installation. Both Qt packages must be installed side by side. These tools use the local `build-arch.bat` workflow, so they also compile the app and refresh their fixed output directories. Use the versioned packaging scripts above when archiving a test build with its Git revision and hashes.

## Installing the series

`7.1.1.1` is newer than `7.1.0.0` for Windows Installer upgrade detection and uses the normal upgrade path. Windows compares only the first three version fields. The existing `AllowSameVersionUpgrades` setting permits replacing `7.1.1.1` with `7.1.1.2`, or the reverse. Use the direct archived MSI for this series.

An MSI replacement does not roll settings back to their earlier contents. When diagnosing a regression, record the exact version shown in the app and which profile/settings were used. Configuration format changes, if any, must be called out in that version's record and need separate compatibility review.

References: [Windows Installer ProductVersion](https://learn.microsoft.com/en-us/windows/win32/msi/productversion), [WiX MajorUpgrade](https://docs.firegiant.com/wix/schema/wxs/majorupgrade/).

## Build records

- [7.1.1.1](releases/7.1.1.1.md): host warnings and confirmed paired-host sleep; streaming core remains at the preceding tested revision. MSI built and payload verified; [artifact manifest](releases/manifests/7.1.1.1.json).
- [7.1.1.2](releases/7.1.1.2.md) adds the fork-compatible core sync, bounded PyroWave missing-tail recovery and extended keyboard input.

Artifact manifests are added after successful MSI assembly. Remaining integration candidates and deferred work are tracked in [moonlight-update-todo.md](moonlight-update-todo.md).

- [7.1.1.3](releases/7.1.1.3.md) corrects the stale GUI version in the second installer. [Artifact manifest](releases/manifests/7.1.1.3.json).
- [7.1.1.4](releases/7.1.1.4.md) updates Windows PyroWave decoder compatibility, calibration, and loss warnings.
- [7.1.1.5](releases/7.1.1.5.md) updates Windows D3D11 VRR queue admission and flip protection.
- [7.1.1.6](releases/7.1.1.6.md) updates adaptive VRR buffering and D3D11VA decode timing.
- [7.1.1.7](releases/7.1.1.7.md) updates renderer color-range handling and the matching Windows media libraries.

- [7.1.1.8](releases/7.1.1.8.md) updates the Windows Qt and TLS runtime.

- [7.1.1.9](releases/7.1.1.9.md) updates the matched Windows FFmpeg, libplacebo, SDL and OpenSSL bundle.

- [7.1.1.10](releases/7.1.1.10.md) enables Windows DualSense waveform feedback and USB speaker output with compatible hosts.

- [7.1.1.11](releases/7.1.1.11.md) adds a selected release-candidate batch from refreshed original Moonlight and Nonary revisions.
