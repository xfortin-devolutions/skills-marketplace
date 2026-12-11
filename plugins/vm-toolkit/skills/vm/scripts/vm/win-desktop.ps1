# win-desktop.ps1: runs a PowerShell script in the Windows guest's signed-in desktop session, from an SSH session.
# SSH lands in session 0, which has no desktop: a window it opens never shows, and UI Automation there sees no app. An
# Interactive scheduled task runs in the user's own session instead (what the RDM target's launch.ps1 does for RDM).
# The Windows counterpart of the Linux guest's vmt-desktop (golden/linux-guest.sh).
#
# Sent ahead of a caller's script (vmssh -), it defines one function:
#   Invoke-InDesktop -Script <text> [-TimeoutSeconds <n>]
# It prints what the script wrote (every stream) and leaves its exit code in $DesktopExit: the script's `exit <n>`, 1 when
# it threw, 124 when it ran past the timeout, 3 when there is no desktop session (autologon stopped at the sign-in
# screen). Callers end with `exit $DesktopExit`.
# conhost --headless: the job's console never opens a window, so it takes no focus from the app it drives. Processes the
# script starts (Start-Process) outlive it.
function Invoke-InDesktop([string]$Script, [int]$TimeoutSeconds = 120) {
    $global:DesktopExit = 1
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $user = $env:USERNAME
    if (-not (query user 2>&1 | Select-String -Quiet "\b$user\b")) {
        Write-Output "no desktop session for ${user}: autologon failed, see the screen (vmt guest <vm> app shot)"
        $global:DesktopExit = 3
        return
    }
    $dir = Join-Path $env:LOCALAPPDATA 'vmt-desktop'
    New-Item -ItemType Directory -Force $dir | Out-Null
    # A job that timed out writes its output and code after the cleanup below: drop what earlier calls left.
    Get-ChildItem $dir -File | Where-Object { $_.LastWriteTime -lt (Get-Date).AddHours(-1) } | Remove-Item -Force -ErrorAction SilentlyContinue
    $id = [guid]::NewGuid().ToString('N').Substring(0, 12)
    $job = Join-Path $dir "job-$id.ps1"
    $out = Join-Path $dir "out-$id.txt"
    $code = Join-Path $dir "code-$id.txt"
    # With a BOM: Windows PowerShell 5.1 reads a script without one in the ANSI code page.
    [IO.File]::WriteAllText($job, $Script, (New-Object Text.UTF8Encoding $true))
    $wrapper = @"
`$global:LASTEXITCODE = 0
try { & '$job' *>&1 | Out-File -Encoding utf8 -Width 4096 '$out'; `$c = [int]`$global:LASTEXITCODE }
catch { `$_ | Out-String | Out-File -Append -Encoding utf8 -Width 4096 '$out'; `$c = 1 }
Set-Content -Path '$code.tmp' -Value `$c
Move-Item -Force '$code.tmp' '$code'
exit `$c
"@
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($wrapper))
    $task = "vmt-desktop-$id"
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' `
        -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Seconds ($TimeoutSeconds + 60)) `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances Parallel
    Register-ScheduledTask -TaskName $task -Action $action -Principal $principal -Settings $settings -Force | Out-Null
    try {
        Start-ScheduledTask -TaskName $task
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        while (-not (Test-Path $code) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 150 }
        if (Test-Path $out) { Get-Content $out -Encoding UTF8 | Where-Object { $_ -ne $null } }
        if (-not (Test-Path $code)) {
            Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
            Write-Output "timed out after $TimeoutSeconds s in the desktop session"
            $global:DesktopExit = 124
            return
        }
        $global:DesktopExit = [int](Get-Content $code -Raw).Trim()
    }
    finally {
        Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item $job, $out, $code, "$code.tmp" -Force -ErrorAction SilentlyContinue
    }
}
