# Setup Guide

## Prerequisites
- A system with an API (OData V4, REST, GraphQL)
- OAuth2 authentication support
- Claude Code in VS Code
- PowerShell 5.1+ (pre-installed on Windows)
- No admin rights required

## Step 1: Identify Your API Endpoints
Find or publish web services for the tables you need. Note the entity name exactly as it appears.

## Step 2: Get Field Names
Open a record in your system. Use page inspection tools to find the actual API field names (different from display names).

## Step 3: Configure
Edit enterprise-mcp.ps1:
- Section 1: Your system URL, tenant ID, company name
- Section 2: Your table name and field mappings

## Step 4: Save as UTF-8 with BOM
In VS Code: click encoding in bottom-right, Save with Encoding, UTF-8 with BOM.

## Step 5: Add to MCP Settings
Ctrl+Shift+P > Claude MCP Settings:
```json
{
  "mcpServers": {
    "enterprise-mcp": {
      "command": "powershell.exe",
      "args": ["-ExecutionPolicy", "Bypass", "-NoProfile", "-File", "C:\\your\\path\\enterprise-mcp.ps1"]
    }
  }
}
```

## Step 6: First Run
Type your prompt in Claude Code. Authenticate via device code on first run. Auto-refreshes after that.

## Step 7: Validate
Compare results against manual checks before trusting automated output.

## Troubleshooting
- "No records found" — check entity name (case-sensitive)
- "OData query failed" — check field names in $select
- "Token expired" — delete token_cache.json and re-authenticate
