$global:CfBaseDir = "C:\Dev\CompetitiveProgramming\2526\Codeforces"
$global:CfTestTimeoutMs = 10000

function gpp {
    param(
        [string]$file,
        [string]$version = "20"
    )

    # "gpp file" means "gpp file.cpp"
    if ($file -and -not [System.IO.Path]::GetExtension($file)) { $file += '.cpp' }

    # Select C++ standard
    switch ($version) {
        "11" { $std = "-std=gnu++11" }
        "14" { $std = "-std=gnu++14" }
        "17" { $std = "-std=gnu++17" }
        default { $std = "-std=gnu++20" }
    }

    # Compile
    g++ $file $std -pipe -Wall -Wextra -Wshadow -o a.exe

    if ($LASTEXITCODE -eq 0) {
        Write-Host "Compilation successful! ($std)" -ForegroundColor Green
        ./a.exe
    } else {
        Write-Host "Compilation failed! ($std)" -ForegroundColor Red
    }
}

function cf {
    param(
        [Parameter(Mandatory=$true)][string]$num,
        [string]$rangeSpec,
        [Parameter(ValueFromRemainingArguments=$true)][string[]]$rest
    )

    if ($num -ieq 'test') {
        $testArgs = @()
        if (-not [string]::IsNullOrWhiteSpace($rangeSpec)) { $testArgs += $rangeSpec }
        if ($rest) { $testArgs += $rest }
        Invoke-CfTest -Arguments $testArgs
        return
    }

    if ($rest -and $rest.Count -gt 0) {
        Write-Host "Usage: cf <problemNumber> <LETTER|LETTER-LETTER>" -ForegroundColor Yellow
        return
    }

    $baseDir = $global:CfBaseDir

    # Accept both spaced ("67 C", "67 A-C") and combined ("67C", "67A-C") forms
    if ([string]::IsNullOrWhiteSpace($rangeSpec)) {
        $spec = $num.Trim()
    } else {
        $spec = "$num $rangeSpec".Trim()
    }

    if ($spec -match '^(\d+)\s*([A-Za-z](?:\s*-\s*[A-Za-z])?)$') {
        $num = $matches[1]
        # Normalize range spec to uppercase and remove whitespace
        $rs = ($matches[2] -replace '\s', '').ToUpper()
    } else {
        Write-Host "Usage: cf <problemNumber> <LETTER>      e.g. cf 2173 C   or cf 2173C" -ForegroundColor Yellow
        Write-Host "       cf <problemNumber> <LETTER-LETTER> e.g. cf 2173 A-F or cf 2173A-F" -ForegroundColor Yellow
        return
    }

    $filesToOpen = @()

    if ($rs -match '^([A-Z])\-([A-Z])$') {
        # Range like A-F
        $start = $matches[1]
        $end = $matches[2]
        $sVal = [int][char]$start
        $eVal = [int][char]$end
        # allow reversed ranges like F-A
        if ($sVal -gt $eVal) { $tmp=$sVal; $sVal=$eVal; $eVal=$tmp }
        for ($c = $sVal; $c -le $eVal; $c++) {
            $letter = [char]$c
            $fname = "${num}${letter}.cpp"
            $full = Join-Path $baseDir $fname
            if (-not (Test-Path $full)) {
                New-Item -ItemType File -Path $full | Out-Null
            }
            $filesToOpen += $full
        }
    } elseif ($rs -match '^[A-Z]$') {
        # Single letter like C
        $letter = $rs
        $fname = "${num}${letter}.cpp"
        $full = Join-Path $baseDir $fname
        if (-not (Test-Path $full)) {
            New-Item -ItemType File -Path $full | Out-Null
        }
        $filesToOpen += $full
    } else {
        Write-Host "Usage: cf <problemNumber> <LETTER>   e.g. cf 2173 C" -ForegroundColor Yellow
        Write-Host "       cf <problemNumber> <LETTER-LETTER> e.g. cf 2173 A-F" -ForegroundColor Yellow
        return
    }

    if ($filesToOpen.Count -gt 0) {
        # Open all created files in VS Code
        & code @filesToOpen
        Write-Host "Files created and opened!" -ForegroundColor Green
    } else {
        # nothing to open (shouldn't normally happen)
        Write-Host "No files created/opened." -ForegroundColor Yellow
    }
}

function Invoke-CfTest {
    param([string[]]$Arguments)

    $parsed = Parse-CfTestArguments -Arguments $Arguments
    if ($parsed.Error) {
        Write-Host $parsed.Error -ForegroundColor Yellow
        return
    }

    if ($parsed.EndIndex -and $parsed.Url) {
        Write-Host "A URL override cannot be combined with a problem range." -ForegroundColor Yellow
        return
    }

    $problems = @()
    if ($parsed.EndIndex) {
        $sVal = [int][char]$parsed.Index
        $eVal = [int][char]$parsed.EndIndex
        if ($sVal -gt $eVal) { $tmp = $sVal; $sVal = $eVal; $eVal = $tmp }
        for ($c = $sVal; $c -le $eVal; $c++) {
            $problems += [pscustomobject]@{ Id = $parsed.Id; Index = [string][char]$c; Url = $null }
        }
    } else {
        $problems += [pscustomobject]@{ Id = $parsed.Id; Index = $parsed.Index; Url = $parsed.Url }
    }

    $allPassed = $true
    $failures = @()

    foreach ($problem in $problems) {
        $name = "$($problem.Id)$($problem.Index)"
        if ($problems.Count -gt 1) {
            Write-Host ""
            Write-Host "=== $name ===" -ForegroundColor Cyan
        }

        $file = Get-CfSourceFile -BaseDir $global:CfBaseDir -Name $name -Ext $parsed.Ext
        if (-not $file) {
            if ($parsed.Ext) {
                Write-Host "Could not find $name.$($parsed.Ext) in $global:CfBaseDir or the current directory." -ForegroundColor Red
            } else {
                Write-Host "Could not find $name.cpp or $name.py in $global:CfBaseDir or the current directory." -ForegroundColor Red
            }
            $allPassed = $false
            $failures += "$name (missing source)"
            continue
        }

        Write-Host "Source: $($file.Path)" -ForegroundColor DarkGray

        $samplesInfo = Get-CfProblemSamples -Id $problem.Id -Index $problem.Index -Url $problem.Url -Refresh:$parsed.Refresh
        if (-not $samplesInfo -and $global:CfFetchBlocked) {
            Write-Host "Codeforces is blocking automated requests right now. Try again later." -ForegroundColor Red
            $samplesInfo = Read-CfSamplesFromClipboard -Id $problem.Id -Index $problem.Index -Url $problem.Url
            if (-not $samplesInfo) {
                $allPassed = $false
                $failures += "$name (blocked)"
                continue
            }
        }
        if (-not $samplesInfo) {
            Write-Host "Could not fetch sample tests from Codeforces." -ForegroundColor Red
            Write-Host "Try passing the problem URL directly, e.g. cf test $name https://codeforces.com/contest/123/problem/$($problem.Index)" -ForegroundColor Yellow
            $allPassed = $false
            $failures += "$name (no samples)"
            continue
        }

        $samples = @($samplesInfo.Samples)
        if ($samplesInfo.FromCache) {
            Write-Host "Samples: $($samples.Count) (cached)" -ForegroundColor DarkGray
        } elseif ($samplesInfo.FromClipboard) {
            Write-Host "Samples: $($samples.Count) from the clipboard" -ForegroundColor DarkGray
        } else {
            Write-Host "Samples: $($samples.Count) from $($samplesInfo.Url)" -ForegroundColor DarkGray
        }

        # Allow some slack over the official limit, since this PC is not the judge.
        $limitMs = [int]$samplesInfo.TimeLimitMs
        $cpuLimitMs = 0
        $wallLimitMs = $global:CfTestTimeoutMs
        if ($limitMs -gt 0) {
            $limitText = "$($limitMs / 1000) s"
            $cpuLimitMs = $limitMs + 500
            $wallLimitMs = [Math]::Max($wallLimitMs, $cpuLimitMs + 1000)
            Write-Host "Time limit: $limitText" -ForegroundColor DarkGray
        } else {
            Write-Host "Time limit: not found, using $($wallLimitMs / 1000) s" -ForegroundColor DarkGray
        }

        $hints = $samplesInfo.Hints
        $reminder = ''
        if ($hints.AnyAnswer) {
            $reminder = 'several answers can be correct here'
            Write-Host "Warning: several answers can be correct, so Wrong Answer may be a false alarm." -ForegroundColor Red
            Write-Host "  `"$(Format-CfQuote -Text $hints.AnyAnswer)`"" -ForegroundColor Red
        } elseif ($hints.MaybeAnyAnswer) {
            $reminder = 'several answers might be correct here'
            Write-Host "Warning: several answers might be correct (a guess; the statement does not say so)." -ForegroundColor Red
        }
        $tolerance = $null
        if ($hints.Precision) {
            $tolerance = Get-CfTolerance -Text $hints.Precision
            $toleranceText = "10^$([Math]::Round([Math]::Log10($tolerance.Value)))"
            if ($tolerance.Found) {
                Write-Host "Warning: decimal answers pass if they are within $toleranceText, as the statement allows." -ForegroundColor Red
            } else {
                if (-not $reminder) { $reminder = 'the allowed decimal error is a guess' }
                Write-Host "Warning: decimal answers pass if they are within $toleranceText (a guess; the limit could not be read)." -ForegroundColor Red
            }
            Write-Host "  `"$(Format-CfQuote -Text $hints.Precision)`"" -ForegroundColor Red
        }
        if ($hints.AnyCase) {
            Write-Host "Upper/lower case is ignored, as the statement allows." -ForegroundColor DarkGray
        }

        $runner = $null
        $exePath = $null

        if ($file.Ext -eq 'cpp') {
            if (-not (Get-Command g++ -ErrorAction SilentlyContinue)) {
                Write-Host "g++ was not found in PATH." -ForegroundColor Red
                $allPassed = $false
                $failures += "$name (no g++)"
                continue
            }

            $tempDir = Join-Path $env:TEMP 'cf-test'
            if (-not (Test-Path -LiteralPath $tempDir)) {
                New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
            }
            $exePath = Join-Path $tempDir ("{0}_{1}.exe" -f $name, [guid]::NewGuid().ToString('N').Substring(0, 8))
            Write-Host "Compiling $($file.Path) ..." -ForegroundColor DarkGray
            $compileOut = & g++ $file.Path -std=gnu++20 -O2 -pipe -o $exePath 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Host "Compilation failed:" -ForegroundColor Red
                $compileOut | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
                $allPassed = $false
                $failures += "$name (compile error)"
                continue
            }
            $runner = [pscustomobject]@{ FilePath = $exePath; Arguments = ''; Environment = $null }
        } else {
            $python = Get-CfPythonCommand
            if (-not $python) {
                Write-Host "Python was not found in PATH (tried python and py)." -ForegroundColor Red
                $allPassed = $false
                $failures += "$name (no python)"
                continue
            }
            $runner = [pscustomobject]@{
                FilePath = $python
                Arguments = ('"{0}"' -f $file.Path)
                Environment = @{ PYTHONIOENCODING = 'utf-8' }
            }
        }

        $workDir = Split-Path -Parent $file.Path
        $passed = 0
        $failedTests = @()
        $wrongAnswer = $false

        try {
            for ($i = 0; $i -lt $samples.Count; $i++) {
                $sample = $samples[$i]
                $inputText = [string]$sample.Input
                if ($inputText.Length -gt 0 -and -not $inputText.EndsWith("`n")) {
                    $inputText += "`n"
                }

                $res = Invoke-CfProgram -FilePath $runner.FilePath -Arguments $runner.Arguments -WorkingDirectory $workDir -InputText $inputText -Environment $runner.Environment -TimeoutMs $wallLimitMs -CpuLimitMs $cpuLimitMs

                $verdict = 'Accepted'
                if ($res.OutputLimit) {
                    $verdict = 'Output Limit Exceeded'
                } elseif ($res.TimedOut) {
                    $verdict = 'Time Limit Exceeded'
                } elseif ($res.ExitCode -ne 0) {
                    $verdict = 'Runtime Error'
                } elseif ($cpuLimitMs -gt 0 -and $res.CpuMs -gt $cpuLimitMs) {
                    $verdict = 'Time Limit Exceeded'
                } else {
                    $expectedNorm = Normalize-CfText -Text ([string]$sample.Output)
                    $actualNorm = Normalize-CfText -Text $res.StdOut
                    if ($hints.AnyCase) {
                        # If the statement only frees the case of YES/NO, leave other text strict.
                        $freeCase = if ($hints.AnyCase -match '\b(?:yes|no)\b') { '(?i)\b(?:yes|no)\b' } else { '(?s).+' }
                        $toUpper = { param($m) $m.Value.ToUpperInvariant() }
                        $expectedNorm = [regex]::Replace($expectedNorm, $freeCase, $toUpper)
                        $actualNorm = [regex]::Replace($actualNorm, $freeCase, $toUpper)
                    }
                    $same = $expectedNorm -ceq $actualNorm
                    if (-not $same -and $tolerance) {
                        $same = Test-CfCloseText -Expected $expectedNorm -Actual $actualNorm -Tolerance $tolerance
                    }
                    if (-not $same) {
                        $verdict = 'Wrong Answer'
                    }
                }

                if ($verdict -eq 'Accepted') {
                    $passed++
                    if ($limitMs -gt 0 -and $res.CpuMs -gt $limitMs) {
                        Write-Host ("  Test {0}: Accepted ({1} ms), but over the {2} limit" -f ($i + 1), $res.ElapsedMs, $limitText) -ForegroundColor Yellow
                    } else {
                        Write-Host ("  Test {0}: Accepted ({1} ms)" -f ($i + 1), $res.ElapsedMs) -ForegroundColor Green
                    }
                } else {
                    $failedTests += ($i + 1)
                    Write-Host ("  Test {0}: {1} ({2} ms)" -f ($i + 1), $verdict, $res.ElapsedMs) -ForegroundColor Red
                    if ($verdict -eq 'Wrong Answer') {
                        $wrongAnswer = $true
                        Write-Host "    Input:" -ForegroundColor Yellow
                        Write-Host (Format-CfIndented -Text ([string]$sample.Input))
                        Write-Host "    Expected:" -ForegroundColor Yellow
                        Write-Host (Format-CfIndented -Text ([string]$sample.Output))
                        Write-Host "    Got:" -ForegroundColor Yellow
                        Write-Host (Format-CfIndented -Text $res.StdOut)
                    } elseif ($verdict -eq 'Runtime Error') {
                        Write-Host "    Exit code: $($res.ExitCode)" -ForegroundColor Yellow
                        if ($res.StdErr) {
                            Write-Host "    Stderr:" -ForegroundColor Yellow
                            Write-Host (Format-CfIndented -Text $res.StdErr)
                        }
                    }
                    if ($verdict -ne 'Wrong Answer') { break }
                }
            }
        } finally {
            if ($exePath -and (Test-Path -LiteralPath $exePath)) {
                try { Remove-Item -LiteralPath $exePath -Force -ErrorAction SilentlyContinue } catch {}
            }
        }

        if ($failedTests.Count -eq 0) {
            Write-Host ("Accepted ({0}/{0})" -f $samples.Count) -ForegroundColor Green
            # Saved samples are for retrying a failing solution, so drop them once it passes.
            if (-not $parsed.Keep) {
                foreach ($cacheFile in $samplesInfo.CacheFiles) {
                    if ($cacheFile) { Remove-Item -LiteralPath $cacheFile -Force -ErrorAction SilentlyContinue }
                }
            }
        } else {
            $allPassed = $false
            $failures += ("$name (test {0})" -f ($failedTests -join ', '))
            Write-Host ("Failed on test(s) {0} ({1}/{2} passed)" -f ($failedTests -join ', '), $passed, $samples.Count) -ForegroundColor Red
            if ($wrongAnswer -and $reminder) {
                Write-Host "Check it by hand: $reminder." -ForegroundColor Red
            }
        }
    }

    if ($problems.Count -gt 1) {
        Write-Host ""
        if ($allPassed) {
            Write-Host "All problems passed." -ForegroundColor Green
        } else {
            Write-Host ("Failed: {0}" -f ($failures -join '; ')) -ForegroundColor Red
        }
    }
}

function Parse-CfTestArguments {
    param([string[]]$Arguments)

    $tokens = @($Arguments | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($tokens.Count -eq 0) {
        $usage = @(
            "Usage: cf test <problem> [problemUrl] [cpp|py]",
            "  cf test 67C",
            "  cf test 67 C",
            "  cf test 67C.cpp",
            "  cf test 67 C cpp",
            "  cf test 67A-C",
            "  cf test https://codeforces.com/contest/2295/problem/C",
            "  cf test 67C https://codeforces.com/gym/105123/problem/C",
            "  cf test 67C --refresh   (download the samples again)",
            "  cf test 67C --cache     (keep the samples after this run even if it passes)"
        ) -join "`n"
        return [pscustomobject]@{ Error = $usage }
    }

    $urlToken = $null
    $ext = $null
    $refresh = $false
    $keep = $false
    $specTokens = @()

    foreach ($token in $tokens) {
        if ($token -match '^(?:--?refresh|refresh)$') {
            $refresh = $true
            continue
        }
        if ($token -match '^(?:--?cache|cache)$') {
            $keep = $true
            continue
        }
        if ($token -match '^(?:https?://)?(?:[A-Za-z0-9-]+\.)*codeforces\.com(?:/|$)') {
            $urlToken = $token
            continue
        }
        if ($token -match '^https?://') {
            return [pscustomobject]@{ Error = "Unsupported URL (only codeforces.com is supported): $token" }
        }
        if ($token -match '^\.?(?<ext>cpp|c\+\+|py|python3?)$') {
            $ext = ConvertTo-CfExtension -Value $matches['ext']
            continue
        }
        $specTokens += $token
    }

    $id = $null
    $index = $null
    $endIndex = $null
    $spec = ($specTokens -join ' ').Trim()

    if ($spec) {
        if ($spec -match '^(?<id>\d+)\s*(?<index>[A-Za-z]\d?)(?:\s*-\s*(?<end>[A-Za-z]\d?))?(?:\s*\.?(?<ext>cpp|c\+\+|py|python3?))?$') {
            $id = $matches['id']
            $index = $matches['index'].ToUpper()
            if ($matches['end']) { $endIndex = $matches['end'].ToUpper() }
            if ($matches['ext'] -and -not $ext) {
                $ext = ConvertTo-CfExtension -Value $matches['ext']
            }
        } else {
            return [pscustomobject]@{ Error = "Could not parse '$spec'. Try: cf test 67C / cf test 67 C / cf test 67C.cpp / cf test 67 C cpp" }
        }
    }

    $url = $null
    if ($urlToken) {
        $resolved = Resolve-CfProblemUrl -Url $urlToken
        if (-not $resolved) {
            return [pscustomobject]@{ Error = "Could not parse Codeforces URL: $urlToken" }
        }
        $url = $resolved.Url
        if (-not $id) {
            $id = $resolved.Id
            $index = $resolved.Index
        }
    }

    if (-not $id) {
        return [pscustomobject]@{ Error = "No problem specified. Try: cf test 67C" }
    }

    if ($endIndex -and ($index.Length -gt 1 -or $endIndex.Length -gt 1)) {
        return [pscustomobject]@{ Error = "Ranges are only supported for single-letter problem indices." }
    }

    return [pscustomobject]@{
        Id = $id
        Index = $index
        EndIndex = $endIndex
        Ext = $ext
        Url = $url
        Refresh = $refresh
        Keep = $keep
        Error = $null
    }
}

function ConvertTo-CfExtension {
    param([string]$Value)
    $v = $Value.ToLowerInvariant()
    if ($v -eq 'python' -or $v -eq 'python3') { return 'py' }
    if ($v -eq 'c++') { return 'cpp' }
    return $v
}

function Resolve-CfProblemUrl {
    param([string]$Url)

    $value = $Url.Trim()
    if ($value -notmatch '^https?://') { $value = "https://$value" }

    try { $uri = [System.Uri]$value } catch { return $null }
    if ($uri.Host -notmatch '(^|\.)codeforces\.com$') { return $null }

    $path = $uri.AbsolutePath.TrimEnd('/')

    if ($path -match '^/problemset/problem/(?<id>\d+)/(?<index>[A-Za-z]\d*)$') {
        $idx = $matches['index'].ToUpper()
        return [pscustomobject]@{ Url = "https://codeforces.com/problemset/problem/$($matches['id'])/$idx"; Id = $matches['id']; Index = $idx }
    }
    if ($path -match '^/contest/(?<id>\d+)/problem/(?<index>[A-Za-z]\d*)$') {
        $idx = $matches['index'].ToUpper()
        return [pscustomobject]@{ Url = "https://codeforces.com/contest/$($matches['id'])/problem/$idx"; Id = $matches['id']; Index = $idx }
    }
    if ($path -match '^/gym/(?<id>\d+)/problem/(?<index>[A-Za-z]\d*)$') {
        $idx = $matches['index'].ToUpper()
        return [pscustomobject]@{ Url = "https://codeforces.com/gym/$($matches['id'])/problem/$idx"; Id = $matches['id']; Index = $idx }
    }
    if ($path -match '^/problemset/gymProblem/(?<id>\d+)/(?<index>[A-Za-z]\d*)$') {
        $idx = $matches['index'].ToUpper()
        return [pscustomobject]@{ Url = "https://codeforces.com/problemset/gymProblem/$($matches['id'])/$idx"; Id = $matches['id']; Index = $idx }
    }
    if ($path -match '^/group/(?<group>[^/]+)/contest/(?<id>\d+)/problem/(?<index>[A-Za-z]\d*)$') {
        $idx = $matches['index'].ToUpper()
        return [pscustomobject]@{ Url = "https://codeforces.com/group/$($matches['group'])/contest/$($matches['id'])/problem/$idx"; Id = $matches['id']; Index = $idx }
    }

    return $null
}

function Get-CfProblemSamples {
    param(
        [string]$Id,
        [string]$Index,
        [string]$Url,
        [switch]$Refresh
    )

    $cacheDir = Join-Path $env:TEMP 'cf-test-cache'
    if (-not (Test-Path -LiteralPath $cacheDir)) {
        New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
    }

    $resolveFile = $null
    $candidates = @()

    if ($Url) {
        $candidates = @($Url)
    } else {
        $resolveFile = Join-Path $cacheDir ("resolve_{0}_{1}.txt" -f $Id, $Index)
        if (Test-Path -LiteralPath $resolveFile) {
            $cachedUrl = (Get-Content -LiteralPath $resolveFile -Raw).Trim()
            if ($cachedUrl) { $candidates += $cachedUrl }
        }
        foreach ($candidate in @(
            "https://codeforces.com/problemset/problem/$Id/$Index",
            "https://codeforces.com/contest/$Id/problem/$Index",
            "https://codeforces.com/gym/$Id/problem/$Index"
        )) {
            if ($candidates -notcontains $candidate) { $candidates += $candidate }
        }
    }

    $oldCache = $null
    foreach ($candidate in $candidates) {
        $cacheFile = Join-Path $cacheDir ((Get-CfUrlHash -Url $candidate) + '.json')
        if (-not $Refresh -and (Test-Path -LiteralPath $cacheFile)) {
            try {
                $cached = Get-Content -LiteralPath $cacheFile -Raw -Encoding UTF8 | ConvertFrom-Json
                $cachedSamples = @($cached.Samples)
                if ($cachedSamples.Count -gt 0) {
                    $info = [pscustomobject]@{ Url = $candidate; Samples = $cachedSamples; TimeLimitMs = $cached.TimeLimitMs; Hints = $cached.Hints; FromCache = $true; CacheFiles = @($cacheFile, $resolveFile) }
                    if ($cached.PSObject.Properties['Hints']) { return $info }
                    # Cached by an older version that saved less: fetch again, but keep this as a fallback.
                    if (-not $oldCache) { $oldCache = $info }
                }
            } catch {}
        }
    }

    $global:CfFetchBlocked = $false
    foreach ($candidate in $candidates) {
        $cacheFile = Join-Path $cacheDir ((Get-CfUrlHash -Url $candidate) + '.json')
        Write-Host "Fetching samples: $candidate" -ForegroundColor DarkGray
        $html = Get-CfPage -Url $candidate
        if (-not $html) {
            # Every page is blocked the same way, so the other addresses would fail too.
            if ($global:CfFetchBlocked) { break }
            continue
        }

        if ($html -match '(?i)this is an interactive problem') {
            Write-Host "Note: this is an interactive problem; sample tests may not be runnable locally." -ForegroundColor Yellow
        }

        $samples = Get-CfSamplesFromHtml -Html $html
        if (-not $samples -or $samples.Count -eq 0) { continue }

        $timeLimitMs = Get-CfTimeLimitFromHtml -Html $html
        $hints = Get-CfHintsFromHtml -Html $html
        $payload = [pscustomobject]@{ Url = $candidate; Samples = $samples; TimeLimitMs = $timeLimitMs; Hints = $hints }
        try {
            $payload | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $cacheFile -Encoding UTF8
        } catch {}

        if ($resolveFile) {
            try { Set-Content -LiteralPath $resolveFile -Value $candidate -Encoding ASCII } catch {}
        }

        return [pscustomobject]@{ Url = $candidate; Samples = $samples; TimeLimitMs = $timeLimitMs; Hints = $hints; FromCache = $false; CacheFiles = @($cacheFile, $resolveFile) }
    }

    return $oldCache
}

function Get-CfPage {
    param([string]$Url)

    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    } catch {}

    $userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36'
    $headers = @{
        'User-Agent' = $userAgent
        'Accept' = 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
        'Accept-Language' = 'en-US,en;q=0.9'
    }

    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers $headers -TimeoutSec 30 -ErrorAction Stop
        $content = [string]$response.Content
        if ($content -and $content -notmatch '<title>Just a moment\.\.\.</title>') {
            return $content
        }
        if ($content) { $global:CfFetchBlocked = $true }
    } catch {}

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $tempFile = Join-Path $env:TEMP ("cf-page-" + [guid]::NewGuid().ToString('N') + ".html")
        try {
            & $curl.Source -sL --max-time 30 -A $userAgent -o $tempFile $Url 2>$null
            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tempFile)) {
                $content = Get-Content -LiteralPath $tempFile -Raw -Encoding UTF8
                if ($content -and $content -notmatch '<title>Just a moment\.\.\.</title>') {
                    $global:CfFetchBlocked = $false
                    return [string]$content
                }
                if ($content) { $global:CfFetchBlocked = $true }
            }
        } catch {} finally {
            try { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue } catch {}
        }
    }

    return $null
}

function Get-CfTimeLimitFromHtml {
    param([string]$Html)

    $match = [regex]::Match($Html, '(?s)<div class="time-limit"[^>]*>\s*<div class="property-title">.*?</div>\s*(?<value>\d+(?:\.\d+)?)\s*(?<unit>[a-z]*)')
    if (-not $match.Success) { return $null }

    $value = [double]::Parse($match.Groups['value'].Value, [System.Globalization.CultureInfo]::InvariantCulture)
    if ($match.Groups['unit'].Value -notmatch '^(ms|milli)') { $value *= 1000 }
    return [int]$value
}

function Get-CfHintsFromHtml {
    param([string]$Html)

    # Each hint holds the sentence it came from, or '' if nothing was found.
    $hints = [pscustomobject]@{ AnyCase = ''; AnyAnswer = ''; MaybeAnyAnswer = $false; Precision = '' }

    $start = $Html.IndexOf('<div class="problem-statement">')
    if ($start -lt 0) { return $hints }
    $end = $Html.IndexOf('<script', $start)
    if ($end -lt 0) { $end = $Html.Length }
    $text = $Html.Substring($start, $end - $start)

    # The input format and the samples say nothing about which outputs are accepted.
    $text = [regex]::Replace($text, '(?s)<div class="(?:input-specification|sample-tests)">.*?(?=<div class="(?:output-specification|sample-tests|note)">|$)', "`n")
    $text = [regex]::Match($text, '(?s)<div class="output-specification">.*').Value + "`n" + $text
    $text = [regex]::Replace($text, '<br\s*/?>|</(?:div|p|li|ul|ol)>', "`n", 'IgnoreCase')
    $text = [System.Net.WebUtility]::HtmlDecode([regex]::Replace($text, '<[^>]+>', ''))
    $text = $text.Replace([string][char]0x2019, "'") -replace '\${3}|\\text\w*(?=\{)', '' -replace '[^\S\n]+', ' '

    # Some problems accept several answers without saying so. Suspect it when the task is
    # to build something and the output is a list or object, not a single best value.
    $open = $Html -match '(?s)<span class="tag-box"[^>]*>\s*constructive algorithms\s*</span>'
    $output = [regex]::Match($Html, '(?s)<div class="output-specification">(.*?)<div class="sample-tests">').Groups[1].Value -replace '<[^>]+>', ' ' -replace '\s+', ' '
    $plain = [regex]::Replace($output, '[^.]*\b(?:any case|recogni[sz]ed)\b[^.]*', '')

    $verb = '(?:print|output|find|display|write|give|report|return|construct|provide)'
    $many = '(?:multiple|several|many|various|more than one|not unique|different (?:answers|solutions))'

    foreach ($sentence in ($text -split '(?<=[.!?])\s+|\n+')) {
        $sentence = $sentence.Trim()
        if (-not $sentence) { continue }

        if (-not $hints.AnyCase -and (
            $sentence -match "\b(?:$verb(?:ed)?|answers?|letters?|characters?|yes)\b.*\bin (?:any|arbitrary) (?:letter )?(?:case|register)\b(?! of)" -or
            $sentence -match '\b(?:letters?|characters?)\b.*\bin either case\b' -or
            $sentence -match "\b$verb(?:ed)?\b.*\bin (?:either |any |both )?(?:upper|lower)(?:[ -]?case)? (?:or|and) (?:in )?(?:upper|lower)[ -]?case\b" -or
            $sentence -match '\b(?:answers?|output|letters?|checker)\b.*\bcase[ -]insensitive\b' -or
            $sentence -match "\bcase (?:of (?:the |each )?(?:letters?|characters?|answers?|output) )?(?:does not|doesn't|is not|isn't) (?:matter|important)\b"
        )) { $hints.AnyCase = $sentence }

        if (-not $hints.AnyAnswer -and $sentence -notmatch "(?:\b(?:not|never|without|cannot)|n't)\b[^,;]{0,20}\b$verb any\b" -and (
            # "If there are multiple answers, print any of them"
            $sentence -match "\b$many\b.*\b$verb\b.{0,30}\b(?:any|arbitrary|either)\b" -or
            $sentence -match "\b$verb\b.{0,30}\b(?:any|arbitrary)\b.*\b$many\b" -or
            # "Output any valid permutation"
            $sentence -match '\b(?:print|output|display|write|construct) any\b' -or
            $sentence -match "\b$verb any (?:one )?(?:of (?:them|these|those)|such|possible|valid|suitable|correct|optimal|good|appropriate|solution|answer|way)\b" -or
            # "Any correct answer will be accepted"
            $sentence -match '\bany\b.{0,40}\b(?:accepted|considered (?:as )?correct)\b' -or
            # "Print the edges in any order"
            $sentence -match '\b(?:print|output|display|write|report|list)(?:ed)?\b.*\bin (?:any|arbitrary) order\b' -or
            # "Print the minimum and an example of an array that reaches it"
            $sentence -match '\b(?:print|output)\b.*\b(?:an example of|one of (?:the |all )?(?:\w+ )?(?:possible|valid|correct|suitable|optimal))\b'
        )) { $hints.AnyAnswer = $sentence }
        if ($sentence -match "(?:\bnot|n't|\bno) (?:need|have|necessary|required|obliged)\b.{0,15}\b(?:minimi[sz]e|maximi[sz]e)\b") { $open = $true }

        if (-not $hints.Precision -and (
            $sentence -match '\b(?:absolute|relative)\b.{0,25}\berror\b' -or
            # "Your answer may differ from the correct one by at most 10^{-6}"
            ($sentence -match '\b(?:error|precision|accuracy|accurate|tolerance|within|differs?|deviate)\b' -and
             $sentence -match '\b10\s*\^?\s*\{?\s*[-\u2212\u2013]\s*\d|\b1\s*[eE]\s*-\s*\d')
        )) { $hints.Precision = $sentence }
    }

    $hints.MaybeAnyAnswer = [bool]($open -and -not $hints.AnyAnswer -and
        $plain -match '\b(?:integers|numbers|permutation|array|sequence|string|strings|edges|indices|pairs|lines|description|describing)\b' -and
        $plain -notmatch '\b(?:single|one|only|an) (?:integer|number|line)\b(?! \$*[a-z]\$*\b)|\b(?:minimum|maximum|minimal|maximal|smallest|largest|total number)\b' -and
        $text -notmatch '\blexicographically\b')

    return $hints
}

function Get-CfSamplesFromHtml {
    param([string]$Html)

    if ([string]::IsNullOrWhiteSpace($Html)) { return $null }

    $inputPattern = '(?s)<div class="input"[^>]*>.*?<pre(?<attrs>(?:[^>"]|"[^"]*")*)>(?<content>.*?)</pre>'
    $outputPattern = '(?s)<div class="output"[^>]*>.*?<pre(?<attrs>(?:[^>"]|"[^"]*")*)>(?<content>.*?)</pre>'

    $inputs = [regex]::Matches($Html, $inputPattern)
    $outputs = [regex]::Matches($Html, $outputPattern)

    if ($inputs.Count -eq 0 -or $inputs.Count -ne $outputs.Count) { return $null }

    $samples = @()
    for ($i = 0; $i -lt $inputs.Count; $i++) {
        $samples += [pscustomobject]@{
            Input = ConvertFrom-CfSampleHtml -Html $inputs[$i].Groups['content'].Value -Attributes $inputs[$i].Groups['attrs'].Value
            Output = ConvertFrom-CfSampleHtml -Html $outputs[$i].Groups['content'].Value -Attributes $outputs[$i].Groups['attrs'].Value
        }
    }
    return $samples
}

function ConvertFrom-CfSampleHtml {
    param(
        [string]$Html,
        [string]$Attributes = ''
    )

    if ($Attributes) {
        $dataMatch = [regex]::Match($Attributes, 'data-content="(?<value>[^"]*)"')
        if ($dataMatch.Success) {
            $text = [System.Net.WebUtility]::HtmlDecode($dataMatch.Groups['value'].Value)
            return Format-CfSampleText -Text $text
        }
    }

    $text = [regex]::Replace($Html, '<br\s*/?>', "`n", 'IgnoreCase')
    $text = [regex]::Replace($text, '</(?:div|p|li|tr)>', "`n", 'IgnoreCase')
    $text = [regex]::Replace($text, '<[^>]+>', '')
    $text = [System.Net.WebUtility]::HtmlDecode($text)
    return Format-CfSampleText -Text $text
}

function Format-CfSampleText {
    param([string]$Text)

    $text = $Text.Replace([char]0x00A0, [char]32)
    $text = $text -replace "`r`n", "`n" -replace "`r", "`n"
    $text = $text.Trim("`n")
    return $text
}

function Read-CfSamplesFromClipboard {
    param(
        [string]$Id,
        [string]$Index,
        [string]$Url
    )

    $pageUrl = if ($Url) { $Url } else { "https://codeforces.com/problemset/problem/$Id/$Index" }
    # Only ask when someone can answer, e.g. not when cf test is run from a script.
    $canAsk = $true
    try { $canAsk = -not [Console]::IsInputRedirected } catch {}
    if (-not $canAsk) { return $null }

    Write-Host "You can copy the page yourself: open $pageUrl in your browser," -ForegroundColor Yellow
    Write-Host "press Ctrl+A then Ctrl+C, and come back here." -ForegroundColor Yellow

    for ($try = 1; $try -le 5; $try++) {
        try {
            $answer = Read-Host "Read the samples from your clipboard? (y/n)"
        } catch {
            return $null
        }
        if ($answer -notmatch '^\s*y') { return $null }

        $text = ''
        try { $text = Get-Clipboard -Format Text -Raw } catch {}
        $page = ConvertFrom-CfPageText -Text $text
        if (-not $page) {
            Write-Host "The clipboard does not hold a Codeforces problem page. Copy the whole page with Ctrl+A, Ctrl+C." -ForegroundColor Yellow
            continue
        }
        if ($page.Index -ne $Index) {
            Write-Host "The clipboard has problem $($page.Index), but this is problem $Index. Copy the right page and try again." -ForegroundColor Yellow
            continue
        }

        $samples = @(Get-CfSamplesFromHtml -Html $page.Html | Where-Object { $_ })
        if ($samples.Count -eq 0) {
            Write-Host "Found problem $($page.Index) in the clipboard, but no sample tests in it." -ForegroundColor Yellow
            continue
        }

        $timeLimitMs = Get-CfTimeLimitFromHtml -Html $page.Html
        $hints = Get-CfHintsFromHtml -Html $page.Html

        # Save them like downloaded samples, so retries don't need another copy.
        $cacheFile = Join-Path (Join-Path $env:TEMP 'cf-test-cache') ((Get-CfUrlHash -Url $pageUrl) + '.json')
        try {
            New-Item -ItemType Directory -Path (Split-Path -Parent $cacheFile) -Force | Out-Null
            [pscustomobject]@{ Url = $pageUrl; Samples = $samples; TimeLimitMs = $timeLimitMs; Hints = $hints } |
                ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $cacheFile -Encoding UTF8
        } catch {}

        return [pscustomobject]@{ Url = $pageUrl; Samples = $samples; TimeLimitMs = $timeLimitMs; Hints = $hints; FromCache = $false; FromClipboard = $true; CacheFiles = @($cacheFile) }
    }
    return $null
}

function ConvertFrom-CfPageText {
    param([string]$Text)

    # Turns the text of a copied problem page back into the HTML layout Codeforces uses,
    # so the same code reads its samples, time limit and hints.
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $lines = ($Text.Replace([char]0x00A0, ' ') -replace "`r`n?", "`n") -split "`n"

    $start = -1
    for ($i = 0; $i -lt $lines.Count - 1; $i++) {
        $title = [regex]::Match($lines[$i], '^\s*(?<index>[A-Z]\d?)\.\s+\S')
        if ($title.Success -and $lines[$i + 1] -match '^\s*(?:time limit per test|ограничение по времени на тест)') {
            $start = $i
            $index = $title.Groups['index'].Value
            break
        }
    }
    if ($start -lt 0) { return $null }

    $heading = @{
        'Input' = 'input-specification'; 'Входные данные' = 'input-specification'
        'Output' = 'output-specification'; 'Выходные данные' = 'output-specification'; 'Interaction' = 'output-specification'; 'Протокол взаимодействия' = 'output-specification'
        'Example' = 'sample-tests'; 'Examples' = 'sample-tests'; 'Пример' = 'sample-tests'; 'Примеры' = 'sample-tests'
        'Note' = 'note'; 'Notes' = 'note'; 'Примечание' = 'note'
    }
    $label = '^(?<kind>Input|Output|Входные данные|Выходные данные)\s*(?:Copy|Скопировать)?$'

    $section = 'legend'
    $sections = [ordered]@{ 'legend' = (New-Object System.Collections.Generic.List[string]) }
    $samples = New-Object System.Collections.Generic.List[object]
    $current = $null
    $timeLimit = ''

    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $trimmed = $line.Trim()
        if ($trimmed -match '^Codeforces \(c\) Copyright') { break }

        if ($section -eq 'legend' -and $i -le $start + 4 -and $trimmed -match '^(?:time limit per test|ограничение по времени на тест)\s*(?<limit>.+)$') {
            $timeLimit = $matches['limit']
            continue
        }
        # Firefox puts the value on the next line.
        if ($section -eq 'legend' -and $i -le $start + 4 -and $trimmed -match '^(?:time limit per test|ограничение по времени на тест)$') {
            if ($i + 1 -lt $lines.Count) { $timeLimit = $lines[$i + 1].Trim(); $i++ }
            continue
        }

        if ($section -ne 'sample-tests' -and $heading.ContainsKey($trimmed)) {
            $section = $heading[$trimmed]
            if (-not $sections.Contains($section)) { $sections[$section] = New-Object System.Collections.Generic.List[string] }
            continue
        }

        # Some pages have no "Example" heading in the copy; the first sample label starts them.
        if ($section -eq 'output-specification' -and $trimmed -match '^(?:Input|Входные данные)\s*(?:Copy|Скопировать)$') {
            $section = 'sample-tests'
        }

        if ($section -eq 'sample-tests') {
            if ($heading.ContainsKey($trimmed) -and $heading[$trimmed] -eq 'note') {
                $section = 'note'
                $sections['note'] = New-Object System.Collections.Generic.List[string]
                continue
            }
            if ($trimmed -match $label) {
                $current = [pscustomobject]@{ Kind = $(if ($matches['kind'] -match '^(?:Input|Входные)') { 'input' } else { 'output' }); Lines = (New-Object System.Collections.Generic.List[string]) }
                $samples.Add($current)
                # Firefox puts the Copy button on its own line.
                if ($i + 1 -lt $lines.Count -and $lines[$i + 1].Trim() -match '^(?:Copy|Скопировать)$') { $i++ }
                continue
            }
            if ($current) { $current.Lines.Add($line.TrimEnd()) }
            continue
        }

        $sections[$section].Add($line)
    }

    $encode = { param($value) [System.Net.WebUtility]::HtmlEncode($value) }
    $html = New-Object System.Text.StringBuilder
    [void]$html.Append('<div class="problem-statement"><div class="header">')
    if ($timeLimit) { [void]$html.Append('<div class="time-limit"><div class="property-title">time limit per test</div>' + (& $encode $timeLimit) + '</div>') }
    [void]$html.Append('</div>')
    $order = @($sections.Keys | Where-Object { $_ -ne 'note' -and $_ -ne 'sample-tests' }) + 'sample-tests' + @($sections.Keys | Where-Object { $_ -eq 'note' })
    foreach ($name in $order) {
        if ($name -eq 'sample-tests') {
            [void]$html.Append('<div class="sample-tests">')
            foreach ($block in $samples) {
                $content = (& $encode (($block.Lines -join "`n").Trim("`n")))
                [void]$html.Append("<div class=`"$($block.Kind)`"><div class=`"title`">$($block.Kind)</div><pre>$content</pre></div>")
            }
            [void]$html.Append('</div>')
            continue
        }
        # A copied paragraph is split wherever there was a formula; blank lines separate paragraphs.
        $paragraphs = (($sections[$name] -join "`n") -split '\n\s*\n') | ForEach-Object { ($_ -replace '\s*\n\s*', ' ').Trim() } | Where-Object { $_ }
        $body = ($paragraphs | ForEach-Object { '<p>' + (& $encode $_) + '</p>' }) -join ''
        if ($name -eq 'legend') { [void]$html.Append("<div>$body</div>") } else { [void]$html.Append("<div class=`"$name`">$body</div>") }
    }
    [void]$html.Append('</div><script></script>')

    return [pscustomobject]@{ Index = $index; Html = $html.ToString() }
}

function Get-CfUrlHash {
    param([string]$Url)

    $sha = [System.Security.Cryptography.SHA1]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Url)
        $hash = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-CfSourceFile {
    param(
        [string]$BaseDir,
        [string]$Name,
        [string]$Ext
    )

    $extensions = if ($Ext) { @($Ext) } else { @('cpp', 'py') }
    $directories = @()
    if ($BaseDir) { $directories += $BaseDir }
    $current = (Get-Location).Path
    if ($directories -notcontains $current) { $directories += $current }

    foreach ($extension in $extensions) {
        foreach ($directory in $directories) {
            $path = Join-Path $directory ("{0}.{1}" -f $Name, $extension)
            if (Test-Path -LiteralPath $path) {
                return [pscustomobject]@{ Path = (Resolve-Path -LiteralPath $path).Path; Ext = $extension }
            }
        }
    }

    return $null
}

function Get-CfPythonCommand {
    foreach ($name in @('python', 'py')) {
        $command = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) { continue }
        try {
            $null = & $command.Source --version 2>&1
            if ($LASTEXITCODE -eq 0) { return $command.Source }
        } catch {}
    }
    return $null
}

function Invoke-CfProgram {
    param(
        [string]$FilePath,
        [string]$Arguments,
        [string]$WorkingDirectory,
        [string]$InputText,
        [hashtable]$Environment,
        [int]$TimeoutMs = 10000,
        [int]$CpuLimitMs = 0
    )

    if ($null -eq $InputText) { $InputText = '' }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $Arguments
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    if ($Environment) {
        foreach ($key in $Environment.Keys) {
            $psi.EnvironmentVariables[[string]$key] = [string]$Environment[$key]
        }
    }

    $maxOutputChars = 16MB
    $inputBytes = (New-Object System.Text.UTF8Encoding $false).GetBytes($InputText)

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $started = $false

    try {
        # On a UTF-8 console, .NET writes a BOM to the child's stdin when it starts,
        # which breaks the first "cin >> x". Use a BOM-less encoding while starting.
        $savedEncoding = $null
        try {
            if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
                $savedEncoding = [Console]::InputEncoding
                [Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false
            }
        } catch {}
        try {
            $started = $process.Start()
        } finally {
            if ($savedEncoding) { try { [Console]::InputEncoding = $savedEncoding } catch {} }
        }

        # Feed stdin and drain stdout/stderr together, so that neither a program that
        # ignores its input nor one that prints forever can get past the limits.
        $inputTask = $process.StandardInput.BaseStream.WriteAsync($inputBytes, 0, $inputBytes.Length)
        $streams = @(
            foreach ($reader in @($process.StandardOutput, $process.StandardError)) {
                $buffer = New-Object char[] 65536
                [pscustomobject]@{
                    Reader = $reader
                    Buffer = $buffer
                    Text = New-Object System.Text.StringBuilder
                    Task = $reader.ReadAsync($buffer, 0, $buffer.Length)
                }
            }
        )

        $timedOut = $false
        $outputLimit = $false
        while ($true) {
            if ($inputTask -and $inputTask.IsCompleted) {
                try { $process.StandardInput.Close() } catch {}
                $inputTask = $null
            }

            foreach ($stream in $streams) {
                if (-not $stream.Task -or -not $stream.Task.IsCompleted) { continue }
                $count = $stream.Task.Result
                if ($count -eq 0) { $stream.Task = $null; continue }
                if ($stream.Text.Length + $count -gt $maxOutputChars) { $outputLimit = $true; break }
                [void]$stream.Text.Append($stream.Buffer, 0, $count)
                $stream.Task = $stream.Reader.ReadAsync($stream.Buffer, 0, $stream.Buffer.Length)
            }
            if ($outputLimit) { break }

            $remaining = $TimeoutMs - $stopwatch.ElapsedMilliseconds
            $reading = @($streams | Where-Object { $_.Task } | ForEach-Object { $_.Task })
            if ($reading.Count -eq 0) {
                # Both outputs are closed; only the exit itself is left to wait for.
                $timedOut = -not $process.WaitForExit([int][Math]::Max(0, $remaining))
                break
            }
            if ($remaining -le 0) { $timedOut = $true; break }
            if ($CpuLimitMs -gt 0 -and -not $process.HasExited -and $process.TotalProcessorTime.TotalMilliseconds -gt $CpuLimitMs) { $timedOut = $true; break }

            # Short waits keep Ctrl+C responsive.
            if ($inputTask) { $reading += $inputTask }
            [void][System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]$reading, [int][Math]::Min(200, $remaining))
        }

        $stopwatch.Stop()
        if ($timedOut -or $outputLimit) {
            return [pscustomobject]@{ TimedOut = $timedOut; OutputLimit = $outputLimit; ExitCode = $null; StdOut = ''; StdErr = ''; ElapsedMs = $stopwatch.ElapsedMilliseconds }
        }

        return [pscustomobject]@{
            TimedOut = $false
            OutputLimit = $false
            ExitCode = $process.ExitCode
            StdOut = $streams[0].Text.ToString()
            StdErr = $streams[1].Text.ToString()
            CpuMs = [int]$process.TotalProcessorTime.TotalMilliseconds
            ElapsedMs = $stopwatch.ElapsedMilliseconds
        }
    } catch {
        $stopwatch.Stop()
        return [pscustomobject]@{ TimedOut = $false; OutputLimit = $false; ExitCode = -1; StdOut = ''; StdErr = $_.Exception.Message; ElapsedMs = $stopwatch.ElapsedMilliseconds }
    } finally {
        # Also reached on Ctrl+C, so a runaway solution never outlives the test.
        if ($started) {
            try {
                if (-not $process.HasExited) {
                    $process.Kill()
                    [void]$process.WaitForExit(2000)
                }
            } catch {}
        }
        try { $process.Dispose() } catch {}
    }
}
function Normalize-CfText {
    param([string]$Text)

    if ($null -eq $Text) { return '' }

    $t = $Text.TrimStart([char[]]@([char]0xFEFF))
    $t = $t.Replace([char]0x00A0, [char]32)
    $t = $t -replace "`r`n", "`n" -replace "`r", "`n"
    $lines = $t -split "`n"

    # Like most Codeforces checkers, ignore blank lines and extra spaces.
    $result = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        $clean = ($line -replace '\s+', ' ').Trim()
        if ($clean -ne '') { $result.Add($clean) }
    }

    return ($result -join "`n")
}
function Get-CfTolerance {
    param([string]$Text)

    # Read the allowed error from the statement: 10^{-6}, 10 - 6 (old pages), 1e-6 or 0.000001.
    $t = $Text -replace '[\u2010-\u2015\u2212]', '-' -replace '[{}$\\,]', ''
    $value = 1e-6
    $found = $false
    if ($t -match '\b10\s*\^?\s*-\s*(?<exp>\d{1,2})\b' -or $t -match '\b1\s*[eE]\s*-\s*(?<exp>\d{1,2})\b') {
        $value = [Math]::Pow(10, -[int]$matches['exp'])
        $found = $true
    } elseif ($t -match '\b0\.0*1\b') {
        $value = [double]::Parse($matches[0], [System.Globalization.CultureInfo]::InvariantCulture)
        $found = $true
    }

    $absolute = $t -match '\babsolute\b'
    $relative = $t -match '\brelative\b'
    if (-not $absolute -and -not $relative) { $absolute = $relative = $true }
    return [pscustomobject]@{ Value = $value; Found = $found; Absolute = $absolute; Relative = $relative }
}

function Test-CfCloseText {
    param(
        [string]$Expected,
        [string]$Actual,
        $Tolerance
    )

    # Both texts are already normalized: one space between tokens, no blank lines.
    $expectedLines = $Expected -split "`n"
    $actualLines = $Actual -split "`n"
    if ($expectedLines.Count -ne $actualLines.Count) { return $false }

    $number = '^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$'
    $culture = [System.Globalization.CultureInfo]::InvariantCulture

    for ($i = 0; $i -lt $expectedLines.Count; $i++) {
        $want = $expectedLines[$i] -split ' '
        $got = $actualLines[$i] -split ' '
        if ($want.Count -ne $got.Count) { return $false }

        for ($k = 0; $k -lt $want.Count; $k++) {
            if ($want[$k] -ceq $got[$k]) { continue }
            # Two whole numbers must match exactly; only decimals get the allowed error.
            if ($want[$k] -notmatch $number -or $got[$k] -notmatch $number) { return $false }
            if ($want[$k] -notmatch '[.eE]' -and $got[$k] -notmatch '[.eE]') { return $false }

            $a = [double]::Parse($want[$k], $culture)
            $b = [double]::Parse($got[$k], $culture)
            $allowed = 0.0
            if ($Tolerance.Absolute) { $allowed = $Tolerance.Value }
            if ($Tolerance.Relative) { $allowed = [Math]::Max($allowed, $Tolerance.Value * [Math]::Abs($a)) }
            # The tiny extra covers rounding in this subtraction itself.
            if ([Math]::Abs($a - $b) -gt $allowed * (1 + 1e-9) + [Math]::Abs($a) * 1e-15) { return $false }
        }
    }
    return $true
}

function Format-CfQuote {
    param(
        [string]$Text,
        [int]$MaxLength = 160
    )

    if ($Text.Length -gt $MaxLength) { return $Text.Substring(0, $MaxLength).TrimEnd() + '...' }
    return $Text
}

function Format-CfIndented {
    param(
        [string]$Text,
        [int]$MaxLength = 2000
    )

    if ($null -eq $Text) { $Text = '' }
    $t = $Text -replace "`r`n", "`n" -replace "`r", "`n"
    if ($t.Length -gt $MaxLength) {
        $t = $t.Substring(0, $MaxLength) + "`n... (truncated)"
    }
    if ($t -eq '') { return '    <empty>' }

    $lines = @($t -split "`n")
    $last = $lines.Count - 1
    while ($last -ge 0 -and $lines[$last] -eq '') { $last-- }
    if ($last -lt 0) { return '    <empty>' }

    return (($lines[0..$last]) | ForEach-Object { "    $_" }) -join "`n"
}
