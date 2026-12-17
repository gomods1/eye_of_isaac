# Copies the built mod (mod\IsaacAccess) into the game's mods folder.
# Logs and API dumps written by the running mod are left in place.
param([string]$Game = "S:\steam\steamapps\common\The Binding of Isaac Rebirth")
$src = Join-Path $PSScriptRoot "..\mod\IsaacAccess"
$dst = Join-Path $Game "mods\IsaacAccess"
robocopy $src $dst /MIR /NFL /NDL /NJH /NJS /XF *.log api_dump*.txt | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed ($LASTEXITCODE)"; exit 1 }
Write-Output "Deployed to $dst"
