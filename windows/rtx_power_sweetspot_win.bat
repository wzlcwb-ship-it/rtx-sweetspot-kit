@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion
title rtx-sweetspot-kit (Windows) · NVIDIA RTX 官方功耗墙调节工具

:: Check Administrator privileges
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo ========================================================================
    echo  [提示] 修改显卡官方功耗上限需要管理员权限，正在请求自动提权...
    echo ========================================================================
    powershell -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

where nvidia-smi >nul 2>&1
if %errorlevel% neq 0 (
    if exist "C:\Program Files\NVIDIA Corporation\NVSMI\nvidia-smi.exe" (
        set "PATH=%PATH%;C:\Program Files\NVIDIA Corporation\NVSMI"
    ) else (
        echo [错误] 未检测到 nvidia-smi，请确认已安装 NVIDIA 官方显卡驱动！
        pause
        exit /b 1
    )
)
for /f "usebackq delims=" %%p in (`where nvidia-smi`) do set "NVSMI_PATH=%%p"

:MENU
cls
for /f "usebackq delims=" %%i in (`nvidia-smi --query-gpu=name --format=csv,noheader`) do set "GPU_NAME=%%i"
for /f "usebackq delims=" %%i in (`nvidia-smi --query-gpu=driver_version --format=csv,noheader`) do set "GPU_DRV=%%i"
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "[int][double](nvidia-smi --query-gpu=power.limit --format=csv,noheader,nounits | Select-Object -First 1)"`) do set "PL_CUR=%%i"
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "[int][double](nvidia-smi --query-gpu=power.default_limit --format=csv,noheader,nounits | Select-Object -First 1)"`) do set "PL_DEF=%%i"
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "[int][double](nvidia-smi --query-gpu=power.min_limit --format=csv,noheader,nounits | Select-Object -First 1)"`) do set "PL_MIN=%%i"
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "[int][double](nvidia-smi --query-gpu=power.max_limit --format=csv,noheader,nounits | Select-Object -First 1)"`) do set "PL_MAX=%%i"

echo ========================================================================
echo   rtx-sweetspot-kit (Windows) · NVIDIA RTX 官方功耗墙调节工具
echo   MIT License · 基于 nvidia-smi -pl（不刷 BIOS / 不改引导 / 不影响反作弊）
echo ========================================================================
echo   显卡型号  : !GPU_NAME!
echo   驱动版本  : !GPU_DRV!
echo   功耗墙    : 当前 !PL_CUR!W  ^|  默认 !PL_DEF!W  ^|  允许范围 [!PL_MIN!W ~ !PL_MAX!W]
echo ------------------------------------------------------------------------
echo   * 100%% 调用 NVIDIA 官方 nvidia-smi，走原厂安全电压频率曲线
echo   * 不刷 VBIOS、不改 EFI 引导、不触发 BitLocker、不影响游戏反作弊！
echo ========================================================================
echo.

set "P1=" & set "P2=" & set "P3=" & set "P4="

echo !GPU_NAME! | findstr /i "4090 D" >nul
if !errorlevel! equ 0 (
    set "P1=350" & set "P2=370" & set "P3=385" & set "P4=!PL_DEF!"
    echo   [AD102 同源实测换算参考 · RTX 4090 D (默认 425W)]
    echo   [1] 350W ^(82%%^) -- 低温静音护卡档
    echo   [2] 370W ^(87%%^) -- 综合甜点平衡档
    echo   [3] 385W ^(91%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4090" >nul
if !errorlevel! equ 0 (
    set "P1=380" & set "P2=390" & set "P3=400" & set "P4=!PL_DEF!"
    echo   [本机实测数据 · RTX 4090 (解锁态对比原厂 450W, T8 BF16 工作流)]
    echo   [1] 380W -- 低能耗/低温优先 (提速+21.9%% ^| 耗电-29.3%% ^| 稳态热点P95 79C ^| 显存53.5C)
    echo               对比: 较390W慢5.5s，热点低1.3C，耗电少0.08Wh
    echo   [2] 390W -- 均衡折中档     (提速+24.5%% ^| 耗电-29.1%% ^| 稳态热点P95 80C ^| 显存53.7C)
    echo               对比: 较380W快5.5s(显存+0.2C)；较400W慢4.5s(稳态低1.5C)
    echo   [3] 400W -- 高吞吐均衡档   (提速+26.6%% ^| 耗电-28.1%% ^| 稳态热点P95 81C ^| 量化LLM无损)
    echo               对比: 距450W仅差7.2s；400-^>450W增耗41.7W边际效率降至0.17 s/W
    echo   [4] !PL_DEF!W -- 恢复出厂默认功耗上限 (未解锁原厂4090公开测试常用350W，按[9]自定义)
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "5090" >nul
if !errorlevel! equ 0 (
    set "P1=400" & set "P2=460" & set "P3=515" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 5090 / 5090 D (出处: der8auer / TechPowerUp)]
    echo   [1] 400W ^(70%%^) -- 功耗降22-27%%，性能约降7-12%%，极致保护12V-2x6接口
    echo   [2] 460W ^(80%%^) -- 公开评测常用甜点：功耗降约17%%，性能仅降约5%%
    echo   [3] 515W ^(90%%^) -- 轻度减负：功耗降约7%%，性能仅降约2%%
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "5080" >nul
if !errorlevel! equ 0 (
    set "P1=300" & set "P2=325" & set "P3=!PL_DEF!"
    echo   [公开评测参考 · RTX 5080 (出处: TechPowerUp)]
    echo   [1] 300W ^(83%%^) -- 低温静音轻度减负
    echo   [2] 325W ^(90%%^) -- 高性能微调减负
    echo   [3] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "5070 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=240" & set "P2=265" & set "P3=!PL_DEF!"
    echo   [公开评测参考 · RTX 5070 Ti (出处: TechPowerUp)]
    echo   [1] 240W ^(80%%^) -- 低温高能效甜点
    echo   [2] 265W ^(88%%^) -- 均衡高性能轻度减负
    echo   [3] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4080" >nul
if !errorlevel! equ 0 (
    set "P1=225" & set "P2=255" & set "P3=285" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 4080 / 4080S (出处: ComputerBase / TechPowerUp)]
    echo   [1] 225W ^(70%%^) -- 极致静音低温，保留约95%%性能
    echo   [2] 255W ^(80%%^) -- 公开评测常用甜点：降65W，保留95-97%%性能
    echo   [3] 285W ^(89%%^) -- 高负载均衡档，几乎零损失
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4070 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=200" & set "P2=215" & set "P3=245" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 4070 Ti / Ti S (出处: ComputerBase / Igor's LAB)]
    echo   [1] 200W ^(70%%^) -- 极致静音低温
    echo   [2] 215W ^(75%%^) -- 公开评测常用甜点：保留95-98%%性能
    echo   [3] 245W ^(86%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4070 SUPER" >nul
if !errorlevel! equ 0 (
    set "P1=160" & set "P2=175" & set "P3=195" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 4070 SUPER (出处: ComputerBase / TechPowerUp)]
    echo   [1] 160W ^(73%%^) -- 极致低温省电
    echo   [2] 175W ^(80%%^) -- 公开评测常用甜点：降45W，几乎无感掉速
    echo   [3] 195W ^(89%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4070" >nul
if !errorlevel! equ 0 (
    set "P1=150" & set "P2=160" & set "P3=180" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 4070 (出处: ComputerBase / TechPowerUp)]
    echo   [1] 150W ^(75%%^) -- 极致低温静音
    echo   [2] 160W ^(80%%^) -- 公开评测常用甜点：降40W，几乎零损失
    echo   [3] 180W ^(90%%^) -- 均衡高速档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4060 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=115" & set "P2=128" & set "P3=145" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 4060 Ti 8G/16G (出处: ComputerBase / TechPowerUp)]
    echo   [1] 115W ^(70%%^) -- 极致低温静音
    echo   [2] 128W ^(80%%^) -- 公开评测常用甜点：能效最高，几乎满血性能
    echo   [3] 145W ^(90%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "4060" >nul
if !errorlevel! equ 0 (
    set "P1=95" & set "P2=105" & set "P3=!PL_DEF!"
    echo   [公开评测参考 · RTX 4060 (出处: ComputerBase / Igor's LAB)]
    echo   [1] 95W  ^(83%%^) -- 轻度静音省电甜点
    echo   [2] 105W ^(91%%^) -- 微调均衡档
    echo   [3] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3090 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=315" & set "P2=350" & set "P3=385" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 3090 Ti (出处: TechPowerUp / Igor's LAB)]
    echo   [1] 315W ^(70%%^) -- 大幅压制核心与显存发热
    echo   [2] 350W ^(78%%^) -- 公开评测常用甜点：降100W，防热降频接近满血
    echo   [3] 385W ^(86%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3090" >nul
if !errorlevel! equ 0 (
    set "P1=280" & set "P2=300" & set "P3=315" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 3090 (出处: TechPowerUp / Igor's LAB)]
    echo   [1] 280W ^(80%%^) -- 公开评测常用甜点：保留93-96%%性能，显著压制背面GDDR6X高温
    echo   [2] 300W ^(86%%^) -- 均衡防降频档
    echo   [3] 315W ^(90%%^) -- 偏速度轻度减负档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3080 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=275" & set "P2=295" & set "P3=315" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 3080 Ti (出处: ComputerBase / TechPowerUp)]
    echo   [1] 275W ^(79%%^) -- 低温护显存档
    echo   [2] 295W ^(84%%^) -- 公开评测常用甜点：大幅降温静音，保留约95%%性能
    echo   [3] 315W ^(90%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3080" >nul
if !errorlevel! equ 0 (
    set "P1=255" & set "P2=270" & set "P3=290" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 3080 (出处: ComputerBase 实测)]
    echo   [1] 255W ^(80%%^) -- 低温静音档
    echo   [2] 270W ^(84%%^) -- ComputerBase实测甜点：降50W+仅掉约4-6%%性能
    echo   [3] 290W ^(90%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3070 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=220" & set "P2=240" & set "P3=260" & set "P4=!PL_DEF!"
    echo   [公开评测参考 · RTX 3070 Ti (出处: TechPowerUp / ComputerBase)]
    echo   [1] 220W ^(76%%^) -- 极致低温压制GDDR6X发热
    echo   [2] 240W ^(83%%^) -- 公开评测常用甜点：大幅省电降噪
    echo   [3] 260W ^(90%%^) -- 高负载均衡档
    echo   [4] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3070" >nul
if !errorlevel! equ 0 (
    set "P1=175" & set "P2=195" & set "P3=!PL_DEF!"
    echo   [公开评测参考 · RTX 3070 (出处: ComputerBase)]
    echo   [1] 175W ^(80%%^) -- 公开评测常用甜点：静音低温高效
    echo   [2] 195W ^(89%%^) -- 均衡高速档
    echo   [3] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3060 Ti" >nul
if !errorlevel! equ 0 (
    set "P1=160" & set "P2=180" & set "P3=!PL_DEF!"
    echo   [公开评测参考 · RTX 3060 Ti (出处: ComputerBase)]
    echo   [1] 160W ^(80%%^) -- 公开评测常用甜点：低温省电
    echo   [2] 180W ^(90%%^) -- 均衡档
    echo   [3] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

echo !GPU_NAME! | findstr /i "3060" >nul
if !errorlevel! equ 0 (
    set "P1=135" & set "P2=150" & set "P3=!PL_DEF!"
    echo   [公开评测参考 · RTX 3060 12G (出处: ComputerBase)]
    echo   [1] 135W ^(79%%^) -- 静音省电甜点
    echo   [2] 150W ^(88%%^) -- 均衡档
    echo   [3] !PL_DEF!W      -- 恢复出厂默认功耗上限
    goto SHOW_COMMON
)

set "P1=!PL_DEF!"
echo   [提示] 当前型号 (!GPU_NAME!) 暂无预设数据，请通过 [9] 在 [!PL_MIN!W ~ !PL_MAX!W] 范围内手动输入测试。
echo   [1] !PL_DEF!W -- 恢复出厂默认功耗上限

:SHOW_COMMON
echo   [6] 启动 Windows 算力解锁助手 ^(封装上游 nv-uefi-unlocker U 盘引导 · RTX 20/30/40^)
echo   [7] 打开实时功耗 / 频率 / 温度监控面板（每秒刷新，按 Ctrl+C 返回）
echo   [8] 删除开机自动锁功耗计划任务（如曾创建）
echo   [9] 自定义输入目标瓦数 ^(!PL_MIN! ~ !PL_MAX!W^)
echo   [0] 退出
echo.
set /p "CHOICE=请输入编号: "

if "%CHOICE%"=="0" exit /b 0
if "%CHOICE%"=="1" if defined P1 set "TARGET=!P1!" & goto APPLY
if "%CHOICE%"=="2" if defined P2 set "TARGET=!P2!" & goto APPLY
if "%CHOICE%"=="3" if defined P3 set "TARGET=!P3!" & goto APPLY
if "%CHOICE%"=="4" if defined P4 set "TARGET=!P4!" & goto APPLY
if "%CHOICE%"=="6" (
    if exist "%~dp0rtx_unlock_win_helper.bat" (
        call "%~dp0rtx_unlock_win_helper.bat"
    ) else (
        echo [错误] 未找到 rtx_unlock_win_helper.bat，请确认已完整下载仓库。
        pause
    )
    goto MENU
)
if "%CHOICE%"=="9" (
    set /p "TARGET=请输入目标功耗瓦数 (!PL_MIN!-!PL_MAX!): "
    goto APPLY
)
if "%CHOICE%"=="7" goto MONITOR
if "%CHOICE%"=="8" (
    schtasks /Delete /TN "RTX_SweetSpot_PowerLimit" /F >nul 2>&1
    echo [完成] 已删除开机自动应用计划任务（如存在）。
    pause
    goto MENU
)
goto MENU

:APPLY
echo.
echo 正在将功耗上限设置为 !TARGET!W ...
nvidia-smi -pl !TARGET!
if %errorlevel% neq 0 (
    echo [失败] 设置失败，请确认瓦数在 [!PL_MIN!W ~ !PL_MAX!W] 范围内。
    pause
    goto MENU
)
echo [成功] 已生效！当前功耗上限已设为 !TARGET!W（仅本次生效，重启自动还原）。
echo.
set /p "PERSIST=是否创建 Windows 开机自动应用计划任务？[y/N]: "
if /i "%PERSIST%"=="y" (
    schtasks /Create /TN "RTX_SweetSpot_PowerLimit" /TR "\"!NVSMI_PATH!\" -pl !TARGET!" /SC ONSTART /RU SYSTEM /RL HIGHEST /F >nul
    echo [成功] 已创建开机自动锁 !TARGET!W 任务（随时可选 [8] 一键删除）。
)
pause
goto MENU

:MONITOR
cls
echo ========================================================================
echo  实时显卡功耗 / 频率 / 温度监控（每 1 秒刷新，按 Ctrl+C 停止后按 N 返回）
echo ========================================================================
nvidia-smi --query-gpu=timestamp,name,power.draw,power.limit,clocks.gr,temperature.gpu,utilization.gpu --format=csv -l 1
goto MENU
