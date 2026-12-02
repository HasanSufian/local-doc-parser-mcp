param(
  [switch]$NoSystemDeps
)

$ErrorActionPreference = "Stop"

$AppDir = Join-Path $env:LOCALAPPDATA "doc-parser-mcp"
$VenvDir = Join-Path $AppDir ".venv"
$VenvPython = Join-Path $VenvDir "Scripts\python.exe"
$VenvLit = Join-Path $VenvDir "Scripts\lit.exe"
$ServerFile = Join-Path $AppDir "doc_parser_mcp.py"

$TotalSteps = 4
$CurrentStep = 0

function Write-Step([string]$Message) {
  $script:CurrentStep++
  Write-Host ""
  Write-Host "[$script:CurrentStep/$TotalSteps] $Message" -ForegroundColor Cyan
}

function Invoke-WithHeartbeat([string]$Label, [scriptblock]$Action, [object[]]$ArgumentList = @()) {
  $job = Start-Job -ScriptBlock $Action -ArgumentList $ArgumentList
  $elapsed = 0

  try {
    while ($job.State -eq "Running") {
      Start-Sleep -Seconds 5
      $elapsed += 5
      Write-Host "  ... $Label (${elapsed}s elapsed)" -ForegroundColor DarkGray
    }

    $output = Receive-Job -Job $job -Wait -ErrorAction SilentlyContinue
    $reason = $job.ChildJobs[0].JobStateInfo.Reason

    if ($job.State -eq "Failed") {
      $detail = if ($reason) { $reason.Message } else { "Unknown background job error" }
      throw "Failed during '$Label': $detail"
    }

    if ($output) {
      $output | ForEach-Object { Write-Host "  $_" }
    }
    Write-Host "  [OK] $Label" -ForegroundColor Green
  }
  finally {
    if ($job.State -eq "Running") {
      Stop-Job -Job $job -ErrorAction SilentlyContinue
    }
    Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
  }
}

function Install-WingetPackage([string]$PackageId, [string]$FriendlyName) {
  Write-Host "  Running winget for $FriendlyName ($PackageId)..."
  Invoke-WithHeartbeat "winget install: $FriendlyName" {
    param($id)
    $wingetOut = & winget install --id $id -e --accept-source-agreements --accept-package-agreements 2>&1
    $code = $LASTEXITCODE
    $wingetOut | ForEach-Object { Write-Output $_ }

    # 0 = success; -1978335189 (0x8A15002B) = no update / already installed
    if ($code -ne 0 -and $code -ne -1978335189) {
      throw "winget exited with code $code for $id"
    }
  } -ArgumentList @($PackageId)
}

function Find-PythonExecutable {
  if (Get-Command py -ErrorAction SilentlyContinue) {
    $pyPath = & py -3 -c "import sys; print(sys.executable)" 2>$null
    if ($pyPath -and (Test-Path $pyPath.Trim())) {
      return $pyPath.Trim()
    }
  }

  $cmd = Get-Command python -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Source -notlike "*\WindowsApps\python.exe" -and (Test-Path $cmd.Source)) {
    return $cmd.Source
  }

  $searchRoots = @(
    (Join-Path $env:LOCALAPPDATA "Programs\Python"),
    "C:\"
  )
  foreach ($root in $searchRoots) {
    if (Test-Path $root) {
      $found = Get-ChildItem -Path $root -Filter "python.exe" -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match "Python3\d+" } |
        Sort-Object FullName -Descending |
        Select-Object -First 1
      if ($found) {
        return $found.FullName
      }
    }
  }

  return $null
}

function Test-LibreOfficeInstalled {
  if (Get-Command soffice -ErrorAction SilentlyContinue) { return $true }
  if (Get-Command libreoffice -ErrorAction SilentlyContinue) { return $true }
  return (Test-Path "C:\Program Files\LibreOffice\program\soffice.exe") -or
         (Test-Path "C:\Program Files (x86)\LibreOffice\program\soffice.exe")
}

function Test-ImageMagickInstalled {
  if (Get-Command magick -ErrorAction SilentlyContinue) { return $true }
  $imDirs = Get-ChildItem "C:\Program Files" -Filter "ImageMagick*" -ErrorAction SilentlyContinue
  foreach ($dir in $imDirs) {
    if (Test-Path (Join-Path $dir.FullName "magick.exe")) {
      return $true
    }
  }
  return $false
}

try {
  New-Item -ItemType Directory -Force -Path $AppDir | Out-Null

  Write-Step "Checking system dependencies (Python, LibreOffice, ImageMagick)"
  $BasePython = Find-PythonExecutable
  $NeedLibreOffice = (-not $NoSystemDeps) -and (-not (Test-LibreOfficeInstalled))
  $NeedImageMagick = (-not $NoSystemDeps) -and (-not (Test-ImageMagickInstalled))

  if ((-not $BasePython) -or $NeedLibreOffice -or $NeedImageMagick) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
      throw "winget is required to auto-install missing dependencies. Install Python 3.10+, LibreOffice, and ImageMagick manually."
    }

    if (-not $BasePython) {
      Install-WingetPackage -PackageId "Python.Python.3.12" -FriendlyName "Python 3.12"
      $BasePython = Find-PythonExecutable
    }
    else {
      Write-Host "  [OK] Python already found: $BasePython" -ForegroundColor Green
    }

    if ($NeedLibreOffice) {
      Write-Host "  LibreOffice is ~300 MB and may take a few minutes..."
      Install-WingetPackage -PackageId "TheDocumentFoundation.LibreOffice" -FriendlyName "LibreOffice"
    }
    elseif (-not $NoSystemDeps) {
      Write-Host "  [OK] LibreOffice already installed." -ForegroundColor Green
    }

    if ($NeedImageMagick) {
      Install-WingetPackage -PackageId "ImageMagick.ImageMagick" -FriendlyName "ImageMagick"
    }
    elseif (-not $NoSystemDeps) {
      Write-Host "  [OK] ImageMagick already installed." -ForegroundColor Green
    }
  }
  else {
    Write-Host "  [OK] Required dependencies are already installed." -ForegroundColor Green
  }

  if (-not $BasePython) {
    throw "Could not locate Python after installation. Restart PowerShell and re-run."
  }
  Write-Host "  Using Python: $BasePython"

  Write-Step "Setting up virtual environment and installing LiteParse + MCP"
  if (-not (Test-Path $VenvPython)) {
    & $BasePython -m venv $VenvDir
  }
  Invoke-WithHeartbeat "Upgrading pip and installing liteparse + mcp" {
    param($py)
    $pipOut = & $py -m pip install --upgrade pip liteparse mcp 2>&1
    $code = $LASTEXITCODE
    $pipOut | ForEach-Object { Write-Output $_ }
    if ($code -ne 0) {
      throw "pip install failed with exit code $code"
    }
  } -ArgumentList @($VenvPython)

  Write-Step "Downloading OCRia-nano-1 model weights (~60-75 MB)"
  if (-not (Test-Path $VenvLit)) {
    throw "lit executable not found at $VenvLit after installing liteparse."
  }
  Invoke-WithHeartbeat "Pulling ocria-nano model" {
    param($litExe)
    $litOut = & $litExe models pull ocria-nano 2>&1
    $code = $LASTEXITCODE
    $litOut | ForEach-Object { Write-Output $_ }
    if ($code -ne 0) {
      throw "lit models pull failed with exit code $code"
    }
  } -ArgumentList @($VenvLit)

  Write-Host "  Installed models:"
  & $VenvLit models list | ForEach-Object { Write-Host "    $_" }

  Write-Step "Writing local MCP server script"
  $ServerCode = @'
import os
from pathlib import Path
from liteparse import LiteParse
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("local-doc-parser")

# Keep one default parser instance warm in memory
_default_parser = LiteParse(ocr_backend="ocria-nano", output_format="markdown")

# Override anytime via DOC_PARSER_ROOT in your MCP client config
ALLOWED_ROOT = Path(os.environ.get("DOC_PARSER_ROOT", str(Path.home() / "Documents")))
MAX_CHARS = 30_000


def _resolve_safe_path(raw_path: str) -> Path:
    resolved = Path(raw_path).expanduser().resolve()
    root = ALLOWED_ROOT.expanduser().resolve()
    if resolved != root and root not in resolved.parents:
        raise ValueError(f"Access denied: path must stay inside {root}")
    if not resolved.exists() or not resolved.is_file():
        raise FileNotFoundError(f"File not found: {resolved}")
    return resolved


@mcp.tool()
def parse_document(
    file_path: str,
    target_pages: str | None = None,
    dpi: int = 250,
    keep_headers_footers: bool = False,
    offset: int = 0,
) -> str:
    """
    Parse a local PDF, image, or Office document into Markdown using OCRia-nano-1.

    Args:
        file_path: Path to a file inside the allowed root directory.
        target_pages: Optional page range such as '1-5' or '1,3,7'.
        dpi: Render DPI for scanned pages (default 250).
        keep_headers_footers: Retain repeated page headers/footers when True.
        offset: Character offset to start returning text from (default 0).
    """
    try:
        path = _resolve_safe_path(file_path)
        if target_pages is None and dpi == 250 and not keep_headers_footers:
            parser = _default_parser
        else:
            parser = LiteParse(
                ocr_backend="ocria-nano",
                output_format="markdown",
                target_pages=target_pages,
                dpi=dpi,
                keep_headers_footers=keep_headers_footers,
            )

        result = parser.parse(str(path))
        text = result.text or ""
        total_len = len(text)
        start = max(0, offset)
        chunk = text[start : start + MAX_CHARS]

        if start + MAX_CHARS < total_len:
            next_offset = start + MAX_CHARS
            chunk += (
                f"\n\n[Showing chars {start}-{next_offset} of {total_len}. "
                f"Pass offset={next_offset} or target_pages to read more.]"
            )
        return chunk
    except Exception as exc:
        return f"Error parsing document: {exc}"


if __name__ == "__main__":
    mcp.run(transport="stdio")
'@
  Set-Content -Path $ServerFile -Value $ServerCode -Encoding UTF8
  Write-Host "  [OK] Wrote $ServerFile" -ForegroundColor Green

  Write-Host ""
  Write-Host "=== Setup Complete ===" -ForegroundColor Cyan
  Write-Host "MCP Command:"
  Write-Host "  `"$VenvPython`" `"$ServerFile`""
  Write-Host ""
  Write-Host "Optional env var in MCP config to change allowed folder:"
  Write-Host "  DOC_PARSER_ROOT=`"C:\path\to\allowed\folder`""
}
catch {
  Write-Host ""
  Write-Host "  [ERROR] $($_.Exception.Message)" -ForegroundColor Red
  exit 1
}
