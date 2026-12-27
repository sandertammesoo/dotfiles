# Craft apps (CADCraft, SolidCraft, GridCraft, WordCraft)

Use these tools for CAD drawings, 3D parts, spreadsheets, and Word documents. Do not install Python libraries (ezdxf, openpyxl, python-docx, pandoc) for work that these tools do.

## MCP or CLI

- Use the MCP server (`cadcraft`, `solidcraft`, `gridcraft`, `wordcraft`) to build or edit a file step by step, or when the user wants to watch the open app window.
- Use the CLI for one-shot work on a file: read, convert, render, or a scripted batch.
- Before the first `run` script, read the command catalog: `cadcraft-cli commands [FILTER]` (JSON), `gridcraft-cli commands --json --search X`, `wordcraft-cli commands --json`.

## CLI quick reference

| Task | Command |
| --- | --- |
| Summary of a DXF/DWG | `cadcraft-cli info FILE` |
| DXF/DWG to pdf, png, svg, dxf, dwg | `cadcraft-cli convert IN OUT` |
| Sheets, tables, charts of a workbook | `gridcraft-cli info FILE --json` |
| Print cells | `gridcraft-cli cat FILE --range A1:D20 --sheet S --csv` |
| Try a formula | `gridcraft-cli eval '=SUM(A1:A9)' --in FILE` |
| xlsx/csv/json/html/pdf | `gridcraft-cli convert IN OUT` |
| Plain text of a document | `wordcraft-cli text FILE` |
| docx, doc, pdf, odt, rtf, html, md, txt | `wordcraft-cli convert IN OUT` |
| Page to PNG | `wordcraft-cli render FILE OUT.png --page N` |
| Check a .docx | `wordcraft-cli validate FILE` |
| Build a 3D part from a script | `solidcraft-cli run script.json --out part.step` |

## Rules

- Before a SolidCraft `run` script, read `solidcraft-cli skill solidcraft-modeling` and its `reference.md`. Through MCP, call `skill_reference` instead.
- Check results with numbers (`info`, `inspect_*`, `query_entities`, `measure`), then render to look.
- The MCP servers drive the open app window only while ArtCraft Launcher › Settings › AI agents is on. Otherwise they run headless and the user sees nothing.
- A headless WordCraft MCP session needs `--automation-read-root` and `--automation-write-root`. In window mode, files go to `~/Documents/ArtCraft/Agents/<App>`.
