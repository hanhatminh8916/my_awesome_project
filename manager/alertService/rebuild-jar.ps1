[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$JarName = 'alertService-0.0.1-SNAPSHOT.jar'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$servicePath = Resolve-Path (Join-Path $PSScriptRoot '.')
$targetPath = Join-Path $servicePath 'target'
$sourceJar = Join-Path $targetPath $JarName

if (-not (Test-Path $sourceJar)) {
    throw "Source JAR not found: $sourceJar"
}

$srcFile = Join-Path $servicePath 'src\main\java\com\hatrustsoft\alertservice\service\AlertPipelineService.java'
if (-not (Test-Path $srcFile)) {
    throw "Source file not found: $srcFile"
}

# Backup old jar
$backupJar = Join-Path $targetPath ($JarName + '.bak.' + (Get-Date -Format 'yyyyMMddHHmmss'))
Copy-Item $sourceJar $backupJar
Write-Host "Backup created: $backupJar"

# Extract dependencies for classpath
$workDir = Join-Path $targetPath '_rebuild_work'
if (Test-Path $workDir) {
    Remove-Item -Recurse -Force $workDir
}
New-Item -ItemType Directory -Path $workDir | Out-Null

Write-Host "Extracting source JAR to build classpath ..."
Push-Location $workDir
try {
    & jar xf $sourceJar
    if ($LASTEXITCODE -ne 0) {
        throw "jar extract failed"
    }
}
finally {
    Pop-Location
}

# Build classpath from BOOT-INF/lib + BOOT-INF/classes
$classesDir = Join-Path $workDir 'BOOT-INF\classes'
$libDir = Join-Path $workDir 'BOOT-INF\lib'
$jars = Get-ChildItem -Path $libDir -Filter '*.jar' | ForEach-Object { $_.FullName }
$classpath = ($jars -join ';') + ";$classesDir"

Write-Host "Compiling AlertPipelineService.java ..."
$compileOut = Join-Path $workDir 'new_classes'
New-Item -ItemType Directory -Path $compileOut | Out-Null
$javacArgs = @(
    '-d', $compileOut,
    '-cp', $classpath,
    $srcFile
)
& javac @javacArgs
if ($LASTEXITCODE -ne 0) {
    throw "javac compile failed"
}

# Copy compiled classes into BOOT-INF/classes path inside work dir
$bootClassesDir = Join-Path $workDir 'BOOT-INF\classes'
Get-ChildItem -Path $compileOut -Recurse -Filter '*.class' | ForEach-Object {
    $relPath = $_.FullName.Substring($compileOut.Length + 1)
    $destPath = Join-Path $bootClassesDir $relPath
    $destDir = Split-Path -Parent $destPath
    if (-not (Test-Path $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    Copy-Item $_.FullName $destPath -Force
}

Write-Host "Updating JAR with new classes ..."
Push-Location $workDir
try {
    # Update JAR with classes from BOOT-INF/classes (relative to workDir)
    $classesToUpdate = Get-ChildItem -Path $bootClassesDir -Recurse -Filter '*.class' | ForEach-Object {
        $_.FullName.Substring($workDir.Length + 1) -replace '\\', '/'
    }
    foreach ($entryPath in $classesToUpdate) {
        & jar uf $sourceJar $entryPath
        if ($LASTEXITCODE -ne 0) {
            throw "jar update failed for $entryPath"
        }
    }
}
finally {
    Pop-Location
}

# Cleanup
Remove-Item -Recurse -Force $workDir

Write-Host "Done. Updated JAR: $sourceJar" -ForegroundColor Green
Write-Host "Backup: $backupJar"
