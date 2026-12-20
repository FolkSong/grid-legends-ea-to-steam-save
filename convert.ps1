[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$EaInputDirectory,
    [Parameter(Mandatory = $true)]
    [string]$SteamInputDirectory,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'output')
)

$ErrorActionPreference = 'Stop'
$key = [Convert]::FromHexString('825A1FD4381F49882B690239A8BD5236AF2B9DABBDC3E6750DE6F72748827E90')
$accountRecordPrefix = [Convert]::FromHexString('A5E272D817130000000000000033BF8DCA0001CDE6C75C08')
$crcSeed = [Convert]::ToUInt32('AF6D87D2', 16)
if (-not ('GridLegendsStageCrc32' -as [type])) {
    Add-Type -TypeDefinition @'
public static class GridLegendsStageCrc32 {
    public static uint Compute(byte[] data, int offset, int count, uint seed) {
        uint crc = ~seed;
        for (int i = offset; i < offset + count; i++) {
            crc ^= data[i];
            for (int bit = 0; bit < 8; bit++)
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320u : crc >> 1;
        }
        return ~crc;
    }
}
'@
}

function Find-BytePattern([byte[]]$Data, [byte[]]$Pattern) {
    $positions = [System.Collections.Generic.List[int]]::new()
    for ($i = 0; $i -le $Data.Length - $Pattern.Length; $i++) {
        $matches = $true
        for ($j = 0; $j -lt $Pattern.Length; $j++) {
            if ($Data[$i + $j] -ne $Pattern[$j]) { $matches = $false; break }
        }
        if ($matches) { $positions.Add($i) }
    }
    return ,$positions.ToArray()
}

function Decrypt-AesEcb([byte[]]$Bytes) {
    if (($Bytes.Length % 16) -ne 0) { throw "AES input length is not block aligned: $($Bytes.Length)" }
    $aes = [System.Security.Cryptography.Aes]::Create()
    try {
        $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = $key
        $transform = $aes.CreateDecryptor()
        try { return $transform.TransformFinalBlock($Bytes, 0, $Bytes.Length) }
        finally { $transform.Dispose() }
    }
    finally { $aes.Dispose() }
}

function Encrypt-AesEcb([byte[]]$Bytes) {
    if (($Bytes.Length % 16) -ne 0) { throw "Plaintext length is not block aligned: $($Bytes.Length)" }
    $aes = [System.Security.Cryptography.Aes]::Create()
    try {
        $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = $key
        $transform = $aes.CreateEncryptor()
        try { return $transform.TransformFinalBlock($Bytes, 0, $Bytes.Length) }
        finally { $transform.Dispose() }
    }
    finally { $aes.Dispose() }
}

function Update-QkrMetadata([byte[]]$QkrCipher, [uint32]$DataLength, [uint32]$DataCrc) {
    $qkr = Decrypt-AesEcb $QkrCipher
    if ($qkr.Length -lt 0x114 -or [BitConverter]::ToUInt32($qkr, 0x104) -ne 1) {
        throw 'Expected a QKR file with one 12-byte security record.'
    }
    # The record layout is key/hash (4), logical NXDSM length (4), chained-seed CRC32 (4).
    [BitConverter]::GetBytes($DataLength).CopyTo($qkr, 0x10C)
    [BitConverter]::GetBytes($DataCrc).CopyTo($qkr, 0x110)
    $qkrCrc = [GridLegendsStageCrc32]::Compute($qkr, 0, 0x100, $crcSeed)
    $qkrCrc = [GridLegendsStageCrc32]::Compute($qkr, 0x104, $qkr.Length - 0x104, $qkrCrc)
    [BitConverter]::GetBytes($qkrCrc).CopyTo($qkr, 0x100)
    return ,(Encrypt-AesEcb $qkr)
}

function Expand-NxData([byte[]]$Plaintext) {
    $streamOffset = [int][BitConverter]::ToUInt32($Plaintext, 4)
    $expectedLength = [int][BitConverter]::ToUInt32($Plaintext, 16)
    if ($streamOffset -lt 24 -or $streamOffset -ge $Plaintext.Length) { throw 'Invalid NXDSM wrapper.' }
    $input = [IO.MemoryStream]::new($Plaintext, $streamOffset, $Plaintext.Length - $streamOffset, $false)
    $zlib = [IO.Compression.ZLibStream]::new($input, [IO.Compression.CompressionMode]::Decompress)
    $output = [IO.MemoryStream]::new()
    try {
        $zlib.CopyTo($output)
        $payload = $output.ToArray()
    }
    finally { $zlib.Dispose(); $input.Dispose(); $output.Dispose() }
    if ($payload.Length -ne $expectedLength) { throw "NXDSM expands to $($payload.Length), header declares $expectedLength." }
    return ,$payload
}

function Compress-Zlib([byte[]]$Payload) {
    $output = [IO.MemoryStream]::new()
    $zlib = [IO.Compression.ZLibStream]::new($output, [IO.Compression.CompressionLevel]::Optimal, $true)
    try { $zlib.Write($Payload, 0, $Payload.Length) }
    finally { $zlib.Dispose() }
    try { return ,$output.ToArray() }
    finally { $output.Dispose() }
}

foreach ($directory in @($EaInputDirectory, $SteamInputDirectory)) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) { throw "Directory not found: $directory" }
}

$eaNxPath = Join-Path $EaInputDirectory 'NXDSMWW.BWW'
$steamNxPath = Join-Path $SteamInputDirectory 'NXDSMWW.BWW'
$steamQkrPath = Join-Path $SteamInputDirectory 'QKRHMYXE'
$eaQkrPath = Join-Path $EaInputDirectory 'QKRHMYXE'
foreach ($path in @($eaNxPath, $steamNxPath, $steamQkrPath, $eaQkrPath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required save file not found: $path" }
}

$eaOuter = Decrypt-AesEcb ([IO.File]::ReadAllBytes($eaNxPath))
$steamOuter = Decrypt-AesEcb ([IO.File]::ReadAllBytes($steamNxPath))
$eaPayload = Expand-NxData $eaOuter
$steamPayload = Expand-NxData $steamOuter
$eaMatches = Find-BytePattern $eaPayload $accountRecordPrefix
$steamMatches = Find-BytePattern $steamPayload $accountRecordPrefix
if ($eaMatches.Count -ne 1 -or $steamMatches.Count -ne 1) {
    throw "Expected one account record in each profile; found EA=$($eaMatches.Count), Steam=$($steamMatches.Count)."
}
$eaIdOffset = $eaMatches[0] + $accountRecordPrefix.Length
$steamIdOffset = $steamMatches[0] + $accountRecordPrefix.Length
$eaAccountId = [BitConverter]::ToUInt64($eaPayload, $eaIdOffset)
$steamAccountId = [BitConverter]::ToUInt64($steamPayload, $steamIdOffset)
if ($eaAccountId -eq $steamAccountId) { throw 'Source and Steam account IDs already match; no rewrite is needed.' }

# The platform account value is enclosed by one versioned object tag. The
# original EA and clean Steam saves use different outer keys for that object.
$eaAccountObjectOffset = $eaMatches[0] - 13
$steamAccountObjectOffset = $steamMatches[0] - 13
if ($eaAccountObjectOffset -lt 0 -or $steamAccountObjectOffset -lt 0 -or
    $eaPayload[$eaAccountObjectOffset + 4] -ne 0x17 -or $steamPayload[$steamAccountObjectOffset + 4] -ne 0x17 -or
    [BitConverter]::ToUInt64($eaPayload,$eaAccountObjectOffset + 5) -ne 45 -or
    [BitConverter]::ToUInt64($steamPayload,$steamAccountObjectOffset + 5) -ne 45) {
    throw 'Account record is not enclosed by the expected 45-byte versioned object tag.'
}
$eaAccountObjectKey = [Convert]::ToHexString($eaPayload,$eaAccountObjectOffset,4)
$steamAccountObjectKey = [Convert]::ToHexString($steamPayload,$steamAccountObjectOffset,4)
if ($eaAccountObjectKey -eq $steamAccountObjectKey) {
    throw 'Source and Steam account object keys already match; no key rewrite is needed.'
}

# The account field is an 8-byte value; replacement leaves the inflated payload length unchanged.
[BitConverter]::GetBytes([uint64]$steamAccountId).CopyTo($eaPayload, $eaIdOffset)
[Array]::Copy($steamPayload,$steamAccountObjectOffset,$eaPayload,$eaAccountObjectOffset,4)
$compressed = Compress-Zlib $eaPayload
$logicalLength = 24 + $compressed.Length
$plainStream = [IO.MemoryStream]::new()
try {
    $plainStream.Write($eaOuter, 0, 24)
    $plainStream.Write($compressed, 0, $compressed.Length)
    $padLength = (16 - ($plainStream.Length % 16)) % 16
    if ($padLength -gt 0) {
        $padding = [byte[]]::new($padLength)
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($padding) }
        finally { $rng.Dispose() }
        $plainStream.Write($padding, 0, $padding.Length)
    }
    $convertedPlaintext = $plainStream.ToArray()
}
finally { $plainStream.Dispose() }
$convertedNx = Encrypt-AesEcb $convertedPlaintext
$dataCrc = [GridLegendsStageCrc32]::Compute($convertedPlaintext, 0, $logicalLength, $crcSeed)

$steamQkr = [IO.File]::ReadAllBytes($steamQkrPath)
$convertedQkr = Update-QkrMetadata $steamQkr $logicalLength $dataCrc
foreach ($name in @('QKRHMYXE','NXDSMWW.BWW')) {
    if (Test-Path -LiteralPath (Join-Path $OutputDirectory $name)) {
        throw "Output already contains $name; choose a new output directory to preserve existing files."
    }
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
[IO.File]::WriteAllBytes((Join-Path $OutputDirectory 'QKRHMYXE'), $convertedQkr)
[IO.File]::WriteAllBytes((Join-Path $OutputDirectory 'NXDSMWW.BWW'), $convertedNx)

$report = @(
    'Staged GRID Legends EA-to-Steam conversion candidate; source files were read only.',
    'The account ID was copied from the clean Steam save into the EA payload.',
    "Account field payload offset: $eaIdOffset",
    "Account object key replaced at payload offset: $eaAccountObjectOffset",
    "Uncompressed payload length: $($eaPayload.Length)",
    "NXDSM logical file length stored in QKR: $logicalLength",
    "NXDSM CRC32 stored in QKR: 0x$('{0:X8}' -f $dataCrc) (seed 0xAF6D87D2)",
    "Converted NXDSM ciphertext length: $($convertedNx.Length)",
    'QKR metadata length and CRC were updated for the converted NXDSM.',
    'The candidate has not been installed into a Steam profile; in-game acceptance is unverified.'
)
[IO.File]::WriteAllLines((Join-Path $OutputDirectory 'README.txt'), $report)
Write-Output ($report -join [Environment]::NewLine)
Write-Output "Output: $OutputDirectory"
