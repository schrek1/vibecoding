$ErrorActionPreference = "Stop"

$GOOGLE_HOME = "https://www.google.com/?hl=en"
$GOOGLE_BASE = "https://www.google.com"

function Show-Usage {
    Write-Error "Usage: .\get_doodle.ps1 [outputDir] or .\get_doodle.ps1 --out <outputDir>"
    exit 1
}

$outDir = "."
if ($args.Count -eq 1) {
    $outDir = $args[0]
} elseif ($args.Count -eq 2 -and $args[0] -eq "--out") {
    $outDir = $args[1]
} elseif ($args.Count -gt 0) {
    Show-Usage
}

$today = (Get-Date).ToString("yyyy-MM-dd")
$target = Join-Path $outDir "google_doodle_$today.gif"

if (Test-Path $target) {
    Write-Host "Already exists: $target"
    exit 0
}

New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$headers = @{ "User-Agent" = "Mozilla/5.0 (compatible; DoodleFetcher/1.0)" }
$home = Invoke-WebRequest -Uri $GOOGLE_HOME -Headers $headers -UseBasicParsing

$doodleRegex = [regex]'(https?://www\.google\.com|//www\.google\.com)?(/logos/doodles/[^"''\s>]+)'
$doodleMatch = $doodleRegex.Match($home.Content)

$svgMatch = [regex]::Match($home.Content, '<div class="k1zIA rSk4se">.*?(<svg[^>]*>.*?</svg>)', [System.Text.RegularExpressions.RegexOptions]::Singleline)
if (-not $svgMatch.Success) {
    $svgMatch = [regex]::Match($home.Content, '<svg[^>]*>.*?</svg>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
}

$imgMatch = [regex]::Match($home.Content, '<div class="k1zIA rSk4se">.*?<img[^>]*src="([^"]+)"', [System.Text.RegularExpressions.RegexOptions]::Singleline)
if (-not $imgMatch.Success) {
    $hplogoTag = [regex]::Match($home.Content, '<img[^>]*id="hplogo"[^>]*>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
    if ($hplogoTag.Success) {
        $imgMatch = [regex]::Match($hplogoTag.Value, 'src="([^"]+)"')
    }
}

$tmpSource = [System.IO.Path]::GetTempFileName()
try {
    if ($doodleMatch.Success) {
        $prefix = $doodleMatch.Groups[1].Value
        $path = $doodleMatch.Groups[2].Value
        if ([string]::IsNullOrWhiteSpace($prefix)) {
            $doodleUrl = "$GOOGLE_BASE$path"
        } elseif ($prefix.StartsWith("//")) {
            $doodleUrl = "https:$prefix$path"
        } else {
            $doodleUrl = "$prefix$path"
        }
        $doodleUrl = $doodleUrl.Replace("&amp;", "&")

        Invoke-WebRequest -Uri $doodleUrl -Headers $headers -UseBasicParsing -OutFile $tmpSource

        $ext = [System.IO.Path]::GetExtension(($doodleUrl -split "\?")[0]).ToLowerInvariant()
        if ($ext -eq ".gif") {
            Move-Item -Force $tmpSource $target
            Write-Host "Saved GIF: $target"
            exit 0
        }
    } elseif ($svgMatch.Success) {
        $svgPath = $tmpSource + ".svg"
        Move-Item -Force $tmpSource $svgPath
        $tmpSource = $svgPath
        $svgMatch.Groups[1].Value | Set-Content -Path $tmpSource -Encoding UTF8
    } elseif ($imgMatch.Success) {
        $imgUrl = $imgMatch.Groups[1].Value
        if ($imgUrl.StartsWith("/")) {
            $imgUrl = "$GOOGLE_BASE$imgUrl"
        } elseif ($imgUrl.StartsWith("//")) {
            $imgUrl = "https:$imgUrl"
        }
        $imgUrl = $imgUrl.Replace("&amp;", "&")
        Invoke-WebRequest -Uri $imgUrl -Headers $headers -UseBasicParsing -OutFile $tmpSource
    } else {
        Write-Error "Failed to find a doodle URL, inline SVG, or logo image on the Google homepage."
        exit 1
    }

    if (Get-Command magick -ErrorAction SilentlyContinue) {
        & magick $tmpSource $target | Out-Null
    } elseif (Get-Command convert -ErrorAction SilentlyContinue) {
        & convert $tmpSource $target | Out-Null
    } else {
        Write-Error "Conversion to GIF failed. Ensure ImageMagick is installed and on PATH."
        exit 1
    }

    if (-not (Test-Path $target)) {
        Write-Error "Conversion failed: output GIF not created."
        exit 1
    }

    Write-Host "Converted and saved GIF: $target"
} finally {
    if (Test-Path $tmpSource) {
        Remove-Item -Force $tmpSource
    }
}
