<#
.SYNOPSIS
  Show what changed in the original wifi-heatmapper since this port was made.

.DESCRIPTION
  Fetches the upstream repository, extracts the requested revision (default:
  its default branch) into a temporary directory, and diffs it against the
  snapshot kept in reference/upstream. Nothing is applied: a change has to be
  ported by hand, because this app is ArkTS.

.EXAMPLE
  pwsh scripts/sync-upstream.ps1

.EXAMPLE
  pwsh scripts/sync-upstream.ps1 -Revision v0.11.0
#>
param(
    [string]$Revision = '',
    [string]$UpstreamUrl = 'https://github.com/hnykda/wifi-heatmapper.git'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$reference = Join-Path $root 'reference/upstream'
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ("wifi-heatmapper-upstream-" + [guid]::NewGuid().ToString('N').Substring(0, 8))

if (-not (Test-Path $reference)) {
    throw "The reference snapshot is missing: $reference"
}

$remote = git -C $root remote get-url upstream 2>$null
if (-not $remote) {
    Write-Host "Registering the original repository as 'upstream'..."
    git -C $root remote add upstream $UpstreamUrl
}

Write-Host "Fetching $UpstreamUrl ..."
git -C $root fetch --quiet --tags upstream

if ([string]::IsNullOrWhiteSpace($Revision)) {
    $Revision = (git -C $root symbolic-ref --short refs/remotes/upstream/HEAD 2>$null)
    if (-not $Revision) { $Revision = 'upstream/main' }
} elseif (-not $Revision.StartsWith('upstream/')) {
    $Revision = "upstream/$Revision"
}

$commit = git -C $root rev-parse --short $Revision
Write-Host "Comparing reference/upstream with $Revision ($commit)"

New-Item -ItemType Directory -Path $scratch -Force | Out-Null
git -C $root archive --format=tar $Revision | tar -x -C $scratch

Write-Host ''
Write-Host 'Changed files (upstream since the ported commit):'
git diff --no-index --stat -- $reference $scratch | Select-Object -SkipLast 1

Write-Host ''
Write-Host "Full diff: git diff --no-index -- `"$reference`" `"$scratch`""
Write-Host "The extracted revision stays in $scratch until you delete it."
