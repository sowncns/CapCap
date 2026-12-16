# Script biên dịch module Rust PyO3 (capcap_rust_accel) nhúng trực tiếp vào môi trường .venv của CapCap
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)

if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host "[Rust Accel] Chưa tìm thấy Rust (cargo). Cài đặt nhanh qua: winget install Rustlang.Rustup" -ForegroundColor Yellow
    exit 1
}

$pythonExe = Join-Path $PWD ".venv\Scripts\python.exe"
if (-not (Test-Path $pythonExe)) {
    throw "Không tìm thấy .venv\Scripts\python.exe"
}

& $pythonExe -m pip install --quiet "maturin>=1.7,<2.0"
if ($LASTEXITCODE -ne 0) { throw "Cannot install maturin" }
Push-Location "rust_accel"
try {
    $env:VIRTUAL_ENV = Join-Path (Split-Path -Parent $PWD) ".venv"
    & $pythonExe -m maturin develop --release --locked
    if ($LASTEXITCODE -ne 0) { throw "Rust build failed" }
} finally {
    Pop-Location
}
& $pythonExe -c "from capcap_rust_accel import mdx_transform, stroke_mask, mix_gain"
if ($LASTEXITCODE -ne 0) { throw "Windows could not load the extension" }
& $pythonExe -m unittest tests.test_native_accel
if ($LASTEXITCODE -ne 0) { throw "Native verification failed" }
Write-Host "[Rust Accel] Build and verification passed" -ForegroundColor Green
