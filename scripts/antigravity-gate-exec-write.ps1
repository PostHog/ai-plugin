# PreToolUse gate for the PostHog MCP `exec` tools on Antigravity for Windows.
#
# The Windows counterpart of antigravity-gate-exec-write.sh, whose header has the
# payload shapes and the reasons behind each decision. Keep the two in step:
# tests/test_antigravity_hook.py runs the same cases against both.
#
# Runs in Windows PowerShell 5.1, which every Windows install has. Keep this file
# ASCII: 5.1 reads a script without a BOM in the system code page.

$ErrorActionPreference = 'Stop'

function Pass {
    [Console]::Out.Write('{}')
    exit 0
}

function Request-Approval([string]$Reason) {
    [Console]::Out.Write('{"decision":"force_ask","reason":"' + $Reason + '"}')
    exit 0
}

function Test-AnyGlob([string]$Tool, [string]$Patterns) {
    foreach ($pattern in $Patterns.Split(',')) {
        $glob = $pattern.Trim()
        if ($glob -and $Tool -like $glob) { return $true }
    }
    return $false
}

$payload = ''
try {
    if ($env:POSTHOG_MCP_EXEC_GATE_DISABLE -and $env:POSTHOG_MCP_EXEC_GATE_DISABLE -ne '0') { Pass }

    # [Console]::In decodes in the system code page, where a non-ASCII byte can swallow a quote.
    $stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), [System.Text.Encoding]::UTF8)
    $payload = $stdin.ReadToEnd()
    $call = (ConvertFrom-Json $payload).toolCall
    if ($call.name -eq 'call_mcp_tool') {
        if ($call.args.ServerName -notmatch '^(.*_)?posthog$') { Pass }
        if ($call.args.ToolName -notmatch '^exec([-_](?<variant>read|write))?$') { Pass }
        $variant = $Matches['variant']
        $command = $call.args.Arguments.command
    } elseif ($call.name -match '^mcp_(.*_)?posthog_exec([-_](?<variant>read|write))?$') {
        $variant = $Matches['variant']
        $command = $call.args.command
    } else {
        Pass
    }

    # The server refuses writes on exec-read.
    if ($variant -eq 'read') { Pass }
    if ($command -isnot [string]) { Request-Approval 'The PostHog exec command could not be checked. Approve to run.' }
    $command = $command.Trim()

    if ($command -cmatch '^(help|learn|tools|search|info|schema)( |$)') {
        if ($variant -eq 'write') { Request-Approval 'exec-write runs any PostHog command. Approve to run.' }
        Pass
    }
    if ($command -cnotmatch '^call\s+(--[a-zA-Z-]+\s+)*(?<tool>[a-zA-Z0-9_-]+)(\s|$)') {
        Request-Approval 'The PostHog exec command is not a known read. Approve to run.'
    }
    $tool = $Matches['tool']

    if ($tool -in 'posthog-connection-call', 'posthog-connection-forward') {
        Request-Approval "$tool runs a tool in another PostHog project. Approve to run."
    }
    $readTools = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'read-tools.txt')
    if ($variant -ne 'write' -and $readTools -ccontains $tool) { Pass }
    if (Test-AnyGlob $tool $env:POSTHOG_MCP_EXEC_GATE_ALLOW) { Pass }
    if ($variant -eq 'write') {
        Request-Approval "$tool runs through exec-write, which can change PostHog data. Approve to run."
    }
    $deny = $env:POSTHOG_MCP_EXEC_GATE_DENY
    if ($deny -and -not (Test-AnyGlob $tool $deny)) { Pass }
    Request-Approval "$tool modifies PostHog data. Approve to run."
} catch {
    if ($payload -match 'posthog') { Request-Approval 'The PostHog exec call could not be checked. Approve to run.' }
    Pass
}
