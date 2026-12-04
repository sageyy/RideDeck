@echo off
setlocal
chcp 65001 >nul
if "%~1"=="" (
    echo 请把从 GitHub Actions 下载的 ridedeck-build.zip 或解出的 RideDeck-unsigned.ipa 拖到本脚本上。
    pause
    exit /b 2
)
python "%~dp0Tools\make_personal_ipa.py" "%~1"
set "result=%errorlevel%"
pause
exit /b %result%
