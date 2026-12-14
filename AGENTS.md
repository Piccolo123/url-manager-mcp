# AGENTS.md（给 AI / 新协作者）

本仓库是 AI 足迹 MCP Server（部署为 `ocean-2026:/opt/favorites-mcp`，随 AI 足迹 stack 运行）。

## 强制流程

- **GitHub 是唯一可信源**：线上代码必须来自 `main` 上已提交、已推送、已打发布标签且 CI 全绿的提交。
- 发布前必须运行 `bash scripts/release-gate.sh` 并通过；禁止绕过、删除或弱化门禁，禁止用本地未提交工作区或直接改服务器发布（AI Agent 同样遵守）。
- CI 在 `.github/workflows/ci.yml`（依赖安装与语法检查）。
- 不提交任何密钥/口令/真实 `.env`。
