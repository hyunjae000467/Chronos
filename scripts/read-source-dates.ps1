param(
    [string]$SourceDirectory = (Join-Path (Split-Path $PSScriptRoot -Parent) 'source'),
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) {
    throw "Source directory not found: $SourceDirectory"
}

function Get-InvalidXlsbReason {
    param(
        [string]$FilePath,
        [string]$FallbackMessage
    )
    try {
        $info = Get-Item -LiteralPath $FilePath
        if ($info.Length -eq 0) {
            return '빈 파일(0바이트)입니다'
        }
        $buf = New-Object byte[] 8
        $fs = [System.IO.File]::OpenRead($FilePath)
        try {
            $read = $fs.Read($buf, 0, 8)
        }
        finally {
            $fs.Dispose()
        }
        if ($read -eq 8 -and $buf[0] -eq 0xD0 -and $buf[1] -eq 0xCF -and $buf[2] -eq 0x11 -and $buf[3] -eq 0xE0 -and $buf[4] -eq 0xA1 -and $buf[5] -eq 0xB1 -and $buf[6] -eq 0x1A -and $buf[7] -eq 0xE1) {
            return '암호화(열기 비밀번호/DRM)되었거나 구형 .xls 형식입니다'
        }
    }
    catch { }
    return "ZIP 기반 XLSB 구조가 아닙니다(파일 손상 또는 미완료): $FallbackMessage"
}

$files = Get-ChildItem -LiteralPath $SourceDirectory -Filter '*.xlsb' -File | Where-Object { $_.Name -notlike '~$*' } | Sort-Object Name

$results = foreach ($file in $files) {
    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($file.FullName)
        $entry = $archive.GetEntry('xl/sharedStrings.bin')
        if (-not $entry) {
            [pscustomobject]@{ File = $file.Name; Date = $null; Status = 'sharedStrings.bin 없음' }
            continue
        }

        $stream = [System.IO.MemoryStream]::new()
        $entryStream = $entry.Open()
        try { $entryStream.CopyTo($stream) }
        finally { $entryStream.Dispose() }
        $bytes = $stream.ToArray()
        $stream.Dispose()

        # BIFF12 strings can begin on either byte boundary. Decode both alignments
        # and read the date token embedded in the workbook title (date:YYYYMMDD).
        $dates = @()
        foreach ($offset in 0, 1) {
            $length = $bytes.Length - $offset
            if ($length % 2) { $length-- }
            if ($length -le 0) { continue }
            $text = [System.Text.Encoding]::Unicode.GetString($bytes, $offset, $length)
            foreach ($match in [regex]::Matches($text, 'date\s*:\s*(20\d{6})', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                $dates += $match.Groups[1].Value
            }
        }

        $uniqueDates = @($dates | Sort-Object -Unique)
        if ($uniqueDates.Count -eq 1) {
            $date = [datetime]::ParseExact($uniqueDates[0], 'yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
            [pscustomobject]@{ File = $file.Name; Date = $date; Status = '추출 성공' }
        }
        elseif ($uniqueDates.Count -gt 1) {
            [pscustomobject]@{ File = $file.Name; Date = ($uniqueDates -join ', '); Status = '날짜가 여러 개 있어 확인 필요' }
        }
        else {
            [pscustomobject]@{ File = $file.Name; Date = $null; Status = 'date:YYYYMMDD 패턴 없음' }
        }
    }
    catch {
        $reason = Get-InvalidXlsbReason -FilePath $file.FullName -FallbackMessage $_.Exception.Message
        [pscustomobject]@{ File = $file.Name; Date = $null; Status = $reason }
    }
    finally {
        if ($archive) { $archive.Dispose() }
    }
}

if ($Json) { $results | ConvertTo-Json -Compress }
else { $results | Format-Table -AutoSize }
