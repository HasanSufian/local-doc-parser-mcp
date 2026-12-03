#!/usr/bin/env bash
set -uo pipefail

APP_DIR="${HOME}/.local/share/doc-parser-mcp"
VENV_DIR="${APP_DIR}/.venv"
VENV_PY="${VENV_DIR}/bin/python"
VENV_PIP="${VENV_DIR}/bin/pip"
VENV_LIT="${VENV_DIR}/bin/lit"
SERVER_FILE="${APP_DIR}/doc_parser_mcp.py"

SKIP_SYSTEM_DEPS=0
for arg in "$@"; do
  case "$arg" in
    --no-system-deps) SKIP_SYSTEM_DEPS=1 ;;
    *)
      echo "[ERROR] Unknown option: $arg" >&2
      echo "Usage: install.sh [--no-system-deps]" >&2
      exit 1
      ;;
  esac
done

TOTAL_STEPS=4
STEP=0
CURRENT_ACTION="Initialization"
BG_PID=""
TMP_LOG=""

cleanup_bg() {
  if [ -n "$BG_PID" ] && kill -0 "$BG_PID" 2>/dev/null; then
    kill "$BG_PID" 2>/dev/null || true
    wait "$BG_PID" 2>/dev/null || true
  fi
  BG_PID=""
  if [ -n "$TMP_LOG" ] && [ -f "$TMP_LOG" ]; then
    rm -f "$TMP_LOG"
  fi
  TMP_LOG=""
}

on_exit() {
  local code=$?
  cleanup_bg
  if [ "$code" -ne 0 ]; then
    echo "" >&2
    echo "==========================================" >&2
    echo "  INSTALL FAILED at Step $STEP/$TOTAL_STEPS ($CURRENT_ACTION)" >&2
    echo "  Exit code : $code" >&2
    echo "==========================================" >&2
  fi
}

on_signal() {
  echo "" >&2
  echo "[INTERRUPTED] Installation stopped by user." >&2
  cleanup_bg
  exit 130
}

trap on_exit EXIT
trap on_signal INT TERM

fail_step() {
  local msg="$1"
  local code="${2:-1}"
  echo "" >&2
  echo "  [ERROR] $msg" >&2
  exit "$code"
}

step() {
  STEP=$((STEP + 1))
  CURRENT_ACTION="$1"
  printf "\n[%d/%d] %s\n" "$STEP" "$TOTAL_STEPS" "$1"
}

run_step_cmd() {
  local label="$1"
  shift
  CURRENT_ACTION="$label"

  echo "  -> Running: $label"
  echo "     Command: $*"

  TMP_LOG="$(mktemp)"
  "$@" >"$TMP_LOG" 2>&1 &
  BG_PID=$!

  local frames='|/-\\'
  local idx=0
  local elapsed=0
  local ticks=0

  while kill -0 "$BG_PID" 2>/dev/null; do
    local ch="${frames:$idx:1}"
    printf "\r     [%c] %s (%ds)..." "$ch" "$label" "$elapsed"
    idx=$(( (idx + 1) % ${#frames} ))
    sleep 0.25
    ticks=$((ticks + 1))
    if [ $((ticks % 4)) -eq 0 ]; then
      elapsed=$((elapsed + 1))
    fi
  done

  printf "\r%80s\r" ""

  set +e
  wait "$BG_PID"
  local status=$?
  set -e
  BG_PID=""

  if [ -s "$TMP_LOG" ]; then
    sed 's/^/     /' "$TMP_LOG"
  fi
  rm -f "$TMP_LOG"
  TMP_LOG=""

  if [ "$status" -ne 0 ]; then
    fail_step "'$label' failed with exit code $status." "$status"
  fi

  echo "  [OK] $label (${elapsed}s)"
}

mkdir -p "$APP_DIR" || fail_step "Could not create app directory: $APP_DIR" $?

step "Checking system dependencies (Python, LibreOffice, ImageMagick)"
OS="$(uname -s)"

if [ "$SKIP_SYSTEM_DEPS" -eq 1 ]; then
  echo "  [SKIP] --no-system-deps passed; skipping LibreOffice and ImageMagick."
  if ! command -v python3 >/dev/null 2>&1; then
    fail_step "python3 is required on PATH when --no-system-deps is used." 1
  fi
elif [ "$OS" = "Linux" ]; then
  HAS_LO=0
  HAS_IM=0
  command -v libreoffice >/dev/null 2>&1 && HAS_LO=1
  (command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1) && HAS_IM=1

  if [ "$HAS_LO" -eq 1 ] && [ "$HAS_IM" -eq 1 ] && command -v python3 >/dev/null 2>&1; then
    echo "  [OK] Python, LibreOffice, and ImageMagick are already installed."
  else
    echo "  Note: Installing system packages (LibreOffice can take a few minutes)..."
    if command -v apt-get >/dev/null 2>&1; then
      run_step_cmd "Update apt package index" sudo apt-get update -y
      run_step_cmd "Install Python, LibreOffice, and ImageMagick" sudo apt-get install -y python3 python3-pip python3-venv libreoffice imagemagick
    elif command -v dnf >/dev/null 2>&1; then
      run_step_cmd "Install Python, LibreOffice, and ImageMagick" sudo dnf install -y python3 python3-pip libreoffice ImageMagick
    elif command -v pacman >/dev/null 2>&1; then
      run_step_cmd "Install Python, LibreOffice, and ImageMagick" sudo pacman -Sy --noconfirm python python-pip libreoffice-fresh imagemagick
    else
      fail_step "Unsupported Linux package manager. Install Python 3.10+, LibreOffice, and ImageMagick manually, or re-run with --no-system-deps." 1
    fi
  fi
elif [ "$OS" = "Darwin" ]; then
  if ! command -v brew >/dev/null 2>&1; then
    fail_step "Homebrew is required on macOS (https://brew.sh), or re-run with --no-system-deps." 1
  fi
  if command -v libreoffice >/dev/null 2>&1 && command -v magick >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    echo "  [OK] Python, LibreOffice, and ImageMagick are already installed."
  else
    echo "  Note: Installing packages via Homebrew (this may take a few minutes)..."
    run_step_cmd "Install Python, LibreOffice, and ImageMagick via Homebrew" brew install python libreoffice imagemagick
  fi
else
  fail_step "Unsupported operating system: $OS" 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  fail_step "python3 was not found on PATH after dependency check." 1
fi
echo "  [OK] Using Python: $(command -v python3)"

step "Setting up virtual environment and installing LiteParse + MCP"
if [ ! -x "$VENV_PY" ]; then
  run_step_cmd "Create Python virtual environment" python3 -m venv "$VENV_DIR"
else
  echo "  [OK] Virtual environment already exists: $VENV_DIR"
fi

run_step_cmd "Upgrade pip" "$VENV_PY" -m pip install --upgrade pip
run_step_cmd "Install liteparse and mcp" "$VENV_PIP" install liteparse 'mcp<2'

step "Downloading OCRia-nano-1 model weights (~60-75 MB)"
if [ ! -x "$VENV_LIT" ]; then
  fail_step "lit binary was not found at '$VENV_LIT' after installing liteparse." 1
fi

run_step_cmd "Pull ocria-nano model" "$VENV_LIT" models pull ocria-nano
run_step_cmd "List installed lit models" "$VENV_LIT" models list

step "Writing local MCP server script"
cat <<'EOF' > "$SERVER_FILE" || fail_step "Failed to write $SERVER_FILE" $?
import os
import sys
from pathlib import Path
from liteparse import LiteParse
from mcp.server.fastmcp import FastMCP

# Ensure line-buffered stdout for proper JSON-RPC over stdio
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(line_buffering=True)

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
EOF

echo "  [OK] Wrote $SERVER_FILE"

printf "\n=== Setup Complete ===\n"
echo "MCP Command:"
echo "  \"$VENV_PY\" \"$SERVER_FILE\""
echo ""
echo "Optional env var in MCP config to change allowed folder:"
echo "  DOC_PARSER_ROOT=\"/path/to/allowed/folder\""
