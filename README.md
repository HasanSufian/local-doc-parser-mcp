# local-doc-parser-mcp

![License](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20Windows-lightgrey)
![Python](https://img.shields.io/badge/python-3.10%2B-blue)
![MCP](https://img.shields.io/badge/MCP-compatible-green)

A local **Model Context Protocol (MCP)** server that gives AI agents (Claude Code, Cursor, Codex, Hermes, and custom MCP clients) fast, offline document parsing on CPU using **LiteParse** and **OCRia-nano-1**.

Convert scanned PDFs, multi-column documents, images, and Office files into clean Markdown with preserved tables, headings, and lists—without uploading files to external APIs.

---

## Features

- **100% Local & CPU-Friendly:** Runs on CPU via ONNX Runtime using LlamaIndex's 8.1M-parameter **OCRia-nano-1** pipeline (text-line detector, script router, multilingual recognizers including Latin/Arabic/Hebrew/CJK, and LayoutNet table/layout reconstruction).
- **Multi-Format Support:** Parses PDFs, images (`.png`, `.jpg`, `.tiff`, `.bmp`), and Office files (`.docx`, `.xlsx`, `.pptx` via LibreOffice + ImageMagick).
- **Agent-Safe Design:** Includes directory path allowlisting (`~/Documents` by default or `DOC_PARSER_ROOT`), page-range slicing (`target_pages`), chunk pagination (`offset`), and character truncation (`30,000` chars per chunk) to protect agent context windows.
- **One-Command Cross-Platform Setup:** Automated installers for Linux, macOS, and Windows with live step progress, heartbeats on slow downloads, and skip checks for already-installed tools.
- **Multilingual OCR:** Supports 80+ languages including Arabic, Hebrew, Chinese, Japanese, Korean, and RTL scripts.

---

## Quick Demo

### Input: Scanned PDF with table + Arabic + code

*(Add a demo GIF or screenshot showing input/output)*

### Output: Clean Markdown
```markdown
# Financial Report Q4 2024

## Revenue Summary

| Region | Revenue | Growth |
|--------|---------|--------|
| MENA   | $2.4M   | +18%   |
| EMEA   | $3.1M   | +12%   |
| APAC   | $1.8M   | +25%   |

## الملاحظات الهامة
هذا التقرير يوضح النمو في جميع المناطق.

## Code Snippet
```python
def calculate_growth(current, previous):
    return ((current - previous) / previous) * 100
```
```

---

## Quick Install

### Linux & macOS

- **Standard install** (includes LibreOffice + ImageMagick for Office files):
```bash
curl -fsSL https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.sh | bash
```

- **Minimal install** (PDF + images only, skips system deps):
```bash
curl -fsSL https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.sh | bash -s -- --no-system-deps
```

- **Run from cloned repo:**
```bash
git clone https://github.com/HasanSufian/local-doc-parser-mcp.git
cd local-doc-parser-mcp
bash ./install.sh
```

### Windows (PowerShell)

- **Standard install:**
```PowerShell
irm https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.ps1 | iex
```

- **Minimal install:**
```PowerShell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.ps1))) -NoSystemDeps
```

- **Run from cloned repo:**
```PowerShell
git clone https://github.com/HasanSufian/local-doc-parser-mcp.git
cd local-doc-parser-mcp
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

> [!NOTE]
> First-time installation downloads LibreOffice, ImageMagick, Python dependencies, and the `ocria-nano` weights (~60–75 MB), which may take 2–5 minutes depending on connection.

---

## Connect to Your AI Agent

After installation finishes, the installer prints the exact JSON config for your MCP client. Copy it into your client's config file.

### Hermes (this app)
```bash
# Auto-configure (run after install)
hermes config set mcp_servers.local-doc-parser.command "C:/Users/<you>/AppData/Local/doc-parser-mcp/.venv/Scripts/python.exe"
hermes config set mcp_servers.local-doc-parser.args '["C:/Users/<you>/AppData/Local/doc-parser-mcp/doc_parser_mcp.py"]'
hermes config set mcp_servers.local-doc-parser.env.DOC_PARSER_ROOT "C:/Users/<you>/Documents"
```
Then restart Hermes.

### Claude Code
```json
// ~/.claude/mcp_config.json
{
  "mcpServers": {
    "local-doc-parser": {
      "command": "/home/<you>/.local/share/doc-parser-mcp/.venv/bin/python",
      "args": ["/home/<you>/.local/share/doc-parser-mcp/doc_parser_mcp.py"],
      "env": { "DOC_PARSER_ROOT": "/home/<you>/Documents" }
    }
  }
}
```

### Cursor
```json
// ~/.cursor/mcp.json
{
  "mcpServers": {
    "local-doc-parser": {
      "command": "/home/<you>/.local/share/doc-parser-mcp/.venv/bin/python",
      "args": ["/home/<you>/.local/share/doc-parser-mcp/doc_parser_mcp.py"],
      "env": { "DOC_PARSER_ROOT": "/home/<you>/Documents" }
    }
  }
}
```

### Codex
```json
// ~/.codex/mcp_servers.json
{
  "local-doc-parser": {
    "command": "/home/<you>/.local/share/doc-parser-mcp/.venv/bin/python",
    "args": ["/home/<you>/.local/share/doc-parser-mcp/doc_parser_mcp.py"],
    "env": { "DOC_PARSER_ROOT": "/home/<you>/Documents" }
  }
}
```

### Windows paths (all clients)
```json
{
  "mcpServers": {
    "local-doc-parser": {
      "command": "C:\\\\Users\\\\<you>\\\\AppData\\\\Local\\\\doc-parser-mcp\\\\.venv\\\\Scripts\\\\python.exe",
      "args": ["C:\\\\Users\\\\<you>\\\\AppData\\\\Local\\\\doc-parser-mcp\\\\doc_parser_mcp.py"],
      "env": { "DOC_PARSER_ROOT": "C:\\\\Users\\\\<you>\\\\Documents" }
    }
  }
}
```

---

## Available MCP Tool

### `parse_document`
Extracts structured Markdown from a local document.

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `file_path` | `string` | **required** | Path to a document inside the allowed root directory. |
| `target_pages` | `string \| null` | `null` | Optional page range, e.g., `"1-5"` or `"1,3,7"`. |
| `dpi` | `integer` | `250` | Render resolution for scanned pages (150 is faster for clean scans). |
| `keep_headers_footers` | `boolean` | `false` | Retain repeated page headers/footers when true. |
| `offset` | `integer` | `0` | Character offset to start returning text from for paginating long documents. |

#### Example calls

```json
// Parse entire PDF
{"file_path": "reports/q4_financial.pdf"}

// Parse pages 2-5 only
{"file_path": "reports/q4_financial.pdf", "target_pages": "2-5"}

// Parse with lower DPI for speed
{"file_path": "scans/contract_scan.pdf", "dpi": 150}

// Paginate long document (30k chars at a time)
{"file_path": "books/manual.pdf", "offset": 0}
{"file_path": "books/manual.pdf", "offset": 30000}
```

---

## Output Examples

### Tables (preserved as Markdown)
```markdown
| Product | Price | Stock |
|---------|-------|-------|
| Widget A | $19.99 | 142 |
| Widget B | $29.99 | 87 |
```

### Arabic / RTL (properly ordered)
```markdown
## تقرير المبيعات
إجمالي المبيعات للربع الرابع وصل إلى ٢.٤ مليون دولار.
```

### Code blocks (detected and formatted)
```markdown
```python
def parse_pdf(path):
    return LiteParse().parse(path)
```
```

### Lists & headings (hierarchy preserved)
```markdown
# Main Title
## Section 1
- Item 1
- Item 2
### Subsection
1. Step one
2. Step two
```

---

## Supported Languages (OCRia-nano-1)

| Script | Languages | Status |
|--------|-----------|--------|
| Latin | English, French, Spanish, German, Italian, Portuguese, Dutch, Polish, Turkish, Vietnamese, Indonesian, etc. | ✅ Full |
| Arabic | Arabic, Persian, Urdu, Pashto, Kurdish | ✅ Full (RTL) |
| Hebrew | Hebrew, Yiddish | ✅ Full (RTL) |
| CJK | Chinese (Simp/Trad), Japanese, Korean | ✅ Full |
| Cyrillic | Russian, Ukrainian, Bulgarian, Serbian, Kazakh | ✅ Full |
| Devanagari | Hindi, Marathi, Nepali | ✅ Full |
| Thai | Thai | ✅ Full |
| Others | Greek, Armenian, Georgian, Ethiopic, etc. | ✅ Supported |

> **Note:** Mixed-script documents (e.g., Arabic + English) are handled automatically via the script router.

---

## Performance Expectations

| Document Type | Pages | Typical Time (CPU) | Memory |
|---------------|-------|-------------------|--------|
| Clean PDF (text) | 1–5 | 0.5–1.5 s | ~300 MB |
| Scanned PDF (OCR) | 1–5 | 2–5 s | ~500 MB |
| Multi-column PDF | 1–5 | 1–3 s | ~400 MB |
| Image (PNG/JPG) | 1 | 0.8–1.5 s | ~350 MB |
| DOCX/XLSX/PPTX | 1–10 | 2–6 s (includes LibreOffice conversion) | ~600 MB |

**Tips:**
- Use `dpi: 150` for clean scans → 2–3× faster
- Use `target_pages` to process only needed pages
- First run downloads model weights (~70 MB) — subsequent runs are instant

---

## Configuration & Security

By default, `doc_parser_mcp.py` restricts file reads to `~/Documents` (or `DOC_PARSER_ROOT` if set) and returns up to `30,000` characters per call, appending an offset hint when more text remains.

### Change allowed directory
```bash
# Linux/macOS
export DOC_PARSER_ROOT="/path/to/your/folder"

# Windows PowerShell
$env:DOC_PARSER_ROOT = "C:\\path\\to\\your\\folder"

# Or edit in MCP client config (see Connect section)
```

### Edit constants directly
```python
# In doc_parser_mcp.py
ALLOWED_ROOT = Path(os.environ.get("DOC_PARSER_ROOT", str(Path.home() / "Documents")))
MAX_CHARS = 30_000  # Increase for larger chunks (watch context window)
```

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| `Access denied: path must stay inside ...` | Set `DOC_PARSER_ROOT` to the folder containing your files, or move files under `~/Documents`. |
| `ModuleNotFoundError: mcp.server.fastmcp` | Run installer again — it pins `mcp<2` for FastMCP compatibility. |
| `LibreOffice not found` / Office files fail | Install LibreOffice manually, or re-run installer without `--no-system-deps`. |
| Model download fails / slow | Check internet; weights are ~70 MB from Hugging Face. Retry install. |
| High memory / OOM | Process fewer pages at a time with `target_pages`; close other apps. |
| Arabic text reversed | Known PDF text-extraction limitation (not OCR). Works correctly on images. |
| Tool call hangs / no response | Ensure `sys.stdout.reconfigure(line_buffering=True)` is in server (fixed in v0.2+). |

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                      MCP Client (Agent)                         │
│  (Claude Code, Cursor, Codex, Hermes, custom)                   │
└─────────────────────────────┬───────────────────────────────────┘
                              │ JSON-RPC over stdio
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                    local-doc-parser MCP Server                  │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  parse_document(file_path, target_pages, dpi, offset)   │   │
│  └─────────────────────────────────────────────────────────┘   │
│                              │                                  │
│                              ▼                                  │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │                    LiteParse Pipeline                   │   │
│  │  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌────────┐  │   │
│  │  │ Extract  │→ │  OCRia   │→ │ LayoutNet│→ │ Markdown│ │   │
│  │  │ (PDF/IMG)│  │  nano-1  │  │ (tables) │  │ Output  │  │   │
│  │  └──────────┘  └──────────┘  └──────────┘  └────────┘  │   │
│  └─────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                     Local Filesystem                            │
│   (restricted to DOC_PARSER_ROOT via allowlist)                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## Repository Structure

```plaintext
local-doc-parser-mcp/
├── install.sh          # One-command installer for Linux and macOS
├── install.ps1         # One-command installer for Windows (PowerShell)
├── doc_parser_mcp.py   # MCP server (generated by installer)
├── README.md           # This file
└── LICENSE             # MIT License
```

---

## Contributing

1. Fork the repo
2. Create a feature branch: `git checkout -b feature/amazing-feature`
3. Commit changes: `git commit -m 'Add amazing feature'`
4. Push: `git push origin feature/amazing-feature`
5. Open a Pull Request

**Ideas for contributions:**
- Add support for more output formats (JSON, HTML)
- Improve Arabic/RTL handling in PDF text layer
- Add batch processing CLI
- Benchmark suite for different document types
- Docker image for containerized deployment

---

## License

- **This wrapper & installer scripts:** MIT License — see [LICENSE](LICENSE)
- **LiteParse:** [Apache License 2.0](https://github.com/run-llama/liteparse/blob/main/LICENSE)
- **OCRia-nano-1 model weights:** [OCRia-nano-1 Model License](https://huggingface.co/llamaindex/OCRia-nano-1) (Modified Open RAIL-M: free for personal use, research, and organizations under $2M annual revenue / $2M total funding; non-competing with LlamaParse/LlamaCloud)

---

## Acknowledgments

- [LlamaIndex](https://github.com/run-llama) for LiteParse and OCRia-nano-1
- [Model Context Protocol](https://modelcontextprotocol.io) for the open standard
- Contributors and testers

---

**Star ⭐ this repo if it helps you build local document parsing into your agents!**