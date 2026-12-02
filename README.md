# local-doc-parser-mcp

A local **Model Context Protocol (MCP)** server that gives AI agents (Claude Code, Cursor, Codex, and custom MCP clients) fast, offline document parsing on CPU using **LiteParse** and **OCRia-nano-1**.

Convert scanned PDFs, multi-column documents, images, and Office files into clean Markdown with preserved tables, headings, and lists—without uploading files to external APIs.

---

## Features

- **100% Local & CPU-Friendly:** Runs on CPU via ONNX Runtime using LlamaIndex's 8.1M-parameter **OCRia-nano-1** pipeline (text-line detector, script router, multilingual recognizers including Latin/Arabic/Hebrew/CJK, and LayoutNet table/layout reconstruction).
- **Multi-Format Support:** Parses PDFs, images (`.png`, `.jpg`, `.tiff`), and Office files (`.docx`, `.xlsx`, `.pptx` via LibreOffice + ImageMagick).
- **Agent-Safe Design:** Includes directory path allowlisting (`~/Documents` by default or `DOC_PARSER_ROOT`), page-range slicing (`target_pages`), chunk pagination (`offset`), and character truncation (`30,000` chars per chunk) to protect agent context windows.
- **One-Command Cross-Platform Setup:** Automated installers for Linux, macOS, and Windows with live step progress, heartbeats on slow downloads, and skip checks for already-installed tools.

---

## Quick Install

### Linux & macOS
```bash
curl -fsSL [https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.sh](https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.sh) | bash
```

To skip installing LibreOffice and ImageMagick (for example if already installed or only parsing PDFs):
```bash
curl -fsSL [https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.sh](https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.sh) | bash -s -- --no-system-deps
```

### Windows (PowerShell)
```PowerShell
irm [https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.ps1](https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.ps1) | iex
```

To skip installing LibreOffice and ImageMagick:
```PowerShell
& ([scriptblock]::Create((irm [https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.ps1](https://raw.githubusercontent.com/HasanSufian/local-doc-parser-mcp/main/install.ps1)))) -NoSystemDeps
```



> [!NOTE]
> Note: First-time installation downloads LibreOffice, ImageMagick, Python dependencies, and the `ocria-nano` weights (~60–75 MB), which may take a few minutes.




## Connect to Your AI Agent

After installation finishes, add the server to your MCP client configuration using the command printed by the installer.

### Linux / macOS
```JSON
{
  "mcpServers": {
    "local-doc-parser": {
      "command": "/home/<your-user>/.local/share/doc-parser-mcp/.venv/bin/python",
      "args": ["/home/<your-user>/.local/share/doc-parser-mcp/doc_parser_mcp.py"],
      "env": {
        "DOC_PARSER_ROOT": "/home/<your-user>/Documents"
      }
    }
  }
}
```

### Windows
```JSON
{
  "mcpServers": {
    "local-doc-parser": {
      "command": "C:\\Users\\<your-user>\\AppData\\Local\\doc-parser-mcp\\.venv\\Scripts\\python.exe",
      "args": ["C:\\Users\\<your-user>\\AppData\\Local\\doc-parser-mcp\\doc_parser_mcp.py"],
      "env": {
        "DOC_PARSER_ROOT": "C:\\Users\\<your-user>\\Documents"
      }
    }
  }
}
```

## Available MCP Tool

`parse_document`
Extracts structured Markdown from a local document.

Parameter	|Type |Default	|Description
| :--- | :--- | :--- |:---
`file_path`	| `string`	| (required)	|Path to a document inside the allowed root directory.
`target_pages`	| `string` or `null`	| `null`	|Optional page range, such as "1-5" or "1,3,7".
`dpi`	| `integer`	| `250`	|Render resolution for scanned pages (150 is faster for clean scans).
`keep_headers_footers`	| `boolean`	| `false`	|Retain repeated page headers and footers when true.
`offset`	| `integer`	| `0`	|Character offset to start returning text from for paginating long documents.



## Configuration & Security
By default, `doc_parser_mcp.py` restricts file reads to `~/Documents` (or `DOC_PARSER_ROOT` if set) and returns up to `30,000` characters per call, appending an offset hint when more text remains.

To change the default folder or chunk size directly, edit these constants in `doc_parser_mcp.py`:

```Python
ALLOWED_ROOT = Path(os.environ.get("DOC_PARSER_ROOT", str(Path.home() / "Documents")))
MAX_CHARS = 30_000
```

## Repository Structure
```Plaintext
local-doc-parser-mcp/
├── install.sh          # One-command installer for Linux and macOS
├── install.ps1         # One-command installer for Windows (PowerShell)
└── README.md           # Documentation and setup guide
```

## Licensing
- This wrapper & installer scripts: MIT (or your chosen open-source license).

- LiteParse: Licensed under the [Apache License 2.0.](https://github.com/run-llama/liteparse)

- OCRia-nano-1 model weights: Licensed separately under the [OCRia-nano-1 Model License](https://huggingface.co/llamaindex/OCRia-nano-1) (Modified Open RAIL-M: free for personal use, research, and organizations under $2M annual revenue and $2M total funding; non-competing with LlamaParse/LlamaCloud).
