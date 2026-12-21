# cf-cli

PowerShell commands for Codeforces practice:

- `cf` creates solution files and opens them in VS Code.
- `cf test` downloads a problem's sample tests, runs your solution on them and gives a verdict for each.
- `gpp` compiles and runs a C++ file.

## Requirements

- Windows PowerShell 5.1
- `g++` on PATH
- VS Code's `code` command (for `cf`)
- Python on PATH, for `.py` solutions
- `curl.exe` (included with Windows 10 and 11)

## Install

Clone the repo, then add this line to your PowerShell profile (`notepad $PROFILE`), using the path you cloned to:

```powershell
. C:\Dev\cf-cli\cf.ps1
```

Two settings are at the top of `cf.ps1`:

- `$global:CfBaseDir`: the folder for your solutions
- `$global:CfTestTimeoutMs`: the time limit used when a problem's own limit can't be read (10 seconds)

`cf.ps1` is saved as UTF-8 with a BOM, which Windows PowerShell 5.1 needs to read the Russian text in it. Keep that encoding if you edit it.

## Create files

```powershell
cf 67C      # creates 67C.cpp in your solutions folder and opens it
cf 67 C     # same
cf 67A-F    # creates 67A.cpp to 67F.cpp
```

Existing files are opened, not overwritten.

## Test against samples

```powershell
cf test 67C              # uses 67C.cpp, or 67C.py if there is no .cpp
cf test 67 C py          # force Python (also cpp, c++, python, 67C.py)
cf test 67A-C            # test several problems
cf test 958F1            # problems like F1 and F2 work too
cf test 67C --refresh    # download the samples again
cf test 67C --cache      # keep the samples after this run even if it passes
cf test https://codeforces.com/contest/2295/problem/C
cf test 67C https://codeforces.com/gym/105123/problem/C   # local 67C, samples from the URL
```

Solutions are looked up in your solutions folder, then the current folder. C++ is compiled with `-std=gnu++20 -O2`.

### Verdicts

Each sample gets one of:

- **Accepted**
- **Wrong Answer**, showing the input, the expected output and yours
- **Runtime Error**, with the exit code and stderr. A crash takes about 3 seconds to report, because Windows is slow to handle crashes.
- **Time Limit Exceeded**
- **Output Limit Exceeded**, when a program prints more than 16 MB

Testing stops at the first Runtime Error or time/output limit. Wrong Answer moves on to the next sample.

### How output is compared

- Line by line, ignoring blank lines and extra spaces.
- Case matters, unless the statement says the answer can be printed in any case. If it only mentions YES and NO, only those words ignore case.
- When the statement allows a decimal error (such as 10^-6), decimal answers within that limit pass. Whole numbers and words must still match exactly. A red warning shows the limit and the sentence it came from.

### Time limits

The problem's own time limit is read from Codeforces and checked against CPU time, with 0.5 s of slack, since your PC is not the judge. A run up to 0.5 s over the limit still passes, with a note. If no limit is found, `$global:CfTestTimeoutMs` applies.

### Warnings

Problems that accept several answers can show Wrong Answer for a valid solution. `cf test` looks for this in the statement ("print any of them", "in any order") and shows a red warning that quotes it. For some problems that don't say so, it guesses, and the warning says it is a guess. It can still miss some.

Interactive problems are not supported.

### Saved samples

Samples are saved in `%TEMP%\cf-test-cache` until your solution passes them all, then deleted, so retries while you fix a solution don't download them again. With `--cache`, that run keeps them.

### When Codeforces blocks downloads

Codeforces sometimes blocks automated requests. `cf test` then says so and offers to read the page from your clipboard: open the problem in your browser, press Ctrl+A then Ctrl+C, and answer `y`. It checks that you copied the right problem, and reads the samples, time limit and warnings from the copy. Copies of the Russian site work too, but warnings are only read from English pages.

## Compile and run

```powershell
gpp a.cpp       # C++20
gpp a           # same, .cpp is added for you
gpp a.cpp 17    # C++11, 14 or 17
```

`gpp` compiles with warnings on (`-Wall -Wextra -Wshadow`) to `a.exe` in the current folder and runs it.