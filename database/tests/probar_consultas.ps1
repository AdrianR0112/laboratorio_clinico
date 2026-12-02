$ErrorActionPreference = 'Stop'
$testServer = '.\SITIO_AD_B'
$testDatabase = 'codex_consultas_test_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
$sqlRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../azure-sql'))
& sqlcmd -S $testServer -E -C -b -Q "IF DB_ID(N'$testDatabase') IS NOT NULL THROW 51000, 'La base de prueba ya existe; no se modifico.', 1; CREATE DATABASE [$testDatabase];"
if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la base aislada.' }
$legadoCreado = $false
foreach ($n in @('01','02','03','04','05','06','13','14','15','15')) {
    if ($n -eq '15' -and -not $legadoCreado) {
        & sqlcmd -S $testServer -E -C -b -I -f 65001 -d $testDatabase -i (Join-Path $PSScriptRoot 'legado_consultas.sql')
        if ($LASTEXITCODE -ne 0) { throw 'Fallo al crear el legado.' }
        $legadoCreado = $true
    }
    $file = Get-ChildItem -LiteralPath $sqlRoot -Filter ($n + '_*.sql')
    if ($n -eq '06') {
        # Solo catálogos y personas ficticias; no hacen falta las citas y análisis de la demostración.
        $seed = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
        $marker = $seed.IndexOf('   3. AGENDA:')
        if ($marker -lt 0) { throw 'No se encontro la seccion de agenda del seed.' }
        $cut = $seed.LastIndexOf('/*', $marker)
        $seed.Substring(0, $cut) | & sqlcmd -S $testServer -E -C -b -I -f 65001 -d $testDatabase
    } else {
        & sqlcmd -S $testServer -E -C -b -I -f 65001 -d $testDatabase -i $file.FullName
    }
    if ($LASTEXITCODE -ne 0) { throw "Fallo el script $n." }
}
& sqlcmd -S $testServer -E -C -b -I -f 65001 -d $testDatabase -i (Join-Path $PSScriptRoot 'consultas_medicas.sql')
if ($LASTEXITCODE -ne 0) { throw 'Fallaron las pruebas de consultas.' }
& (Join-Path $PSScriptRoot 'concurrencia_consultas.ps1') -Database $testDatabase -Server $testServer
Write-Output "Pruebas completadas en $testDatabase (base local aislada)."
