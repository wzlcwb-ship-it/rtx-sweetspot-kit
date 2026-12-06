# Community Benchmarks / 社区实测数据表

数据来源分级说明：
- **实测（Benchmarked）**：本仓库直接采集的实机数据（附原始 JSON 与 0.5s 采样日志）。
- **社区提交（Community）**：由社区用户提交并附验真日志的实机数据。
- **公开参考（Public Ref）**：脚本内置的其余 18 款桌面卡预设，整理自 ComputerBase / TechPowerUp / der8auer / Igor's LAB 公开评测。

## 提交方式
1. 通过仓库顶部 **`Issues` → `New Issue`** 选择实测提交模板填写。
2. 或 Fork 仓库后在 `community_benchmarks/` 新增记录并提 Pull Request。

## 实测汇总表

| 来源 | 显卡型号 | 系统 / 驱动 | `fmla32` 解锁 | 测试工作流 | 推荐功耗档 | 关键实测结果 | 提交者 |
| :--- | :--- | :--- | :---: | :--- | :---: | :--- | :--- |
| 实测 | RTX 4090 48GB (Modded) | Ubuntu 24.04 / 595.112.07 | 是 (0 Xid) | MiniMax H3 5s/10s · T8 · Qwen4 Q8 | `380 / 390 / 400W` | BF16 视频 `+21.9%~+36.8%`；380–400W 省电 `28~29%`、热点低 `4~7°C`；量化 LLM `0%~+5%` | `@wzlcwb-ship-it` |
