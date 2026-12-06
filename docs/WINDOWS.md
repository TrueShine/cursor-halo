# Cursor Halo for Windows 11

**English** · [한국어](WINDOWS.ko.md)

The first Windows release targets x64 Windows 11. It is published as [Cursor Halo for Windows 0.1.0](https://github.com/TrueShine/cursor-halo/releases/tag/windows-v0.1.0) with the [per-user installer](https://github.com/TrueShine/cursor-halo/releases/download/windows-v0.1.0/CursorHalo-0.1.0-windows-x64-setup.exe), the [portable ZIP](https://github.com/TrueShine/cursor-halo/releases/download/windows-v0.1.0/CursorHalo-0.1.0-windows-x64.zip), and the [SHA-256 manifest](https://github.com/TrueShine/cursor-halo/releases/download/windows-v0.1.0/CursorHalo-0.1.0-windows-x64.sha256). The portable ZIP and the installer include the .NET 10 Desktop Runtime and run without a separate .NET installation. [Microsoft's .NET publishing overview](https://learn.microsoft.com/en-us/dotnet/core/deploying/)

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

The `Windows CI and packages` workflow runs on GitHub's x64 `windows-2025` image, which uses **Windows Server 2025**. CI records the runner image and tool versions for each run and selects the latest installed .NET 10 SDK feature band. The installer reuses Inno Setup on the runner. [GitHub runner image inventory](https://github.com/actions/runner-images/blob/main/images/windows/Windows2025-Readme.md) · [.NET support policy](https://dotnet.microsoft.com/en-us/platform/support/policy/dotnet-core) · [Inno Setup per-user mode](https://jrsoftware.org/inno-setup/documentation/topic_setup_privilegesrequired.htm)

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

### Observed development verification

The [integration run](https://github.com/TrueShine/cursor-halo/actions/runs/47640152896) tested app commit `c1d1fef875bbddd77c4e132ba29e784a2d0496d4` and packaging commit `138165a95f322f849157536c40796f42115cd9e7` at combined commit `e258b9ff19558c816523a0cc3ba5e82a029d08f5`. The STA suite covered JSON import after a preset selection and trail ordering after a display rebuild. The ZIP and installed EXE smoke and per-user installation and removal passed. The diagnostic artifact includes 22 offscreen settings and preview PNGs, with 11 at 100% and 11 at 150%.

The separate desktop smoke ran in active WTS session 2 on `WinSta0\Default` in the GitHub-hosted VM. It checked Raw Input registration, window bounds, DPI, overlay hit testing, focus, teardown, and shortcut conflict recovery. The delayed-click test used in-process queued-message records to verify handle matching, position, and timestamp handling. The five-second passive observation received zero OS-delivered `WM_INPUT` messages. Hardware input delivery and normal tray use require separate evidence.

The same x64 ZIP checksum matched and its EXE smoke passed under emulation on a GitHub-hosted Windows 11 Enterprise ARM64 VM, build 26200, image `20261127.230.1`. The Inno installer targets native x64 Windows. Physical Windows 11 x64 testing remains pending.

The recorded environment was Windows Server 2025 Datacenter x64 build 26100, image `20261129.326.1`, Inno Setup 6.7.1, .NET SDK 10.0.404, .NET Desktop Runtime 10.0.15, and Windows SDK 10.0.26100.0. The app and installer reported `NotSigned`. For the shipped files, record the final CI environment, Authenticode status, and any approved Windows 11 x64 standard-user installation and desktop results.

### Retrieve and verify release assets

Use a successful push run of `.github/workflows/windows.yml` for the approved final commit on `main` or its exact `windows-vX.Y.Z` tag. Prefer the tag-triggered run, which derives the package version from the tag. The workflow requires read access and retains artifacts for 14 days.

Set `RUN_ID` to the chosen run ID and `RELEASE_COMMIT` to the full approved commit SHA. From Bash with GitHub CLI, `jq`, and `shasum`, verify the remote tag target and run before downloading. Use the version that will appear in the Windows tag.

```bash
(
  set -euo pipefail
  repo=TrueShine/cursor-halo
  version=0.1.0
  tag="windows-v$version"
  run_id=${RUN_ID:?Set RUN_ID to the verified Windows workflow run ID}
  release_commit=${RELEASE_COMMIT:?Set RELEASE_COMMIT to the full approved commit SHA}

  remote_commit=$(git ls-remote --exit-code "https://github.com/$repo.git" \
    "refs/tags/$tag" "refs/tags/$tag^{}" |
    awk -v ref="refs/tags/$tag" '
      $2 == ref { object = $1 }
      $2 == ref "^{}" { peeled = $1 }
      END { print (peeled ? peeled : object) }')
  test "$remote_commit" = "$release_commit"

  attempt=$(gh api "repos/$repo/actions/runs/$run_id" |
    jq -er --arg commit "$release_commit" --arg tag "$tag" '
      select(.path == ".github/workflows/windows.yml" and .event == "push"
        and (.head_branch == $tag or .head_branch == "main")
        and .head_sha == $commit and .status == "completed"
        and .conclusion == "success") | .run_attempt')
  artifact="CursorHalo-Windows-$version-x64-run$run_id-attempt$attempt"
  out=$(mktemp -d)
  gh run download "$run_id" --repo "$repo" --name "$artifact" --dir "$out"

  stem="CursorHalo-$version-windows-x64"
  cd "$out"
  test "$(find . -type f | wc -l | tr -d '[:space:]')" -eq 3
  shasum -a 256 "$stem.zip" "$stem-setup.exe" | cmp - "$stem.sha256"
  shasum -a 256 "$stem.zip" "$stem-setup.exe" "$stem.sha256"
  printf 'Verified files are in %s\n' "$out"
)
```

Match the diagnostic artifact's source SHA against the approved release commit and record the run URL and all three hashes.

### Publish the verified draft

Inspect the Windows release for the verified tag. Preserve any published release. For an existing draft, compare each attached asset with the recorded name and SHA-256, then upload only missing assets without `--clobber`. Resolve any mismatch before proceeding. Create a draft for the existing remote tag with `--draft --verify-tag --latest=false` when needed.

After confirming all three attached assets, set `RELEASE_COMMIT` in the shell where you will run this block. Use the same Windows version as in the download block. The publish block checks the remote tag again and verifies that the macOS latest tag and URL stay unchanged. The last confirmed macOS latest tag was `v0.1.2`.

```bash
(
  set -euo pipefail
  repo=TrueShine/cursor-halo
  version=0.1.0
  tag="windows-v$version"
  release_commit=${RELEASE_COMMIT:?Set RELEASE_COMMIT to the full approved commit SHA}

  mac_latest_before=$(gh api "repos/$repo/releases/latest" --jq '.tag_name, .html_url')
  if ! is_draft=$(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft); then
    printf 'Could not verify the Windows draft for %s\n' "$tag" >&2
    exit 1
  fi
  if [ "$is_draft" != true ]; then
    printf 'Expected an existing Windows draft for %s\n' "$tag" >&2
    exit 1
  fi

  if ! remote_commit=$(git ls-remote --exit-code "https://github.com/$repo.git" \
    "refs/tags/$tag" "refs/tags/$tag^{}" |
    awk -v ref="refs/tags/$tag" '
      $2 == ref { object = $1 }
      $2 == ref "^{}" { peeled = $1 }
      END { print (peeled ? peeled : object) }'); then
    printf 'Could not verify the remote tag %s\n' "$tag" >&2
    exit 1
  fi
  if [ "$remote_commit" != "$release_commit" ]; then
    printf 'Remote tag %s no longer matches the approved commit\n' "$tag" >&2
    exit 1
  fi

  gh release edit "$tag" --repo "$repo" --draft=false --latest=false
  if ! is_draft=$(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft); then
    printf 'Could not confirm publication for %s\n' "$tag" >&2
    exit 1
  fi
  test "$is_draft" = false
  mac_latest_after=$(gh api "repos/$repo/releases/latest" --jq '.tag_name, .html_url')
  if [ "$mac_latest_after" != "$mac_latest_before" ]; then
    printf 'macOS latest changed after publication\n' >&2
    exit 1
  fi
  printf 'macOS latest remains %s\n' "$mac_latest_after"
)
```

Link the versioned Windows release from both READMEs after confirming publication.

[GitHub release creation options](https://cli.github.com/manual/gh_release_create) · [GitHub release editing options](https://cli.github.com/manual/gh_release_edit)

### Signing options

Inno Setup builds the candidate installer using the existing runner tool. For public distribution, plan for Authenticode on the app executable before packaging and on the installer after packaging. If signing is added later, regenerate the SHA-256 manifest from the final ZIP and signed installer, verify the timestamped signatures and all three final asset hashes, and rerun installation and launch validation on those files. Azure Artifact Signing Public Trust or an existing publicly trusted code-signing identity can provide the signatures. Azure requires an approved account, verified publisher identity, and CI signing permissions. A trusted signature identifies the publisher and Windows may still display reputation-based prompts for new releases. [Microsoft code-signing options](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/code-signing-options) · [Windows SDK SignTool](https://learn.microsoft.com/en-us/windows/win32/seccrypto/signtool)

MSIX is another distribution format. A direct-download MSIX needs a signature trusted on the receiving device, plus a package manifest and a different installation test. The existing Windows SDK provides the packaging and signature tooling. [Microsoft MSIX signing requirements](https://learn.microsoft.com/en-us/windows/msix/package/signing-package-overview)
