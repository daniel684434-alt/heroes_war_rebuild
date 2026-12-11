#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string[]] $Archivos,

    [ValidateNotNullOrEmpty()]
    [string] $Salida = (Join-Path $PSScriptRoot 'local/inventario.json')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$formats = @(
    '.7z', '.apk', '.arsc', '.bin', '.cjs', '.csv', '.css', '.dat', '.db', '.dex',
    '.gif', '.gz', '.html', '.java', '.jpeg', '.jpg', '.js', '.json', '.md', '.mp3',
    '.mp4', '.ogg', '.pdf', '.pkg', '.png', '.ps1', '.py', '.rar', '.so', '.sqlite',
    '.svg', '.txt', '.wav', '.webp', '.woff', '.woff2', '.xml', '.zip'
)
$tablesToMeasure = @('habilidades_documentadas.csv', 'habilidades_niveles.csv', 'heroes_estadisticas.csv')
$privateEntries = '(?i)(?:^|/)(?:firma_personal/|(?:password\.txt|\.env(?:\.[^/]+)?)$)|\.(?:jks|key|keystore|p12|pem|pfx)$'

function Get-EntryFormat([string] $Name) {
    $extension = [IO.Path]::GetExtension($Name).ToLowerInvariant()
    if ($formats -contains $extension) { return $extension.Substring(1) }
    if ($extension.Length -eq 0) { return '(sin extension)' }
    return '(otro)'
}

function Get-TableCoverage([IO.Compression.ZipArchiveEntry] $Entry) {
    $stream = $Entry.Open()
    try {
        $sha256 = (Get-FileHash -InputStream $stream).Hash.ToLowerInvariant()
    } finally {
        $stream.Dispose()
    }

    $stream = $Entry.Open()
    try {
        $parser = [Microsoft.VisualBasic.FileIO.TextFieldParser]::new($stream)
        try {
            $parser.SetDelimiters(',')
            $columns = $parser.ReadFields()
            if ($null -eq $columns -or ($columns -contains '') -or
                (@($columns | Sort-Object -Unique).Count -ne $columns.Count)) {
                throw "Encabezados ausentes o duplicados en $($Entry.Name)."
            }

            $missing = [ordered]@{}
            foreach ($column in $columns) { $missing[$column] = 0 }

            $rows = 0
            while (-not $parser.EndOfData) {
                $fields = $parser.ReadFields()
                if ($fields.Count -ne $columns.Count) {
                    throw "Fila $($rows + 1) con un número inesperado de columnas en $($Entry.Name)."
                }
                for ($index = 0; $index -lt $columns.Count; $index++) {
                    if ($fields[$index].Trim() -match '^(?:\?+|[-–—]+|N/?A)?$') {
                        $missing[$columns[$index]]++
                    }
                }
                $rows++
            }

            return [ordered]@{
                nombre = $Entry.Name
                sha256 = $sha256
                filas = $rows
                ausentes_por_columna = $missing
            }
        } finally {
            $parser.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
}

function Read-Inventory($Source, [string[]] $Names, [AllowNull()] [version] $Version) {
    $archive = [IO.Compression.ZipFile]::OpenRead($Source.File.FullName)
    try {
        $metadata = [ordered]@{
            nombres = $Names
            sha256 = $Source.Hash
            bytes = $Source.File.Length
            version_offline = $null
            entradas = 0
            bytes_sin_comprimir = [long]0
            formatos = [ordered]@{}
            grupos_con_cuatro_indicios_de_recurso = 0
            grupos_con_indicios_incompletos = 0
            indicadores_de_tabla_de_texto = 0
            tablas = @()
        }
        if ($null -ne $Version) { $metadata.version_offline = $Version.ToString() }

        $entryHashes = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        $resourceGroups = [Collections.Generic.Dictionary[string,hashtable]]::new([StringComparer]::Ordinal)
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName.Replace('\', '/')
            if ($name.EndsWith('/')) { continue }

            $metadata.entradas++
            $metadata.bytes_sin_comprimir += $entry.Length
            $private = $name -match $privateEntries
            $format = if ($private) { '(firma o configuracion privada)' } else { Get-EntryFormat $entry.Name }
            $metadata.formatos[$format] = 1 + [int]$metadata.formatos[$format]
            if ($private) { continue }

            if ($entry.Name -match '^(?<grupo>.+)_(?<parte>p_gl|pi_gl|info_wc|res_wc)\.dat(?:\.jpg)?$') {
                $parent = $name.Substring(0, $name.Length - $entry.Name.Length)
                $group = $parent + $Matches.grupo.ToLowerInvariant()
                if (-not $resourceGroups.ContainsKey($group)) { $resourceGroups[$group] = @{} }
                $resourceGroups[$group][$Matches.parte] = $true
            }
            if ($entry.Name -match '^StringData_.+\.str(?:\.jpg)?$') {
                $metadata.indicadores_de_tabla_de_texto++
            }
            if ($name -match '(?:^|/)data/[^/]+$' -and $tablesToMeasure -contains $entry.Name) {
                $metadata.tablas += (Get-TableCoverage $entry)
            }
            if ($null -ne $Version) {
                $stream = $entry.Open()
                try {
                    $hash = (Get-FileHash -InputStream $stream).Hash.ToLowerInvariant()
                    if (-not $entryHashes.TryAdd($name, $hash)) {
                        throw "Ruta duplicada en el contenedor $($Source.File.Name)."
                    }
                } finally {
                    $stream.Dispose()
                }
            }
        }

        $metadata.grupos_con_cuatro_indicios_de_recurso = @($resourceGroups.Values | Where-Object Count -EQ 4).Count
        $metadata.grupos_con_indicios_incompletos = $resourceGroups.Count - $metadata.grupos_con_cuatro_indicios_de_recurso
        $metadata.tablas = @($metadata.tablas | Sort-Object { $_.nombre }, { $_.sha256 })
        $sortedFormats = [ordered]@{}
        foreach ($format in ($metadata.formatos.Keys | Sort-Object)) {
            $sortedFormats[$format] = $metadata.formatos[$format]
        }
        $metadata.formatos = $sortedFormats

        return [pscustomobject]@{ Metadata = $metadata; Version = $Version; EntryHashes = $entryHashes }
    } finally {
        $archive.Dispose()
    }
}

function Compare-Inventory($Before, $After) {
    $counts = [ordered]@{ nuevas = 0; retiradas = 0; modificadas = 0; identicas = 0 }
    $byFormat = [ordered]@{}
    $paths = [Collections.Generic.HashSet[string]]::new($Before.EntryHashes.Keys, [StringComparer]::Ordinal)
    $knownHashes = [Collections.Generic.HashSet[string]]::new($Before.EntryHashes.Values, [StringComparer]::Ordinal)
    $newHashes = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $reusedContent = 0
    $paths.UnionWith($After.EntryHashes.Keys)
    foreach ($path in ($paths | Sort-Object -CaseSensitive)) {
        $change = if (-not $Before.EntryHashes.ContainsKey($path)) { 'nuevas' }
        elseif (-not $After.EntryHashes.ContainsKey($path)) { 'retiradas' }
        elseif ($Before.EntryHashes[$path] -cne $After.EntryHashes[$path]) { 'modificadas' }
        else { 'identicas' }

        $format = Get-EntryFormat $path
        if (-not $byFormat.Contains($format)) { $byFormat[$format] = [ordered]@{} }
        $byFormat[$format][$change] = 1 + [int]$byFormat[$format][$change]
        $counts[$change]++

        if ($change -eq 'nuevas') {
            $hash = $After.EntryHashes[$path]
            if ($knownHashes.Contains($hash)) { $reusedContent++ }
            else { [void]$newHashes.Add($hash) }
        }
    }

    return [ordered]@{
        desde = $Before.Metadata.version_offline
        desde_sha256 = $Before.Metadata.sha256
        hasta = $After.Metadata.version_offline
        hasta_sha256 = $After.Metadata.sha256
        entradas = $counts
        rutas_nuevas_con_contenido_previo = $reusedContent
        huellas_nuevas_distintas_en_rutas_nuevas = $newHashes.Count
        por_formato = $byFormat
    }
}

$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Salida)
if ([IO.Path]::GetExtension($outputPath) -ne '.json') { throw 'La salida debe ser un archivo .json.' }

$sources = @($Archivos | ForEach-Object { Get-Item -LiteralPath $_ } | Sort-Object FullName -Unique)
foreach ($source in $sources) {
    if ($source -isnot [IO.FileInfo] -or $source.Extension -notin @('.apk', '.zip', '.obb', '.apks', '.xapk')) {
        throw "Se esperaba un contenedor ZIP, APK, OBB, APKS o XAPK: $($source.Name)."
    }
}
$fingerprints = foreach ($source in $sources) {
    [pscustomobject]@{ File = $source; Hash = (Get-FileHash -LiteralPath $source.FullName).Hash.ToLowerInvariant() }
}

$inventories = @(foreach ($group in ($fingerprints | Group-Object Hash | Sort-Object Name)) {
    $names = @($group.Group.File.Name | Sort-Object)
    $version = $null
    foreach ($name in $names) {
        if ($name -match '^HeroesWar_Offline_(\d+\.\d+\.\d+)(?: \(\d+\))?\.apk$') {
            $version = [version]$Matches[1]
            break
        }
    }
    Read-Inventory $group.Group[0] $names $version
})

$apkInventories = @($inventories | Where-Object { $null -ne $_.Version } | Sort-Object Version, { $_.Metadata.sha256 })
$comparisons = @(for ($index = 1; $index -lt $apkInventories.Count; $index++) {
    Compare-Inventory $apkInventories[$index - 1] $apkInventories[$index]
})
$archives = @($inventories | Sort-Object { $_.Metadata.nombres[0] }, { $_.Metadata.sha256 } | ForEach-Object Metadata)
$report = [ordered]@{
    esquema = 1
    contenedores_recibidos = $sources.Count
    contenedores_unicos = $archives.Count
    contenedores = $archives
    comparaciones_apk_offline = $comparisons
}

[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($outputPath))
$temporaryPath = Join-Path ([IO.Path]::GetDirectoryName($outputPath)) ([IO.Path]::GetRandomFileName())
try {
    [IO.File]::WriteAllText($temporaryPath, ($report | ConvertTo-Json -Depth 12) + "`n")
    [IO.File]::Move($temporaryPath, $outputPath, $true)
} finally {
    if ([IO.File]::Exists($temporaryPath)) { [IO.File]::Delete($temporaryPath) }
}
Write-Output "Inventario guardado en $outputPath ($($archives.Count) contenedores únicos de $($sources.Count))."
