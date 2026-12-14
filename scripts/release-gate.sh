#!/usr/bin/env bash
# ============================================================
# 发布硬门（AI Agent 与人共用，禁止绕过）
#
# 只有同时满足以下条件的代码才允许部署：
#   1. 工作区干净（没有未提交/未跟踪改动）
#   2. 当前分支是 main，且本地 HEAD 与 origin/main 完全一致
#   3. HEAD 上有发布标签：传入的 tag，或 HEAD 上任意已推送的 v* 标签
#   4. 该标签已推送到 origin
#   5. 该提交在 GitHub Actions 上的全部运行已成功（没有失败/未完成）
#
# 用法：
#   bash scripts/release-gate.sh [vX.Y.Z]
#
# 由各仓库 deploy 脚本自动调用；本地门禁（测试/构建/文案）仍是部署前必跑项。
# 本脚本只用 git / gh / python3，不修改任何仓库或服务器状态。
# ============================================================
set -euo pipefail

fail() {
  printf '\n✗ 发布门禁未通过：%s\n' "$*" >&2
  exit 1
}

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || fail "当前目录不是 Git 仓库"
cd "$ROOT"
EXPECTED_TAG="${1:-}"

if [ -n "$(git status --porcelain)" ]; then
  git status --short >&2
  fail "工作区有未提交或未跟踪的改动，禁止发布本地工作区；先提交并推送"
fi

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$BRANCH" = "main" ] || fail "只能在 main 上发布（当前分支：$BRANCH）"

git fetch origin --tags --quiet || fail "git fetch origin 失败（网络或远端不可用）"

HEAD_SHA="$(git rev-parse HEAD)"
REMOTE_SHA="$(git rev-parse origin/main 2>/dev/null || true)"
[ -n "$REMOTE_SHA" ] || fail "缺少 origin/main"
if [ "$HEAD_SHA" != "$REMOTE_SHA" ]; then
  fail "本地 main（${HEAD_SHA:0:7}）与 origin/main（${REMOTE_SHA:0:7}）不一致，先 pull/push 同步"
fi

if [ -n "$EXPECTED_TAG" ]; then
  TAG="$EXPECTED_TAG"
else
  TAG="$(git tag --points-at HEAD --list 'v*' --sort=-creatordate | head -n 1)"
  [ -n "$TAG" ] || fail "HEAD 上没有发布标签；先执行 git tag -a vX.Y.Z -m '...' && git push origin vX.Y.Z"
fi

TAG_SHA="$(git rev-list -n 1 "$TAG" 2>/dev/null || true)"
[ -n "$TAG_SHA" ] || fail "本地不存在标签 $TAG"
if [ "$TAG_SHA" != "$HEAD_SHA" ]; then
  fail "标签 $TAG 指向 ${TAG_SHA:0:7}，不是当前 HEAD ${HEAD_SHA:0:7}"
fi
git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1 \
  || fail "标签 $TAG 尚未推送到 origin"

command -v gh >/dev/null 2>&1 || fail "缺少 gh CLI，无法核验 GitHub Actions CI"
REMOTE_URL="$(git remote get-url origin 2>/dev/null || true)"
case "$REMOTE_URL" in
  *github.com*) ;;
  *) fail "origin 不是 GitHub 仓库：$REMOTE_URL" ;;
esac

RUNS_JSON="$(gh run list --commit "$HEAD_SHA" --limit 50 --json name,workflowName,status,conclusion,headSha 2>/dev/null)" \
  || fail "查询 GitHub Actions 运行记录失败（检查 gh auth 与网络）"

python3 - "$RUNS_JSON" "$HEAD_SHA" <<'PY' || exit 1
import json
import sys

raw, head = sys.argv[1], sys.argv[2]
runs = [r for r in json.loads(raw or "[]") if r.get("headSha") == head]
if not runs:
    print("✗ 发布门禁未通过：该提交没有 GitHub Actions 运行记录", file=sys.stderr)
    sys.exit(1)
bad = [
    r for r in runs
    if r.get("status") != "completed" or r.get("conclusion") != "success"
]
if bad:
    for r in bad:
        name = r.get("workflowName") or r.get("name") or "workflow"
        print(f"✗ {name}: status={r.get('status')} conclusion={r.get('conclusion')}", file=sys.stderr)
    print("✗ 发布门禁未通过：存在未完成或失败的 GitHub Actions CI", file=sys.stderr)
    sys.exit(1)
print(f"✓ CI 通过：{len(runs)} 个运行全部 success")
PY

printf '\n✓ 发布门禁通过：%s main @ %s（标签 %s）\n' "$ROOT" "${HEAD_SHA:0:7}" "$TAG"
