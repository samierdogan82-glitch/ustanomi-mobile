# Run from the isolated M1 root with the existing mobile copy as dependency source.
param([Parameter(Mandatory=$true)][string]$MobileRoot)
$env:UST_SHARP_BASE=(Resolve-Path -LiteralPath (Join-Path $MobileRoot 'package.json')).Path
$hook="import {registerHooks} from 'node:module';import {pathToFileURL} from 'node:url'; registerHooks({resolve(s,c,next){return next(s,s==='sharp'?{...c,parentURL:pathToFileURL(process.env.UST_SHARP_BASE).href}:c)}})"
$url='data:text/javascript,'+[Uri]::EscapeDataString($hook)
$logs=node "--import=$url" --test 'tests/*.test.mjs' 2>&1
$code=$LASTEXITCODE
$logs | Where-Object {$_ -match '^(not ok|# (tests|pass|fail|cancelled|skipped)|✖|ℹ (tests|pass|fail|cancelled|skipped)|\s+error:|\s+AssertionError|Error )'} | Select-Object -First 15
exit $code
