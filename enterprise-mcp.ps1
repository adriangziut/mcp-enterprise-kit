# ============================================================================
# enterprise-mcp.ps1 - Enterprise MCP Server (v1.0)
#
# Pure PowerShell MCP server for Claude Code.
# Connects to any enterprise system with an OData V4 or REST API.
# No installs, no app registrations, no admin rights.
#
# ENCODING: Save as UTF-8 with BOM (EF BB BF) for PowerShell 5.1.
#
# UPDATE Section 1 (your system) and Section 2 (your fields) before first run.
# ============================================================================

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ============================================================================
# SECTION 1: YOUR SYSTEM - UPDATE THESE
# ============================================================================

$TENANT_ID   = "YOUR-TENANT-ID"
$ENVIRONMENT = "Production"
$COMPANY     = "Your Company"
$COMPANY_ENC = [Uri]::EscapeDataString($COMPANY)

$API_BASE = "https://api.businesscentral.dynamics.com/v2.0/$TENANT_ID/$ENVIRONMENT/ODataV4/Company('$COMPANY_ENC')"
# For other systems, replace with your base API URL:
# SAP: "https://your-sap-instance.com/sap/opu/odata/sap/"
# Oracle: "https://your-oracle.com/fscmRestApi/resources/"
# NetSuite: "https://your-account.suitetalk.api.netsuite.com/services/rest/"

$AUTH_SCOPE    = "https://api.businesscentral.dynamics.com/.default"
# The .default scope is required for device code flow with public clients.
# It grants the same permissions your user account already has - nothing more.

# Azure CLI public client ID - pre-approved in every Azure/Entra tenant.
# This is NOT a secret. It is a well-known, Microsoft-published client ID
# used by Azure CLI, PowerShell Az module, and other first-party tools.
# Using it means you do not need to create an app registration.
$AUTH_CLIENT   = "04b07795-8ddb-461a-bbee-02f9e1bf7b46"

# Token cache stores access and refresh tokens as plain text JSON.
# Same security model as browser cookies or Azure CLI token cache.
# Protect this file as you would any saved credential.
# If your machine is compromised, revoke access via your identity provider.
$TOKEN_CACHE   = "$PSScriptRoot\token_cache.json"

$script:Token  = $null
$script:Expiry = [datetime]::MinValue
$REPORT_FOLDER = "$PSScriptRoot\reports"
if (-not (Test-Path $REPORT_FOLDER)) { New-Item -ItemType Directory -Path $REPORT_FOLDER -Force | Out-Null }
$LOG_FILE = "$PSScriptRoot\activity.log"

# ============================================================================
# SECTION 2: YOUR TABLE AND FIELDS - UPDATE THESE
# ============================================================================

$T_ENTITY  = "Your_Table_WebService"    # OData entity name
$T_KEY     = "Entry_No"                  # Primary key
$T_STATUS  = "Status"                    # Status field
$T_ERROR   = "Error_Message"             # Error message
$T_ENTITY1 = "Vendor_No"                # Entity reference (vendor, customer, employee, etc)
$T_AMOUNT  = "Amount"                    # Amount or quantity
$T_DATE    = "Document_Date"             # Date field
$T_TXID    = "Transaction_ID"            # Unique transaction/record ID
$T_REF     = "Reference"                 # Reference number (claim, order, ticket, etc)
$T_CASE    = "Case_ID"                   # Case/group identifier
$T_BATCH   = "Batch_ID"                  # Batch/payment group
$T_POSTED  = "Posted_Doc_No"             # Posted document number

$S_PENDING = "New"                       # Status: awaiting processing
$S_VALID   = "Valid"                      # Status: validated
$S_DONE    = "Posted"                     # Status: processed
$S_CLOSED  = "Paid"                      # Status: closed/completed
$S_ERROR   = "Error"                     # Status: error

# ============================================================================
# SECTION 3: LOGGING
# ============================================================================

function Write-Activity {
    param([string]$Phase, [string]$Message, [string]$Status = "RUNNING")
    $ts = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $entry = @{timestamp=$ts;phase=$Phase;message=$Message;status=$Status} | ConvertTo-Json -Compress
    try { Add-Content -Path $LOG_FILE -Value $entry -ErrorAction SilentlyContinue } catch {}
    [Console]::Error.WriteLine("[mcp] [$Phase] $Message")
}

# ============================================================================
# SECTION 4: AUTHENTICATION (OAuth2 Device Code)
# ============================================================================

function Get-Token {
    if ($script:Token -and $script:Expiry -gt (Get-Date).AddMinutes(2)) { return $script:Token }
    if (Test-Path $TOKEN_CACHE) {
        try {
            $c = Get-Content $TOKEN_CACHE -Raw | ConvertFrom-Json
            $e = [datetime]::Parse($c.expires_at)
            if ($e -gt (Get-Date).AddMinutes(2)) {
                $script:Token=$c.access_token; $script:Expiry=$e
                Write-Activity -Phase "AUTH" -Message "Token from cache" -Status "OK"; return $script:Token
            }
            if ($c.PSObject.Properties['refresh_token'] -and $c.refresh_token) {
                try {
                    $r = Invoke-RestMethod -Method POST -Uri "https://login.microsoftonline.com/$TENANT_ID/oauth2/v2.0/token" -Body @{client_id=$AUTH_CLIENT;grant_type="refresh_token";refresh_token=$c.refresh_token;scope=$AUTH_SCOPE} -ContentType "application/x-www-form-urlencoded"
                    $ne=(Get-Date).AddSeconds($r.expires_in-60)
                    $co=@{access_token=$r.access_token;expires_at=$ne.ToString("o")}
                    if($r.PSObject.Properties['refresh_token'] -and $r.refresh_token){$co.refresh_token=$r.refresh_token}elseif($c.refresh_token){$co.refresh_token=$c.refresh_token}
                    $co|ConvertTo-Json|Set-Content $TOKEN_CACHE -Force
                    $script:Token=$r.access_token;$script:Expiry=$ne
                    Write-Activity -Phase "AUTH" -Message "Refreshed" -Status "OK"; return $script:Token
                } catch { Write-Activity -Phase "AUTH" -Message "Refresh failed" -Status "WARN" }
            }
        } catch { Write-Activity -Phase "AUTH" -Message "Cache error" -Status "WARN" }
    }
    $dc = Invoke-RestMethod -Method POST -Uri "https://login.microsoftonline.com/$TENANT_ID/oauth2/v2.0/devicecode" -Body @{client_id=$AUTH_CLIENT;scope=$AUTH_SCOPE} -ContentType "application/x-www-form-urlencoded"
    [Console]::Error.WriteLine("`n  AUTH REQUIRED: Go to $($dc.verification_uri) and enter code $($dc.user_code)`n")
    $pb=@{client_id=$AUTH_CLIENT;grant_type="urn:ietf:params:oauth:grant-type:device_code";device_code=$dc.device_code}
    $iv=if($dc.interval){$dc.interval}else{5}
    $to=(Get-Date).AddSeconds($dc.expires_in)
    while((Get-Date)-lt$to){Start-Sleep $iv;try{$r=Invoke-RestMethod -Method POST -Uri "https://login.microsoftonline.com/$TENANT_ID/oauth2/v2.0/token" -Body $pb -ContentType "application/x-www-form-urlencoded";$ne=(Get-Date).AddSeconds($r.expires_in-60);$co=@{access_token=$r.access_token;expires_at=$ne.ToString("o")};if($r.PSObject.Properties['refresh_token']-and$r.refresh_token){$co.refresh_token=$r.refresh_token};$co|ConvertTo-Json|Set-Content $TOKEN_CACHE -Force;$script:Token=$r.access_token;$script:Expiry=$ne;Write-Activity -Phase "AUTH" -Message "OK" -Status "OK";return $script:Token}catch{$et="";if($_ -and $_.ErrorDetails -and $_.ErrorDetails.Message){$et=$_.ErrorDetails.Message};if($et-match"authorization_pending"){continue};if($et-match"slow_down"){$iv+=2;continue};throw "Auth failed: $et"}}
    throw "Device code timed out"
}

# ============================================================================
# SECTION 5: API HELPERS
# ============================================================================

function Invoke-API {
    param([string]$Entity,[string]$Select="",[string]$Filter="",[string]$OrderBy="",[int]$Top=0)
    $token=Get-Token; $url="$API_BASE/$Entity"; $qp=@()
    if($Select){$qp+="`$select=$Select"};if($Filter){$qp+="`$filter=$Filter"}
    if($OrderBy){$qp+="`$orderby=$OrderBy"};if($Top-gt0){$qp+="`$top=$Top"}
    if($qp.Count-gt0){$url+="?"+($qp-join"&")}
    $h=@{"Authorization"="Bearer $token";"Accept"="application/json"}
    Write-Activity -Phase "API" -Message "GET $Entity..."
    $all=@();$pg=$url;$pc=0;$maxPages=100
    while($pg -and $pc -lt $maxPages){$pc++;try{$r=Invoke-RestMethod -Method GET -Uri $pg -Headers $h}catch{return "ERROR: API query failed. Check entity name and field names."};if($r.value){$all+=$r.value};$nl=$null;if($r.PSObject.Properties['@odata.nextLink']){$nl=$r.'@odata.nextLink'};if($nl){$pg=$nl}else{$pg=$null}}
    if($pc -ge $maxPages){Write-Activity -Phase "API" -Message "WARNING: Hit $maxPages page limit. Results may be incomplete." -Status "WARN"}
    Write-Activity -Phase "API" -Message "$($all.Count) records ($pc pages)" -Status "OK"
    return ($all|ConvertTo-Json -Depth 10)
}

function Invoke-APIWrite {
    param([string]$Entity, [hashtable]$Body, [string]$Method = "POST", [string]$Key = "")
    $token = Get-Token
    $url = if ($Key) { "$API_BASE/$Entity('$Key')" } else { "$API_BASE/$Entity" }
    $headers = @{ "Authorization"="Bearer $token"; "Content-Type"="application/json"; "Accept"="application/json"; "If-Match"="*" }
    Write-Activity -Phase "API" -Message "$Method $Entity..."
    try {
        $jsonBody = $Body | ConvertTo-Json -Depth 5
        $response = Invoke-RestMethod -Method $Method -Uri $url -Headers $headers -Body $jsonBody
        Write-Activity -Phase "API" -Message "$Method OK" -Status "OK"
        return ($response | ConvertTo-Json -Depth 5)
    } catch {
        $detail = ""; if ($_ -and $_.ErrorDetails -and $_.ErrorDetails.Message) { $detail = $_.ErrorDetails.Message }
        $errMsg = "ERROR: API write failed. Check entity name, field names, and permissions."
        if ($detail) { $errMsg += " | $detail" }
        Write-Activity -Phase "API" -Message $errMsg -Status "ERROR"
        return $errMsg
    }
}

# ============================================================================
# SECTION 6: DUPLICATE SCANNER (5 CHECKS, 2 PASSES)
# ============================================================================

function Invoke-DuplicateScan {
    param([int]$DaysBack=90,[int]$DateWindow=3)
    # Issue 6: Input validation
    if ($DaysBack -lt 1) { $DaysBack = 1 }
    if ($DaysBack -gt 365) { $DaysBack = 365 }
    if ($DateWindow -lt 1) { $DateWindow = 1 }
    if ($DateWindow -gt 30) { $DateWindow = 30 }

    Write-Activity -Phase "SCAN" -Message "Starting scan (${DaysBack}d back)..."
    $sel="$T_KEY,$T_STATUS,$T_ENTITY1,$T_AMOUNT,$T_DATE,$T_TXID,$T_REF,$T_CASE,$T_BATCH,$T_POSTED,$T_ERROR"
    $cut=(Get-Date).AddDays(-$DaysBack).ToString("yyyy-MM-dd")
    $json=Invoke-API -Entity $T_ENTITY -Select $sel -Filter "$T_DATE ge $cut" -OrderBy "$T_KEY desc"
    if($json-match"^ERROR:"){return $json}
    $all=$json|ConvertFrom-Json;if(-not $all -or $all.Count-eq0){return "No records found."}
    $pend=@($all|Where-Object{$_.$T_STATUS-eq$S_PENDING -or $_.$T_STATUS-eq$S_VALID})
    $done=@($all|Where-Object{$_.$T_STATUS-eq$S_DONE -or $_.$T_STATUS-eq$S_CLOSED})
    $pc=$pend.Count;$dc=$done.Count;if($pc-eq0){return "No pending records to scan."}

    $dTx=@{};$dRef=@{};foreach($p in $done){$tx=$p.$T_TXID;if($tx){$dTx[$tx]=$p};$rf=$p.$T_REF;if($rf -and $rf.Trim()-ne""){if(-not $dRef.ContainsKey($rf)){$dRef[$rf]=@()};$dRef[$rf]+=$p}}
    $pTx=@{};foreach($p in $pend){$tx=$p.$T_TXID;if($tx){if(-not $pTx.ContainsKey($tx)){$pTx[$tx]=@()};$pTx[$tx]+=$p}}

    # Issue 7: Safe date extraction helper
    function Get-SafeDateStr($dateVal) {
        $s = "$dateVal"
        if ($s.Length -ge 10) { return $s.Substring(0, 10) }
        return $s
    }

    $finds=@();$seen=@{};$si=0
    foreach($r in $pend){$si++;$rk=$r.$T_KEY;$rv=$r.$T_ENTITY1;$ra=[double]$r.$T_AMOUNT;$rd=$r.$T_DATE;$rt=$r.$T_TXID;$rc=$r.$T_REF;$rb=$r.$T_BATCH
        if($si%50-eq0){Write-Activity -Phase "SCAN" -Message "Pass 1: $si/$pc..."}
        if($rt -and $dTx.ContainsKey($rt)){$m=$dTx[$rt];$finds+=@{L="High";P="SAME_ID_PROCESSED";K=$rk;TX=$rt;E=$rv;A=$ra;R=$rc;B=$rb;MK=$m.$T_KEY;MP=$m.$T_POSTED;D="ID $rt already processed as $($m.$T_KEY)."};continue}
        if($rt -and -not $seen.ContainsKey($rt)){$st=$pTx[$rt];if($st -and $st.Count-gt1){$o=($st|Where-Object{$_.$T_KEY-ne$rk}|ForEach-Object{$_.$T_KEY})-join", ";$finds+=@{L="High";P="DUPLICATE_ID_PENDING";K=$rk;TX=$rt;E=$rv;A=$ra;R=$rc;B=$rb;MK=$o;MP="";D="ID $rt appears $($st.Count) times in queue."};$seen[$rt]=$true}}
        $hc=$rc -and $rc.Trim()-ne""
        if($hc -and $ra-gt0 -and $dRef.ContainsKey($rc)){$cm=@($dRef[$rc]|Where-Object{[double]$_.$T_AMOUNT-eq$ra -and $_.$T_BATCH-ne$rb});if($cm.Count-gt0){$bm=$cm[0];$finds+=@{L="Medium";P="REF_AMOUNT_REPROCESSED";K=$rk;TX=$rt;E=$rv;A=$ra;R=$rc;B=$rb;MK=$bm.$T_KEY;MP=$bm.$T_POSTED;D="Ref $rc for $ra already processed under different batch."}}}
        # Issue 8: Guard against division by zero - check both amounts > 0
        if($hc -and $ra-gt0 -and $dRef.ContainsKey($rc)){$rdp=$null;try{$rdp=[datetime]::Parse($rd)}catch{};if($rdp){$nm=@($dRef[$rc]|Where-Object{$pa=[double]$_.$T_AMOUNT;$pd=$null;try{$pd=[datetime]::Parse($_.$T_DATE)}catch{};$pa-ne$ra -and $pa-gt0 -and $ra-gt0 -and $pd -and [Math]::Abs($pa-$ra)/$ra-le0.05 -and [Math]::Abs(($pd-$rdp).TotalDays)-le$DateWindow});if($nm.Count-gt0){$n=$nm[0];$finds+=@{L="Low";P="SIMILAR_AMOUNT";K=$rk;TX=$rt;E=$rv;A=$ra;R=$rc;B=$rb;MK=$n.$T_KEY;MP=$n.$T_POSTED;D="Similar amount on same ref within $DateWindow days."}}}}
    }

    Write-Activity -Phase "SCAN" -Message "Pass 2: Check 5..."
    # Issue 7: Use safe date extraction
    $pComp=@{};foreach($p in $pend){$cl=$p.$T_REF;if($cl -and $cl.Trim()-ne"" -and [double]$p.$T_AMOUNT-ne0){$ds=Get-SafeDateStr $p.$T_DATE;$ck="$($p.$T_ENTITY1)|$cl|$([double]$p.$T_AMOUNT)|$ds";if(-not $pComp.ContainsKey($ck)){$pComp[$ck]=@()};$pComp[$ck]+=$p}}
    $dComp=@{};foreach($p in $done){$cl=$p.$T_REF;if($cl -and $cl.Trim()-ne""){$ds=Get-SafeDateStr $p.$T_DATE;$ck="$($p.$T_ENTITY1)|$cl|$([double]$p.$T_AMOUNT)|$ds";if(-not $dComp.ContainsKey($ck)){$dComp[$ck]=@()};$dComp[$ck]+=$p}}
    $doneC=@{}
    foreach($ck in $pComp.Keys){$g=$pComp[$ck];$ut=@($g|ForEach-Object{$_.$T_TXID}|Sort-Object -Unique)
        if($ut.Count-gt1){$f1=$ut[0];foreach($e in $g){if($e.$T_TXID-ne$f1 -and -not $doneC.ContainsKey("$($e.$T_KEY)-5a")){$fe=($g|Where-Object{$_.$T_TXID-eq$f1}|Select-Object -First 1);$finds+=@{L="Medium";P="SAME_DETAILS_DIFF_ID_PENDING";K=$e.$T_KEY;TX=$e.$T_TXID;E=$e.$T_ENTITY1;A=[double]$e.$T_AMOUNT;R=$e.$T_REF;B=$e.$T_BATCH;MK=$fe.$T_KEY;MP="";D="Same entity, ref, amount, date as pending $($fe.$T_KEY) but different ID."};$doneC["$($e.$T_KEY)-5a"]=$true}}}
        if($dComp.ContainsKey($ck)){$pg=$dComp[$ck];foreach($e in $g){$pd=@($pg|Where-Object{$_.$T_TXID-ne$e.$T_TXID});if($pd.Count-gt0 -and -not $doneC.ContainsKey("$($e.$T_KEY)-5b")){$pm=$pd[0];$finds+=@{L="Medium";P="SAME_DETAILS_DIFF_ID_PROCESSED";K=$e.$T_KEY;TX=$e.$T_TXID;E=$e.$T_ENTITY1;A=[double]$e.$T_AMOUNT;R=$e.$T_REF;B=$e.$T_BATCH;MK=$pm.$T_KEY;MP=$pm.$T_POSTED;D="Same entity, ref, amount, date as processed $($pm.$T_KEY) but different ID. Highly suspicious."};$doneC["$($e.$T_KEY)-5b"]=$true}}}}

    $h2=@($finds|Where-Object{$_.L-eq"High"}).Count;$m2=@($finds|Where-Object{$_.L-eq"Medium"}).Count;$l2=@($finds|Where-Object{$_.L-eq"Low"}).Count
    Write-Activity -Phase "SCAN" -Message "$h2 High, $m2 Medium, $l2 Low" -Status "DONE"
    $csv="$REPORT_FOLDER\scan_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
    $ln=@('"Level","Pattern","Key","TxID","Entity","Amount","Reference","Match","Detail"')
    foreach($f in($finds|Sort-Object{switch($_.L){"High"{0}"Medium"{1}"Low"{2}}})){$d="$($f.D)"-replace'"','""';$ln+="""$($f.L)"",""$($f.P)"",""$($f.K)"",""$($f.TX)"",""$($f.E)"",""$($f.A)"",""$($f.R)"",""$($f.MK)"",""$d"""}
    $ln-join"`r`n"|Set-Content $csv -Force -Encoding UTF8
    @{date=(Get-Date -Format "yyyy-MM-dd");time=(Get-Date -Format "HH:mm");pending=$pc;processed=$dc;high=$h2;medium=$m2;low=$l2;total=$finds.Count}|ConvertTo-Json|Set-Content "$REPORT_FOLDER\summary_$(Get-Date -Format 'yyyy-MM-dd').json" -Force
    $rpt=@("=== SCAN RESULTS ===";"Scanned: $pc pending vs $dc processed (last $DaysBack days)";"Findings: $h2 High, $m2 Medium, $l2 Low";"CSV: $csv";"")
    foreach($lv in @("High","Medium","Low")){$lf=@($finds|Where-Object{$_.L-eq$lv});if($lf.Count-gt0){$rpt+="--- $($lv.ToUpper()) ---";foreach($f in $lf){$rpt+="$($f.K) | $($f.E) | $($f.A) | $($f.P)";$rpt+="  $($f.D)";$rpt+=""}}}
    if($finds.Count-eq0){$rpt+="CLEAN - No issues detected across all 5 checks."}
    return($rpt-join"`n")
}

# ============================================================================
# SECTION 7: TOOLS + DISPATCHER
# ============================================================================

$TOOLS=@(
    @{name="scan_duplicates";description="Scans staging table for duplicates using 5 checks. Check 5 catches patterns formulas cannot detect.";inputSchema=@{type="object";properties=@{days_back=@{type="integer";description="Days of history. Default 90.";default=90};date_window=@{type="integer";description="Days tolerance for Check 4. Default 3.";default=3}};required=@()}},
    @{name="list_errors";description="Lists records in Error status.";inputSchema=@{type="object";properties=@{};required=@()}}
)

function Invoke-Tool{param([string]$ToolName,[hashtable]$ToolArgs)
    switch($ToolName){
        "scan_duplicates"{$db=if($ToolArgs.days_back){[int]$ToolArgs.days_back}else{90};$dw=if($ToolArgs.date_window){[int]$ToolArgs.date_window}else{3};return Invoke-DuplicateScan -DaysBack $db -DateWindow $dw}
        "list_errors"{$sel="$T_KEY,$T_STATUS,$T_ERROR,$T_ENTITY1,$T_AMOUNT,$T_TXID,$T_REF";$d=Invoke-API -Entity $T_ENTITY -Filter "$T_STATUS eq '$S_ERROR'" -Select $sel -OrderBy "$T_KEY desc" -Top 500;if($d-match"^ERROR:"){return $d};$e=$d|ConvertFrom-Json;if(-not $e -or @($e).Count-eq0){return "No errors."};$r=@("=== ERRORS ===";"Count: $(@($e).Count)";"");foreach($x in $e){$r+="$($x.$T_KEY) | $($x.$T_ENTITY1) | $($x.$T_AMOUNT) | $($x.$T_ERROR)";$r+=""};return($r-join"`n")}
        default{return "ERROR: Unknown tool '$ToolName'"}
    }
}

# ============================================================================
# SECTION 8: MCP STDIO LOOP
# ============================================================================

Write-Activity -Phase "MCP" -Message "Enterprise MCP Server starting..." -Status "STARTING"
$reader=[System.IO.StreamReader]::new([Console]::OpenStandardInput())
$writer=[System.IO.StreamWriter]::new([Console]::OpenStandardOutput())
$writer.AutoFlush=$true
function Send-R{param($Id,$Result);$writer.WriteLine((@{jsonrpc="2.0";id=$Id;result=$Result}|ConvertTo-Json -Depth 20 -Compress))}
function Send-E{param($Id,[int]$Code,[string]$Msg);$writer.WriteLine((@{jsonrpc="2.0";id=$Id;error=@{code=$Code;message=$Msg}}|ConvertTo-Json -Depth 5 -Compress))}
while($true){$line=$reader.ReadLine();if($null-eq$line){break};$line=$line.Trim();if($line-eq""){continue};try{$msg=$line|ConvertFrom-Json}catch{continue};$method=$msg.method;$id=$null;if($msg.PSObject.Properties['id']){$id=$msg.id};if($null-eq$id -and $method-ne"initialize"){continue}
    switch($method){"initialize"{Send-R $id @{protocolVersion="2024-11-05";capabilities=@{tools=@{}};serverInfo=@{name="enterprise-mcp";version="1.0.0"}}}"notifications/initialized"{}"tools/list"{Send-R $id @{tools=$TOOLS}}"tools/call"{$tn=$msg.params.name;$ta=@{};if($msg.params.PSObject.Properties['arguments']-and$msg.params.arguments){foreach($p in $msg.params.arguments.PSObject.Properties){$ta[$p.Name]=$p.Value}};try{$res=Invoke-Tool -ToolName $tn -ToolArgs $ta;Send-R $id @{content=@(@{type="text";text=[string]$res})}}catch{Send-R $id @{content=@(@{type="text";text="ERROR: $($_.Exception.Message)"});isError=$true}}}"ping"{Send-R $id @{}}default{if($null-ne$id){Send-E $id -32601 "Method not found: $method"}}}}
$reader.Close();$writer.Close()
