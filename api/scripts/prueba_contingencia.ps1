<#
  Prueba de contingencia (Fase III): caída simulada de Azure SQL y consulta desde Supabase.
  1) Antes de la caída: consultas del paciente y SOAP -> origen azure
  2) Caída (docker-compose.caida-azure.yml): mismas consultas -> origen supabase; escrituras -> 503
  3) Recuperación: la API vuelve a Azure SQL
  Uso (desde la carpeta api/):  powershell -ExecutionPolicy Bypass -File scripts/prueba_contingencia.ps1
#>
param(
  [string]$Base = "http://localhost:8000",
  [string]$Email = "paciente01@correo.test",
  [string]$Password = "Lab2026*",
  [string]$Cedula = "1850000001"
)
$ErrorActionPreference = "Stop"
$raiz = Split-Path -Parent $PSScriptRoot
$evid = Join-Path (Split-Path -Parent $raiz) "docs\evidencias"
New-Item -ItemType Directory -Force $evid | Out-Null
$salida = Join-Path $evid ("contingencia_{0:yyyyMMdd_HHmmss}.txt" -f (Get-Date))
$soapKey = ((Get-Content (Join-Path $raiz ".env")) | Where-Object { $_ -like "SOAP_API_KEY=*" }) -replace "^SOAP_API_KEY=", ""

function Log($t) { Write-Host $t; Add-Content -Path $salida -Value $t -Encoding UTF8 }

function Llamar($nombre, $metodo, $ruta, $token, $cuerpo = $null, $headers = @{}) {
  $h = @{} + $headers
  if ($token) { $h["Authorization"] = "Bearer $token" }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  try {
    $p = @{ Uri = "$Base$ruta"; Method = $metodo; Headers = $h; UseBasicParsing = $true; TimeoutSec = 90 }
    if ($cuerpo) { $p.Body = $cuerpo; $p.ContentType = $(if ($cuerpo.StartsWith("<")) { "text/xml" } else { "application/json" }) }
    $r = Invoke-WebRequest @p
    $sw.Stop()
    $origen = $r.Headers["X-Data-Source"]
    Log ("  {0,-38} {1} {2,6} ms  origen={3}" -f $nombre, $r.StatusCode, $sw.ElapsedMilliseconds, $origen)
    return $r
  } catch {
    $sw.Stop()
    $code = $_.Exception.Response.StatusCode.value__
    $msg = ""
    try { $msg = (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch {}
    if ($msg.Length -gt 140) { $msg = $msg.Substring(0, 140) }
    Log ("  {0,-38} {1} {2,6} ms  {3}" -f $nombre, $code, $sw.ElapsedMilliseconds, $msg)
  }
}

function Escenario($titulo, $token) {
  Log "`n=== $titulo  ($(Get-Date -Format 'HH:mm:ss'))"
  $ready = Llamar "GET /health/ready" GET "/health/ready" $null
  if ($ready) { $j = $ready.Content | ConvertFrom-Json; Log ("    azure_sql={0} supabase={1} modo={2}" -f $j.azure_sql.estado, $j.supabase.estado, $j.breaker.modo) }
  Llamar "GET /api/resultados (paciente)" GET "/api/resultados" $token | Out-Null
  Llamar "GET /api/citas (paciente)" GET "/api/citas" $token | Out-Null
  Llamar "GET /api/tratamientos (paciente)" GET "/api/tratamientos" $token | Out-Null
  Llamar "GET /api/publico/examenes" GET "/api/publico/examenes" $null | Out-Null
  $soap = "<soap:Envelope xmlns:soap='http://schemas.xmlsoap.org/soap/envelope/' xmlns:t='http://laboratorio.clinico/soap'><soap:Body><t:ConsultarResultados><t:cedula>$Cedula</t:cedula></t:ConsultarResultados></soap:Body></soap:Envelope>"
  $s = Llamar "POST SOAP ConsultarResultados" POST "/soap/laboratorio" $null $soap @{ "X-API-Key" = $soapKey }
  if ($s) { $m = [regex]::Match($s.Content, "<tns:origenDatos>(.*?)</tns:origenDatos>"); Log "    SOAP origenDatos=$($m.Groups[1].Value)" }
  Llamar "POST /api/citas (escritura)" POST "/api/citas" $token '{"franja_id": 1}' | Out-Null
}

function EsperarApi {
  for ($i = 0; $i -lt 40; $i++) {
    try { Invoke-WebRequest "$Base/health" -UseBasicParsing -TimeoutSec 3 | Out-Null; return } catch { Start-Sleep 2 }
  }
  throw "La API no respondió"
}

Push-Location $raiz
try {
  Log "Prueba de contingencia - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  API=$Base"
  $login = Invoke-RestMethod "$Base/api/auth/login" -Method POST -ContentType "application/json" `
           -Body (@{ email = $Email; password = $Password } | ConvertTo-Json)
  $token = $login.access_token
  Log "Token del paciente obtenido antes de la caída (el JWT sigue siendo válido durante la contingencia)."

  Escenario "1. OPERACIÓN NORMAL (Azure SQL disponible)" $token

  Log "`n>>> Simulando caída de Azure SQL (docker-compose.caida-azure.yml)"
  cmd /c "docker compose -f docker-compose.yml -f docker-compose.caida-azure.yml up -d api >nul 2>&1"
  EsperarApi
  Escenario "2. CAÍDA DE AZURE SQL (contingencia en Supabase, solo lectura)" $token

  Log "`n>>> Restaurando conectividad con Azure SQL"
  cmd /c "docker compose up -d api >nul 2>&1"
  EsperarApi
  Escenario "3. RECUPERACIÓN (Azure SQL nuevamente disponible)" $token
  Log "`nEvidencia guardada en $salida"
} finally { Pop-Location }
