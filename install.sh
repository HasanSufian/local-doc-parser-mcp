#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${HOME}/.local/share/doc-parser-mcp"
VENV_DIR="${APP_DIR}/.venv"
SERVER_FILE="${APP_DIR}/doc_parser_mcp.py"

SKIP_SYSTEM_DEPS=0
for arg in "$@"; do
  case "$arg" in
    --no-system-deps) SKIP_SYSTEM_DEPS=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

TOTAL_STEPS=4
STEP=0
BG_PID=""

cleanup() {
  if [ -n "$BG_PID" ] && kill -0 "$BG_PID" 2>/dev/null; then
    kill "$BG_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

step() {
  STEP=$((STEP + 1))
  printf "\n[%d/%d] %s\n" "$STEP" "$TOTAL_STEPS" "$1"
}

run_with_heartbeat() {
  local label="$1"
  shift

  "$@" &
  BG_PID=$!

  local elapsed=0
  while kill -0 "$BG_PID" 2>/dev/null; do
    sleep 5
    elapsed=$((elapsed + 5))
    printf "  ... %s (%ds elapsed)\n" "$label" "$elapsed"
  done

  wait "$BG_PID"
  local status=$?
  BG_PID=""
  if [ "$status" -ne 0 ]; then
    return "$status"
  fi
  echo "  [OK] $label"
}

on_error() {
  echo ""
  echo "  [ERROR] Installation failed. Check the output above for details." >&2
}
trap on_error ERR

mkdir -p "$APP_DIR"

step "Checking system dependencies (Python, LibreOffice, ImageMagick)"
OS="$(uname -s)"
if [ "$SKIP_SYSTEM_DEPS" -eq 1 ]; then
  echo "  [SKIP] --no-system-deps passed; skipping LibreOffice and ImageMagick."
  if ! command -v python3 >/dev/null 2>&1; then
    echo "  [ERROR] python3 is required on PATH." >&2
    exit 1
  fi
elif [ "$OS" = "Linux" ]; then
  HAS_LO=0
  HAS_IM=0
  command -v libreoffice >/dev/null 2>&1 && HAS_LO=1
  (command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1) && HAS_IM=1

  if [ "$HAS_LO" -eq 1 ] && [ "$HAS_IM" -eq 1 ] && command -v python3 >/dev/null 2>&1; then
    echo "  [OK] Python, LibreOffice, and ImageMagick are already installed."
  else
    echo "  Installing missing system packages (LibreOffice may take a few minutes)..."
    if command -v apt-get >/dev/null 2>&1; then
      run_with_heartbeat "Updating apt package index" sudo apt-get update -y
      run_with_heartbeat "Installing Python, LibreOffice, and ImageMagick" sudo apt-get install -y python3 python3-pip python3-venv libreoffice imagemagick
    elif command -v dnf >/dev/null 2>&1; then
      run_with_heartbeat "Installing Python, LibreOffice, and ImageMagick" sudo dnf install -y python3 python3-pip libreoffice ImageMagick
    elif command -v pacman >/dev/null 2>&1; then
      run_with_heartbeat "Installing Python, LibreOffice, and ImageMagick" sudo pacman -Sy --noconfirm python python-pip libreoffice-fresh imagemagick
    else
      echo "  [ERROR] Unsupported Linux package manager. Install Python 3.10+, LibreOffice, and ImageMagick manually, or re-run with --no-system-deps." >&2
      exit 1
    fi
  fi
elif [ "$OS" = "Darwin" ]; then
  if ! command -v brew >/dev/null 2>&1; then
    echo "  [ERROR] Homebrew is required on macOS (https://brew.sh), or re-run with --no-system-deps." >&2
    exit 1
  fi
  if command -v libreoffice >/dev/null 2>&1 && command -v magick >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    echo "  [OK] Python, LibreOffice, and ImageMagick are already installed."
  else
    echo "  Installing packages via Homebrew (this may take a few minutes)..."
    run_with_heartbeat "Installing Python, LibreOffice, and ImageMagick" brew install python libreoffice imagemagick
  fi
else
  echo "  [ERROR] Unsupported OS: $OS" >&2
  exit 1
fi

step "Setting up virtual environment and installing LiteParse + MCP"
if [ ! -x "$VENV_DIR/bin/python" ]; then
  python3 -m venv "$VENV_DIR"
fi
run_with_heartbeat "Upgrading pip and installing liteparse + mcp" "$VENV_DIR/bin/pip" install --quiet --upgrade pip liteparse mcp

step "Downloading OCRia-nano-1 model weights (~60-75 MB)"
run_with_heartbeat "Pulling ocria-nano model" "$VENV_DIR/bin/lit" models pull ocria-nano
echo "  Installed models:"
"$VENV_DIR/bin/lit" models list | sed 's/^/    /'

step "Writing local MCP server script"
cat <<'EOF' > "$SERVER_FILE"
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
EOF
echo "  [OK] Wrote $SERVER_FILE"

printf "\n=== Setup Complete ===\n"
echo "MCP Command:"
echo "  \"$VENV_DIR/bin/python\" \"$SERVER_FILE\""
echo ""
echo "Optional env var in MCP config to change allowed folder:"
echo "  DOC_PARSER_ROOT=\"/path/to/allowed/folder\""
