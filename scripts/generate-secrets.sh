#!/usr/bin/env bash
# =============================================================================
# 四合一代理模板 — 密钥生成脚本
# 在你自己的服务器上跑，生成 UUID、Reality 密钥对、自签证书、随机密码。
# 生成的值只存在你自己的机器上，不要提交到仓库、不要发给别人。
# 用法：bash scripts/generate-secrets.sh
# =============================================================================
set -euo pipefail

echo "=== 1. UUID（VLESS / VMess 共用，或各生成一个）==="
if command -v uuidgen >/dev/null 2>&1; then
  uuidgen
else
  cat /proc/sys/kernel/random/uuid
fi
echo

echo "=== 2. Reality 密钥对（xray x25519）==="
echo "需要先装好 Xray，再跑：xray x25519"
echo "输出里 Private key 填进 xray 服务端配置，Public key 填进 Mihomo 订阅。"
echo "如果本机有 xray，现在就直接生成："
if command -v xray >/dev/null 2>&1; then
  xray x25519
else
  echo "（本机没有 xray，跳过，在服务器上跑 xray x25519 即可）"
fi
echo

echo "=== 3. 自签证书（VMess TLS + Hysteria2 共用一张即可，有效期 10 年）==="
echo "openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 3650 -nodes -subj \"/CN=<YOUR_SERVER_IP>\""
echo "生成后把证书和私钥改成 root:xray 640（Xray 以 xray 用户运行时读不到 600 的私钥会起不来）。"
echo

echo "=== 4. 随机密码（Hysteria2 / AnyTLS 各生成一个，不要共用）==="
echo -n "Hysteria2: "; openssl rand -base64 24
echo -n "AnyTLS:   "; openssl rand -base64 24
echo

echo "=== 5. 订阅随机路径（Caddy 订阅链接的路径段）==="
echo -n "路径段: "; openssl rand -hex 12
echo
echo "全部生成完毕。把上面的值填进各模板的 <...> 占位符，不要公开填好后的文件。"
