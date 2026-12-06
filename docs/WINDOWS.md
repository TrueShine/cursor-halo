# Cursor Halo for Windows 11

The first Windows release targets x64 Windows 11. Its planned tag is `windows-v0.1.0`. Download links will be added after publication. The portable ZIP and the installer include the .NET 10 Desktop Runtime and run without a separate .NET installation. [Microsoft's .NET publishing overview](https://learn.microsoft.com/en-us/dotnet/core/deploying/)

## Install or run portable

- **Per-user installer.** Run `CursorHalo-0.1.0-windows-x64-setup.exe`, then open **Cursor Halo** from Start. The installer writes to `%LOCALAPPDATA%\Programs\Cursor Halo` and registers it under the current user. To remove it, open **Settings → Apps → Installed apps → Cursor Halo → Uninstall**.
- **Portable ZIP.** Extract `CursorHalo-0.1.0-windows-x64.zip` to a folder and run `CursorHalo.Windows.exe` from that folder. Keep the other files alongside the executable. To remove the portable app, quit it and delete the extracted folder.
- **SHA-256.** Compare the reported hashes with `CursorHalo-0.1.0-windows-x64.sha256` from the same release. SHA-256 verifies the downloaded bytes. Windows Authenticode verifies the publisher when a trusted signature is present.

```powershell
Get-FileHash -Algorithm SHA256 -Path @(
    '.\CursorHalo-0.1.0-windows-x64-setup.exe',
    '.\CursorHalo-0.1.0-windows-x64.zip'
)
Get-AuthenticodeSignature '.\CursorHalo-0.1.0-windows-x64-setup.exe'
```

Follow Windows security prompts and your organization's device policy. The installation instructions assume a device that allows the published files to run.

## Windows CI

The `Windows CI and packages` workflow runs on GitHub's x64 `windows-2025` image, which uses **Windows Server 2025**. Image `20261129.346.1` lists Inno Setup 6.7.1, Windows SDK 10.0.26100.0, .NET SDK 10.0.404, and .NET Windows Desktop Runtime 10.0.15, among other versions. CI records the versions actually used and selects the latest installed .NET 10 SDK feature band. The installer reuses Inno Setup on the runner. [GitHub runner image inventory](https://github.com/actions/runner-images/blob/main/images/windows/Windows2025-Readme.md) · [.NET support policy](https://dotnet.microsoft.com/en-us/platform/support/policy/dotnet-core) · [Inno Setup per-user mode](https://jrsoftware.org/inno-setup/documentation/topic_setup_privilegesrequired.htm)

With both Windows projects present, CI restores and builds the app and the test project, runs the executable test project with `dotnet run`, publishes a self-contained `win-x64` app, and creates the ZIP, installer, and checksum manifest. It launches the extracted and installed app with `--smoke-test`, which must exit successfully within 30 seconds. It verifies the default per-user install location, Start shortcut, uninstall registration, and their removal. The smoke uses process arguments and silent installer flags with no cursor input.

If both project files are absent on an ordinary PR or branch build, CI uses a small WPF fixture and uploads diagnostic logs. A fixture pass covers the packaging flow only. Tag builds and manual builds with `app_sha` require both app projects. The diagnostic artifact includes the source and workflow SHAs, runner details, test results when available, signature statuses, and smoke logs. Real app packages are available as temporary artifacts after all checks pass.

Before the workflow is registered on `main`, merge the exact app commit with the Windows packaging commit on a `windows-ci/` branch and push that branch to run CI on the combined tree. Both Windows projects are required on this branch. After registration, maintainers can run the workflow from `main` with a full app commit SHA from this repository. The workflow checks out that SHA separately and records it in the run.

```sh
gh workflow run windows.yml --ref main -f app_sha=FULL_COMMIT_SHA -f version=0.1.0
```

[GitHub manual workflow runs](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

## First release and verification status

Draft release note for `windows-v0.1.0`.

> This is the first Cursor Halo release for Windows 11 x64. Cursor Halo adds a highlight around the pointer. Choose the per-user installer for a Start menu entry or the portable ZIP to run it from an extracted folder. The SHA-256 manifest covers both downloads.

Before publishing, add the exact app commit and use the CI and device evidence to fill in the signing and test status.

| Evidence | Status to record |
| --- | --- |
| GitHub Windows Server 2025 | Link the exact app run that passed tests, portable launch, install, launch, and removal. A fixture run covers the installer flow with a sample app. |
| Windows 11 x64 | Pending until the candidate is verified on an approved x64 Windows 11 device. Record OS build, installation and removal as a standard user, launch, and whether the ZIP runs. |
| Authenticode | CI produces unsigned candidates. Record the signature and timestamp verification of the final app executable and installer. |

Use the temporary CI artifacts to validate the first candidate. The Windows workflow has read-only permissions and retains artifacts for 14 days. When an authorized maintainer publishes, use the separate `windows-vX.Y.Z` tag and attach the three Windows assets under a release marked `--latest=false`. The existing macOS `v*` tags and `releases/latest` download links continue to point to macOS. In the two READMEs, link Windows downloads to the versioned Windows release after publication. [GitHub release creation options](https://cli.github.com/manual/gh_release_create)

### Signing options

Inno Setup builds the candidate installer using the existing runner tool. For public distribution, plan for Authenticode on the app executable before packaging and on the installer after packaging. Verify the timestamped signatures, regenerate the manifest for the final files, and rerun installation and launch validation on those files. Azure Artifact Signing Public Trust or an existing publicly trusted code-signing identity can provide the signatures. Azure requires an approved account, verified publisher identity, and CI signing permissions. A trusted signature identifies the publisher and Windows may still display reputation-based prompts for new releases. [Microsoft code-signing options](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/code-signing-options) · [Windows SDK SignTool](https://learn.microsoft.com/en-us/windows/win32/seccrypto/signtool)

MSIX is another distribution format. A direct-download MSIX needs a signature trusted on the receiving device, plus a package manifest and a different installation test. The existing Windows SDK provides the packaging and signature tooling. [Microsoft MSIX signing requirements](https://learn.microsoft.com/en-us/windows/msix/package/signing-package-overview)
