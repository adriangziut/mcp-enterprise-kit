# MCP Enterprise Kit — Claude Code Skill

## What This Is

A pure PowerShell MCP server that connects Claude Code to any enterprise system with an API. ERP, CRM, HRIS, supply chain, service management — any system. Zero installs. Zero admin rights.

## Quick Start

1. Copy `enterprise-mcp.ps1` to a folder on your machine
2. Edit Section 1 (your system URL and auth details) and Section 2 (your table and field names)
3. Save as UTF-8 with BOM
4. Add to VS Code MCP settings
5. Open Claude Code and describe what you want to check

## Built-in Pattern: Duplicate Detection (5 Checks)

The kit ships with a duplicate detection pattern that works against any staging or transaction table:

1. Same unique ID already exists in processed records (High)
2. Same unique ID appears multiple times in the pending queue (High)
3. Same reference + amount processed under a different batch (Medium)
4. Similar amount on same reference within a date window (Low)
5. Same entity + reference + amount + date with different unique IDs (Medium — the AI-only check)

Check 5 runs as a separate pass. This is the pattern no formula catches.

## Extending

Add any tool by writing a PowerShell function that queries your API and returns text. Add it to the `$TOOLS` array and the `Invoke-Tool` dispatcher. Examples in the `examples/` folder cover finance, HR, and generic patterns.

## Security

- Authenticates as YOU with your existing credentials
- PII masked at tool boundary before reaching AI
- Reads from staging/buffer tables, not production data
- Writes create drafts requiring human approval
- No ports opened, no endpoints exposed

## Author

Adrian Gziut — Software & AI Consultant
gziutadrian@gmail.com | +44 7897 308 141 (WhatsApp) | linkedin.com/in/adrian-gziut-3631ab13b
