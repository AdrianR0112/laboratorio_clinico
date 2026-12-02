param([Parameter(Mandatory=$true)][string]$Database, [string]$Server = '.\SITIO_AD_B')
$ErrorActionPreference = 'Stop'
if ($Database -notmatch '^codex_consultas_test_\d{8}_\d{6}$') { throw 'Solo se permiten las bases aisladas de esta prueba.' }
$connectionString = "Server=$Server;Database=$Database;Integrated Security=True;TrustServerCertificate=True;Asynchronous Processing=True"
$connections = @()
try {
    foreach ($i in 1..2) {
        $connection = New-Object System.Data.SqlClient.SqlConnection $connectionString
        $connection.Open()
        $connections += $connection
    }
    $setup = $connections[0].CreateCommand()
    $setup.CommandText = @'
INSERT agenda.franjas_horarias(fecha,hora_inicio,hora_fin,capacidad)
VALUES(DATEADD(DAY,2,CAST(dbo.fn_ahora_local() AS DATE)),'10:00','10:30',5),
      (DATEADD(DAY,2,CAST(dbo.fn_ahora_local() AS DATE)),'10:15','10:45',5);
'@
    $null = $setup.ExecuteNonQuery()
    $commands = @()
    $pending = @()
    foreach ($i in 0..1) {
        $command = $connections[$i].CreateCommand()
        $patient = 7 + $i
        $hour = @('10:00','10:15')[$i]
        $command.CommandText = @"
DECLARE @franja INT=(SELECT id FROM agenda.franjas_horarias
WHERE fecha=DATEADD(DAY,2,CAST(dbo.fn_ahora_local() AS DATE)) AND hora_inicio='$hour');
EXEC agenda.sp_reservar_cita @paciente_id=$patient,@franja_id=@franja,@medico_id=3,@espera_prueba='00:00:02';
"@
        $commands += $command
        $pending += $command.BeginExecuteNonQuery()
    }
    $success = 0
    $conflict = 0
    foreach ($i in 0..1) {
        try { $null = $commands[$i].EndExecuteNonQuery($pending[$i]); $success++ }
        catch {
            $cause = $_.Exception.GetBaseException()
            if ($cause -is [System.Data.SqlClient.SqlException] -and $cause.Number -eq 50010) { $conflict++ }
            else { throw }
        }
    }
    if ($success -ne 1 -or $conflict -ne 1) { throw "Reservas simultaneas incorrectas: exitos=$success, conflictos=$conflict" }
    $check = $connections[0].CreateCommand()
    $check.CommandText = @'
IF (SELECT SUM(ocupados) FROM agenda.franjas_horarias WHERE fecha=DATEADD(DAY,2,CAST(dbo.fn_ahora_local() AS DATE)))<>1
    THROW 51000,'Cupos incorrectos tras concurrencia.',1;
SELECT COUNT(*) FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id=c.franja_id
WHERE f.fecha=DATEADD(DAY,2,CAST(dbo.fn_ahora_local() AS DATE)) AND c.medico_id=3;
'@
    if ($check.ExecuteScalar() -ne 1) { throw 'El medico tiene mas de una consulta simultanea.' }
    Write-Output 'OK: dos conexiones simultaneas y horarios solapados; una reserva aceptada y una rechazada.'
} finally {
    foreach ($connection in $connections) { $connection.Dispose() }
}
