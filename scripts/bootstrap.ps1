[CmdletBinding()]
param(
	[Parameter(Mandatory = $true)]
	[ValidateNotNullOrEmpty()]
	[string]$Stage1,

	[Parameter(Mandatory = $true)]
	[ValidateNotNullOrEmpty()]
	[string]$Output
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$compiler = Get-Item -LiteralPath $Stage1
if ($compiler -isnot [System.IO.FileInfo] -or $compiler.Extension -ne '.exe') {
	throw 'Stage1 must name an existing Windows compiler executable.'
}
$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
if ([string]::Equals($compiler.FullName, $destination, [StringComparison]::OrdinalIgnoreCase)) {
	throw 'Choose a separate output path for the stage-2 compiler.'
}

& $compiler.FullName build (Join-Path $root 'mehc') --runtime full --static-runtime --static-stdlib --stdlib (Join-Path $root 'stdlib') -o $destination
exit $LASTEXITCODE
