# MCP Enterprise Kit - Claude Code Context

## What This Project Does

PowerShell MCP server connecting Claude Code to your enterprise system via API. Authenticates via OAuth2 device code flow. No installs, no admin rights.

## Available Tools

### scan_duplicates
Scans staging/transaction table for duplicates using 5 checks in 2 passes.

Pass 1 (Checks 1-4): ID-based and reference-based matching.
Pass 2 (Check 5): Same entity + reference + amount + date with different IDs. The pattern formulas cannot detect.

### list_errors
Lists records stuck in error status.

## Daily Prompt

```
Scan for duplicates looking back 90 days with a 3 day date window.
Tell me total findings at each risk level, value at risk, what action to take on each High finding, highlight any Check 5 matches, list top vendors and references by finding count, confirm CSV location, list any errors, and compare against previous scan if available.
```

## Setup

1. Edit Section 1 of enterprise-mcp.ps1 with your system details
2. Edit Section 2 with your table and field names
3. Save as UTF-8 with BOM
4. Add to VS Code MCP settings
5. Run the daily prompt — first time authenticates via device code
