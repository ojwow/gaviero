# Compila Gaviero en Windows y lo prueba con el kubectl de verdad y el clúster inventado. Nunca llega a otro clúster.
#   pwsh -File tools/windows.ps1 0.3.0
# Deja en build/windows el paquete de esa versión, las capturas y lo que ha dicho cada paso. Sigue aunque falle uno, para enseñarlos
# todos, y acaba con error si ha fallado alguno. Necesita Visual Studio con C++, Clang, git, Python y kubectl.
param([Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Number)
$ErrorActionPreference = 'Stop'
$env:PYTHONUTF8 = '1'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Set-Location (Split-Path $PSScriptRoot)
$version = (Select-String -Path install.sh -Pattern '^BLOOD_VERSION=(.+)$').Matches[0].Groups[1].Value
$sha = '99ce754484151e748bb0a02d67c5e2889c25ba56f1b1a805a28bc4d96d3f3cbb'
$out = Join-Path (Get-Location) 'build\windows'
Remove-Item -Recurse -Force $out -ErrorAction Ignore
New-Item -ItemType Directory -Force $out | Out-Null
$work = Join-Path ([IO.Path]::GetTempPath()) "gaviero-prueba-$PID"
New-Item -ItemType Directory -Force $work | Out-Null
$failed = @()
$started = @()

function Step([string]$name, [scriptblock]$body) {
    Write-Host "== $name"
    try { & $body; Write-Host "   bien" }
    catch { $script:failed += $name; Write-Host "   FALLO: $_"; "$name`: $_" | Add-Content "$out\fallos.txt" }
}

function Expect($ok, [string]$why) { if (-not $ok) { throw $why } }

# Una orden con lo que diga en build/windows/NOMBRE.txt y, si falla, también aquí.
function Run([string]$name, [string]$program, [string[]]$arguments, [int]$seconds = 900) {
    $p = Start-Process $program -ArgumentList $arguments -PassThru -NoNewWindow -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name-err.txt"
    $null = $p.Handle # sin esto, ExitCode sale vacío
    if (-not $p.WaitForExit($seconds * 1000)) { $p.Kill($true); throw "$name no acaba en $seconds s" }
    if ($p.ExitCode -ne 0) {
        Get-Content "$out\$name.txt", "$out\$name-err.txt" -Tail 60 | Out-Host
        throw "$name acaba con $($p.ExitCode)"
    }
}

function Start-Kept([string]$name, [string]$program, [string[]]$arguments) {
    $options = @{ FilePath = $program; PassThru = $true; RedirectStandardOutput = "$out\$name.txt"; RedirectStandardError = "$out\$name-err.txt" }
    if ($arguments) { $options.ArgumentList = $arguments }
    $p = Start-Process @options
    $null = $p.Handle
    $script:started += $p
    $p
}

function Wait-Line([string]$file, [string]$pattern, [int]$seconds = 30) {
    for ($i = 0; $i -lt $seconds * 10; $i++) {
        $found = Select-String -Path $file -Pattern $pattern -ErrorAction Ignore | Select-Object -First 1
        if ($found) { return $found.Matches[0] }
        Start-Sleep -Milliseconds 100
    }
    throw "no sale «$pattern» en $(Split-Path -Leaf $file)"
}

function Save-Screen([string]$name) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $picture = [Drawing.Bitmap]::new($area.Width, $area.Height)
    $paint = [Drawing.Graphics]::FromImage($picture)
    $paint.CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
    $picture.Save("$out\$name.png")
    $paint.Dispose(); $picture.Dispose()
}

# Los kubectl que ha arrancado un proceso. Si `kubectl` es un lanzador, también el que arranca él.
function Get-Kubectl([int]$parent) {
    foreach ($child in Get-CimInstance Win32_Process -Filter "ParentProcessId=$parent") {
        if ($child.Name -eq 'kubectl.exe') { $child }
        Get-Kubectl $child.ProcessId
    }
}

function Show-File([string]$name, [int]$lines = 40) {
    if (Test-Path "$out\$name") { Get-Content "$out\$name" -Tail $lines | ForEach-Object { Write-Host "   | $_" } }
}

Step 'herramientas' {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $script:vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    Import-Module "$vs\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
    Enter-VsDevShell -VsInstallPath $vs -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null
    # El Clang de LLVM, delante del que trae Visual Studio.
    $env:PATH = "$env:ProgramFiles\LLVM\bin;$env:PATH"
    $script:zip = "$work\blood.zip"
    curl.exe -fsSL --retry 3 -o $zip "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-windows-x86_64.zip"
    Expect ($LASTEXITCODE -eq 0) 'no se puede descargar Blood'
    Expect ((Get-FileHash $zip -Algorithm SHA256).Hash -eq $sha) 'el archivo de Blood no es el esperado'
    Expand-Archive $zip "$work\blood"
    $script:blood = (Get-ChildItem "$work\blood" -Recurse -Filter blood.exe | Select-Object -First 1).FullName
    & { & $blood --version; clang --version; lld-link --version; kubectl version --client; python --version; [Environment]::OSVersion.VersionString } 2>&1 |
        Tee-Object "$out\versiones.txt" | Out-Host
}

Step 'dependencias' { Run 'fetch' $blood @('pkg', 'fetch') }
Step 'compilar la prueba de la conexión' { Run 'build-probe' $blood @('build', 'gaviero.probe.main', '-o', "$work\probe.exe") }
Step 'compilar Gaviero' { Run 'build' $blood @('build', '--release', 'gaviero.main', '-o', "$work\gaviero.exe") }

# Pone el icono dentro del programa: el grupo 1, que es el que buscan Windows y `ui`.
Step 'icono' {
    Add-Type -Namespace Gaviero -Name Resources -MemberDefinition @'
[DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] public static extern System.IntPtr BeginUpdateResourceW(string file, bool clean);
[DllImport("kernel32", SetLastError = true)] public static extern bool UpdateResourceW(System.IntPtr update, System.IntPtr type, System.IntPtr name, ushort language, byte[] data, uint size);
[DllImport("kernel32", SetLastError = true)] public static extern bool EndUpdateResourceW(System.IntPtr update, bool discard);
'@
    $ico = [IO.File]::ReadAllBytes((Resolve-Path desktop\gaviero.ico))
    $count = [BitConverter]::ToUInt16($ico, 4)
    $group = [Collections.Generic.List[byte]]::new([byte[]]$ico[0..5])
    $update = [Gaviero.Resources]::BeginUpdateResourceW("$work\gaviero.exe", $false)
    Expect ($update -ne [IntPtr]::Zero) 'no se puede abrir el programa para cambiarlo'
    for ($i = 0; $i -lt $count; $i++) {
        $entry = 6 + 16 * $i
        $size = [BitConverter]::ToUInt32($ico, $entry + 8)
        $from = [BitConverter]::ToUInt32($ico, $entry + 12)
        $image = [byte[]]$ico[$from..($from + $size - 1)]
        # RT_ICON
        Expect ([Gaviero.Resources]::UpdateResourceW($update, [IntPtr]3, [IntPtr]($i + 1), 0, $image, $size)) "no entra la imagen $i"
        $group.AddRange([byte[]]$ico[$entry..($entry + 11)])
        $group.AddRange([BitConverter]::GetBytes([uint16]($i + 1)))
    }
    # RT_GROUP_ICON
    Expect ([Gaviero.Resources]::UpdateResourceW($update, [IntPtr]14, [IntPtr]1, 0, $group.ToArray(), $group.Count)) 'no entra el grupo'
    Expect ([Gaviero.Resources]::EndUpdateResourceW($update, $false)) 'no se guarda el programa'
}

Step 'paquete' {
    $script:package = "gaviero-$Number-windows-x86_64"
    $dir = "$work\$package"
    New-Item -ItemType Directory -Force "$dir\fonts", "$dir\licenses" | Out-Null
    Copy-Item "$work\gaviero.exe", LICENSE $dir
    Copy-Item packaging\README-windows.md "$dir\README.md"
    Copy-Item assets\fonts\* "$dir\fonts"
    (Get-Content NOTICE -Raw).Replace('assets/fonts/', 'fonts/') | Set-Content -NoNewline "$dir\NOTICE"
    foreach ($file in 'LICENSE', 'THIRD-PARTY-NOTICES.md', 'UNICODE-LICENSE.txt') {
        Copy-Item (Get-ChildItem "$work\blood" -Recurse -Filter $file | Select-Object -First 1).FullName "$dir\licenses\blood-$file"
    }
    # Un Windows recién instalado no trae la biblioteca de Visual C++: si hace falta, va al lado.
    $needs = dumpbin /nologo /dependents "$dir\gaviero.exe" | Select-String '^\s+(\S+\.dll)$' | ForEach-Object { $_.Matches[0].Groups[1].Value }
    Write-Host "   usa $($needs -join ', ')"
    foreach ($dll in $needs | Where-Object { $_ -match '^(vcruntime|msvcp)' }) {
        $found = Get-ChildItem "$vs\VC\Redist\MSVC" -Recurse -Filter $dll | Where-Object FullName -match '\\x64\\Microsoft\.VC\d+\.CRT\\' | Select-Object -Last 1
        Expect $found "no encuentro $dll para el paquete"
        Copy-Item $found.FullName $dir
        Write-Host "   añade $dll"
    }
    $text = [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes("$dir\gaviero.exe"))
    foreach ($path in (Get-Location).Path, $work, $env:USERPROFILE) { Expect (-not $text.Contains($path)) "el programa lleva dentro la ruta $path" }
    Compress-Archive $dir "$out\$package.zip"
    $hash = (Get-FileHash "$out\$package.zip" -Algorithm SHA256).Hash.ToLower()
    "$hash  $package.zip`n" | Set-Content -NoNewline "$out\$package.zip.sha256"
    Write-Host "   $package.zip: $([int]((Get-Item "$out\$package.zip").Length / 1KB)) KB, $hash"
    # Lo de abajo se prueba con lo que sale del paquete, en una carpeta con espacios y eñes.
    Expand-Archive "$out\$package.zip" "$work\Mis programas ñ"
    $script:exe = "$work\Mis programas ñ\$package\gaviero.exe"
}

# El clúster inventado, un kubeconfig que solo lleva a él y unas preferencias que, si se usan, quitan el filtro del proxy.
Step 'clúster inventado' {
    $null = Start-Kept 'cluster' 'python' @('tools/fake_cluster.py', '--log', "$out\peticiones.txt")
    $script:port = (Wait-Line "$out\cluster.txt" 'Starting to serve on 127\.0\.0\.1:(\d+)').Groups[1].Value
    @"
apiVersion: v1
kind: Config
current-context: demo
clusters: [{name: c, cluster: {server: "http://127.0.0.1:$port"}}]
users: [{name: u, user: {token: t}}]
contexts: [{name: demo, context: {cluster: c, user: u}}]
"@ | Set-Content "$work\config"
    @"
apiVersion: kubectl.config.k8s.io/v1beta1
kind: Preference
defaults:
  - {command: proxy, options: [{name: disable-filter, default: "true"}]}
  - {command: get, options: [{name: output, default: yaml}]}
"@ | Set-Content "$work\kuberc"
    $env:KUBECONFIG = "$work\config"
    $env:KUBERC = "$work\kuberc"
    Write-Host "   kubectl: $((Get-Command kubectl).Source); datos: $env:LOCALAPPDATA"
}

Step 'la conexión privada trae lo mismo que en Linux' {
    Run 'probe' "$work\probe.exe" @('--una-vez') 120
    $said = Get-Content "$out\probe-err.txt"
    foreach ($line in 'deploys 15', 'lista StatefulSets 4 redis', 'lista DaemonSets 2', 'lista CronJobs 6 facturas', 'eventos x58',
        'versiones Deployment pagos-api 14:4 13:2 12:0', 'namespace default',
        'lista Helm  cert-manager:3:deployed kafka:3:failed informes:2:pending-upgrade grafana:6:deployed pagos:14:deployed') {
        Expect ($said -contains $line) "falta la línea «$line»"
    }
    $odd = Select-String -Path "$out\peticiones.txt" -Pattern '^GET ' -NotMatch
    Expect (-not $odd) 'hay peticiones que no son GET'
}

Step 'el proxy no abre puertos, tiene el filtro y muere con Gaviero' {
    $p = Start-Kept 'hold' "$work\probe.exe" @('--hold')
    $socket = (Wait-Line "$out\hold-err.txt" '^base (.+)$').Groups[1].Value.Trim()
    $null = Wait-Line "$out\hold-err.txt" '^listo'
    $children = @(Get-Kubectl $p.Id)
    $children | Select-Object ProcessId, CommandLine | Format-List | Out-File "$out\kubectl.txt" -Width 4000
    Expect ($children.Count -ge 1) 'no hay ningún kubectl'
    $proxy = $children.ProcessId
    $open = Get-NetTCPConnection -OwningProcess (@($p.Id) + $proxy) -State Listen -ErrorAction Ignore
    Expect (-not $open) "se abre el puerto $($open.LocalPort)"
    Write-Host "   pueden entrar en la carpeta: $(((Get-Acl (Split-Path $socket)).Access | Where-Object AccessControlType -eq Allow).IdentityReference -join ', ')"
    foreach ($try in @('/api/v1/nodes', '200'), @('/api/v1/secrets', '403'), @('/api/v1/namespaces/tienda/secrets', '403'), @('/api/v1/namespaces/tienda/configmaps', '403')) {
        $code = curl.exe --unix-socket $socket --path-as-is -s -o NUL -w '%{http_code}' "http://localhost$($try[0])"
        Write-Host "   $($try[0]): $code"
        Expect ($code -eq $try[1]) "$($try[0]) contesta $code y no $($try[1])"
    }
    Stop-Process -Id $p.Id -Force
    Start-Sleep -Seconds 2
    Expect (-not (Get-Process -Id $proxy -ErrorAction Ignore)) 'kubectl sigue vivo después de matar a Gaviero'
}

Step 'la ventana se abre con datos' {
    $app = Start-Kept 'gaviero' $exe
    for ($i = 0; $i -lt 100 -and $app.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 100; $app.Refresh() }
    Start-Sleep -Seconds 5
    $app.Refresh()
    Save-Screen 'ventana'
    Expect (-not $app.HasExited) "Gaviero se ha cerrado con $($app.ExitCode)"
    Expect ($app.MainWindowHandle -ne 0) 'no hay ventana'
    Write-Host "   ventana: $($app.MainWindowTitle), $([int]($app.WorkingSet64 / 1MB)) MB"
    $keys = New-Object -ComObject WScript.Shell
    $null = $keys.AppActivate($app.Id)
    Start-Sleep -Milliseconds 500
    $keys.SendKeys('^k'); Start-Sleep -Milliseconds 700
    $keys.SendKeys('pagos-api'); Start-Sleep -Milliseconds 700
    Save-Screen 'buscador'
    $keys.SendKeys('{ENTER}'); Start-Sleep -Seconds 3
    Save-Screen 'mapa'
    # Los logs son la única petición que se queda abierta.
    $keys.SendKeys('^k'); Start-Sleep -Milliseconds 700
    $keys.SendKeys('Logs'); Start-Sleep -Milliseconds 700
    $keys.SendKeys('{ENTER}'); Start-Sleep -Seconds 1
    $keys.SendKeys('carrito'); Start-Sleep -Milliseconds 700
    $keys.SendKeys('{ENTER}'); Start-Sleep -Seconds 5
    Save-Screen 'logs'
    Expect (Select-String -Path "$out\peticiones.txt" -Pattern '/pods/carrito-[^/]+/log\?') 'no se han pedido los logs'
    $app.Refresh()
    $before = $app.TotalProcessorTime.TotalSeconds
    Start-Sleep -Seconds 10
    $app.Refresh()
    Write-Host "   quieto en los logs y sin tarjeta gráfica: $([math]::Round(($app.TotalProcessorTime.TotalSeconds - $before) * 10, 1)) % de un núcleo, $([int]($app.WorkingSet64 / 1MB)) MB"
    $proxy = @(Get-Kubectl $app.Id)
    Expect ($proxy.Count -ge 1) 'no hay ningún kubectl'
    $null = $app.CloseMainWindow()
    Expect ($app.WaitForExit(10000)) 'no se cierra'
    Start-Sleep -Seconds 1
    Expect (-not (Get-Process -Id $proxy.ProcessId -ErrorAction Ignore)) 'kubectl sigue vivo después de cerrar'
    Get-ChildItem "$env:LOCALAPPDATA\gaviero" -ErrorAction Ignore | ForEach-Object { Write-Host "   guarda $($_.Name): $($_.Length) bytes" }
    Expect (Get-ChildItem "$env:LOCALAPPDATA\gaviero" -Filter 'latido-????????????????????????????????' -ErrorAction Ignore) 'no guarda el historial'
    Expect (-not (Get-ChildItem $env:LOCALAPPDATA -Filter 'gaviero-*')) 'queda la carpeta del socket'
}

if ($failed) { foreach ($name in 'probe-err', 'hold-err', 'kubectl', 'gaviero-err', 'peticiones') { Write-Host "-- $name"; Show-File "$name.txt" } }
foreach ($p in $started) { if (-not $p.HasExited) { $p.Kill($true) } }
Remove-Item -Recurse -Force $work -ErrorAction Ignore
if ($failed) { Write-Host "`nHan fallado: $($failed -join '; ')"; exit 1 }
Write-Host "`nTodo bien"
