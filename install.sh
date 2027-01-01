#!/usr/bin/env bash
# ==============================================================================
# Instalador automatizado do Dauntless Forever em prefixo Wine 64-bit (Linux)
#
# Uso:
#   ./install.sh [pasta_destino]
#
# Se [pasta_destino] não for informada, usa a própria pasta onde este script está.
# Este script cria um prefixo Wine Windows 10 (64-bit), instala VC++ 2022,
# DirectX, DXVK, corefonts, configura redirecionamento de LOCALAPPDATA/APPDATA
# por processo, instala o Dauntless Forever v0.2.10, PowerShell 7.4.22 (com
# shims CimCmdlets e NetTCPIP), bsdtar estático Win64 (tar.exe) e gera
# launch.sh e stop.sh prontos para uso.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX_DIR="${1:-$SCRIPT_DIR}"
WINE_USER="${USER:-$(whoami)}"

# Versões e URLs verificadas
DF_URL="https://github.com/addison2k/DauntlessForever/releases/download/v0.2.10/DauntlessForever-0.2.10-x64.zip"
DF_SHA256="798cb4d1732257356163229f39f4309a1a193a6598f9858c4402e8ee90cbfd0a"
PWSH_URL="https://github.com/PowerShell/PowerShell/releases/download/v7.4.22/PowerShell-7.4.22-win-x64.zip"
LIBARCHIVE_URL="https://github.com/li-ruijie/libarchive/releases/download/v3.8.12/libarchive-v3.8.12-windows-msvc-x64-static.zip"

# Verificar dependências do sistema
for cmd in wine winetricks curl unzip sha256sum; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERRO: comando obrigatório não encontrado: $cmd" >&2
        exit 1
    fi
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

export WINEPREFIX="$PREFIX_DIR"
export WINEARCH="win64"

echo "=== [1/8] Criando/inicializando prefixo Wine 64-bit em: $PREFIX_DIR ==="
mkdir -p "$PREFIX_DIR"
WINEDLLOVERRIDES="mscoree,mshtml=" wineboot -u
wineserver -w

echo "=== [2/8] Instalando runtimes Windows (win10, VC++ 2022, DirectX, DXVK, corefonts) ==="
# IMPORTANTE: o winetricks deve rodar ANTES de remover os stubs de powershell.exe
winetricks -q win10 vcrun2022
winetricks -q d3dcompiler_47 xinput xact dxvk corefonts
wineserver -w

echo "=== [3/8] Configurando registro do Wine (dxgi + redirecionamento de LOCALAPPDATA/APPDATA) ==="
# Permite que o proxy dxgi.dll do servidor local carregue junto com o DXVK
wine reg add 'HKCU\Software\Wine\DllOverrides' /v dxgi /t REG_SZ /d 'native,builtin' /f

# Corrige o bug do Wine onde SHGetKnownFolderPath(FOLDERID_LocalAppData) ignora
# USERPROFILE/LOCALAPPDATA sobrescritos por processo (essencial para o jogo achar
# o Game.ini/Engine.ini isolado de cliente e servidor).
wine reg add 'HKCU\Environment' /v LOCALAPPDATA /t REG_SZ /d "C:\\users\\${WINE_USER}\\AppData\\Local" /f
wine reg add 'HKCU\Environment' /v APPDATA /t REG_SZ /d "C:\\users\\${WINE_USER}\\AppData\\Roaming" /f
wine reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' /v 'Local AppData' /t REG_EXPAND_SZ /d '%LOCALAPPDATA%' /f
wine reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' /v 'AppData' /t REG_EXPAND_SZ /d '%APPDATA%' /f
wineserver -k || true
wineserver -w

echo "=== [4/8] Baixando e extraindo Dauntless Forever v0.2.10 ==="
curl -fSL -o "$TMP_DIR/DauntlessForever.zip" "$DF_URL"
echo "${DF_SHA256}  ${TMP_DIR}/DauntlessForever.zip" | sha256sum -c -
mkdir -p "$PREFIX_DIR/drive_c/Games/DauntlessForever"
unzip -q -o "$TMP_DIR/DauntlessForever.zip" -d "$PREFIX_DIR/drive_c/Games/DauntlessForever"
rm -f "$TMP_DIR/DauntlessForever.zip"

echo "=== [5/8] Instalando PowerShell 7.4.22 + shims CimCmdlets e NetTCPIP ==="
curl -fSL -o "$TMP_DIR/pwsh.zip" "$PWSH_URL"
mkdir -p "$PREFIX_DIR/drive_c/pwsh"
unzip -q -o "$TMP_DIR/pwsh.zip" -d "$PREFIX_DIR/drive_c/pwsh"
rm -f "$TMP_DIR/pwsh.zip"
cp "$PREFIX_DIR/drive_c/pwsh/pwsh.exe" "$PREFIX_DIR/drive_c/pwsh/powershell.exe"

# Remove os stubs inoperantes de powershell.exe do Wine (System32 tem prioridade sobre PATH)
rm -f \
    "$PREFIX_DIR/drive_c/windows/system32/powershell.exe" \
    "$PREFIX_DIR/drive_c/windows/syswow64/powershell.exe" \
    "$PREFIX_DIR/drive_c/windows/system32/WindowsPowerShell/v1.0/powershell.exe" \
    "$PREFIX_DIR/drive_c/windows/syswow64/WindowsPowerShell/v1.0/powershell.exe"

# Adiciona C:\pwsh ao início do PATH do sistema dentro do prefixo
wine reg add 'HKLM\System\CurrentControlSet\Control\Session Manager\Environment' /v Path /t REG_EXPAND_SZ \
    /d 'C:\pwsh;%SystemRoot%\system32;%SystemRoot%;%SystemRoot%\system32\wbem;%SystemRoot%\system32\WindowsPowershell\v1.0' /f
wineserver -w

# Move o CimCmdlets nativo para fora de Modules/ e instala o shim compatível com Wine
rm -rf "$PREFIX_DIR/drive_c/pwsh/CimCmdlets.orig"
if [ -d "$PREFIX_DIR/drive_c/pwsh/Modules/CimCmdlets" ]; then
    mv "$PREFIX_DIR/drive_c/pwsh/Modules/CimCmdlets" "$PREFIX_DIR/drive_c/pwsh/CimCmdlets.orig"
fi
mkdir -p "$PREFIX_DIR/drive_c/pwsh/Modules/CimCmdlets"

cat <<'EOF_CIM_PSD1' > "$PREFIX_DIR/drive_c/pwsh/Modules/CimCmdlets/CimCmdlets.psd1"
@{
    RootModule = 'CimCmdlets.psm1'
    ModuleVersion = '7.0.0.0'
    GUID = '9b8f3e60-2b3d-4c8d-a2f4-7c9f0d2b5e11'
    Author = 'Wine Compatibility Shim'
    Description = 'Minimal Wine-compatible Get-CimInstance shim for Dauntless Forever'
    PowerShellVersion = '7.0'
    FunctionsToExport = @('Get-CimInstance')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
EOF_CIM_PSD1

cat <<'EOF_CIM_PSM1' > "$PREFIX_DIR/drive_c/pwsh/Modules/CimCmdlets/CimCmdlets.psm1"
$script:DfProcInfoReady = $false

function Initialize-DfProcInfo {
    if ($script:DfProcInfoReady) { return }
    if ('DfWineShim.ProcInfo' -as [type]) {
        $script:DfProcInfoReady = $true
        return
    }
    $code = @'
using System;
using System.Runtime.InteropServices;

namespace DfWineShim {
    public static class ProcInfo {
        private const uint PROCESS_QUERY_INFORMATION = 0x0400;
        private const uint PROCESS_VM_READ = 0x0010;
        private const int ProcessBasicInformation = 0;

        [StructLayout(LayoutKind.Sequential)]
        private struct PROCESS_BASIC_INFORMATION {
            public IntPtr Reserved1;
            public IntPtr PebBaseAddress;
            public IntPtr Reserved2_0;
            public IntPtr Reserved2_1;
            public IntPtr UniqueProcessId;
            public IntPtr Reserved3;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct UNICODE_STRING {
            public ushort Length;
            public ushort MaximumLength;
            public IntPtr Buffer;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr hObject);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadProcessMemory(
            IntPtr hProcess,
            IntPtr lpBaseAddress,
            byte[] lpBuffer,
            int nSize,
            out IntPtr lpNumberOfBytesRead
        );

        [DllImport("ntdll.dll")]
        private static extern int NtQueryInformationProcess(
            IntPtr ProcessHandle,
            int ProcessInformationClass,
            ref PROCESS_BASIC_INFORMATION ProcessInformation,
            int ProcessInformationLength,
            out int ReturnLength
        );

        public static string GetCommandLine(int pid) {
            IntPtr hProc = OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_VM_READ, false, pid);
            if (hProc == IntPtr.Zero) return "";
            try {
                PROCESS_BASIC_INFORMATION pbi = new PROCESS_BASIC_INFORMATION();
                int retLen = 0;
                int status = NtQueryInformationProcess(
                    hProc,
                    ProcessBasicInformation,
                    ref pbi,
                    Marshal.SizeOf<PROCESS_BASIC_INFORMATION>(),
                    out retLen
                );
                if (status != 0 || pbi.PebBaseAddress == IntPtr.Zero) return "";

                byte[] ptrBuf = new byte[8];
                IntPtr bytesRead;
                if (!ReadProcessMemory(hProc, IntPtr.Add(pbi.PebBaseAddress, 0x20), ptrBuf, 8, out bytesRead) || bytesRead.ToInt64() != 8) {
                    return "";
                }
                IntPtr procParams = new IntPtr(BitConverter.ToInt64(ptrBuf, 0));
                if (procParams == IntPtr.Zero) return "";

                byte[] usBuf = new byte[16];
                if (!ReadProcessMemory(hProc, IntPtr.Add(procParams, 0x70), usBuf, 16, out bytesRead) || bytesRead.ToInt64() != 16) {
                    return "";
                }
                ushort length = BitConverter.ToUInt16(usBuf, 0);
                IntPtr cmdPtr = new IntPtr(BitConverter.ToInt64(usBuf, 8));
                if (length == 0 || length > 32768 || cmdPtr == IntPtr.Zero) return "";

                byte[] cmdBytes = new byte[length];
                if (!ReadProcessMemory(hProc, cmdPtr, cmdBytes, length, out bytesRead) || bytesRead.ToInt64() <= 0) {
                    return "";
                }
                return System.Text.Encoding.Unicode.GetString(cmdBytes, 0, (int)bytesRead.ToInt64()).TrimEnd('\0');
            } catch {
                return "";
            } finally {
                CloseHandle(hProc);
            }
        }
    }
}
'@
    try {
        Add-Type -TypeDefinition $code -Language CSharp -ErrorAction Stop | Out-Null
    } catch { }
    $script:DfProcInfoReady = $true
}

function Get-DfKnownServerPids {
    $pids = New-Object 'System.Collections.Generic.HashSet[int]'
    if (-not $env:LOCALAPPDATA) { return $pids }
    foreach ($rootName in @('DauntlessForever', 'DauntlessOffline')) {
        $pattern = Join-Path $env:LOCALAPPDATA "$rootName\versions\*\data\server*.json"
        foreach ($f in @(Get-Item -Path $pattern -ErrorAction SilentlyContinue)) {
            try {
                $obj = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                foreach ($prop in @('pid', 'Pid', 'processId', 'ProcessId')) {
                    if ($obj.PSObject.Properties[$prop]) {
                        $val = 0
                        if ([int]::TryParse("$($obj.$prop)", [ref]$val) -and $val -gt 0) {
                            [void]$pids.Add($val)
                        }
                    }
                }
            } catch { }
        }
    }
    return ,$pids
}

function Get-CimInstance {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, Mandatory = $true)]
        [string]$ClassName,
        [string]$Filter,
        [string]$Namespace,
        [string[]]$Property
    )

    switch -Regex ($ClassName) {
        '^Win32_Process$' {
            Initialize-DfProcInfo
            $serverPids = Get-DfKnownServerPids
            $wantName = $null
            $wantPid = $null
            if ($Filter) {
                if ($Filter -match "Name\s*=\s*'([^']+)'") { $wantName = $Matches[1] }
                if ($Filter -match "ProcessId\s*=\s*(\d+)") { $wantPid = [int]$Matches[1] }
            }

            $results = New-Object 'System.Collections.Generic.List[object]'
            foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
                $procId = [int]$p.Id
                if ($null -ne $wantPid -and $procId -ne $wantPid) { continue }
                $name = if ($p.ProcessName -like '*.exe') { $p.ProcessName } else { "$($p.ProcessName).exe" }
                if ($null -ne $wantName -and -not ($name -ieq $wantName)) { continue }

                $exePath = ''
                try {
                    if ($p.MainModule -and $p.MainModule.FileName) { $exePath = [string]$p.MainModule.FileName }
                } catch { }

                $cmdLine = ''
                try {
                    if ('DfWineShim.ProcInfo' -as [type]) {
                        $cmdLine = [DfWineShim.ProcInfo]::GetCommandLine($procId)
                    }
                } catch { }
                if (-not $cmdLine -and $null -ne $serverPids -and $serverPids.Contains($procId)) {
                    $cmdLine = '-server'
                }

                $results.Add([PSCustomObject]@{
                    ProcessId      = [uint32]$procId
                    Name           = $name
                    ExecutablePath = $exePath
                    CommandLine    = $cmdLine
                })
            }
            return $results.ToArray()
        }

        '^Win32_OperatingSystem$' {
            $totalKb = [uint64]0
            $availKb = [uint64]0
            $freeKb  = [uint64]0
            try {
                foreach ($line in (Get-Content -LiteralPath 'Z:\proc\meminfo' -ErrorAction Stop)) {
                    if ($line -match '^MemTotal:\s+(\d+)')     { $totalKb = [uint64]$Matches[1] }
                    elseif ($line -match '^MemAvailable:\s+(\d+)') { $availKb = [uint64]$Matches[1] }
                    elseif ($line -match '^MemFree:\s+(\d+)')  { $freeKb  = [uint64]$Matches[1] }
                }
            } catch { }
            $free = if ($availKb -gt 0) { $availKb } else { $freeKb }
            return @([PSCustomObject]@{
                Caption                = 'Microsoft Windows 10 Pro'
                Version                = '10.0.19045'
                TotalVisibleMemorySize = $totalKb
                FreePhysicalMemory     = $free
            })
        }

        '^Win32_Processor$' {
            $model = 'Unknown CPU'
            $logical = 0
            $coreSet = New-Object 'System.Collections.Generic.HashSet[string]'
            $physId = '0'
            $coreId = $null
            try {
                foreach ($line in (Get-Content -LiteralPath 'Z:\proc\cpuinfo' -ErrorAction Stop)) {
                    if ($line -match '^processor\s*:') {
                        $logical++
                        $physId = '0'
                        $coreId = $null
                    } elseif ($line -match '^model name\s*:\s*(.+)$' -and $model -eq 'Unknown CPU') {
                        $model = $Matches[1].Trim()
                    } elseif ($line -match '^physical id\s*:\s*(\d+)') {
                        $physId = $Matches[1]
                    } elseif ($line -match '^core id\s*:\s*(\d+)') {
                        $coreId = $Matches[1]
                        [void]$coreSet.Add("${physId}:${coreId}")
                    }
                }
            } catch { }
            if ($logical -le 0) { $logical = [Environment]::ProcessorCount }
            $cores = if ($coreSet.Count -gt 0) { $coreSet.Count } else { $logical }
            return @([PSCustomObject]@{
                Name                      = $model
                NumberOfCores             = [uint32]$cores
                NumberOfLogicalProcessors = [uint32]$logical
            })
        }

        default {
            return @()
        }
    }
}

Export-ModuleMember -Function Get-CimInstance
EOF_CIM_PSM1

# Módulo NetTCPIP (Get-NetUDPEndpoint e Get-NetTCPConnection lendo Z:\proc\net\*)
mkdir -p "$PREFIX_DIR/drive_c/pwsh/Modules/NetTCPIP"

cat <<'EOF_NET_PSD1' > "$PREFIX_DIR/drive_c/pwsh/Modules/NetTCPIP/NetTCPIP.psd1"
@{
    RootModule = 'NetTCPIP.psm1'
    ModuleVersion = '1.0.0.0'
    GUID = '8f3c1e74-6e21-4a5b-9c3d-4b2a1e9f0c11'
    Author = 'Wine Compatibility Shim'
    Description = 'Minimal Wine-compatible Get-NetUDPEndpoint and Get-NetTCPConnection shim'
    PowerShellVersion = '7.0'
    FunctionsToExport = @('Get-NetUDPEndpoint', 'Get-NetTCPConnection')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
EOF_NET_PSD1

cat <<'EOF_NET_PSM1' > "$PREFIX_DIR/drive_c/pwsh/Modules/NetTCPIP/NetTCPIP.psm1"
function Read-ProcNetPorts {
    param(
        [string[]]$Paths,
        [switch]$ListenOnly,
        [switch]$IsTcp
    )
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $results = New-Object 'System.Collections.Generic.List[object]'
    foreach ($p in $Paths) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $lines = $null
        try { $lines = Get-Content -LiteralPath $p -ErrorAction Stop } catch { continue }
        $first = $true
        foreach ($line in $lines) {
            if ($first) { $first = $false; continue }
            $parts = $line.Trim() -split '\s+'
            if ($parts.Length -lt 4) { continue }
            $local = $parts[1]
            $colon = $local.LastIndexOf(':')
            if ($colon -lt 0) { continue }
            $hexPort = $local.Substring($colon + 1)
            $port = 0
            try { $port = [Convert]::ToInt32($hexPort, 16) } catch { continue }
            $st = $parts[3].ToUpperInvariant()
            if ($ListenOnly -and $st -ne '0A') { continue }
            $stateStr = if ($IsTcp) {
                switch ($st) {
                    '01' { 'Established' }
                    '0A' { 'Listen' }
                    '06' { 'TimeWait' }
                    '08' { 'CloseWait' }
                    default { $st }
                }
            } else {
                'Bound'
            }
            $key = "${port}:${stateStr}"
            if ($seen.Add($key)) {
                $results.Add([PSCustomObject]@{
                    LocalPort     = $port
                    State         = $stateStr
                    OwningProcess = [uint32]0
                })
            }
        }
    }
    return $results.ToArray()
}

function Get-NetUDPEndpoint {
    [CmdletBinding()]
    param(
        [int[]]$LocalPort
    )
    $items = Read-ProcNetPorts -Paths @('Z:\proc\net\udp', 'Z:\proc\net\udp6')
    if ($LocalPort -and $LocalPort.Count -gt 0) {
        return @($items | Where-Object { $LocalPort -contains $_.LocalPort })
    }
    return $items
}

function Get-NetTCPConnection {
    [CmdletBinding()]
    param(
        [int[]]$LocalPort,
        [string[]]$State
    )
    $listenOnly = ($State -and ($State -contains 'Listen'))
    $items = Read-ProcNetPorts -Paths @('Z:\proc\net\tcp', 'Z:\proc\net\tcp6') -ListenOnly:$listenOnly -IsTcp
    if ($LocalPort -and $LocalPort.Count -gt 0) {
        $items = @($items | Where-Object { $LocalPort -contains $_.LocalPort })
    }
    if ($State -and $State.Count -gt 0 -and -not $listenOnly) {
        $items = @($items | Where-Object { $State -contains $_.State })
    }
    return $items
}

Export-ModuleMember -Function Get-NetUDPEndpoint, Get-NetTCPConnection
EOF_NET_PSM1

echo "=== [6/8] Instalando bsdtar.exe estático Win64 como tar.exe ==="
curl -fSL -o "$TMP_DIR/libarchive-msvc-static.zip" "$LIBARCHIVE_URL"
unzip -p "$TMP_DIR/libarchive-msvc-static.zip" bin/bsdtar.exe > "$PREFIX_DIR/drive_c/pwsh/tar.exe"
chmod +x "$PREFIX_DIR/drive_c/pwsh/tar.exe"
rm -f "$TMP_DIR/libarchive-msvc-static.zip"

echo "=== [7/8] Gerando scripts launch.sh e stop.sh ==="
cat <<'EOF_LAUNCH' > "$PREFIX_DIR/launch.sh"
#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export WINEPREFIX="$SCRIPT_DIR"
export WINEARCH="win64"
export WINEDLLOVERRIDES="dxgi=n,b"
export WINEFSYNC=1
cd "$WINEPREFIX/drive_c/Games/DauntlessForever"
exec wine "Dauntless Forever.exe" --no-sandbox "$@"
EOF_LAUNCH

cat <<'EOF_STOP' > "$PREFIX_DIR/stop.sh"
#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export WINEPREFIX="$SCRIPT_DIR"
wineserver -k
EOF_STOP

chmod +x "$PREFIX_DIR/launch.sh" "$PREFIX_DIR/stop.sh"

echo "=== [8/8] Verificando ambiente Wine e shims ==="
cat <<'EOF_VERIFY' > "$TMP_DIR/verify_install.ps1"
$ErrorActionPreference = 'Stop'

# 1. PowerShell 7.4
$psVer = $PSVersionTable.PSVersion
Write-Host "PS_VERSION=$psVer"
if ($psVer.Major -ne 7 -or $psVer.Minor -ne 4) { throw "Versão inesperada do PowerShell: $psVer" }

# 2. CimCmdlets shim (Win32_Process / OS / CPU)
$procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'")
if ($procs.Count -lt 1 -or @($procs | Where-Object { $_.CommandLine -match '-NoProfile' }).Count -lt 1) {
    throw 'Falha no shim Get-CimInstance Win32_Process'
}
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor
Write-Host "OS_KB=$($os.TotalVisibleMemorySize) CPU=$($cpu.Name)"

# 3. NetTCPIP shim
[void](Get-NetUDPEndpoint)
[void](Get-NetTCPConnection -State Listen)
Write-Host 'NETTCPIP=OK'

# 4. tar.exe estático
$tarVer = & tar.exe --version
if ($LASTEXITCODE -ne 0) { throw 'Falha ao executar tar.exe --version' }
Write-Host "TAR=$($tarVer -join ' ')"

# 5. VC++ e DirectX/DXVK
$vcReg = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction Stop
$vcVer = [version]('{0}.{1}.{2}' -f $vcReg.Major, $vcReg.Minor, $vcReg.Bld)
if ($vcReg.Installed -ne 1 -or $vcVer -lt [version]'14.30') { throw "VC++ inválido: $vcVer" }
foreach ($dll in @('vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll','xinput1_3.dll','x3daudio1_7.dll','xapofx1_5.dll','d3d11.dll','dxgi.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $env:WINDIR "System32\$dll"))) { throw "DLL ausente: $dll" }
}
$ovr = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Wine\DllOverrides' -Name dxgi -ErrorAction Stop).dxgi
if ($ovr -notmatch 'native') { throw "Override dxgi inválido: $ovr" }
Write-Host "VC=$vcVer DXGI_OVERRIDE=$ovr"

# 6. Redirecionamento SHGetKnownFolderPath(FOLDERID_LocalAppData)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class KfVerify {
    [DllImport("shell32.dll")]
    private static extern int SHGetKnownFolderPath(ref Guid rfid, uint dwFlags, IntPtr hToken, out IntPtr ppszPath);
    public static string GetLocalAppData() {
        Guid g = new Guid("F1B32785-6FBA-4FCF-9D55-7B8E7F157091");
        IntPtr p;
        int hr = SHGetKnownFolderPath(ref g, 0, IntPtr.Zero, out p);
        if (hr != 0) return "ERR:" + hr;
        try { return Marshal.PtrToStringUni(p); } finally { Marshal.FreeCoTaskMem(p); }
    }
}
"@
$defaultLad = [KfVerify]::GetLocalAppData()
$childCode = @'
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class KfVerify {
    [DllImport("shell32.dll")]
    private static extern int SHGetKnownFolderPath(ref Guid rfid, uint dwFlags, IntPtr hToken, out IntPtr ppszPath);
    public static string GetLocalAppData() {
        Guid g = new Guid("F1B32785-6FBA-4FCF-9D55-7B8E7F157091");
        IntPtr p;
        int hr = SHGetKnownFolderPath(ref g, 0, IntPtr.Zero, out p);
        if (hr != 0) return "ERR:" + hr;
        try { return Marshal.PtrToStringUni(p); } finally { Marshal.FreeCoTaskMem(p); }
    }
}
"@
Write-Host ([KfVerify]::GetLocalAppData())
'@
$enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCode))
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = 'powershell.exe'
$psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $enc"
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.EnvironmentVariables['USERPROFILE'] = 'C:\Games\TestHome'
$psi.EnvironmentVariables['LOCALAPPDATA'] = 'C:\Games\TestHome\AppData\Local'
$p = [Diagnostics.Process]::Start($psi)
$overrideLad = ($p.StandardOutput.ReadToEnd()).Trim()
$p.WaitForExit()
Write-Host "KNOWN_DEFAULT=$defaultLad KNOWN_OVERRIDE=$overrideLad"
if ($overrideLad -ne 'C:\Games\TestHome\AppData\Local') {
    throw "Redirecionamento de LOCALAPPDATA falhou: $overrideLad"
}

Write-Host 'ALL_CHECKS_PASSED'
EOF_VERIFY

wine powershell.exe -NoProfile -ExecutionPolicy Bypass -File "Z:${TMP_DIR}/verify_install.ps1"
wineserver -w

echo ""
echo "Instalação concluída com sucesso em: $PREFIX_DIR"
echo "  Iniciar launcher: $PREFIX_DIR/launch.sh"
echo "  Encerrar tudo:    $PREFIX_DIR/stop.sh"
echo ""
echo "Na primeira abertura: escolha seu nome de Slayer, selecione a build (1.6.2 ou 1.14.7) e clique em Download."
