# 四合一代理模板：VLESS + VMess + Hysteria2 + AnyTLS 同机部署

一台服务器上同时跑四个代理协议，再用 Caddy 把 Mihomo 订阅统一发出来，客户端只用一个订阅链接。

> **这是一个模板仓库，不是能直接用的配置。** 所有文件里的 `<...>` 都是占位符，必须先换成你自己的值才能用。**绝不要把填好真实值后的配置文件、密钥、证书、订阅链接公开或提交到仓库。**

## 为什么要四个协议

四个协议各走各的端口，互不干扰，客户端哪个通就用哪个，坏一个也不影响其他三个：

| 协议 | 端口 | 特点 | 适用场景 |
|---|---|---|---|
| VLESS + Reality | 443（TCP） | 主力，XTLS Vision 流控，SNI 伪装成常见大站，不用申请真实证书 | 日常主力 |
| VMess + WebSocket + TLS | 2083（TCP） | 兼容老客户端，自签证书 | 老客户端 |
| Hysteria2 | 8443（UDP） | QUIC，弱网加速 | 弱网环境 |
| AnyTLS | 8443（TCP） | 只有 TCP 能通时的备选 | UDP 被禁的环境 |

VLESS 和 VMess 都由 Xray 承载，Hysteria2 和 AnyTLS 各自独立进程。Caddy 占 80 端口，负责把订阅文件发出来。

## 架构

```
客户端（手机 / 电脑，Mihomo 等）
        │
        │ 一个订阅链接（Caddy 80 端口，随机路径）
        ▼
┌────────────── 服务器 ──────────────┐
│  Caddy :80 ──► 订阅文件（Mihomo 配置） │
│                                     │
│  Xray ──► VLESS Reality :443        │
│  Xray ──► VMess WS+TLS  :2083       │
│  Hysteria2 ──► UDP :8443            │
│  AnyTLS ──► TCP :8443               │
└─────────────────────────────────────┘
```

订阅里有四个节点 + 一个 PROXY 手选组（四个节点 + DIRECT）+ 一条 `MATCH,PROXY` 规则，日常使用只用一个订阅链接。

## 前置条件

- 一台有公网 IP 的 Linux 服务器（Debian / Ubuntu 均可），能以 root 或 sudo 操作
- 已装好 Xray、Hysteria2、anytls-go、Caddy、Mihomo（校验用），或按下面步骤现装
- 防火墙 / 云控制台安全组能放行端口（见下）
- 客户端：支持 Mihomo 配置的客户端，AnyTLS 节点需要较新的客户端核心（Mihomo 1.19 以上）

## 快速开始

### 1. 生成密钥和密码

在服务器上跑：

```bash
bash scripts/generate-secrets.sh
```

它会生成并打印：

1. UUID（VLESS / VMess 用，两个协议可以共用一个，也可以各生成一个）
2. Reality 密钥对（`xray x25519`，私钥填 Xray 服务端，公钥填 Mihomo 订阅）
3. 自签证书的生成命令（VMess TLS 和 Hysteria2 共用一张即可，有效期 10 年）
4. Hysteria2 和 AnyTLS 的随机密码（各一个，不要共用）
5. 订阅随机路径段

**这些值只存在你自己的机器上，不要提交到仓库、不要发给别人。**

自签证书生成示例（把 `<YOUR_SERVER_IP>` 换成你的服务器公网 IP）：

```bash
openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 3650 -nodes -subj "/CN=<YOUR_SERVER_IP>"
```

### 2. 填占位符

把每个模板复制一份，去掉 `.example` 后缀，再把里面的 `<...>` 全换成你自己的值：

```bash
cp xray/config.example.json xray/config.json
cp hysteria2/config.example.yaml hysteria2/config.yaml
cp anytls/password.example.txt anytls/password.txt
cp caddy/Caddyfile.example caddy/Caddyfile
cp mihomo/config.example.yaml mihomo/config.yaml
```

占位符对照表：

| 占位符 | 是什么 | 去哪得到 |
|---|---|---|
| `<YOUR_SERVER_IP>` | 服务器公网 IP | 云控制台 |
| `<YOUR_UUID>` | VLESS / VMess 的用户 ID | `scripts/generate-secrets.sh` 或 `cat /proc/sys/kernel/random/uuid` |
| `<YOUR_SNI_DOMAIN>` | Reality 伪装的目标站域名 | 填一个真实存在的、支持 TLS 1.3 的常见大站域名，例如 `www.microsoft.com` |
| `<YOUR_REALITY_PRIVATE_KEY>` / `<YOUR_REALITY_PUBLIC_KEY>` | Reality 密钥对 | `xray x25519` |
| `<YOUR_REALITY_SHORT_ID>` | Reality 短 ID | 任意 0–16 位十六进制，例如 `ab12cd34` |
| `<YOUR_VMESS_PATH>` | VMess WebSocket 路径 | 自己定，例如 `/vmess` |
| `<YOUR_CERT_PATH>` / `<YOUR_KEY_PATH>` | 自签证书和私钥路径 | 上一步生成的 `cert.pem` / `key.pem` |
| `<YOUR_HYSTERIA2_PASSWORD>` | Hysteria2 密码 | `openssl rand -base64 24` |
| `<YOUR_ANYTLS_PASSWORD>` | AnyTLS 密码 | `openssl rand -base64 24`，不要和 Hysteria2 共用 |
| `<YOUR_ANYTLS_USER>` | AnyTLS 运行用户 | 建议新建独立系统用户，例如 `anytls` |
| `<YOUR_ANYTLS_PASSWORD_FILE>` | AnyTLS 密码文件路径 | 例如 `/etc/anytls/password.txt`，权限 600 |
| `<YOUR_SUBSCRIPTION_PATH>` | 订阅随机路径 | 随机字符串，相当于订阅链接的密码，不要用好猜的词 |
| `<YOUR_SUBSCRIPTION_DIR>` | 订阅文件所在目录 | 例如 `/var/lib/mihomo-sub` |
| `<YOUR_NODE_NAME>` | 订阅里节点名字的前缀 | 自己定，例如 `MyServer` |
| `<YOUR_MASQUERADE_DOMAIN>` | Hysteria2 伪装站（可选） | 可留空关闭 |

### 3. 起服务

```bash
# Xray：先校验，通过再重启
xray run -test -config xray/config.json
systemctl restart xray

# Hysteria2
systemctl restart hysteria-server

# AnyTLS：把模板服务文件放到系统目录
cp anytls/anytls-server.service.example /etc/systemd/system/anytls-server.service
# （先把里面的占位符换掉）
systemctl daemon-reload
systemctl enable --now anytls-server

# Caddy：改订阅文件即生效，不用重启
systemctl reload caddy
```

### 4. 放行防火墙

云控制台安全组 + 服务器本机防火墙都要放行：

| 端口 | 协议 | 用途 |
|---|---|---|
| 22 | TCP | SSH（已有的话不用重复加） |
| 80 | TCP | Caddy 发订阅 |
| 443 | TCP | VLESS Reality |
| 2083 | TCP | VMess WS+TLS |
| 8443 | TCP | AnyTLS |
| 8443 | UDP | Hysteria2（**TCP 规则不覆盖 UDP，必须单独加一条**） |

**最容易漏的就是 UDP 8443。** 只加了 TCP 8443 的话，Hysteria2 永远连不上。

### 5. 验证

```bash
# 订阅配置校验
mihomo -t -f mihomo/config.yaml

# 从外网拉一次订阅，确认返回 200
curl -I http://<YOUR_SERVER_IP><YOUR_SUBSCRIPTION_PATH>/config.yaml
```

四个节点逐个在客户端里试一遍，哪个通就用哪个。

## 客户端使用

1. 把订阅链接（`http://<YOUR_SERVER_IP><YOUR_SUBSCRIPTION_PATH>/config.yaml`）填进 Mihomo 客户端，拉取订阅。
2. 在 PROXY 手选组里选节点，默认是 VLESS。
3. VMess 和 Hysteria2 用的是自签证书，客户端需要开“跳过证书验证”，或用证书指纹固定。
   - 查指纹：`openssl x509 -in <YOUR_CERT_PATH> -noout -fingerprint -sha256`
   - 注意：新版 Xray / 客户端已经移除了 `allowInsecure`，新版客户端请用证书指纹固定代替。
4. AnyTLS 节点需要 Mihomo 1.19 以上的客户端核心，旧客户端可能认不出这个节点。订阅里还有另外三个节点，旧客户端忽略 AnyTLS 也能正常用。

## 常见问题

### Xray 起不来，VLESS 和 VMess 一起停了

先看证书和私钥的权限。Xray 服务以 `xray` 用户运行时，私钥文件如果是 `root:root 600`，Xray 读不到，直接起不来，连带着 VLESS 也停掉。修法是改成 `root:xray 640`：

```bash
chown root:xray <YOUR_CERT_PATH> <YOUR_KEY_PATH>
chmod 640 <YOUR_CERT_PATH> <YOUR_KEY_PATH>
xray run -test -config xray/config.json
```

配置改完先跑 `xray run -test` 校验，通过再重启服务。**权限这一步不是可选项，是必选项。**

### Hysteria2 连不上

分两层查：

1. **防火墙**：确认 UDP 8443 放行了（见上表），TCP 规则不覆盖 UDP。
2. **客户端环境**：Hysteria2 只走 UDP（QUIC）。如果客户端所在环境禁了 UDP 外发，会报 `Operation not permitted`。这个报错发生在本地系统调用层，是操作系统直接拒绝了 UDP 外发，还没出门，跟远端没有任何关系，换任何配置都绕不过去。这时改用走 TCP 的 AnyTLS 或 VLESS。
   - 排查经验：`Connection refused`、`timeout` 大概率是远端或网络路径的问题；`Operation not permitted` 是本机策略拦住了。

### 旧客户端认不出 AnyTLS 节点

AnyTLS 是新协议，需要 Mihomo 1.19 以上的客户端核心。升级客户端，或直接用订阅里的另外三个节点。

### 订阅改了，客户端没变化

订阅文件是 Caddy 直接发的文件，改文件即生效，Caddy 不用重启。先在服务器上用 `mihomo -t` 校验，再用 `curl` 从外网拉一次确认返回 200，最后在客户端里手动刷新订阅。

## 免责声明

- 本仓库只有模板和占位符，不含任何真实服务器、账号、密码、密钥、证书、订阅链接。**请不要把填好真实值后的配置文件公开或提交到任何仓库。**
- 本项目仅供学习自用，请遵守你所在地的法律法规，不要用于任何违法用途，不要把你的代理服务提供给他人滥用。
- 自签证书、随机路径、随机密码都只是基础防护，请自行评估风险，定期轮换密码和密钥。

## 目录结构

```
four-in-one-proxy-template/
├── README.md                    # 本文档
├── LICENSE                      # MIT
├── .gitignore                   # 填好真值的文件一律不进仓库
├── scripts/
│   └── generate-secrets.sh      # 生成 UUID / Reality 密钥 / 自签证书命令 / 随机密码
├── xray/
│   └── config.example.json      # Xray 模板：VLESS Reality :443 + VMess WS+TLS :2083
├── hysteria2/
│   └── config.example.yaml      # Hysteria2 模板：UDP :8443
├── anytls/
│   ├── anytls-server.service.example  # AnyTLS systemd 服务模板：TCP :8443
│   └── password.example.txt     # AnyTLS 密码文件模板
├── caddy/
│   └── Caddyfile.example        # Caddy 模板：80 端口出订阅
└── mihomo/
    └── config.example.yaml      # Mihomo 订阅模板：四节点 + PROXY 手选组 + MATCH 规则
```

## 许可证

MIT，见 [LICENSE](LICENSE)。
