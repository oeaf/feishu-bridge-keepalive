# Feishu Bridge Skill

让别的 agent 也能像这样在飞书里跟用户聊天：一键安装，扫码授权，即可使用。

## 一键安装

```bash
git clone https://github.com/<owner>/feishu-bridge-keepalive.git
cd feishu-bridge-keepalive && bash install.sh
```

安装脚本会：复制桥代码 → 建 venv 装依赖 → 出一张二维码让你扫码建应用
（App ID 和 App Secret 自动写好，不用手填）→ 拿去飞书验一次 → 装好
systemd 服务并启动。

## 扫码建应用（安装流程里的一步，不用手填 ID）

建应用不用去控制台手动填表。`install.sh` 会跑 `bridge/bin/register_app.py`，
用官方扫码建应用流程（`lark.register_app`）出一张二维码：

1. 脚本打印出二维码图片的路径，把图片只发给用户一个人看；
2. 用户用手机飞书扫码，在确认页上检查应用名、权限和事件订阅，点确认；
3. 应用建好，App ID 和 App Secret 自动写进 `config.json` 和
   `credentials.json`（0600），扫码用户的 open_id 写进白名单；
4. 二维码一次有效，过期重跑脚本就行。

扫码建完还要去控制台核对三件事，缺了就补上，然后创建新版本并发布：
机器人能力已开、`im.message.receive_v1` 订阅且接收方式是**长连接**、
`im:message` 和 `im:message:send_as_bot` 权限已开。接收方式扫码流程设不了，
只能在控制台里改，这一步不能省。

扫码成功页有个“打开应用”按钮，点一下直接进机器人私聊，在里面发句话，
1 分钟内应该收到回复。如果企业不允许扫码建应用，安装脚本会退回手动输入
App ID 和 App Secret。

## 三层保活（全是脚本，零 Token）

桥装好只是第一步，沙箱休眠和虚拟机重建才是日常。本仓库在原桥之上
多带一层保活（`install.sh` 最后一步自动装，或单独跑
`bash install-keepalive.sh`）：

1. **每分钟 cron 看门狗**（`bridge/bin/watchdog.sh`）：查服务存活，
   还会看最近 5 分钟日志判断长连接是不是"假死"（报错一片、成功为零），
   异常直接调 `ensure-running.sh` 就地恢复；日志超 10MB 自动裁剪。
2. **60 秒健康探针**（`hooks/feishu-bridge-health.sh`）：发现桥挂了，
   先在脚本里自己修，修好不吭声；只有脚本也修不好才唤醒 agent
   （5 分钟冷却），避免 agent 被反复空唤醒烧 Token。
3. **开机钩子**（`hooks/home-init.sh` + `~/init.sh`）：沙箱每次启动或
   重建后约 1 分钟内自动把桥和看门狗一起拉起来，全程不需要 agent。

三层都是纯脚本：一切正常时不唤醒 agent、不花 Token。

## 坑（都是实打实踩过的，装之前先看）

- **App Secret 不能走保险库。** 飞书一次要两个 secret，保险库一次只存
  一个，所以 secret 只能存 `credentials.json`（0600），且必须用户明确同意。
- **代理配置每次重启都会变。** 沙箱环境的出口代理凭证会轮换，
  `ensure-running.sh` 每次运行都从当前环境重新生成 `proxy.env`，
  千万别手改、别打印；普通服务器没代理也能直接跑。
- **只支持文字消息**，图片文件都不行；群聊要 @ 机器人且配好 `bot_open_id`。
- **依赖要锁版本**：`lark-oapi==1.6.1`、`websockets==17.4`，别浮动。

完整说明（给 agent 看的 skill 全文）见 [SKILL.md](SKILL.md)，
内部结构见 [bridge/BRIDGE.md](bridge/BRIDGE.md)，踩坑全记录见
[references/pitfalls.md](references/pitfalls.md)。

## 双端协同方案（外部唤醒 + 自动审批）

沙箱内的三层保活解决的是“沙箱醒着或重启时桥自动拉起”的问题；如果希望在**沙箱彻底休眠后无需打开网页即可从飞书叫醒**，并实现 **每 30 分钟定时防休眠敲门 + 24 小时自动放行外联审批**，可搭配外部总控端仓库使用：

- **沙箱端（本仓库，每个 Muse 账号各装一次）**：[`oeaf/feishu-bridge-keepalive`](https://github.com/oeaf/feishu-bridge-keepalive) —— 飞书对话桥 + 三层零 Token 自愈保活
- **外部总控端（任意稳定在线的外部电脑或服务器，一台管 N 个 Muse）**：[`oeaf/muse-feishu-doorman`](https://github.com/oeaf/muse-feishu-doorman) —— 飞书门童按需纯 HTTP 敲门 + 定时敲门双保险 + 多账号外联自动审核

> 注意：外部总控端运行在沙箱外部的机器上，**不要**在 Muse 沙箱内部安装 `muse-feishu-doorman`。
