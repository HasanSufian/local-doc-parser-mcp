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
$CurrentAction = "Initialization"
$ActiveProc = $null

trap {
  if ($ActiveProc -and (-not $ActiveProc.HasExited)) {
    Stop-Process -Id $ActiveProc.Id -Force -ErrorAction SilentlyContinue
  }
  Write-Host ""
  Write-Host "==========================================" -ForegroundColor Red
  Write-Host "  INSTALL FAILED at Step $CurrentStep/$TotalSteps ($CurrentAction)" -ForegroundColor Red
  Write-Host "  Reason : $($_.Exception.Message)" -ForegroundColor Red
  if ($_.InvocationInfo -and $_.InvocationInfo.ScriptLineNumber) {
    Write-Host "  Line   : $($_.InvocationInfo.ScriptLineNumber)" -ForegroundColor Red
    Write-Host "  Code   : $($_.InvocationInfo.Line.Trim())" -ForegroundColor Yellow
  }
  Write-Host "==========================================" -ForegroundColor Red
  exit 1
}

function Write-Step([string]$Message) {
  $script:CurrentStep++
  $script:CurrentAction = $Message
  Write-Host ""
  Write-Host "[$script:CurrentStep/$TotalSteps] $Message" -ForegroundColor Cyan
}

function Invoke-WithSpinner {
  param(
    [Parameter(Mandatory = $true)][string]$Label,
    [Parameter(Mandatory = $true)][string]$FilePath,
    [string[]]$Arguments = @(),
    [int[]]$AllowedExitCodes = @(0)
  )

  $script:CurrentAction = $Label
  Write-Host "  -> Running: $Label" -ForegroundColor Gray
  Write-Host "     Command: $FilePath $($Arguments -join ' ')" -ForegroundColor DarkGray

  $outFile = [System.IO.Path]::GetTempFileName()
  $errFile = [System.IO.Path]::GetTempFileName()
  $frames = @('|', '/', '-', '\')
  $frameIdx = 0
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $proc = $null

  try {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
      $proc = Start-Process -FilePath $FilePath `
        -ArgumentList $Arguments `
        -NoNewWindow `
        -PassThru `
        -RedirectStandardOutput $outFile `
        -RedirectStandardError $errFile
      $script:ActiveProc = $proc
    }
    finally {
      $ErrorActionPreference = $prevEap
    }

    while (-not $proc.HasExited) {
      $secs = [int]$sw.Elapsed.TotalSeconds
      $spin = $frames[$frameIdx % $frames.Length]
      Write-Host -NoNewline "`r     [$spin] $Label (${secs}s)   " -ForegroundColor Cyan
      $frameIdx++
      Start-Sleep -Milliseconds 200
    }

    $sw.Stop()
    Write-Host -NoNewline "`r                                                                                `r"

    if (Test-Path $outFile) {
      Get-Content -Path $outFile | ForEach-Object { Write-Host "     $_" }
    }
    if (Test-Path $errFile) {
      Get-Content -Path $errFile | ForEach-Object {
        if ($_ -and $_.Trim() -ne "") {
          Write-Host "     [stderr] $_" -ForegroundColor Yellow
        }
      }
    }

    $code = $proc.ExitCode
    if ($AllowedExitCodes -notcontains $code) {
      throw "'$Label' failed with exit code $code."
    }

    Write-Host "  [OK] $Label (exit code: $code, $([int]$sw.Elapsed.TotalSeconds)s)" -ForegroundColor Green
  }
  finally {
    $script:ActiveProc = $null
    if ($proc -and (-not $proc.HasExited)) {
      Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Path $outFile, $errFile -Force -ErrorAction SilentlyContinue
  }
}

function Find-PythonExecutable {
  if (Get-Command py -ErrorAction SilentlyContinue) {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
      $pyPath = & py -3 -c "import sys; print(sys.executable)" 2>$null
    }
    finally {
      $ErrorActionPreference = $prevEap
    }
    if ($pyPath -and ($pyPath | Select-Object -First 1)) {
      $candidate = ($pyPath | Select-Object -First 1).ToString().Trim()
      if ($candidate -and (Test-Path $candidate)) {
        return $candidate
      }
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

New-Item -ItemType Directory -Force -Path $AppDir | Out-Null

Write-Step "Checking system dependencies (Python, LibreOffice, ImageMagick)"
$BasePython = Find-PythonExecutable
$NeedLibreOffice = (-not $NoSystemDeps) -and (-not (Test-LibreOfficeInstalled))
$NeedImageMagick = (-not $NoSystemDeps) -and (-not (Test-ImageMagickInstalled))

if ((-not $BasePython) -or $NeedLibreOffice -or $NeedImageMagick) {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget was not found on this Windows system. Install Python 3.10+ manually or run with -NoSystemDeps."
  }

  if (-not $BasePython) {
    Invoke-WithSpinner -Label "Install Python 3.12 via winget" `
      -FilePath "winget" `
      -Arguments @("install", "--id", "Python.Python.3.12", "-e", "--accept-source-agreements", "--accept-package-agreements") `
      -AllowedExitCodes @(0, -1978335189)
    $BasePython = Find-PythonExecutable
  }
  else {
    Write-Host "  [OK] Python already found: $BasePython" -ForegroundColor Green
  }

  if ($NeedLibreOffice) {
    Write-Host "  Note: LibreOffice is ~300 MB and may take a few minutes to download..." -ForegroundColor Yellow
    Invoke-WithSpinner -Label "Install LibreOffice via winget" `
      -FilePath "winget" `
      -Arguments @("install", "--id", "TheDocumentFoundation.LibreOffice", "-e", "--accept-source-agreements", "--accept-package-agreements") `
      -AllowedExitCodes @(0, -1978335189)
  }
  elseif (-not $NoSystemDeps) {
    Write-Host "  [OK] LibreOffice already installed." -ForegroundColor Green
  }

  if ($NeedImageMagick) {
    Invoke-WithSpinner -Label "Install ImageMagick via winget" `
      -FilePath "winget" `
      -Arguments @("install", "--id", "ImageMagick.ImageMagick", "-e", "--accept-source-agreements", "--accept-package-agreements") `
      -AllowedExitCodes @(0, -1978335189)
  }
  elseif (-not $NoSystemDeps) {
    Write-Host "  [OK] ImageMagick already installed." -ForegroundColor Green
  }
}
else {
  Write-Host "  [OK] Required dependencies are already installed." -ForegroundColor Green
}

if (-not $BasePython) {
  throw "Python executable could not be found after dependency check. Restart PowerShell and try again."
}
Write-Host "  [OK] Using Python: $BasePython" -ForegroundColor Green

Write-Step "Setting up virtual environment and installing LiteParse + MCP"
if (-not (Test-Path $VenvPython)) {
  Invoke-WithSpinner -Label "Create Python virtual environment" `
    -FilePath $BasePython `
    -Arguments @("-m", "venv", $VenvDir)
}
else {
  Write-Host "  [OK] Virtual environment already exists: $VenvDir" -ForegroundColor Green
}

Invoke-WithSpinner -Label "Upgrade pip" `
  -FilePath $VenvPython `
  -Arguments @("-m", "pip", "install", "--upgrade", "pip")

Invoke-WithSpinner -Label "Install liteparse and mcp" `
  -FilePath $VenvPython `
  -Arguments @("-m", "pip", "install", "liteparse", "mcp")

Write-Step "Downloading OCRia-nano-1 model weights (~60-75 MB)"
if (-not (Test-Path $VenvLit)) {
  throw "lit.exe was not found at '$VenvLit'. Check the pip install output above for liteparse."
}

Invoke-WithSpinner -Label "Pull ocria-nano model" `
  -FilePath $VenvLit `
  -Arguments @("models", "pull", "ocria-nano")

Invoke-WithSpinner -Label "List installed lit models" `
  -FilePath $VenvLit `
  -Arguments @("models", "list")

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
