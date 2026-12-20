# cf-cli

PowerShell commands for competitive programming: create Codeforces solution files, and test them against the problem's samples.

Needs Windows PowerShell 5.1, `g++` on PATH, VS Code's `code` command, and Python for `.py` solutions.

## Install

Clone the repo, then add this line to your PowerShell profile (`notepad $PROFILE`), using the path you cloned to:

```powershell
. C:\Dev\cf-cli\cf.ps1
```

Set your solutions folder (`$global:CfBaseDir`) and the fallback time limit (`$global:CfTestTimeoutMs`) at the top of `cf.ps1`.

## Create files

```powershell
cf 67C      # creates 67C.cpp and opens it in VS Code
cf 67 C     # same
cf 67A-F    # creates 67A.cpp to 67F.cpp
```

Existing files are opened, not overwritten.

## Test against samples

```powershell
cf test 67C              # uses 67C.cpp, or 67C.py if there is no .cpp
cf test 67C py           # force Python
cf test 67A-C            # test several problems
cf test 67C --refresh    # download the samples again
cf test 67C --cache      # keep the samples after this run even if it passes
cf test https://codeforces.com/contest/2295/problem/C
cf test 67C https://codeforces.com/gym/105123/problem/C   # local 67C, samples from the URL
```

Solutions are looked up in `$global:CfBaseDir`, then the current folder. Samples are saved in `%TEMP%\cf-test-cache` until the solution passes them all, then deleted. With `--cache`, that run does not delete them.

The problem's time limit is read from Codeforces and checked against CPU time, with 0.5 s of slack because your PC is not the judge. If no limit is found, the fallback limit applies.

Output is compared with the sample line by line, ignoring blank lines and extra spaces. Case matters, unless the statement says the answer can be printed in any case.

Problems that accept several answers can show Wrong Answer for a valid solution. `cf test` looks for this in the statement ("print any of them", "in any order") and shows a red warning, but it can miss problems that don't say so. When the statement allows a decimal error (such as 10^-6), decimal answers within that limit pass, with a warning that shows the limit. Interactive problems are not supported.

## Compile and run

```powershell
gpp a.cpp       # C++20
gpp a           # same, .cpp is added for you
gpp a.cpp 17    # C++11, 14 or 17
```
