# Security Architecture

## Authentication
Uses your existing corporate credentials via OAuth2 device code flow. Same permissions as your browser session. No service accounts. No new permissions.

## Data Flow
```
Enterprise System API --> PowerShell MCP Server --> Claude Code --> AI Provider API
   (your cloud/server)     (your local machine)      (VS Code)     (cloud inference)
```

## PII Protection
Mask sensitive data at the tool boundary before results reach the AI:

```powershell
$script:Mask = @{}
function Mask-Name {
    param([string]$Real)
    if (-not $script:Mask.ContainsKey($Real)) { $script:Mask[$Real] = "Entity-$(($script:Mask.Count+1).ToString('0000'))" }
    return $script:Mask[$Real]
}
```

The AI sees Entity-0001, not the real name. Reference codes, amounts, and dates pass through (not personally identifiable).

## Data Safety
- Read from staging/buffer tables, not production ledgers
- Write operations create drafts requiring human approval
- Never give write access to production data without explicit approval workflows
- Audit tool definitions regularly to ensure minimal field exposure

## Token Security
- Token cache is plain text on disk (same risk as browser cookies)
- Refresh tokens valid for days/weeks — revoke via identity provider if compromised
- No ports opened, no endpoints exposed
- MCP server runs as local subprocess via stdin/stdout
